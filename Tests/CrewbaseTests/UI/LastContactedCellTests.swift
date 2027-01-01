import Foundation
import SwiftUI
import Testing
import ViewInspector
@testable import Crewbase

@MainActor extension InspectablePopover: PopupPresenter {
    public var onDismiss: (() -> Void)? { nil }
}

@Suite @MainActor struct LastContactedCellTests {
    @Test func clickingADateOpensTheCalendarAndUpdatesTheContact() async throws {
        let context = try CrewbaseTestContext()
        let date = testDate(2026, 12, 12)
        let contact = try context.insert(name: "Dated Contact", lastContacted: date)
        let model = context.environment.makeContactListViewModel()
        let identifier = "lastContacted.\(contact.id)"
        var isPresented = false
        let binding = Binding(get: { isPresented }, set: { isPresented = $0 })
        let cell = LastContactedCell(
            model: model,
            contactID: contact.id,
            date: date,
            identifier: identifier,
            isPickerPresentedOverride: binding
        )
        let button = try cell.inspect().find(viewWithAccessibilityIdentifier: identifier).button()
        #expect(try button.help().string() == "Change the last contacted date")

        try button.tap()
        await waitUntil { isPresented }

        #expect(isPresented)
        let popover = try cell.inspect().button().popover()
        let picker = try popover.find(viewWithAccessibilityIdentifier: "lastContactedDatePicker")
        #expect(try picker.help().string() == "Choose the most recent contact date")
        #expect(try popover.find(text: "Date").string() == "Date")
        #expect(try popover.find(text: "SUN").string() == "SUN")
        #expect(try popover.find(text: "SAT").string() == "SAT")
        #expect(try popover
            .find(viewWithAccessibilityIdentifier: "previousMonth")
            .button()
            .help()
            .string() == "Show previous month")
        #expect(try popover
            .find(viewWithAccessibilityIdentifier: "nextMonth")
            .button()
            .help()
            .string() == "Show next month")

        let newDate = testDate(2026, 12, 1)
        try popover
            .find(viewWithAccessibilityIdentifier: "lastContactedDay.2026-12-01")
            .button()
            .tap()

        #expect(model.rows.first?.lastContacted == newDate)
        #expect(try context.environment.contacts.fetchAll().first?.lastContacted == newDate)
        #expect(!isPresented)
    }

    @Test func neverContactedCellShowsNeverAndCanSetADate() async throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(name: "Never Contacted")
        let model = context.environment.makeContactListViewModel()
        let identifier = "lastContacted.\(contact.id)"
        var isPresented = false
        let binding = Binding(get: { isPresented }, set: { isPresented = $0 })
        let cell = LastContactedCell(
            model: model,
            contactID: contact.id,
            date: nil,
            identifier: identifier,
            isPickerPresentedOverride: binding
        )

        #expect(try cell.inspect().find(text: "Never").string() == "Never")
        let button = try cell.inspect().find(viewWithAccessibilityIdentifier: identifier).button()
        #expect(try button.help().string() == "Set the last contacted date")

        try button.tap()
        await waitUntil { isPresented }

        #expect(isPresented)
        let popover = try cell.inspect().button().popover()
        #expect(try popover.find(text: "Never").string() == "Never")
        let newDate = testDate(2026, 12, 1)
        try popover
            .find(viewWithAccessibilityIdentifier: "lastContactedDay.2026-12-01")
            .button()
            .tap()

        #expect(model.rows.first?.lastContacted == newDate)
        #expect(try context.environment.contacts.fetchAll().first?.lastContacted == newDate)
        #expect(!isPresented)
    }

    private func waitUntil(
        _ condition: () -> Bool,
        attempts: Int = 150
    ) async {
        for _ in 0..<attempts where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }
}
