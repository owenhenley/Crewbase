import AppKit
import SnapshotTesting
import SwiftUI
import Testing
@testable import Crewbase

enum SnapshotAppearance: String, CaseIterable, Sendable {
    case light
    case dark

    var name: NSAppearance.Name {
        self == .light ? .aqua : .darkAqua
    }

}

@Suite(.serialized) @MainActor struct SnapshotTests {
    @Test(arguments: SnapshotAppearance.allCases)
    func populatedSelectedScreen(_ appearance: SnapshotAppearance) throws {
        try withSnapshotTesting(record: .never) {
            let (_, model) = try populatedList()
            assertHostedSnapshot(
                NavigationStack { ContentView(model: model) }
                    // In-process capture doesn't composite the inspector's glass vibrancy.
                    .environment(\.usesSolidInspectorButtons, true)
                    .snapshotEnvironment(),
                size: CGSize(width: 1600, height: 900),
                appearance: appearance,
                named: "populated-selected-\(appearance.rawValue)"
            )
        }
    }

    @Test(arguments: SnapshotAppearance.allCases)
    func groupedByPriorityScreen(_ appearance: SnapshotAppearance) throws {
        try withSnapshotTesting(record: .never) {
            let (_, model) = try populatedList()
            model.grouping = .priority
            assertHostedSnapshot(
                NavigationStack { ContentView(model: model) }
                    .environment(\.usesSolidInspectorButtons, true)
                    .snapshotEnvironment(),
                size: CGSize(width: 1600, height: 900),
                appearance: appearance,
                named: "grouped-by-priority-\(appearance.rawValue)"
            )
        }
    }

    @Test(arguments: SnapshotAppearance.allCases)
    func emptyScreen(_ appearance: SnapshotAppearance) throws {
        try withSnapshotTesting(record: .never) {
            let context = try CrewbaseTestContext()
            let view = NavigationStack { ContentView(model: context.environment.makeContactListViewModel()) }
                .snapshotEnvironment()
            assertHostedSnapshot(
                view,
                size: CGSize(width: 1000, height: 700),
                appearance: appearance,
                named: "empty-\(appearance.rawValue)"
            )
        }
    }

    @Test(arguments: SnapshotAppearance.allCases)
    func noResultsScreen(_ appearance: SnapshotAppearance) throws {
        try withSnapshotTesting(record: .never) {
            let context = try CrewbaseTestContext()
            let model = context.environment.makeContactListViewModel()
            model.query.searchText = "No matching crew"
            let view = NavigationStack { ContentView(model: model) }.snapshotEnvironment()
            assertHostedSnapshot(
                view,
                size: CGSize(width: 1000, height: 700),
                appearance: appearance,
                named: "no-results-\(appearance.rawValue)"
            )
        }
    }

    @Test(arguments: SnapshotAppearance.allCases)
    func validEditorScreen(_ appearance: SnapshotAppearance) throws {
        try withSnapshotTesting(record: .never) {
            let context = try CrewbaseTestContext()
            let editor = ContactEditorView(
                viewModel: ContactEditorViewModel(
                    draft: ContactDraft(
                        name: "Alex Rivera",
                        instagramHandle: "alex.rivera.example",
                        styles: ["Outdoor", "Bike"],
                        priority: .high,
                        lastContacted: testDate(2026, 12, 22)
                    ),
                    dateProvider: context.dateProvider
                ),
                styles: context.environment.styleCatalog.names,
                onSave: { _ in },
                onCancel: {}
            )
            assertHostedSnapshot(
                editor.snapshotEnvironment(),
                size: CGSize(width: 520, height: 800),
                appearance: appearance,
                named: "editor-valid-\(appearance.rawValue)"
            )
        }
    }

    @Test(arguments: SnapshotAppearance.allCases)
    func editorValidationErrorScreen(_ appearance: SnapshotAppearance) throws {
        try withSnapshotTesting(record: .never) {
            let context = try CrewbaseTestContext()
            let editor = ContactEditorView(
                viewModel: ContactEditorViewModel(
                    draft: ContactDraft(email: "invalid"),
                    dateProvider: context.dateProvider
                ),
                styles: context.environment.styleCatalog.names,
                onSave: { _ in },
                onCancel: {}
            )
            assertHostedSnapshot(
                editor.snapshotEnvironment(),
                size: CGSize(width: 520, height: 800),
                appearance: appearance,
                named: "editor-validation-error-\(appearance.rawValue)"
            )
        }
    }

