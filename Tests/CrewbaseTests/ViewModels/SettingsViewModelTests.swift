import Foundation
import Testing
@testable import Crewbase

@Suite @MainActor struct SettingsViewModelTests {
    @Test func policyEditsAndResetFlowThroughObservableSettings() throws {
        let context = try CrewbaseTestContext()
        let model = context.environment.makeSettingsViewModel()

        model.policy.high = 45
        #expect(context.environment.settings.policy.high == 45)
        model.resetPolicy()
        #expect(model.policy == .standard)
    }

    @Test func styleRepositoryFailuresAreReported() {
        let model = SettingsViewModel(
            settings: FollowUpSettings(store: InMemorySettingsStore()),
            styles: StyleCatalog(repository: FailingStyleRepository())
        )
        model.newStyleName = "Crew"
        model.addStyle()
        #expect(model.errorMessage == "Injected repository failure.")

        model.renameStyle("Old", to: "New")
        #expect(model.errorMessage == "Injected repository failure.")
        model.deleteStyle("Old")
        #expect(model.errorMessage == "Injected repository failure.")
        model.moveStyle(from: 0, to: 1)
        #expect(model.errorMessage == "Injected repository failure.")
    }

    @Test func styleAndPolicyEditsAdvanceTheirStoredSyncTimestamps() throws {
        let context = try CrewbaseTestContext(now: testDate(2026, 10, 1))
        let model = context.environment.makeSettingsViewModel()

        context.dateProvider.instant = testDate(2026, 10, 2)
        model.newStyleName = "Documentary"
        model.addStyle()
        #expect(context.environment.settings.stylesUpdatedAt == testDate(2026, 10, 2))

        context.dateProvider.instant = testDate(2026, 10, 3)
        model.renameStyle("Documentary", to: "Nonfiction")
        #expect(context.environment.settings.stylesUpdatedAt == testDate(2026, 10, 3))

        context.dateProvider.instant = testDate(2026, 10, 4)
        model.moveStyle(from: 0, to: 1)
        #expect(context.environment.settings.stylesUpdatedAt == testDate(2026, 10, 4))

        context.dateProvider.instant = testDate(2026, 10, 5)
        model.deleteStyle("Nonfiction")
        #expect(context.environment.settings.stylesUpdatedAt == testDate(2026, 10, 5))

        context.dateProvider.instant = testDate(2026, 10, 6)
        model.policy = FollowUpPolicy(high: 15, medium: 45, low: 75)
        #expect(context.environment.settings.policyUpdatedAt == testDate(2026, 10, 6))
    }

    @Test func appearancePersistsAcrossSettingsInstances() {
        let store = InMemorySettingsStore()
        let settings = FollowUpSettings(store: store)
        let model = SettingsViewModel(
            settings: settings,
            styles: StyleCatalog(repository: FailingStyleRepository())
        )

        #expect(model.appearance == .system)
        model.appearance = .dark
        #expect(FollowUpSettings(store: store).appearance == .dark)
        #expect(AppAppearance.dark.colorScheme == .dark)
        #expect(AppAppearance.light.colorScheme == .light)
        #expect(AppAppearance.system.colorScheme == nil)
    }

    @Test func settingsWithoutASyncServiceFallBackToStoredSyncState() {
        let settings = FollowUpSettings(store: InMemorySettingsStore(), syncAvailable: true)
        let model = SettingsViewModel(
            settings: settings,
            styles: StyleCatalog(repository: FailingStyleRepository())
        )

        #expect(settings.syncEnabled)
        #expect(!model.syncAvailable)
        #expect(model.syncStatus == .unavailable)
        #expect(!model.canSyncNow)
        model.syncNow()
        model.refreshSyncAvailability()

        model.syncEnabled = false
        #expect(!settings.syncEnabled)
        #expect(model.syncStatus == .disabled)
    }

    @Test func syncNowForwardsToTheSyncService() async throws {
        let store = InMemorySyncFileStore()
        let context = try CrewbaseTestContext(syncFileStore: store)
        let model = context.environment.makeSettingsViewModel()

        model.syncNow()
        for _ in 0..<100 where store.writeCount == 0 {
            await Task.yield()
        }

        #expect(store.writeCount == 1)
        #expect(context.environment.syncService.status == .synced(context.dateProvider.now()))
    }

