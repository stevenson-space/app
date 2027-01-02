import AVFoundation
import CoreHaptics

/// What onboarding feels and sounds like. The haptics swell as the light moves
/// and land when it settles; a soft bell rings over them that the silent switch
/// mutes. Nothing depends on either: each goes with something on screen.
final class OnboardingFeel {
    /// The one switch for onboarding's sound. The haptics don't depend on it.
    private static let playsSound = true

    private var engine: CHHapticEngine?
    private var bell: AVAudioPlayer?
    /// The bell again, for ringing over itself.
    private var echo: AVAudioPlayer?
    private var notes: [AVAudioPlayer] = []
    private var notesTask: Task<Void, Never>?
    private var isStopped = false
    /// The knocks of a bell that is still swinging.
    private var swing: (any CHHapticPatternPlayer)?

    /// Gets the haptic engine and the bell ready, so the first strike is on time.
    /// The remaining notes wait until onboarding reaches a scene that plays them.
    func prepare() async {
        let needsBell = Self.playsSound && bell == nil
        async let bellData: Data? = needsBell ? await Chime.bellSound() : nil
        if CHHapticEngine.capabilitiesForHardware().supportsHaptics, engine == nil {
            engine = try? CHHapticEngine(audioSession: nil)
            engine?.playsHapticsOnly = true
            // Stops itself once onboarding has gone quiet; playing restarts it.
            engine?.isAutoShutdownEnabled = true
            try? await engine?.start()
        }
        guard let data = await bellData, !isStopped, bell == nil else { return }
        // Ambient: quiet when the phone is, and over the student's own music.
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        bell = player(data, volume: 0.5)
        echo = player(data, volume: 0.3)
    }

    /// Generates the musical notes off the main thread once a scene needs them.
    func prepareNotes() {
        guard Self.playsSound, !isStopped, notes.isEmpty, notesTask == nil else { return }
        notesTask = Task { [weak self] in
            let sounds = await Chime.noteSounds()
            guard let self, !Task.isCancelled, !self.isStopped, self.notes.isEmpty else { return }
            try? AVAudioSession.sharedInstance().setCategory(.ambient)
            self.notes = sounds.compactMap { self.player($0, volume: 0.32) }
            self.notesTask = nil
        }
    }

    private func player(_ data: Data, volume: Float) -> AVAudioPlayer? {
        let player = try? AVAudioPlayer(data: data, fileTypeHint: AVFileType.wav.rawValue)
        player?.volume = volume
        player?.prepareToPlay()
        return player
    }

    // MARK: - Moments

    /// One of the last three seconds before the bell: a knock, then a rumble
    /// that climbs higher each time.
    func countdown(_ index: Int) {
        let strength = 0.75 + 0.125 * Float(index)
        play([.hit(strength, sharpness: 0.35), .hit(strength * 0.7, sharpness: 0.1, at: 0.04)])
        play([.hum(0.30 + 0.20 * Float(index), sharpness: 0.1 + 0.1 * Float(index), at: 0.12, lasting: 0.62)],
             shape: [(0.12, 0), (0.74, 1)])
    }

    /// The bell itself: a hard strike with a long ring dying away under it.
    func strike() {
        ring(bell, volume: 0.5)
        play([.hit(1, sharpness: 0.65), .hit(1, sharpness: 0.15, at: 0.015), .hit(0.8, sharpness: 0.35, at: 0.10)])
        play([.hum(0.9, sharpness: 0.2, at: 0.02, lasting: 1.5)],
             shape: [(0.02, 1), (0.25, 0.75), (0.7, 0.35), (1.5, 0)])
    }

    /// The light leaving one picture for another, and settling into it.
    func turn() {
        play([.hum(0.65, sharpness: 0.15, lasting: 0.85)], shape: [(0, 0.1), (0.6, 1), (0.85, 0)])
        play([.hit(0.85, sharpness: 0.35, at: 0.86)])
    }

    /// The light drawing itself together, just before it strikes.
    func gather() {
        play([.hum(0.85, sharpness: 0.3, lasting: 0.55)], shape: [(0, 0.1), (0.55, 1)])
    }

