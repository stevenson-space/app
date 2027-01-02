import SwiftUI

/// Where the controls can be: they land in Control Center on a phone drawn in
/// light, travel to the Lock Screen's corners as it slides up, then go to the
/// Action button as it turns to show its side.
struct ControlsScene: View {
    private enum Screen: String, CaseIterable {
        case controlCenter = "Control Center", lockScreen = "Lock Screen", actionButton = "Action Button"
    }

    /// In the order of `ControlsPlace.rims`. The symbols are those of the
    /// controls in ScheduleWidgets.
    private enum Control: Int, CaseIterable {
        case studentID, schedule, lunch

        var symbol: String {
            switch self {
            case .studentID: "person.text.rectangle"
            case .schedule: "calendar.badge.clock"
            case .lunch: "fork.knife"
            }
        }
    }

    @Environment(AppModel.self) private var model
    @Environment(OnboardingFlow.self) private var flow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    @State private var screen = Screen.controlCenter
    /// How many of the controls have landed.
    @State private var landed = 0
    /// The one that is on the Action button.
    @State private var chosen = Control.studentID
    @State private var isTouched = false
    /// Whether a finger has moved the row on the Action button.
    @State private var isSwiped = false
    /// How many controls along a finger is holding that row.
    @State private var pull = 0.0
    /// Goes back to false however a swipe ends, even if the system cuts it off.
    @GestureState private var isSwiping = false

    /// How far apart the controls stand in the row, in stage units.
    private static let gap = 0.15

    private var place: ControlsPlace {
        switch screen {
        case .controlCenter: .controlCenter
        case .lockScreen: .lockScreen
        case .actionButton: .actionButton
        }
    }

    var body: some View {
        // On the Action button a finger moves the row, so the light stays as it is.
        OnboardingPage(height: 0.86, feelsTouch: screen != .actionButton) { metrics in
            // Worked out here, not again for every frame.
            let time = SampleClass(in: model)?.time
            TimelineView(.animation(paused: !flow.stage.controlsMotion.isMoving)) { _ in
                let light = flow.stage.controls
                ZStack {
                    phone(slide: light.slide, time: time, metrics: metrics)
                    ForEach(Control.allCases, id: \.self) { control in
                        self.control(control, rim: light.rims[control.rawValue], turn: light.turn, metrics: metrics)
                    }
                }
            }
            .foregroundStyle(.white)
            .contentShape(.rect)
            .gesture(rowSwipe(unit: metrics.unit), isEnabled: screen == .actionButton)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Example \(screen.rawValue)")
            .accessibilityValue(description)
        } words: {
            VStack(spacing: 18) {
                PhoneScreenPicker(selection: screen) { option in
                    isTouched = true
                    guard screen != option else { return }
                    flow.feel.tick()
                    show(option)
                }
                .arrives(after: 0.65)
                OnboardingWords(headline: headline,
                                detail: screen == .actionButton
                                    ? "If your iPhone has one, it can open your\nstudent ID, schedule or lunch menu."
                                    : "Controls for your student ID,\nschedule and lunch menu.",
                                // Not away from the choice that was just made.
                                takesFocus: !isTouched)
                    // A new headline comes in letter by letter, as a scene’s first one does.
                    .id(screen)
                    .transition(.asymmetric(insertion: .identity, removal: .opacity.animation(.easeOut(duration: 0.15))))
            }
        } actions: {
            Button("Continue") { flow.goOn() }
                .buttonStyle(OnboardingPrimaryButtonStyle())
                .arrives(after: 0.5)
        }
        .onChange(of: place, initial: true) { flow.stage.move(to: place) }
        .onChange(of: Int(row.rounded())) {
            if isSwiped { flow.feel.tick() }
        }
        .onChange(of: isSwiping) {
            // One that ended by itself has settled already.
            if !isSwiping { settle(on: chosen) }
        }
        .task(id: screen) { await play() }
    }

    private var headline: String {
        switch screen {
        case .controlCenter: "Right in\nControl Center."
        case .lockScreen: "Right on your\nLock Screen."
        case .actionButton: "Use your\nAction button."
        }
    }

    private var description: String {
        switch screen {
        case .controlCenter: "Student ID, Schedule and Lunch Menu, among your other controls."
        case .lockScreen: "Student ID and Schedule, in the bottom corners."
        case .actionButton: "On the left side of the phone, above the volume buttons. Hold it to show your student ID, or set it to Schedule or Lunch Menu instead."
        }
    }

