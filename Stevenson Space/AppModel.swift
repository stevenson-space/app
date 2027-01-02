import Foundation
import SwiftUI
import Observation
import ScheduleKit
import StudentIDKit
import WidgetKit

/// Root observable store. Owns the resolver inputs (persisted via SharedStore),
/// derives today's timeline, and coordinates sync + notifications. All schedule
/// math lives in ScheduleKit; this type only orchestrates.
@Observable
@MainActor
final class AppModel {
    let navigation = AppNavigation()
    private var scheduleDataReady = false

    let store: SharedStore
    let catalog: BellScheduleCatalog
    private let syncService: ScheduleSyncService
    private let lunchSyncService: LunchMenuSyncService
    private let photoStore: StudentIDPhotoStore

    // MARK: Resolver inputs (every write goes through `store`)

    private(set) var config: UserConfig
    private(set) var overrides: [DayOverride]
    private(set) var prefs: NotificationPrefs
    private(set) var map: DayTypeMap?
    private(set) var fetchMetadata: FetchMetadata
    var isSyncing: Bool { scheduleSyncQueue.isRunning }
    /// Nil until the first successful lunch refresh; no menu ships with the app.
    private(set) var lunchMenu: LunchMenu?
    private(set) var lunchFetchMetadata: FetchMetadata
    var isLunchSyncing: Bool { lunchSyncQueue.isRunning }
    /// Only ever written from a screenshot the extractor read; there is no code
    /// path, in this type or the UI, that builds one from typed input.
    private(set) var studentID: StudentIDCard?
    private(set) var studentIDPhoto: UIImage?
    private(set) var studentIDPhotoHidden: Bool
    /// True from a new install's first launch until the student finishes or
    /// skips onboarding. Installs that were in use before it existed never are.
    /// Nil for the moment a first launch takes to tell which of the two it is.
    private(set) var needsOnboarding: Bool?

    // MARK: Derived

    private(set) var todayTimeline: DayTimeline
    /// Stored so SwiftUI observes boundary changes driven by the heartbeat.
    /// Computing this on demand would only track `todayTimeline`, which does
    /// not change when the clock crosses from passing into the next block.
    private(set) var currentState: MomentState
    /// The next upcoming school (or async) day — powers "done for today",
    /// weekend, and break screens.
    private(set) var nextSchoolDay: DayTimeline?
    /// Changes only at block boundaries, so the day list re-renders per
    /// boundary, not per second.
    private(set) var currentSpanID: String?
    private var lastComputedDay: DayKey

    private var dayChangeObserver: NSObjectProtocol?
    private var protectedDataObserver: NSObjectProtocol?

    // MARK: Time travel (DEBUG builds only)

    #if DEBUG
    var timeTravelOffset: TimeInterval = 0 {
        didSet {
            store.widgetTimeTravelOffset = timeTravelOffset
            refreshDerived()
            // Cheap when nothing changed (plan-hash short-circuit); keeps the
            // notification queue consistent with the traveled clock.
            rescheduleNotifications()
            reloadScheduleWidgets()
        }
    }
    var isTimeTraveling: Bool { timeTravelOffset != 0 }
    #endif

