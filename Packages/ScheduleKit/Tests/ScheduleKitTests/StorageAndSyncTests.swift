import Testing
import Foundation
@testable import ScheduleKit

/// Isolated UserDefaults per test, and a keychain stand-in so no test ever
/// touches the host's real one.
private func makeStore() -> (SharedStore, UserDefaults, String) {
    let (store, defaults, suite, _) = makeStoreWithSecrets()
    return (store, defaults, suite)
}

private func makeStoreWithSecrets() -> (SharedStore, UserDefaults, String, InMemorySecretStore) {
    let suiteName = "sk-tests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    let secrets = InMemorySecretStore()
    return (SharedStore(defaults: defaults, secrets: secrets), defaults, suiteName, secrets)
}

/// Stands in for a pre-App-Group install: a scratch suite playing the part of
/// `UserDefaults.standard`, so the upgrade path is testable without writing the
/// host's own defaults.
private struct UpgradedInstall {
    let store: SharedStore
    let suite: UserDefaults
    let legacy: UserDefaults
    let secrets: InMemorySecretStore
    private let suiteName: String
    private let legacyName: String

    init() {
        suiteName = "sk-tests-\(UUID().uuidString)"
        legacyName = "sk-tests-legacy-\(UUID().uuidString)"
        suite = UserDefaults(suiteName: suiteName)!
        legacy = UserDefaults(suiteName: legacyName)!
        secrets = InMemorySecretStore()
        store = SharedStore(defaults: suite, secrets: secrets, legacyDefaults: legacy)
    }

    func tearDown() {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
        UserDefaults.standard.removePersistentDomain(forName: legacyName)
    }
}

/// Reads as an empty keychain but refuses every write — the shape of a
/// keychain that is reachable but not writable (a missing entitlement, say).
private struct WriteRefusingSecretStore: SecretStore {
    func read(_ key: String) -> SecretReadResult { .missing }
    func write(_ data: Data?, for key: String) throws {
        throw SecretStoreError(status: -34018)
    }
}

@Suite struct SharedStoreTests {
    @Test func configRoundTrip() {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        var config = UserConfig(lunch: SplitAssignment(basePeriod: 5, choice: .b))
        config.freePeriods = [7]
        config.customizations["3"] = PeriodCustomization(name: "AP Bio", room: "214")
        config.appearance = .dark
        store.userConfig = config
        #expect(store.userConfig == config)
    }

    @Test func overridesRoundTripAndIndexByDay() {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        let override = DayOverride(
            day: day(2026, 12, 17),
            type: .bell(family: .earlyDismissal, rotation: .rotation2))
        store.overrides = [override]
        #expect(store.overrides == [override])
        #expect(store.overridesByDay[day(2026, 12, 17)] == override)
    }

