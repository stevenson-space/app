import SwiftUI

/// Where a formation's own coordinates fall within a scene's stage, so labels
/// can sit on the light.
struct StageMetrics {
    let size: CGSize
    /// The points one stage unit covers.
    let unit: CGFloat

    /// `height` is how many units tall the scene's formation is.
    init(size: CGSize, height: CGFloat) {
        self.size = size
        unit = min(size.width, size.height / height, 560)
    }

    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: size.width / 2 + x * unit, y: size.height / 2 - y * unit)
    }
}

/// One scene: the stage the light plays on, with labels laid over it, then the
/// words and controls, then what to do next. On a phone held sideways the
/// stage moves to the left. Text too large to fit beside the light scrolls.
struct OnboardingPage<Overlay: View, Words: View, Actions: View>: View {
    @Environment(OnboardingFlow.self) private var flow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// The scene this page is for, kept while it fades out after another's.
    @State private var scene: OnboardingScene?
    /// These go back to false however a drag ends, even if the system cuts it off.
    @GestureState private var isTurning = false
    @GestureState private var isTouching = false
    @State private var wordsHeight: CGFloat?
    /// Whether the page has been up long enough for a tap to be meant for it.
    @State private var isReady = false

    /// How many stage units tall the scene's formation is.
    let height: CGFloat
    /// The least room, in points, that the words leave for the light.
    var minStage: CGFloat = 150
    /// Whether a sideways drag moves to the neighbouring scene. On the light it
    /// does so only if the scene has no use for the touch itself.
    var turnsPages = true
    /// Whether to keep the main button at one height, with room under it for a
    /// second one, so that it never moves from scene to scene.
    var holdsActions = true
    /// Whether there is anything to do next. Without it, the words get its room.
    var hasActions = true
    var stageTouch: ((CGPoint?, StageMetrics) -> Void)?
    @ViewBuilder let overlay: (StageMetrics) -> Overlay
    @ViewBuilder let words: Words
    @ViewBuilder let actions: Actions

    private var isSideways: Bool { verticalSizeClass == .compact }
    private var scrolls: Bool { isSideways || dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        let layout = isSideways ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        layout {
            stage
            panel
                .frame(maxWidth: isSideways ? .infinity : nil)
                .layoutPriority(isSideways ? 0 : 1)
        }
        // Its own container, so the headline can be read before the choices above it.
        .accessibilityElement(children: .contain)
        .contentShape(.rect)
        .gesture(pageTurn, isEnabled: turnsPages && !scrolls)
        .opacity(isCurrent ? 1 - min(abs(flow.drag) * 2.2, 1) : flow.wasDragged ? 0 : 1)
        .offset(x: isCurrent && !reduceMotion ? flow.drag * 70 : 0)
        .onAppear { scene = flow.scene }
        .task {
            // The second tap of a double tap belongs to the scene before.
            try? await Task.sleep(for: .seconds(0.4))
            isReady = true
        }
        .onChange(of: isTurning) {
            // Settles a page whose drag was cut off. One that ended already has.
            if !isTurning { flow.endDrag(predicted: 0) }
        }
    }

    private var isCurrent: Bool { scene == nil || scene == flow.scene }

    private var stage: some View {
        GeometryReader { geometry in
            let metrics = StageMetrics(size: geometry.size, height: height)
            // One stack, so that no layer takes the touches of those under it.
            ZStack { overlay(metrics) }
                // Otherwise the first label or button on the light takes the whole
                // stage as its own frame, and is pressed wherever its middle is.
                .accessibilityElement(children: .contain)
                // Labels on the light can't outgrow it. The words below say it all.
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
                .simultaneousGesture(touch(in: geometry, metrics: metrics))
                .onChange(of: isTouching) {
                    guard !isTouching else { return }
                    liftTouch(metrics)
                    flow.endDrag(predicted: 0)
                }
        }
        .frame(minHeight: isSideways ? 0 : minStage, maxHeight: .infinity)
        .onGeometryChange(for: CGRect.self) { geometry in
            geometry.frame(in: .global)
        } action: { frame in
            // A page on its way out has no say in where the light goes.
            guard isCurrent else { return }
            flow.stage.place(in: frame, unit: StageMetrics(size: frame.size, height: height).unit,
                             darkBelow: isSideways ? nil : frame.maxY)
        }
    }

