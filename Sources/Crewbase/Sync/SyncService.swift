import Foundation
import Observation
import SwiftData

enum SyncStatus: Equatable {
    case disabled
    case unavailable
    case syncing
    case synced(Date)
    case failed(String)

    var message: String {
        switch self {
        case .disabled:
            "Sync is off"
        case .unavailable:
            "iCloud Drive unavailable"
        case .syncing:
            "Syncing…"
        case .synced(let date):
            date == .distantPast
                ? "Not synced yet"
                : "Last synced \(RelativeDateTimeFormatter().localizedString(for: date, relativeTo: .now))"
        case .failed(let message):
            message
        }
    }
}

@MainActor
protocol SyncDebounceScheduling: AnyObject {
    func schedule(_ operation: @escaping @MainActor () async -> Void)
    func cancel()
}

@MainActor
final class TaskSyncDebounceScheduler: SyncDebounceScheduling {
    private var task: Task<Void, Never>?

    func schedule(_ operation: @escaping @MainActor () async -> Void) {
        task?.cancel()
        task = Task { @MainActor in
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            await operation()
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
    }
}

@MainActor
@Observable
final class SyncService {
    private let contacts: ContactRepository
    private let styles: StyleRepository
    private let applyingContacts: ContactRepository
    private let applyingStyles: StyleRepository
    private let styleCatalog: StyleCatalog
    private let settings: FollowUpSettings
    private let dateProvider: DateProvider
    private let fileStore: SyncFileStore
    private let scheduler: SyncDebounceScheduling
    private let historyChanges: ObservableChangeStream
    private var isSyncing = false
    private var needsAnotherPass = false
    private var hasStarted = false
    private var presenter: SyncDirectoryPresenter?
    @ObservationIgnored private var historyTask: Task<Void, Never>?

    private(set) var isAvailable: Bool
    private(set) var status: SyncStatus

    var canSyncNow: Bool {
        settings.syncEnabled && isAvailable && status != .syncing
    }

    init(
        contacts: ContactRepository,
        styles: StyleRepository,
        applyingContacts: ContactRepository,
        applyingStyles: StyleRepository,
        styleCatalog: StyleCatalog,
        settings: FollowUpSettings,
        dateProvider: DateProvider,
        fileStore: SyncFileStore,
        historyObserver: HistoryObserver,
        scheduler: SyncDebounceScheduling = TaskSyncDebounceScheduler()
    ) {
        self.contacts = contacts
        self.styles = styles
        self.applyingContacts = applyingContacts
        self.applyingStyles = applyingStyles
        self.styleCatalog = styleCatalog
        self.settings = settings
        self.dateProvider = dateProvider
        self.fileStore = fileStore
        self.scheduler = scheduler
        let historyChanges = ObservableChangeStream { _ = historyObserver.eventCounter }
        self.historyChanges = historyChanges
        let available = fileStore.isAvailable
        isAvailable = available
        if !available {
            status = .unavailable
        } else if settings.syncEnabled {
            status = .synced(.distantPast)
        } else {
            status = .disabled
        }
        settings.onPolicyChange = { [weak self] in
            self?.localDataChanged()
        }
        settings.onSyncEnabledChange = { [weak self] in
            self?.syncEnabledDidChange()
        }
        let changes = historyChanges.stream()
        historyTask = Task { [weak self] in
            for await _ in changes {
                self?.localDataChanged()
            }
        }
    }

    deinit {
        historyTask?.cancel()
    }

    func localDataChanged() {
        _ = refreshAvailability()
        guard settings.syncEnabled, isAvailable else { return }
        scheduler.schedule { [weak self] in
            await self?.syncNow()
        }
    }

    func setEnabled(_ enabled: Bool) {
        settings.syncEnabled = enabled
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        _ = refreshAvailability()
        syncEnabledDidChange()
    }

    func refreshAvailabilityForSettings() async {
        let becameAvailable = refreshAvailability()
        guard isAvailable else {
            status = .unavailable
            stopPresenting()
            return
        }
        guard settings.syncEnabled else {
            status = .disabled
            stopPresenting()
            return
        }
        if becameAvailable {
            await syncNow()
        }
    }

    func syncNow() async {
        _ = refreshAvailability()
        if isSyncing {
            needsAnotherPass = true
            return
        }
        guard settings.syncEnabled else {
            status = .disabled
            stopPresenting()
            return
        }
        guard isAvailable else {
            status = .unavailable
            stopPresenting()
            return
        }

        isSyncing = true
        status = .syncing
        defer { isSyncing = false }

        repeat {
            needsAnotherPass = false
            await Task.yield()
            do {
                try syncPass()
            } catch {
                status = .failed(error.localizedDescription)
                return
            }
        } while needsAnotherPass && settings.syncEnabled && fileStore.isAvailable
    }

    private func syncEnabledDidChange() {
        _ = refreshAvailability()
        guard settings.syncEnabled else {
            scheduler.cancel()
            status = .disabled
            stopPresenting()
            return
        }
        guard isAvailable else {
            status = .unavailable
            return
        }
        guard hasStarted else { return }
        startPresentingIfPossible()
        Task { await syncNow() }
    }

    @discardableResult
    private func refreshAvailability() -> Bool {
        let wasAvailable = isAvailable
        isAvailable = fileStore.isAvailable
        let becameAvailable = isAvailable && !wasAvailable
        if becameAvailable {
            settings.enableSyncByDefaultIfNeeded()
        }
        return becameAvailable
    }

