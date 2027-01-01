import AppKit
import Foundation
import SwiftUI
import Testing
import ViewInspector
@testable import Crewbase

@Suite @MainActor struct ContentViewTests {
    @Test func stylePriorityAndOverdueFiltersUpdateDisplayedRows() throws {
        let context = try CrewbaseTestContext()
        _ = try context.insert(name: "Bike Crew", styles: ["Bike"], priority: .high)
        _ = try context.insert(
            name: "Outdoor Crew",
            styles: ["Outdoor"],
            priority: .low,
            lastContacted: context.dateProvider.now()
        )
        let model = context.environment.makeContactListViewModel()
        let filterMenus = ContactFilterMenus(model: model)
        let menus = try filterMenus.inspect().findAll(ViewType.Menu.self)
        #expect(menus.count == 2)
        let styleMenu = try #require(menus.first)
        let bikeButton = try styleMenu.find(ViewType.Button.self) { button in
            try button.labelView().findAll(ViewType.Text.self).contains { try $0.string() == "Bike" }
        }
        try bikeButton.tap()
        #expect(model.rows.map(\.name) == ["Bike Crew"])

        let priorityMenu = try filterMenus.inspect().findAll(ViewType.Menu.self)[1]
        let highButton = try priorityMenu.find(ViewType.Button.self) { button in
            try button.labelView().findAll(ViewType.Text.self).contains { try $0.string() == "High" }
        }
        try highButton.tap()
        #expect(model.query.priorityFilter == .high)
        #expect(model.rows.map(\.name) == ["Bike Crew"])

        try OverdueFilterToggle(model: model).inspect()
            .find(viewWithAccessibilityIdentifier: "overdueOnly")
            .toggle()
            .tap()
        #expect(model.query.overdueOnly)
        #expect(model.rows.map(\.name) == ["Bike Crew"])
    }

    @Test func clearFiltersRestoresRowsFromTheNoResultsState() throws {
        let context = try CrewbaseTestContext()
        _ = try context.insert(name: "Crew")
        let model = context.environment.makeContactListViewModel()
        model.query = ContactQuery(searchText: "no matching contact", styleFilter: "Bike", priorityFilter: .low, overdueOnly: true)
        let view = NavigationStack { ContentView(model: model) }
        let inspection = try view.inspect()

        #expect(try inspection.find(text: "No contacts found").string() == "No contacts found")
        try inspection.find(viewWithAccessibilityIdentifier: "clearFilters").button().tap()
        #expect(model.query == ContactQuery())
        #expect(model.rows.map(\.name) == ["Crew"])
    }

    @Test func emptyStateOffersAddAndImportActions() throws {
        let context = try CrewbaseTestContext()
        let view = NavigationStack { ContentView(model: context.environment.makeContactListViewModel()) }
        let inspection = try view.inspect()

        #expect(try !inspection.find(viewWithAccessibilityIdentifier: "emptyAddContact").button().isDisabled())
        #expect(try !inspection.find(viewWithAccessibilityIdentifier: "emptyImportContacts").button().isDisabled())
    }