    // MARK: - The controls

    /// One control, which goes wherever its rim of light goes.
    private func control(_ control: Control, rim: SIMD4<Float>, turn: Double, metrics: StageMetrics) -> some View {
        let unit = metrics.unit
        let opacity = switch screen {
        case .controlCenter: 1.0
        case .lockScreen: control == .lunch ? 0.0 : 1.0
        case .actionButton: 1 - 0.6 * min(abs(Double(control.rawValue) - row), 1)
        }
        return HStack(spacing: unit * 0.012) {
            Image(systemName: control.symbol)
                .font(.system(size: unit * 0.044, weight: .medium))
                .scaleEffect(CGFloat(min(rim.z, rim.w)) / 0.049 * (1 + 0.1 * turn))
                // As narrow as the phone's side looks.
                .scaleEffect(x: 1 - 0.13 * turn)
            // As on the wider size of a control, the only one with room for it.
            if screen == .controlCenter, control == .studentID {
                Text("Student\nID")
                    .font(.system(size: unit * 0.030, weight: .semibold))
                    .fixedSize()
                    .transition(.asymmetric(insertion: .opacity, removal: .opacity.animation(.easeOut(duration: 0.1))))
            }
        }
        .modifier(Landing(hasLanded: landed > control.rawValue, height: unit * 0.2))
        .opacity(opacity)
        // On the Action button they stand in a row, as in Settings, and the row
        // moves to put another one on it.
        .offset(x: -unit * Self.gap * row)
        .animation(reduceMotion ? nil : .snappy(duration: 0.45), value: chosen)
        .fadesInPlace(on: chosen)
        .fadesInPlace(on: place)
        // The button stands a little proud of the phone, which puts its face to
        // the left of where its light is.
        .position(metrics.point(CGFloat(rim.x) + turn * (Self.gap * CGFloat(control.rawValue) - 0.008), CGFloat(rim.y)))
    }

    /// Which control is on the Action button, or between which two a finger holds
    /// the row.
    private var row: Double { Double(chosen.rawValue) + pull }

    /// Moves the row with the finger, one control at a time.
    private func rowSwipe(unit: CGFloat) -> some Gesture {
        let step = unit * Self.gap
        // None before the first control or after the last.
        let reach = (chosen == Control.allCases.first ? 0.0 : -1)...(chosen == Control.allCases.last ? 0.0 : 1)
        return DragGesture()
            .updating($isSwiping) { _, isSwiping, _ in isSwiping = true }
            .onChanged { value in
                isSwiped = true
                // With Reduce Motion the row stays put until the finger lets go.
                guard !reduceMotion else { return }
                let moved = -value.translation.width / step
                let held = min(max(moved, reach.lowerBound), reach.upperBound)
                // It gives a little past the next one.
                pull = held + min(max((moved - held) * 0.1, -0.3), 0.3)
            }
            .onEnded { value in
                let predicted = (-value.predictedEndTranslation.width / step).rounded()
                let next = chosen.rawValue + Int(min(max(predicted, reach.lowerBound), reach.upperBound))
                settle(on: Control(rawValue: next) ?? chosen)
            }
    }

    private func settle(on control: Control) {
        withAnimation(.snappy(duration: 0.45)) {
            chosen = control
            pull = 0
        }
    }

    // MARK: - The phone

    /// What is on the phone around them. The Lock Screen's corners are at its
    /// foot, so the rest moves out of the way as the light slides up to it.
    private func phone(slide: Double, time: Date?, metrics: StageMetrics) -> some View {
        // With Reduce Motion each part is where it belongs, and fades.
        let distance = reduceMotion ? 0 : 0.45 * metrics.unit
        return ZStack {
            shown(controlCenter(metrics), on: .controlCenter)
                .offset(y: -slide * distance)
            shown(lockScreen(time: time, metrics: metrics), on: .lockScreen)
                .offset(y: (1 - slide) * distance)
        }
        .arrives(after: 0.6)
    }

    /// Gone before the controls pass over it, and back once they have.
    private func shown(_ content: some View, on screen: Screen) -> some View {
        let isShown = self.screen == screen
        let fade = isShown ? Animation.easeOut(duration: 0.3).delay(0.25) : .easeOut(duration: 0.15)
        return content
            .opacity(isShown ? 1 : 0)
            .animation(fade, value: isShown)
    }

