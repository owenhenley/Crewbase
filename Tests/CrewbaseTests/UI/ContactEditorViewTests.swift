import Foundation
import Testing
import ViewInspector
@testable import Crewbase

@Suite @MainActor struct ContactEditorViewTests {
    @Test func saveIsDisabledUntilNameAndEmailAreValid() throws {
        let context = try CrewbaseTestContext()
        let viewModel = ContactEditorViewModel(dateProvider: context.dateProvider)
        var savedDraft: ContactDraft?
        var cancelled = false
        let view = ContactEditorView(
            viewModel: viewModel,
            styles: context.environment.styleCatalog.names,
            onSave: { savedDraft = $0 },
            onCancel: { cancelled = true }
        )

        let empty = try view.inspect()
        #expect(try empty.find(viewWithAccessibilityIdentifier: "saveContact").button().isDisabled())
        #expect(try empty.find(viewWithAccessibilityIdentifier: "contactName").textField().help().string() == "Enter the contact's name")
        #expect(try empty.find(viewWithAccessibilityIdentifier: "saveContact").button().help().string() == "Save this contact")
        #expect(try empty.find(viewWithAccessibilityIdentifier: "cancelContact").button().help().string() == "Discard changes and close")
        try empty.find(viewWithAccessibilityIdentifier: "contactName").textField().setInput("Crew Member")
        try empty.find(viewWithAccessibilityIdentifier: "contactEmail").textField().setInput("not an email")
        #expect(try view.inspect().find(viewWithAccessibilityIdentifier: "saveContact").button().isDisabled())

        try view.inspect().find(viewWithAccessibilityIdentifier: "contactEmail").textField().setInput("crew@example.com")
        let valid = try view.inspect()
        #expect(viewModel.canSave)
        #expect(try !valid.find(viewWithAccessibilityIdentifier: "saveContact").button().isDisabled())
        try valid.find(viewWithAccessibilityIdentifier: "saveContact").button().tap()
        #expect(savedDraft == ContactDraft(name: "Crew Member", email: "crew@example.com"))
        try view.inspect().find(viewWithAccessibilityIdentifier: "cancelContact").button().tap()
        #expect(cancelled)
    }

