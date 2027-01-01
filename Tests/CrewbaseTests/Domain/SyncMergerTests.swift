import Foundation
import Testing
@testable import Crewbase

struct SyncMergerTests {
    @Test func mergeIsCommutativeAndIdempotent() {
        let sharedID = UUID(uuidString: "00000000-0000-0000-0000-000000000010")!
        let first = snapshot(
            contacts: [contact(id: sharedID, name: "Before", updatedAt: testDate(2026, 1, 1))],
            writtenAt: testDate(2026, 1, 2),
            writtenBy: "device-a"
        )
        let second = snapshot(
            contacts: [
                contact(id: sharedID, name: "After", updatedAt: testDate(2026, 1, 3)),
                contact(
                    id: UUID(uuidString: "00000000-0000-0000-0000-000000000020")!,
                    name: "Other",
                    updatedAt: testDate(2026, 1, 2)
                ),
            ],
            writtenAt: testDate(2026, 1, 4),
            writtenBy: "device-b"
        )

        let merged = SyncMerger.merge(first, second)

        #expect(merged == SyncMerger.merge(second, first))
        #expect(SyncMerger.merge(merged, merged) == merged)
    }

    @Test func deletionWinsOnATieAndEditAfterDeletionSurvives() {
        let id = UUID()
        let editedAt = testDate(2026, 2, 2)
        let existing = snapshot(contacts: [contact(id: id, name: "Crew", updatedAt: editedAt)])

        let tied = SyncMerger.merge(
            existing,
            snapshot(deletions: [SyncDeletedContact(id: id, deletedAt: editedAt)])
        )
        #expect(tied.contacts.isEmpty)
        #expect(tied.deletedContacts == [SyncDeletedContact(id: id, deletedAt: editedAt)])

        let editedAfter = SyncMerger.merge(
            existing,
            snapshot(deletions: [SyncDeletedContact(id: id, deletedAt: testDate(2026, 2, 1))])
        )
        #expect(editedAfter.contacts.map(\.id) == [id])
        #expect(editedAfter.deletedContacts.isEmpty)
    }

