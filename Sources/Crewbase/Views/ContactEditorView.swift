import SwiftUI

struct ContactEditorView: View {
    @Bindable var viewModel: ContactEditorViewModel
    let styles: [String]
    let onSave: (ContactDraft) -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Contact") {
                    TextField("Name", text: Binding(
                        get: { viewModel.draft.name },
                        set: { viewModel.updateName($0) }
                    ))
                        .accessibilityIdentifier("contactName")
                        .help("Enter the contact's name")
                    TextField("Instagram handle or URL", text: Binding(
                        get: { viewModel.draft.instagramHandle },
                        set: { viewModel.updateInstagramHandle($0) }
                    ))
                        .accessibilityIdentifier("contactInstagram")
                        .help("Enter an Instagram handle or profile URL")
                    if let lookupMessage = viewModel.instagramLookupMessage {
                        Text(lookupMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("instagramLookupError")
                    }
                    TextField("Email", text: $viewModel.draft.email)
                        .textContentType(.emailAddress)
                        .accessibilityIdentifier("contactEmail")
                        .help("Enter an email address")
                    TextField("Phone", text: $viewModel.draft.phone)
                        .textContentType(.telephoneNumber)
                        .accessibilityIdentifier("contactPhone")
                        .help("Enter a phone number")
                    Picker("Priority", selection: $viewModel.draft.priority) {
                        ForEach(Priority.allCases) { priority in
                            Text(priority.rawValue).tag(priority)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("contactPriority")
                    .help("Choose the follow-up priority")
                }

                Section("Categories") {
                    let selectedStyles = styles.filter { viewModel.draft.styles.contains($0) }
                    if !selectedStyles.isEmpty {
                        HStack(spacing: 4) {
                            ForEach(selectedStyles, id: \.self) { style in
                                PillView(
                                    text: style,
                                    tint: .secondary,
                                    foreground: .primary,
                                    backgroundOpacity: 0.12
                                )
                            }
                        }
                        .accessibilityIdentifier("selectedContactStyles")
                    }
                    ForEach(styles, id: \.self) { style in
                        Toggle(style, isOn: Binding(
                            get: { viewModel.draft.styles.contains(style) },
                            set: { isSelected in
                                var selected = Set(viewModel.draft.styles)
                                if isSelected {
                                    selected.insert(style)
                                } else {
                                    selected.remove(style)
                                }
                                viewModel.draft.styles = styles.filter { selected.contains($0) }
                            }
                        ))
                        .toggleStyle(.checkbox)
                        .accessibilityIdentifier("contactStyle.\(style)")
                        .help("\(viewModel.draft.styles.contains(style) ? "Remove" : "Add") the \(style) category")
                    }
                }

                Section("Follow-up") {
                    Toggle("Contacted before", isOn: Binding(
                        get: { viewModel.draft.lastContacted != nil },
                        set: { isSet in
                            viewModel.draft.lastContacted = isSet ? viewModel.now : nil
                        }
                    ))
                    .accessibilityIdentifier("hasContactedBefore")
                    .help("Record whether this contact has been contacted before")
                    if let date = viewModel.draft.lastContacted {
                        DatePicker(
                            "Last contacted",
                            selection: Binding(
                                get: { viewModel.draft.lastContacted ?? date },
                                set: { viewModel.draft.lastContacted = $0 }
                            ),
                            in: ...viewModel.now,
                            displayedComponents: .date
                        )
                        .accessibilityIdentifier("lastContactedDate")
                        .help("Choose the most recent contact date")
                    }
                }

                if let validationError = viewModel.validationError {
                    Text(validationError.localizedDescription)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("contactValidationError")
                }
            }
            .formStyle(.grouped)
            .navigationTitle(viewModel.draft.name.isEmpty ? "New Contact" : "Edit Contact")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                        .accessibilityIdentifier("cancelContact")
                        .help("Discard changes and close")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onSave(viewModel.draft) }
                        .disabled(!viewModel.canSave)
                        .accessibilityIdentifier("saveContact")
                        .help("Save this contact")
                }
            }
        }
    }
}
