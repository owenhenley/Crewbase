import Foundation
import SwiftUI
import Testing
import ViewInspector
@testable import Crewbase

@Suite @MainActor struct EditorSheetTests {
    @Test func addFlowPresentsAndPersistsAContactThenDismissesTheSheet() throws {
        let context = try CrewbaseTestContext()
        let model = context.environment.makeContactListViewModel()
        var presentedEditor: EditorSession?
        let editorBinding = Binding<EditorSession?>(
            get: { presentedEditor },
            set: { presentedEditor = $0 }
        )
        let view = ContentView(model: model, editorOverride: editorBinding)

        try view.inspect().find(viewWithAccessibilityIdentifier: "addContact").button().tap()
        var sheet = try view.inspect().group().sheet()
        #expect(try sheet.find(viewWithAccessibilityIdentifier: "contactName").textField().input().isEmpty)

        try sheet.find(viewWithAccessibilityIdentifier: "contactName").textField().setInput("Added from sheet")
        try sheet.find(viewWithAccessibilityIdentifier: "contactEmail").textField().setInput("add@example.com")
        model.query.searchText = "force a view update"
        sheet = try view.inspect().group().sheet()
        #expect(try sheet.find(viewWithAccessibilityIdentifier: "contactName").textField().input() == "Added from sheet")
        try sheet.find(viewWithAccessibilityIdentifier: "saveContact").button().tap()

        #expect(try context.environment.contacts.fetchAll().map(\.name) == ["Added from sheet"])
        #expect((try? view.inspect().group().sheet()) == nil)
    }

    @Test func styleTogglesSaveMultipleStylesInCatalogOrder() throws {
        let context = try CrewbaseTestContext()
        let settings = context.environment.makeSettingsViewModel()
        settings.newStyleName = "Documentary"
        settings.addStyle()
        let model = context.environment.makeContactListViewModel()
        var presentedEditor: EditorSession?
        let editorBinding = Binding<EditorSession?>(
            get: { presentedEditor },
            set: { presentedEditor = $0 }
        )
        let view = ContentView(model: model, editorOverride: editorBinding)

        try view.inspect().find(viewWithAccessibilityIdentifier: "addContact").button().tap()
        var sheet = try view.inspect().group().sheet()
        try sheet.find(viewWithAccessibilityIdentifier: "contactStyle.Documentary").toggle().tap()
        sheet = try view.inspect().group().sheet()
        try sheet.find(viewWithAccessibilityIdentifier: "contactStyle.Outdoor").toggle().tap()
        sheet = try view.inspect().group().sheet()
        try sheet.find(viewWithAccessibilityIdentifier: "contactName").textField().setInput("Documentary Contact")
        #expect(try sheet.find(viewWithAccessibilityIdentifier: "selectedContactStyles").findAll(ViewType.Text.self).map { try $0.string() } == ["Outdoor", "Documentary"])
        try sheet.find(viewWithAccessibilityIdentifier: "saveContact").button().tap()

        #expect(model.selectedContact?.styles == ["Outdoor", "Documentary"])
    }

    @Test func newContactCommandPresentsAnEmptyEditor() throws {
        let context = try CrewbaseTestContext()
        let model = context.environment.makeContactListViewModel()
        var presentedEditor: EditorSession?
        let editorBinding = Binding<EditorSession?>(
            get: { presentedEditor },
            set: { presentedEditor = $0 }
        )
        let view = ContentView(model: model, editorOverride: editorBinding)
        let oldValue = model.newContactRequestID

        model.requestNewContact()
        try view.inspect().group().callOnChange(
            oldValue: oldValue,
            newValue: model.newContactRequestID
        )

        let sheet = try view.inspect().group().sheet()
        #expect(try sheet.find(viewWithAccessibilityIdentifier: "contactName").textField().input().isEmpty)
    }

    @Test func editFlowPresentsTheSelectedDraftAndSavesChanges() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(
            name: "Existing Contact",
            handle: "existing.handle",
            email: "old@example.com",
            styles: ["Outdoor", "Bike"],
            priority: .high
        )
        let model = context.environment.makeContactListViewModel()
        model.selection = [contact.id]
        var presentedEditor: EditorSession?
        let editorBinding = Binding<EditorSession?>(
            get: { presentedEditor },
            set: { presentedEditor = $0 }
        )
        let view = ContentView(model: model, editorOverride: editorBinding)

        try view.inspectorContent.inspect().find(viewWithAccessibilityIdentifier: "editContact").button().tap()
        var sheet = try view.inspect().group().sheet()
        #expect(try sheet.find(viewWithAccessibilityIdentifier: "contactName").textField().input() == "Existing Contact")
        #expect(try sheet.find(viewWithAccessibilityIdentifier: "contactInstagram").textField().input() == "existing.handle")

        try sheet.find(viewWithAccessibilityIdentifier: "contactName").textField().setInput("Updated from sheet")
        model.query.searchText = "force another view update"
        sheet = try view.inspect().group().sheet()
        #expect(try sheet.find(viewWithAccessibilityIdentifier: "contactName").textField().input() == "Updated from sheet")
        try sheet.find(viewWithAccessibilityIdentifier: "saveContact").button().tap()

        #expect(try context.environment.contacts.fetchAll().first?.name == "Updated from sheet")
        #expect(model.selectedContact?.email == "old@example.com")
        #expect((try? view.inspect().group().sheet()) == nil)
    }
}