    @Test func studentIDDataRoundTripsAndClears() throws {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(store.readStudentIDData() == .missing)
        let payload = Data(#"{"idNumber":"59435"}"#.utf8)
        try store.setStudentIDData(payload)
        #expect(store.readStudentIDData() == .value(payload))
        #expect(store.studentIDData == payload)

        try store.setStudentIDData(nil)
        #expect(store.studentIDData == nil)
        // The identity bytes never live in the preferences plist.
        #expect(defaults.object(forKey: "sk.studentID") == nil)
    }

    @Test func studentIDNeverTouchesUserDefaults() throws {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        try store.setStudentIDData(Data(#"{"idNumber":"59435"}"#.utf8))
        let plist = defaults.dictionaryRepresentation()
        for (key, value) in plist where key.hasPrefix("sk.") {
            #expect((value as? Data).map { String(decoding: $0, as: UTF8.self) }?
                .contains("59435") != true, "\(key) carries the ID number")
        }
    }

    @Test func aLockedKeychainIsNotAnEmptyOne() throws {
        let (store, defaults, suite, secrets) = makeStoreWithSecrets()
        defer { defaults.removePersistentDomain(forName: suite) }

        try store.setStudentIDData(Data(#"{"idNumber":"59435"}"#.utf8))
        secrets.isUnavailable = true
        // Reported as unreadable, not absent, so nothing downstream concludes
        // the student has no ID and cleans up after it.
        #expect(store.readStudentIDData() == .unavailable)
    }

    @Test func migratesAStudentIDLeftInUserDefaults() {
        let (store, defaults, suite, secrets) = makeStoreWithSecrets()
        defer { defaults.removePersistentDomain(forName: suite) }

        let payload = Data(#"{"idNumber":"59435"}"#.utf8)
        defaults.set(payload, forKey: "sk.studentID")
        store.migrateStudentIDToKeychainIfNeeded()

        #expect(secrets.read("sk.studentID") == .value(payload))
        #expect(defaults.object(forKey: "sk.studentID") == nil)
    }

    @Test func servesAndMigratesALegacyCardWhenTheFirstLaunchWasLocked() {
        let (store, defaults, suite, secrets) = makeStoreWithSecrets()
        defer { defaults.removePersistentDomain(forName: suite) }

        // Upgraded install launched into the background before first unlock:
        // the migration deferred, so the card is still only in the plist.
        let payload = Data(#"{"idNumber":"59435"}"#.utf8)
        defaults.set(payload, forKey: "sk.studentID")
        secrets.isUnavailable = true
        store.migrateStudentIDToKeychainIfNeeded()
        #expect(store.readStudentIDData() == .unavailable)

        // The device unlocks. Nothing runs the migration again for the life of
        // the process, so the read has to pick it up or the ID stays invisible.
        secrets.isUnavailable = false
        #expect(store.readStudentIDData() == .value(payload))
        #expect(secrets.read("sk.studentID") == .value(payload))
        #expect(defaults.object(forKey: "sk.studentID") == nil)
    }

    @Test func stillServesTheLegacyCardWhenTheKeychainWriteKeepsFailing() {
        let suiteName = "sk-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = SharedStore(defaults: defaults, secrets: WriteRefusingSecretStore())

        let payload = Data(#"{"idNumber":"59435"}"#.utf8)
        defaults.set(payload, forKey: "sk.studentID")

        // A keychain that reads empty but refuses every write. Reporting the
        // card missing here would orphan-delete the student's photo while the
        // card itself is sitting right there in the plist.
        #expect(store.readStudentIDData() == .value(payload))
        #expect(defaults.data(forKey: "sk.studentID") == payload)
    }

    @Test func keepsTheLegacyBlobWhenTheKeychainWriteFails() {
        let (store, defaults, suite, secrets) = makeStoreWithSecrets()
        defer { defaults.removePersistentDomain(forName: suite) }

        let payload = Data(#"{"idNumber":"59435"}"#.utf8)
        defaults.set(payload, forKey: "sk.studentID")
        // A background launch while the device is still locked.
        secrets.isUnavailable = true
        store.migrateStudentIDToKeychainIfNeeded()
        #expect(defaults.data(forKey: "sk.studentID") == payload)

        secrets.isUnavailable = false
        store.migrateStudentIDToKeychainIfNeeded()
        #expect(secrets.read("sk.studentID") == .value(payload))
        #expect(defaults.object(forKey: "sk.studentID") == nil)
    }

    @Test func theAppGroupMigrationKeepsIdentityPrivateUntilTheKeychainHasIt() {
        let install = UpgradedInstall()
        defer { install.tearDown() }

        // A pre-App-Group install, its card still in the plist, upgrading on a
        // background launch before first unlock.
        let payload = Data(#"{"idNumber":"59435"}"#.utf8)
        install.legacy.set(payload, forKey: "sk.studentID")
        install.secrets.isUnavailable = true
        install.store.migrateFromStandardIfNeeded()
        install.store.migrateStudentIDToKeychainIfNeeded()

        // A locked launch must not expose the private card to extensions.
        #expect(install.suite.object(forKey: "sk.studentID") == nil)
        #expect(install.legacy.data(forKey: "sk.studentID") == payload)

        install.secrets.isUnavailable = false
        install.store.migrateStudentIDToKeychainIfNeeded()

        #expect(install.secrets.read("sk.studentID") == .value(payload))
        #expect(install.suite.object(forKey: "sk.studentID") == nil)
        #expect(install.legacy.object(forKey: "sk.studentID") == nil)
    }

    @Test(arguments: [false, true])
    func widgetPreparationRetriesIdentityMigrationAfterUnlock(hasSavedCard: Bool) throws {
        let install = UpgradedInstall()
        defer { install.tearDown() }
        let legacyCard = Data("legacy card".utf8)
        let savedCard = Data("newer saved card".utf8)
        if hasSavedCard { try install.secrets.write(savedCard, for: "sk.studentID") }
        let config = UserConfig(freePeriods: [7])
        install.legacy.set(try JSONEncoder().encode(config), forKey: "sk.userConfig")
        install.legacy.set(true, forKey: "sk.studentIDPhotoHidden")
        install.legacy.set(legacyCard, forKey: "sk.studentID")
        install.secrets.isUnavailable = true

        install.store.prepareScheduleDataForWidgets()
        #expect(install.suite.object(forKey: "sk.studentID") == nil)
        #expect(install.legacy.data(forKey: "sk.studentID") == legacyCard)
        #expect(try SharedStore.readScheduleData(from: install.suite).config == config)
        #expect(install.store.studentIDPhotoHidden)
        #expect(install.suite.bool(forKey: "sk.migratedToAppGroup"))

        install.secrets.isUnavailable = false
        install.store.prepareScheduleDataForWidgets()
        #expect(install.secrets.read("sk.studentID") == .value(hasSavedCard ? savedCard : legacyCard))
        #expect(install.suite.object(forKey: "sk.studentID") == nil)
        #expect(install.legacy.object(forKey: "sk.studentID") == nil)
    }

    @Test func failedKeychainWriteDoesNotShareOrDiscardTheStandardCard() {
        let install = UpgradedInstall()
        defer { install.tearDown() }
        let payload = Data("legacy card".utf8)
        install.legacy.set(payload, forKey: "sk.studentID")
        let store = SharedStore(defaults: install.suite, secrets: WriteRefusingSecretStore(),
                                legacyDefaults: install.legacy)
        store.prepareScheduleDataForWidgets()
        #expect(install.suite.object(forKey: "sk.studentID") == nil)
        #expect(install.legacy.data(forKey: "sk.studentID") == payload)
        #expect(store.readStudentIDData() == .value(payload))
        #expect(!install.suite.bool(forKey: "sk.migratedToAppGroup"))
    }

    @Test func aCardStrandedInTheStandardDefaultsIsClearedOnALaterLaunch() {
        let install = UpgradedInstall()
        defer { install.tearDown() }

        // What a version that cleaned up only the suite left behind: the card
        // is safely in the keychain, its plaintext twin still in the old plist.
        let payload = Data(#"{"idNumber":"59435"}"#.utf8)
        try? install.secrets.write(payload, for: "sk.studentID")
        install.legacy.set(payload, forKey: "sk.studentID")
        install.suite.set(true, forKey: "sk.migratedToAppGroup")

        install.store.migrateFromStandardIfNeeded()
        install.store.migrateStudentIDToKeychainIfNeeded()

        #expect(install.legacy.object(forKey: "sk.studentID") == nil)
        #expect(install.suite.object(forKey: "sk.studentID") == nil)
        #expect(install.store.readStudentIDData() == .value(payload))
    }

    @Test func savingACardClearsAnyPlaintextCopyInBothPlists() throws {
        let install = UpgradedInstall()
        defer { install.tearDown() }

        install.legacy.set(Data(#"{"idNumber":"59435"}"#.utf8), forKey: "sk.studentID")
        install.suite.set(Data(#"{"idNumber":"59435"}"#.utf8), forKey: "sk.studentID")

        try install.store.setStudentIDData(Data(#"{"idNumber":"11111"}"#.utf8))

        #expect(install.suite.object(forKey: "sk.studentID") == nil)
        #expect(install.legacy.object(forKey: "sk.studentID") == nil)
    }

    @Test func studentIDIsExcludedFromTheAppGroupMigration() {
        #expect(!SharedStore.migratableKeys.contains("sk.studentID"))
    }

    // MARK: - First-run onboarding

    @Test func aNewInstallOwesOnboardingUntilItIsCompleted() {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(store.needsOnboarding())
        store.completeOnboarding()
        #expect(!store.needsOnboarding())
    }

    @Test func theFirstSyncDoesNotMakeANewInstallLookUsed() {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(store.needsOnboarding())
        // What a first launch writes before the student gets anywhere.
        var metadata = FetchMetadata()
        metadata.recordAttempt(at: Date())
        store.fetchMetadata = metadata
        store.cachedMapData = Data("{}".utf8)

        #expect(store.needsOnboarding())
        #expect(SharedStore(defaults: defaults, secrets: InMemorySecretStore()).needsOnboarding())
    }

    @Test func anInstallThatPredatesOnboardingNeverOwesIt() {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        // Every launch of an earlier version recorded at least a sync attempt.
        var metadata = FetchMetadata()
        metadata.recordAttempt(at: Date())
        store.fetchMetadata = metadata

        #expect(!store.needsOnboarding())
        #expect(!store.needsOnboarding())
    }

    @Test func aSavedStudentIDAloneDoesNotCountAsEarlierUse() throws {
        // The keychain outlives the app being deleted, so a reinstall can find
        // a card with nothing else: that student still gets onboarding.
        let (store, defaults, suite, _) = makeStoreWithSecrets()
        defer { defaults.removePersistentDomain(forName: suite) }

        try store.setStudentIDData(Data("card".utf8))
        #expect(store.needsOnboarding())
    }

    @Test func noOnboardingAnswerIsOnRecordUntilOneIsDecided() {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        // Looking for a recorded answer must not decide one.
        #expect(store.recordedOnboardingNeed == nil)
        #expect(store.recordedOnboardingNeed == nil)

        #expect(store.needsOnboarding())
        #expect(store.recordedOnboardingNeed == true)
        store.completeOnboarding()
        #expect(store.recordedOnboardingNeed == false)
    }

    @Test func mapURLDefaultsAndReset() {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(store.mapURL == SharedStore.defaultMapURL)
        #expect(store.isUsingDefaultMapURL)

        // Still honoured when it names an approved source, so an install that
        // persisted one before the editor was removed keeps working.
        let sameHost = "https://stevenson.space/api/v2/schedule-dates.json"
        defaults.set(sameHost, forKey: "sk.mapURL")
        #expect(store.mapURL.absoluteString == sameHost)
        #expect(!store.isUsingDefaultMapURL)

        store.resetMapURL()
        #expect(store.mapURL == SharedStore.defaultMapURL)
    }

    @Test func mapURLFallsBackToTheDefaultForAnySourceNotOnTheAllowList() {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        for raw in ["http://stevenson.space/api/v1/a.json",            // not HTTPS
                    // The repository file earlier versions read directly.
                    "https://raw.githubusercontent.com/stevenson-space/shs/main/src/data/schedule-dates.json",
                    "https://evil.example.com/dates.json",             // wrong host
                    "https://stevenson.space.example.com/a.json",      // lookalike host
                    "https://stevenson.space:8443/api/v1/a.json",      // odd port
                    "https://user:pw@stevenson.space/api/v1/a.json",   // credentials
                    "file:///etc/passwd",
                    "not a url at all"] {
            defaults.set(raw, forKey: "sk.mapURL")
            #expect(store.mapURL == SharedStore.defaultMapURL, "accepted \(raw)")
        }
    }

    @Test func retiringACustomMapURLClearsIt() {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        defaults.set("https://stevenson.space/api/v2/schedule-dates.json", forKey: "sk.mapURL")
        store.retireCustomMapURLIfNeeded()
        #expect(defaults.object(forKey: "sk.mapURL") == nil)
    }

    @Test func tolerantDecodingOfOlderBlobs() throws {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        // A blob from a hypothetical older version, missing newer fields.
        defaults.set(Data(#"{"lunch":{"basePeriod":4,"choice":"A"}}"#.utf8), forKey: "sk.userConfig")
        let config = store.userConfig
        #expect(config.lunch == SplitAssignment(basePeriod: 4, choice: .a))
        #expect(config.freePeriods.isEmpty)
        #expect(config.timeFormat == .system)
        #expect(config.appearance == .system)

        defaults.set(Data(#"{"blockEndEnabled":true}"#.utf8), forKey: "sk.notificationPrefs")
        let prefs = store.notificationPrefs
        #expect(prefs.blockEndEnabled)
        #expect(prefs.blockEndLeadMinutes == 5)

        // Saved before the day-before alert existed: it stays off, at 8 PM.
        defaults.set(Data(#"{"morningEnabled":true,"morningTime":{"hour":6,"minute":45}}"#.utf8),
                     forKey: "sk.notificationPrefs")
        let morningOnly = store.notificationPrefs
        #expect(morningOnly.morningEnabled)
        #expect(morningOnly.morningTime == HourMinute(hour: 6, minute: 45))
        #expect(!morningOnly.dayBeforeEnabled)
        #expect(morningOnly.dayBeforeTime == HourMinute(hour: 20, minute: 0))
    }

    @Test func defaultsWhenEmpty() {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(store.userConfig == UserConfig())
        #expect(store.overrides.isEmpty)
        #expect(store.cachedMapData == nil)
        #expect(store.fetchMetadata == FetchMetadata())
        #expect(store.cachedLunchMenuData == nil)
        #expect(store.lunchFetchMetadata == FetchMetadata())
        #expect(!store.notificationPrefs.anyEnabled)
    }
}

// MARK: - Sync

/// URLProtocol stub: each test installs a handler returning (status, headers, body).
final class StubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (Int, [String: String], Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        do {
            let (status, headers, body) = try handler(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: status,
                                           httpVersion: "HTTP/1.1", headerFields: headers)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

/// The `If-None-Match` header of each request a stub served, in order. Stub
/// handlers run on URLSession's queue, so access is locked.
private final class ConditionalHeaderLog: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String?] = []

    func record(_ request: URLRequest) {
        lock.lock()
        storage.append(request.value(forHTTPHeaderField: "If-None-Match"))
        lock.unlock()
    }

    var headers: [String?] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

@Suite(.serialized) struct SyncServiceTests {
    let validJSON = Data(#"{"Late Arrival": ["9/18/2026"]}"#.utf8)
    let updatedJSON = Data(#"{"Late Arrival": ["9/18/2026", "10/16/2026"]}"#.utf8)

    func makeService(_ store: SharedStore) -> ScheduleSyncService {
        let session = ScheduleSyncService.makeSession(protocolClasses: [StubURLProtocol.self])
        return ScheduleSyncService(store: store, session: session)
    }

    /// What the API serves: the map inside an envelope restamped by every build.
    func envelope(_ dates: String, generatedAt: String = "2026-11-09T07:44:09.498Z") -> Data {
        Data(#"{"version": 1, "generatedAt": "\#(generatedAt)", "signature": "c283", "scheduleDates": \#(dates)}"#.utf8)
    }

    @Test func fetchesTheDayTypeMapFromTheWebsiteAPI() async {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let body = envelope(#"{"Late Arrival": ["9/18/2026"]}"#)
        StubURLProtocol.handler = { request in
            #expect(request.url?.absoluteString == "https://stevenson.space/api/v1/schedule-dates.json")
            return (200, ["ETag": "\"abc\""], body)
        }

        #expect(await makeService(store).refresh(force: true) == .updated)

        #expect(store.cachedMapData == body)
        let map = store.cachedMapData.flatMap { try? ScheduleDatesParser.parse($0) }
        #expect(map?.match(day(2026, 9, 18))?.family == .bell(.lateArrival))
    }

    @Test func aRebuildListingTheSameDatesIsNotModified() async {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let dates = #"{"Late Arrival": ["9/18/2026"]}"#
        let monday = envelope(dates)
        let tuesday = envelope(dates, generatedAt: "2026-11-10T07:44:11.020Z")
        let t0 = TestSupport.at(day(2026, 11, 9), 12, 0)
        let t1 = TestSupport.at(day(2026, 11, 10), 12, 0)
        store.cachedMapData = monday
        store.fetchMetadata = FetchMetadata(lastSuccess: t0, lastChanged: t0, etag: "\"monday\"")
        StubURLProtocol.handler = { _ in (200, ["ETag": "\"tuesday\""], tuesday) }

        // The nightly build moved the stamp and the ETag, not the calendar.
        #expect(await makeService(store).refresh(force: true, now: t1) == .notModified)

        #expect(store.fetchMetadata.lastChanged == t0)
        #expect(store.fetchMetadata.lastSuccess == t1)
        // The cache follows the ETag, so a later 304 refers to what is held.
        #expect(store.fetchMetadata.etag == "\"tuesday\"")
        #expect(store.cachedMapData == tuesday)
    }

    @Test func aMapCachedBeforeTheAPIIsComparedByItsDates() async {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        // An upgraded install: the bare map, as the old source served it.
        store.cachedMapData = validJSON
        let same = envelope(#"{"Late Arrival": ["9/18/2026"]}"#)
        StubURLProtocol.handler = { _ in (200, [:], same) }
        let service = makeService(store)

        #expect(await service.refresh(force: true) == .notModified)
        #expect(store.fetchMetadata.lastChanged == nil)

        let updated = envelope(#"{"Late Arrival": ["9/18/2026", "10/16/2026"]}"#)
        StubURLProtocol.handler = { _ in (200, [:], updated) }
        #expect(await service.refresh(force: true) == .updated)
        #expect(store.cachedMapData == updated)
    }

    @Test func successfulFetchCommitsDataEtagAndTimestamps() async {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let json = validJSON
        StubURLProtocol.handler = { _ in (200, ["ETag": "\"abc\""], json) }

        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let result = await makeService(store).refresh(force: true, now: t0)

        #expect(result == .updated)
        #expect(store.cachedMapData == validJSON)
        let meta = store.fetchMetadata
        #expect(meta.etag == "\"abc\"")
        #expect(meta.lastSuccess == t0)
        #expect(meta.lastChanged == t0)
        #expect(meta.lastError == nil)
    }

    @Test func notModified304KeepsContentButRecordsSuccess() async {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        store.cachedMapData = validJSON
        let t0 = TestSupport.at(day(2026, 9, 1), 12, 0)
        let t1 = TestSupport.at(day(2026, 9, 10), 12, 0)
        store.fetchMetadata = FetchMetadata(lastSuccess: t0, lastChanged: t0, etag: "\"abc\"")
        #expect(store.fetchMetadata.isUpdateCheckOverdue(at: t1))
        StubURLProtocol.handler = { request in
            #expect(request.value(forHTTPHeaderField: "If-None-Match") == "\"abc\"")
            return (304, [:], Data())
        }

        let result = await makeService(store).refresh(force: true, now: t1)

        #expect(result == .notModified)
        #expect(store.cachedMapData == validJSON)
        #expect(store.fetchMetadata.lastSuccess == t1)
        #expect(store.fetchMetadata.lastChanged == t0)
        #expect(!store.fetchMetadata.isUpdateCheckOverdue(at: t1))
    }

    @Test func notModifiedWithoutACacheRefetchesOnceInFull() async {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        store.fetchMetadata = FetchMetadata(etag: "\"abc\"")
        let json = validJSON
        let log = ConditionalHeaderLog()
        StubURLProtocol.handler = { request in
            log.record(request)
            if request.value(forHTTPHeaderField: "If-None-Match") == nil {
                return (200, ["ETag": "\"def\""], json)
            }
            return (304, [:], Data())
        }

        let result = await makeService(store).refresh(force: true)

        let expected: [String?] = ["\"abc\"", nil]
        #expect(result == .updated)
        #expect(log.headers == expected)
        #expect(store.cachedMapData == validJSON)
        #expect(store.fetchMetadata.etag == "\"def\"")
    }

    @Test func repeated304WithoutACacheFailsInsteadOfLooping() async {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        store.fetchMetadata = FetchMetadata(etag: "\"abc\"")
        let log = ConditionalHeaderLog()
        StubURLProtocol.handler = { request in
            log.record(request)
            return (304, [:], Data())
        }

        let result = await makeService(store).refresh(force: true)

        // One conditional request, one unconditional refetch, then stop.
        let expected: [String?] = ["\"abc\"", nil]
        #expect(result == .failed("HTTP 304"))
        #expect(log.headers == expected)
        #expect(store.cachedMapData == nil)
        #expect(store.fetchMetadata.etag == nil)
        #expect(store.fetchMetadata.lastError == "HTTP 304")
        #expect(store.fetchMetadata.lastSuccess == nil)
    }

    @Test func a304ToAFreshInstallFailsWithoutRetrying() async {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let log = ConditionalHeaderLog()
        StubURLProtocol.handler = { request in
            log.record(request)
            return (304, [:], Data())
        }

        let result = await makeService(store).refresh(force: true)

        let expected: [String?] = [nil]
        #expect(result == .failed("HTTP 304"))
        #expect(log.headers == expected)
        #expect(store.cachedMapData == nil)
    }

    @Test func a304ToAnUnconditionalRequestFailsEvenWithACache() async {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        store.cachedMapData = validJSON
        let t0 = TestSupport.at(day(2026, 9, 1), 12, 0)
        let t1 = TestSupport.at(day(2026, 9, 10), 12, 0)
        store.fetchMetadata = FetchMetadata(lastSuccess: t0, lastChanged: t0, etag: "\"abc\"")
        let log = ConditionalHeaderLog()
        StubURLProtocol.handler = { request in
            log.record(request)
            return (304, [:], Data())
        }
        let service = makeService(store)
        // As after a data-source reset: the ETag is gone, the cache is not.
        await service.invalidateETag()

        let result = await service.refresh(force: true, now: t1)

        let expected: [String?] = [nil]
        #expect(result == .failed("HTTP 304"))
        #expect(log.headers == expected)
        #expect(store.cachedMapData == validJSON)
        #expect(store.fetchMetadata.lastSuccess == t0)
        #expect(store.fetchMetadata.lastError == "HTTP 304")
        #expect(store.fetchMetadata.isUpdateCheckOverdue(at: t1))
    }

    @Test(arguments: [false, true])
    func offlineRetriesPreserveTheFirstAttemptAcrossLaunches(legacy: Bool) async {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = TestSupport.at(day(2026, 9, 1), 12, 0)
        let later = TestSupport.at(day(2026, 9, 9), 12, 0)
        if legacy {
            store.fetchMetadata = FetchMetadata(lastAttempt: first, lastError: "Offline")
        }
        StubURLProtocol.handler = { _ in throw URLError(.notConnectedToInternet) }
        if !legacy {
            _ = await makeService(store).refresh(force: false, now: first)
            #expect(!store.fetchMetadata.isUpdateCheckOverdue(at: first))
        }

        let reopenedStore = SharedStore(defaults: defaults, secrets: InMemorySecretStore())
        _ = await makeService(reopenedStore).refresh(force: false, now: later)
        #expect(reopenedStore.fetchMetadata.firstAttempt == first)
        #expect(reopenedStore.fetchMetadata.lastSuccess == nil)
        #expect(reopenedStore.fetchMetadata.isUpdateCheckOverdue(at: later))
    }

    @Test(arguments: [
        "<html>oops</html>",
        #"{"scheduleDates": null, "No School": ["9/18/2026"]}"#,
        #"{"scheduleDates": ["9/18/2026"]}"#,
    ])
    func garbagePayloadNeverTouchesLastGoodCache(payload: String) async {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        store.cachedMapData = validJSON
        StubURLProtocol.handler = { _ in (200, [:], Data(payload.utf8)) }

        let result = await makeService(store).refresh(force: true)

        guard case .failed = result else {
            Issue.record("expected failure, got \(result)"); return
        }
        #expect(store.cachedMapData == validJSON)
        #expect(store.fetchMetadata.lastError != nil)
        #expect(store.fetchMetadata.lastSuccess == nil)
    }

    @Test func httpErrorRecordsFailureAndKeepsCache() async {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        store.cachedMapData = validJSON
        StubURLProtocol.handler = { _ in (500, [:], Data()) }

        let result = await makeService(store).refresh(force: true)
        #expect(result == .failed("HTTP 500"))
        #expect(store.cachedMapData == validJSON)
        #expect(store.fetchMetadata.lastError == "HTTP 500")
    }

    @Test func transportErrorRecordsFailureAndKeepsCache() async {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        store.cachedMapData = validJSON
        let transportError = URLError(.notConnectedToInternet)
        StubURLProtocol.handler = { _ in throw transportError }

        let result = await makeService(store).refresh(force: true)
        #expect(result == .failed(transportError.localizedDescription))
        #expect(store.cachedMapData == validJSON)
        #expect(store.fetchMetadata.lastError != nil)
        #expect(store.fetchMetadata.lastSuccess == nil)
    }

    @Test func byteIdenticalContentIsNotModified() async {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        store.cachedMapData = validJSON
        let json = validJSON
        StubURLProtocol.handler = { _ in (200, [:], json) }

        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let result = await makeService(store).refresh(force: true, now: t0)
        #expect(result == .notModified)
        #expect(store.fetchMetadata.lastChanged == nil)
        #expect(store.fetchMetadata.lastSuccess == t0)
        #expect(!store.fetchMetadata.isUpdateCheckOverdue(at: t0))
    }

    @Test func changedContentUpdatesCache() async {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        store.cachedMapData = validJSON
        let json = updatedJSON
        StubURLProtocol.handler = { _ in (200, [:], json) }

        let result = await makeService(store).refresh(force: true)
        #expect(result == .updated)
        #expect(store.cachedMapData == updatedJSON)
    }

    @Test func throttleSkipsRecentAttemptsUnlessForced() async {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let json = validJSON
        StubURLProtocol.handler = { _ in (200, [:], json) }
        let service = makeService(store)

        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        _ = await service.refresh(force: true, now: t0)

        let soon = t0.addingTimeInterval(600)
        #expect(await service.refresh(force: false, now: soon) == .skippedThrottled)
        // A forced refresh runs anyway — and restarts the throttle window.
        #expect(await service.refresh(force: true, now: soon) == .notModified)

        let later = soon.addingTimeInterval(ScheduleSyncService.throttleInterval + 1)
        #expect(await service.refresh(force: false, now: later) == .notModified)
    }

    @Test func failedCheckIsRetriedAfterTheShortDelay() async {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        store.cachedMapData = validJSON
        StubURLProtocol.handler = { _ in throw URLError(.notConnectedToInternet) }
        let service = makeService(store)

        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        guard case .failed = await service.refresh(force: false, now: t0) else {
            Issue.record("expected failure"); return
        }
        // Still throttled right away, so a down API isn't hit on every activation.
        let soon = t0.addingTimeInterval(60)
        #expect(await service.refresh(force: false, now: soon) == .skippedThrottled)

        let json = validJSON
        StubURLProtocol.handler = { _ in (200, [:], json) }
        let retry = t0.addingTimeInterval(ScheduleSyncService.retryInterval)
        #expect(await service.refresh(force: false, now: retry) == .notModified)
        // The success restores the hourly cadence.
        let afterRetry = retry.addingTimeInterval(ScheduleSyncService.retryInterval)
        #expect(await service.refresh(force: false, now: afterRetry) == .skippedThrottled)
    }

    @Test func throttleWindowCoversOnlyRecentPastAttempts() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let interval = ScheduleSyncService.throttleInterval
        let retry = ScheduleSyncService.retryInterval
        func throttled(_ metadata: FetchMetadata) -> Bool {
            ScheduleSyncService.isThrottled(metadata, at: now)
        }
        #expect(!throttled(FetchMetadata()))
        #expect(throttled(FetchMetadata(lastAttempt: now - 600, lastSuccess: now - 600)))
        #expect(!throttled(FetchMetadata(lastAttempt: now - interval)))
        // After a failure only the short retry delay applies.
        #expect(throttled(FetchMetadata(lastAttempt: now - 60, lastError: "Offline")))
        #expect(!throttled(FetchMetadata(lastAttempt: now - retry, lastError: "Offline")))
        // A clock corrected backwards must not stall automatic checks.
        #expect(!throttled(FetchMetadata(lastAttempt: now + 600)))
        #expect(!throttled(FetchMetadata(lastAttempt: now + 600, lastError: "Offline")))
    }
}
