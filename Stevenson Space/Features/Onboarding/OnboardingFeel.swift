import AVFoundation
import CoreHaptics
import UIKit

/// What onboarding feels and sounds like. Every bell is a haptic first, with a
/// soft chime over it that the silent switch mutes. Nothing depends on either:
/// each one goes with something on screen.
final class OnboardingFeel {
    /// The one switch for onboarding's sound. The haptics don't depend on it.
    private static let playsSound = true

    private var engine: CHHapticEngine?
    private var bell: AVAudioPlayer?
    private var notes: [AVAudioPlayer] = []
    private let tap = UIImpactFeedbackGenerator(style: .rigid)
    private let settle = UIImpactFeedbackGenerator(style: .soft)
    private let selection = UISelectionFeedbackGenerator()

    /// Gets the haptic engine and the chimes ready, so the first is on time.
    func prepare() async {
        if CHHapticEngine.capabilitiesForHardware().supportsHaptics, engine == nil {
            engine = try? CHHapticEngine(audioSession: nil)
            engine?.playsHapticsOnly = true
            // Stops itself once onboarding has gone quiet; playing restarts it.
            engine?.isAutoShutdownEnabled = true
            try? await engine?.start()
        }
        guard Self.playsSound, bell == nil else { return }
        let chimes = await Chime.all()
        // Ambient: quiet when the phone is, and over the student's own music.
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        bell = player(chimes.bell, volume: 0.55)
        notes = chimes.notes.compactMap { player($0, volume: 0.35) }
    }

    private func player(_ data: Data, volume: Float) -> AVAudioPlayer? {
        let player = try? AVAudioPlayer(data: data, fileTypeHint: AVFileType.wav.rawValue)
        player?.volume = volume
        player?.prepareToPlay()
        return player
    }

    // MARK: - Moments

    /// One of the last seconds before the bell, each firmer than the one before.
    func countdown(_ strength: Double) {
        tap.impactOccurred(intensity: strength)
    }

    /// The bell itself: a hard strike with a long ring dying away under it.
    func strike() {
        bell?.currentTime = 0
        bell?.play()
        let hit = CHHapticEvent(eventType: .hapticTransient, parameters: [
            .init(parameterID: .hapticIntensity, value: 1), .init(parameterID: .hapticSharpness, value: 0.7),
        ], relativeTime: 0)
        let ring = CHHapticEvent(eventType: .hapticContinuous, parameters: [
            .init(parameterID: .hapticIntensity, value: 0.6), .init(parameterID: .hapticSharpness, value: 0.25),
        ], relativeTime: 0.02, duration: 0.9)
        let fade = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
            .init(relativeTime: 0, value: 1), .init(relativeTime: 0.3, value: 0.4), .init(relativeTime: 0.9, value: 0),
        ], relativeTime: 0.02)
        guard let engine, let pattern = try? CHHapticPattern(events: [hit, ring], parameterCurves: [fade]),
              (try? engine.start()) != nil,
              let player = try? engine.makePlayer(with: pattern),
              (try? player.start(atTime: CHHapticTimeImmediate)) != nil else {
            tap.impactOccurred(intensity: 1)
            return
        }
    }

    /// A class catching light. Eight classes climb eight notes.
    func ignite(note index: Int) {
        tap.impactOccurred(intensity: 0.8)
        guard notes.indices.contains(index) else { return }
        notes[index].currentTime = 0
        notes[index].play()
    }

    /// Something snapping into place.
    func snap() {
        settle.impactOccurred(intensity: 0.9)
    }

    /// Moving from one thing to the next, as a finger or a tap does.
    func tick() {
        selection.selectionChanged()
    }

    /// Fades out what is still ringing, then lets the student's own audio have
    /// the session back.
    func stop() {
        engine?.stop()
        guard Self.playsSound else { return }
        bell?.setVolume(0, fadeDuration: 0.6)
        Task {
            try? await Task.sleep(for: .seconds(0.6))
            bell?.stop()
            notes.forEach { $0.stop() }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}

/// Bells worked out from their partials, so the app ships no sound files.
private nonisolated enum Chime {
    private static let sampleRate = 44_100.0

    /// One tone inside a bell: its pitch against the strike note, how loud it
    /// starts, and how long it takes to die away.
    private struct Partial {
        let ratio, level, decay: Double
    }

    private static let bellPartials = [
        Partial(ratio: 0.5, level: 0.30, decay: 1.10), Partial(ratio: 1, level: 1, decay: 0.90),
        Partial(ratio: 1.19, level: 0.38, decay: 0.62), Partial(ratio: 1.5, level: 0.20, decay: 0.48),
        Partial(ratio: 2, level: 0.55, decay: 0.42), Partial(ratio: 2.74, level: 0.22, decay: 0.26),
        Partial(ratio: 3, level: 0.12, decay: 0.20), Partial(ratio: 4.07, level: 0.12, decay: 0.12),
    ]
    private static let notePartials = [
        Partial(ratio: 1, level: 1, decay: 0.42), Partial(ratio: 2, level: 0.18, decay: 0.26),
        Partial(ratio: 2.76, level: 0.20, decay: 0.13), Partial(ratio: 5.4, level: 0.07, decay: 0.05),
    ]
    /// A pentatonic climb from C5, where no two notes clash if they overlap.
    private static let pitches = [523.25, 587.33, 659.26, 783.99, 880.00, 1046.50, 1174.66, 1318.51]

    @concurrent static func all() async -> (bell: Data, notes: [Data]) {
        (wave(pitch: 440, partials: bellPartials, seconds: 4), pitches.map {
            wave(pitch: $0, partials: notePartials, seconds: 1.6)
        })
    }

    private static func wave(pitch: Double, partials: [Partial], seconds: Double) -> Data {
        let count = Int(seconds * sampleRate)
        let peak = partials.reduce(0) { $0 + $1.level }
        let samples = (0..<count).map { index -> Int16 in
            let t = Double(index) / sampleRate
            var sum = 0.0
            for partial in partials {
                // Two near-equal tones beat against each other, as a cast bell's do.
                let phase = 2 * Double.pi * pitch * partial.ratio * t
                sum += partial.level * exp(-t / partial.decay) * (0.6 * sin(phase) + 0.4 * sin(phase * 1.0011))
            }
            // Eased in and out over a few milliseconds, or either end clicks.
            let edges = min(t / 0.004, 1) * min((seconds - t) / 0.05, 1)
            return Int16(sum / peak * edges * 0.9 * Double(Int16.max))
        }
        return wav(samples)
    }

    /// A 16-bit mono WAV file.
    private static func wav(_ samples: [Int16]) -> Data {
        let size = UInt32(samples.count * 2)
        var data = Data()
        func append(_ value: some FixedWidthInteger) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: Array("RIFF".utf8)); append(36 + size); data.append(contentsOf: Array("WAVEfmt ".utf8))
        append(UInt32(16)); append(UInt16(1)); append(UInt16(1))
        append(UInt32(sampleRate)); append(UInt32(sampleRate) * 2); append(UInt16(2)); append(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); append(size)
        samples.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }
}