    /// A class catching light: a flare, then its picture landing. Eight classes
    /// climb eight notes.
    func ignite(note index: Int) {
        play([.hit(0.7, sharpness: 0.7), .hit(1, sharpness: 0.4, at: 0.5)])
        play([.hum(0.6, sharpness: 0.3, at: 0.02, lasting: 0.48)], shape: [(0.02, 0.1), (0.46, 1), (0.5, 0)])
        chime(index)
    }

    /// One more thing taking its place, a note above the last.
    func arrive(note index: Int) {
        play([.hit(0.95, sharpness: 0.4), .hit(0.5, sharpness: 0.1, at: 0.05)])
        chime(index)
    }

    /// Something snapping into place.
    func snap() {
        play([.hit(0.9, sharpness: 0.4), .hit(0.5, sharpness: 0.1, at: 0.05)])
    }

    /// Moving from one thing to the next, as a finger or a tap does.
    func tick() {
        play([.hit(0.6, sharpness: 0.6)])
    }

    /// The beam reading the barcode, up to the moment it has.
    func scan(for duration: Double) {
        play([.hum(0.4, sharpness: 0.5, lasting: duration)], shape: [(0, 0.2), (duration * 0.9, 1), (duration, 0)])
    }

    /// Two quick knocks: it worked.
    func succeed() {
        play([.hit(0.7, sharpness: 0.6), .hit(1, sharpness: 0.7, at: 0.13)])
        chime(4)
    }

    /// A button going down, and coming back up.
    func press() {
        play([.hit(1, sharpness: 0.8), .hit(0.6, sharpness: 0.5, at: 0.13)])
    }

    /// One spoken word.
    func word() {
        play([.hit(0.4, sharpness: 0.3)])
    }

    /// The bell swinging to rest, with a knock each time its clapper meets it.
    /// The times are those of `glow` for `formBell` in OnboardingLight.metal.
    func swingBell() {
        let strengths: [Float] = [1, 0.8, 0.6, 0.42, 0.28]
        swing = play(strengths.enumerated().flatMap { index, strength -> [CHHapticEvent] in
            let time = 0.31 + 0.625 * Double(index)
            return [.hit(strength, sharpness: 0.6, at: time), .hum(strength * 0.5, sharpness: 0.2, at: time, lasting: 0.22)]
        })
        ring(bell, volume: 0.5, after: 0.31)
        ring(echo, volume: 0.3, after: 0.935)
    }

    /// Quiets a bell that is still swinging when its scene has gone.
    func hushBell() {
        try? swing?.stop(atTime: CHHapticTimeImmediate)
        swing = nil
        for player in [bell, echo] { player?.setVolume(0, fadeDuration: 0.4) }
    }

    /// Fades out what is still ringing, then lets the student's own audio have
    /// the session back.
    func stop() {
        isStopped = true
        notesTask?.cancel()
        notesTask = nil
        engine?.stop()
        guard Self.playsSound else { return }
        for player in [bell, echo] { player?.setVolume(0, fadeDuration: 0.6) }
        Task {
            try? await Task.sleep(for: .seconds(0.6))
            for player in [bell, echo] + notes { player?.stop() }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    // MARK: - Playing

    /// `shape` scales every event in the pattern as it plays, so what swells
    /// and what knocks go in separate ones.
    @discardableResult
    private func play(_ events: [CHHapticEvent], shape: [(time: Double, strength: Float)] = []) -> (any CHHapticPatternPlayer)? {
        let curves = shape.isEmpty ? [] : [CHHapticParameterCurve(
            parameterID: .hapticIntensityControl,
            controlPoints: shape.map { .init(relativeTime: $0.time, value: $0.strength) }, relativeTime: 0)]
        guard let engine, let pattern = try? CHHapticPattern(events: events, parameterCurves: curves),
              (try? engine.start()) != nil, let player = try? engine.makePlayer(with: pattern) else { return nil }
        try? player.start(atTime: CHHapticTimeImmediate)
        return player
    }

    private func ring(_ player: AVAudioPlayer?, volume: Float, after delay: Double = 0) {
        guard let player else { return }
        player.stop()
        player.volume = volume
        player.currentTime = 0
        player.play(atTime: player.deviceCurrentTime + delay)
    }

    /// A note by itself, with nothing to feel.
    func chime(_ index: Int) {
        if notes.isEmpty { prepareNotes() }
        guard notes.indices.contains(index) else { return }
        notes[index].currentTime = 0
        notes[index].play()
    }
}

private extension CHHapticEvent {
    static func hit(_ intensity: Float, sharpness: Float, at time: Double = 0) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient, parameters: [
            .init(parameterID: .hapticIntensity, value: intensity), .init(parameterID: .hapticSharpness, value: sharpness),
        ], relativeTime: time)
    }

