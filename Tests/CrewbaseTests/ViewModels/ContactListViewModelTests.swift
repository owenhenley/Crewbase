import Foundation
import SwiftUI
import Testing
import ViewInspector
@testable import Crewbase

enum SortColumn: String, CaseIterable, Sendable {
    case name
    case instagram
    case email
    case phone
    case style
    case priority
    case lastContacted
}

@Suite @MainActor struct ContactListViewModelTests {
    @Test func resultsObserverRefreshesRowsWithoutRepeatedRepositoryFetches() async throws {
        let context = try CrewbaseTestContext()
        let repository = CountingContactRepository(repository: context.environment.contacts)
        let model = ContactListViewModel(
            contacts: repository,
            styles: context.environment.styles,
            styleCatalog: context.environment.styleCatalog,
            settings: context.environment.settings,
            dateProvider: context.dateProvider,
            urlOpener: context.opener,
            badge: context.badge,
            calendar: context.calendar
        )
        let initialFetchCount = repository.fetchCount
        _ = model.rows
        _ = model.overdueCount
        _ = model.selectedContact
        #expect(repository.fetchCount == initialFetchCount)

        _ = try context.insert(name: "Reloaded Contact")
        #expect(model.rows.map(\.name) == ["Reloaded Contact"])
        #expect(model.contacts.map(\.name) == ["Reloaded Contact"])
        for _ in 0..<100 where repository.fetchCount == initialFetchCount {
            try await Task.sleep(for: .milliseconds(1))
        }
        #expect(repository.fetchCount == initialFetchCount + 1)
    }

    @Test func savingANewContactReloadsTheSnapshotAndSelectsIt() throws {
        let context = try CrewbaseTestContext()
        let model = context.environment.makeContactListViewModel()

        #expect(model.save(ContactDraft(name: "New Contact", priority: .high)))
        #expect(model.selectedContact?.name == "New Contact")
        #expect(model.contacts.map(\.name) == ["New Contact"])
    }

    @Test func updatingAContactReloadsItsSnapshot() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(name: "Before")
        let model = context.environment.makeContactListViewModel()
        model.selection = [contact.id]