    private func controlCenter(_ metrics: StageMetrics) -> some View {
        let unit = metrics.unit
        return ZStack {
            ForEach([-0.124, 0.124], id: \.self) { x in
                RoundedRectangle(cornerRadius: unit * 0.058, style: .continuous)
                    .fill(.white.opacity(0.10))
                    .frame(width: unit * 0.230, height: unit * 0.230)
                    .position(metrics.point(x, 0.186))
            }
            ForEach(Array(["airplane", "wifi", "antenna.radiowaves.left.and.right", "personalhotspot"].enumerated()), id: \.element) { index, symbol in
                other(symbol, metrics: metrics)
                    .position(metrics.point(index.isMultiple(of: 2) ? -0.176 : -0.072, index < 2 ? 0.238 : 0.134))
            }
            HStack(spacing: unit * 0.026) {
                ForEach(["backward.fill", "play.fill", "forward.fill"], id: \.self) { Image(systemName: $0) }
            }
            .font(.system(size: unit * 0.030))
            .foregroundStyle(.white.opacity(0.45))
            .position(metrics.point(0.124, 0.150))
            ForEach(Array(["flashlight.off.fill", "timer", "sun.max.fill", "speaker.wave.2.fill"].enumerated()), id: \.element) { index, symbol in
                other(symbol, metrics: metrics)
                    .opacity(0.6)
                    .position(metrics.point(-0.186 + 0.124 * CGFloat(index), -0.124))
            }
        }
    }

    /// One of the phone's own controls.
    private func other(_ symbol: String, metrics: StageMetrics) -> some View {
        Image(systemName: symbol)
            .font(.system(size: metrics.unit * 0.034))
            .foregroundStyle(.white.opacity(0.45))
            .frame(width: metrics.unit * 0.090, height: metrics.unit * 0.090)
            .background(.white.opacity(0.10), in: .circle)
    }

    private func lockScreen(time: Date?, metrics: StageMetrics) -> some View {
        let unit = metrics.unit
        return ZStack {
            if let time {
                PhoneClock(time: time, metrics: metrics)
            }
            Capsule()
                .fill(.white.opacity(0.5))
                .frame(width: unit * 0.20, height: unit * 0.008)
                .position(metrics.point(0, -0.338))
        }
    }

    // MARK: - Showing where they go

    private func show(_ next: Screen) {
        withAnimation(.easeOut(duration: 0.25)) {
            screen = next
            chosen = .studentID
            pull = 0
            isSwiped = false
            landed = Control.allCases.count
        }
    }

    /// Plays the screen, then goes on to the next one by itself, unless a finger
    /// has taken over.
    private func play() async {
        guard !voiceOver else {
            return landed = Control.allCases.count
        }
        switch screen {
        case .controlCenter:
            for index in landed..<Control.allCases.count {
                // The first waits for the phone to form.
                guard await pause(index == 0 ? 1.15 : 0.3) else { return }
                withAnimation(.spring(duration: 0.5, bounce: 0.3)) { landed = index + 1 }
                guard await pause(0.14) else { return }
                flow.feel.arrive(note: index)
            }
        case .lockScreen:
            for index in 0..<2 {
                guard await pause(index == 0 ? 0.5 : 0.3) else { return }
                flow.feel.chime(3 + index)
            }
        case .actionButton:
            guard await pause(1.3), !isSwiped else { return }
            flow.feel.press()
            flow.stage.press(true)
            let button = place.rims[0]
            flow.stage.pulse(from: button.x, button.y)
            guard await pause(0.45) else { return }
            flow.stage.press(false)
            flow.feel.arrive(note: 5)
            // Then through the others, and back, until a finger takes over.
            for control in [Control.schedule, .lunch, .studentID] {
                guard await pause(1.3), !isSwiped else { return }
                chosen = control
                flow.feel.tick()
            }
        }
        guard !isTouched, let index = Screen.allCases.firstIndex(of: screen), index + 1 < Screen.allCases.count,
              await pause(2.4), !isTouched else { return }
        show(Screen.allCases[index + 1])
    }

    /// Whether to go on after waiting.
    private func pause(_ seconds: Double) async -> Bool {
        try? await Task.sleep(for: .seconds(seconds))
        return flow.canPlay(.controls)
    }
}
