import ScheduleKit
import SwiftUI

/// The scenes, in order: three that show what the app does, two that make it
/// the student's own, then where those classes turn up outside the app.
enum OnboardingScene: Int, CaseIterable {
    case ring, day, studentID, lunch, classes, widgets, controls, siri, alerts, everywhere

    var next: Self? { Self(rawValue: rawValue + 1) }
    var previous: Self? { Self(rawValue: rawValue - 1) }
}

/// What a run of scenes is for, which is how onboarding shows how far along it is.
enum OnboardingStage: String, CaseIterable {
    case discover = "Discover", personalize = "Personalize", explore = "Explore"

    var scenes: [OnboardingScene] {
        switch self {
        case .discover: [.ring, .day, .studentID]
        case .personalize: [.lunch, .classes]
        case .explore: [.widgets, .controls, .siri, .alerts, .everywhere]
        }
    }
}

/// Where the student is in onboarding, and the light and feel every scene shares.
@Observable
final class OnboardingFlow {
    private(set) var scene = OnboardingScene.ring
    /// Whether the first bell has rung. Until then there is only the light.
    private(set) var isOpen = false
    /// Set once the last bell is on its way, so nothing can be tapped twice.
    var isLeaving = false
    /// Whether to end on the ID tab, for a student who asked to add theirs.
    var opensStudentID = false
    /// How far a finger has dragged toward a neighbouring scene, -1 to 1.
    private(set) var drag = 0.0
    /// Whether the scene was opened from the grid at the end, which is then where
    /// it leads back to, either way.
    private(set) var isReplay = false
    /// Whether the last scene was dragged away, so it has already faded out.
    private(set) var wasDragged = false
    /// What the light forms for the class being named.
    var classForm = LightForm.world

    @ObservationIgnored let stage = LightStage()
    @ObservationIgnored let feel = OnboardingFeel()

    func open() {
        guard !isOpen else { return }
        stage.strike()
        feel.strike()
        isOpen = true
    }

    var next: OnboardingScene? { isReplay ? .everywhere : scene.next }
    var previous: OnboardingScene? { isReplay ? .everywhere : scene.previous }

    /// On to the next scene.
    func goOn() {
        if let next { go(to: next) }
    }

    /// Shows one of the grid's scenes again.
    func replay(_ scene: OnboardingScene) {
        go(to: scene)
        isReplay = true
    }

    func go(to scene: OnboardingScene) {
        guard !isLeaving else { return }
        isOpen = true
        stage.show(form(of: scene))
        if self.scene != scene { feel.turn() }
        self.scene = scene
        isReplay = false
        wasDragged = drag != 0
        drag = 0
    }

    /// Whether a scene that plays by itself may go on. It waits out a page being
    /// turned, and the answer is no once the student has gone somewhere else.
    func canPlay(_ scene: OnboardingScene) async -> Bool {
        while drag != 0, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
        return !Task.isCancelled && self.scene == scene && !isLeaving
    }

    private func form(of scene: OnboardingScene) -> LightForm {
        switch scene {
        case .ring: .ring
        case .day: .day
        case .studentID: .code
        case .lunch: .lunch
        case .classes: classForm
        case .widgets: .phone
        case .controls: .controls
        case .siri: .voice
        case .alerts: .bell
        case .everywhere: .tiles
        }
    }

    // MARK: - Swiping between scenes

    func drag(by fraction: Double) {
        // Back to where it began, or past it: let go of the scene it was heading for.
        if drag != 0, drag * fraction <= 0 { stage.show(form(of: scene)) }
        guard fraction != 0, isOpen, !isLeaving, let neighbor = neighbor(toward: fraction) else {
            drag = 0
            return
        }
        drag = min(max(fraction, -1), 1)
        stage.drag(to: form(of: neighbor), progress: abs(drag))
    }

    func endDrag(predicted: Double) {
        guard drag != 0 else { return }
        if abs(predicted) > 0.4, predicted.sign == drag.sign, let neighbor = neighbor(toward: drag) {
            go(to: neighbor)
        } else {
            stage.show(form(of: scene))
            withAnimation(.smooth(duration: 0.35)) { drag = 0 }
        }
    }

    private func neighbor(toward fraction: Double) -> OnboardingScene? {
        fraction < 0 ? next : previous
    }
}