    @Test func importSummaryAlertDisplaysCountsAndDismisses() throws {
        let context = try CrewbaseTestContext()
        let model = context.environment.makeContactListViewModel()
        model.importSummary = ImportSummary(
            imported: 2,
            skippedDuplicates: 1,
            skippedInvalid: 3,
            warnings: ["One warning"]
        )
        let alert = try ContentView(model: model).inspect().find(ViewType.Alert.self)

        #expect(try alert.title().string() == "Import complete")
        #expect(try alert.message().find(ViewType.Text.self).string() ==
            "2 imported, 1 duplicates skipped, 3 invalid rows skipped, 1 warnings.")
        try alert.dismiss()
        #expect(model.importSummary == nil)
    }

    @Test func successfulFileDialogImportRefreshesTheContactSnapshot() throws {
        let context = try CrewbaseTestContext()
        let model = context.environment.makeContactListViewModel()
        let view = ContentView(model: model)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".csv")
        try Data("Name,Priority\r\nImported from picker,High\r\n".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        view.handleImportResult(.success([url]))
        #expect(model.importSummary?.imported == 1)
        #expect(model.contacts.map(\.name) == ["Imported from picker"])
        view.handleImportResult(.success([]))
        #expect(model.importSummary?.imported == 1)
    }

    @Test func importDialogFailureAppearsInTheErrorAlertState() throws {
        let context = try CrewbaseTestContext()
        let model = context.environment.makeContactListViewModel()
        let view = ContentView(model: model)
        let error = NSError(domain: "CrewbaseTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Picker failed"])
        view.handleImportResult(.failure(error))
        #expect(model.alertMessage == "Picker failed")
    }

    @Test func exportDialogFailureAppearsInTheErrorAlertState() throws {
        let context = try CrewbaseTestContext()
        let model = context.environment.makeContactListViewModel()
        let view = ContentView(model: model)
        let url = URL(fileURLWithPath: "/tmp/Crewbase.csv")
        let error = NSError(domain: "CrewbaseTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Export failed"])
        model.alertMessage = nil
        view.handleExportResult(.success(url))
        #expect(model.alertMessage == nil)
        view.handleExportResult(.failure(error))
        #expect(model.alertMessage == "Export failed")
    }

    @Test func priorityPillMenuUpdatesAndPersistsTheContact() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(name: "Priority Pill", priority: .high)
        let model = context.environment.makeContactListViewModel()
        model.selection = [contact.id]
        let priorityMenu = PriorityMenu(
            model: model,
            contactID: contact.id,
            priority: .high,
            identifier: "priorityMenu.\(contact.id)"
        )
        let menu = try priorityMenu.inspect().find(ViewType.Menu.self)
        let lowButton = try menu.find(ViewType.Button.self) { button in
            try button.labelView().findAll(ViewType.Text.self).contains { try $0.string() == "Low" }
        }
        #expect(try priorityMenu.inspect().find(ViewType.Menu.self).help().string() == "Change contact priority")
        try lowButton.tap()

        #expect(model.selectedContact?.priority == .low)
        #expect(try context.environment.contacts.fetchAll().first?.priority == .low)
    }

    @Test func primaryControlsHaveUsefulTooltips() throws {
        let context = try CrewbaseTestContext()
        let model = context.environment.makeContactListViewModel()
        let content = ContentView(model: model)
        let filterMenus = ContactFilterMenus(model: model)
        let overdueToggle = OverdueFilterToggle(model: model)

        #expect(try content.inspect().find(viewWithAccessibilityIdentifier: "addContact").button().help().string() == "Add a new contact")
        #expect(try filterMenus.inspect().find(viewWithAccessibilityIdentifier: "styleFilter").menu().help().string() == "Filter contacts by category")
        let filterLabel = try filterMenus.inspect().find(viewWithAccessibilityIdentifier: "styleFilter").menu().labelView()
        #expect(try filterLabel.findAll(ViewType.Text.self).contains { try $0.string() == "Category" })
        #expect(try overdueToggle.inspect().find(viewWithAccessibilityIdentifier: "overdueOnly").toggle().help().string() == "Show only contacts overdue for follow-up")
        #expect(try content.inspect().find(viewWithAccessibilityIdentifier: "groupMenu").menu().help().string() == "Group contacts")
    }

    @Test func headerColumnMenuHasSevenTogglesAndUpdatesVisibility() throws {
        let context = try CrewbaseTestContext()
        let model = context.environment.makeContactListViewModel()
        let controller = TableHeaderColumnMenuController(model: model)
        let menu = controller.menu
        let items = menu.items
        let columnItems = items.filter { !$0.isSeparatorItem && $0.title != "Show All Columns" }

        #expect(columnItems.count == ContactColumn.allCases.count)
        #expect(columnItems.map(\.title) == ContactColumn.allCases.map(\.title))
        #expect(columnItems.allSatisfy { $0.state == .on })
        #expect(columnItems.allSatisfy { $0.toolTip == "Show or hide the \($0.title) column" })

        let showAllIndex = try #require(items.firstIndex { $0.title == "Show All Columns" })
        let emailIndex = try #require(items.firstIndex { $0.title == "Email" })
        #expect(!menu.items[showAllIndex].isEnabled)

        let emailItem = menu.items[emailIndex]
        #expect(emailItem.target as? TableHeaderColumnMenuController === controller)
        #expect(emailItem.action != nil)

        controller.toggleColumn(emailItem)
        #expect(!model.visibleColumns.contains(.email))
        #expect(menu.items[emailIndex].state == .off)
        #expect(menu.items[showAllIndex].isEnabled)

        controller.showAllColumns()
        #expect(model.visibleColumns == Set(ContactColumn.allCases))
        #expect(menu.items[emailIndex].state == .on)
        #expect(!menu.items[showAllIndex].isEnabled)

        controller.toggleColumn(emailItem)
        #expect(!model.visibleColumns.contains(.email))
        controller.toggleColumn(emailItem)
        #expect(model.visibleColumns.contains(.email))
    }

    @Test func groupedSortMappingRoundTripsEveryColumnAndDirection() {
        let comparators: [(SortOrder) -> KeyPathComparator<ContactRow>] = [
            { KeyPathComparator(\.name, order: $0) },
            { KeyPathComparator(\.instagramHandleSortKey, order: $0) },
            { KeyPathComparator(\.emailSortKey, order: $0) },
            { KeyPathComparator(\.phoneSortKey, order: $0) },
            { KeyPathComparator(\.styleSortKey, order: $0) },
            { KeyPathComparator(\.priority, order: $0) },
            { KeyPathComparator(\.lastContactedSortKey, order: $0) },
            { KeyPathComparator(\.status, order: $0) },
        ]

        for order in [SortOrder.forward, .reverse] {
            for makeComparator in comparators {
                let contactComparator = makeComparator(order)
                let grouped = ContentView.groupedComparator(for: contactComparator)
                let roundTripped = ContentView.contactComparator(for: grouped)

                #expect(roundTripped.keyPath == contactComparator.keyPath)
                #expect(roundTripped.order == contactComparator.order)
            }
        }
    }

    @Test func clickingInstagramCellOpensTheProfileInTheBrowser() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(name: "Instagram Crew", handle: "crew.handle")
        let model = context.environment.makeContactListViewModel()
        let row = try #require(model.rows.first)
        let cell = ContactInstagramCell(
            handle: row.instagramHandle,
            identifier: "instagram.\(contact.id)",
            onOpen: {
                model.open(.instagram, for: row)
            }
        )
        let button = try cell.inspect()
            .find(viewWithAccessibilityIdentifier: "instagram.\(contact.id)")
            .button()
        #expect(try button.help().string() ==
            "Open this Instagram profile in your browser")

        try button.tap()

        #expect(context.opener.openedURLs.map(\.absoluteString) == [
            "https://www.instagram.com/crew.handle",
        ])
    }

    @Test func doubleClickingStatusCellMarksTheContactAsContactedToday() throws {
        let context = try CrewbaseTestContext()
        let oldDate = testDate(2026, 12, 12)
        let contact = try context.insert(name: "Status Crew", priority: .high, lastContacted: oldDate)
        let model = context.environment.makeContactListViewModel()
        let tracker = DoubleClickTracker()
        let statusCell = ContactStatusCell(
            status: model.status(for: contact),
            identifier: "status.\(contact.id)",
            onDoubleClick: {
                model.setLastContacted(model.now, for: contact.id)
            },
            clickTracker: tracker
        )
        let button = try statusCell.inspect()
            .find(viewWithAccessibilityIdentifier: "status.\(contact.id)")
            .button()
        #expect(try button.help().string() == "Double-click to mark this contact as contacted today")

        try button.tap()
        try button.tap()

        #expect(model.rows.first?.lastContacted == context.dateProvider.now())
        #expect(model.rows.first?.status == .dueIn(days: 30))
        #expect(try context.environment.contacts.fetchAll().first?.lastContacted == context.dateProvider.now())
        #expect(context.badge.counts.last == 0)
    }

    @Test func quickActionsCanMarkTheSelectedContactContacted() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(name: "Quick Action Contact", priority: .high)
        let model = context.environment.makeContactListViewModel()
        model.selection = [contact.id]
        var closed = false
        let view = QuickActionsView(
            model: model,
            onEdit: {},
            onNewContact: {},
            onClose: { closed = true }
        )

        try view.inspect()
            .find(viewWithAccessibilityIdentifier: "quickAction.markContacted")
            .button()
            .tap()

        #expect(closed)
        #expect(model.selectedContact?.lastContacted == context.dateProvider.now())
    }

    @Test func groupMenuPersistsTheSelectedGrouping() throws {
        let context = try CrewbaseTestContext()
        let content = ContentView(model: context.environment.makeContactListViewModel())
        let menu = try content.inspect().find(viewWithAccessibilityIdentifier: "groupMenu").menu()
        let picker = try menu.find(viewWithAccessibilityIdentifier: "contactGroupingPicker").picker()

        #expect(try picker.selectedValue(ContactGrouping.self) == .none)
        try picker.select(value: ContactGrouping.priority)
        #expect(context.environment.settings.contactGrouping == .priority)
        try picker.select(value: ContactGrouping.status)
        #expect(context.environment.settings.contactGrouping == .status)
    }

    @Test func overdueToggleAccessibilityLabelIncludesTheCount() throws {
        let context = try CrewbaseTestContext()
        let model = context.environment.makeContactListViewModel()
        let overdueFilter = OverdueFilterToggle(model: model)
        let overdueToggle = try overdueFilter.inspect().find(viewWithAccessibilityIdentifier: "overdueOnly").toggle()

        #expect(model.overdueCount == 0)
        #expect(try !overdueFilter.inspect().findAll(ViewType.Text.self).map { try $0.string() }.contains("0"))
        #expect(try overdueToggle.accessibilityLabel().string() == "Overdue, 0 contacts")

        let lastContacted = context.calendar.date(byAdding: .day, value: -60, to: context.dateProvider.now())
        _ = try context.insert(name: "Overdue Contact", priority: .high, lastContacted: lastContacted)
        model.reload()

        #expect(try overdueFilter.inspect().find(viewWithAccessibilityIdentifier: "overdueCountBadge").text().string() == "1")
        #expect(try overdueFilter.inspect().find(viewWithAccessibilityIdentifier: "overdueOnly").toggle().accessibilityLabel().string() == "Overdue, 1 contact")

        context.environment.settings.overdueBadgeMode = .off
        #expect(try !overdueFilter.inspect().findAll(ViewType.Text.self).map { try $0.string() }.contains("1"))

        context.environment.settings.overdueBadgeMode = .appOnly
        #expect(try overdueFilter.inspect().find(viewWithAccessibilityIdentifier: "overdueCountBadge").text().string() == "1")
    }

}