    private var panel: some View {
        VStack(spacing: 0) {
            if scrolls {
                ScrollView {
                    words
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { wordsHeight = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                // No taller than the words, so the light gets the room left over.
                .frame(maxHeight: isSideways ? nil : wordsHeight)
            } else {
                words
            }
            if hasActions {
                VStack(spacing: 2) { actions }
                    .frame(minHeight: scrolls || !holdsActions ? nil : 100, alignment: .top)
                    .allowsHitTesting(isReady)
                    .padding(.horizontal, 24)
                    .padding(.top, scrolls ? 8 : 22)
                    // Out of the way before anything takes its place.
                    .transition(.asymmetric(insertion: .opacity, removal: .fadesOut(over: 0.1, unless: reduceMotion)))
            }
        }
        .frame(maxWidth: 520)
    }

    private var pageTurn: some Gesture {
        DragGesture(minimumDistance: 16)
            .updating($isTurning) { _, isTurning, _ in isTurning = true }
            .onChanged { turnPage(value: $0) }
            .onEnded { flow.endDrag(predicted: $0.predictedEndTranslation.width / 340) }
    }

    private func turnPage(value: DragGesture.Value) {
        // A drag that sets off up or down isn't turning the page.
        guard flow.drag != 0 || abs(value.translation.width) > abs(value.translation.height) else { return }
        flow.drag(by: value.translation.width / 340)
    }

    /// The light feels the finger wherever it is on the stage.
    private func touch(in geometry: GeometryProxy, metrics: StageMetrics) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($isTouching) { _, isTouching, _ in isTouching = true }
            .onChanged { value in
                let frame = geometry.frame(in: .global)
                flow.stage.setTouch(value.location)
                if let stageTouch {
                    stageTouch(CGPoint(x: value.location.x - frame.minX, y: value.location.y - frame.minY), metrics)
                } else if turnsPages, !scrolls, flow.drag != 0 || abs(value.translation.width) > 16 {
                    turnPage(value: value)
                }
            }
            .onEnded { value in
                liftTouch(metrics)
                flow.endDrag(predicted: value.predictedEndTranslation.width / 340)
            }
    }

    private func liftTouch(_ metrics: StageMetrics) {
        flow.stage.setTouch(nil)
        stageTouch?(nil, metrics)
    }
}

// MARK: - Words

/// A scene's headline and, for most, a line under it. The headline comes in letter by
/// letter out of a blur, and VoiceOver starts from it.
struct OnboardingWords: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var isFocused: Bool
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @ScaledMetric(relativeTo: .largeTitle) private var scale = 1.0
    @State private var progress = 0.0

    let headline: String
    var size: CGFloat = 44
    var detail: String?
    /// Something to know about it, in smaller type.
    var note: String?
    /// Whether VoiceOver goes to the headline as it comes up.
    var takesFocus = true

    var body: some View {
        VStack(spacing: 10) {
            Text(headline)
                .font(.system(size: size * min(scale, 1.5) * (verticalSizeClass == .compact ? 0.8 : 1), weight: .light))
                .tracking(-1)
                .foregroundStyle(.white)
                .textRenderer(LetterReveal(progress: progress, onlyFades: reduceMotion))
                .minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($isFocused)
            if let detail {
                Text(detail)
                    .font(.body)
                    .foregroundStyle(.white.opacity(0.68))
                    .id(detail)
                    .transition(reduceMotion ? .opacity : AnyTransition(.blurReplace))
                    .arrives(after: 0.6)
            }
            if let note {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.68))
                    .arrives(after: 0.75)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 24)
        .accessibilitySortPriority(1)
        .onAppear {
            // Waits for the last scene's words to clear.
            withAnimation(.linear(duration: 1).delay(0.3)) { progress = 1 }
            if takesFocus { isFocused = true }
        }
    }
}

