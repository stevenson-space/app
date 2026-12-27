import ScheduleKit
import SwiftUI

/// The last four scenes at once, each in a tile of its own light, before the
/// last bell. A tile shows its scene again, which then leads back here.
struct EverywhereScene: View {
    @Environment(AppModel.self) private var model
    @Environment(OnboardingFlow.self) private var flow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let finish: () -> Void

    private static let scenes: [OnboardingScene] = [.widgets, .controls, .siri, .alerts]

    /// How many tiles have been filled.
    @State private var filled = 0

    var body: some View {
        OnboardingPage(height: 0.80) { metrics in
            ForEach(Array(Self.scenes.enumerated()), id: \.element) { index, scene in
                tile(scene, isFilled: filled > index, metrics: metrics)
                    .position(center(of: index, metrics: metrics))
            }
        } words: {
            OnboardingWords(headline: "You’re all set.",
                            detail: hasSchedule ? "Tap a feature to see it again."
                                : "Add your classes anytime in\nSettings → My Schedule.")
        } actions: {
            Button(flow.opensStudentID ? "Set up my ID" : "Get started", action: finish)
                .buttonStyle(OnboardingPrimaryButtonStyle())
                .arrives(after: 0.5)
        }
        .task { await fill() }
    }

    /// Whether the student said anything about their classes on the way here.
    private var hasSchedule: Bool {
        !model.config.freePeriods.isEmpty || model.config.customizations.values.contains { $0.name?.nilIfBlank != nil }
    }

    /// Matches `tiles` in OnboardingLight.metal.
    private func center(of index: Int, metrics: StageMetrics) -> CGPoint {
        metrics.point(index.isMultiple(of: 2) ? -0.222 : 0.222, index < 2 ? 0.197 : -0.197)
    }

    private func fill() async {
        try? await Task.sleep(for: .seconds(0.85))
        for index in Self.scenes.indices {
            guard await flow.canPlay(.everywhere) else { return }
            withAnimation(.spring(duration: 0.5, bounce: 0.35)) { filled = index + 1 }
            flow.stage.pulse(from: index.isMultiple(of: 2) ? -0.222 : 0.222, index < 2 ? 0.197 : -0.197)
            // Up a chord, a note a tile.
            flow.feel.arrive(note: [0, 2, 3, 5][index])
            try? await Task.sleep(for: .seconds(0.24))
        }
    }

    private func tile(_ scene: OnboardingScene, isFilled: Bool, metrics: StageMetrics) -> some View {
        let unit = metrics.unit
        return Button { flow.replay(scene) } label: {
            VStack(spacing: unit * 0.022) {
                picture(of: scene, unit: unit)
                    .frame(height: unit * 0.17)
                    .accessibilityHidden(true)
                // As in a list, the arrow says that it goes somewhere.
                HStack(spacing: unit * 0.012) {
                    Text(name(of: scene))
                        .font(.system(size: max(unit * 0.040, 11), weight: .semibold))
                    Image(systemName: "chevron.forward")
                        .font(.system(size: max(unit * 0.028, 8), weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                        .accessibilityHidden(true)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            }
            .foregroundStyle(.white)
            .frame(width: unit * 0.40, height: unit * 0.35)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .scaleEffect(isFilled || reduceMotion ? 1 : 1.5)
        .blur(radius: isFilled || reduceMotion ? 0 : 6)
        .opacity(isFilled ? 1 : 0)
        .accessibilityHint("Shows it again")
        .accessibilityShowsLargeContentViewer()
    }

    private func name(of scene: OnboardingScene) -> String {
        switch scene {
        case .widgets: "Widgets"
        case .controls: "Controls"
        case .siri: "Siri & Shortcuts"
        default: "Notifications"
        }
    }

    @ViewBuilder private func picture(of scene: OnboardingScene, unit: CGFloat) -> some View {
        switch scene {
        case .widgets:
            if let sample = SampleClass(in: model) {
                VStack(spacing: 0) {
                    Text(TimeDisplay.countdown(sample.remaining))
                        .font(.system(size: unit * 0.092, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text(sample.block.displayName)
                        .font(.system(size: unit * 0.032, weight: .medium))
                        .foregroundStyle(Color(red: 0.74, green: 0.82, blue: 1))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, unit * 0.03)
            }
        case .controls:
            HStack(spacing: unit * 0.014) {
                ForEach(["person.text.rectangle", "calendar.badge.clock", "fork.knife"], id: \.self) { symbol in
                    Image(systemName: symbol)
                        .font(.system(size: unit * 0.037, weight: .medium))
                        .frame(width: unit * 0.098, height: unit * 0.098)
                        .background(Color(red: 0.30, green: 0.85, blue: 0.52).opacity(0.28), in: .circle)
                }
            }
        case .siri:
            Image(systemName: "waveform")
                .font(.system(size: unit * 0.105, weight: .medium))
                .foregroundStyle(Color(red: 0.78, green: 0.68, blue: 1))
                .symbolEffect(.variableColor.iterative)
        default:
            Image(systemName: "bell.badge.fill")
                .font(.system(size: unit * 0.095, weight: .medium))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.red, Color(red: 1, green: 0.80, blue: 0.45))
        }
    }
}
