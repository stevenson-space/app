import SwiftUI
import simd

/// What the light can form.
nonisolated enum LightForm: Hashable, Sendable {
    /// Scattered through the room.
    case dust
    /// Gathered to one bright grain, ready to be struck.
    case point
    case digit(String)
    case ring, day, code, lunch, world
    /// The barcode, once it has been read.
    case tick
    case emoji(String)
    case phone, controls, voice, bell, tiles

    /// Matches `Form` in OnboardingLight.metal.
    var index: Float {
        switch self {
        case .dust: 0
        case .point: 1
        case .digit, .tick: 2
        case .ring: 3
        case .day: 4
        case .code: 5
        case .lunch: 6
        case .world: 7
        case .emoji: 8
        case .phone: 9
        case .controls: 10
        case .voice: 11
        case .bell: 12
        case .tiles: 13
        }
    }

    /// What has to be drawn and sampled before the light can take this form.
    var glyph: Glyph? {
        switch self {
        case .digit(let text): Glyph(text: text, kind: .digit)
        case .tick: Glyph(text: "", kind: .tick)
        case .emoji(let text): Glyph(text: text, kind: .emoji)
        case .bell: Glyph(text: "bell.fill", kind: .symbol)
        default: nil
        }
    }

    struct Glyph: Hashable {
        enum Kind { case digit, tick, emoji, symbol }

        let text: String
        let kind: Kind
    }

    /// How far the camera swings round it. The flat ones read best face on.
    fileprivate var sway: (yaw: Double, pitch: Double) {
        switch self {
        case .day: (0.35, 0.6)
        case .phone: (0.45, 0.4)
        case .bell, .voice: (0.6, 0.4)
        // These have labels laid over the light, which have to stay on it.
        case .lunch, .controls, .tiles: (0.1, 0.12)
        case .digit, .tick, .point: (0.5, 0.5)
        default: (1, 1)
        }
    }
}

/// Where on a phone the controls are, as rims of light.
nonisolated enum ControlsPlace {
    case controlCenter, lockScreen
    /// On a phone that has turned to show its side. The light of all three goes
    /// to the button.
    case actionButton

    /// Student ID, Schedule and Lunch Menu: the centre, then half the width and
    /// half the height. One with no size isn't there.
    var rims: [SIMD4<Float>] {
        switch self {
        case .controlCenter:
            [SIMD4(-0.124, 0, 0.111, 0.049), SIMD4(0.062, 0, 0.049, 0.049), SIMD4(0.186, 0, 0.049, 0.049)]
        case .lockScreen:
            [SIMD4(-0.195, -0.265, 0.062, 0.062), SIMD4(0.195, -0.265, 0.062, 0.062), SIMD4(0.195, -0.265, 0, 0)]
        case .actionButton:
            Array(repeating: SIMD4(-0.17, 0, 0.047, 0.098), count: 3)
        }
    }

    /// Which end of the phone shows: 0 for its head, 1 for its foot.
    var slide: Double { self == .lockScreen ? 1 : 0 }

    /// Whether the phone has turned its side to us.
    var turn: Double { self == .actionButton ? 1 : 0 }
}

/// One bell schedule as the day's curtains of light.
struct LightDay: Equatable {
    /// Each period's start and end, in stage units, and how tall it stands.
    var segments: [SIMD4<Float>]
    var color: SIMD3<Float>
}

/// Mirrors `Uniforms` in OnboardingLight.metal, which says what each is.
struct LightUniforms {
    var view = SIMD4<Float>()
    var stage = SIMD4<Float>()
    var camera = SIMD4<Float>()
    var morph = SIMD4<Float>()
    var ring = SIMD4<Float>()
    var ringTint = SIMD4<Float>()
    var day = SIMD4<Float>()
    var dayFrom = SIMD4<Float>()
    var dayTo = SIMD4<Float>()
    var code = SIMD4<Float>()
    var lunch = SIMD4<Float>()
    var lunchHalf = SIMD4<Float>()
    var pulse = SIMD4<Float>()
    var voice = SIMD4<Float>()
    var touch = SIMD4<Float>()
    var fade = SIMD4<Float>()
    var phone = SIMD4<Float>()
    var controls = (SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>())
    var bars = SIMD4<UInt32>()
}

