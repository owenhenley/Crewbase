import Foundation
import Observation

struct ContactRowGroup: Identifiable {
    let id: String
    let title: String
    let rows: [ContactRow]
}

@MainActor
@Observable
final class ContactListViewModel {
    var query = ContactQuery()
    var sortOrder = [KeyPathComparator(\ContactRow.priority)]
    var selection: Set<UUID> = []
    var alertMessage: String?
    var importSummary: ImportSummary?
    var isDeleteConfirmationPresented = false
    var isShowingSettings = false
    var newContactRequestID = 0
    var focusSearchRequestID = 0
    var editSelectedRequestID = 0
    var quickActionsRequestID = 0
    private(set) var profilePhotoRefreshState: PhotoRefreshState = .idle
    private var cachedContacts: [Contact] = []

    private let contactRepository: ContactRepository
    private let styleCatalog: StyleCatalog
    private let settings: FollowUpSettings
    private let dateProvider: DateProvider
    private let urlOpener: URLOpening
    private let badge: BadgePresenting
    private let importer: ContactImportService
    private let exporter = CSVContactExporter()
    private let actionURLBuilder = ContactActionURLBuilder()
    let calendar: Calendar
    private static let profilePhotoRefreshIntervalMonths = 6
    private let profilePhotoFetcher: ProfilePhotoFetching?
    private let profilePhotoRepository: ContactRepository
    @ObservationIgnored private var changesTask: Task<Void, Never>?
    @ObservationIgnored private var profilePhotoTask: Task<Void, Never>?
    @ObservationIgnored private var refreshAllProfilePhotosTask: Task<Void, Never>?
    @ObservationIgnored private var profilePhotoFetchNeeded = false
    @ObservationIgnored private var attemptedProfilePhotoIDs: Set<UUID> = []

    init(
        contacts: ContactRepository,
        styles: StyleRepository,
        styleCatalog: StyleCatalog? = nil,
        settings: FollowUpSettings,
        dateProvider: DateProvider,
        urlOpener: URLOpening,
        badge: BadgePresenting,
        calendar: Calendar,
        profilePhotoFetcher: ProfilePhotoFetching? = nil,
        profilePhotoRepository: ContactRepository? = nil
    ) {
        contactRepository = contacts
        self.styleCatalog = styleCatalog ?? StyleCatalog(repository: styles)
        self.settings = settings
        self.dateProvider = dateProvider
        self.urlOpener = urlOpener
        self.badge = badge
        self.calendar = calendar
        self.profilePhotoFetcher = profilePhotoFetcher
        self.profilePhotoRepository = profilePhotoRepository ?? contacts
        importer = ContactImportService(
            contacts: contacts,
            styles: styles,
            dateProvider: dateProvider,
            calendar: calendar
        )
        let changes = contacts.changes()
        reload()
        changesTask = Task { [weak self] in
            for await _ in changes {
                self?.reload()
            }
        }
    }

    deinit {
        changesTask?.cancel()
        profilePhotoTask?.cancel()
        refreshAllProfilePhotosTask?.cancel()
    }

    var contacts: [Contact] {
        contactRepository.observedContacts() ?? cachedContacts
    }

    var rows: [ContactRow] {
        var filtered = query.filter(contacts.map(makeRow))
        filtered.sort { lhs, rhs in
            for comparator in sortOrder {
                let result = comparator.compare(lhs, rhs)
                if result != .orderedSame { return result == .orderedAscending }
                if comparator.keyPath == \ContactRow.priority {
                    let leftIsNever = lhs.status == .neverContacted
                    let rightIsNever = rhs.status == .neverContacted
                    if leftIsNever != rightIsNever {
                        return !leftIsNever
                    }
                }
            }
            let leftName = lhs.name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            let rightName = rhs.name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            return leftName.localizedStandardCompare(rightName) == .orderedAscending
        }
        return filtered
    }