    @Test(arguments: SnapshotAppearance.allCases)
    func settingsScreen(_ appearance: SnapshotAppearance) throws {
        try withSnapshotTesting(record: .never) {
            let context = try CrewbaseTestContext()
            let list = context.environment.makeContactListViewModel()
            let settings = SettingsView(model: context.environment.makeSettingsViewModel(contactList: list))
                .snapshotEnvironment()
            let size = fittingSize(of: settings, width: 576)
            assertHostedSnapshot(
                settings,
                size: size,
                appearance: appearance,
                named: "settings-\(appearance.rawValue)"
            )
        }
    }

    @Test(arguments: SnapshotAppearance.allCases)
    func settingsUnavailableScreen(_ appearance: SnapshotAppearance) throws {
        try withSnapshotTesting(record: .never) {
            let context = try CrewbaseTestContext(syncFileStore: UnavailableSyncFileStore())
            let list = context.environment.makeContactListViewModel()
            let settings = SettingsView(model: context.environment.makeSettingsViewModel(contactList: list))
                .snapshotEnvironment()
            let size = fittingSize(of: settings, width: 576)
            assertHostedSnapshot(
                settings,
                size: size,
                appearance: appearance,
                named: "settings-unavailable-\(appearance.rawValue)"
            )
        }
    }

    @Test(arguments: SnapshotAppearance.allCases)
    func narrowWindowScrollsTable(_ appearance: SnapshotAppearance) throws {
        try withSnapshotTesting(record: .never) {
            let (_, model) = try populatedList()
            assertHostedSnapshot(
                NavigationStack { ContentView(model: model) }
                    .environment(\.usesSolidInspectorButtons, true)
                    .snapshotEnvironment(),
                size: CGSize(width: 1000, height: 900),
                appearance: appearance,
                named: "narrow-window-scrolls-table-\(appearance.rawValue)",
                layoutAssertion: { window in
                    let views = window.contentView.map(allDescendantViews(of:)) ?? []
                    let table = views.compactMap { $0 as? NSTableView }.first
                    #expect(table != nil)
                    if let table {
                        let scrollView = table.enclosingScrollView
                        let columnsWidth = table.tableColumns.reduce(CGFloat.zero) { $0 + $1.width }
                        #expect(scrollView?.hasHorizontalScroller == true)
                        #expect(columnsWidth > (scrollView?.contentView.bounds.width ?? .infinity))
                    }
                }
            )
        }
    }

    @Test func tableRescalesAfterColumnVisibilityChanges() throws {
        let (_, model) = try populatedList()
        let selectedContacts = model.selection
        let selectedRow = try #require(model.rows.firstIndex { selectedContacts.contains($0.id) })
        withHostedWindow(
            NavigationStack { ContentView(model: model) },
            size: CGSize(width: 1600, height: 900),
            appearance: .light,
            resizable: true,
            installsToolbar: true
        ) { window, _ in
            @MainActor
            func metrics() -> (NSTableView, CGFloat, CGFloat, CGFloat) {
                guard let contentView = window.contentView else {
                    #expect(Bool(false), "Hosted window has no content view")
                    return (NSTableView(), 0, 0, 0)
                }
                let table = allDescendantViews(of: contentView).compactMap { $0 as? NSTableView }.first
                #expect(table != nil)
                guard let table else { return (NSTableView(), 0, 0, 0) }
                let width = table.tableColumns.reduce(CGFloat.zero) { $0 + $1.width }
                let visibleWidth = table.visibleRect.intersection(table.bounds).width
                return (table, width, table.visibleRect.width, visibleWidth)
            }

            let initial = metrics()
            let initialWindowWidth = window.contentView?.bounds.width ?? 0
            print(
                "wide/all columns",
                initial.1,
                "visible",
                initial.2,
                "effective visible",
                initial.3,
                "table frame",
                initial.0.frame.width
            )

            model.setColumn(.email, visible: false)
            model.setColumn(.phone, visible: false)
            model.setColumn(.instagram, visible: false)
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
            window.displayIfNeeded()

            let hidden = metrics()
            print(
                "wide/hidden columns",
                hidden.1,
                "visible",
                hidden.2,
                "effective visible",
                hidden.3,
                "table frame",
                hidden.0.frame.width,
                "window min",
                window.minSize.width,
                "content min",
                window.contentMinSize.width
            )
            #expect(hidden.0.tableColumns.count == 5)
            #expect(model.selection == selectedContacts)
            #expect(hidden.0.selectedRowIndexes.contains(selectedRow))
            #expect(window.minSize.width <= 1000)
            #expect(window.contentMinSize.width <= 1000)
            #expect(window.contentView?.bounds.width == initialWindowWidth)
            let minimumWidth = hidden.0.tableColumns.reduce(CGFloat.zero) { $0 + $1.minWidth }
            let lastColumnFrame = hidden.0.rect(ofColumn: hidden.0.tableColumns.count - 1)
            #expect(hidden.1 > minimumWidth * 1.5)
            #expect(lastColumnFrame.maxX >= hidden.0.bounds.maxX - 20)

            window.setContentSize(NSSize(width: 1000, height: 900))
            model.showAllColumns()
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
            window.displayIfNeeded()

            let narrow = metrics()
            print(
                "narrow/all columns",
                narrow.1,
                "visible",
                narrow.2,
                "effective visible",
                narrow.3
            )
            #expect(narrow.0.tableColumns.count == ContactColumn.allCases.count + 1)
            #expect(narrow.1 > narrow.2)
            #expect(narrow.0.enclosingScrollView?.hasHorizontalScroller == true)
            #expect(model.selection == selectedContacts)
            #expect(narrow.0.selectedRowIndexes.contains(selectedRow))
        }
    }