    @Test func instagramURLAutofillsAnEmptyName() async throws {
        let context = try CrewbaseTestContext()
        let fetcher = RecordingProfilePhotoFetcher()
        fetcher.profileNames = ["crew.member": "Crew Member"]
        let viewModel = ContactEditorViewModel(
            dateProvider: context.dateProvider,
            profileNameFetcher: fetcher
        )
        let view = ContactEditorView(viewModel: viewModel, styles: [], onSave: { _ in }, onCancel: {})

        try view.inspect()
            .find(viewWithAccessibilityIdentifier: "contactInstagram")
            .textField()
            .setInput("https://www.instagram.com/crew.member/")
        for _ in 0..<100 where viewModel.draft.name != "Crew Member" {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(viewModel.draft.name == "Crew Member")
        #expect(fetcher.requestedNameHandles == ["crew.member"])
    }

    @Test func instagramLookupDoesNotOverwriteAnExistingName() async throws {
        let context = try CrewbaseTestContext()
        let fetcher = RecordingProfilePhotoFetcher()
        fetcher.profileNames = ["crew.member": "Crew Member"]
        let viewModel = ContactEditorViewModel(
            draft: ContactDraft(name: "Manual Name"),
            dateProvider: context.dateProvider,
            profileNameFetcher: fetcher
        )
        let view = ContactEditorView(viewModel: viewModel, styles: [], onSave: { _ in }, onCancel: {})

        try view.inspect()
            .find(viewWithAccessibilityIdentifier: "contactInstagram")
            .textField()
            .setInput("@crew.member")
        try await Task.sleep(for: .milliseconds(400))

        #expect(viewModel.draft.name == "Manual Name")
        #expect(fetcher.requestedNameHandles.isEmpty)
    }

    @Test func instagramLookupFailureShowsAnInlineMessage() async throws {
        let context = try CrewbaseTestContext()
        let fetcher = RecordingProfilePhotoFetcher()
        fetcher.failingNameHandles = ["broken.handle"]
        let viewModel = ContactEditorViewModel(
            dateProvider: context.dateProvider,
            profileNameFetcher: fetcher
        )
        let view = ContactEditorView(viewModel: viewModel, styles: [], onSave: { _ in }, onCancel: {})

        try view.inspect()
            .find(viewWithAccessibilityIdentifier: "contactInstagram")
            .textField()
            .setInput("@broken.handle")
        for _ in 0..<100 where viewModel.instagramLookupMessage == nil {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(viewModel.draft.name.isEmpty)
        #expect(viewModel.instagramLookupMessage == "No internet connection. Enter the name manually.")
        #expect(try view.inspect()
            .find(viewWithAccessibilityIdentifier: "instagramLookupError")
            .text()
            .string() == "No internet connection. Enter the name manually.")

        try view.inspect()
            .find(viewWithAccessibilityIdentifier: "contactName")
            .textField()
            .setInput("Manual Name")
        #expect(viewModel.instagramLookupMessage == nil)
    }

    @Test func instagramLookupWithNoNameShowsAMessage() async throws {
        let context = try CrewbaseTestContext()
        let fetcher = RecordingProfilePhotoFetcher()
        let viewModel = ContactEditorViewModel(
            dateProvider: context.dateProvider,
            profileNameFetcher: fetcher
        )
        let view = ContactEditorView(viewModel: viewModel, styles: [], onSave: { _ in }, onCancel: {})

        try view.inspect()
            .find(viewWithAccessibilityIdentifier: "contactInstagram")
            .textField()
            .setInput("@no.name")
        for _ in 0..<100 where viewModel.instagramLookupMessage == nil {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(viewModel.instagramLookupMessage == "No Instagram name found. Enter it manually.")
        #expect(viewModel.draft.name.isEmpty)
    }

    @Test func instagramLookupFailureMessagesMapCommonErrors() {
        #expect(ContactEditorViewModel.instagramLookupFailureMessage(for: URLError(.timedOut)) ==
            "Instagram timed out. Enter the name manually.")
        #expect(ContactEditorViewModel.instagramLookupFailureMessage(for: ProfilePhotoFetchError.invalidResponse) ==
            "Instagram profile not found. Enter the name manually.")
        #expect(ContactEditorViewModel.instagramLookupFailureMessage(for: ProfilePhotoFetchError.imageNotFound) ==
            "Instagram profile not found. Enter the name manually.")
        #expect(ContactEditorViewModel.instagramLookupFailureMessage(for: ProfilePhotoFetchError.invalidImage) ==
            "Couldn't read Instagram profile data. Enter the name manually.")
        #expect(ContactEditorViewModel.instagramLookupFailureMessage(for: TestRepositoryError.injected) ==
            "Couldn't fetch Instagram profile. Enter the name manually.")
    }

    @Test func contactedToggleSetsTheInjectedDateAndCanBeCleared() throws {
        let context = try CrewbaseTestContext()
        let viewModel = ContactEditorViewModel(
            draft: ContactDraft(name: "Crew"),
            dateProvider: context.dateProvider
        )
        let view = ContactEditorView(viewModel: viewModel, styles: [], onSave: { _ in }, onCancel: {})

        try view.inspect().find(viewWithAccessibilityIdentifier: "hasContactedBefore").toggle().tap()
        #expect(viewModel.draft.lastContacted == context.dateProvider.now())
        let previousDate = testDate(2026, 12, 21)
        try view.inspect().find(viewWithAccessibilityIdentifier: "lastContactedDate").datePicker().select(date: previousDate)
        #expect(viewModel.draft.lastContacted == previousDate)
        try view.inspect().find(viewWithAccessibilityIdentifier: "hasContactedBefore").toggle().tap()
        #expect(viewModel.draft.lastContacted == nil)
    }

    @Test func togglingACategoryOffRemovesItFromTheDraft() throws {
        let context = try CrewbaseTestContext()
        let viewModel = ContactEditorViewModel(
            draft: ContactDraft(name: "Crew", styles: ["Outdoor", "Bike"]),
            dateProvider: context.dateProvider
        )
        let view = ContactEditorView(viewModel: viewModel, styles: ["Outdoor", "Bike"], onSave: { _ in }, onCancel: {})

        try view.inspect().find(viewWithAccessibilityIdentifier: "contactStyle.Outdoor").toggle().tap()
        #expect(viewModel.draft.styles == ["Bike"])
        try view.inspect().find(viewWithAccessibilityIdentifier: "contactStyle.Bike").toggle().tap()
        #expect(viewModel.draft.styles.isEmpty)
    }
}
