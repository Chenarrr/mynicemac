import AVFoundation
import VideoToolbox
import Foundation

/// Builds throwaway video files at any geometry, so tests never ship fixtures.
enum SyntheticVideo {
    struct Failure: Error { let message: String }

    static func make(width: Int, height: Int, seconds: Double, at url: URL,
                     hdr: Bool = false) async throws {
        try? FileManager.default.removeItem(at: url)

        var settings: [String: Any] = [
            AVVideoCodecKey: hdr ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
        ]
        if hdr {
            settings[AVVideoColorPropertiesKey] = [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_2100_HLG,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020,
            ]
            settings[AVVideoCompressionPropertiesKey] = [
                AVVideoProfileLevelKey: kVTProfileLevel_HEVC_Main10_AutoLevel,
            ]
        }

        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                // HDR needs 10-bit input: an 8-bit BGRA buffer cannot carry HLG.
                kCVPixelBufferPixelFormatTypeKey as String: hdr
                    ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
                    : kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
            ])
        writer.add(input)
        guard writer.startWriting() else { throw Failure(message: "startWriting failed") }
        writer.startSession(atSourceTime: .zero)

        let fps = 30
        let frames = max(1, Int(seconds * Double(fps)))
        guard let pool = adaptor.pixelBufferPool else {
            throw Failure(message: "no pixel buffer pool")
        }

        for frame in 0..<frames {
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            guard let buffer else { throw Failure(message: "no pixel buffer") }

            CVPixelBufferLockBaseAddress(buffer, [])
            if hdr {
                fillTenBit(buffer, luma: UInt16((200 + frame % 500) << 6))
            } else if let base = CVPixelBufferGetBaseAddress(buffer) {
                // A moving grey level, so frames differ and the encoder does real work.
                memset(base, Int32(20 + frame % 200), CVPixelBufferGetDataSize(buffer))
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])

            while !input.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 1_000_000)
            }
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame),
                                                               timescale: CMTimeScale(fps)))
        }

        input.markAsFinished()
        await writer.finishWriting()
        if writer.status == .failed {
            throw Failure(message: writer.error?.localizedDescription ?? "finishWriting failed")
        }
    }

    /// Writes a flat 10-bit frame: `luma` everywhere, neutral chroma. Enough for the
    /// encoder to produce a real HLG-tagged file without shipping a fixture.
    private static func fillTenBit(_ buffer: CVPixelBuffer, luma: UInt16) {
        let neutral: UInt16 = 512 << 6
        for plane in 0..<CVPixelBufferGetPlaneCount(buffer) {
            guard let base = CVPixelBufferGetBaseAddressOfPlane(buffer, plane) else { continue }
            let bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(buffer, plane)
            let rows = CVPixelBufferGetHeightOfPlane(buffer, plane)
            let samples = base.assumingMemoryBound(to: UInt16.self)
            let count = bytesPerRow * rows / MemoryLayout<UInt16>.size
            for index in 0..<count { samples[index] = plane == 0 ? luma : neutral }
        }
    }

    /// A unique scratch URL inside the system temporary directory.
    static func scratchURL(_ label: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("nexwall-\(label)-\(UUID().uuidString).mov")
    }
}