    @Test func headerContextMenuControlsColumnVisibility() throws {
        let (_, model) = try populatedList()
        withHostedWindow(
            NavigationStack { ContentView(model: model) },
            size: CGSize(width: 1200, height: 800),
            appearance: .light,
            resizable: true,
            installsToolbar: true
        ) { window, _ in
            @MainActor
            func table() -> NSTableView? {
                guard let contentView = window.contentView else { return nil }
                return allDescendantViews(of: contentView).compactMap { $0 as? NSTableView }.first
            }

            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
            let initialTable = table()
            #expect(initialTable?.headerView?.menu != nil)
            guard let menu = initialTable?.headerView?.menu else { return }
            #expect(menu.items.prefix(ContactColumn.allCases.count).map(\.title) ==
                ContactColumn.allCases.map(\.title))
            #expect(menu.items.first { $0.title == "Email" }?.state == .on)
            guard let emailIndex = menu.items.firstIndex(where: { $0.title == "Email" }) else {
                #expect(Bool(false), "Email column menu item is missing")
                return
            }

            menu.performActionForItem(at: emailIndex)
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
            window.displayIfNeeded()

            #expect(!model.visibleColumns.contains(.email))
            let updatedTable = table()
            #expect(updatedTable?.tableColumns.map(\.title).contains("Email") == false)
            #expect(updatedTable?.headerView?.menu != nil)
            let updatedMenu = updatedTable?.headerView?.menu
            #expect(updatedMenu?.items.first { $0.title == "Email" }?.state == .off)
            guard let showAllIndex = updatedMenu?.items.firstIndex(where: { $0.title == "Show All Columns" }) else {
                #expect(Bool(false), "Show All Columns menu item is missing")
                return
            }

            updatedMenu?.performActionForItem(at: showAllIndex)
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
            window.displayIfNeeded()

            #expect(model.visibleColumns == Set(ContactColumn.allCases))
            #expect(table()?.tableColumns.map(\.title).contains("Email") == true)
            #expect(table()?.headerView?.menu != nil)
        }
    }

    @Test(arguments: [false, true])
    func groupedTableRendersHeaders(withSelection: Bool) throws {
        let context = try CrewbaseTestContext()
        let selected = try context.insert(name: "Alpha High", priority: .high)
        _ = try context.insert(name: "Beta Low", priority: .low)
        let model = context.environment.makeContactListViewModel()
        if withSelection {
            model.selection = [selected.id]
        }
        model.grouping = .priority

        withHostedWindow(
            NavigationStack { ContentView(model: model) },
            size: CGSize(width: 1200, height: 800),
            appearance: .light,
            resizable: true,
            installsToolbar: true
        ) { window, _ in
            @MainActor
            func tableView() -> NSTableView? {
                guard let contentView = window.contentView else { return nil }
                return allDescendantViews(of: contentView).compactMap { $0 as? NSTableView }.first
            }

            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
            window.displayIfNeeded()

            let table = tableView()
            #expect(table != nil)
            guard let table else { return }
            let groups = model.groupedRows
            let groupedRows = GroupedContactTableItem.make(from: groups)
            #expect(groupedRows.filter(\.isGroupHeader).compactMap(\.groupLabel) ==
                groups.map { "\($0.title) · \($0.rows.count)" })
            #expect((table as? NSOutlineView)?.numberOfChildren(ofItem: nil) == groupedRows.count)
            var rowIndex = 0
            var selectedRowIndex: Int?
            for group in groups {
                let headerRow = table.rowView(atRow: rowIndex, makeIfNecessary: true)
                #expect(headerRow != nil)
                if let headerRow {
                    #expect(!headerRow.isGroupRowStyle)
                }
                if withSelection, let offset = group.rows.firstIndex(where: { $0.id == selected.id }) {
                    selectedRowIndex = rowIndex + 1 + offset
                }
                rowIndex += group.rows.count + 1
            }
            #expect(table.numberOfRows == groupedRows.count)
            if withSelection {
                #expect(model.selection == [selected.id])
                if let selectedRowIndex {
                    #expect(table.selectedRowIndexes.contains(selectedRowIndex))
                } else {
                    #expect(Bool(false), "Selected contact is missing from the grouped rows")
                }
            } else {
                #expect(model.selection.isEmpty)
                #expect(table.selectedRowIndexes.isEmpty)
            }
        }
    }

    @Test func groupedTableItemsKeepGroupOrderWhenSortIsReversed() {
        func contact(_ name: String, priority: Priority) -> ContactRow {
            ContactRow(
                id: UUID(),
                name: name,
                instagramHandle: nil,
                email: nil,
                phone: nil,
                styles: [],
                priority: priority,
                lastContacted: nil,
                status: .neverContacted
            )
        }

        let groups = [
            ContactRowGroup(
                id: "high",
                title: "High",
                rows: [
                    contact("Zebra", priority: .high),
                    contact("Alpha", priority: .high)
                ]
            ),
            ContactRowGroup(
                id: "low",
                title: "Low",
                rows: [contact("Beta", priority: .low)]
            )
        ]
        let sortOrder = [KeyPathComparator(\ContactRow.name, order: .reverse)]
        let rows = GroupedContactTableItem.make(from: groups, sortOrder: sortOrder)
        let sortedRows = rows.sorted(using: KeyPathComparator(\.nameSortKey, order: .reverse))

        #expect(sortedRows.map(\.isGroupHeader) == [true, false, false, true, false])
        #expect(sortedRows.compactMap(\.groupLabel) == ["High · 2", "Low · 1"])
        #expect(sortedRows.compactMap(\.contact?.name) == ["Zebra", "Alpha", "Beta"])
    }

    @Test func groupedTableRescalesAfterColumnVisibilityChanges() throws {
        let (_, model) = try populatedList()
        model.grouping = .priority
        let selection = model.selection

        withHostedWindow(
            NavigationStack { ContentView(model: model) },
            size: CGSize(width: 1600, height: 900),
            appearance: .light,
            resizable: true,
            installsToolbar: true
        ) { window, _ in
            @MainActor
            func tableView() -> NSTableView? {
                guard let contentView = window.contentView else { return nil }
                return allDescendantViews(of: contentView).compactMap { $0 as? NSTableView }.first
            }

            let initial = tableView()
            #expect(initial != nil)
            guard let initial else { return }
            #expect(initial.tableColumns.count == ContactColumn.allCases.count + 1)
            #expect((initial as? NSOutlineView)?.numberOfChildren(ofItem: nil) == initial.numberOfRows)

            model.setColumn(.email, visible: false)
            model.setColumn(.phone, visible: false)
            model.setColumn(.instagram, visible: false)
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
            window.displayIfNeeded()

            let hidden = tableView()
            #expect(hidden != nil)
            guard let hidden else { return }
            #expect(hidden.tableColumns.count == 5)
            #expect((hidden as? NSOutlineView)?.numberOfChildren(ofItem: nil) == hidden.numberOfRows)
            #expect(model.selection == selection)
            #expect(hidden.selectedRowIndexes.count == selection.count)

            window.setContentSize(NSSize(width: 1000, height: 900))
            model.showAllColumns()
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
            window.displayIfNeeded()

            let narrow = tableView()
            #expect(narrow != nil)
            guard let narrow else { return }
            let columnsWidth = narrow.tableColumns.reduce(CGFloat.zero) { $0 + $1.width }
            #expect(narrow.tableColumns.count == ContactColumn.allCases.count + 1)
            #expect((narrow as? NSOutlineView)?.numberOfChildren(ofItem: nil) == narrow.numberOfRows)
            #expect(columnsWidth > narrow.visibleRect.width)
            #expect(narrow.enclosingScrollView?.hasHorizontalScroller == true)
            #expect(model.selection == selection)
            #expect(narrow.selectedRowIndexes.count == selection.count)
        }
    }

    @Test func tableSelectionChangesUpdateTheViewModel() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(name: "Alpha High", priority: .high)
        let model = context.environment.makeContactListViewModel()

        withHostedWindow(
            NavigationStack { ContentView(model: model) },
            size: CGSize(width: 1200, height: 800),
            appearance: .light,
            resizable: true,
            installsToolbar: true
        ) { window, _ in
            let table = allDescendantViews(of: window.contentView!)
                .compactMap { $0 as? NSTableView }
                .first
            #expect(table != nil)
            guard let table else { return }
            table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
            window.displayIfNeeded()

            #expect(model.selection == [contact.id])
            #expect(table.selectedRowIndexes.contains(0))
        }
    }

    @Test func toolbarSearchStaysTrailingWithIconAndText() throws {
        let context = try CrewbaseTestContext()
        let model = context.environment.makeContactListViewModel()
        withHostedWindow(
            NavigationStack { ContentView(model: model) },
            size: CGSize(width: 1400, height: 850),
            appearance: .light,
            resizable: true,
            installsToolbar: true,
            showsToolbarLabels: true
        ) { window, _ in
            guard let toolbar = window.toolbar else {
                #expect(Bool(false), "Hosted window has no toolbar")
                return
            }
            #expect(toolbar.displayMode == .iconAndLabel)
            #expect(toolbar.allowsDisplayModeCustomization)
            print("toolbar items", toolbar.items.map { $0.itemIdentifier.rawValue })

            let groupItem = toolbar.items.first {
                $0.itemIdentifier.rawValue.contains("groupMenu")
            }
            let searchItem = toolbar.items.compactMap { $0 as? NSSearchToolbarItem }.first
            let overdueIndex = toolbar.items.firstIndex {
                $0.itemIdentifier.rawValue.contains("overdueFilter")
            }
            let groupIndex = toolbar.items.firstIndex {
                $0.itemIdentifier.rawValue.contains("groupMenu")
            }
            let spacerIndex = toolbar.items.firstIndex {
                $0.itemIdentifier.rawValue == "NSToolbarFlexibleSpaceItem"
            }
            let searchIndex = toolbar.items.firstIndex {
                $0 is NSSearchToolbarItem
            }
            #expect(!toolbar.items.contains {
                $0.itemIdentifier.rawValue.contains("columnsMenu")
            })
            #expect(groupItem?.label == "Group")
            #expect(searchItem != nil)
            #expect(overdueIndex != nil)
            #expect(groupIndex != nil)
            #expect(spacerIndex != nil)
            #expect(searchIndex != nil)
            if let overdueIndex, let groupIndex, let spacerIndex, let searchIndex {
                #expect(overdueIndex == 4)
                #expect(groupIndex == 5)
                #expect(overdueIndex < groupIndex)
                #expect(groupIndex < spacerIndex)
                #expect(spacerIndex < searchIndex)
                #expect(searchIndex == toolbar.items.count - 1)
            }
            guard
                let groupView = groupItem?.view,
                let searchField = searchItem?.searchField,
                let contentView = window.contentView
            else {
                #expect(Bool(false), "Toolbar is missing a Group view or search field")
                return
            }

            let groupFrame = groupView.convert(groupView.bounds, to: contentView)
            let searchFrame = searchField.convert(searchField.bounds, to: contentView)
            let trailingEdge = contentView.bounds.maxX
            print(
                "toolbar positions",
                "group",
                groupFrame,
                "search",
                searchFrame,
                "trailing edge",
                trailingEdge
            )
            #expect(searchFrame.minX > groupFrame.maxX)
            #expect(trailingEdge - searchFrame.maxX <= 40)
        }
    }

    @Test(arguments: SnapshotAppearance.allCases)
    func categoryChipsOverflowCell(_ appearance: SnapshotAppearance) throws {
        try withSnapshotTesting(record: .never) {
            let cell = CategoryChipsCell(categories: ["Outdoor", "Photography", "Social"])
                .padding(.horizontal, 4)
                .frame(width: 170, height: 28)
                .background(Color(nsColor: .controlBackgroundColor))
                .snapshotEnvironment()
            assertHostedSnapshot(
                cell,
                size: CGSize(width: 170, height: 28),
                appearance: appearance,
                named: "category-chips-overflow-\(appearance.rawValue)"
            )
        }
    }

    @Test(arguments: SnapshotAppearance.allCases)
    func hiddenColumnsScreen(_ appearance: SnapshotAppearance) throws {
        try withSnapshotTesting(record: .never) {
            let (_, model) = try populatedList()
            model.setColumn(.email, visible: false)
            model.setColumn(.phone, visible: false)
            assertHostedSnapshot(
                NavigationStack { ContentView(model: model) }
                    .environment(\.usesSolidInspectorButtons, true)
                    .snapshotEnvironment(),
                size: CGSize(width: 1600, height: 900),
                appearance: appearance,
                named: "hidden-columns-\(appearance.rawValue)",
                layoutAssertion: { window in
                    let views = window.contentView.map(allDescendantViews(of:)) ?? []
                    let table = views.compactMap { $0 as? NSTableView }.first
                    #expect(table != nil)
                    if let table {
                        let headers = table.tableColumns.map(\.title)
                        #expect(headers.count == 6)
                        #expect(headers.contains("Name"))
                        #expect(!headers.contains("Email"))
                        #expect(!headers.contains("Phone"))
                    }
                }
            )
        }
    }

    @Test(arguments: [false, true])
    func overdueBadgeFitsInsideRealToolbarItem(_ showsToolbarLabels: Bool) throws {
        let context = try CrewbaseTestContext()
        let lastContacted = context.calendar.date(
            byAdding: .day,
            value: -60,
            to: context.dateProvider.now()
        )
        _ = try context.insert(name: "First overdue", priority: .high, lastContacted: lastContacted)
        _ = try context.insert(name: "Second overdue", priority: .high, lastContacted: lastContacted)
        let model = context.environment.makeContactListViewModel()

        withHostedWindow(
            NavigationStack { ContentView(model: model) },
            size: CGSize(width: 1200, height: 800),
            appearance: .dark,
            installsToolbar: true,
            showsToolbarLabels: showsToolbarLabels
        ) { window, _ in
            #expect(window.toolbar?.displayMode == (showsToolbarLabels ? .iconAndLabel : .iconOnly))
            let item = window.toolbar?.items.first {
                $0.itemIdentifier.rawValue.contains("overdueFilter")
            }
            #expect(item != nil)
            guard let itemView = item?.view else { return }
            let badgeView = allDescendantViews(of: itemView).first {
                $0.identifier?.rawValue == "overdueCountBadgeFrame"
            }
            let clockView = allDescendantViews(of: itemView).first {
                $0.identifier?.rawValue == "overdueClockImageFrame"
            }
            #expect(badgeView != nil)
            #expect(clockView != nil)
            guard let badgeView, let clockView else { return }
            #expect(badgeView.bounds.width > 0)
            #expect(badgeView.bounds.height > 0)
            #expect(clockView.bounds.width > 0)
            #expect(clockView.bounds.height > 0)
            let itemFrame = itemView.convert(itemView.bounds, to: nil)
            let badgeFrame = badgeView.convert(badgeView.bounds, to: nil)
            let clockFrame = clockView.convert(clockView.bounds, to: nil)
            #expect(itemFrame.contains(badgeFrame))
            #expect(itemFrame.contains(clockFrame))
            #expect(!badgeFrame.intersects(clockFrame))
        }
    }

    private func populatedList() throws -> (CrewbaseTestContext, ContactListViewModel) {
        let context = try CrewbaseTestContext()
        var imported = try XLSXContactImporter(calendar: context.calendar)
            .importContacts(from: fixtureURL("Sample Crew.xlsx"))
        imported[0].styles = ["Outdoor", "Bike"]
        imported[1].styles = ["Photography", "Social"]
        for (index, contact) in imported.enumerated() {
            let inserted = try context.environment.contacts.insert(
                contact.draft,
                createdAt: context.dateProvider.now()
            )
            if index == 0 {
                try context.environment.contacts.setProfilePhoto(
                    sampleProfilePhotoData(),
                    attemptedAt: context.dateProvider.now(),
                    id: inserted.id
                )
            }
        }
        _ = try context.insert(name: "Demo Contact", styles: ["Bike", "Social"], priority: .low)
        let model = context.environment.makeContactListViewModel()
        model.selection = [try #require(model.contacts.first?.id)]
        return (context, model)
    }

    private func sampleProfilePhotoData() throws -> Data {
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 64,
            pixelsHigh: 64,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor(calibratedRed: 0.20, green: 0.52, blue: 0.78, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 0, y: 0, width: 64, height: 64)).fill()
        NSGraphicsContext.restoreGraphicsState()
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }

    private func fittingSize<Content: View>(of content: Content, width: CGFloat) -> CGSize {
        let host = NSHostingView(
            rootView: content
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: width)
        )
        host.frame = NSRect(x: 0, y: 0, width: width, height: 900)
        host.layoutSubtreeIfNeeded()
        return CGSize(width: width, height: max(host.fittingSize.height, 1))
    }
}

