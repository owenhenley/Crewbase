import Foundation
import Testing
@testable import Crewbase

@Suite struct GroupedContactTableItemTests {
    @Test func exposesSortKeysForEveryContactColumnAndGroupHeaders() throws {
        let id = UUID()
        let row = ContactRow(
            id: id,
            name: "Crew",
            instagramHandle: "crew.handle",
            email: "crew@example.com",
            phone: "+44 123",
            styles: ["Outdoor", "Bike"],
            priority: .high,
            lastContacted: testDate(2026, 12, 22),
            status: .dueIn(days: 30)
        )
        let group = ContactRowGroup(id: "high", title: "High", rows: [row])
        let items = GroupedContactTableItem.make(from: [group])

        #expect(items.count == 2)
        let header = items[0]
        let contact = items[1]
        #expect(header.isGroupHeader)
        #expect(header.contact == nil)
        #expect(header.groupLabel == "High · 1")
        #expect(header.groupID == "high")
        #expect(contact.contact == row)
        #expect(contact.groupLabel == nil)
        #expect(contact.groupID == nil)
        #expect(contact.nameSortKey.value == "Crew")
        #expect(contact.instagramSortKey.value == ContactTextSortKey(value: "crew.handle"))
        #expect(contact.emailSortKey.value == ContactTextSortKey(value: "crew@example.com"))
        #expect(contact.phoneSortKey.value == ContactTextSortKey(value: "+44 123"))
        #expect(contact.stylesSortKey.value == ContactTextSortKey(value: "Outdoor, Bike"))
        #expect(contact.prioritySortKey.value == .high)
        #expect(contact.lastContactedSortKey.value == ContactDateSortKey(date: testDate(2026, 12, 22)))
        #expect(contact.statusSortKey.value == .dueIn(days: 30))
        #expect(GroupedContactTableItem.ID.contact(id).contactID == id)
        #expect(GroupedContactTableItem.ID.group("high").contactID == nil)
    }

    @Test func groupedSortKeysOrderMissingValuesAfterPresentValues() {
        let items = [
            GroupedTableSortKey<String>(groupIndex: 0, headerSortOrder: 0, value: nil),
            GroupedTableSortKey<String>(groupIndex: 0, headerSortOrder: 0, value: "Alpha"),
            GroupedTableSortKey<String>(groupIndex: 0, headerSortOrder: 0, value: "Beta"),
        ]

        #expect(items.sorted().map(\.value) == ["Alpha", "Beta", nil])
    }
}