private struct LetterReveal: TextRenderer {
    var progress: Double
    let onlyFades: Bool

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let letters = layout.flatMap { line in line.flatMap { run in Array(run) } }
        for (index, letter) in letters.enumerated() {
            let start = 0.6 * Double(index) / Double(letters.count)
            let arrived = 1 - pow(1 - min(max((progress - start) / 0.4, 0), 1), 3)
            guard arrived > 0 else { continue }
            var context = context
            if arrived < 1 {
                context.opacity = arrived
                if !onlyFades {
                    context.addFilter(.blur(radius: (1 - arrived) * 10))
                    context.translateBy(x: 0, y: (1 - arrived) * 12)
                }
            }
            context.draw(letter)
        }
    }
}

extension AnyTransition {
    /// Fades out quickly, or goes at once with Reduce Motion: what comes next is
    /// in its place already.
    static func fadesOut(over duration: Double, unless reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .identity : .opacity.animation(.easeOut(duration: duration))
    }
}

extension View {
    /// Brings a part of a scene in a moment after the scene itself.
    func arrives(after delay: Double) -> some View {
        modifier(Arrival(delay: delay))
    }

    /// With Reduce Motion, fades in again what has a new place, since it doesn't
    /// travel there.
    func fadesInPlace(on value: some Equatable) -> some View {
        modifier(FadeInPlace(value: value))
    }
}

private struct FadeInPlace<Value: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let value: Value

    func body(content: Content) -> some View {
        if reduceMotion {
            content.keyframeAnimator(initialValue: 1.0, trigger: value) { content, opacity in
                content.opacity(opacity)
            } keyframes: { _ in
                // At nothing at all, VoiceOver would lose its place in it.
                MoveKeyframe(0.02)
                LinearKeyframe(0.02, duration: 0.15)
                CubicKeyframe(1, duration: 0.45)
            }
        } else {
            content
        }
    }
}

private struct Arrival: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasArrived = false

    let delay: Double

    func body(content: Content) -> some View {
        content
            .opacity(hasArrived ? 1 : 0)
            .offset(y: hasArrived || reduceMotion ? 0 : 14)
            .onAppear {
                withAnimation(.smooth(duration: 0.6).delay(delay)) {
                    hasArrived = true
                }
            }
    }
}

// MARK: - Buttons

/// The one thing to do next, quieter when that is to pass on a question.
struct OnboardingPrimaryButtonStyle: ButtonStyle {
    static let color = Color(red: 0.953, green: 0.945, blue: 0.929)

    var isQuiet = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(isQuiet ? .white : StevensonPalette.cardInk)
            .multilineTextAlignment(.center)
            // The largest text would otherwise cut its longer words short.
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(isQuiet ? .white.opacity(0.13) : Self.color, in: .capsule)
            .contentShape(.capsule)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.2), value: configuration.isPressed)
            .animation(.smooth(duration: 0.3), value: isQuiet)
    }
}

/// A way past the primary button that is just as easy to find.
struct OnboardingQuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.6)
            .foregroundStyle(.white.opacity(configuration.isPressed ? 0.5 : 0.85))
            .padding(.horizontal, 12)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
    }
}

/// One of a set of choices, filled once it is chosen.
struct OnboardingChoiceStyle: ButtonStyle {
    @Environment(\.colorSchemeContrast) private var contrast

    var isSelected = false
    var tint = OnboardingPrimaryButtonStyle.color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isSelected ? StevensonPalette.cardInk : .white)
            .background(isSelected ? AnyShapeStyle(tint) : AnyShapeStyle(.white.opacity(0.13)),
                        in: .rect(cornerRadius: 18, style: .continuous))
            .overlay {
                if contrast == .increased, !isSelected {
                    RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.7))
                }
            }
            .contentShape(.rect)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.snappy(duration: 0.2), value: configuration.isPressed)
            .animation(.smooth(duration: 0.25), value: isSelected)
    }
}
