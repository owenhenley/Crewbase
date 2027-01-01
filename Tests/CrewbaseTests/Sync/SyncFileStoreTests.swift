import Foundation
import Testing
@testable import Crewbase

@Suite @MainActor struct SyncFileStoreTests {
    @Test func availabilityDependsOnTheCloudDriveFolder() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let cloudFolder = root.appendingPathComponent("com~apple~CloudDocs", isDirectory: true)
        let store = ICloudDriveSyncFileStore(
            directory: cloudFolder.appendingPathComponent("Crewbase", isDirectory: true)
        )

        #expect(!store.isAvailable)
        try FileManager.default.createDirectory(at: cloudFolder, withIntermediateDirectories: true)
        #expect(store.isAvailable)
    }

    @Test func fileRoundTripsAndCreatesItsDirectory() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("Crewbase", isDirectory: true)
        let store = ICloudDriveSyncFileStore(directory: directory)
        let preciseDate = Date(timeIntervalSince1970: 1_800_000_000.123456)
        var original = snapshot(contacts: [contact(name: "Round Trip")])
        original.writtenAt = preciseDate
        original.contacts[0].updatedAt = preciseDate
        original.styles.updatedAt = .distantPast
        original.followUpPolicy.updatedAt = .distantPast

        try store.write(original)

        #expect(FileManager.default.fileExists(atPath: directory.path))
        #expect(try store.read().snapshot == original)
        let contents = try String(contentsOf: store.fileURL, encoding: .utf8)
        #expect(contents.contains("\"formatVersion\" : 1"))
        #expect(contents.contains("2027-01-15T08:00:00."))
        #expect(contents.contains("0001-01-01T00:00:00.000000000Z"))
    }

    @Test func conflictCopiesAreMergedAndRemovedAfterSuccessfulWrite() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("Crewbase", isDirectory: true)
        let store = ICloudDriveSyncFileStore(directory: directory)
        let first = contact(name: "First")
        let second = contact(name: "Second")
        try store.write(snapshot(contacts: [first]))
        let conflictURL = directory.appendingPathComponent("Crewbase (conflict copy).json")
        try JSONEncoder.syncEncoder().encode(snapshot(contacts: [second])).write(to: conflictURL)

        let readResult = try store.read()

        #expect(readResult.hasConflicts)
        #expect(Set(readResult.snapshot?.contacts.map(\.name) ?? []) == ["First", "Second"])
        try store.write(try #require(readResult.snapshot))
        #expect(!FileManager.default.fileExists(atPath: conflictURL.path))
    }

    @Test func corruptFileIsArchivedAndReplacedFromLocalData() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("Crewbase", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = ICloudDriveSyncFileStore(
            directory: directory,
            now: { testDate(2026, 12, 22) }
        )
        try Data("not json".utf8).write(to: store.fileURL)
        let environment = try makeEnvironment(
            fileStore: store,
            scheduler: ManualSyncDebounceScheduler()
        )
        _ = try environment.contacts.insert(
            ContactDraft(name: "Local Contact"),
            createdAt: testDate(2026, 12, 22)
        )

        await environment.syncService.syncNow()

        #expect(environment.syncService.status == .failed(
            "A damaged sync file was archived; local data was restored."
        ))
        #expect(try store.read().snapshot?.contacts.map(\.name) == ["Local Contact"])
        let archived = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        ).first { $0.lastPathComponent == "Crewbase (damaged 2026-12-22 000000).json" }
        #expect(archived != nil)
    }

    @Test func newerFormatIsLeftUntouchedAndReported() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("Crewbase", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = ICloudDriveSyncFileStore(directory: directory)
        let future = snapshot(formatVersion: 2, contacts: [contact(name: "Future")])
        let originalData = try JSONEncoder.syncEncoder().encode(future)
        try originalData.write(to: store.fileURL)
        let environment = try makeEnvironment(
            fileStore: store,
            scheduler: ManualSyncDebounceScheduler()
        )

        await environment.syncService.syncNow()

        #expect(environment.syncService.status == .failed(
            "Update Crewbase on your other Mac to keep syncing."
        ))
        #expect(try Data(contentsOf: store.fileURL) == originalData)
    }

    @Test func unavailableStoreAndErrorDescriptionsReportWhatWentWrong() throws {
        let store = UnavailableSyncFileStore()
        #expect(!store.isAvailable)
        #expect(store.directoryURL == nil)
        #expect(SyncFileStoreError.unavailable.errorDescription == "iCloud Drive is unavailable.")
        #expect(SyncFileStoreError.coordinationFailed("Could not coordinate.").errorDescription == "Could not coordinate.")
        #expect(throws: SyncFileStoreError.self) { _ = try store.read() }
        #expect(throws: SyncFileStoreError.self) { try store.write(snapshot()) }
    }

    @Test func inMemoryStoreReportsUnsupportedFormatsAndClearsConflictsOnWrite() throws {
        let newer = snapshot(formatVersion: 2, contacts: [contact(name: "Future")])
        let store = InMemorySyncFileStore(
            snapshot: newer,
            conflictCopies: [snapshot(contacts: [contact(name: "Conflict")])]
        )

        let result = try store.read()

        #expect(result.issue == .unsupportedFormat(2))
        #expect(result.snapshot == newer)
        #expect(result.hasConflicts)
        try store.write(try #require(result.snapshot))
        #expect(store.conflictCopies.isEmpty)
        #expect(store.writeCount == 1)
    }

    @Test func olderFormatAndRepeatedInvalidFilesAreArchivedWithUniqueNames() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("Crewbase", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = ICloudDriveSyncFileStore(
            directory: directory,
            now: { testDate(2026, 12, 22) }
        )

        try JSONEncoder.syncEncoder().encode(snapshot(formatVersion: 0)).write(to: store.fileURL)
        let first = try store.read()
        #expect(first.issue == .damaged)
        #expect(first.snapshot == nil)
        var names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(names.contains("Crewbase (damaged 2026-12-22 000000).json"))

        try Data("still not json".utf8).write(to: store.fileURL)
        _ = try store.read()
        names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(names.contains("Crewbase (damaged 2026-12-22 000000 2).json"))
    }

    @Test func syncDecoderRejectsInvalidISO8601Dates() {
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder.syncDecoder().decode(Date.self, from: Data("\"not-a-date\"".utf8))
        }
    }

    private func makeEnvironment(
        fileStore: SyncFileStore,
        scheduler: ManualSyncDebounceScheduler
    ) throws -> AppEnvironment {
        try AppEnvironment(
            inMemory: true,
            settingsStore: InMemorySettingsStore(),
            dateProvider: FixedDateProvider(testDate(2026, 12, 22)),
            urlOpener: RecordingURLOpener(),
            badge: RecordingBadgePresenter(),
            calendar: fixedTestCalendar(),
            syncFileStore: fileStore,
            syncDebounceScheduler: scheduler
        )
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("CrewbaseSyncTests-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func contact(name: String) -> SyncContact {
        SyncContact(
            id: UUID(),
            name: name,
            instagramHandle: nil,
            email: nil,
            phone: nil,
            styles: [],
            priority: .medium,
            lastContacted: nil,
            createdAt: testDate(2026, 12, 22),
            updatedAt: testDate(2026, 12, 22)
        )
    }

    private func snapshot(
        formatVersion: Int = SyncSnapshot.currentFormatVersion,
        contacts: [SyncContact] = []
    ) -> SyncSnapshot {
        SyncSnapshot(
            formatVersion: formatVersion,
            writtenAt: testDate(2026, 12, 22),
            writtenBy: "test-device",
            contacts: contacts,
            deletedContacts: [],
            styles: SyncStyles(names: [], updatedAt: testDate(2026, 12, 22)),
            followUpPolicy: SyncFollowUpPolicy(policy: .standard, updatedAt: testDate(2026, 12, 22))
        )
    }
}
