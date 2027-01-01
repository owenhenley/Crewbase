import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Bindable var model: ContactListViewModel
    @Environment(SettingsViewModel.self) private var settingsModel: SettingsViewModel?
    @State private var editor: EditorSession?
    @State private var isImporting = false
    @State private var isExporting = false
    @State private var isInspectorPresented: Bool
    @State private var isQuickActionsPresented = false
    @FocusState private var isSearchFocused: Bool
    private let editorOverride: Binding<EditorSession?>?

    init(model: ContactListViewModel, editorOverride: Binding<EditorSession?>? = nil) {
        self.model = model
        self.editorOverride = editorOverride
        _isInspectorPresented = State(initialValue: !model.selection.isEmpty)
    }

    private var editorBinding: Binding<EditorSession?> {
        editorOverride ?? $editor
    }

    var body: some View {
        Group {
            VStack(spacing: 0) {
                Group {
                    if model.rows.isEmpty {
                        emptyState
                    } else {
                        contactTable
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if isInspectorPresented {
                    Divider()
                    inspectorContent
                        .frame(maxWidth: .infinity)
                        .frame(height: 264)
                        .accessibilityIdentifier("contactInspectorPanel")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .background(SubtleScrollerConfigurator())
        .toolbar(removing: .title)
        .searchable(text: $model.query.searchText, prompt: "Search name, Instagram or email")
        .searchFocused($isSearchFocused)
        .help("Search contacts by name, Instagram handle, or email")
        .toolbar { toolbar }
        .sheet(item: editorBinding) { session in
            ContactEditorView(
                viewModel: session.viewModel,
                styles: model.stylesList,
                onSave: { draft in
                    if model.save(draft, id: session.editingID) {
                        editorBinding.wrappedValue = nil
                    }
                },
                onCancel: { editorBinding.wrappedValue = nil }
            )
            .frame(minWidth: 440, minHeight: 500)
        }
        .sheet(isPresented: $model.isShowingSettings) {
            if let settingsModel {
                SettingsView(model: settingsModel) {
                    model.isShowingSettings = false
                }
            }
        }
        .sheet(isPresented: $isQuickActionsPresented) {
            QuickActionsView(
                model: model,
                onEdit: {
                    isQuickActionsPresented = false
                    editSelectedContact()
                },
                onNewContact: {
                    isQuickActionsPresented = false
                    addContact()
                },
                onClose: {
                    isQuickActionsPresented = false
                }
            )
        }
        .fileImporter(
            isPresented: $isImporting,
            allowedContentTypes: [UTType(filenameExtension: "xlsx") ?? .data, .commaSeparatedText],
            allowsMultipleSelection: false
        ) { result in
            handleImportResult(result)
        }
        .fileExporter(
            isPresented: $isExporting,
            document: CSVFileDocument(data: model.exportData()),
            contentType: .commaSeparatedText,
            defaultFilename: "Crewbase"
        ) { result in
            handleExportResult(result)
        }
        .alert("Crewbase", isPresented: Binding(
            get: { model.alertMessage != nil },
            set: { if !$0 { model.alertMessage = nil } }
        )) {
            Button("OK", role: .cancel) { model.alertMessage = nil }
                .help("Dismiss this message")
        } message: {
            Text(model.alertMessage ?? "")
        }
        .alert("Import complete", isPresented: Binding(
            get: { model.importSummary != nil },
            set: { if !$0 { model.importSummary = nil } }
        )) {
            Button("OK", role: .cancel) { model.importSummary = nil }
                .help("Dismiss the import summary")
        } message: {
            if let summary = model.importSummary {
                Text("\(summary.imported) imported, \(summary.skippedDuplicates) duplicates skipped, \(summary.skippedInvalid) invalid rows skipped, \(summary.warnings.count) warnings.")
            }
        }
        .onChange(of: model.selection) { _, selection in
            isInspectorPresented = !selection.isEmpty
        }
        .onChange(of: model.policy) { _, _ in
            model.refreshBadge()
        }
        .onChange(of: model.overdueBadgeMode) { _, _ in
            model.refreshBadge()
        }
        .onChange(of: model.newContactRequestID) { _, _ in
            addContact()
        }
        .onChange(of: model.focusSearchRequestID) { _, _ in
            isSearchFocused = true
        }
        .onChange(of: model.editSelectedRequestID) { _, _ in
            editSelectedContact()
        }
        .onChange(of: model.quickActionsRequestID) { _, _ in
            isQuickActionsPresented = true
        }
        .onAppear {
            model.refreshBadge()
        }
    }

    private var contactTable: some View {
        Group {
            if model.grouping == .none {
                Table(model.rows, selection: $model.selection, sortOrder: $model.sortOrder) {
                    contactColumns
                }
                .id(model.visibleColumns)
            } else {
                Table(
                    of: GroupedContactTableItem.self,
                    selection: groupedSelection,
                    sortOrder: groupedSortOrder
                ) {
                    groupedContactColumns
                } rows: {
                    ForEach(groupedContactRows) { row in
                        TableRow(row).selectionDisabled(row.isGroupHeader)
                    }
                }
                .id(model.visibleColumns)
            }
        }
        .tableStyle(.inset(alternatesRowBackgrounds: true))
        .accessibilityIdentifier("contactsTable")
        .background(TableHeaderColumnMenuInstaller(model: model))
    }

    private var groupedContactRows: [GroupedContactTableItem] {
        GroupedContactTableItem.make(from: model.groupedRows, sortOrder: model.sortOrder)
    }

    private var groupedSelection: Binding<Set<GroupedContactTableItem.ID>> {
        Binding(
            get: { Set(model.selection.map(GroupedContactTableItem.ID.contact)) },
            set: { model.selection = Set($0.compactMap(\.contactID)) }
        )
    }

    private var groupedSortOrder: Binding<[KeyPathComparator<GroupedContactTableItem>]> {
        Binding(
            get: { model.sortOrder.map(Self.groupedComparator(for:)) },
            set: { model.sortOrder = $0.map(Self.contactComparator(for:)) }
        )
    }

    static func groupedComparator(
        for comparator: KeyPathComparator<ContactRow>
    ) -> KeyPathComparator<GroupedContactTableItem> {
        let order = comparator.order
        if comparator.keyPath == \ContactRow.name {
            return KeyPathComparator(\.nameSortKey, order: order)
        } else if comparator.keyPath == \ContactRow.instagramHandleSortKey {
            return KeyPathComparator(\.instagramSortKey, order: order)
        } else if comparator.keyPath == \ContactRow.emailSortKey {
            return KeyPathComparator(\.emailSortKey, order: order)
        } else if comparator.keyPath == \ContactRow.phoneSortKey {
            return KeyPathComparator(\.phoneSortKey, order: order)
        } else if comparator.keyPath == \ContactRow.styleSortKey {
            return KeyPathComparator(\.stylesSortKey, order: order)
        } else if comparator.keyPath == \ContactRow.priority {
            return KeyPathComparator(\.prioritySortKey, order: order)
        } else if comparator.keyPath == \ContactRow.lastContactedSortKey {
            return KeyPathComparator(\.lastContactedSortKey, order: order)
        } else {
            return KeyPathComparator(\.statusSortKey, order: order)
        }
    }

    static func contactComparator(
        for comparator: KeyPathComparator<GroupedContactTableItem>
    ) -> KeyPathComparator<ContactRow> {
        let order = comparator.order
        if comparator.keyPath == \GroupedContactTableItem.nameSortKey {
            return KeyPathComparator(\.name, order: order)
        } else if comparator.keyPath == \GroupedContactTableItem.instagramSortKey {
            return KeyPathComparator(\.instagramHandleSortKey, order: order)
        } else if comparator.keyPath == \GroupedContactTableItem.emailSortKey {
            return KeyPathComparator(\.emailSortKey, order: order)
        } else if comparator.keyPath == \GroupedContactTableItem.phoneSortKey {
            return KeyPathComparator(\.phoneSortKey, order: order)
        } else if comparator.keyPath == \GroupedContactTableItem.stylesSortKey {
            return KeyPathComparator(\.styleSortKey, order: order)
        } else if comparator.keyPath == \GroupedContactTableItem.prioritySortKey {
            return KeyPathComparator(\.priority, order: order)
        } else if comparator.keyPath == \GroupedContactTableItem.lastContactedSortKey {
            return KeyPathComparator(\.lastContactedSortKey, order: order)
        } else {
            return KeyPathComparator(\.status, order: order)
        }
    }

    @TableColumnBuilder<ContactRow, KeyPathComparator<ContactRow>>
    private var contactColumns: some TableColumnContent<ContactRow, KeyPathComparator<ContactRow>> {
            TableColumn("Name", value: \.name) { row in
                HStack(spacing: 8) {
                    ContactAvatarView(name: row.name, imageData: row.profilePhotoData, size: 24)
                    Text(row.name)
                        .lineLimit(1)
                }
            }
            .width(min: 160, ideal: 200)
            if model.visibleColumns.contains(.instagram) {
                TableColumn(ContactColumn.instagram.title, value: \.instagramHandleSortKey) { row in
                    ContactInstagramCell(
                        handle: row.instagramHandle,
                        identifier: "instagram.\(row.id)",
                        onOpen: {
                            model.open(.instagram, for: row)
                        }
                    )
                }
                .width(min: 150, ideal: 180)
            }
            if model.visibleColumns.contains(.email) {
                TableColumn(ContactColumn.email.title, value: \.emailSortKey) { row in
                    Text(row.email ?? "—")
                        .foregroundStyle(row.email == nil ? .secondary : .primary)
                }
                .width(min: 180, ideal: 220)
            }
            if model.visibleColumns.contains(.phone) {
                TableColumn(ContactColumn.phone.title, value: \.phoneSortKey) { row in
                    Text(row.phone ?? "—")
                        .foregroundStyle(row.phone == nil ? .secondary : .primary)
                }
                .width(min: 130, ideal: 150)
            }
            if model.visibleColumns.contains(.styles) {
                TableColumn(ContactColumn.styles.title, value: \.styleSortKey) { row in
                    CategoryChipsCell(categories: row.styles)
                }
                .width(min: 170, ideal: 200)
            }
            if model.visibleColumns.contains(.priority) {
                TableColumn(ContactColumn.priority.title, value: \.priority) { row in
                    PriorityMenu(
                        model: model,
                        contactID: row.id,
                        priority: row.priority,
                        identifier: "priorityMenu.\(row.id)"
                    )
                }
                .width(min: 110, ideal: 130)
            }
            if model.visibleColumns.contains(.lastContacted) {
                TableColumn(ContactColumn.lastContacted.title, value: \.lastContactedSortKey) { row in
                    LastContactedCell(
                        model: model,
                        contactID: row.id,
                        date: row.lastContacted,
                        identifier: "lastContacted.\(row.id)"
                    )
                }
                .width(min: 120, ideal: 150)
            }
            if model.visibleColumns.contains(.status) {
                TableColumn(ContactColumn.status.title, value: \.status) { row in
                    ContactStatusCell(
                        status: row.status,
                        identifier: "status.\(row.id)",
                        onDoubleClick: {
                            model.setLastContacted(model.now, for: row.id)
                        }
                    )
                }
                .width(min: 130, ideal: 150)
            }
    }

    @TableColumnBuilder<GroupedContactTableItem, KeyPathComparator<GroupedContactTableItem>>
    private var groupedContactColumns: some TableColumnContent<
        GroupedContactTableItem,
        KeyPathComparator<GroupedContactTableItem>
    > {
        TableColumn("Name", value: \.nameSortKey) { item in
            if let groupLabel = item.groupLabel {
                Text(groupLabel)
                    .font(.system(.body, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("groupHeader.\(item.groupID ?? "")")
            } else if let row = item.contact {
                HStack(spacing: 8) {
                    ContactAvatarView(name: row.name, imageData: row.profilePhotoData, size: 24)
                    Text(row.name)
                        .lineLimit(1)
                }
            }
        }
        .width(min: 160, ideal: 200)
        if model.visibleColumns.contains(.instagram) {
            TableColumn(ContactColumn.instagram.title, value: \.instagramSortKey) { item in
                if let row = item.contact {
                    ContactInstagramCell(
                        handle: row.instagramHandle,
                        identifier: "instagram.\(row.id)",
                        onOpen: {
                            model.open(.instagram, for: row)
                        }
                    )
                }
            }
            .width(min: 150, ideal: 180)
        }
        if model.visibleColumns.contains(.email) {
            TableColumn(ContactColumn.email.title, value: \.emailSortKey) { item in
                if let row = item.contact {
                    Text(row.email ?? "—")
                        .foregroundStyle(row.email == nil ? .secondary : .primary)
                }
            }
            .width(min: 180, ideal: 220)
        }
        if model.visibleColumns.contains(.phone) {
            TableColumn(ContactColumn.phone.title, value: \.phoneSortKey) { item in
                if let row = item.contact {
                    Text(row.phone ?? "—")
                        .foregroundStyle(row.phone == nil ? .secondary : .primary)
                }
            }
            .width(min: 130, ideal: 150)
        }
        if model.visibleColumns.contains(.styles) {
            TableColumn(ContactColumn.styles.title, value: \.stylesSortKey) { item in
                if let row = item.contact {
                    CategoryChipsCell(categories: row.styles)
                }
            }
            .width(min: 170, ideal: 200)
        }
        if model.visibleColumns.contains(.priority) {
            TableColumn(ContactColumn.priority.title, value: \.prioritySortKey) { item in
                if let row = item.contact {
                    PriorityMenu(
                        model: model,
                        contactID: row.id,
                        priority: row.priority,
                        identifier: "priorityMenu.\(row.id)"
                    )
                }
            }
            .width(min: 110, ideal: 130)
        }
        if model.visibleColumns.contains(.lastContacted) {
            TableColumn(ContactColumn.lastContacted.title, value: \.lastContactedSortKey) { item in
                if let row = item.contact {
                    LastContactedCell(
                        model: model,
                        contactID: row.id,
                        date: row.lastContacted,
                        identifier: "lastContacted.\(row.id)"
                    )
                }
            }
            .width(min: 120, ideal: 150)
        }
        if model.visibleColumns.contains(.status) {
            TableColumn(ContactColumn.status.title, value: \.statusSortKey) { item in
                if let row = item.contact {
                    ContactStatusCell(
                        status: row.status,
                        identifier: "status.\(row.id)",
                        onDoubleClick: {
                            model.setLastContacted(model.now, for: row.id)
                        }
                    )
                }
            }
            .width(min: 130, ideal: 150)
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label(model.query == ContactQuery() ? "Your crew starts here" : "No contacts found", systemImage: "person.3")
        } description: {
            Text(model.query == ContactQuery()
                 ? "Add a contact or import your crew connections."
                 : "Try changing your search or filters.")
        } actions: {
            if model.query == ContactQuery() {
                Button("Add Contact", action: addContact)
                    .accessibilityIdentifier("emptyAddContact")
                    .help("Create a new contact")
                Button("Import Contacts") { isImporting = true }
                    .accessibilityIdentifier("emptyImportContacts")
                    .help("Import contacts from an XLSX or CSV file")
            } else {
                Button("Clear Filters") { model.query = ContactQuery() }
                    .accessibilityIdentifier("clearFilters")
                    .help("Clear search and filters")
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button(action: addContact) {
                Label("Add", systemImage: "plus")
            }
            .accessibilityIdentifier("addContact")
            .help("Add a new contact")

            Button {
                isImporting = true
            } label: {
                Label("Import", systemImage: "square.and.arrow.down")
            }
            .accessibilityIdentifier("importContacts")
            .help("Import contacts from an XLSX or CSV file")

            Button {
                isExporting = true
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            .accessibilityIdentifier("exportContacts")
            .help("Export all contacts as a CSV file")
        }
        ToolbarItem(placement: .navigation) {
            ContactFilterMenus(model: model)
        }
        ToolbarItem(id: "overdueFilter", placement: .navigation) {
            OverdueFilterToggle(model: model)
        }
        ToolbarItem(id: "groupMenu", placement: .navigation) {
            ContactGroupingMenu(model: model)
        }
        ToolbarSpacer(.flexible)
    }

    private func addContact() {
        editorBinding.wrappedValue = EditorSession(
            viewModel: model.makeEditorViewModel(draft: ContactDraft()),
            editingID: nil
        )
    }

    private func editSelectedContact() {
        guard let contact = model.selectedContact else { return }
        editorBinding.wrappedValue = EditorSession(
            viewModel: model.makeEditorViewModel(draft: model.contactDraft(for: contact)),
            editingID: contact.id
        )
    }

    var inspectorContent: ContactInspector {
        ContactInspector(model: model) {
            editSelectedContact()
        }
    }

    func handleImportResult(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            if let url = urls.first {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                model.importFile(at: url)
            }
        case .failure(let error):
            model.alertMessage = error.localizedDescription
        }
    }

    func handleExportResult(_ result: Result<URL, Error>) {
        if case .failure(let error) = result {
            model.alertMessage = error.localizedDescription
        }
    }

}

struct EditorSession: Identifiable {
    let id = UUID()
    let viewModel: ContactEditorViewModel
    let editingID: UUID?
}

struct ContactFilterMenus: View {
    @Bindable var model: ContactListViewModel

    var body: some View {
        HStack(spacing: 8) {
            ContactStyleFilterMenu(model: model)
            ContactPriorityFilterMenu(model: model)
        }
    }
}

private struct ContactStyleFilterMenu: View {
    @Bindable var model: ContactListViewModel

    var body: some View {
        Menu {
            Button("All categories") { model.query.styleFilter = nil }
                .help("Show contacts with any category")
            ForEach(model.stylesList, id: \.self) { style in
                Button(style) { model.query.styleFilter = style }
                    .accessibilityIdentifier("styleFilter.option.\(style)")
                    .help("Show contacts with the \(style) category")
            }
        } label: {
            Label(model.query.styleFilter ?? "Category", systemImage: "tag")
        }
        .accessibilityIdentifier("styleFilter")
        .help("Filter contacts by category")
    }
}

private struct ContactPriorityFilterMenu: View {
    @Bindable var model: ContactListViewModel

    var body: some View {
        Menu {
            Button("All priorities") { model.query.priorityFilter = nil }
                .help("Show contacts with any priority")
            ForEach(Priority.allCases) { priority in
                Button(priority.rawValue) { model.query.priorityFilter = priority }
                    .accessibilityIdentifier("priorityFilter.option.\(priority.rawValue)")
                    .help("Show \(priority.rawValue.lowercased())-priority contacts")
            }
        } label: {
            Label(model.query.priorityFilter?.rawValue ?? "Priority", systemImage: "flag")
        }
        .accessibilityIdentifier("priorityFilter")
        .help("Filter contacts by priority")
    }
}

struct OverdueFilterToggle: View {
    @Bindable var model: ContactListViewModel

    private var overdueAccessibilityLabel: String {
        "Overdue, \(model.overdueCount) \(model.overdueCount == 1 ? "contact" : "contacts")"
    }

    var body: some View {
        Toggle(isOn: $model.query.overdueOnly) {
            Label {
                Text("Overdue")
            } icon: {
                HStack(spacing: 4) {
                    Image(systemName: "clock")
                        .overlay {
                            ToolbarBadgeFrameProbe(identifier: "overdueClockImageFrame")
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    if model.showsToolbarOverdueBadge && model.overdueCount > 0 {
                        Text("\(model.overdueCount)")
                            .font(.caption2.bold())
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 5)
                            .frame(minWidth: 16)
                            .frame(height: 16)
                            .background(.red, in: Capsule())
                            .overlay {
                                ToolbarBadgeFrameProbe(identifier: "overdueCountBadgeFrame")
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .allowsHitTesting(false)
                                    .accessibilityHidden(true)
                            }
                            .accessibilityIdentifier("overdueCountBadge")
                            .accessibilityHidden(true)
                    }
                }
            }
        }
        .toggleStyle(.button)
        .accessibilityIdentifier("overdueOnly")
        .accessibilityLabel(overdueAccessibilityLabel)
        .help("Show only contacts overdue for follow-up")
    }
}

private struct ToolbarBadgeFrameProbe: NSViewRepresentable {
    let identifier: String

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        view.identifier = NSUserInterfaceItemIdentifier(identifier)
        view.isHidden = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

@MainActor
final class TableHeaderColumnMenuController: NSObject, NSMenuDelegate {
    private(set) var model: ContactListViewModel
    let menu = NSMenu(title: "Columns")
    private var columnItems: [ContactColumn: NSMenuItem] = [:]
    private var showAllItem: NSMenuItem?
    private weak var probeView: NSView?
    private static let installRetryDelays: [TimeInterval] = [0.02, 0.06, 0.12, 0.2]

    init(model: ContactListViewModel) {
        self.model = model
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
        buildMenu()
        refreshMenuState()
    }

    private func buildMenu() {
        for column in ContactColumn.allCases {
            let item = NSMenuItem(
                title: column.title,
                action: #selector(toggleColumn(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = column.rawValue
            item.toolTip = "Show or hide the \(column.title) column"
            menu.addItem(item)
            columnItems[column] = item
        }

        menu.addItem(.separator())

        let item = NSMenuItem(
            title: "Show All Columns",
            action: #selector(showAllColumns),
            keyEquivalent: ""
        )
        item.target = self
        item.toolTip = "Show all table columns"
        menu.addItem(item)
        showAllItem = item
    }

    func update(model: ContactListViewModel) {
        self.model = model
        refreshMenuState()
    }

    func refreshMenuState() {
        let visibleColumns = model.visibleColumns
        for column in ContactColumn.allCases {
            columnItems[column]?.state = visibleColumns.contains(column) ? .on : .off
        }
        showAllItem?.isEnabled = visibleColumns.count != ContactColumn.allCases.count
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refreshMenuState()
    }

    @objc func toggleColumn(_ sender: NSMenuItem) {
        guard
            let rawValue = sender.representedObject as? String,
            let column = ContactColumn(rawValue: rawValue)
        else { return }
        model.setColumn(column, visible: !model.visibleColumns.contains(column))
        refreshMenuState()
    }

    @objc func showAllColumns() {
        model.showAllColumns()
        refreshMenuState()
    }

    func attach(to probeView: NSView) {
        self.probeView = probeView
    }

    func scheduleInstall() {
        installOnCurrentTable()
        NSObject.cancelPreviousPerformRequests(
            withTarget: self,
            selector: #selector(installOnCurrentTableSelector),
            object: nil
        )
        for delay in Self.installRetryDelays {
            perform(#selector(installOnCurrentTableSelector), with: nil, afterDelay: delay)
        }
    }

    @objc private func installOnCurrentTableSelector() {
        installOnCurrentTable()
    }

    func invalidate() {
        NSObject.cancelPreviousPerformRequests(
            withTarget: self,
            selector: #selector(installOnCurrentTableSelector),
            object: nil
        )
        probeView = nil
    }

    private func installOnCurrentTable() {
        guard
            let window = probeView?.window,
            let rootView = window.contentView,
            let table = Self.contactTable(in: rootView),
            let headerView = table.headerView
        else { return }
        if headerView.menu !== menu {
            headerView.menu = menu
        }
    }

    private static func contactTable(in view: NSView) -> NSTableView? {
        if let table = view as? NSTableView {
            return table
        }
        for subview in view.subviews {
            if let table = contactTable(in: subview) {
                return table
            }
        }
        return nil
    }
}

private final class HeaderMenuProbeView: NSView {
    weak var controller: TableHeaderColumnMenuController?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        controller?.scheduleInstall()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

private struct TableHeaderColumnMenuInstaller: NSViewRepresentable {
    let model: ContactListViewModel

    func makeCoordinator() -> TableHeaderColumnMenuController {
        TableHeaderColumnMenuController(model: model)
    }

    func makeNSView(context: Context) -> HeaderMenuProbeView {
        let view = HeaderMenuProbeView()
        view.controller = context.coordinator
        context.coordinator.attach(to: view)
        return view
    }

    func updateNSView(_ nsView: HeaderMenuProbeView, context: Context) {
        nsView.controller = context.coordinator
        context.coordinator.attach(to: nsView)
        context.coordinator.update(model: model)
        context.coordinator.scheduleInstall()
    }

    static func dismantleNSView(_ nsView: HeaderMenuProbeView, coordinator: TableHeaderColumnMenuController) {
        coordinator.invalidate()
    }
}

private struct ContactGroupingMenu: View {
    @Bindable var model: ContactListViewModel

    var body: some View {
        Menu {
            Picker("Group", selection: $model.grouping) {
                ForEach(ContactGrouping.allCases) { grouping in
                    Text(grouping.title).tag(grouping)
                }
            }
            .pickerStyle(.inline)
            .accessibilityIdentifier("contactGroupingPicker")
        } label: {
            Label("Group", systemImage: "rectangle.grid.1x2")
        }
        .accessibilityIdentifier("groupMenu")
        .help("Group contacts")
    }
}

struct CSVFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