    private func syncPass() throws {
        let now = dateProvider.now()
        let pruneBefore = now.addingTimeInterval(-180 * 24 * 60 * 60)
        try applyingContacts.pruneDeletions(olderThan: pruneBefore)
        let local = try makeLocalSnapshot(writtenAt: now).canonicalizingDates()
        let readResult = try fileStore.read()

        if case .unsupportedFormat = readResult.issue {
            status = .failed("Update Crewbase on your other Mac to keep syncing.")
            return
        }

        let remote = readResult.snapshot?.canonicalizingDates()
        var merged = remote.map { SyncMerger.merge(local, $0) } ?? local
        merged.deletedContacts.removeAll { $0.deletedAt < pruneBefore }
        try apply(merged, replacing: local)

        let needsWrite: Bool
        if let remote, !readResult.hasConflicts, readResult.issue != .damaged {
            needsWrite = !merged.hasSameContent(as: remote)
        } else {
            needsWrite = true
        }
        if needsWrite {
            merged.writtenAt = now
            merged.writtenBy = settings.deviceID.uuidString
            try fileStore.write(merged)
        }

        if case .damaged = readResult.issue {
            status = .failed("A damaged sync file was archived; local data was restored.")
        } else {
            status = .synced(now)
        }
        if hasStarted {
            startPresentingIfPossible()
        }
    }

    private func makeLocalSnapshot(writtenAt: Date) throws -> SyncSnapshot {
        let contactSnapshots = try contacts.fetchAll().map {
            SyncContact(
                id: $0.id,
                name: $0.name,
                instagramHandle: $0.instagramHandle,
                email: $0.email,
                phone: $0.phone,
                styles: $0.styles,
                priority: $0.priority,
                lastContacted: $0.lastContacted,
                createdAt: $0.createdAt,
                updatedAt: $0.updatedAt
            )
        }
        let deletedSnapshots = try contacts.fetchDeleted().map {
            SyncDeletedContact(id: $0.id, deletedAt: $0.deletedAt)
        }
        return SyncSnapshot(
            formatVersion: SyncSnapshot.currentFormatVersion,
            writtenAt: writtenAt,
            writtenBy: settings.deviceID.uuidString,
            contacts: contactSnapshots.sorted { $0.id.uuidString < $1.id.uuidString },
            deletedContacts: deletedSnapshots.sorted { $0.id.uuidString < $1.id.uuidString },
            styles: SyncStyles(names: try styles.fetchAll().map(\.name), updatedAt: settings.stylesUpdatedAt),
            followUpPolicy: SyncFollowUpPolicy(policy: settings.policy, updatedAt: settings.policyUpdatedAt)
        )
    }

    private func apply(_ snapshot: SyncSnapshot, replacing local: SyncSnapshot) throws {
        let localContacts = Dictionary(uniqueKeysWithValues: local.contacts.map { ($0.id, $0) })
        let localDeletions = Dictionary(uniqueKeysWithValues: local.deletedContacts.map { ($0.id, $0) })

        for contact in snapshot.contacts where localContacts[contact.id] != contact
            || localDeletions[contact.id] != nil {
            try applyingContacts.upsert(contact)
        }
        for deletion in snapshot.deletedContacts where localDeletions[deletion.id] != deletion
            || localContacts[deletion.id] != nil {
            try applyingContacts.applyDeletion(deletion)
        }

        if local.styles.names != snapshot.styles.names {
            try applyingStyles.replaceAll(with: snapshot.styles.names)
        }
        if local.styles != snapshot.styles {
            settings.applyRemoteStylesUpdatedAt(snapshot.styles.updatedAt)
            try styleCatalog.reload()
        }
        if local.followUpPolicy != snapshot.followUpPolicy {
            settings.applyRemotePolicy(
                snapshot.followUpPolicy.policy,
                updatedAt: snapshot.followUpPolicy.updatedAt
            )
        }
    }

    private func startPresentingIfPossible() {
        guard presenter == nil,
              let directoryURL = fileStore.directoryURL,
              FileManager.default.fileExists(atPath: directoryURL.path) else { return }
        let newPresenter = SyncDirectoryPresenter(url: directoryURL) { [weak self] in
            Task { @MainActor [weak self] in
                await self?.syncNow()
            }
        }
        presenter = newPresenter
        NSFileCoordinator.addFilePresenter(newPresenter)
    }

    private func stopPresenting() {
        guard let presenter else { return }
        NSFileCoordinator.removeFilePresenter(presenter)
        self.presenter = nil
    }
}

private final class SyncDirectoryPresenter: NSObject, NSFilePresenter {
    let presentedItemURL: URL?
    let presentedItemOperationQueue = OperationQueue()
    private let didChange: @Sendable () -> Void

    init(url: URL, didChange: @escaping @Sendable () -> Void) {
        presentedItemURL = url
        self.didChange = didChange
        super.init()
        presentedItemOperationQueue.name = "Crewbase.SyncFilePresenter"
        presentedItemOperationQueue.maxConcurrentOperationCount = 1
    }

    func presentedItemDidChange() {
        didChange()
    }

    func presentedSubitemDidChange(at url: URL) {
        didChange()
    }
}