    var overdueCount: Int {
        contacts.filter { status(for: $0).isOverdue }.count
    }

    var stylesList: [String] {
        styleCatalog.names
    }

    var policy: FollowUpPolicy {
        settings.policy
    }

    var overdueBadgeMode: OverdueBadgeMode {
        settings.overdueBadgeMode
    }

    var now: Date {
        dateProvider.now()
    }

    var showsToolbarOverdueBadge: Bool {
        overdueBadgeMode != .off
    }

    var visibleColumns: Set<ContactColumn> {
        get { settings.visibleColumns }
        set { settings.visibleColumns = newValue }
    }

    var grouping: ContactGrouping {
        get { settings.contactGrouping }
        set { settings.contactGrouping = newValue }
    }

    var groupedRows: [ContactRowGroup] {
        let visibleRows = rows
        switch grouping {
        case .none:
            return []
        case .priority:
            return Priority.allCases.compactMap { priority in
                let rows = visibleRows.filter { $0.priority == priority }
                guard !rows.isEmpty else { return nil }
                return ContactRowGroup(id: priority.rawValue, title: priority.rawValue, rows: rows)
            }
        case .status:
            let groups: [(id: String, title: String, isOverdue: Bool)] = [
                ("overdue", "Overdue", true),
                ("onTrack", "On track", false),
            ]
            return groups.compactMap { group in
                let rows = visibleRows.filter { $0.status.isOverdue == group.isOverdue }
                guard !rows.isEmpty else { return nil }
                return ContactRowGroup(id: group.id, title: group.title, rows: rows)
            }
        }
    }

    var selectedContact: Contact? {
        guard let id = selection.first else { return nil }
        return contacts.first(where: { $0.id == id })
    }

    func status(for contact: Contact) -> FollowUpStatus {
        settings.policy.status(
            lastContacted: contact.lastContacted,
            priority: contact.priority,
            now: dateProvider.now(),
            calendar: calendar
        )
    }

    func contactDraft(for contact: Contact) -> ContactDraft {
        ContactDraft(
            name: contact.name,
            instagramHandle: contact.instagramHandle ?? "",
            email: contact.email ?? "",
            phone: contact.phone ?? "",
            styles: contact.styles,
            priority: contact.priority,
            lastContacted: contact.lastContacted
        )
    }

    func makeEditorViewModel(draft: ContactDraft) -> ContactEditorViewModel {
        ContactEditorViewModel(
            draft: draft,
            dateProvider: dateProvider,
            profileNameFetcher: profilePhotoFetcher
        )
    }

    @discardableResult
    func save(_ draft: ContactDraft, id: UUID? = nil) -> Bool {
        guard draft.validationError(now: dateProvider.now()) == nil else { return false }
        do {
            if let id {
                try contactRepository.update(draft, id: id)
            } else {
                let contact = try contactRepository.insert(draft, createdAt: dateProvider.now())
                selection = [contact.id]
                requestProfilePhotoFetch()
            }
            refreshBadge()
            return true
        } catch {
            alertMessage = error.localizedDescription
            return false
        }
    }

    func requestNewContact() {
        newContactRequestID += 1
    }

    func requestFocusSearch() {
        focusSearchRequestID += 1
    }

    func requestEditSelected() {
        editSelectedRequestID += 1
    }

    func requestQuickActions() {
        quickActionsRequestID += 1
    }

