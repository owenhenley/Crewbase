import SwiftUI

private struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var position = CGPoint.zero
        var rowHeight: CGFloat = 0
        var maxX: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if position.x > 0, position.x + size.width > maxWidth {
                position.x = 0
                position.y += rowHeight + spacing
                rowHeight = 0
            }
            maxX = max(maxX, position.x + size.width)
            rowHeight = max(rowHeight, size.height)
            position.x += size.width + spacing
        }

        return CGSize(
            width: proposal.width ?? maxX,
            height: position.y + rowHeight
        )
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        var position = CGPoint(x: bounds.minX, y: bounds.minY)
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if position.x > bounds.minX, position.x + size.width > bounds.maxX {
                position.x = bounds.minX
                position.y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(
                at: position,
                anchor: .topLeading,
                proposal: ProposedViewSize(size)
            )
            position.x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

private struct StyleReorderItem: Identifiable, Sendable {
    let name: String

    var id: String { name }
}

struct SettingsView: View {
    static let closeKeyboardShortcut = KeyboardShortcut.cancelAction

    @Bindable var model: SettingsViewModel
    @Environment(\.dismiss) private var dismiss
    private let onClose: () -> Void

    init(model: SettingsViewModel, onClose: @escaping () -> Void = {}) {
        self.model = model
        self.onClose = onClose
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("Settings")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.top, 16)
                .padding(.bottom, 8)

            ScrollView {
                VStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        appearanceSection

                        settingsDivider

                        categoriesSection

                        settingsDivider

                        intervalsSection

                        settingsDivider

                        badgesSection

                        settingsDivider

                        syncSection

                        settingsDivider

                        profilePhotosSection

                        settingsDivider

                        if !model.recentlyDeleted.isEmpty {
                            recentlyDeletedSection

                            settingsDivider
                        }

                        shortcutsSection
                    }
                    .background(cardBackground)
                    .padding(.horizontal, 24)
                    .padding(.top, 8)

                    VStack(spacing: 2) {
                        Text(AppInfo.name)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text("Version \(AppInfo.version) (Build \(AppInfo.build))")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary.opacity(0.8))
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("appVersion")
                    .padding(.top, 14)
                    .padding(.bottom, 8)
                }
            }

            Button {
                dismiss()
                onClose()
            } label: {
                Text("Close")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color.accentColor)
                    )
            }
            .buttonStyle(.plain)
            .keyboardShortcut(Self.closeKeyboardShortcut)
            .help("Close Settings")
            .accessibilityIdentifier("closeSettings")
            .padding(24)
        }
        .frame(width: 576, height: 630)
        .background(Color(nsColor: .windowBackgroundColor))
        .background(SubtleScrollerConfigurator())
        .alert("Settings", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") { model.errorMessage = nil }
                .help("Dismiss this settings message")
        } message: {
            Text(model.errorMessage ?? "")
        }
        .onAppear {
            model.settingsDidAppear()
            model.refreshSyncAvailability()
            model.reloadRecentlyDeleted()
        }
        .onDisappear {
            model.settingsDidDisappear()
        }
    }

    private var categoriesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(
                "Categories",
                subtitle: "Contacts can belong to more than one category"
            )

            FlowLayout(spacing: 8) {
                ForEach(model.styleNames.map(StyleReorderItem.init)) { item in
                    categoryChip(item.name)
                }
                .reorderable()

                addCategoryChip
            }
            .reorderContainer(for: StyleReorderItem.self) { difference in
                guard let sourceID = difference.sources.first else { return }
                let destinationID: String?
                switch difference.destination.position {
                case .before(let id):
                    destinationID = id
                case .end:
                    destinationID = nil
                }
                model.moveStyle(sourceID: sourceID, before: destinationID)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private func categoryChip(_ style: String) -> some View {
        if model.styleBeingEdited == style {
            HStack(spacing: 4) {
                TextField("Category name", text: $model.editedStyleName)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 72)
                    .onSubmit { commitRename(style) }
                    .accessibilityIdentifier("editStyleName")
                    .help("Enter a new name for \(style)")
                Button {
                    commitRename(style)
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                .accessibilityLabel("Save \(style)")
                .accessibilityIdentifier("saveStyleName")
                .help("Save the new category name")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color.primary.opacity(0.08)))
            .overlay(Capsule().stroke(Color.accentColor.opacity(0.6), lineWidth: 1))
            .frame(alignment: .leading)
        } else {
            HStack(spacing: 4) {
                Button {
                    model.styleBeingEdited = style
                    model.editedStyleName = style
                } label: {
                    Text(style)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Rename \(style)")
                .accessibilityIdentifier("renameStyle.\(style)")
                .accessibilityAction(named: "Move Up") {
                    model.moveStyleUp(named: style)
                }
                .accessibilityAction(named: "Move Down") {
                    model.moveStyleDown(named: style)
                }
                .help("Rename \(style)")

                Button(role: .destructive) {
                    model.deleteStyle(style)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Delete \(style)")
                .accessibilityIdentifier("deleteStyle.\(style)")
                .help("Delete \(style) from the category list")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color.primary.opacity(0.06)))
            .overlay(Capsule().stroke(Color.primary.opacity(0.12), lineWidth: 1))
            .frame(alignment: .leading)
        }
    }

    private var addCategoryChip: some View {
        HStack(spacing: 4) {
            TextField("Add…", text: $model.newStyleName)
                .textFieldStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 72)
                .onSubmit { model.addStyle() }
                .accessibilityIdentifier("newStyleName")
                .help("Enter a name for a new category")
            Button {
                model.addStyle()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 9, weight: .bold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(
                model.newStyleName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? Color.secondary.opacity(0.4)
                    : Color.accentColor
            )
            .disabled(model.newStyleName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("Add category")
            .accessibilityIdentifier("addStyle")
            .help("Add this category to the list")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
        .overlay(
            Capsule().stroke(
                Color.primary.opacity(0.28),
                style: StrokeStyle(lineWidth: 1, dash: [3])
            )
        )
        .frame(alignment: .leading)
    }

    private var intervalsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(
                "Follow-up intervals",
                subtitle: "Choose when contacts at each priority become overdue"
            )

            VStack(spacing: 0) {
                ForEach(Array(Priority.allCases.enumerated()), id: \.element) { index, priority in
                    intervalOption(priority)
                    if index < Priority.allCases.count - 1 {
                        Divider()
                            .overlay(Color.primary.opacity(0.06))
                            .padding(.leading, 38)
                    }
                }
            }
            .padding(4)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.primary.opacity(0.03))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                    )
            )
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Follow-up intervals")

            HStack {
                Button("Reset to Defaults") { model.resetPolicy() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("resetIntervals")
                    .help("Restore the default follow-up intervals")
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func intervalOption(_ priority: Priority) -> some View {
        let title: String
        let identifier: String
        let keyPath: WritableKeyPath<FollowUpPolicy, Int>
        switch priority {
        case .high:
            title = "High priority"
            identifier = "highInterval"
            keyPath = \.high
        case .medium:
            title = "Medium priority"
            identifier = "mediumInterval"
            keyPath = \.medium
        case .low:
            title = "Low priority"
            identifier = "lowInterval"
            keyPath = \.low
        }
        let days = model.policy[keyPath: keyPath]
        return HStack(spacing: 12) {
            Image(systemName: "clock")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(priorityTint(priority))
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                Text("Overdue after \(days) \(days == 1 ? "day" : "days") without contact")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Stepper(
                "",
                value: Binding(
                    get: { model.policy[keyPath: keyPath] },
                    set: { value in
                        var policy = model.policy
                        policy[keyPath: keyPath] = value
                        model.policy = policy
                    }
                ),
                in: 1...365
            )
            .labelsHidden()
            .controlSize(.small)
            .accessibilityIdentifier(identifier)
            .help("Set the \(title.lowercased()) follow-up interval")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var badgesSection: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Overdue badges")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                Text("Shows how many contacts are overdue for a follow-up.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Picker("Overdue badge", selection: $model.overdueBadgeMode) {
                ForEach(OverdueBadgeMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .accessibilityIdentifier("overdueBadgeMode")
            .help("Choose where overdue counts are shown")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var appearanceSection: some View {
        HStack(spacing: 12) {
            sectionTitle(
                "Appearance",
                subtitle: "Choose how Crewbase looks"
            )
            Spacer(minLength: 12)
            Picker("Appearance", selection: $model.appearance) {
                ForEach(AppAppearance.allCases) { appearance in
                    Text(appearance.title).tag(appearance)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 210)
            .accessibilityIdentifier("appearancePicker")
            .help("Choose the app appearance")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var profilePhotosSection: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Profile photos")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                Text("Re-fetch Instagram photos for every contact with a handle")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button {
                model.refreshAllPhotos()
            } label: {
                ZStack(alignment: .leading) {
                    if model.isRefreshingPhotos {
                        GeometryReader { proxy in
                            Rectangle()
                                .fill(Color.accentColor.opacity(0.22))
                                .frame(
                                    width: proxy.size.width * max(0.08, model.photoRefreshProgress)
                                )
                        }
                    }
                    Text(model.photoRefreshButtonTitle)
                        .font(.system(size: 11, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                }
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .fixedSize()
            .disabled(!model.canRefreshPhotos)
            .animation(.easeInOut(duration: 0.25), value: model.photoRefreshState)
            .accessibilityIdentifier("refreshAllPhotos")
            .help("Download fresh Instagram photos for every contact with a handle")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var recentlyDeletedSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle(
                "Recently Deleted",
                subtitle: "Restore contacts you deleted by mistake"
            )
            VStack(spacing: 4) {
                ForEach(model.recentlyDeleted) { item in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.name)
                                .font(.system(size: 12, weight: .medium))
                            Text("Deleted \(item.deletedAt.formatted(.dateTime.day().month(.abbreviated).year()))")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Button("Restore") {
                            model.restoreDeleted(item)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("restoreDeleted.\(item.id)")
                        .help("Restore \(item.name)")
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.primary.opacity(0.04))
                    )
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var shortcutsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle(
                "Keyboard Shortcuts",
                subtitle: "Handy shortcuts while working with contacts"
            )
            VStack(alignment: .leading, spacing: 6) {
                shortcutRow("New contact", keys: ["⌘", "N"])
                shortcutRow("Search contacts", keys: ["⌘", "F"])
                shortcutRow("Edit selected contact", keys: ["⌘", "E"])
                shortcutRow("Quick actions", keys: ["⌘", "K"])
                shortcutRow("Set priority High / Medium / Low", keys: ["1", "2", "3"])
            }
            .accessibilityIdentifier("keyboardShortcuts")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func shortcutRow(_ title: String, keys: [String]) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                    Text(key)
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color.primary.opacity(0.07))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                        )
                }
            }
        }
    }

    private var syncSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(
                "iCloud Drive",
                subtitle: "Keep contacts, categories and follow-up intervals in sync through iCloud Drive"
            )

            if model.syncAvailable {
                VStack(spacing: 0) {
                    HStack(spacing: 12) {
                        Text("Sync with iCloud Drive")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)
                        Spacer(minLength: 8)
                        Toggle("Sync with iCloud Drive", isOn: $model.syncEnabled)
                            .toggleStyle(.switch)
                            .labelsHidden()
                            .accessibilityIdentifier("iCloudSyncToggle")
                            .help("Keep contacts, categories and follow-up intervals in sync through iCloud Drive")
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)

                    Divider()
                        .overlay(Color.primary.opacity(0.06))
                        .padding(.leading, 12)

                    HStack(spacing: 12) {
                        Text(model.syncStatus.message)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("syncStatus")
                            .help("Shows the current iCloud sync status")
                        Spacer(minLength: 8)
                        Button("Sync Now") {
                            model.syncNow()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(!model.canSyncNow)
                        .accessibilityIdentifier("syncNow")
                        .help("Sync contacts and settings with iCloud Drive now")
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.03))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                        }
                )
            } else {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "icloud.slash")
                        .font(.system(size: 20))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("iCloud Drive is off on this Mac")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Crewbase syncs through iCloud Drive. To use it, turn on iCloud Drive in System Settings → your name → iCloud, then come back here.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.03))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                        }
                )
                .accessibilityIdentifier("syncUnavailableNotice")
                .help("iCloud Drive isn't turned on, so sync can't run")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
            }
    }

    private var settingsDivider: some View {
        Divider()
            .overlay(Color.primary.opacity(0.06))
            .padding(.leading, 16)
    }

    private func sectionTitle(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.primary)
            Text(subtitle)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    private func commitRename(_ oldName: String) {
        model.renameStyle(oldName, to: model.editedStyleName)
        model.styleBeingEdited = nil
    }
}
