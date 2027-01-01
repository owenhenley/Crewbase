import Foundation
import SwiftUI
import Testing
import ViewInspector
@testable import Crewbase

@Suite @MainActor struct ContactInspectorTests {
    @Test func emptyInspectorPromptsForASelection() throws {
        let context = try CrewbaseTestContext()
        let model = context.environment.makeContactListViewModel()
        let inspector = try ContactInspector(model: model, onEdit: {}).inspect()
        let texts = try inspector.findAll(ViewType.Text.self).map { try $0.string() }

        #expect(model.selection.isEmpty)
        #expect(texts.contains("Select a contact"))
    }

    @Test func quickActionsAndEditorButtonsUseBorderedStyleByDefault() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(name: "Crew")
        let model = context.environment.makeContactListViewModel()
        model.selection = [contact.id]
        let inspector = try ContactInspector(model: model, onEdit: {}).inspect()

        for identifier in [
            "quickAction.instagram",
            "quickAction.email",
            "quickAction.phone",
            "quickAction.faceTime",
            "editContact",
            "deleteContact",
        ] {
            let button = try inspector.find(viewWithAccessibilityIdentifier: identifier).button()
            #expect(try button.buttonStyle() is BorderedButtonStyle)
        }
    }

    @Test func solidButtonStyleAppliesAndPreservesDisabledActions() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(name: "No Contact Details")
        let model = context.environment.makeContactListViewModel()
        model.selection = [contact.id]
        let inspector = try ContactInspector(model: model, onEdit: {})
            .environment(\.usesSolidInspectorButtons, true)
            .inspect()

        for identifier in [
            "quickAction.instagram",
            "quickAction.email",
            "quickAction.phone",
            "quickAction.faceTime",
            "editContact",
            "deleteContact",
        ] {
            let button = try inspector.find(viewWithAccessibilityIdentifier: identifier).button()
            #expect(try button.buttonStyle() is SolidInspectorButtonStyle)
        }

        #expect(try inspector.find(viewWithAccessibilityIdentifier: "quickAction.email").button().isDisabled())
        #expect(try inspector.find(viewWithAccessibilityIdentifier: "quickAction.phone").button().isDisabled())
        #expect(try inspector.find(viewWithAccessibilityIdentifier: "quickAction.faceTime").button().isDisabled())
        #expect(try inspector.find(viewWithAccessibilityIdentifier: "quickAction.email").button().help().string() == "No email address")
    }

    @Test func allQuickActionsOpenTheirCanonicalURLs() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(
            name: "Fully Populated",
            handle: "@crew.handle",
            email: "crew@example.com",
            phone: "+44 (0)7700 123456"
        )
        let model = context.environment.makeContactListViewModel()
        model.selection = [contact.id]
        let inspector = ContactInspector(model: model, onEdit: {})

        try inspector.inspect().find(viewWithAccessibilityIdentifier: "quickAction.instagram").button().tap()
        try inspector.inspect().find(viewWithAccessibilityIdentifier: "quickAction.email").button().tap()
        try inspector.inspect().find(viewWithAccessibilityIdentifier: "quickAction.phone").button().tap()
        try inspector.inspect().find(viewWithAccessibilityIdentifier: "quickAction.faceTime").button().tap()

        #expect(context.opener.openedURLs.map(\.absoluteString) == [
            "https://www.instagram.com/crew.handle",
            "mailto:crew@example.com",
            "tel:+4407700123456",
            "facetime://+4407700123456",
        ])
    }

    @Test func allQuickActionsAreDisabledWhenContactFieldsAreMissing() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(name: "No Contact Details")
        let model = context.environment.makeContactListViewModel()
        model.selection = [contact.id]
        let inspector = try ContactInspector(model: model, onEdit: {}).inspect()

        for identifier in [
            "quickAction.instagram",
            "quickAction.email",
            "quickAction.phone",
            "quickAction.faceTime",
        ] {
            #expect(try inspector.find(viewWithAccessibilityIdentifier: identifier).button().isDisabled())
        }
    }

    @Test func deleteConfirmationActionRemovesTheContact() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(name: "Delete Me")
        let model = context.environment.makeContactListViewModel()
        model.selection = [contact.id]
        let inspector = ContactInspector(model: model, onEdit: {})
        try inspector.inspect().find(viewWithAccessibilityIdentifier: "deleteContact").button().tap()

        let alert = try inspector.inspect().find(ViewType.Alert.self)
        #expect(try alert.title().string() == "Delete Delete Me?")
        let deleteButton = try alert.actions().button(0)
        #expect(try deleteButton.labelView().text().string() == "Delete Contact")
        try deleteButton.tap()
        #expect(try context.environment.contacts.fetchAll().isEmpty)
        #expect(model.selectedContact == nil)
    }

    @Test func cancellingDeleteConfirmationKeepsTheContact() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(name: "Keep Me")
        let model = context.environment.makeContactListViewModel()
        model.selection = [contact.id]
        let inspector = ContactInspector(model: model, onEdit: {})
        try inspector.inspect().find(viewWithAccessibilityIdentifier: "deleteContact").button().tap()

        let alert = try inspector.inspect().find(ViewType.Alert.self)
        let cancelButton = try alert.actions().button(1)
        #expect(try cancelButton.labelView().text().string() == "Cancel")
        try cancelButton.tap()
        #expect(try context.environment.contacts.fetchAll().map(\.name) == ["Keep Me"])
        #expect(model.selectedContact?.name == "Keep Me")
    }

    @Test func contactedTodayActionPersistsAndUpdatesTheOverdueBadge() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(name: "Mark Today", priority: .high)
        let model = context.environment.makeContactListViewModel()
        model.selection = [contact.id]

        try ContactInspector(model: model, onEdit: {})
            .inspect()
            .find(viewWithAccessibilityIdentifier: "markContacted")
            .button()
            .tap()
        #expect(model.selectedContact?.lastContacted == context.dateProvider.now())
        #expect(model.overdueCount == 0)
        #expect(context.badge.counts.last == 0)
    }

    @Test func inspectorPriorityMenuPersistsTheSelectedPriorityAndRefreshesStatus() throws {
        let context = try CrewbaseTestContext()
        let lastContacted = context.calendar.date(
            byAdding: .day,
            value: -60,
            to: context.dateProvider.now()
        )
        let contact = try context.insert(name: "Priority Contact", priority: .high, lastContacted: lastContacted)
        let model = context.environment.makeContactListViewModel()
        model.selection = [contact.id]
        let inspector = try ContactInspector(model: model, onEdit: {}).inspect()
        let menu = try inspector.find(viewWithAccessibilityIdentifier: "inspectorPriorityMenu").menu()
        let low = try menu.find(ViewType.Button.self) { button in
            try button.labelView().findAll(ViewType.Text.self).contains { try $0.string() == "Low" }
        }

        #expect(try inspector.find(viewWithAccessibilityIdentifier: "inspectorPriorityMenu").help().string() == "Change contact priority")
        #expect(model.status(for: try #require(model.selectedContact)) == .overdue(days: 30))
        try low.tap()

        #expect(model.selectedContact?.priority == .low)
        #expect(model.status(for: try #require(model.selectedContact)) == .dueIn(days: 30))
        #expect(try context.environment.contacts.fetchAll().first?.priority == .low)
        #expect(context.badge.counts.last == 0)
    }

    @Test func contactCardShowsValuesAndNotSetPlaceholders() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(
            name: "Contact Card",
            handle: "crew.handle",
            email: "crew@example.com",
            styles: ["Outdoor", "Bike"]
        )
        let model = context.environment.makeContactListViewModel()
        model.selection = [contact.id]
        let inspector = try ContactInspector(model: model, onEdit: {}).inspect()
        let textValues = try inspector.findAll(ViewType.Text.self).map { try $0.string() }

        #expect(textValues.contains("crew@example.com"))
        #expect(textValues.contains("@crew.handle"))
        #expect(textValues.contains("Not set"))
        #expect(textValues.contains("Outdoor"))
        #expect(textValues.contains("Bike"))
        #expect(try inspector.find(viewWithAccessibilityIdentifier: "quickAction.email").button().help().string() == "Email Contact Card")
        #expect(try inspector.find(viewWithAccessibilityIdentifier: "quickAction.phone").button().help().string() == "No phone number")
        #expect(try inspector.find(viewWithAccessibilityIdentifier: "markContacted").button().help().string() == "Mark this contact as contacted today")
        #expect(try inspector.find(viewWithAccessibilityIdentifier: "editContact").button().help().string() == "Edit contact details")
        #expect(try inspector.find(viewWithAccessibilityIdentifier: "deleteContact").button().help().string() == "Delete this contact")
    }
}
