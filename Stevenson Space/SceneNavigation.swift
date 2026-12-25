import SwiftUI
import Observation
import ScheduleKit

enum RootTab: Hashable {
    case home
    case lunch
    case id
    case settings
}

enum StudentIDPresentationError: LocalizedError {
    case presentationInProgress

    var errorDescription: String? {
        "Close the open sheet or picker in Stevenson Space, then try again."
    }
}

/// Each RootView owns this state; the shared app model only routes requests.
@Observable
@MainActor
final class SceneNavigation {
    let model: AppModel
    @ObservationIgnored weak var window: UIWindow?
    @ObservationIgnored private weak var errorAlert: UIAlertController?
    var selectedTab: RootTab = .home
    var isStudentIDScanning = false
    var isStudentIDScannerPresented = false
    var isStudentIDScannerDismissing = false
    private var reopenStudentIDAfterDismissal = false
    private(set) var studentIDScannerPresentationID = UUID()
    private(set) var homeTodayRequest = 0
    private(set) var lunchTodayRequest = 0
    /// Set when Settings asks to see onboarding again.
    private var isReplayingOnboarding = false
    /// A widget, a shortcut or Siri asked for a screen while onboarding was
    /// up. That request wins for this session, and onboarding returns on the
    /// next launch because it was never finished.
    private var onboardingGaveWay = false

    init(model: AppModel) {
        self.model = model
    }

    /// Onboarding stands in for the tabs rather than covering them, so a
    /// request for the ID scanner never has to present over another cover.
    var isOnboardingPresented: Bool {
        isReplayingOnboarding || isOnboardingLanding || (model.needsOnboarding == true && !onboardingGaveWay)
    }

    /// Whether onboarding is playing its last bell, over the tabs it is about
    /// to give way to. The tabs are otherwise out of the way while it is up.
    private(set) var isOnboardingLanding = false
    /// Where Home's dial is, in the window, for the last bell to land on. Nil
    /// when Home has none to show, as on a day off.
    @ObservationIgnored var homeDialFrame: CGRect?

    /// A first launch can't tell a new install from one already in use until
    /// its saved data can be read, a moment after the first frame. Neither
    /// the tabs nor onboarding is shown for that moment, so a new install
    /// never opens on a glimpse of Home.
    var isAwaitingOnboardingDecision: Bool {
        model.needsOnboarding == nil && !isReplayingOnboarding && !onboardingGaveWay
    }

    func replayOnboarding() {
        isReplayingOnboarding = true
    }

    /// Puts the tabs up under onboarding for its last bell. Onboarding counts
    /// as done from here, whatever happens to the animation.
    func beginLanding(on tab: RootTab) {
        homeDialFrame = nil
        model.completeOnboarding()
        isReplayingOnboarding = false
        selectedTab = tab
        isOnboardingLanding = true
    }

    /// Takes onboarding down, once its light has landed.
    func finishOnboarding() {
        isOnboardingLanding = false
    }

    private func yieldOnboarding() {
        isReplayingOnboarding = false
        isOnboardingLanding = false
        onboardingGaveWay = true
    }

    func openStudentIDScanner() throws {
        if isStudentIDScannerDismissing || (!isStudentIDScanning && isStudentIDScannerPresented) {
            reopenStudentIDAfterDismissal = true
            return
        }
        if isStudentIDScanning && isStudentIDScannerPresented { return }
        let presentations = (window?.windowScene?.windows ?? [])
            .compactMap { $0.rootViewController?.presentedViewController }
        // viewDidAppear hasn't acknowledged an animating cover yet. Preserve
        // its host and binding until UIKit finishes the presentation.
        if isStudentIDScanning && presentations.contains(where: \.isBeingPresented) {
            return
        }
        if isStudentIDScanning {
            isStudentIDScanning = false
            // Recreate only the cover's host so a stale true binding cannot
            // swallow the next request in the same SwiftUI update.
            studentIDScannerPresentationID = UUID()
        }
        // A failed cover presentation can leave its binding true. Check before
        // changing either navigation or the binding, and preserve unfinished edits.
        guard presentations.isEmpty else {
            throw StudentIDPresentationError.presentationInProgress
        }
        model.reloadStudentIDIfUnread()
        yieldOnboarding()
        selectedTab = .id
        isStudentIDScanning = model.studentID != nil
    }

