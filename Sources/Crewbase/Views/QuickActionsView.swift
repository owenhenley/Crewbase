import SwiftUI

struct QuickActionsView: View {
    @Bindable var model: ContactListViewModel
    let onEdit: () -> Void
    let onNewContact: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Quick Actions")
                        .font(.headline)
                    if let contact = model.selectedContact {
                        Text(contact.name)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
            }
            .padding(.bottom, 10)

            Divider()

            if let contact = model.selectedContact {
                VStack(spacing: 4) {
                    actionRow("Mark Contacted Today", symbol: "checkmark.circle", identifier: "quickAction.markContacted") {
                        model.markContacted(contact)
                        onClose()
                    }
                    actionRow("Edit Contact", symbol: "pencil", identifier: "quickAction.edit") {
                        onEdit()
                    }

                    HStack(spacing: 6) {
                        priorityButton(.high, shortcut: "1")
                        priorityButton(.medium, shortcut: "2")
                        priorityButton(.low, shortcut: "3")
                    }

                    Divider().padding(.vertical, 4)

                    actionRow("Open Instagram", symbol: "camera", identifier: "quickAction.instagram", enabled: hasInstagram(contact)) {
                        model.open(.instagram, for: contact)
                        onClose()
                    }
                    actionRow("Email", symbol: "envelope", identifier: "quickAction.email", enabled: contact.email != nil) {
                        model.open(.email, for: contact)
                        onClose()
                    }
                    actionRow("Call", symbol: "phone", identifier: "quickAction.phone", enabled: contact.phone != nil) {
                        model.open(.phone, for: contact)
                        onClose()
                    }
                    actionRow("FaceTime", symbol: "video", identifier: "quickAction.faceTime", enabled: contact.phone != nil) {
                        model.open(.faceTime, for: contact)
                        onClose()
                    }
                }
                Divider().padding(.vertical, 4)
            } else {
                Text("Select a contact to use contact actions.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
                Divider().padding(.vertical, 4)
            }

            VStack(spacing: 4) {
                actionRow("New Contact", symbol: "plus", identifier: "quickAction.newContact") {
                    onNewContact()
                }
                actionRow("Search Contacts", symbol: "magnifyingglass", identifier: "quickAction.search") {
                    onClose()
                    model.requestFocusSearch()
                }
                actionRow("Settings…", symbol: "gearshape", identifier: "quickAction.settings") {
                    onClose()
                    model.isShowingSettings = true
                }
            }

            Button("Close") {
                onClose()
            }
            .keyboardShortcut(.cancelAction)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.top, 10)
            .accessibilityIdentifier("closeQuickActions")
        }
        .padding(16)
        .frame(width: 360)
    }

    private func hasInstagram(_ contact: Contact) -> Bool {
        InstagramHandle(contact.instagramHandle) != nil
    }

    private func actionRow(
        _ title: String,
        symbol: String,
        identifier: String,
        enabled: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .frame(width: 18)
                Text(title)
                Spacer(minLength: 4)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .disabled(!enabled)
        .accessibilityIdentifier(identifier)
        .help(title)
    }

    private func priorityButton(_ priority: Priority, shortcut: String) -> some View {
        Button {
            guard let id = model.selectedContact?.id else { return }
            model.setPriority(priority, for: id)
            onClose()
        } label: {
            Text("\(priority.rawValue) (\(shortcut))")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("quickAction.priority.\(priority.rawValue)")
        .help("Set priority to \(priority.rawValue)")
    }
}
