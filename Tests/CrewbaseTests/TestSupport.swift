import Foundation
import SwiftData
@testable import Crewbase

@MainActor
final class FixedDateProvider: DateProvider {
    var instant: Date

    init(_ instant: Date = testDate(2026, 12, 22)) {
        self.instant = instant
    }

    func now() -> Date { instant }
}

@MainActor
final class RecordingURLOpener: URLOpening {
    private(set) var openedURLs: [URL] = []

    func open(_ url: URL) {
        openedURLs.append(url)
    }
}

@MainActor
final class RecordingBadgePresenter: BadgePresenting {
    private(set) var counts: [Int] = []

    func setOverdueCount(_ count: Int) {
        counts.append(count)
    }
}

@MainActor
final class ManualSyncDebounceScheduler: SyncDebounceScheduling {
    private var pendingOperation: (@MainActor () async -> Void)?
    private(set) var scheduledCount = 0
    var hasPendingOperation: Bool { pendingOperation != nil }

    func schedule(_ operation: @escaping @MainActor () async -> Void) {
        scheduledCount += 1
        pendingOperation = operation
    }

    func cancel() {
        pendingOperation = nil
    }

    func fire() async {
        let operation = pendingOperation
        pendingOperation = nil
        await operation?()
    }
}

@MainActor
final class CrewbaseTestContext {
    let environment: AppEnvironment
    let dateProvider: FixedDateProvider
    let opener: RecordingURLOpener
    let badge: RecordingBadgePresenter
    let calendar: Calendar
    let syncScheduler: ManualSyncDebounceScheduler

    init(
        now: Date = testDate(2026, 12, 22),
        syncFileStore: SyncFileStore = InMemorySyncFileStore(),
        syncScheduler: ManualSyncDebounceScheduler = ManualSyncDebounceScheduler(),
        profilePhotoFetcher: ProfilePhotoFetching? = nil
    ) throws {
        let fixedCalendar = fixedTestCalendar()
        calendar = fixedCalendar
        dateProvider = FixedDateProvider(now)
        opener = RecordingURLOpener()
        badge = RecordingBadgePresenter()
        self.syncScheduler = syncScheduler
        environment = try AppEnvironment(
            inMemory: true,
            settingsStore: InMemorySettingsStore(),
            dateProvider: dateProvider,
            urlOpener: opener,
            badge: badge,
            calendar: fixedCalendar,
            syncFileStore: syncFileStore,
            syncDebounceScheduler: syncScheduler,
            profilePhotoFetcher: profilePhotoFetcher
        )
    }

    @discardableResult
    func insert(
        name: String,
        handle: String? = nil,
        email: String? = nil,
        phone: String? = nil,
        styles: [String] = [],
        priority: Priority = .medium,
        lastContacted: Date? = nil
    ) throws -> Contact {
        try environment.contacts.insert(
            ContactDraft(
                name: name,
                instagramHandle: handle ?? "",
                email: email ?? "",
                phone: phone ?? "",
                styles: styles,
                priority: priority,
                lastContacted: lastContacted
            ),
            createdAt: dateProvider.now()
        )
    }
}

func fixedTestCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/London")!
    calendar.locale = Locale(identifier: "en_GB")
    return calendar
}

func testDate(
    _ year: Int,
    _ month: Int,
    _ day: Int,
    timeZone: TimeZone = TimeZone(identifier: "Europe/London")!
) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    return calendar.date(from: DateComponents(year: year, month: month, day: day))!
}

func fixtureURL(_ name: String) throws -> URL {
    let url = Bundle.module.resourceURL?
        .appendingPathComponent("Fixtures", isDirectory: true)
        .appendingPathComponent(name)
    guard let url, FileManager.default.fileExists(atPath: url.path) else {
        throw CocoaError(.fileNoSuchFile)
    }
    return url
}

enum TestRepositoryError: LocalizedError {
    case injected

    var errorDescription: String? { "Injected repository failure." }
}

