import Foundation
import Testing
@testable import Crewbase

@Suite @MainActor struct SyncServiceTests {
    @Test func editsAndDeletesPropagateWithoutResurrection() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("Crewbase", isDirectory: true)
        let deviceA = try context(
            now: testDate(2026, 12, 22),
            store: ICloudDriveSyncFileStore(directory: directory)
        )
        let deviceB = try context(
            now: testDate(2026, 12, 22),
            store: ICloudDriveSyncFileStore(directory: directory)
        )
        deviceB.environment.settings.syncEnabled = false
        try await Task.sleep(for: .milliseconds(20))
        deviceB.environment.settings.syncEnabled = true
        let listB = deviceB.environment.makeContactListViewModel()
        let contact = try deviceA.insert(name: "Crew")

        await deviceA.environment.syncService.syncNow()
        await deviceB.environment.syncService.syncNow()
        let deviceBSchedulesBeforeRemoteEdit = deviceB.syncScheduler.scheduledCount
        #expect(deviceA.environment.syncService.status == .synced(testDate(2026, 12, 22)))
        #expect(deviceB.environment.syncService.status == .synced(testDate(2026, 12, 22)))
        deviceA.dateProvider.instant = testDate(2026, 12, 23)
        try deviceA.environment.contacts.update(
            ContactDraft(name: "Edited Crew", priority: .high),
            id: contact.id
        )
        await deviceA.environment.syncService.syncNow()
        await deviceB.environment.syncService.syncNow()
        try await Task.sleep(for: .milliseconds(20))
        #expect(deviceA.environment.syncService.status == .synced(testDate(2026, 12, 23)))
        #expect(deviceB.environment.syncService.status == .synced(testDate(2026, 12, 22)))
        #expect(try deviceB.environment.contacts.fetchAll().first?.name == "Edited Crew")
        #expect(listB.rows.first?.name == "Edited Crew")
        #expect(deviceB.syncScheduler.scheduledCount == deviceBSchedulesBeforeRemoteEdit)

        deviceA.dateProvider.instant = testDate(2026, 12, 24)
        try deviceA.environment.contacts.delete(id: contact.id)
        await deviceA.environment.syncService.syncNow()
        await deviceB.environment.syncService.syncNow()
        await deviceB.environment.syncService.syncNow()
        await deviceA.environment.syncService.syncNow()

