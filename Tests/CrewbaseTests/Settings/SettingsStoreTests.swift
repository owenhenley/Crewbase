import Foundation
import Testing
@testable import Crewbase

@Suite @MainActor struct SettingsStoreTests {
    @Test func policyPersistsAndResetsUsingTheSameInMemoryStore() {
        let store = InMemorySettingsStore()
        let first = FollowUpSettings(store: store)
        first.policy.high = 45
        first.overdueBadgeMode = .off

        let second = FollowUpSettings(store: store)
        #expect(second.policy == FollowUpPolicy(high: 45, medium: 60, low: 90))
        #expect(second.overdueBadgeMode == .off)
        second.reset()
        #expect(second.policy == .standard)
    }

    @Test func overdueBadgeModeDefaultsAndPersistsInMemory() {
        let store = InMemorySettingsStore()
        #expect(FollowUpSettings(store: store).overdueBadgeMode == .dockAndApp)

        let first = FollowUpSettings(store: store)
        first.overdueBadgeMode = .appOnly

        #expect(FollowUpSettings(store: store).overdueBadgeMode == .appOnly)
    }

    @Test func visibleColumnsRoundTripAndIgnoreUnknownRawValuesInMemory() throws {
        let store = InMemorySettingsStore()
        let first = FollowUpSettings(store: store)
        #expect(first.visibleColumns == Set(ContactColumn.allCases))
        first.visibleColumns = [.email, .status]
        #expect(FollowUpSettings(store: store).visibleColumns == [.email, .status])

        store.set(try JSONEncoder().encode(["email", "futureColumn"]), forKey: "visibleColumns")
        #expect(FollowUpSettings(store: store).visibleColumns == [.email])
    }

    @Test func contactGroupingDefaultsToNoneAndPersistsInMemory() throws {
        let store = InMemorySettingsStore()
        #expect(FollowUpSettings(store: store).contactGrouping == .none)

        let first = FollowUpSettings(store: store)
        first.contactGrouping = .priority

        #expect(FollowUpSettings(store: store).contactGrouping == .priority)
        store.set(Data("\"futureGrouping\"".utf8), forKey: "contactGrouping")
        #expect(FollowUpSettings(store: store).contactGrouping == .none)
    }

    @Test func contactGroupingPersistsInAnIsolatedUserDefaultsSuite() throws {
        let suiteName = "CrewbaseTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = UserDefaultsSettingsStore(defaults: defaults)

        FollowUpSettings(store: store).contactGrouping = .status

        #expect(FollowUpSettings(store: store).contactGrouping == .status)
    }

    @Test(arguments: [true, false])
    func migratesLegacyBadgeBooleanInMemory(_ wasEnabled: Bool) throws {
        let store = InMemorySettingsStore()
        store.set(try JSONEncoder().encode(wasEnabled), forKey: "showOverdueBadges")

        let expected: OverdueBadgeMode = wasEnabled ? .dockAndApp : .off
        let settings = FollowUpSettings(store: store)

        #expect(settings.overdueBadgeMode == expected)
        let migratedData = try #require(store.data(forKey: "overdueBadgeMode"))
        #expect(try JSONDecoder().decode(OverdueBadgeMode.self, from: migratedData) == expected)
    }

    @Test func unknownBadgeModeFallsBackToDefaultInMemory() {
        let store = InMemorySettingsStore()
        store.set(Data("\"futureMode\"".utf8), forKey: "overdueBadgeMode")

        #expect(FollowUpSettings(store: store).overdueBadgeMode == .dockAndApp)
    }

    @Test func invalidStoredPolicyFallsBackToDefaults() {
        let store = InMemorySettingsStore()
        store.set(Data("not json".utf8), forKey: "followUpPolicy")
        #expect(FollowUpSettings(store: store).policy == .standard)
    }

    @Test func syncPreferenceAndDeviceIDPersistInMemory() {
        let store = InMemorySettingsStore()
        let clock = FixedDateProvider(testDate(2026, 7, 1))
        let first = FollowUpSettings(
            store: store,
            dateProvider: clock,
            syncAvailable: true
        )
        let deviceID = first.deviceID
        #expect(first.syncEnabled)

        first.syncEnabled = false
        first.markStylesChanged(at: testDate(2026, 7, 2))
        clock.instant = testDate(2026, 7, 3)
        first.policy = FollowUpPolicy(high: 10, medium: 20, low: 30)

        let second = FollowUpSettings(
            store: store,
            dateProvider: FixedDateProvider(testDate(2026, 7, 4)),
            syncAvailable: true
        )
        #expect(!second.syncEnabled)
        #expect(second.deviceID == deviceID)
        #expect(second.stylesUpdatedAt == testDate(2026, 7, 2))
        #expect(second.policyUpdatedAt == testDate(2026, 7, 3))
    }