/// Directs the light. Scenes say what it should be; the stage works out how it
/// gets there, one frame at a time, on its own clock, so a morph can be hurried,
/// sent back, or sent somewhere else part-way.
final class LightStage {
    /// Stage units to the edge of the ring, for placing it on Home's dial.
    static let ringRadius = 0.285

    /// Tracks whether a group of springs is currently moving, so SwiftUI
    /// overlays only run their animation timelines while they have motion to follow.
    @Observable
    final class Motion {
        fileprivate(set) var isMoving = false

        fileprivate func set(_ moving: Bool) {
            if isMoving != moving { isMoving = moving }
        }
    }

    let placementMotion = Motion()
    let controlsMotion = Motion()

    private static let placementTolerance = 0.05
    private static let controlsTolerance = 0.0002

    /// Where the finger is, in the light's own coordinates.
    private(set) var touch: CGPoint?
    /// Whether the light is sharing the screen with Home beneath it.
    private(set) var isLanding = false
    /// Reduce Motion: nothing travels, turns or grows. A picture that changes
    /// fades out where it was as the new one fades in where it will be.
    var isCalm = false {
        didSet { (drawn, leaving) = (nil, nil) }
    }
    /// Whether the light has gone, with nothing more to draw.
    private(set) var isOut = false
    /// Draws and samples a glyph before the light forms it. Set by the renderer.
    var sampleGlyph: ((LightForm.Glyph) async -> Void)?

    // MARK: Pictures

    /// A change from one picture to another, 0 to 1. A new one that arrives
    /// part-way waits for this one to hurry up and finish.
    private struct Morph<Picture: Equatable> {
        var from: Picture
        var to: Picture
        var progress = 1.0
        var goal = 1.0
        var duration = 1.0
        var next: (picture: Picture, duration: Double)?
        /// Goes up each time a change begins.
        var changes = 0
        /// What it will be once everything asked for has happened.
        var last: Picture { next?.picture ?? (goal == 0 ? from : to) }

        mutating func show(_ picture: Picture, over duration: Double) {
            if progress >= 1 {
                next = nil
                goal = 1
                guard picture != to else { return }
                begin(picture, over: duration)
            } else if picture == to {
                (goal, next) = (1, nil)
            } else if picture == from {
                (goal, next) = (0, nil)
            } else {
                next = (picture, duration)
            }
        }

        /// Also from a picture to itself, when something else about it changes.
        mutating func begin(_ picture: Picture, over duration: Double) {
            (from, to, progress) = (to, picture, 0)
            self.duration = duration
            changes += 1
        }

        mutating func cut(to picture: Picture) {
            self = Morph(from: picture, to: picture)
        }

        mutating func advance(by delta: Double) {
            guard progress < 1 else { return }
            let pace = delta / max(next == nil ? duration : min(duration, 0.35), 0.001)
                // Quick off the mark, so a tap is answered at once.
                * (0.55 + 1.35 * (goal == 1 ? 1 - progress : progress))
            progress = goal == 1 ? min(progress + pace, 1) : max(progress - pace, 0)
            if progress == 0, goal == 0 { (to, progress) = (from, 1) }
            guard progress >= 1 else { return }
            (from, progress, goal) = (to, 1, 1)
            if let next {
                self.next = nil
                show(next.picture, over: next.duration)
            }
        }
    }

    /// A number that follows its target on a spring.
    private struct Sprung {
        var value: Double
        var target: Double
        var velocity = 0.0
        var spring: Spring

        init(_ value: Double, duration: Double, bounce: Double = 0) {
            self.value = value
            target = value
            spring = Spring(duration: duration, bounce: bounce)
        }

        mutating func snap(to target: Double) {
            (value, self.target, velocity) = (target, target, 0)
        }

