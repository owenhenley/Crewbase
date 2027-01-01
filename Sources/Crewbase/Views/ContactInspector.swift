import AppKit
import SwiftUI

extension EnvironmentValues {
    @Entry var usesSolidInspectorButtons = false
}

private struct InspectorButtonStyleModifier: ViewModifier {
    @Environment(\.usesSolidInspectorButtons) private var usesSolidInspectorButtons

    @ViewBuilder
    func body(content: Content) -> some View {
        if usesSolidInspectorButtons {
            content.buttonStyle(SolidInspectorButtonStyle())
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

struct SolidInspectorButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color(nsColor: .labelColor))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .controlColor))
                    .overlay {
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(Color(nsColor: .separatorColor))
                    }
            }
            .foregroundStyle(.primary)
            .opacity(isEnabled ? 1 : 0.5)
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

struct PastelProminentButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    private var background: Color {
        colorScheme == .dark
            ? Color(red: 0.18, green: 0.28, blue: 0.43)
            : Color(red: 0.60, green: 0.76, blue: 1.0)
    }

    private var foreground: Color {
        colorScheme == .dark
            ? Color(red: 0.80, green: 0.88, blue: 1.0)
            : Color(red: 0.10, green: 0.30, blue: 0.58)
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(foreground)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(
                background,
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .opacity(isEnabled ? 1 : 0.5)
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

struct ContactInspector: View {
    @Bindable var model: ContactListViewModel
    let onEdit: () -> Void

    var body: some View {
        Group {
            if let contact = model.selectedContact {
                detail(contact)
            } else {
                ContentUnavailableView("Select a contact", systemImage: "person.crop.circle")
            }
        }
        .foregroundStyle(Color(nsColor: .labelColor))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .alert(
            "Delete \(model.selectedContact?.name ?? "contact")?",
            isPresented: $model.isDeleteConfirmationPresented
        ) {
            Button("Delete Contact", role: .destructive) { model.deleteSelected() }
                .accessibilityIdentifier("confirmDeleteContact")
                .help("Permanently delete this contact")
            Button("Cancel", role: .cancel) {}
                .help("Keep this contact")
        } message: {
            Text("This contact will be permanently removed.")
        }
    }

    private func detail(_ contact: Contact) -> some View {
        let status = model.status(for: contact)
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 12) {
                    ContactAvatarView(name: contact.name, imageData: contact.profilePhotoData, size: 44)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(contact.name)
                            .font(.title2.weight(.semibold))
                            .accessibilityIdentifier("inspectorName")
                        HStack(spacing: 8) {
                            PriorityMenu(
                                model: model,
                                contactID: contact.id,
                                priority: contact.priority,
                                identifier: "inspectorPriorityMenu"
                            )
                            ContactStatusCell(
                                status: status,
                                identifier: "inspectorStatusHeader",
                                tint: status.isOverdue ? .red : Color(nsColor: .secondaryLabelColor),
                                onDoubleClick: {
                                    model.markContacted(contact)
                                }
                            )
                        }
                    }
                    Spacer(minLength: 8)
                    HStack(spacing: 8) {
                        Button(action: onEdit) {
                            Text("\(Image(systemName: "pencil")) Edit")
                        }
                        .modifier(InspectorButtonStyleModifier())
                        .accessibilityIdentifier("editContact")
                        .help("Edit contact details")
                        Button(role: .destructive) {
                            model.isDeleteConfirmationPresented = true
                        } label: {
                            Text("\(Image(systemName: "trash")) Delete")
                        }
                        .modifier(InspectorButtonStyleModifier())
                        .accessibilityIdentifier("deleteContact")
                        .help("Delete this contact")
                    }
                }

                HStack(alignment: .top, spacing: 12) {
                    card("Contact") {
                        VStack(spacing: 8) {
                            contactRow(
                                "Instagram",
                                value: contact.instagramHandle.map { "@\($0)" },
                                actions: [.instagram],
                                contact: contact
                            )
                            contactRow("Email", value: contact.email, actions: [.email], contact: contact)
                            contactRow("Phone", value: contact.phone, actions: [.phone, .faceTime], contact: contact)
                        }
                    }

                    card("Follow-up") {
                        VStack(alignment: .leading, spacing: 8) {
                            if let date = contact.lastContacted {
                                Text(date, format: .dateTime.day().month(.wide).year())
                            } else {
                                Text("Never contacted")
                                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                            }
                            ContactStatusCell(
                                status: status,
                                identifier: "inspectorStatusFollowUp",
                                tint: status.isOverdue ? .red : Color(nsColor: .secondaryLabelColor),
                                onDoubleClick: {
                                    model.markContacted(contact)
                                }
                            )
                            Button {
                                model.markContacted(contact)
                            } label: {
                                Text("\(Image(systemName: "checkmark.circle")) Contacted Today")
                            }
                            .buttonStyle(PastelProminentButtonStyle())
                            .fixedSize(horizontal: true, vertical: false)
                            .accessibilityIdentifier("markContacted")
                            .help("Mark this contact as contacted today")
                        }
                    }

                    card("Categories") {
                        if contact.styles.isEmpty {
                            Text("No categories")
                                .foregroundStyle(.secondary)
                        } else {
                            CategoryChipsCell(categories: contact.styles)
                                .frame(height: 24)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    private func card<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            Color(nsColor: .controlBackgroundColor),
            in: RoundedRectangle(cornerRadius: 10)
        )
    }

    private func contactRow(
        _ title: String,
        value: String?,
        actions: [ContactAction],
        contact: Contact
    ) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Text(value ?? "Not set")
                    .font(.subheadline)
                    .foregroundStyle(Color(nsColor: value == nil ? .secondaryLabelColor : .labelColor))
            }
            Spacer(minLength: 4)
            HStack(spacing: 4) {
                ForEach(actions, id: \.self) { action in
                    actionButton(action, contact: contact)
                }
            }
        }
    }

    private func actionButton(_ action: ContactAction, contact: Contact) -> some View {
        let builder = ContactActionURLBuilder()
        let url = builder.url(
            for: action,
            handle: contact.instagramHandle,
            email: contact.email,
            phone: contact.phone
        )
        let title: String
        let symbol: String
        switch action {
        case .instagram: title = "Instagram"; symbol = "camera"
        case .email: title = "Email"; symbol = "envelope"
        case .phone: title = "Call"; symbol = "phone"
        case .faceTime: title = "FaceTime"; symbol = "video"
        }
        return Button {
            model.open(action, for: contact)
        } label: {
            Image(systemName: symbol)
                .frame(minWidth: 28, minHeight: 28)
        }
        .modifier(InspectorButtonStyleModifier())
        .disabled(url == nil)
        .accessibilityLabel(title)
        .accessibilityIdentifier("quickAction.\(action)")
        .help(actionHelp(action, contact: contact, isAvailable: url != nil))
    }

    private func actionHelp(_ action: ContactAction, contact: Contact, isAvailable: Bool) -> String {
        guard isAvailable else {
            return switch action {
            case .instagram: "No Instagram handle"
            case .email: "No email address"
            case .phone, .faceTime: "No phone number"
            }
        }
        return switch action {
        case .instagram: "Open Instagram profile"
        case .email: "Email \(contact.name)"
        case .phone: "Call \(contact.name)"
        case .faceTime: "Start a FaceTime call with \(contact.name)"
        }
    }
}
