import AVFoundation
import Foundation
import os

/// Thread-safe audio synthesis state accessed on the real-time audio render thread.
private nonisolated final class AmbientSynthState: @unchecked Sendable {
    private var lock = os_unfair_lock_s()
    private var targetMode: AmbientSoundMode = .off
    private var targetGain: Float = 0
    private var sampleRate: Float = 44_100

    // Audio-thread-only filter & oscillator state
    private var currentGain: Float = 0
    private var brownL: Float = 0
    private var brownR: Float = 0
    private var rainLP_L: Float = 0
    private var rainLP_R: Float = 0
    private var dropEnv: Float = 0
    private var phaseL: Float = 0   // 200 Hz left carrier
    private var phaseR: Float = 0   // 240 Hz right carrier (240 - 200 = 40 Hz binaural gamma)
    private var phase40: Float = 0  // Subtle 40 Hz pulse so speakers also carry the rhythm
    private var rng: UInt64 = 0x9E37_79B9_7F4A_7C15

    func setSampleRate(_ rate: Double) {
        os_unfair_lock_lock(&lock)
        if rate > 0 { sampleRate = Float(rate) }
        os_unfair_lock_unlock(&lock)
    }

    func configure(mode: AmbientSoundMode, active: Bool) {
        os_unfair_lock_lock(&lock)
        targetMode = mode
        let nominalGain: Float = (mode == .gamma40Hz) ? 0.14 : 0.22
        targetGain = (active && mode != .off) ? nominalGain : 0
        os_unfair_lock_unlock(&lock)
    }

    private func nextWhite() -> Float {
        // SplitMix64 fast PRNG -> [-1, 1]
        rng &+= 0x9E37_79B9_7F4A_7C15
        var z = rng
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z = z ^ (z >> 31)
        let unit = Float(z >> 40) / Float(1 << 24)
        return unit * 2 - 1
    }

    func render(frameCount: Int, channels: [UnsafeMutablePointer<Float>]) {
        os_unfair_lock_lock(&lock)
        let mode = targetMode
        let goal = targetGain
        let sr = sampleRate
        os_unfair_lock_unlock(&lock)

        let twoPi = Float.pi * 2
        let incL = twoPi * 200.0 / sr
        let incR = twoPi * 240.0 / sr
        let inc40 = twoPi * 40.0 / sr

        let smooth: Float = 0.0004
        for frame in 0..<frameCount {
            currentGain += (goal - currentGain) * smooth
            if currentGain < 0.00005 && goal == 0 {
                for ch in channels { ch[frame] = 0 }
                continue
            }

            let wL = nextWhite()
            let wR = nextWhite()
            let outL: Float
            let outR: Float

            switch mode {
            case .off:
                outL = 0
                outR = 0
            case .brownNoise:
                brownL = (brownL + 0.022 * wL) / 1.022
                brownR = (brownR + 0.022 * wR) / 1.022
                outL = brownL * 3.2
                outR = brownR * 3.2
            case .softRain:
                // Warm pink-ish bed + subtle soft droplets
                rainLP_L = rainLP_L * 0.91 + wL * 0.09
                rainLP_R = rainLP_R * 0.91 + wR * 0.09
                if nextWhite() > 0.9992 {
                    dropEnv = min(0.35, dropEnv + 0.14)
                }
                dropEnv *= 0.994
                let drop = dropEnv * wL * 0.5
                outL = (rainLP_L * 1.35) + drop
                outR = (rainLP_R * 1.35) + drop * 0.85
            case .gamma40Hz:
                // True 40 Hz binaural gamma (200 Hz Left / 240 Hz Right) + gentle 40 Hz pulse
                // cushioned by a whisper-soft warm brown-noise bed to prevent pure-tone fatigue.
                phaseL += incL
                if phaseL >= twoPi { phaseL -= twoPi }
                phaseR += incR
                if phaseR >= twoPi { phaseR -= twoPi }
                phase40 += inc40
                if phase40 >= twoPi { phase40 -= twoPi }

                brownL = (brownL + 0.018 * wL) / 1.018
                brownR = (brownR + 0.018 * wR) / 1.018

                let mod: Float = 0.85 + 0.15 * sin(phase40)
                outL = sin(phaseL) * 0.72 * mod + brownL * 0.55
                outR = sin(phaseR) * 0.72 * mod + brownR * 0.55
            }

            if channels.count >= 2 {
                channels[0][frame] = max(-0.9, min(0.9, outL * currentGain))
                channels[1][frame] = max(-0.9, min(0.9, outR * currentGain))
            } else if let first = channels.first {
                first[frame] = max(-0.9, min(0.9, (outL + outR) * 0.5 * currentGain))
            }
        }
    }
}

/// Offline synthesized ambient focus audio (Brown Noise / Soft Rain).
/// Fades in smoothly during active focus, pauses on pause/stop/break, uses zero audio asset files.
final class AmbientSoundPlayer {
    private let synth = AmbientSynthState()
    private var audioEngine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?
    private var stopWorkItem: DispatchWorkItem?

    func update(mode: AmbientSoundMode, isActivelyFocusing: Bool) {
        let shouldPlay = isActivelyFocusing && mode != .off
        synth.configure(mode: mode, active: shouldPlay)

        if shouldPlay {
            stopWorkItem?.cancel()
            stopWorkItem = nil
            startEngineIfNeeded()
        } else if audioEngine?.isRunning == true, stopWorkItem == nil {
            // Allow 0.45s for the smooth gain fade-out before stopping the hardware engine.
            let item = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    self?.audioEngine?.stop()
                }
            }
            stopWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: item)
        }
    }

    private func startEngineIfNeeded() {
        if let engine = audioEngine {
            if !engine.isRunning {
                try? engine.start()
            }
            return
        }

        let engine = AVAudioEngine()
        let mixer = engine.mainMixerNode
        let outFormat = mixer.outputFormat(forBus: 0)
        let rate = outFormat.sampleRate > 0 ? outFormat.sampleRate : 44_100
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate,
                                         channels: 2) else { return }
        synth.setSampleRate(rate)
        let node = Self.makeSourceNode(state: synth, format: format)
        engine.attach(node)
        engine.connect(node, to: mixer, format: format)
        do {
            try engine.start()
            audioEngine = engine
            sourceNode = node
        } catch {
            Log.app.error("Ambient audio failed to start: \(error.localizedDescription, privacy: .public)")
        }
    }

    private nonisolated static func makeSourceNode(state: AmbientSynthState, format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            var pointers: [UnsafeMutablePointer<Float>] = []
            pointers.reserveCapacity(abl.count)
            for buffer in abl {
                if let ptr = buffer.mData?.assumingMemoryBound(to: Float.self) {
                    pointers.append(ptr)
                }
            }
            state.render(frameCount: Int(frameCount), channels: pointers)
            return noErr
        }
    }
}