        #expect(model.save(ContactDraft(name: "Updated Contact", priority: .medium), id: contact.id))
        #expect(model.selectedContact?.name == "Updated Contact")
        #expect(model.contacts.map(\.name) == ["Updated Contact"])
    }

    @Test func deletingASelectedContactReloadsTheSnapshot() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(name: "Delete Me")
        let model = context.environment.makeContactListViewModel()
        model.selection = [contact.id]
        model.deleteSelected()
        #expect(model.contacts.isEmpty)
        #expect(model.selectedContact == nil)
    }

    @Test func invalidDraftDoesNotMutateTheContactSnapshot() throws {
        let context = try CrewbaseTestContext()
        let model = context.environment.makeContactListViewModel()

        #expect(!model.save(ContactDraft()))
        #expect(model.contacts.isEmpty)
        #expect(model.alertMessage == nil)
    }

    @Test func importFailureIsReportedWithoutReplacingTheSnapshot() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(name: "Keep Me")
        let model = context.environment.makeContactListViewModel()
        model.selection = [contact.id]

        model.importFile(at: URL(fileURLWithPath: "/CrewbaseTests/missing.csv"))
        #expect(model.alertMessage == ContactImportError.unreadableFile.localizedDescription)
        #expect(model.contacts.map(\.name) == ["Keep Me"])
    }

    @Test func exportDataUsesTheCachedContactRows() throws {
        let context = try CrewbaseTestContext()
        _ = try context.insert(name: "Crew", handle: "crew.handle", email: "crew@example.com")
        let model = context.environment.makeContactListViewModel()

        let text = try #require(String(data: model.exportData(), encoding: .utf8))
        #expect(text.contains("Crew,https://www.instagram.com/crew.handle,crew@example.com"))
    }

    @Test func markContactedReloadsStatusAndBadgeCount() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(name: "Due Contact", priority: .high)
        let model = context.environment.makeContactListViewModel()
        model.selection = [contact.id]

        #expect(model.status(for: contact) == .neverContacted)
        #expect(model.overdueCount == 1)
        model.markContacted(contact)
        #expect(model.selectedContact?.lastContacted == context.dateProvider.now())
        #expect(model.status(for: contact) == .dueIn(days: 30))
        #expect(model.overdueCount == 0)
        #expect(context.badge.counts.last == 0)
    }

    @Test func setPriorityReloadsStatusAndBadgeCount() throws {
        let context = try CrewbaseTestContext()
        let lastContacted = context.calendar.date(
            byAdding: .day,
            value: -60,
            to: context.dateProvider.now()
        )
        let contact = try context.insert(name: "Priority Change", priority: .high, lastContacted: lastContacted)
        let model = context.environment.makeContactListViewModel()
        model.selection = [contact.id]
        #expect(model.rows.first?.status == .overdue(days: 30))
        #expect(model.overdueCount == 1)

        model.setPriority(.low, for: contact.id)

        #expect(model.selectedContact?.priority == .low)
        #expect(model.rows.first?.status == .dueIn(days: 30))
        #expect(model.overdueCount == 0)
        #expect(context.badge.counts.last == 0)
    }

    @Test func setLastContactedReloadsStatusAndBadgeCount() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(name: "Date Change", priority: .high)
        let model = context.environment.makeContactListViewModel()
        model.selection = [contact.id]
        #expect(model.rows.first?.status == .neverContacted)
        #expect(model.overdueCount == 1)

        let contactedAt = testDate(2026, 12, 12)
        model.setLastContacted(contactedAt, for: contact.id)

        #expect(model.selectedContact?.lastContacted == contactedAt)
        #expect(model.rows.first?.lastContacted == contactedAt)
        #expect(model.rows.first?.status == .dueIn(days: 20))
        #expect(model.overdueCount == 0)
        #expect(context.badge.counts.last == 0)

        model.setLastContacted(nil, for: contact.id)

        #expect(model.selectedContact?.lastContacted == nil)
        #expect(model.rows.first?.status == .neverContacted)
        #expect(model.overdueCount == 1)
        #expect(context.badge.counts.last == 1)
    }

    @Test func setLastContactedRejectsFutureDatesAndRepositoryFailures() throws {
        let context = try CrewbaseTestContext()
        let originalDate = testDate(2026, 12, 1)
        let contact = try context.insert(name: "Date Contact", lastContacted: originalDate)
        let model = context.environment.makeContactListViewModel()
        let tomorrow = context.calendar.date(byAdding: .day, value: 1, to: context.dateProvider.now())!

        model.setLastContacted(tomorrow, for: contact.id)

        #expect(model.alertMessage == ContactDraftError.futureContactDate.localizedDescription)
        #expect(model.rows.first?.lastContacted == originalDate)
        #expect(try context.environment.contacts.fetchAll().first?.lastContacted == originalDate)

        let failingModel = ContactListViewModel(
            contacts: FailingContactRepository(),
            styles: context.environment.styles,
            styleCatalog: context.environment.styleCatalog,
            settings: context.environment.settings,
            dateProvider: context.dateProvider,
            urlOpener: context.opener,
            badge: context.badge,
            calendar: context.calendar
        )
        failingModel.alertMessage = nil
        failingModel.setLastContacted(context.dateProvider.now(), for: contact.id)
        #expect(failingModel.alertMessage == "Injected repository failure.")
    }

    @Test func repositoryReloadFailuresSurfaceInTheViewModel() throws {
        let context = try CrewbaseTestContext()
        let model = ContactListViewModel(
            contacts: FailingContactRepository(),
            styles: context.environment.styles,
            styleCatalog: context.environment.styleCatalog,
            settings: context.environment.settings,
            dateProvider: context.dateProvider,
            urlOpener: context.opener,
            badge: context.badge,
            calendar: context.calendar
        )
        #expect(model.rows.isEmpty)
        #expect(model.alertMessage == "Injected repository failure.")

        model.alertMessage = nil
        model.reload()
        #expect(model.alertMessage == "Injected repository failure.")
    }

    @Test func styleReloadFailuresSurfaceInTheViewModel() throws {
        let context = try CrewbaseTestContext()
        let brokenCatalog = StyleCatalog(repository: FailingStyleRepository())
        let model = ContactListViewModel(
            contacts: context.environment.contacts,
            styles: context.environment.styles,
            styleCatalog: brokenCatalog,
            settings: context.environment.settings,
            dateProvider: context.dateProvider,
            urlOpener: context.opener,
            badge: context.badge,
            calendar: context.calendar
        )
        #expect(model.alertMessage == "Injected repository failure.")
    }

    @Test(arguments: SortColumn.allCases)
    func sortsEverySortableColumnInBothDirections(_ column: SortColumn) throws {
        let context = try CrewbaseTestContext()
        _ = try context.insert(
            name: "Alpha",
            handle: "zulu",
            email: "c@example.com",
            phone: "300",
            styles: ["Outdoor", "Bike"],
            priority: .high,
            lastContacted: testDate(2026, 12, 21)
        )
        _ = try context.insert(
            name: "Bravo",
            handle: nil,
            email: "b@example.com",
            phone: nil,
            styles: ["Sports"],
            priority: .medium,
            lastContacted: nil
        )
        _ = try context.insert(
            name: "Charlie",
            handle: "alpha",
            email: "a@example.com",
            phone: "100",
            styles: ["Bike"],
            priority: .low,
            lastContacted: testDate(2026, 12, 1)
        )
        let model = context.environment.makeContactListViewModel()

        let expected: (ascending: [String], descending: [String]) = switch column {
        case .name:
            (["Alpha", "Bravo", "Charlie"], ["Charlie", "Bravo", "Alpha"])
        case .instagram:
            (["Charlie", "Alpha", "Bravo"], ["Bravo", "Alpha", "Charlie"])
        case .email:
            (["Charlie", "Bravo", "Alpha"], ["Alpha", "Bravo", "Charlie"])
        case .phone:
            (["Charlie", "Alpha", "Bravo"], ["Bravo", "Alpha", "Charlie"])
        case .style:
            (["Charlie", "Alpha", "Bravo"], ["Bravo", "Alpha", "Charlie"])
        case .priority:
            (["Alpha", "Bravo", "Charlie"], ["Charlie", "Bravo", "Alpha"])
        case .lastContacted:
            (["Charlie", "Alpha", "Bravo"], ["Bravo", "Alpha", "Charlie"])
        }

        model.sortOrder = [comparator(for: column, order: .forward)]
        #expect(model.rows.map(\.name) == expected.ascending)
        model.sortOrder = [comparator(for: column, order: .reverse)]
        #expect(model.rows.map(\.name) == expected.descending)
    }

    @Test func defaultsToPriorityRankAndNameTiebreaks() throws {
        let context = try CrewbaseTestContext()
        _ = try context.insert(name: "Bravo", priority: .high)
        _ = try context.insert(name: "alpha", priority: .high)
        _ = try context.insert(name: "Élodie", priority: .medium)
        _ = try context.insert(name: "Björk", priority: .medium)
        _ = try context.insert(name: "Zed", priority: .low)
        let model = context.environment.makeContactListViewModel()

        #expect(model.sortOrder.first?.keyPath == \ContactRow.priority)
        #expect(model.rows.map(\.name) == ["alpha", "Bravo", "Björk", "Élodie", "Zed"])

        model.sortOrder = [KeyPathComparator(\ContactRow.priority, order: .reverse)]
        #expect(model.rows.map(\.name) == ["Zed", "Björk", "Élodie", "alpha", "Bravo"])
    }

    @Test func prioritySortPutsNeverContactedAtTheBottomOfEachPriorityGroup() throws {
        let context = try CrewbaseTestContext()
        _ = try context.insert(name: "Zulu High Contacted", priority: .high, lastContacted: context.dateProvider.now())
        _ = try context.insert(name: "Alpha High Never", priority: .high)
        _ = try context.insert(name: "Zulu Medium Contacted", priority: .medium, lastContacted: context.dateProvider.now())
        _ = try context.insert(name: "Alpha Medium Never", priority: .medium)
        let model = context.environment.makeContactListViewModel()

        #expect(model.rows.map(\.name) == [
            "Zulu High Contacted",
            "Alpha High Never",
            "Zulu Medium Contacted",
            "Alpha Medium Never",
        ])

        model.sortOrder = [KeyPathComparator(\.priority, order: .reverse)]
        #expect(model.rows.map(\.name) == [
            "Zulu Medium Contacted",
            "Alpha Medium Never",
            "Zulu High Contacted",
            "Alpha High Never",
        ])
    }

    @Test func priorityGroupingOrdersGroupsAndRowsAndHidesEmptyGroups() throws {
        let context = try CrewbaseTestContext()
        _ = try context.insert(name: "Zulu High", priority: .high)
        _ = try context.insert(name: "Alpha High", priority: .high)
        _ = try context.insert(name: "Medium Contact", priority: .medium)
        _ = try context.insert(name: "Low Contact", priority: .low)
        let model = context.environment.makeContactListViewModel()

        model.grouping = .priority

        #expect(model.groupedRows.map(\.title) == ["High", "Medium", "Low"])
        #expect(model.groupedRows.map { $0.rows.count } == [2, 1, 1])
        #expect(model.groupedRows[0].rows.map(\.name) == ["Alpha High", "Zulu High"])

        _ = try context.insert(name: "Another High", priority: .high)
        #expect(model.groupedRows.map(\.title) == ["High", "Medium", "Low"])
    }

    @Test func statusGroupingPlacesOverdueBeforeOnTrackAndHidesEmptyGroups() throws {
        let context = try CrewbaseTestContext()
        let lastMonth = context.calendar.date(
            byAdding: .day,
            value: -40,
            to: context.dateProvider.now()
        )
        _ = try context.insert(name: "Never contacted", priority: .high)
        _ = try context.insert(name: "Overdue", priority: .high, lastContacted: lastMonth)
        _ = try context.insert(name: "On track", priority: .low, lastContacted: context.dateProvider.now())
        let model = context.environment.makeContactListViewModel()

        model.grouping = .status

        #expect(model.groupedRows.map(\.title) == ["Overdue", "On track"])
        #expect(model.groupedRows.map { $0.rows.count } == [2, 1])
        #expect(model.groupedRows[0].rows.allSatisfy { $0.status.isOverdue })

        model.query.searchText = "Overdue"
        #expect(model.groupedRows.map(\.title) == ["Overdue"])
    }

    @Test func groupingAppliesSearchAndFiltersBeforeSortingRows() throws {
        let context = try CrewbaseTestContext()
        _ = try context.insert(name: "Alpha Crew", styles: ["Outdoor"], priority: .high)
        _ = try context.insert(name: "Beta Crew", styles: ["Outdoor"], priority: .high)
        _ = try context.insert(name: "Charlie Crew", styles: ["Bike"], priority: .high)
        _ = try context.insert(name: "Delta Crew", styles: ["Outdoor"], priority: .medium)
        _ = try context.insert(name: "Echo", styles: ["Outdoor"], priority: .high)
        let model = context.environment.makeContactListViewModel()

        model.grouping = .priority
        model.query = ContactQuery(
            searchText: "crew",
            styleFilter: "Outdoor",
            priorityFilter: .high,
            overdueOnly: true
        )
        model.sortOrder = [KeyPathComparator(\ContactRow.name, order: .reverse)]

        #expect(model.groupedRows.map(\.title) == ["High"])
        #expect(model.groupedRows[0].rows.map(\.name) == ["Beta Crew", "Alpha Crew"])
    }

    @Test func visibleColumnsDefaultToAllAndCanBeChanged() throws {
        let context = try CrewbaseTestContext()
        let model = context.environment.makeContactListViewModel()

        #expect(model.visibleColumns == Set(ContactColumn.allCases))
        model.setColumn(.email, visible: false)
        model.setColumn(.phone, visible: false)
        #expect(!model.visibleColumns.contains(.email))
        #expect(!model.visibleColumns.contains(.phone))

        model.setColumn(.email, visible: true)
        #expect(model.visibleColumns.contains(.email))
        model.showAllColumns()
        #expect(model.visibleColumns == Set(ContactColumn.allCases))
    }

    @Test func visibleColumnsPersistAcrossViewModelInstances() throws {
        let context = try CrewbaseTestContext()
        let store = InMemorySettingsStore()
        let firstModel = ContactListViewModel(
            contacts: context.environment.contacts,
            styles: context.environment.styles,
            styleCatalog: context.environment.styleCatalog,
            settings: FollowUpSettings(store: store),
            dateProvider: context.dateProvider,
            urlOpener: context.opener,
            badge: context.badge,
            calendar: context.calendar
        )
        firstModel.setColumn(.email, visible: false)

        let secondModel = ContactListViewModel(
            contacts: context.environment.contacts,
            styles: context.environment.styles,
            styleCatalog: context.environment.styleCatalog,
            settings: FollowUpSettings(store: store),
            dateProvider: context.dateProvider,
            urlOpener: context.opener,
            badge: context.badge,
            calendar: context.calendar
        )

        #expect(!secondModel.visibleColumns.contains(.email))
        #expect(secondModel.visibleColumns.contains(.phone))
    }

    @Test func hidingTheSortedColumnFallsBackToDefaultPrioritySort() throws {
        let context = try CrewbaseTestContext()
        _ = try context.insert(name: "Lower", email: "lower@example.com", priority: .low)
        _ = try context.insert(name: "Higher", email: "higher@example.com", priority: .high)
        let model = context.environment.makeContactListViewModel()
        model.sortOrder = [KeyPathComparator(\ContactRow.emailSortKey, order: .reverse)]

        model.setColumn(.email, visible: false)

        #expect(model.sortOrder.first?.keyPath == \ContactRow.priority)
        #expect(model.rows.map(\.name) == ["Higher", "Lower"])
    }

    @Test func statusSortOrdersNeverMostOverdueAndSoonestDue() throws {
        let context = try CrewbaseTestContext()
        let now = context.dateProvider.now()
        _ = try context.insert(name: "Due Soon", priority: .high, lastContacted: testDate(2026, 11, 22))
        _ = try context.insert(name: "Overdue 1", priority: .high, lastContacted: testDate(2026, 11, 21))
        _ = try context.insert(name: "Overdue 10", priority: .high, lastContacted: testDate(2026, 11, 12))
        _ = try context.insert(name: "Never", priority: .high)
        _ = try context.insert(name: "Due Later", priority: .high, lastContacted: now)
        let model = context.environment.makeContactListViewModel()
        model.sortOrder = [KeyPathComparator(\ContactRow.status, order: .forward)]

        #expect(model.rows.map(\.name) == ["Never", "Overdue 10", "Overdue 1", "Due Soon", "Due Later"])
        model.sortOrder = [KeyPathComparator(\ContactRow.status, order: .reverse)]
        #expect(model.rows.map(\.name) == ["Due Later", "Due Soon", "Overdue 1", "Overdue 10", "Never"])
    }

    @Test func settingsPolicyChangesRowsAndUpdatesTheBadgeThroughTheViewChangeCallback() throws {
        let context = try CrewbaseTestContext()
        _ = try context.insert(
            name: "Almost Due",
            priority: .high,
            lastContacted: context.calendar.date(byAdding: .day, value: -29, to: context.dateProvider.now())
        )
        let listModel = context.environment.makeContactListViewModel()
        let settingsModel = context.environment.makeSettingsViewModel()
        let oldPolicy = listModel.policy
        #expect(listModel.rows.first?.status == .dueIn(days: 1))
        #expect(listModel.overdueCount == 0)

        settingsModel.policy.high = 1
        #expect(listModel.rows.first?.status == .overdue(days: 28))
        #expect(listModel.overdueCount == 1)
        #expect(context.badge.counts.last == 0)

        let contentView = ContentView(model: listModel)
        try contentView.inspect().group().callOnChange(oldValue: oldPolicy, newValue: listModel.policy)
        #expect(context.badge.counts.last == 1)
    }

    @Test func badgeModeImmediatelyUpdatesDockAndToolbarBadges() throws {
        let context = try CrewbaseTestContext()
        let lastContacted = context.calendar.date(
            byAdding: .day,
            value: -60,
            to: context.dateProvider.now()
        )
        _ = try context.insert(name: "Overdue Contact", priority: .high, lastContacted: lastContacted)
        let listModel = context.environment.makeContactListViewModel()
        let contentView = ContentView(model: listModel)
        #expect(listModel.overdueCount == 1)
        #expect(context.badge.counts.last == 1)
        let overdueFilter = OverdueFilterToggle(model: listModel)
        #expect(try overdueFilter.inspect()
            .find(viewWithAccessibilityIdentifier: "overdueOnly")
            .toggle()
            .accessibilityLabel()
            .string() == "Overdue, 1 contact")
        #expect(try overdueFilter.inspect()
            .find(viewWithAccessibilityIdentifier: "overdueCountBadge")
            .text()
            .string() == "1")

        context.environment.settings.overdueBadgeMode = .appOnly
        try contentView.inspect().group().callOnChange(oldValue: OverdueBadgeMode.dockAndApp, newValue: .appOnly)

        #expect(context.badge.counts.last == 0)
        #expect(try overdueFilter.inspect()
            .find(viewWithAccessibilityIdentifier: "overdueOnly")
            .toggle()
            .accessibilityLabel()
            .string() == "Overdue, 1 contact")
        #expect(try overdueFilter.inspect()
            .find(viewWithAccessibilityIdentifier: "overdueCountBadge")
            .text()
            .string() == "1")
        #expect(try overdueFilter.inspect()
            .find(viewWithAccessibilityIdentifier: "overdueOnly")
            .toggle()
            .accessibilityLabel()
            .string() == "Overdue, 1 contact")

        context.environment.settings.overdueBadgeMode = .off
        try contentView.inspect().group().callOnChange(oldValue: OverdueBadgeMode.appOnly, newValue: .off)
        #expect(context.badge.counts.last == 0)
        #expect(try !overdueFilter.inspect().findAll(ViewType.Text.self).map { try $0.string() }.contains("1"))

        context.environment.settings.overdueBadgeMode = .dockAndApp
        try contentView.inspect().group().callOnChange(oldValue: OverdueBadgeMode.off, newValue: .dockAndApp)

        #expect(context.badge.counts.last == 1)
        #expect(try overdueFilter.inspect()
            .find(viewWithAccessibilityIdentifier: "overdueOnly")
            .toggle()
            .accessibilityLabel()
            .string() == "Overdue, 1 contact")
        #expect(try overdueFilter.inspect()
            .find(viewWithAccessibilityIdentifier: "overdueCountBadge")
            .text()
            .string() == "1")
    }

    @Test func settingsStyleRenameUpdatesTheSharedCatalogAndContactRows() throws {
        let context = try CrewbaseTestContext()
        _ = try context.insert(name: "Outdoor Contact", styles: ["Outdoor", "Bike"])
        let listModel = context.environment.makeContactListViewModel()
        let settingsModel = context.environment.makeSettingsViewModel()

        #expect(listModel.stylesList.contains("Outdoor"))
        settingsModel.renameStyle("Outdoor", to: "Locations")
        #expect(listModel.stylesList.contains("Locations"))
        #expect(!listModel.stylesList.contains("Outdoor"))
        #expect(listModel.rows.first?.styles == ["Locations", "Bike"])
    }

    @Test func groupedRowsAreEmptyWhenGroupingIsNone() throws {
        let context = try CrewbaseTestContext()
        _ = try context.insert(name: "Crew")
        let model = context.environment.makeContactListViewModel()

        #expect(model.grouping == .none)
        #expect(model.groupedRows.isEmpty)
        #expect(model.rows.map(\.name) == ["Crew"])
    }

    @Test func repositoryFailuresDuringMutationsSurfaceInTheAlert() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(name: "Contact")
        let model = ContactListViewModel(
            contacts: FailingContactRepository(),
            styles: context.environment.styles,
            styleCatalog: context.environment.styleCatalog,
            settings: context.environment.settings,
            dateProvider: context.dateProvider,
            urlOpener: context.opener,
            badge: context.badge,
            calendar: context.calendar
        )

        model.alertMessage = nil
        #expect(!model.save(ContactDraft(name: "New")))
        #expect(model.alertMessage == "Injected repository failure.")

        model.alertMessage = nil
        model.selection = [contact.id]
        model.deleteSelected()
        #expect(model.alertMessage == "Injected repository failure.")
        #expect(model.isDeleteConfirmationPresented == false)

        model.alertMessage = nil
        model.markContacted(contact)
        #expect(model.alertMessage == "Injected repository failure.")

        model.alertMessage = nil
        model.setPriority(.high, for: contact.id)
        #expect(model.alertMessage == "Injected repository failure.")
    }

    @Test func importingANewStyleRefreshesTheCatalogAndSyncTimestamp() throws {
        let context = try CrewbaseTestContext(now: testDate(2026, 12, 22))
        let model = context.environment.makeContactListViewModel()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".csv")
        try Data("Name,Category\r\nImported Crew,Underwater\r\n".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        context.dateProvider.instant = testDate(2026, 12, 23)

        model.importFile(at: url)

        #expect(model.importSummary?.imported == 1)
        #expect(model.stylesList.contains("Underwater"))
        #expect(context.environment.settings.stylesUpdatedAt == testDate(2026, 12, 23))
        #expect(model.rows.first?.styles == ["Underwater"])
    }

    @Test func existingContactsFetchMissingProfilePhotosOnce() async throws {
        let fetcher = RecordingProfilePhotoFetcher()
        fetcher.photoData = Data([1, 2, 3, 4])
        let context = try CrewbaseTestContext(profilePhotoFetcher: fetcher)
        let withHandle = try context.insert(name: "Has Handle", handle: "@crew.handle")
        let withoutHandle = try context.insert(name: "No Handle")
        let model = context.environment.makeContactListViewModel()

        await model.fetchMissingProfilePhotos()

        let fetched = try #require(
            context.environment.contacts.fetchAll().first(where: { $0.id == withHandle.id })
        )
        #expect(fetcher.requestedHandles == ["crew.handle"])
        #expect(fetched.profilePhotoData == fetcher.photoData)
        #expect(fetched.profilePhotoAttemptedAt == context.dateProvider.now())
        #expect(model.rows.first(where: { $0.id == withHandle.id })?.profilePhotoData == fetcher.photoData)

        let untouched = try #require(
            context.environment.contacts.fetchAll().first(where: { $0.id == withoutHandle.id })
        )
        #expect(untouched.profilePhotoData == nil)
        #expect(untouched.profilePhotoAttemptedAt == nil)

        context.dateProvider.instant = testDate(2026, 12, 23)
        await model.fetchMissingProfilePhotos()
        #expect(fetcher.requestedHandles == ["crew.handle"])
    }

    @Test func eachNewContactFetchesItsProfilePhotoOnce() async throws {
        let fetcher = RecordingProfilePhotoFetcher()
        fetcher.photoData = Data([9, 8, 7])
        let context = try CrewbaseTestContext(profilePhotoFetcher: fetcher)
        let model = context.environment.makeContactListViewModel()

        #expect(model.save(ContactDraft(name: "Alice", instagramHandle: "@alice.crew")))
        await model.fetchMissingProfilePhotos()
        #expect(fetcher.requestedHandles == ["alice.crew"])
        #expect(model.contacts.first(where: { $0.name == "Alice" })?.profilePhotoData == fetcher.photoData)

        #expect(model.save(ContactDraft(name: "Bob", instagramHandle: "bob.crew")))
        await model.fetchMissingProfilePhotos()
        #expect(fetcher.requestedHandles == ["alice.crew", "bob.crew"])
        #expect(model.contacts.first(where: { $0.name == "Bob" })?.profilePhotoData == fetcher.photoData)

        await model.fetchMissingProfilePhotos()
        #expect(fetcher.requestedHandles == ["alice.crew", "bob.crew"])
    }

    @Test func failedProfilePhotoFetchRetriesOnNextLaunchAndStopsAfterSuccess() async throws {
        let fetcher = RecordingProfilePhotoFetcher()
        fetcher.failingHandles = ["missing.photo", "legacy.photo"]
        let context = try CrewbaseTestContext(profilePhotoFetcher: fetcher)
        let contact = try context.insert(name: "Missing Photo", handle: "missing.photo")
        let legacy = try context.insert(name: "Previously Failed", handle: "legacy.photo")
        try context.environment.contacts.setProfilePhoto(
            nil,
            attemptedAt: context.dateProvider.now(),
            id: legacy.id
        )
        let model = context.environment.makeContactListViewModel()

        await model.fetchMissingProfilePhotos()
        let failedContacts = Dictionary(
            uniqueKeysWithValues: try context.environment.contacts.fetchAll().map { ($0.id, $0) }
        )
        #expect(Set(fetcher.requestedHandles) == ["missing.photo", "legacy.photo"])
        #expect(failedContacts[contact.id]?.profilePhotoData == nil)
        #expect(failedContacts[contact.id]?.profilePhotoAttemptedAt == nil)
        #expect(failedContacts[legacy.id]?.profilePhotoData == nil)

        fetcher.failingHandles = []
        context.dateProvider.instant = testDate(2026, 12, 23)
        let nextLaunch = context.environment.makeContactListViewModel()
        await nextLaunch.fetchMissingProfilePhotos()
        let recoveredContacts = Dictionary(
            uniqueKeysWithValues: try context.environment.contacts.fetchAll().map { ($0.id, $0) }
        )
        #expect(fetcher.requestedHandles.count == 4)
        #expect(Set(fetcher.requestedHandles) == ["missing.photo", "legacy.photo"])
        #expect(recoveredContacts[contact.id]?.profilePhotoData == fetcher.photoData)
        #expect(recoveredContacts[contact.id]?.profilePhotoAttemptedAt == testDate(2026, 12, 23))
        #expect(recoveredContacts[legacy.id]?.profilePhotoData == fetcher.photoData)

        await nextLaunch.fetchMissingProfilePhotos()
        #expect(fetcher.requestedHandles.count == 4)
    }

    @Test func existingContactsRefreshTheirProfilePhotosEverySixMonths() async throws {
        let fetcher = RecordingProfilePhotoFetcher()
        fetcher.photoData = Data([1, 2, 3])
        let context = try CrewbaseTestContext(profilePhotoFetcher: fetcher)
        let contact = try context.insert(name: "Seasonal Crew", handle: "seasonal.crew")
        let model = context.environment.makeContactListViewModel()

        await model.fetchMissingProfilePhotos()
        #expect(fetcher.requestedHandles == ["seasonal.crew"])

        context.dateProvider.instant = context.calendar.date(
            byAdding: .month,
            value: 5,
            to: context.dateProvider.now()
        )!
        await withNewLaunch(context) { launch in
            await launch.fetchMissingProfilePhotos()
        }
        #expect(fetcher.requestedHandles == ["seasonal.crew"])

        fetcher.photoData = Data([4, 5, 6])
        context.dateProvider.instant = context.calendar.date(
            byAdding: .month,
            value: 1,
            to: context.dateProvider.now()
        )!
        await withNewLaunch(context) { launch in
            await launch.fetchMissingProfilePhotos()
        }
        #expect(fetcher.requestedHandles == ["seasonal.crew", "seasonal.crew"])
        let refreshed = try #require(
            context.environment.contacts.fetchAll().first(where: { $0.id == contact.id })
        )
        #expect(refreshed.profilePhotoData == Data([4, 5, 6]))
        #expect(refreshed.profilePhotoAttemptedAt == context.dateProvider.now())
    }

    @Test func failedSixMonthRefreshKeepsTheExistingPhotoAndRetriesNextLaunch() async throws {
        let fetcher = RecordingProfilePhotoFetcher()
        fetcher.photoData = Data([1, 2, 3])
        let context = try CrewbaseTestContext(profilePhotoFetcher: fetcher)
        let contact = try context.insert(name: "Seasonal Crew", handle: "seasonal.crew")
        let model = context.environment.makeContactListViewModel()
        await model.fetchMissingProfilePhotos()
        let originalAttempt = context.dateProvider.now()

        fetcher.failingHandles = ["seasonal.crew"]
        context.dateProvider.instant = context.calendar.date(
            byAdding: .month,
            value: 6,
            to: context.dateProvider.now()
        )!
        let sixMonthLaunch = context.environment.makeContactListViewModel()
        await sixMonthLaunch.fetchMissingProfilePhotos()

        let afterFailure = try #require(
            context.environment.contacts.fetchAll().first(where: { $0.id == contact.id })
        )
        #expect(fetcher.requestedHandles == ["seasonal.crew", "seasonal.crew"])
        #expect(afterFailure.profilePhotoData == Data([1, 2, 3]))
        #expect(afterFailure.profilePhotoAttemptedAt == originalAttempt)

        fetcher.failingHandles = []
        fetcher.photoData = Data([4, 5, 6])
        context.dateProvider.instant = context.calendar.date(
            byAdding: .day,
            value: 1,
            to: context.dateProvider.now()
        )!
        let retryLaunch = context.environment.makeContactListViewModel()
        await retryLaunch.fetchMissingProfilePhotos()

        let refreshed = try #require(
            context.environment.contacts.fetchAll().first(where: { $0.id == contact.id })
        )
        #expect(fetcher.requestedHandles == ["seasonal.crew", "seasonal.crew", "seasonal.crew"])
        #expect(refreshed.profilePhotoData == Data([4, 5, 6]))
    }

    @Test func importedContactsFetchTheirProfilePhotosOnce() async throws {
        let fetcher = RecordingProfilePhotoFetcher()
        let context = try CrewbaseTestContext(profilePhotoFetcher: fetcher)
        let model = context.environment.makeContactListViewModel()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".csv")
        try Data("Name,IG\r\nImported Crew,@imported.crew\r\n".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        model.importFile(at: url)
        await model.fetchMissingProfilePhotos()

        #expect(fetcher.requestedHandles == ["imported.crew"])
        #expect(model.contacts.first(where: { $0.name == "Imported Crew" })?.profilePhotoData == fetcher.photoData)
    }

    @Test func profilePhotoFetchDoesNotScheduleSync() async throws {
        let fetcher = RecordingProfilePhotoFetcher()
        let context = try CrewbaseTestContext(profilePhotoFetcher: fetcher)
        _ = try context.insert(name: "Crew", handle: "crew.handle")
        for _ in 0..<100 where context.syncScheduler.scheduledCount == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        let baseline = context.syncScheduler.scheduledCount
        let model = context.environment.makeContactListViewModel()

        await model.fetchMissingProfilePhotos()
        try await Task.sleep(for: .milliseconds(30))

        #expect(fetcher.requestedHandles == ["crew.handle"])
        #expect(context.syncScheduler.scheduledCount == baseline)
    }

    private func withNewLaunch(
        _ context: CrewbaseTestContext,
        _ operation: (ContactListViewModel) async -> Void
    ) async {
        let launch = context.environment.makeContactListViewModel()
        await operation(launch)
    }

    private func comparator(
        for column: SortColumn,
        order: SortOrder
    ) -> KeyPathComparator<ContactRow> {
        switch column {
        case .name: KeyPathComparator(\ContactRow.name, order: order)
        case .instagram: KeyPathComparator(\ContactRow.instagramHandleSortKey, order: order)
        case .email: KeyPathComparator(\ContactRow.emailSortKey, order: order)
        case .phone: KeyPathComparator(\ContactRow.phoneSortKey, order: order)
        case .style: KeyPathComparator(\ContactRow.styleSortKey, order: order)
        case .priority: KeyPathComparator(\ContactRow.priority, order: order)
        case .lastContacted: KeyPathComparator(\ContactRow.lastContactedSortKey, order: order)
        }
    }
}
