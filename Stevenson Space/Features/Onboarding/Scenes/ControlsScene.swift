import ScheduleKit
import SwiftUI

/// The three controls, as buttons of light. Pressing one bursts all of them
/// into what it opens, and they gather again. Until one is touched, the scene
/// presses each of them once itself.
struct ControlsScene: View {
    /// In the order they stand. The names and symbols are those of the controls
    /// in ScheduleWidgets.
    private enum Control: CaseIterable {
        case studentID, schedule, lunch

        var title: String {
            switch self {
            case .studentID: "Student ID"
            case .schedule: "Schedule"
            case .lunch: "Lunch Menu"
            }
        }

        var symbol: String {
            switch self {
            case .studentID: "person.text.rectangle"
            case .schedule: "calendar.badge.clock"
            case .lunch: "fork.knife"
            }
        }

        var form: LightForm {
            switch self {
            case .studentID: .code
            case .schedule: .ring
            case .lunch: .emoji(ScheduleStyle.emoji(for: .lunch, name: nil))
            }
        }

        /// For VoiceOver, which can't see the light.
        var opens: String {
            switch self {
            case .studentID: "Opens your ID barcode, ready to scan"
            case .schedule: "Opens today’s schedule"
            case .lunch: "Opens today’s lunch menu"
            }
        }

        /// Matches `controls` in OnboardingLight.metal.
        var x: CGFloat {
            switch self {
            case .studentID: -0.285
            case .schedule: 0
            case .lunch: 0.285
            }
        }
    }

    @Environment(AppModel.self) private var model
    @Environment(OnboardingFlow.self) private var flow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    @State private var pressed: Control?
    /// The one whose screen the light has become.
    @State private var opened: Control?
    @State private var run: Task<Void, Never>?

    var body: some View {
        // As tall as the ring that one of them opens.
        OnboardingPage(height: RingScene.height) { metrics in
            ZStack {
                ForEach(Control.allCases, id: \.self) { button($0, metrics: metrics) }
                    .opacity(opened == nil ? 1 : 0)
                    // Back once the light has gathered into the buttons again.
                    .animation(opened == nil ? .easeOut(duration: 0.3).delay(0.4) : .easeOut(duration: 0.2), value: opened)
                    .allowsHitTesting(opened == nil)
                    .arrives(after: 0.6)
                if let opened {
                    screen(opened, metrics: metrics)
                        .transition(.opacity)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(.white)
        } words: {
            OnboardingWords(headline: "One press,\nand it’s open.",
                            detail: "Add controls to Control Center,\nyour Lock Screen or the Action button.")
        } actions: {
            Button("Continue") { flow.go(to: .siri) }
                .buttonStyle(OnboardingPrimaryButtonStyle())
                .arrives(after: 0.5)
        }
        .onAppear {
            guard !reduceMotion, !voiceOver else { return }
            run = Task {
                try? await Task.sleep(for: .seconds(1.5))
                for control in Control.allCases {
                    await press(control)
                    try? await Task.sleep(for: .seconds(1.1))
                }
            }
        }
        .onChange(of: flow.drag != 0) {
            // A page being turned, or let go, takes the light back to the buttons.
            if flow.drag != 0 { opened = nil }
        }
        .onDisappear { run?.cancel() }
    }

    private func button(_ control: Control, metrics: StageMetrics) -> some View {
        let unit = metrics.unit
        return Button {
            // VoiceOver reads what it opens, and would lose its place if the
            // button went away.
            guard !voiceOver else { return flow.feel.press() }
            run?.cancel()
            run = Task { await press(control) }
        } label: {
            Image(systemName: control.symbol)
                .font(.system(size: unit * 0.072, weight: .medium))
                .frame(width: unit * 0.224, height: unit * 0.224)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .scaleEffect(pressed == control ? 0.8 : 1)
        .position(metrics.point(control.x, 0))
        .overlay {
            Text(control.title)
                .font(.system(size: max(unit * 0.038, 11), weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: unit * 0.27)
                .position(metrics.point(control.x, -0.165))
                .accessibilityHidden(true)
        }
        .accessibilityLabel("\(control.title) control")
        .accessibilityValue(control.opens)
        .accessibilityShowsLargeContentViewer { Label(control.title, systemImage: control.symbol) }
    }

    /// What the light alone doesn't say about the screen a control opens.
    @ViewBuilder private func screen(_ control: Control, metrics: StageMetrics) -> some View {
        let unit = metrics.unit
        switch control {
        case .studentID:
            caption("Ready to scan", metrics: metrics)
        case .schedule:
            if let sample = SampleClass(in: model) {
                VStack(spacing: unit * 0.012) {
                    Text(TimeDisplay.countdown(sample.remaining))
                        .font(.system(size: unit * 0.145, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text("left in \(sample.block.displayName)")
                        .font(.system(size: unit * 0.042))
                        .foregroundStyle(Color(red: 0.87, green: 0.76, blue: 0.58))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: unit * 0.46)
                .position(metrics.point(0, 0))
            }
        case .lunch:
            caption("What’s for lunch", metrics: metrics)
        }
    }

    private func caption(_ text: String, metrics: StageMetrics) -> some View {
        Text(text)
            .font(.title3.weight(.medium))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: metrics.unit * 0.9)
            .position(metrics.point(0, -0.315))
    }

    // MARK: - Pressing one

    private func press(_ control: Control) async {
        guard await flow.canPlay(.controls) else { return }
        withAnimation(.snappy(duration: 0.14)) { pressed = control }
        flow.feel.press()
        flow.stage.pulse(from: Float(control.x), 0)
        try? await Task.sleep(for: .seconds(0.2))
        withAnimation(.snappy(duration: 0.2)) { pressed = nil }
        guard await flow.canPlay(.controls) else { return }
        withAnimation(.easeOut(duration: 0.3)) { opened = control }
        if control == .schedule, let sample = SampleClass(in: model) {
            flow.stage.setRing(from: .now - sample.time.timeIntervalSince(sample.block.start), to: .now + sample.remaining)
        }
        flow.stage.show(control.form, over: 0.75)
        try? await Task.sleep(for: .seconds(0.7))
        guard await flow.canPlay(.controls) else { return }
        flow.feel.snap()
        try? await Task.sleep(for: .seconds(1.9))
        guard await flow.canPlay(.controls) else { return }
        flow.stage.show(.controls, over: 0.75)
        withAnimation(.easeOut(duration: 0.2)) { opened = nil }
    }
}