        mutating func advance(by delta: Double, settlingAt tolerance: Double? = nil) {
            guard value != target || velocity != 0 else { return }
            spring.update(value: &value, velocity: &velocity, target: target, deltaTime: delta)
            if let tolerance { settle(within: tolerance) }
        }

        mutating func settle(within tolerance: Double) {
            if isSettled(within: tolerance) { snap(to: target) }
        }

        func isSettled(within tolerance: Double) -> Bool {
            abs(value - target) <= tolerance && abs(velocity) <= tolerance * 10
        }
    }

    private var requested = LightForm.dust
    private var form = Morph(from: LightForm.dust, to: .dust)
    private var day = Morph(from: LightDay(segments: [.zero], color: .one), to: LightDay(segments: [.zero], color: .one))

    /// All that a frame is drawn from.
    struct Look {
        var uniforms: LightUniforms
        /// Twelve segments for the day it was, then twelve for the day it will be.
        var segments: [SIMD4<Float>]
    }

    /// The last frame, and what is fading out. Only kept for Reduce Motion.
    private var drawn: Look?
    private var leaving: Look?
    private var changesSeen = 0

    private var time = 0.0
    /// What the light drifts by, slower with Reduce Motion.
    private var clock = 0.0
    private var lastFrame: CFTimeInterval?
    private var struckAt: Double?
    private var litAt: Double?
    private var swungAt: Double?
    private var pulsedAt: Double?
    private var pulsePoint = SIMD2<Float>()
    private var pulseForm = LightForm.dust
    private var swungBellAt: Double?

    private var centerX = Sprung(0, duration: 0.7)
    private var centerY = Sprung(0, duration: 0.7)
    private var unit = Sprung(0, duration: 0.7)
    private var darkBelow = Sprung(0, duration: 0.7)
    private var hasFrame = false

    private var light = Sprung(1, duration: 0.6)
    private var stars = Sprung(1, duration: 0.9)
    private var darkness = Sprung(1, duration: 0.6)
    private var ringTintMix = Sprung(0, duration: 0.9)
    private var ringTint = SIMD3<Float>(repeating: 1)
    private var ringProgress = Sprung(0, duration: 1.6)
    private var ringSpan: (start: Date, end: Date)?
    private var focus = Sprung(0, duration: 0.25)
    private var picked = Sprung(0, duration: 0.35)
    private var scan = Sprung(0, duration: 0.3)
    /// Where the beam is in its sweep, as an angle.
    private var scanPhase = 0.0
    private var lunch = [Sprung](repeating: Sprung(0, duration: 0.9, bounce: 0.12), count: 3)
    private var split = Sprung(0, duration: 0.7, bounce: 0.2)
    private var litHalf: Float = 0
    private var loudness = Sprung(0, duration: 0.3)
    private var answer = Sprung(0, duration: 0.6)
    private var slide = Sprung(0, duration: 0.65)
    private var turn = Sprung(0, duration: 0.9)
    private var press = Sprung(0, duration: 0.25)
    private var rims = ControlsPlace.controlCenter.rims.map { rim in
        (0..<4).map { Sprung(Double(rim[$0]), duration: 0.65) }
    }
    private var touchPoint = CGPoint.zero
    private var push = Sprung(0, duration: 0.45)
    private var tilt = SIMD2<Double>()

    // MARK: - Direction

    /// Where the light should stand, in the light view's points.
    func place(in rect: CGRect, unit: CGFloat, darkBelow: CGFloat?) {
        guard rect.width > 0, rect.height > 0, !isLanding else { return }
        centerX.target = rect.midX
        centerY.target = rect.midY
        self.unit.target = unit
        darkness.target = darkBelow == nil ? 0 : 1
        if let darkBelow { self.darkBelow.target = darkBelow }
        if !hasFrame {
            hasFrame = true
            for path in [\LightStage.centerX, \.centerY, \.unit, \.darkBelow, \.darkness] {
                self[keyPath: path].snap(to: self[keyPath: path].target)
            }
        }
        updatePlacementMotion()
    }