    func studentIDScannerDidDismiss() {
        isStudentIDScannerPresented = false
        isStudentIDScannerDismissing = false
        guard reopenStudentIDAfterDismissal else { return }
        reopenStudentIDAfterDismissal = false
        // Wait for the old cover to finish dismissing before requesting another.
        selectedTab = .id
        isStudentIDScanning = model.studentID != nil
    }

    func openTab(_ tab: RootTab) {
        reopenStudentIDAfterDismissal = false
        isStudentIDScanning = false
        yieldOnboarding()
        switch tab {
        case .home: openWidgetURL(WidgetTimelinePlanner.homeURL)
        case .lunch: openWidgetURL(LunchWidgetTimelinePlanner.lunchURL)
        case .id, .settings: selectedTab = tab
        }
    }

    /// Home drops any other day it shows and scrolls back to the top.
    func returnHomeToToday() {
        homeTodayRequest += 1
    }

    func openWidgetURL(_ url: URL) {
        if url == LunchWidgetTimelinePlanner.lunchURL {
            reopenStudentIDAfterDismissal = false
            isStudentIDScanning = false
            yieldOnboarding()
            model.prepareForNavigation()
            selectedTab = .lunch
            lunchTodayRequest += 1
            return
        }
        guard WidgetTimelinePlanner.isHomeURL(url) else { return }
        reopenStudentIDAfterDismissal = false
        isStudentIDScanning = false
        yieldOnboarding()
        model.prepareForNavigation()
        selectedTab = .home
        homeTodayRequest += 1
    }

    func presentError(_ error: Error) {
        guard var presenter = window?.rootViewController else { return }
        // A request can fail because a sheet is open. Present from that sheet
        // so the error remains visible without discarding unfinished edits.
        while let presented = presenter.presentedViewController {
            presenter = presented
        }
        if let transition = presenter.transitionCoordinator {
            transition.animate(alongsideTransition: nil) { _ in
                DispatchQueue.main.async { self.presentError(error) }
            }
            return
        }
        // A repeated request while this alert is up would stack a copy on it.
        guard presenter !== errorAlert else { return }
        let alert = UIAlertController(title: "Could not show your student ID",
                                      message: error.localizedDescription,
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .cancel))
        errorAlert = alert
        presenter.present(alert, animated: true)
    }
}

/// Foreground intents select one attached window. A cold-launch request waits
/// for the first foreground root to attach, and is consumed exactly once.
@MainActor
final class AppNavigation {
    private struct SceneReference {
        weak var scene: SceneNavigation?
    }
    private enum Request {
        case scanner
        case tab(RootTab)
    }
    private var scenes: [SceneReference] = []
    private var pending: Request?

    private var target: SceneNavigation? {
        let foreground = scenes.reversed().compactMap(\.scene).filter {
            guard let phase = $0.window?.windowScene?.activationState else { return false }
            return phase == .foregroundActive || phase == .foregroundInactive
        }
        let active = foreground.filter { $0.window?.windowScene?.activationState == .foregroundActive }
        return active.first { $0.window?.isKeyWindow == true } ?? active.first
            ?? foreground.first { $0.window?.isKeyWindow == true } ?? foreground.first
    }

    func attach(_ scene: SceneNavigation) throws {
        scenes.removeAll { $0.scene == nil || $0.scene === scene }
        scenes.append(SceneReference(scene: scene))
        guard let target, let request = pending else { return }
        pending = nil
        switch request {
        case .scanner: try target.openStudentIDScanner()
        case .tab(let tab): target.openTab(tab)
        }
    }

    func openStudentIDScanner() throws {
        guard let target else {
            pending = .scanner
            return
        }
        pending = nil
        try target.openStudentIDScanner()
    }

    func openTab(_ tab: RootTab) {
        guard let target else {
            pending = .tab(tab)
            return
        }
        pending = nil
        target.openTab(tab)
    }

    func presentError(_ error: Error) {
        target?.presentError(error)
    }
}

/// Capture the owning window instead of inspecting unrelated scenes' sheets.
struct SceneWindowReader: UIViewRepresentable {
    let windowChanged: (UIWindow?) -> Void

    func makeUIView(context: Context) -> WindowView {
        let view = WindowView()
        view.windowChanged = windowChanged
        return view
    }

    func updateUIView(_ view: WindowView, context: Context) {
        view.windowChanged = windowChanged
    }

    final class WindowView: UIView {
        var windowChanged: ((UIWindow?) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            windowChanged?(window)
        }
    }
}