    @Test func syncPreferenceDefaultsToAvailability() {
        #expect(FollowUpSettings(store: InMemorySettingsStore(), syncAvailable: true).syncEnabled)
        #expect(!FollowUpSettings(store: InMemorySettingsStore(), syncAvailable: false).syncEnabled)
    }

    @Test func applyingRemotePolicyPreservesItsTimestampWithoutTriggeringLocalChange() {
        let settings = FollowUpSettings(
            store: InMemorySettingsStore(),
            dateProvider: FixedDateProvider(testDate(2026, 8, 1)),
            syncAvailable: true
        )
        var localChanges = 0
        settings.onPolicyChange = { localChanges += 1 }
        settings.policy = FollowUpPolicy(high: 10, medium: 20, low: 30)
        #expect(localChanges == 1)
        let remoteDate = testDate(2026, 7, 1)

        settings.applyRemotePolicy(
            FollowUpPolicy(high: 12, medium: 24, low: 48),
            updatedAt: remoteDate
        )

        #expect(settings.policy == FollowUpPolicy(high: 12, medium: 24, low: 48))
        #expect(settings.policyUpdatedAt == remoteDate)
        #expect(localChanges == 1)
    }
}

@Suite @MainActor struct UserDefaultsSettingsStoreTests {
    @Test func setAndGetRoundTripsDataInAnIsolatedSuite() throws {
        let suiteName = "CrewbaseTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = UserDefaultsSettingsStore(defaults: defaults)
        let data = Data("settings".utf8)

        store.set(data, forKey: "value")

        #expect(store.data(forKey: "value") == data)
    }

    @Test func settingNilRemovesTheValueFromAnIsolatedSuite() throws {
        let suiteName = "CrewbaseTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = UserDefaultsSettingsStore(defaults: defaults)
        store.set(Data("settings".utf8), forKey: "value")

        store.set(nil, forKey: "value")

        #expect(store.data(forKey: "value") == nil)
    }

    @Test func followUpSettingsPersistsAcrossInstancesInAnIsolatedSuite() throws {
        let suiteName = "CrewbaseTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let first = FollowUpSettings(store: UserDefaultsSettingsStore(defaults: defaults))
        first.policy.high = 45
        first.overdueBadgeMode = .appOnly

        let second = FollowUpSettings(store: UserDefaultsSettingsStore(defaults: defaults))

        #expect(second.policy == FollowUpPolicy(high: 45, medium: 60, low: 90))
        #expect(second.overdueBadgeMode == .appOnly)
    }

    @Test func visibleColumnsRoundTripAndIgnoreUnknownRawValuesInAnIsolatedSuite() throws {
        let suiteName = "CrewbaseTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = UserDefaultsSettingsStore(defaults: defaults)
        let first = FollowUpSettings(store: store)
        first.visibleColumns = [.instagram, .lastContacted]
        #expect(FollowUpSettings(store: store).visibleColumns == [.instagram, .lastContacted])

        store.set(try JSONEncoder().encode(["phone", "unknown"]), forKey: "visibleColumns")
        #expect(FollowUpSettings(store: store).visibleColumns == [.phone])
    }

    @Test(arguments: [true, false])
    func migratesLegacyBadgeBooleanInAnIsolatedSuite(_ wasEnabled: Bool) throws {
        let suiteName = "CrewbaseTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = UserDefaultsSettingsStore(defaults: defaults)
        store.set(try JSONEncoder().encode(wasEnabled), forKey: "showOverdueBadges")

        let expected: OverdueBadgeMode = wasEnabled ? .dockAndApp : .off
        let settings = FollowUpSettings(store: store)

        #expect(settings.overdueBadgeMode == expected)
        let migratedData = try #require(store.data(forKey: "overdueBadgeMode"))
        #expect(try JSONDecoder().decode(OverdueBadgeMode.self, from: migratedData) == expected)
    }

    @Test func unknownBadgeModeFallsBackToDefaultInAnIsolatedSuite() throws {
        let suiteName = "CrewbaseTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = UserDefaultsSettingsStore(defaults: defaults)
        store.set(Data("\"futureMode\"".utf8), forKey: "overdueBadgeMode")

        #expect(FollowUpSettings(store: store).overdueBadgeMode == .dockAndApp)
    }

    @Test func syncPreferenceAndTimestampsPersistInAnIsolatedSuite() throws {
        let suiteName = "CrewbaseTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = UserDefaultsSettingsStore(defaults: defaults)
        let first = FollowUpSettings(
            store: store,
            dateProvider: FixedDateProvider(testDate(2026, 9, 1)),
            syncAvailable: true
        )
        let deviceID = first.deviceID
        first.syncEnabled = false
        first.markStylesChanged(at: testDate(2026, 9, 2))

        let second = FollowUpSettings(store: store)

        #expect(!second.syncEnabled)
        #expect(second.deviceID == deviceID)
        #expect(second.stylesUpdatedAt == testDate(2026, 9, 2))
    }
}
