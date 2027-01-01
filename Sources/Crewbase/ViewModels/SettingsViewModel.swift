import Foundation
import Observation

enum PhotoRefreshState: Equatable {
    case idle
    case refreshing(processed: Int, total: Int)
    case updated
}

struct RecentlyDeletedContact: Identifiable, Equatable {
    let id: UUID
    let name: String
    let deletedAt: Date
}

@MainActor
@Observable
final class SettingsViewModel {
    private let settings: FollowUpSettings
    private let styles: StyleCatalog
    private let syncService: SyncService?
    private let contacts: ContactRepository?
    private let contactList: ContactListViewModel?

    var newStyleName = ""
    var errorMessage: String?
    var styleBeingEdited: String?
    var editedStyleName = ""
    var recentlyDeleted: [RecentlyDeletedContact] = []
    var photoRefreshUpdatedDisplayDuration: Duration = .seconds(10)
    @ObservationIgnored private var photoRefreshResetTask: Task<Void, Never>?

    init(
        settings: FollowUpSettings,
        styles: StyleCatalog,
        syncService: SyncService? = nil,
        contacts: ContactRepository? = nil,
        contactList: ContactListViewModel? = nil
    ) {
        self.settings = settings
        self.styles = styles
        self.syncService = syncService
        self.contacts = contacts
        self.contactList = contactList
    }

    var policy: FollowUpPolicy {
        get { settings.policy }
        set { settings.policy = newValue }
    }

    var overdueBadgeMode: OverdueBadgeMode {
        get { settings.overdueBadgeMode }
        set { settings.overdueBadgeMode = newValue }
    }

    var appearance: AppAppearance {
        get { settings.appearance }
        set { settings.appearance = newValue }
    }

    var syncEnabled: Bool {
        get { settings.syncEnabled }
        set {
            if let syncService {
                syncService.setEnabled(newValue)
            } else {
                settings.syncEnabled = newValue
            }
        }
    }

    var syncAvailable: Bool {
        syncService?.isAvailable ?? false
    }

    var syncStatus: SyncStatus {
        syncService?.status ?? (settings.syncEnabled ? .unavailable : .disabled)
    }

    var canSyncNow: Bool {
        syncService?.canSyncNow ?? false
    }

    var styleNames: [String] {
        styles.names
    }

    func resetPolicy() {
        settings.reset()
    }

    func addStyle() {
        do {
            try styles.create(name: newStyleName)
            newStyleName = ""
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func renameStyle(_ oldName: String, to newName: String) {
        do { try styles.rename(from: oldName, to: newName) }
        catch { errorMessage = error.localizedDescription }
    }

    func deleteStyle(_ name: String) {
        do { try styles.delete(name: name) }
        catch { errorMessage = error.localizedDescription }
    }

    func moveStyle(from source: Int, to destination: Int) {
        do { try styles.move(from: source, to: destination) }
        catch { errorMessage = error.localizedDescription }
    }

    func moveStyle(sourceID: String, before destinationID: String?) {
        guard let source = styles.names.firstIndex(of: sourceID) else { return }
        let destination: Int
        if let destinationID {
            guard let target = styles.names.firstIndex(of: destinationID) else { return }
            destination = source < target ? target - 1 : target
        } else {
            destination = styles.names.count - 1
        }
        moveStyle(from: source, to: destination)
    }

    func moveStyleUp(named styleName: String) {
        guard let index = styles.names.firstIndex(of: styleName), index > 0 else { return }
        moveStyle(from: index, to: index - 1)
    }

    func moveStyleDown(named styleName: String) {
        guard let index = styles.names.firstIndex(of: styleName),
              index < styles.names.count - 1 else { return }
        moveStyle(from: index, to: index + 1)
    }

    var photoRefreshState: PhotoRefreshState {
        contactList?.profilePhotoRefreshState ?? .idle
    }

    var isRefreshingPhotos: Bool {
        contactList?.isRefreshingProfilePhotos ?? false
    }

    var canRefreshPhotos: Bool {
        contactList != nil && photoRefreshState == .idle
    }

    var photoRefreshProgress: Double {
        contactList?.profilePhotoRefreshProgress ?? 0
    }

    var photoRefreshButtonTitle: String {
        contactList?.profilePhotoRefreshButtonTitle ?? "Refresh All Photos"
    }

    func refreshAllPhotos() {
        contactList?.startRefreshAllProfilePhotos()
    }

    func resetCompletedPhotoRefresh() {
        contactList?.resetCompletedPhotoRefresh()
    }

    func settingsDidAppear() {
        guard photoRefreshState == .updated else { return }
        photoRefreshResetTask?.cancel()
        let duration = photoRefreshUpdatedDisplayDuration
        photoRefreshResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.contactList?.resetCompletedPhotoRefresh()
        }
    }

    func settingsDidDisappear() {
        photoRefreshResetTask?.cancel()
        photoRefreshResetTask = nil
    }

    func reloadRecentlyDeleted() {
        guard let contacts else {
            recentlyDeleted = []
            return
        }
        do {
            let deleted = try contacts.fetchDeleted()
            recentlyDeleted = deleted.compactMap { deletion in
                guard let data = deletion.snapshotData,
                      let snapshot = try? JSONDecoder().decode(DeletedContactSnapshot.self, from: data) else {
                    return nil
                }
                return RecentlyDeletedContact(
                    id: deletion.id,
                    name: snapshot.name,
                    deletedAt: deletion.deletedAt
                )
            }
            .sorted { $0.deletedAt > $1.deletedAt }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func restoreDeleted(_ contact: RecentlyDeletedContact) {
        guard let contacts else { return }
        do {
            try contacts.restoreDeleted(id: contact.id)
            reloadRecentlyDeleted()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func refreshSyncAvailability() {
        guard let syncService else { return }
        Task { await syncService.refreshAvailabilityForSettings() }
    }

    func syncNow() {
        guard let syncService else { return }
        Task { await syncService.syncNow() }
    }

}
