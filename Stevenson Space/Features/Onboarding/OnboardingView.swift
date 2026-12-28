import ScheduleKit
import SwiftUI

/// First-run onboarding. One light runs through all of it: it counts down the
/// last seconds before a bell, bursts into the app's countdown, and becomes
/// each scene in turn, until the last bell lands it on Home's own dial.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(SceneNavigation.self) private var navigation
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    @State private var flow = OnboardingFlow()
    @State private var isLit = false
    @State private var opening: Task<Void, Never>?
    @State private var lightOpacity = 1.0
    @State private var screen = CGSize.zero

    var body: some View {
        ZStack {
            LightView(stage: flow.stage, isRunning: scenePhase == .active) { isLit = true }
                .onGeometryChange(for: CGSize.self) { $0.size } action: { screen = $0 }
                .ignoresSafeArea()
                .opacity(lightOpacity)
                .accessibilityHidden(true)

            VStack(spacing: 0) {
                OnboardingTopBar(leave: leave)
                ZStack {
                    if flow.isOpen {
                        scene
                            .id(flow.scene)
                            // Gone before the next one's words come in over it.
                            .transition(.asymmetric(insertion: .opacity, removal: .opacity.animation(.easeOut(duration: 0.18))))
                    } else if !voiceOver {
                        // Whose countdown this is, where the first headline will be.
                        OnboardingWords(headline: "Stevenson Space", size: 38)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                            .padding(.bottom, screen.height * 0.17)
                            .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.bottom, 8)
            .opacity(flow.isLeaving ? 0 : 1)
            .allowsHitTesting(!flow.isLeaving)
            .animation(.easeOut(duration: 0.3), value: flow.scene)
            .animation(.easeOut(duration: 0.3), value: flow.isLeaving)
        }
        .contentShape(.rect)
        // A tap brings the first bell forward.
        .onTapGesture { ring() }
        .environment(flow)
        .environment(\.colorScheme, .dark)
        .onChange(of: reduceMotion, initial: true) { flow.stage.isCalm = reduceMotion }
        .task { await flow.feel.prepare() }
        .onChange(of: isLit) {
            opening = Task { await countDown() }
        }
        .onDisappear {
            opening?.cancel()
            flow.feel.stop()
        }
    }

    @ViewBuilder private var scene: some View {
        switch flow.scene {
        case .ring: RingScene()
        case .day: DayScene()
        case .studentID: StudentIDScene()
        case .lunch: LunchScene()
        case .classes: ClassesScene()
        case .widgets: WidgetsScene()
        case .controls: ControlsScene()
        case .siri: SiriScene()
        case .alerts: AlertsScene()
        case .everywhere: EverywhereScene(finish: leave)
        }
    }

    // MARK: - The first bell

    /// The last three seconds before a bell. Decorative, so it is skipped for
    /// VoiceOver, which starts from the ring itself.
    private func countDown() async {
        guard !flow.isLeaving else { return }
        if !flow.isOpen {
            flow.stage.place(in: CGRect(x: 0, y: screen.height * 0.12, width: screen.width, height: screen.height * 0.5),
                             unit: min(screen.width, screen.height * 0.5 / RingScene.height, 560), darkBelow: nil)
        }
        if !voiceOver {
            for (index, digit) in ["3", "2", "1"].enumerated() {
                guard !Task.isCancelled, !flow.isOpen else { return }
                flow.stage.show(.digit(digit), over: index == 0 ? 0.6 : 0.36)
                flow.feel.countdown(index)
                try? await Task.sleep(for: .seconds(index == 0 ? 0.95 : 0.78))
            }
            guard !Task.isCancelled, !flow.isOpen else { return }
            flow.stage.show(.point, over: 0.22)
            try? await Task.sleep(for: .seconds(0.27))
        }
        ring()
    }

    private func ring() {
        guard isLit, !flow.isOpen, !flow.isLeaving else { return }
        opening?.cancel()
        withAnimation(.easeOut(duration: 0.3)) { flow.open() }
    }

    // MARK: - The last bell

    /// Gathers the light, puts the app beneath it, and strikes it home.
    private func leave() {
        // A widget or a shortcut may have taken onboarding down already.
        guard !flow.isLeaving, navigation.isOnboardingPresented else { return }
        opening?.cancel()
        flow.isLeaving = true
        navigation.beginLanding(on: flow.opensStudentID ? .id : .home)
        Task {
            // Home builds its first frame now, before the light starts to move.
            try? await Task.sleep(for: .seconds(0.05))
            flow.stage.show(.point, over: 0.55)
            flow.feel.gather()
            if let dial = navigation.homeDialFrame { flow.stage.approach(dial) }
            try? await Task.sleep(for: .seconds(0.58))
            let dial = navigation.homeDialFrame
            flow.stage.setRing(from: moment.start, to: moment.end)
            flow.stage.land(on: dial, tint: dialTint)
            flow.feel.strike()
            // With Reduce Motion there is no wave to wait for: it all fades to Home.
            try? await Task.sleep(for: .seconds(dial == nil || reduceMotion ? 1.15 : 1.7))
            withAnimation(.easeInOut(duration: 0.5)) { lightOpacity = 0 }
            try? await Task.sleep(for: .seconds(0.5))
            flow.stage.putOut()
            navigation.finishOnboarding()
        }
    }

    private var moment: RingMoment {
        RingMoment.now(in: model) ?? RingMoment(start: .now, end: .now, label: "")
    }

    /// The colour Home gives the present moment.
    private var dialTint: SIMD3<Float> {
        let color: Color = if case .inBlock(let current, _) = model.currentState {
            ScheduleStyle.tint(for: current.role)
        } else {
            .blue
        }
        let resolved = color.resolve(in: EnvironmentValues())
        return SIMD3(resolved.red, resolved.green, resolved.blue)
    }
}

/// Back, how far along this is, and a way past the rest of the stage, which is
/// there from the first frame. From the last stage it leads out to the app.
private struct OnboardingTopBar: View {
    @Environment(OnboardingFlow.self) private var flow

    private static let stageWidth: CGFloat = 32

    let leave: () -> Void

    var body: some View {
        ZStack {
            HStack(spacing: 5) {
                ForEach(OnboardingStage.allCases, id: \.self) { stage in
                    let seen = stage.scenes.filter { flow.isReplay || $0.rawValue <= flow.scene.rawValue }.count
                    Capsule()
                        .fill(.white.opacity(0.25))
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(.white.opacity(0.9))
                                .frame(width: Self.stageWidth * CGFloat(seen) / CGFloat(stage.scenes.count))
                        }
                        .frame(width: Self.stageWidth, height: 4)
                }
            }
            .animation(.smooth(duration: 0.4), value: flow.scene)
            .opacity(flow.isOpen ? 1 : 0)
            .accessibilityElement()
            .accessibilityLabel(progress)

            HStack {
                if let previous = flow.previous {
                    Button("Back", systemImage: "chevron.left") { flow.go(to: previous) }
                        .labelStyle(.iconOnly)
                        .fontWeight(.semibold)
                }
                Spacer()
                // The last scene has nothing left to skip.
                if flow.scene != .everywhere {
                    Button("Skip") {
                        if let scene = flow.nextStage?.scenes.first {
                            flow.go(to: scene)
                        } else {
                            leave()
                        }
                    }
                    .accessibilityHint(flow.nextStage.map { "Goes to \($0.rawValue)" } ?? "Opens the app")
                }
            }
            .buttonStyle(OnboardingQuietButtonStyle())
            // Any larger and they cover the marks between them, so holding one
            // shows it large instead, as in a system bar.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .accessibilityShowsLargeContentViewer()
            .padding(.horizontal, 8)
        }
        .frame(minHeight: 44)
    }

    private var progress: String {
        for stage in OnboardingStage.allCases {
            if let index = stage.scenes.firstIndex(of: flow.scene) {
                return "\(stage.rawValue), step \(index + 1) of \(stage.scenes.count)"
            }
        }
        return ""
    }
}