    func show(_ form: LightForm, over duration: Double = 1.15) {
        // The beam starts its first pass from the top.
        if form == .code, requested != .code { scanPhase = .pi }
        if form == .controls, self.form.from != form, self.form.to != form { move(to: .controlCenter, atOnce: true) }
        requested = form
        guard let glyph = form.glyph, let sampleGlyph else {
            self.form.show(form, over: duration)
            return
        }
        Task {
            await sampleGlyph(glyph)
            // Something else may have been asked for while it was being drawn.
            guard requested == form else { return }
            self.form.show(form, over: duration)
        }
    }

    /// Rings the bell: whatever the light was gathered to bursts into the ring.
    func strike() {
        requested = .ring
        ringProgress.snap(to: 0)
        if isCalm {
            // It flares up instead of flying open.
            form.show(.ring, over: 0.9)
            light.snap(to: 1.6)
            light.target = 1
        } else {
            form.cut(to: .ring)
            struckAt = time
        }
    }

    /// The stretch of time the ring is counting down.
    func setRing(from start: Date, to end: Date) {
        ringSpan = (start, end)
    }

    func show(_ day: LightDay) {
        self.day.show(day, over: 1)
    }

    /// Picks out one period of the day.
    func pick(segment: Int?) {
        if let segment {
            if picked.target == 0 { focus.snap(to: Double(segment)) }
            focus.target = Double(segment)
        }
        picked.target = segment == nil ? 0 : 1
    }

    /// Which of 4th, 5th and 6th is lunch, and which half of it: -1 for A, 1
    /// for B, nil for all of it.
    func setLunch(period: Int?, half: Float?) {
        for index in lunch.indices { lunch[index].target = period == index + 4 ? 1 : 0 }
        if let half { litHalf = half }
        split.target = half == nil ? 0 : 1
    }

    /// Sends out the wave of a class lighting up. Its picture starts to turn
    /// then too, but one that takes over from another goes on from where that was.
    func ignite() {
        litAt = time
        if form.to.glyph?.kind != .emoji { swungAt = time }
    }

    /// Sends a ripple out through the light, from a place in stage units.
    func pulse(from x: Float, _ y: Float) {
        pulsedAt = time
        pulsePoint = SIMD2(x, y)
        pulseForm = form.to
    }

    /// How loudly the voice speaks, and whether it is the one that answers.
    func speak(_ loudness: Double, answering: Bool) {
        self.loudness.target = loudness
        answer.target = answering ? 1 : 0
    }

    /// Takes the controls to another place on the phone. Each time the light
    /// comes to them, they are back in Control Center.
    func move(to place: ControlsPlace, atOnce: Bool = false) {
        slide.target = place.slide
        turn.target = place.turn
        press.target = 0
        for (index, rim) in place.rims.enumerated() {
            for axis in 0..<4 { rims[index][axis].target = Double(rim[axis]) }
        }
        guard atOnce else {
            updateControlsMotion()
            return
        }
        slide.snap(to: slide.target)
        turn.snap(to: turn.target)
        press.snap(to: 0)
        for index in rims.indices {
            for axis in 0..<4 { rims[index][axis].snap(to: rims[index][axis].target) }
        }
        updateControlsMotion()
    }

    /// Where the controls are on their way to that place, for what is laid over
    /// them: a second spring of the scene's own would fall behind the light's.
    var controls: (rims: [SIMD4<Float>], slide: Double, turn: Double) {
        (rims.map { rim in
            SIMD4(Float(rim[0].value), Float(rim[1].value), Float(max(rim[2].value, 0)), Float(max(rim[3].value, 0)))
        }, slide.value, turn.value)
    }

    /// Presses the Action button, or lets it go.
    func press(_ isPressed: Bool) {
        press.target = isPressed ? 1 : 0
    }

    /// Sets the bell swinging.
    func swingBell() {
        swungBellAt = time
    }