        #expect(try deviceA.environment.contacts.fetchAll().isEmpty)
        #expect(try deviceB.environment.contacts.fetchAll().isEmpty)
        #expect(listB.rows.isEmpty)
        #expect(try deviceB.environment.contacts.fetchDeleted().map(\.id) == [contact.id])
    }

    @Test func concurrentEditsConvergeOnTheLaterUpdatedAt() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("Crewbase", isDirectory: true)
        let deviceA = try context(
            now: testDate(2026, 2, 1),
            store: ICloudDriveSyncFileStore(directory: directory)
        )
        let deviceB = try context(
            now: testDate(2026, 2, 1),
            store: ICloudDriveSyncFileStore(directory: directory)
        )
        let contact = try deviceA.insert(name: "Original")
        await deviceA.environment.syncService.syncNow()
        await deviceB.environment.syncService.syncNow()

        deviceA.dateProvider.instant = testDate(2026, 2, 2)
        deviceB.dateProvider.instant = testDate(2026, 2, 3)
        try deviceA.environment.contacts.update(ContactDraft(name: "Edit A"), id: contact.id)
        try deviceB.environment.contacts.update(ContactDraft(name: "Edit B"), id: contact.id)
        await deviceA.environment.syncService.syncNow()
        await deviceB.environment.syncService.syncNow()
        await deviceA.environment.syncService.syncNow()

        #expect(try deviceA.environment.contacts.fetchAll().first?.name == "Edit B")
        #expect(try deviceB.environment.contacts.fetchAll().first?.name == "Edit B")
        #expect(try deviceA.environment.contacts.fetchAll().first?.updatedAt == testDate(2026, 2, 3))
    }

    @Test func duplicateWorkbookImportsCollapseToSixContactsOnBothDevices() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("Crewbase", isDirectory: true)
        let deviceA = try context(
            now: testDate(2026, 12, 22),
            store: ICloudDriveSyncFileStore(directory: directory)
        )
        let deviceB = try context(
            now: testDate(2026, 12, 22),
            store: ICloudDriveSyncFileStore(directory: directory)
        )
        let workbook = try fixtureURL("Sample Crew.xlsx")
        let listA = deviceA.environment.makeContactListViewModel()
        let listB = deviceB.environment.makeContactListViewModel()

        listA.importFile(at: workbook)
        listB.importFile(at: workbook)
        #expect(listA.importSummary?.imported == 6)
        #expect(listB.importSummary?.imported == 6)
        #expect(try deviceA.environment.contacts.fetchAll().allSatisfy {
            $0.updatedAt == testDate(2026, 12, 22)
        })

        await deviceA.environment.syncService.syncNow()
        await deviceB.environment.syncService.syncNow()
        await deviceA.environment.syncService.syncNow()

        let expectedNames: Set<String> = [
            "Alex Rivera", "Sam Okafor", "Jordan Lee", "Priya Shah", "Tom Becker", "Mia Novak",
        ]
        #expect(try deviceA.environment.contacts.fetchAll().count == 6)
        #expect(try deviceB.environment.contacts.fetchAll().count == 6)
        #expect(Set(try deviceA.environment.contacts.fetchAll().map(\.name)) == expectedNames)
        #expect(Set(try deviceB.environment.contacts.fetchAll().map(\.name)) == expectedNames)
    }

    @Test func policyAndStyleRenamePropagateAndIdleSyncDoesNotWrite() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("Crewbase", isDirectory: true)
        let storeA = ICloudDriveSyncFileStore(directory: directory)
        let storeB = ICloudDriveSyncFileStore(directory: directory)
        let deviceA = try context(now: testDate(2026, 4, 1), store: storeA)
        let deviceB = try context(now: testDate(2026, 4, 1), store: storeB)
        let contact = try deviceA.insert(name: "Styled Crew", styles: ["Outdoor"])
        await deviceA.environment.syncService.syncNow()
        await deviceB.environment.syncService.syncNow()

        deviceA.dateProvider.instant = testDate(2026, 4, 2)
        let settings = deviceA.environment.makeSettingsViewModel()
        settings.policy = FollowUpPolicy(high: 12, medium: 24, low: 48)
        settings.renameStyle("Outdoor", to: "Locations")
        await deviceA.environment.syncService.syncNow()
        await deviceB.environment.syncService.syncNow()

        #expect(deviceB.environment.settings.policy == FollowUpPolicy(high: 12, medium: 24, low: 48))
        #expect(deviceB.environment.styleCatalog.names.first == "Locations")
        #expect(try deviceB.environment.contacts.fetchAll().first(where: { $0.id == contact.id })?.styles == ["Locations"])

        let writesBeforeIdleSync = storeA.writeCount
        await deviceA.environment.syncService.syncNow()
        #expect(storeA.writeCount == writesBeforeIdleSync)
    }

    @Test func requestDuringSyncSchedulesAnotherPassWithoutConcurrentWrites() async throws {
        let store = InMemorySyncFileStore()
        let environment = try AppEnvironment(
            inMemory: true,
            settingsStore: InMemorySettingsStore(),
            dateProvider: FixedDateProvider(testDate(2026, 5, 1)),
            urlOpener: RecordingURLOpener(),
            badge: RecordingBadgePresenter(),
            calendar: fixedTestCalendar(),
            syncFileStore: store,
            syncDebounceScheduler: ManualSyncDebounceScheduler()
        )

        let firstPass = Task { await environment.syncService.syncNow() }
        while environment.syncService.status != .syncing {
            await Task.yield()
        }
        await environment.syncService.syncNow()
        await firstPass.value

        #expect(store.readCount == 2)
        #expect(store.writeCount == 1)
    }

    @Test func localChangesUseTheInjectedDebounceScheduler() async throws {
        let settingsStore = InMemorySettingsStore()
        settingsStore.set(try JSONEncoder().encode(false), forKey: "iCloudSyncEnabled")
        let scheduler = ManualSyncDebounceScheduler()
        let environment = try AppEnvironment(
            inMemory: true,
            settingsStore: settingsStore,
            dateProvider: FixedDateProvider(testDate(2026, 5, 1)),
            urlOpener: RecordingURLOpener(),
            badge: RecordingBadgePresenter(),
            calendar: fixedTestCalendar(),
            syncFileStore: InMemorySyncFileStore(),
            syncDebounceScheduler: scheduler
        )
        let store = try #require(environment.syncFileStore as? InMemorySyncFileStore)
        let model = environment.makeContactListViewModel()
        environment.settings.syncEnabled = true
        let initialScheduleCount = scheduler.scheduledCount

        #expect(model.save(ContactDraft(name: "Debounced")))
        #expect(store.writeCount == 0)

        for _ in 0..<100 where scheduler.scheduledCount == initialScheduleCount {
            try await Task.sleep(for: .milliseconds(1))
        }
        #expect(scheduler.scheduledCount == initialScheduleCount + 1)
        await scheduler.fire()

        #expect(store.writeCount == 1)
        #expect(store.snapshot?.contacts.map(\.name) == ["Debounced"])
    }

    @Test func tombstonesOlderThan180DaysArePrunedOnSync() async throws {
        let store = InMemorySyncFileStore()
        let clock = FixedDateProvider(testDate(2026, 1, 1))
        let environment = try AppEnvironment(
            inMemory: true,
            settingsStore: InMemorySettingsStore(),
            dateProvider: clock,
            urlOpener: RecordingURLOpener(),
            badge: RecordingBadgePresenter(),
            calendar: fixedTestCalendar(),
            syncFileStore: store,
            syncDebounceScheduler: ManualSyncDebounceScheduler()
        )
        let contact = try environment.contacts.insert(
            ContactDraft(name: "Old Tombstone"),
            createdAt: clock.now()
        )
        try environment.contacts.delete(id: contact.id)
        clock.instant = testDate(2026, 7, 1)

        await environment.syncService.syncNow()

        #expect(try environment.contacts.fetchDeleted().isEmpty)
        #expect(store.snapshot?.deletedContacts.isEmpty == true)
    }

    @Test func activationRechecksAvailabilityAndEnablesDefaultSync() async throws {
        let store = InMemorySyncFileStore(isAvailable: false)
        let context = try CrewbaseTestContext(syncFileStore: store)
        let service = context.environment.syncService
        service.start()

        #expect(!service.isAvailable)
        #expect(!context.environment.settings.syncEnabled)

        store.isAvailable = true
        await service.syncNow()

        #expect(service.isAvailable)
        #expect(context.environment.settings.syncEnabled)
        #expect(store.readCount == 1)
        #expect(store.writeCount == 1)
    }

    @Test func availabilityFlipPreservesAnExplicitlyDisabledPreference() async throws {
        let settingsStore = InMemorySettingsStore()
        settingsStore.set(try JSONEncoder().encode(false), forKey: "iCloudSyncEnabled")
        let store = InMemorySyncFileStore(isAvailable: false)
        let environment = try AppEnvironment(
            inMemory: true,
            settingsStore: settingsStore,
            syncFileStore: store,
            syncDebounceScheduler: ManualSyncDebounceScheduler()
        )
        environment.syncService.start()
        store.isAvailable = true

        await environment.syncService.syncNow()

        #expect(environment.syncService.isAvailable)
        #expect(!environment.settings.syncEnabled)
        #expect(environment.syncService.status == .disabled)
        #expect(store.readCount == 0)
        #expect(store.writeCount == 0)
    }

    @Test func statusMessagesDescribeEveryState() {
        #expect(SyncStatus.disabled.message == "Sync is off")
        #expect(SyncStatus.unavailable.message == "iCloud Drive unavailable")
        #expect(SyncStatus.syncing.message == "Syncing…")
        #expect(SyncStatus.synced(.distantPast).message == "Not synced yet")
        #expect(SyncStatus.synced(Date(timeIntervalSinceNow: -3_600)).message.hasPrefix("Last synced "))
        #expect(SyncStatus.failed("Something broke.").message == "Something broke.")
    }

    @Test func syncNowWhenDisabledDoesNotTouchTheStore() async throws {
        let settingsStore = InMemorySettingsStore()
        settingsStore.set(try JSONEncoder().encode(false), forKey: "iCloudSyncEnabled")
        let store = InMemorySyncFileStore()
        let environment = try AppEnvironment(
            inMemory: true,
            settingsStore: settingsStore,
            dateProvider: FixedDateProvider(testDate(2026, 5, 1)),
            urlOpener: RecordingURLOpener(),
            badge: RecordingBadgePresenter(),
            calendar: fixedTestCalendar(),
            syncFileStore: store,
            syncDebounceScheduler: ManualSyncDebounceScheduler()
        )

        await environment.syncService.syncNow()

        #expect(environment.syncService.status == .disabled)
        #expect(store.readCount == 0)
        #expect(store.writeCount == 0)
    }

    @Test func refreshingSettingsAvailabilityHandlesUnavailableAndDisabledStates() async throws {
        let settingsStore = InMemorySettingsStore()
        settingsStore.set(try JSONEncoder().encode(false), forKey: "iCloudSyncEnabled")
        let store = InMemorySyncFileStore(isAvailable: false)
        let environment = try AppEnvironment(
            inMemory: true,
            settingsStore: settingsStore,
            dateProvider: FixedDateProvider(testDate(2026, 5, 1)),
            urlOpener: RecordingURLOpener(),
            badge: RecordingBadgePresenter(),
            calendar: fixedTestCalendar(),
            syncFileStore: store,
            syncDebounceScheduler: ManualSyncDebounceScheduler()
        )

        await environment.syncService.refreshAvailabilityForSettings()
        #expect(environment.syncService.status == .unavailable)

        store.isAvailable = true
        await environment.syncService.refreshAvailabilityForSettings()
        #expect(environment.syncService.status == .disabled)
        #expect(store.readCount == 0)
        #expect(store.writeCount == 0)
    }

    @Test func enablingSyncAfterStartRunsASync() async throws {
        let settingsStore = InMemorySettingsStore()
        settingsStore.set(try JSONEncoder().encode(false), forKey: "iCloudSyncEnabled")
        let store = InMemorySyncFileStore()
        let environment = try AppEnvironment(
            inMemory: true,
            settingsStore: settingsStore,
            dateProvider: FixedDateProvider(testDate(2026, 5, 1)),
            urlOpener: RecordingURLOpener(),
            badge: RecordingBadgePresenter(),
            calendar: fixedTestCalendar(),
            syncFileStore: store,
            syncDebounceScheduler: ManualSyncDebounceScheduler()
        )
        environment.syncService.start()

        environment.settings.syncEnabled = true
        for _ in 0..<100 where store.writeCount == 0 {
            await Task.yield()
        }

        #expect(store.writeCount == 1)
        #expect(environment.syncService.status == .synced(testDate(2026, 5, 1)))
    }

    @Test func filePresenterStartsWithAvailableDirectoryAndStopsWhenSyncDisabled() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("Crewbase", isDirectory: true)
        let store = ICloudDriveSyncFileStore(directory: directory)
        let environment = try AppEnvironment(
            inMemory: true,
            settingsStore: InMemorySettingsStore(),
            dateProvider: FixedDateProvider(testDate(2026, 5, 1)),
            urlOpener: RecordingURLOpener(),
            badge: RecordingBadgePresenter(),
            calendar: fixedTestCalendar(),
            syncFileStore: store,
            syncDebounceScheduler: ManualSyncDebounceScheduler()
        )

        await environment.syncService.syncNow()
        #expect(FileManager.default.fileExists(atPath: store.fileURL.path))

        environment.syncService.start()
        environment.settings.syncEnabled = false
        for _ in 0..<10 { await Task.yield() }

        #expect(environment.syncService.status == .disabled)
    }

    @Test func syncNowAndTogglingSyncWhenICloudIsUnavailableReportUnavailable() async throws {
        let settingsStore = InMemorySettingsStore()
        settingsStore.set(try JSONEncoder().encode(true), forKey: "iCloudSyncEnabled")
        let store = InMemorySyncFileStore(isAvailable: false)
        let environment = try AppEnvironment(
            inMemory: true,
            settingsStore: settingsStore,
            dateProvider: FixedDateProvider(testDate(2026, 5, 1)),
            urlOpener: RecordingURLOpener(),
            badge: RecordingBadgePresenter(),
            calendar: fixedTestCalendar(),
            syncFileStore: store,
            syncDebounceScheduler: ManualSyncDebounceScheduler()
        )

        await environment.syncService.syncNow()
        #expect(environment.syncService.status == .unavailable)
        #expect(store.readCount == 0)

        environment.settings.syncEnabled = false
        environment.settings.syncEnabled = true
        #expect(environment.syncService.status == .unavailable)
    }

    @Test func syncFileReadFailuresAreReportedAsFailedStatus() async throws {
        let environment = try AppEnvironment(
            inMemory: true,
            settingsStore: InMemorySettingsStore(),
            dateProvider: FixedDateProvider(testDate(2026, 5, 1)),
            urlOpener: RecordingURLOpener(),
            badge: RecordingBadgePresenter(),
            calendar: fixedTestCalendar(),
            syncFileStore: ThrowingSyncFileStore(),
            syncDebounceScheduler: ManualSyncDebounceScheduler()
        )

        await environment.syncService.syncNow()

        #expect(environment.syncService.status == .failed("Injected sync failure."))
    }

    @Test func taskDebounceSchedulerKeepsOnlyTheLatestOperation() async throws {
        let scheduler = TaskSyncDebounceScheduler()
        var runs: [Int] = []

        scheduler.schedule { runs.append(1) }
        scheduler.schedule { runs.append(2) }
        for _ in 0..<200 where runs.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(runs == [2])

        scheduler.schedule { runs.append(3) }
        scheduler.cancel()
        #expect(runs == [2])
    }

    @Test func fractionalTimestampPrecisionDoesNotCauseRepeatedSyncWrites() async throws {
        let localDate = try JSONDecoder().decode(Date.self, from: Data("820253545.467426".utf8))
        let remoteDate = try JSONDecoder().decode(Date.self, from: Data("820253545.4674258".utf8))
        let settingsStore = InMemorySettingsStore()
        settingsStore.set(try JSONEncoder().encode(localDate), forKey: "syncStylesUpdatedAt")
        let remote = SyncSnapshot(
            formatVersion: SyncSnapshot.currentFormatVersion,
            writtenAt: testDate(2026, 12, 22),
            writtenBy: "other-device",
            contacts: [],
            deletedContacts: [],
            styles: SyncStyles(names: ["Outdoor"], updatedAt: remoteDate),
            followUpPolicy: SyncFollowUpPolicy(
                high: 30,
                medium: 60,
                low: 90,
                updatedAt: .distantPast
            )
        )
        let store = InMemorySyncFileStore(snapshot: remote)
        let environment = try AppEnvironment(
            inMemory: true,
            settingsStore: settingsStore,
            dateProvider: FixedDateProvider(testDate(2026, 12, 22)),
            urlOpener: RecordingURLOpener(),
            badge: RecordingBadgePresenter(),
            calendar: fixedTestCalendar(),
            syncFileStore: store,
            syncDebounceScheduler: ManualSyncDebounceScheduler()
        )

        await environment.syncService.syncNow()
        let writesAfterFirstPass = store.writeCount
        await environment.syncService.syncNow()
        await environment.syncService.syncNow()

        #expect(store.writeCount == writesAfterFirstPass)
    }

    private func context(now: Date, store: SyncFileStore) throws -> CrewbaseTestContext {
        try CrewbaseTestContext(
            now: now,
            syncFileStore: store,
            syncScheduler: ManualSyncDebounceScheduler()
        )
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("CrewbaseSyncIntegration-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}


@MainActor
private final class ThrowingSyncFileStore: SyncFileStore {
    var isAvailable: Bool { true }
    var directoryURL: URL? { nil }

    func read() throws -> SyncFileReadResult {
        throw NSError(domain: "CrewbaseTests", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "Injected sync failure.",
        ])
    }

    func write(_ snapshot: SyncSnapshot) throws {}
}