    init(store: SharedStore = SharedStore()) {
        self.store = store
        #if DEBUG
        // The app clock starts in real time on launch; clear the widget clock too.
        store.widgetTimeTravelOffset = 0
        #endif
        let preparedScheduleData = UIApplication.shared.isProtectedDataAvailable
        if preparedScheduleData {
            store.prepareScheduleDataForWidgets()
        }
        do {
            self.catalog = try BellScheduleCatalog.loadBundled()
        } catch {
            // The bundle ships inside the binary and is validated by tests;
            // failing to load it is a programmer error, not a runtime state.
            fatalError("Bundled bell schedules failed to load: \(error)")
        }
        self.syncService = ScheduleSyncService(store: store)
        self.lunchSyncService = LunchMenuSyncService(store: store)
        let photoStore = StudentIDPhotoStore()
        self.photoStore = photoStore

        // @Observable rewrites stored properties into computed accessors, so
        // work with locals until everything is assigned.
        let today = DayKey(date: Date())
        let config = store.userConfig
        let overrides = store.overrides
        let map = store.cachedMapData.flatMap { try? ScheduleDatesParser.parse($0) }
        self.config = config
        self.overrides = overrides
        self.map = map
        self.prefs = store.notificationPrefs
        self.fetchMetadata = store.fetchMetadata
        self.lunchMenu = LunchMenuLoader.load(cachedData: store.cachedLunchMenuData)
        self.lunchFetchMetadata = store.lunchFetchMetadata

        // Both the card and its photo are protected while the device is locked,
        // so a launch in that state legitimately reads nothing. Telling that
        // apart from "no ID saved" matters: the orphan cleanup below would
        // otherwise delete a photo whose card was merely unreadable.
        let idRead = store.readStudentIDData()
        let studentID = idRead.data.flatMap(StudentIDCard.decoded(from:))
        self.studentID = studentID
        self.studentIDPhotoHidden = store.studentIDPhotoHidden
        if studentID != nil {
            photoStore.reapplyProtectionIfPresent()
            self.studentIDPhoto = photoStore.loadData().flatMap(UIImage.init(data:))
        } else if idRead == .unavailable {
            self.studentIDPhoto = nil
        } else {
            // A photo with no card behind it is orphaned data; drop it rather
            // than keeping a face on disk for an ID that no longer exists.
            photoStore.remove()
            self.studentIDPhoto = nil
        }

        self.lastComputedDay = today
        let inputs = ResolverInputs(
            map: map,
            overrides: Dictionary(overrides.map { ($0.day, $0) }, uniquingKeysWith: { _, last in last }),
            config: config,
            catalog: catalog)
        let todayTimeline = resolveDay(today, inputs: inputs)
        self.todayTimeline = todayTimeline
        self.currentState = momentState(at: Date(), in: todayTimeline)

        self.nextSchoolDay = cachedNextSchoolDay(after: today)
        updateCurrentState()

        scheduleDataReady = preparedScheduleData
        if scheduleDataReady {
            // Before the first sync, which is what tells a new install from
            // one that was already in use.
            needsOnboarding = store.needsOnboarding()
            reloadScheduleWidgets()
        } else {
            // UIKit rarely reports protected data as available this early, so
            // the deciding usually waits for the scene to become active. An
            // answer already on record needs none, and every launch after the
            // first has one.
            needsOnboarding = store.recordedOnboardingNeed
        }

        dayChangeObserver = NotificationCenter.default.addObserver(
            forName: .NSCalendarDayChanged, object: nil, queue: nil
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refreshDerived() }
        }

        protectedDataObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.protectedDataDidBecomeAvailableNotification,
            object: nil, queue: nil
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.prepareWidgetDataIfNeeded()
                self?.reloadStudentIDIfUnread()
            }
        }
    }

    // MARK: - Clock

    func now() -> Date {
        #if DEBUG
        Date().addingTimeInterval(timeTravelOffset)
        #else
        Date()
        #endif
    }

    /// Offset views add to wall-clock dates from TimelineView contexts, so
    /// ticking UI follows time travel in DEBUG builds. Zero in release.
    var displayOffset: TimeInterval {
        #if DEBUG
        return timeTravelOffset
        #else
        return 0
        #endif
    }

    var today: DayKey { DayKey(date: now()) }

    // MARK: - Resolution

    private var overridesByDay: [DayKey: DayOverride] {
        Dictionary(overrides.map { ($0.day, $0) }, uniquingKeysWith: { _, last in last })
    }

    private var resolverInputs: ResolverInputs {
        ResolverInputs(map: map, overrides: overridesByDay, config: config, catalog: catalog)
    }

    func timeline(for day: DayKey) -> DayTimeline {
        resolveDay(day, inputs: resolverInputs)
    }

    /// Lunch follows the website's policy: only regular school days, never
    /// weekends, breaks, or the Summer bell schedule.
    func lunchMenu(for day: DayKey) -> LunchMenuDay? {
        LunchMenuLoader.menu(lunchMenu, for: day, inputs: resolverInputs)
    }

    /// The tab opens on today when lunch is served, otherwise the next day for
    /// which both the school calendar and the published menus have data.
    func preferredLunchDay(startingAt day: DayKey) -> DayKey {
        guard let lastDay = lunchMenu?.lastDay else { return day }

        var candidate = day
        while candidate <= lastDay {
            if lunchMenu(for: candidate) != nil { return candidate }
            candidate = candidate.advanced(by: 1)
        }
        return day
    }

    func refreshDerived() {
        let today = self.today
        lastComputedDay = today
        todayTimeline = timeline(for: today)
        nextSchoolDay = cachedNextSchoolDay(after: today)
        updateCurrentState()
    }

    /// The next-school-day *search* depends only on the day, the synced map, and
    /// overrides — never on personalization — so the found `DayKey` is cached and
    /// only the (up-to-450-day) scan is skipped. The single re-resolve keeps the
    /// returned timeline fresh when config changes.
    private struct NextDayCache {
        let today: DayKey
        let map: DayTypeMap?
        let overrides: [DayOverride]
        let foundDay: DayKey?
    }
    private var nextDayCache: NextDayCache?

    private func cachedNextSchoolDay(after today: DayKey) -> DayTimeline? {
        if let cache = nextDayCache, cache.today == today,
           cache.map == map, cache.overrides == overrides {
            return cache.foundDay.map { timeline(for: $0) }
        }
        let found = findNextSchoolDay(after: today)
        nextDayCache = NextDayCache(today: today, map: map,
                                    overrides: overrides, foundDay: found?.day)
        return found
    }

    /// Called once per second by the app heartbeat. Cheap: a state lookup plus
    /// guarded writes — Observation only fans out when a value actually changes
    /// (block boundary or midnight rollover).
    func tick() {
        if today != lastComputedDay {
            refreshDerived()
            return
        }
        updateCurrentState()
    }

    private func updateCurrentState() {
        let state = momentState(at: now(), in: todayTimeline)
        if state != currentState {
            currentState = state
        }

        let id: String?
        switch state {
        case .inBlock(let current, _): id = current.id
        case .passing(let from, _, _): id = "passing-\(from.id)"
        case .beforeSchool: id = "before"
        case .afterSchool: id = "after"
        default: id = nil
        }
        if id != currentSpanID {
            currentSpanID = id
        }
    }

    private func findNextSchoolDay(after day: DayKey, limit: Int = 450) -> DayTimeline? {
        var candidate = day.advanced(by: 1)
        for _ in 0..<limit {
            let timeline = timeline(for: candidate)
            if timeline.isSchoolDay || timeline.kind == .asynchronous {
                return timeline
            }
            candidate = candidate.advanced(by: 1)
        }
        return nil
    }

    // MARK: - Mutations (each persists, re-derives, and reschedules)

    func updateConfig(_ transform: (inout UserConfig) -> Void) {
        var updated = config
        transform(&updated)
        guard updated != config else { return }
        config = updated
        store.userConfig = updated
        refreshDerived()
        rescheduleNotifications()
        reloadScheduleWidgets()
    }

    func updatePrefs(_ transform: (inout NotificationPrefs) -> Void) {
        var updated = prefs
        transform(&updated)
        guard updated != prefs else { return }
        prefs = updated
        store.notificationPrefs = updated
        rescheduleNotifications()
    }

    func setOverride(day: DayKey, type: OverrideType) {
        // Re-selecting the same override is a no-op — skip the store write and
        // the resolve/reschedule churn it would trigger.
        if let existing = overrides.first(where: { $0.day == day }), existing.type == type {
            return
        }
        overrides.removeAll { $0.day == day }
        overrides.append(DayOverride(day: day, type: type))
        overrides.sort { $0.day < $1.day }
        store.overrides = overrides
        refreshDerived()
        rescheduleNotifications()
        reloadScheduleWidgets()
    }

    func removeOverride(day: DayKey) {
        overrides.removeAll { $0.day == day }
        store.overrides = overrides
        refreshDerived()
        rescheduleNotifications()
        reloadScheduleWidgets()
    }

    // MARK: - Student ID

    func setStudentIDPhotoHidden(_ hidden: Bool) {
        store.studentIDPhotoHidden = hidden
        studentIDPhotoHidden = hidden
    }

    func saveStudentID(_ extraction: StudentIDExtraction) throws {
        let encoded = try extraction.card.encoded()
        // The card and the photo are one thing to the student, so the photo
        // write has to be undone if the card write fails below: the new face
        // over the old card is worse than either import failing outright.
        let previousPhoto = photoStore.loadData()
        if let jpeg = extraction.photoJPEG {
            try photoStore.save(jpeg)
        } else {
            photoStore.remove()
        }
        do {
            // Last, and throwing: a card the student was told was saved but which
            // never reached the keychain would vanish at the next launch.
            try store.setStudentIDData(encoded)
        } catch {
            if let previousPhoto {
                _ = try? photoStore.save(previousPhoto)
            } else {
                photoStore.remove()
            }
            throw error
        }
        studentID = extraction.card
        studentIDPhoto = extraction.photoJPEG.flatMap(UIImage.init(data:))
    }

    func removeStudentID() throws {
        try store.setStudentIDData(nil)
        photoStore.remove()
        studentID = nil
        studentIDPhoto = nil
        setStudentIDPhotoHidden(false)
    }

    /// Picks up an ID that could not be read at launch because the device was
    /// locked. Both the card and the photo are protected until first unlock, and
    /// the app can be launched into the background before that happens.
    func reloadStudentIDIfUnread() {
        // The hide-photo flag is in the App Group plist, which is as unreadable
        // as the card itself before first unlock. Left alone it stays at the
        // `false` that a locked launch read, and a photo the student chose to
        // hide comes back for the rest of the session.
        studentIDPhotoHidden = store.studentIDPhotoHidden
        if studentID == nil {
            studentID = store.studentIDData.flatMap(StudentIDCard.decoded(from:))
        }
        guard studentID != nil, studentIDPhoto == nil else { return }
        studentIDPhoto = photoStore.loadData().flatMap(UIImage.init(data:))
    }

    /// School years roll over in August, so an ID imported last year is worth a
    /// gentle nudge — the number rarely changes, but the grade on the card does.
    var studentIDIsFromAnEarlierSchoolYear: Bool {
        guard let start = studentID?.schoolYearStart else { return false }
        let components = SchoolTime.calendar.dateComponents([.year, .month], from: now())
        guard let year = components.year, let month = components.month else { return false }
        return start < (month >= 8 ? year : year - 1)
    }

    // MARK: - Sync

    var mapURL: URL { store.mapURL }

    /// There is no setter on purpose: the data-source editor was removed, so the
    /// only supported source is the default one and the only move left is back
    /// to it. Re-adding a setter means re-adding the allow-list check in
    /// `SharedStore.isAllowedSource` at the call site too.
    func resetMapURL() {
        store.resetMapURL()
        invalidateETagAndResync()
    }

    private func invalidateETagAndResync() {
        Task {
            // Clear the ETag inside the sync actor (serialized with refresh),
            // then queue a forced resync rather than mutating the store directly.
            await syncService.invalidateETag()
            fetchMetadata = store.fetchMetadata
            await sync(force: true)
        }
    }

    private let scheduleSyncQueue = SyncQueue()
    private let lunchSyncQueue = SyncQueue()

    func sync(force: Bool) async {
        // Skip a throttled automatic check before it reaches the queue, so it
        // never marks the feed busy and hides an overdue reminder for a frame.
        if !force, ScheduleSyncService.isThrottled(fetchMetadata, at: Date()) {
            return
        }
        await scheduleSyncQueue.run(force: force) { [weak self] in
            await self?.performSync(force: force)
        }
    }

    private func performSync(force: Bool) async {
        // Throttling runs on the real clock even while time-traveling.
        let result = await syncService.refresh(force: force, now: Date())
        fetchMetadata = store.fetchMetadata
        if result == .updated { reloadScheduleWidgets() }
        if result == .updated, let cached = store.cachedMapData {
            map = try? ScheduleDatesParser.parse(cached)
            refreshDerived()
            rescheduleNotifications()
        }
    }

    func syncLunch(force: Bool) async {
        if !force, LunchMenuSyncService.isThrottled(
            lunchFetchMetadata, hasMenu: lunchMenu != nil, at: Date()) {
            return
        }
        await lunchSyncQueue.run(force: force) { [weak self] in
            await self?.performLunchSync(force: force)
        }
    }

    private func performLunchSync(force: Bool) async {
        let result = await lunchSyncService.refresh(force: force, now: Date())
        lunchFetchMetadata = store.lunchFetchMetadata
        if result == .updated {
            lunchMenu = LunchMenuLoader.load(cachedData: store.cachedLunchMenuData)
            reloadLunchWidgets()
        }
    }

    func handleScenePhase(_ phase: ScenePhase) {
        guard phase == .active else { return }
        // A transient keychain error may not emit a protected-data notification;
        // retry the launch-time read whenever the app returns to the foreground.
        prepareWidgetDataIfNeeded()
        reloadStudentIDIfUnread()
        if today != lastComputedDay {
            refreshDerived()
        }
        rescheduleNotifications()
        Task { await refreshNotificationAuthorization() }
        Task { await sync(force: false) }
        Task { await syncLunch(force: false) }
    }

    // MARK: - Widgets

    private func reloadLunchWidgets() {
        WidgetCenter.shared.reloadTimelines(ofKind: LunchWidgetTimelinePlanner.kind)
    }

    private func reloadScheduleWidgets() {
        reloadLunchWidgets()
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetTimelinePlanner.kind)
    }

    private func prepareWidgetDataIfNeeded() {
        guard !scheduleDataReady, UIApplication.shared.isProtectedDataAvailable else { return }
        store.prepareScheduleDataForWidgets()
        config = store.userConfig
        overrides = store.overrides
        prefs = store.notificationPrefs
        map = store.cachedMapData.flatMap { try? ScheduleDatesParser.parse($0) }
        fetchMetadata = store.fetchMetadata
        lunchMenu = LunchMenuLoader.load(cachedData: store.cachedLunchMenuData)
        lunchFetchMetadata = store.lunchFetchMetadata
        needsOnboarding = store.needsOnboarding()
        scheduleDataReady = true
        refreshDerived()
        rescheduleNotifications()
        reloadScheduleWidgets()
    }

    func prepareForNavigation() {
        #if DEBUG
        timeTravelOffset = 0
        #endif
        refreshDerived()
    }

    // MARK: - Onboarding

    func completeOnboarding() {
        guard needsOnboarding == true else { return }
        store.completeOnboarding()
        needsOnboarding = false
    }

    // MARK: - Notifications

    private(set) var notificationAuthDenied = false

    func refreshNotificationAuthorization() async {
        let denied = await NotificationScheduler.shared.isAuthorizationDenied()
        if denied != notificationAuthDenied {
            notificationAuthDenied = denied
        }
    }

    /// Enabling a notification feature must clear the system permission first;
    /// on denial the toggle snaps back and Settings explains why.
    func setNotificationFeatureEnabled(_ feature: WritableKeyPath<NotificationPrefs, Bool>, _ enabled: Bool) {
        guard enabled else {
            updatePrefs { $0[keyPath: feature] = false }
            return
        }
        Task { await enableNotificationFeatures([feature]) }
    }

    /// Asks for permission if it has never been asked for, then turns the
    /// features on, or off if it was refused. Returns whether they are on.
    @discardableResult
    func enableNotificationFeatures(_ features: [WritableKeyPath<NotificationPrefs, Bool>]) async -> Bool {
        let granted = await NotificationScheduler.shared.ensureAuthorization()
        notificationAuthDenied = !granted
        updatePrefs { prefs in
            for feature in features { prefs[keyPath: feature] = granted }
        }
        return granted
    }

    /// A fixed reference Monday run on `family` with the student's own classes,
    /// for the notification settings to preview alerts on. Previews come from
    /// the real planner, so they're worded exactly like the alerts that arrive,
    /// without picking up real-date labels or Friday advisory collapse.
    func notificationPreviewDay(running family: BellFamily) -> DayTimeline {
        // 2001-01-01 is a Monday, matching `standardTemplate`.
        let referenceMonday = DayKey(year: 2001, month: 1, day: 1)
        let inputs = ResolverInputs(
            overrides: [referenceMonday: DayOverride(day: referenceMonday, type: .bell(family: family))],
            config: config,
            catalog: catalog,
            years: [])
        return resolveDay(referenceMonday, inputs: inputs)
    }

    func rescheduleNotifications() {
        let prefs = self.prefs
        // Three days back let tomorrow's day off see the weekday before it
        // (Friday, for a Monday holiday); past alerts are dropped anyway.
        let days = prefs.anyEnabled ? (-3..<14).map { timeline(for: today.advanced(by: $0)) } : []
        let now = self.now()
        let timeFormat = config.timeFormat
        Task {
            await NotificationScheduler.shared.reschedule(
                days: days, prefs: prefs, now: now, timeFormat: timeFormat)
        }
    }
}