    @Test func laterDeletionWinsForOneID() {
        let id = UUID()
        let merged = SyncMerger.merge(
            snapshot(deletions: [SyncDeletedContact(id: id, deletedAt: testDate(2026, 2, 1))]),
            snapshot(deletions: [SyncDeletedContact(id: id, deletedAt: testDate(2026, 2, 3))])
        )

        #expect(merged.deletedContacts == [
            SyncDeletedContact(id: id, deletedAt: testDate(2026, 2, 3)),
        ])
    }

    @Test func sameNameContactsCollapseToEarliestIDAndNewestFields() {
        let firstID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let secondID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let earliest = contact(
            id: firstID,
            name: "Cafe\u{301} Crew",
            createdAt: testDate(2026, 1, 1),
            updatedAt: testDate(2026, 1, 2),
            email: "old@example.com"
        )
        let newest = contact(
            id: secondID,
            name: "CAFÉ CREW",
            createdAt: testDate(2026, 1, 3),
            updatedAt: testDate(2026, 1, 4),
            email: "new@example.com"
        )

        let merged = SyncMerger.merge(snapshot(contacts: [earliest]), snapshot(contacts: [newest]))

        #expect(merged.contacts.count == 1)
        #expect(merged.contacts[0].id == firstID)
        #expect(merged.contacts[0].createdAt == earliest.createdAt)
        #expect(merged.contacts[0].updatedAt == newest.updatedAt)
        #expect(merged.contacts[0].email == "new@example.com")
        #expect(merged.deletedContacts == [
            SyncDeletedContact(id: secondID, deletedAt: newest.updatedAt),
        ])
    }

    @Test func sameNameCreationTiesUseSmallerUUIDAndFieldTiesUseStableEncoding() {
        let smallerID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let largerID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let createdAt = testDate(2026, 3, 1)
        let updatedAt = testDate(2026, 3, 2)
        let first = contact(
            id: largerID,
            name: "Same Name",
            createdAt: createdAt,
            updatedAt: updatedAt,
            email: "z@example.com"
        )
        let second = contact(
            id: smallerID,
            name: "same name",
            createdAt: createdAt,
            updatedAt: updatedAt,
            email: "a@example.com"
        )
        let left = SyncMerger.merge(snapshot(contacts: [first]), snapshot(contacts: [second]))
        let right = SyncMerger.merge(snapshot(contacts: [second]), snapshot(contacts: [first]))

        #expect(left == right)
        #expect(left.contacts.single?.id == smallerID)
        #expect(left.contacts.single?.email == "a@example.com")
    }

    @Test func stylesAndPolicyUseNewestTimestampAndAppendMissingUsedStyles() {
        let later = testDate(2026, 4, 2)
        let older = testDate(2026, 4, 1)
        let first = snapshot(
            contacts: [contact(id: UUID(), name: "Crew", styles: ["Used", "Bike"], updatedAt: later)],
            styles: SyncStyles(names: ["Outdoor"], updatedAt: older),
            policy: SyncFollowUpPolicy(high: 10, medium: 20, low: 30, updatedAt: older)
        )
        let second = snapshot(
            styles: SyncStyles(names: ["Sports"], updatedAt: later),
            policy: SyncFollowUpPolicy(high: 40, medium: 50, low: 60, updatedAt: later)
        )

        let merged = SyncMerger.merge(first, second)

        #expect(merged.styles.names == ["Sports", "Used", "Bike"])
        #expect(merged.styles.updatedAt == later)
        #expect(merged.followUpPolicy == SyncFollowUpPolicy(high: 40, medium: 50, low: 60, updatedAt: later))
    }

    @Test func iso8601RoundTripsWholeAndFractionalSeconds() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let expected = try #require(calendar.date(from: DateComponents(
            year: 2026, month: 12, day: 22, hour: 10, minute: 15, second: 30
        )))
        #expect(ISO8601.date(from: "2026-12-22T10:15:30Z") == expected)
        #expect(ISO8601.date(from: "2026-12-22T10:15:30.5Z") == expected.addingTimeInterval(0.5))
        #expect(ISO8601.date(from: "not-a-date") == nil)
        #expect(ISO8601.date(from: "2026-12-22T10:15:30.xyzZ") == nil)
        #expect(ISO8601.string(from: Date(timeIntervalSince1970: 1.9999999999)) == "1970-01-01T00:00:02.000000000Z")
        let date = Date(timeIntervalSince1970: 1_800_000_000.123456)
        #expect(ISO8601.date(from: ISO8601.string(from: date)) == date)
    }

    private func contact(
        id: UUID,
        name: String,
        styles: [String] = [],
        createdAt: Date = testDate(2026, 1, 1),
        updatedAt: Date,
        email: String? = nil
    ) -> SyncContact {
        SyncContact(
            id: id,
            name: name,
            instagramHandle: nil,
            email: email,
            phone: nil,
            styles: styles,
            priority: .medium,
            lastContacted: nil,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }

    private func snapshot(
        contacts: [SyncContact] = [],
        deletions: [SyncDeletedContact] = [],
        styles: SyncStyles = SyncStyles(names: [], updatedAt: testDate(2026, 1, 1)),
        policy: SyncFollowUpPolicy = SyncFollowUpPolicy(
            high: 30,
            medium: 60,
            low: 90,
            updatedAt: testDate(2026, 1, 1)
        ),
        writtenAt: Date = testDate(2026, 1, 1),
        writtenBy: String = "device"
    ) -> SyncSnapshot {
        SyncSnapshot(
            formatVersion: SyncSnapshot.currentFormatVersion,
            writtenAt: writtenAt,
            writtenBy: writtenBy,
            contacts: contacts,
            deletedContacts: deletions,
            styles: styles,
            followUpPolicy: policy
        )
    }
}

private extension Collection {
    var single: Element? {
        count == 1 ? first : nil
    }
}
