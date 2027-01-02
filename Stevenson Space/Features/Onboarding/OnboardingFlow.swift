import ScheduleKit
import SwiftUI

/// The scenes, in order: three that show what the app does, two that make it
/// the student's own, then where those classes turn up outside the app.
enum OnboardingScene: Int, CaseIterable {
    case ring, day, studentID, lunch, classes, widgets, controls, siri, alerts, everywhere

    var next: Self? { Self(rawValue: rawValue + 1) }
    var previous: Self? { Self(rawValue: rawValue - 1) }

    var usesNotes: Bool {
        switch self {
        case .studentID, .classes, .widgets, .controls, .everywhere: true
        case .ring, .day, .lunch, .siri, .alerts: false
        }
    }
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
    /// Whether the scene was opened from the grid at the end, which is then where
    /// it leads back to, either way.
    private(set) var isReplay = false
    /// What the light forms for the class being named.
    var classForm = LightForm.world
    /// Halves freed in Classes while preserving a saved lunch in the other half.
    var freedHalves: [Int: Half] = [:]
    /// How long the classes freed there ran, for when they are classes again.
    var freedLengths: [Int: ClassLength] = [:]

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

    /// The stage that Skip goes on to, or nil when all that is left is the app.
    var nextStage: OnboardingStage? {
        let stages = OnboardingStage.allCases
        guard !isReplay, let index = stages.firstIndex(where: { $0.scenes.contains(scene) }) else { return nil }
        return stages.dropFirst(index + 1).first
    }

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
        if scene.usesNotes { feel.prepareNotes() }
        stage.show(form(of: scene))
        if self.scene != scene { feel.turn() }
        self.scene = scene
        isReplay = false
    }

    /// Whether a scene that plays by itself may go on: not once the student has
    /// gone somewhere else.
    func canPlay(_ scene: OnboardingScene) -> Bool {
        !Task.isCancelled && self.scene == scene && !isLeaving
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
}