private extension View {
    func snapshotEnvironment() -> some View {
        environment(\.locale, Locale(identifier: "en_GB"))
            .environment(\.calendar, fixedTestCalendar())
            .environment(\.timeZone, TimeZone(identifier: "Europe/London")!)
    }
}

@MainActor
private func assertHostedSnapshot<Content: View>(
    _ content: Content,
    size: CGSize,
    appearance: SnapshotAppearance,
    named: String,
    layoutAssertion: ((NSWindow) -> Void)? = nil,
    file: StaticString = #filePath,
    testName: String = #function
) {
    withHostedWindow(
        content,
        size: size,
        appearance: appearance
    ) { window, view in
        layoutAssertion?(window)
        assertSnapshot(
            of: view,
            as: .image(precision: 0.98, perceptualPrecision: 0.98),
            named: named,
            file: file,
            testName: testName
        )
    }
}

@MainActor
private func withHostedWindow<Content: View>(
    _ content: Content,
    size: CGSize,
    appearance: SnapshotAppearance,
    resizable: Bool = false,
    installsToolbar: Bool = false,
    showsToolbarLabels: Bool = false,
    action: (NSWindow, NSView) -> Void
) {
    let previousApplicationAppearance = NSApplication.shared.appearance
    let snapshotAppearance = NSAppearance(named: appearance.name)!
    NSApplication.shared.appearance = snapshotAppearance
    defer {
        NSApplication.shared.appearance = previousApplicationAppearance
    }

    let hostedContent = content.environment(\.controlActiveState, .key)
    let rootView = resizable
        ? AnyView(hostedContent.frame(maxWidth: .infinity, maxHeight: .infinity))
        : AnyView(hostedContent.frame(width: size.width, height: size.height))
    let view = NSHostingView(rootView: rootView)
    view.frame = NSRect(origin: .zero, size: size)
    view.appearance = NSAppearance(named: appearance.name)
    let window = NSWindow(
        contentRect: view.frame,
        styleMask: resizable ? [.titled, .closable, .resizable] : [.titled, .closable],
        backing: .buffered,
        defer: false
    )
    window.isReleasedWhenClosed = false
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.appearance = NSAppearance(named: appearance.name)
    window.backgroundColor = .windowBackgroundColor
    if installsToolbar {
        let toolbar = NSToolbar(identifier: "CrewbaseSnapshotToolbar")
        toolbar.displayMode = showsToolbarLabels ? .iconAndLabel : .iconOnly
        toolbar.allowsUserCustomization = false
        toolbar.allowsDisplayModeCustomization = true
        toolbar.autosavesConfiguration = false
        window.toolbar = toolbar
        window.toolbar?.isVisible = true
    }
    window.contentView = view
    window.center()
    NSApp?.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
    window.makeMain()
    window.makeKey()
    window.display()
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
    view.layoutSubtreeIfNeeded()
    window.displayIfNeeded()
    if showsToolbarLabels {
        window.toolbar?.displayMode = .iconAndLabel
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
        view.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
    }
    action(window, view)
    window.orderOut(nil)
}

@MainActor
private func allDescendantViews(of view: NSView) -> [NSView] {
    view.subviews.flatMap { [$0] + allDescendantViews(of: $0) }
}