    func deleteSelected() {
        guard let id = selection.first else { return }
        do {
            try contactRepository.delete(id: id)
            selection.remove(id)
            isDeleteConfirmationPresented = false
            refreshBadge()
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    func markContacted(_ contact: Contact) {
        do {
            try contactRepository.markContacted(id: contact.id, now: dateProvider.now())
            refreshBadge()
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    func setPriority(_ priority: Priority, for id: UUID) {
        do {
            try contactRepository.setPriority(id: id, priority: priority)
            refreshBadge()
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    func setLastContacted(_ date: Date?, for id: UUID) {
        if let date, date > dateProvider.now() {
            alertMessage = ContactDraftError.futureContactDate.localizedDescription
            return
        }
        do {
            try contactRepository.setLastContacted(id: id, date: date)
            refreshBadge()
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    func setColumn(_ column: ContactColumn, visible: Bool) {
        var columns = visibleColumns
        if visible {
            columns.insert(column)
        } else {
            columns.remove(column)
        }
        if !visible,
           let sortKeyPath = sortOrder.first?.keyPath,
           sortKeyPath == column.sortKeyPath {
            sortOrder = [KeyPathComparator(\ContactRow.priority)]
        }
        visibleColumns = columns
    }

    func showAllColumns() {
        visibleColumns = Set(ContactColumn.allCases)
    }

    func open(_ action: ContactAction, for contact: Contact) {
        open(
            action,
            handle: contact.instagramHandle,
            email: contact.email,
            phone: contact.phone
        )
    }

    func open(_ action: ContactAction, for row: ContactRow) {
        open(
            action,
            handle: row.instagramHandle,
            email: row.email,
            phone: row.phone
        )
    }

    private func open(
        _ action: ContactAction,
        handle: String?,
        email: String?,
        phone: String?
    ) {
        guard let url = actionURLBuilder.url(
            for: action,
            handle: handle,
            email: email,
            phone: phone
        ) else { return }
        urlOpener.open(url)
    }

    func importFile(at url: URL) {
        do {
            let previousStyles = styleCatalog.names
            importSummary = try importer.importFile(at: url)
            try styleCatalog.reload()
            if styleCatalog.names != previousStyles {
                settings.markStylesChanged(at: dateProvider.now())
            }
            refreshBadge()
            requestProfilePhotoFetch()
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    func exportData() -> Data {
        exporter.export(contacts.map(makeRow), calendar: calendar)
    }

    func refreshBadge() {
        badge.setOverdueCount(overdueBadgeMode == .dockAndApp ? overdueCount : 0)
    }

    func reload() {
        do {
            cachedContacts = try contactRepository.fetchAll()
            try styleCatalog.reload()
        } catch {
            alertMessage = error.localizedDescription
        }
        refreshBadge()
        requestProfilePhotoFetch()
    }

    func fetchMissingProfilePhotos() async {
        guard profilePhotoFetcher != nil else { return }
        requestProfilePhotoFetch()
        await profilePhotoTask?.value
    }

    private func requestProfilePhotoFetch() {
        guard profilePhotoFetcher != nil else { return }
        profilePhotoFetchNeeded = true
        guard profilePhotoTask == nil else { return }
        profilePhotoTask = Task { [weak self] in
            guard let self else { return }
            while self.profilePhotoFetchNeeded {
                self.profilePhotoFetchNeeded = false
                _ = await self.fetchMissingProfilePhotosPass()
            }
            self.profilePhotoTask = nil
        }
    }

    func startRefreshAllProfilePhotos() {
        guard profilePhotoRefreshState == .idle,
              profilePhotoFetcher != nil,
              refreshAllProfilePhotosTask == nil else { return }
        profilePhotoRefreshState = .refreshing(processed: 0, total: 0)
        refreshAllProfilePhotosTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let updated = await self.refreshAllProfilePhotos { [weak self] processed, total in
                self?.profilePhotoRefreshState = .refreshing(processed: processed, total: total)
            }
            guard !Task.isCancelled else { return }
            self.profilePhotoRefreshState = updated > 0 ? .updated : .idle
            self.refreshAllProfilePhotosTask = nil
        }
    }

    func resetCompletedPhotoRefresh() {
        if profilePhotoRefreshState == .updated {
            profilePhotoRefreshState = .idle
        }
    }

    var isRefreshingProfilePhotos: Bool {
        if case .refreshing = profilePhotoRefreshState { return true }
        return false
    }

    var profilePhotoRefreshProgress: Double {
        guard case .refreshing(let processed, let total) = profilePhotoRefreshState,
              total > 0 else { return 0 }
        return Double(processed) / Double(total)
    }

    var profilePhotoRefreshButtonTitle: String {
        switch profilePhotoRefreshState {
        case .idle:
            "Refresh All Photos"
        case .refreshing(let processed, let total):
            total > 0 ? "Refreshing… \(processed)/\(total)" : "Refreshing…"
        case .updated:
            "Updated"
        }
    }

    @discardableResult
    func refreshAllProfilePhotos(
        progress: (@MainActor (Int, Int) -> Void)? = nil
    ) async -> Int {
        await fetchMissingProfilePhotosPass(forceAll: true, progress: progress)
    }

    @discardableResult
    private func fetchMissingProfilePhotosPass(
        forceAll: Bool = false,
        progress: (@MainActor (Int, Int) -> Void)? = nil
    ) async -> Int {
        guard let profilePhotoFetcher else {
            progress?(0, 0)
            return 0
        }
        let contacts: [Contact]
        do {
            contacts = try profilePhotoRepository.fetchAll()
        } catch {
            alertMessage = error.localizedDescription
            progress?(0, 0)
            return 0
        }
        let now = dateProvider.now()
        let months = Self.profilePhotoRefreshIntervalMonths
        let fallbackInterval = TimeInterval(months) * 30 * 24 * 60 * 60
        let refreshBefore: Date
        if let calendarDate = calendar.date(byAdding: .month, value: -months, to: now) {
            refreshBefore = calendarDate
        } else {
            refreshBefore = now.addingTimeInterval(-fallbackInterval)
        }
        let candidates = contacts.filter { contact in
            guard contact.instagramHandle != nil else { return false }
            if forceAll { return true }
            guard !attemptedProfilePhotoIDs.contains(contact.id) else { return false }
            if contact.profilePhotoData != nil,
               let attemptedAt = contact.profilePhotoAttemptedAt,
               attemptedAt > refreshBefore {
                return false
            }
            return true
        }
        progress?(0, candidates.count)
        var processedCount = 0
        var updatedCount = 0
        let batchSize = 5
        var index = 0
        while index < candidates.count {
            let batch = Array(candidates[index..<min(index + batchSize, candidates.count)])
            for contact in batch {
                attemptedProfilePhotoIDs.insert(contact.id)
            }
            let tasks = batch.map { contact in
                Task { @MainActor in
                    guard !Task.isCancelled,
                          let handle = contact.instagramHandle.flatMap(InstagramHandle.init) else {
                        return (contact.id, nil as Data?)
                    }
                    return (contact.id, try? await profilePhotoFetcher.fetchProfilePhoto(for: handle))
                }
            }
            for task in tasks {
                let (id, fetchedPhotoData) = await task.value
                if Task.isCancelled {
                    tasks.forEach { $0.cancel() }
                    return updatedCount
                }
                if let fetchedPhotoData {
                    do {
                        try profilePhotoRepository.setProfilePhoto(
                            fetchedPhotoData,
                            attemptedAt: now,
                            id: id
                        )
                        updatedCount += 1
                    } catch {
                        alertMessage = error.localizedDescription
                    }
                }
                processedCount += 1
                progress?(processedCount, candidates.count)
            }
            index += batchSize
        }
        return updatedCount
    }

    private func makeRow(_ contact: Contact) -> ContactRow {
        ContactRow(
            id: contact.id,
            name: contact.name,
            instagramHandle: contact.instagramHandle,
            email: contact.email,
            phone: contact.phone,
            styles: contact.styles,
            priority: contact.priority,
            lastContacted: contact.lastContacted,
            status: status(for: contact),
            profilePhotoData: contact.profilePhotoData
        )
    }
}
