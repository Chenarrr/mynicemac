import AVFoundation
import CoreImage
import Foundation
import VideoToolbox

public enum TranscodeError: Error {
    case noVideoTrack
    case readerFailed(String)
    case writerFailed(String)
    case pixelBufferPoolUnavailable
}

/// Renders a display-native variant of a source video.
///
/// Encoding goes through VideoToolbox by way of `AVAssetWriter`, so it is hardware
/// accelerated with no bundled encoder. Output is HEVC Main 10, tagged with the source's
/// own colour — an HDR source stays HDR unless the display cannot show it.
public actor Transcoder {
    private let sdrContext: CIContext
    private var hdrContext: CIContext?

    public init() {
        sdrContext = CIContext(options: [
            .useSoftwareRenderer: false,
            .workingColorSpace: CGColorSpace(name: CGColorSpace.itur_709) as Any,
        ])
    }

    /// - Parameters:
    ///   - minimumDuration: loop the source until the output is at least this long.
    ///     Used for lock screen renders, where seeking past the end shows black.
    ///   - progress: 0…1, called on the actor's executor.
    public func render(source: URL,
                       plan: RenderPlan,
                       minimumDuration: Double = 0,
                       to output: URL,
                       progress: @Sendable (Double) -> Void = { _ in }) async throws {
        try FileManager.default.createDirectory(at: output.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)

        // Nothing to scale, crop or re-tag: copy the samples across instead of spending
        // minutes of hardware encode on a slightly worse copy of the input.
        if plan.isIdentity, minimumDuration <= 0 {
            try await passthrough(source: source, to: output, progress: progress)
            return
        }

        // Encode to a scratch file and move it into place only on success. Writing
        // straight to `output` leaves a truncated, unplayable movie behind if the app is
        // quit mid-render — and a file with no moov atom looks fine to `fileExists`.
        // Keep the real extension — the playability check below resolves the media kind
        // from it, and ".mov.partial" reads as an unknown type.
        let scratch = Self.scratchURL(for: output)
        try? FileManager.default.removeItem(at: scratch)
        defer { try? FileManager.default.removeItem(at: scratch) }

        let probeAsset = AVURLAsset(url: source)
        guard let probeTrack = try await probeAsset.loadTracks(withMediaType: .video).first else {
            throw TranscodeError.noVideoTrack
        }
        let sourceDuration = try await probeAsset.load(.duration).seconds
        let nominalFPS = try await probeTrack.load(.nominalFrameRate)
        let fps = nominalFPS > 1 ? Int(nominalFPS.rounded()) : 30
        let loops = Self.loopCount(sourceDuration: sourceDuration,
                                   minimumDuration: minimumDuration)

        // One asset holding the source `loops` times over, so looping costs a single
        // decode pass rather than one per repetition.
        let asset = try await Self.loopedAsset(source: source, times: loops)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw TranscodeError.noVideoTrack
        }
        let totalDuration = try await asset.load(.duration).seconds

        let outputFormat = plan.preservesHDR
            ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
            : kCVPixelFormatType_32BGRA

        let writer = try AVAssetWriter(outputURL: scratch, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: plan.outputWidth,
            AVVideoHeightKey: plan.outputHeight,
            AVVideoColorPropertiesKey: plan.colorProfile
                .encoderProperties(preservingHDR: plan.preservesHDR),
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: plan.bitrate,
                AVVideoProfileLevelKey: kVTProfileLevel_HEVC_Main10_AutoLevel,
                AVVideoExpectedSourceFrameRateKey: fps,
                AVVideoMaxKeyFrameIntervalKey: fps * 2,
            ],
        ])
        input.expectsMediaDataInRealTime = false

        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: outputFormat,
                kCVPixelBufferWidthKey as String: plan.outputWidth,
                kCVPixelBufferHeightKey as String: plan.outputHeight,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:] as CFDictionary,
            ])

        guard writer.canAdd(input) else {
            throw TranscodeError.writerFailed("writer rejected HEVC input")
        }
        writer.add(input)
        guard writer.startWriting() else {
            throw TranscodeError.writerFailed(writer.error?.localizedDescription ?? "startWriting")
        }
        writer.startSession(atSourceTime: .zero)

        let reader = try AVAssetReader(asset: asset)
        let trackOutput = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: plan.colorProfile.pixelFormat,
        ])
        trackOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(trackOutput) else {
            throw TranscodeError.readerFailed("reader rejected the requested pixel format")
        }
        reader.add(trackOutput)
        guard reader.startReading() else {
            throw TranscodeError.readerFailed(reader.error?.localizedDescription ?? "startReading")
        }

        let context = renderContext(for: plan)
        let outputSpace = plan.preservesHDR
            ? plan.colorProfile.workingColorSpace
            : CGColorSpace(name: CGColorSpace.itur_709)
        var frameIndex = 0

        while let sample = trackOutput.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let pixels = CMSampleBufferGetImageBuffer(sample) else { continue }
            guard let pool = adaptor.pixelBufferPool else {
                throw TranscodeError.pixelBufferPoolUnavailable
            }

            let fitted = Self.fit(CIImage(cvPixelBuffer: pixels), to: plan)

            var destination: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &destination)
            guard let destination else { continue }
            // Rendering with an explicit output space is what tone-maps an HDR source
            // down when the display cannot show it.
            context.render(fitted,
                           to: destination,
                           bounds: CGRect(x: 0, y: 0,
                                          width: plan.outputWidth, height: plan.outputHeight),
                           colorSpace: outputSpace)

            while !input.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 2_000_000)
            }
            adaptor.append(destination,
                           withPresentationTime: CMTime(value: CMTimeValue(frameIndex),
                                                        timescale: CMTimeScale(fps)))
            frameIndex += 1

            if totalDuration > 0 {
                progress(min(1, Double(frameIndex) / Double(fps) / totalDuration))
            }
        }

        if reader.status == .failed {
            throw TranscodeError.readerFailed(reader.error?.localizedDescription ?? "read failed")
        }
        reader.cancelReading()

        input.markAsFinished()
        await writer.finishWriting()
        if writer.status == .failed {
            throw TranscodeError.writerFailed(writer.error?.localizedDescription ?? "unknown")
        }

        // Refuse to publish a file AVFoundation cannot open, so a bad encode can never
        // become the wallpaper.
        guard try await MediaProbe.isPlayable(scratch) else {
            throw TranscodeError.writerFailed("encoded file is not playable")
        }

        try? FileManager.default.removeItem(at: output)
        try FileManager.default.moveItem(at: scratch, to: output)
        progress(1)
    }

    // MARK: - Fast lane

    /// Copies compressed samples across without decoding. Same pixels, same codec, same
    /// bitrate — only the container is rewritten.
    private func passthrough(source: URL,
                             to output: URL,
                             progress: @Sendable (Double) -> Void) async throws {
        let asset = AVURLAsset(url: source)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw TranscodeError.noVideoTrack
        }
        let scratch = Self.scratchURL(for: output)
        try? FileManager.default.removeItem(at: scratch)
        defer { try? FileManager.default.removeItem(at: scratch) }

        let reader = try AVAssetReader(asset: asset)
        // nil output settings: hand back the samples exactly as stored.
        let trackOutput = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        guard reader.canAdd(trackOutput) else {
            throw TranscodeError.readerFailed("reader rejected passthrough output")
        }
        reader.add(trackOutput)

        let writer = try AVAssetWriter(outputURL: scratch, fileType: .mov)
        let formats = try await track.load(.formatDescriptions)
        let input = AVAssetWriterInput(mediaType: .video,
                                       outputSettings: nil,
                                       sourceFormatHint: formats.first)
        input.expectsMediaDataInRealTime = false
        guard writer.canAdd(input) else {
            throw TranscodeError.writerFailed("writer rejected passthrough input")
        }
        writer.add(input)

        guard reader.startReading() else {
            throw TranscodeError.readerFailed(reader.error?.localizedDescription ?? "startReading")
        }
        guard writer.startWriting() else {
            throw TranscodeError.writerFailed(writer.error?.localizedDescription ?? "startWriting")
        }
        writer.startSession(atSourceTime: .zero)

        let total = try await asset.load(.duration).seconds
        while let sample = trackOutput.copyNextSampleBuffer() {
            try Task.checkCancellation()
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 2_000_000)
            }
            input.append(sample)
            if total > 0 {
                progress(min(1, CMSampleBufferGetPresentationTimeStamp(sample).seconds / total))
            }
        }
        if reader.status == .failed {
            throw TranscodeError.readerFailed(reader.error?.localizedDescription ?? "read failed")
        }

        input.markAsFinished()
        await writer.finishWriting()
        if writer.status == .failed {
            throw TranscodeError.writerFailed(writer.error?.localizedDescription ?? "unknown")
        }
        guard try await MediaProbe.isPlayable(scratch) else {
            throw TranscodeError.writerFailed("passthrough file is not playable")
        }
        try? FileManager.default.removeItem(at: output)
        try FileManager.default.moveItem(at: scratch, to: output)
        progress(1)
    }

    // MARK: - Geometry and looping

    /// How many times the source must repeat to reach `minimumDuration`.
    static func loopCount(sourceDuration: Double, minimumDuration: Double) -> Int {
        guard minimumDuration > 0 else { return 1 }
        return max(1, Int(ceil(minimumDuration / max(sourceDuration, 0.04))))
    }

    /// One asset holding the source N times over, so looping costs one decode pass.
    static func loopedAsset(source: URL, times: Int) async throws -> AVAsset {
        guard times > 1 else { return AVURLAsset(url: source) }

        let asset = AVURLAsset(url: source)
        guard let sourceTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw TranscodeError.noVideoTrack
        }
        let duration = try await asset.load(.duration)
        let composition = AVMutableComposition()
        guard let track = composition.addMutableTrack(
            withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        else {
            throw TranscodeError.readerFailed("composition rejected a video track")
        }
        for _ in 0..<times {
            try track.insertTimeRange(CMTimeRange(start: .zero, duration: duration),
                                      of: sourceTrack,
                                      at: composition.duration)
        }
        return composition
    }

    /// Scale, crop and place the source inside the output rectangle, baked into the file
    /// so playback never scales. `.fill` crops the overflow at the plan's anchor;
    /// `.contain` insets the frame and leaves black bars around it.
    static func fit(_ image: CIImage, to plan: RenderPlan) -> CIImage {
        let extent = image.extent
        guard extent.width > 0, extent.height > 0 else { return image }
        let output = CGRect(x: 0, y: 0, width: plan.outputWidth, height: plan.outputHeight)
        let scaleX = CGFloat(plan.scaledWidth) / extent.width
        let scaleY = CGFloat(plan.scaledHeight) / extent.height

        let placed = image
            .transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
            .transformed(by: CGAffineTransform(
                translationX: CGFloat(plan.letterboxX - plan.cropX),
                y: CGFloat(plan.letterboxY - plan.cropY)))
            .cropped(to: output)

        guard plan.letterboxX > 0 || plan.letterboxY > 0 else { return placed }
        // Black behind the bars: without it the encoder gets an image with an undefined
        // region and fills it with whatever the pool last held.
        return placed.composited(over: CIImage(color: .black).cropped(to: output))
    }

    private func renderContext(for plan: RenderPlan) -> CIContext {
        guard plan.colorProfile.isHDR else { return sdrContext }
        if let hdrContext { return hdrContext }
        // Half-float working format: 8-bit intermediates would clip the highlights this
        // whole path exists to keep.
        let context = CIContext(options: [
            .useSoftwareRenderer: false,
            .workingFormat: CIFormat.RGBAh.rawValue,
            .workingColorSpace: plan.colorProfile.workingColorSpace as Any,
        ])
        hdrContext = context
        return context
    }

    private static func scratchURL(for output: URL) -> URL {
        output.deletingLastPathComponent()
            .appendingPathComponent(".\(output.deletingPathExtension().lastPathComponent)"
                                    + ".partial.\(output.pathExtension)")
    }

    /// Grabs a still for the library thumbnail.
    public func thumbnail(of source: URL, maxPixel: CGFloat = 640) async throws -> CGImage {
        let asset = AVURLAsset(url: source)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
        let duration = try await asset.load(.duration).seconds
        let time = CMTime(seconds: min(1.0, max(0, duration / 3)), preferredTimescale: 600)
        return try await generator.image(at: time).image
    }
}