    @Test func photoRefreshContinuesInBackgroundAfterSettingsIsClosed() async throws {
        let fetcher = RecordingProfilePhotoFetcher()
        fetcher.photoData = Data([4, 5, 6])
        fetcher.fetchDelay = .milliseconds(50)
        let context = try CrewbaseTestContext(profilePhotoFetcher: fetcher)
        _ = try context.insert(name: "Background Photo", handle: "background.photo")
        let listModel = context.environment.makeContactListViewModel()
        var settingsModel: SettingsViewModel? = context.environment.makeSettingsViewModel(contactList: listModel)

        settingsModel?.refreshAllPhotos()
        #expect(settingsModel?.isRefreshingPhotos == true)
        settingsModel = nil

        for _ in 0..<200 where listModel.profilePhotoRefreshState != .updated {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(listModel.profilePhotoRefreshState == .updated)
        #expect(try context.environment.contacts.fetchAll().first?.profilePhotoData == Data([4, 5, 6]))
        let reopenedSettings = context.environment.makeSettingsViewModel(contactList: listModel)
        #expect(reopenedSettings.photoRefreshButtonTitle == "Updated")
        #expect(!reopenedSettings.canRefreshPhotos)
        reopenedSettings.resetCompletedPhotoRefresh()
        #expect(reopenedSettings.photoRefreshState == .idle)
    }

    @Test func returningToSettingsShowsUpdatedForTenSecondsBeforeResetting() async throws {
        let fetcher = RecordingProfilePhotoFetcher()
        fetcher.photoData = Data([4, 5, 6])
        fetcher.fetchDelay = .milliseconds(30)
        let context = try CrewbaseTestContext(profilePhotoFetcher: fetcher)
        _ = try context.insert(name: "Background Photo", handle: "background.photo")
        let listModel = context.environment.makeContactListViewModel()
        let settingsModel = context.environment.makeSettingsViewModel(contactList: listModel)
        let defaultDuration = settingsModel.photoRefreshUpdatedDisplayDuration
        #expect(defaultDuration == .seconds(10))
        settingsModel.photoRefreshUpdatedDisplayDuration = .milliseconds(80)

        settingsModel.refreshAllPhotos()
        settingsModel.settingsDidDisappear()
        for _ in 0..<200 where listModel.profilePhotoRefreshState != .updated {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(listModel.profilePhotoRefreshState == .updated)

        settingsModel.settingsDidAppear()
        try await Task.sleep(for: .milliseconds(30))
        #expect(listModel.profilePhotoRefreshState == .updated)
        #expect(!settingsModel.canRefreshPhotos)
        for _ in 0..<100 where listModel.profilePhotoRefreshState != .idle {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(listModel.profilePhotoRefreshState == .idle)
        #expect(settingsModel.canRefreshPhotos)
    }

    @Test func recentlyDeletedListsAndRestoresDeletedContacts() throws {
        let context = try CrewbaseTestContext(now: testDate(2026, 5, 1))
        let contact = try context.insert(name: "Deleted Contact", handle: "deleted.handle")
        try context.environment.contacts.delete(id: contact.id)
        let model = context.environment.makeSettingsViewModel()

        model.reloadRecentlyDeleted()

        #expect(model.recentlyDeleted.map(\.name) == ["Deleted Contact"])
        model.restoreDeleted(try #require(model.recentlyDeleted.first))

        #expect(model.recentlyDeleted.isEmpty)
        #expect(try context.environment.contacts.fetchAll().map(\.name) == ["Deleted Contact"])
    }

    @Test func refreshAllPhotosFetchesEveryContactWithAHandle() async throws {
        let fetcher = RecordingProfilePhotoFetcher()
        fetcher.photoData = Data([9, 8, 7])
        let context = try CrewbaseTestContext(profilePhotoFetcher: fetcher)
        let contact = try context.insert(name: "Photo Contact", handle: "photo.contact")
        try context.environment.contacts.setProfilePhoto(
            Data([1, 2, 3]),
            attemptedAt: testDate(2026, 12, 22),
            id: contact.id
        )
        let listModel = context.environment.makeContactListViewModel()
        let model = context.environment.makeSettingsViewModel(contactList: listModel)

        #expect(model.canRefreshPhotos)
        model.refreshAllPhotos()
        for _ in 0..<100 where model.isRefreshingPhotos {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(fetcher.requestedHandles == ["photo.contact"])
        #expect(try context.environment.contacts.fetchAll().first?.profilePhotoData == Data([9, 8, 7]))
        #expect(model.photoRefreshState == .updated)
        #expect(model.photoRefreshButtonTitle == "Updated")
        #expect(!model.canRefreshPhotos)
        model.resetCompletedPhotoRefresh()
        #expect(model.photoRefreshState == .idle)
        #expect(model.canRefreshPhotos)
    }

    @Test func reorderingDifferenceTargetsProduceTheExpectedStyleOrder() throws {
        let context = try CrewbaseTestContext()
        let model = context.environment.makeSettingsViewModel()
        context.dateProvider.instant = testDate(2026, 10, 7)

        model.moveStyle(sourceID: "Outdoor", before: "Bike")

        #expect(Array(model.styleNames.prefix(4)) == ["Sports", "Narrative", "Outdoor", "Bike"])
        #expect(context.environment.settings.stylesUpdatedAt == testDate(2026, 10, 7))

        model.moveStyle(sourceID: "Sports", before: nil)

        #expect(model.styleNames.last == "Sports")
    }
}