    static func hum(_ intensity: Float, sharpness: Float, at time: Double = 0, lasting duration: Double) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticContinuous, parameters: [
            .init(parameterID: .hapticIntensity, value: intensity), .init(parameterID: .hapticSharpness, value: sharpness),
        ], relativeTime: time, duration: duration)
    }
}

/// Bells worked out from their tones, so the app ships no sound files: a warm
/// chord struck with felt, in a small room.
private nonisolated enum Chime {
    private static let sampleRate = 44_100.0

    /// One tone of a chord: when it comes in, and how long it takes to die away.
    private struct Tone {
        let pitch, level: Double
        var delay = 0.0
        let decay: Double
    }

    /// C major, spread over two octaves and rolled upwards.
    private static let bell = [
        Tone(pitch: 261.63, level: 1, decay: 1.5), Tone(pitch: 392.00, level: 0.62, delay: 0.018, decay: 1.3),
        Tone(pitch: 523.25, level: 0.42, delay: 0.036, decay: 1.1), Tone(pitch: 659.26, level: 0.24, delay: 0.060, decay: 0.9),
        Tone(pitch: 130.81, level: 0.35, decay: 1.2),
    ]
    /// A pentatonic climb from C5, where no two notes clash if they overlap.
    private static let pitches = [523.25, 587.33, 659.26, 783.99, 880.00, 1046.50, 1174.66, 1318.51]

    @concurrent static func bellSound() async -> Data {
        wave(bell, seconds: 4.5, attack: 0.022)
    }

    @concurrent static func noteSounds() async -> [Data] {
        pitches.map {
            // An octave below it, too, to keep the high ones round.
            wave([Tone(pitch: $0 / 2, level: 1, decay: 0.6), Tone(pitch: $0, level: 0.3, decay: 0.45)], seconds: 2, attack: 0.010)
        }
    }

    private static func wave(_ tones: [Tone], seconds: Double, attack: Double) -> Data {
        let count = Int(seconds * sampleRate)
        var samples = [Double](repeating: 0, count: count)
        for tone in tones {
            // Felt on metal leaves little above the tone itself.
            for (ratio, level, decay) in [(1.0, 1.0, 1.0), (2.0, 0.16, 0.55), (3.01, 0.05, 0.35)] {
                let turn = 2 * Double.pi * tone.pitch * ratio
                for index in Int(tone.delay * sampleRate)..<count {
                    let t = Double(index) / sampleRate - tone.delay
                    let rise = t < attack ? pow(sin(max(t, 0) / attack * .pi / 2), 2) : 1
                    // Two near-equal tones drift against each other, as a cast bell's do.
                    samples[index] += tone.level * level * exp(-t / (tone.decay * decay)) * rise
                        * (0.7 * sin(turn * t) + 0.3 * sin(turn * 1.0016 * t))
                }
            }
        }
        samples = inRoom(samples)
        let peak = samples.reduce(0) { max($0, abs($1)) }
        return wav(samples.enumerated().map { index, sample in
            // Eased out at the end, or it clicks.
            let fade = min((seconds - Double(index) / sampleRate) / 0.6, 1)
            return Int16(sample / peak * fade * 0.9 * Double(Int16.max))
        })
    }

    /// Adds four echoes that feed back on themselves, darker each time round.
    private static func inRoom(_ dry: [Double]) -> [Double] {
        var wet = dry
        for delay in [0.0297, 0.0371, 0.0411, 0.0437].map({ Int($0 * sampleRate) }) {
            var line = dry
            var dark = 0.0
            for index in delay..<dry.count {
                dark += 0.35 * (line[index - delay] - dark)
                line[index] += 0.76 * dark
                wet[index] += 0.16 * (line[index] - dry[index])
            }
        }
        return wet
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