struct FixedContactImporter: ContactImporting {
    let contacts: [ImportedContact]

    func importContacts(from url: URL) throws -> [ImportedContact] {
        contacts
    }
}


@MainActor
final class RecordingProfilePhotoFetcher: ProfilePhotoFetching {
    var photoData = Data([0x89, 0x50, 0x4E, 0x47])
    var fetchDelay: Duration?
    var profileNames: [String: String] = [:]
    var failingHandles: Set<String> = []
    var failingNameHandles: Set<String> = []
    private(set) var requestedHandles: [String] = []
    private(set) var requestedNameHandles: [String] = []

    func fetchProfilePhoto(for handle: InstagramHandle) async throws -> Data {
        requestedHandles.append(handle.value)
        if let fetchDelay {
            try? await Task.sleep(for: fetchDelay)
        }
        if failingHandles.contains(handle.value) {
            throw TestRepositoryError.injected
        }
        return photoData
    }

    func fetchProfileName(for handle: InstagramHandle) async throws -> String? {
        requestedNameHandles.append(handle.value)
        if failingNameHandles.contains(handle.value) {
            throw URLError(.notConnectedToInternet)
        }
        return profileNames[handle.value]
    }
}

@MainActor
final class FailingContactRepository: ContactRepository {
    func fetchAll() throws -> [Contact] { throw TestRepositoryError.injected }
    func insert(_ draft: ContactDraft, createdAt: Date) throws -> Contact { throw TestRepositoryError.injected }
    func update(_ draft: ContactDraft, id: UUID) throws { throw TestRepositoryError.injected }
    func setPriority(id: UUID, priority: Priority) throws { throw TestRepositoryError.injected }
    func setLastContacted(id: UUID, date: Date?) throws { throw TestRepositoryError.injected }
    func setProfilePhoto(_ data: Data?, attemptedAt: Date, id: UUID) throws { throw TestRepositoryError.injected }
    func delete(id: UUID) throws { throw TestRepositoryError.injected }
    func markContacted(id: UUID, now: Date) throws { throw TestRepositoryError.injected }
}

@MainActor
final class CountingContactRepository: ContactRepository {
    private let repository: ContactRepository
    private(set) var fetchCount = 0

    init(repository: ContactRepository) {
        self.repository = repository
    }

    func fetchAll() throws -> [Contact] {
        fetchCount += 1
        return try repository.fetchAll()
    }

    func observedContacts() -> [Contact]? {
        repository.observedContacts()
    }

    func changes() -> AsyncStream<Void> {
        repository.changes()
    }

    func insert(_ draft: ContactDraft, createdAt: Date) throws -> Contact {
        try repository.insert(draft, createdAt: createdAt)
    }

    func update(_ draft: ContactDraft, id: UUID) throws {
        try repository.update(draft, id: id)
    }

    func setPriority(id: UUID, priority: Priority) throws {
        try repository.setPriority(id: id, priority: priority)
    }

    func setLastContacted(id: UUID, date: Date?) throws {
        try repository.setLastContacted(id: id, date: date)
    }

    func setProfilePhoto(_ data: Data?, attemptedAt: Date, id: UUID) throws {
        try repository.setProfilePhoto(data, attemptedAt: attemptedAt, id: id)
    }

    func delete(id: UUID) throws {
        try repository.delete(id: id)
    }

    func markContacted(id: UUID, now: Date) throws {
        try repository.markContacted(id: id, now: now)
    }
}

@MainActor
final class FailingStyleRepository: StyleRepository {
    func fetchAll() throws -> [Style] { throw TestRepositoryError.injected }
    func create(name: String) throws { throw TestRepositoryError.injected }
    func rename(from oldName: String, to newName: String) throws { throw TestRepositoryError.injected }
    func delete(name: String) throws { throw TestRepositoryError.injected }
    func move(from source: Int, to destination: Int) throws { throw TestRepositoryError.injected }
}
