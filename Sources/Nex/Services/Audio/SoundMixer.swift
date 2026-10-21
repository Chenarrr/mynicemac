import AVFoundation
import os

/// Plays short mono sounds through one AVAudioSourceNode.
///
/// AVAudioPlayerNode.play() raises an Objective-C exception that Swift can't
/// catch ("player did not see an IO cycle") when the output stalls, as it does
/// while the Mac goes to sleep or AirPods arrive, and that ends the app. A
/// source node has no play(): the engine pulls frames and silence is zeros.
/// The engine lets go of the audio device after a few quiet seconds.
final class SoundMixer {
    private struct Voice {
        let buffer: AVAudioPCMBuffer
        var frame = 0
        let left: Float
        let right: Float
    }

    /// The format every buffer handed to `play` must be in.
    let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private let engine = AVAudioEngine()
    private let voices = OSAllocatedUnfairLock(initialState: [Voice]())
    private let queue: DispatchQueue
    private let maxVoices: Int
    private let idleSeconds: Double
    private var sleepWork: DispatchWorkItem?

    init(label: String, maxVoices: Int, idleSeconds: Double) {
        queue = DispatchQueue(label: label, qos: .userInteractive)
        self.maxVoices = maxVoices
        self.idleSeconds = idleSeconds
        let stereo = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        // ponytail: the render thread takes a lock and may free a finished
        // buffer; a lock-free ring if key sounds ever crackle under load.
        let source = AVAudioSourceNode(format: stereo) { [voices] _, _, frameCount, bufferList in
            let out = UnsafeMutableAudioBufferListPointer(bufferList)
            guard out.count == 2, let l = out[0].mData, let r = out[1].mData else { return noErr }
            let count = Int(frameCount)
            let left = l.assumingMemoryBound(to: Float.self)
            let right = r.assumingMemoryBound(to: Float.self)
            left.update(repeating: 0, count: count)
            right.update(repeating: 0, count: count)
            voices.withLock { voices in
                for index in voices.indices {
                    let voice = voices[index]
                    let samples = voice.buffer.floatChannelData![0]
                    let n = max(0, min(count, Int(voice.buffer.frameLength) - voice.frame))
                    for i in 0..<n {
                        let sample = samples[voice.frame + i]
                        left[i] += sample * voice.left
                        right[i] += sample * voice.right
                    }
                    voices[index].frame += n
                }
                voices.removeAll { $0.frame >= Int($0.buffer.frameLength) }
            }
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: stereo)
    }

    /// Plays a buffer in `format`. `pan` runs from -1 (left) to 1 (right);
    /// `interrupting` cuts whatever is still playing.
    func play(_ buffer: AVAudioPCMBuffer, volume: Float = 1, pan: Float = 0, interrupting: Bool = false) {
        queue.async { [self] in
            // A changed output stops the engine; starting again picks up the
            // new device. A failed start only means this sound is skipped.
            if !engine.isRunning {
                do { try engine.start() } catch { return }
            }
            let voice = Voice(buffer: buffer, left: volume * min(1, 1 - pan), right: volume * min(1, 1 + pan))
            voices.withLock { voices in
                if interrupting { voices.removeAll() }
                if voices.count >= maxVoices { voices.removeFirst() }
                voices.append(voice)
            }
            scheduleSleep()
        }
    }

    /// The level every sound plays at, 0...1.
    func setVolume(_ volume: Float) {
        queue.async { [self] in engine.mainMixerNode.outputVolume = volume }
    }

    /// Stops now and lets go of the audio device.
    func sleep() {
        queue.async { [self] in stop() }
    }

    /// Mixer queue only.
    private func stop() {
        sleepWork?.cancel()
        sleepWork = nil
        voices.withLock { $0.removeAll() }
        if engine.isRunning { engine.stop() }
    }

    /// Mixer queue only.
    private func scheduleSleep() {
        sleepWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.stop() }
        sleepWork = work
        queue.asyncAfter(deadline: .now() + idleSeconds, execute: work)
    }
}