    /// A place in stage units, in the light view's points.
    func point(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: centerX.value + x * unit.value, y: centerY.value - y * unit.value)
    }

    func setTouch(_ point: CGPoint?) {
        touch = point
        if let point { touchPoint = point }
        push.target = point == nil ? 0 : 1
    }

    /// Drifts to where the last bell will be struck.
    func approach(_ dial: CGRect) {
        centerX.target = dial.midX
        centerY.target = dial.midY
        updatePlacementMotion()
    }

    /// Strikes the bell for the last time, on Home's own dial when it has one,
    /// and lets its wave clear the dark from over Home.
    func land(on dial: CGRect?, tint: SIMD3<Float>) {
        isLanding = true
        darkness.target = 0
        stars.target = 0
        setTouch(nil)
        if let dial {
            centerX.snap(to: dial.midX)
            centerY.snap(to: dial.midY)
            unit.snap(to: dial.width / 2 / Self.ringRadius)
            ringTint = tint
        }
        updatePlacementMotion()
        strike()
        ringTintMix.target = dial == nil ? 0 : 1
        // With Reduce Motion the ring stays until everything fades to Home.
        if dial == nil, !isCalm { light.target = 0 }
    }

    /// Stops the light for good, once it has faded from the screen.
    func putOut() {
        isOut = true
    }

    // MARK: - A frame

    /// Tilt from Core Motion, -1 to 1, or nil where there is none.
    func advance(to now: CFTimeInterval, tilt newTilt: SIMD2<Double>?) {
        let delta = min(max(now - (lastFrame ?? now), 0), 0.05)
        lastFrame = now
        time += delta
        clock += isCalm ? delta * 0.4 : delta

        let isGoingBack = form.goal == 0
        form.advance(by: delta)
        if isGoingBack, form.goal == 1 { drawn = leaving }

        if let ringSpan {
            // One with no length fills up, over a second. With Reduce Motion it is full.
            let total = max(ringSpan.end.timeIntervalSince(ringSpan.start), isCalm ? 0.001 : 1)
            ringProgress.target = min(max(Date().timeIntervalSince(ringSpan.start) / total, 0), 1)
        }
        // The beam sweeps by itself until a finger takes it, then carries on
        // from there, the way the finger was going.
        if let touch, form.to == .code, form.progress > 0.5, unit.value > 0 {
            let height = min(max((centerY.value - touch.y) / unit.value, -0.19), 0.19)
            let phase = acos(min(max(-height / 0.17, -1), 1))
            if height != scan.target { scanPhase = height > scan.target ? phase : -phase }
            scan.target = height
        } else if !isCalm {
            scanPhase += delta * 1.3
            scan.target = -0.17 * cos(scanPhase)
        }
        for path in Self.springs { self[keyPath: path].advance(by: delta) }
        if isCalm {
            jump()
        } else {
            day.advance(by: delta)
            for path in Self.places { self[keyPath: path].advance(by: delta) }
            for index in lunch.indices { lunch[index].advance(by: delta) }
            for index in rims.indices {
                for axis in 0..<4 { rims[index][axis].advance(by: delta, settlingAt: Self.controlsTolerance) }
            }
            for path in [\LightStage.centerX, \.centerY, \.unit] { self[keyPath: path].settle(within: Self.placementTolerance) }
            for path in [\LightStage.slide, \.turn] { self[keyPath: path].settle(within: Self.controlsTolerance) }
        }
        updatePlacementMotion()
        updateControlsMotion()
        if let newTilt { tilt += (newTilt - tilt) * min(delta * 6, 1) }
    }

    private func updatePlacementMotion() {
        let moving = !centerX.isSettled(within: Self.placementTolerance)
            || !centerY.isSettled(within: Self.placementTolerance)
            || !unit.isSettled(within: Self.placementTolerance)
        placementMotion.set(moving)
    }

    private func updateControlsMotion() {
        let moving = !slide.isSettled(within: Self.controlsTolerance)
            || !turn.isSettled(within: Self.controlsTolerance)
            || rims.contains { rim in rim.contains { !$0.isSettled(within: Self.controlsTolerance) } }
        controlsMotion.set(moving)
    }

    /// Reduce Motion: puts whatever would have travelled where it was going, and
    /// lets how it looked before fade out. It waits for a picture that is still
    /// on its way in or out to be gone.
    private func jump() {
        guard requested == form.to else { return }
        var isMoved = day.progress < 1
        day.cut(to: day.last)
        for path in Self.places {
            // Less than half a point isn't worth a fade.
            isMoved = isMoved || abs(self[keyPath: path].target - self[keyPath: path].value) > 0.5
            self[keyPath: path].snap(to: self[keyPath: path].target)
        }
        for index in lunch.indices where lunch[index].value != lunch[index].target {
            lunch[index].snap(to: lunch[index].target)
            isMoved = true
        }
        for index in rims.indices {
            for axis in 0..<4 where rims[index][axis].value != rims[index][axis].target {
                rims[index][axis].snap(to: rims[index][axis].target)
                isMoved = true
            }
        }
        // One that is still coming in just comes in there instead.
        if isMoved, form.progress > 0.6 { form.begin(form.to, over: 0.7) }
    }

    /// What moves the light, or changes its shape.
    private static let places: [ReferenceWritableKeyPath<LightStage, Sprung>] = [
        \.centerX, \.centerY, \.unit, \.ringTintMix, \.ringProgress, \.split, \.slide, \.turn,
    ]
    /// What only changes how it shines, or follows a finger.
    private static let springs: [ReferenceWritableKeyPath<LightStage, Sprung>] = [
        \.darkBelow, \.light, \.stars, \.darkness, \.focus, \.picked, \.scan, \.loudness, \.answer, \.push, \.press,
    ]

    var fromGlyph: LightForm.Glyph? { form.from.glyph }
    var toGlyph: LightForm.Glyph? { form.to.glyph }

    /// What to draw, and what is fading out as it comes in: the same thing,
    /// except with Reduce Motion.
    func looks(size: CGSize, scale: Double, brightness: Double) -> (now: Look, leaving: Look) {
        let now = Look(uniforms: uniforms(size: size, scale: scale, brightness: brightness), segments: segments)
        guard isCalm else { return (now, now) }
        if changesSeen != form.changes {
            changesSeen = form.changes
            leaving = drawn
        }
        // A picture that is interrupted leaves from as bright as it had become.
        // Before it was given a place there was none.
        drawn = hasFrame ? now : nil
        drawn?.uniforms.ring.w *= Float(form.progress)
        guard var leaving else { return (now, now) }
        // It goes on shimmering, and still feels a pulse.
        leaving.uniforms.view.z = now.uniforms.view.z
        leaving.uniforms.pulse = now.uniforms.pulse
        return (now, leaving)
    }

    private var segments: [SIMD4<Float>] {
        [day.from, day.to].flatMap { day in
            (0..<12).map { day.segments.indices.contains($0) ? day.segments[$0] : .zero }
        }
    }

    private func uniforms(size: CGSize, scale: Double, brightness: Double) -> LightUniforms {
        let progress = form.progress
        let turned = isCalm ? 1 : progress
        let sway = (yaw: form.from.sway.yaw + (form.to.sway.yaw - form.from.sway.yaw) * turned,
                    pitch: form.from.sway.pitch + (form.to.sway.pitch - form.from.sway.pitch) * turned)
        // Home's dial is flat, so the ring turns to face it.
        let swing = isLanding ? 1 - ringTintMix.value : 1
        let yaw = (isCalm ? 0.10 : 0.26 * sin(time * 0.62 + 0.4) + 0.30 * tilt.x) * sway.yaw * swing
        let pitch = (isCalm ? 0.05 : 0.13 * cos(time * 0.5) + 0.22 * tilt.y) * sway.pitch * swing
        let unitPixels = unit.value * scale

        var uniforms = LightUniforms()
        uniforms.view = SIMD4(Float(size.width), Float(size.height), Float(clock), Float(unitPixels / 888 * 1.35))
        uniforms.stage = SIMD4(Float(centerX.value * scale), Float(centerY.value * scale), Float(max(unitPixels, 1)), Float(brightness))
        uniforms.camera = SIMD4(Float(yaw), Float(pitch), isCalm ? 1 : 0, 0)
        uniforms.morph = SIMD4(form.from.index, form.to.index, Float(progress), Float(max(stars.value, 0)))
        uniforms.ring = SIMD4(Float(min(max(ringProgress.value, 0), 1)), Float(since(struckAt) ?? 100),
                              Float(min(max(ringTintMix.value, 0), 1)), Float(max(light.value, 0)))
        uniforms.ringTint = SIMD4(ringTint, 0)
        uniforms.day = SIMD4(Float(day.from.segments.count), Float(day.to.segments.count), Float(day.progress), Float(focus.value))
        uniforms.dayFrom = SIMD4(day.from.color, Float(min(max(picked.value, 0), 1)))
        uniforms.dayTo = SIMD4(day.to.color, 0)
        uniforms.code.x = Float(scan.value)
        let chosen = lunch.map { Float(max($0.value, 0)) }
        uniforms.lunch = SIMD4(chosen[0], chosen[1], chosen[2], Float(max(split.value, 0)))
        uniforms.lunchHalf = SIMD4(litHalf, Float(since(litAt) ?? -1), 0, Float(time - (swungAt ?? 0)))
        uniforms.pulse = SIMD4(pulsePoint.x, pulsePoint.y, Float(since(pulsedAt) ?? -1), Float(pulseForm.index))
        uniforms.voice = SIMD4(Float(max(loudness.value, 0)), Float(min(max(answer.value, 0), 1)),
                               Float(since(swungBellAt) ?? -1), 0)
        uniforms.touch = SIMD4(Float(touchPoint.x * scale), Float(touchPoint.y * scale), Float(max(push.value, 0)),
                               Float(max(unitPixels * 0.17, 1)))
        let dark = darkBelow.value * scale
        uniforms.fade = SIMD4(Float(dark - 0.10 * unitPixels), Float(dark + 0.16 * unitPixels),
                              Float(min(max(darkness.value, 0), 1)), Float(revealRadius(size: size, scale: scale)))
        // It sways about its button, more than a flat phone does.
        let phoneSway = isCalm ? 0 : 0.07 * sin(time * 0.7) + 0.20 * tilt.x
        uniforms.phone = SIMD4(Float(slide.value), Float(turn.value), Float(max(press.value, 0)), Float(phoneSway))
        let rims = controls.rims
        uniforms.controls = (rims[0], rims[1], rims[2])
        uniforms.bars = Self.bars
        return uniforms
    }

    private func since(_ moment: Double?) -> Double? {
        moment.map { time - $0 }
    }

    /// How far the last bell's wave has cleared the dark, in pixels.
    private func revealRadius(size: CGSize, scale: Double) -> Double {
        guard isLanding, !isCalm, let since = since(struckAt) else { return -1 }
        let x = max(centerX.value, size.width / scale - centerX.value)
        let y = max(centerY.value, size.height / scale - centerY.value)
        let reach = hypot(x, y) + 0.3 * unit.value
        return reach * pow(min(since / 1.25, 1), 1.7) * scale
    }

    /// Bars and gaps one or two modules wide. Made up: it encodes nothing.
    private static let bars: SIMD4<UInt32> = {
        var bars = SIMD4<UInt32>()
        var state = 41
        func next() -> Int {
            state = state * 16807 % 2_147_483_647
            return state
        }
        var module = 0
        while module < 95 {
            var roll = next()
            for _ in 0..<(1 + (roll % 5 > 2 ? 1 : 0) + (roll % 11 > 8 ? 1 : 0)) where module < 95 {
                bars[module / 32] |= 1 << UInt32(module % 32)
                module += 1
            }
            roll = next()
            module += 1 + (roll % 5 > 2 ? 1 : 0)
        }
        return bars
    }()
}
