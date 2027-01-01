import Foundation
import Testing
@testable import Crewbase

@Suite struct ContactColumnTests {
    @Test func columnsFollowTableOrderAndExposeHeadersAndSortKeys() {
        #expect(ContactColumn.allCases.map(\.title) == [
            "Instagram",
            "Email",
            "Phone",
            "Category",
            "Priority",
            "Last contacted",
            "Status",
        ])
        #expect(ContactColumn.instagram.sortKeyPath == \ContactRow.instagramHandleSortKey)
        #expect(ContactColumn.email.sortKeyPath == \ContactRow.emailSortKey)
        #expect(ContactColumn.phone.sortKeyPath == \ContactRow.phoneSortKey)
        #expect(ContactColumn.styles.sortKeyPath == \ContactRow.styleSortKey)
        #expect(ContactColumn.priority.sortKeyPath == \ContactRow.priority)
        #expect(ContactColumn.lastContacted.sortKeyPath == \ContactRow.lastContactedSortKey)
        #expect(ContactColumn.status.sortKeyPath == \ContactRow.status)
    }

    @Test func overdueBadgeModesHaveSettingsLabels() {
        #expect(OverdueBadgeMode.allCases.map(\.title) == ["Dock and app", "App only", "Off"])
    }
}

@Suite struct PriorityTests {
    @Test func prioritiesSortHighToLow() {
        #expect(Priority.allCases.sorted() == [.high, .medium, .low])
    }

    @Test(arguments: ["High", "HIGH", " high "])
    func parsesHighPriority(_ input: String) {
        #expect(Priority.parse(input) == .high)
    }

    @Test(arguments: ["Medium", "MEDIUM", " medium "])
    func parsesMediumPriority(_ input: String) {
        #expect(Priority.parse(input) == .medium)
    }

    @Test(arguments: ["Low", "LOW", " low "])
    func parsesLowPriority(_ input: String) {
        #expect(Priority.parse(input) == .low)
    }

    @Test(arguments: ["", "unknown", "High priority"])
    func rejectsUnknownPriority(_ input: String) {
        #expect(Priority.parse(input) == nil)
    }
}

@Suite struct FollowUpPolicyTests {
    @Test(arguments: Priority.allCases)
    func followsStandardIntervalBoundaries(for priority: Priority) {
        let calendar = fixedTestCalendar()
        let now = testDate(2026, 12, 22)
        let interval = FollowUpPolicy.standard.interval(for: priority)

        #expect(FollowUpPolicy.standard.status(
            lastContacted: calendar.date(byAdding: .day, value: -(interval - 1), to: now),
            priority: priority,
            now: now,
            calendar: calendar
        ) == .dueIn(days: 1))
        #expect(FollowUpPolicy.standard.status(
            lastContacted: calendar.date(byAdding: .day, value: -interval, to: now),
            priority: priority,
            now: now,
            calendar: calendar
        ) == .dueIn(days: 0))
        #expect(FollowUpPolicy.standard.status(
            lastContacted: calendar.date(byAdding: .day, value: -(interval + 1), to: now),
            priority: priority,
            now: now,
            calendar: calendar
        ) == .overdue(days: 1))
    }

    @Test func neverContactedIsOverdueAndUsesItsDistinctLabel() {
        let status = FollowUpPolicy.standard.status(
            lastContacted: nil,
            priority: .high,
            now: testDate(2026, 12, 22),
            calendar: fixedTestCalendar()
        )
        #expect(status == .neverContacted)
        #expect(status.label == "Never contacted")
        #expect(status.isOverdue)
    }

    @Test func dueAndOverdueStatusesHaveCorrectLabels() {
        #expect(FollowUpStatus.overdue(days: 4).label == "Overdue 4d")
        #expect(FollowUpStatus.overdue(days: 4).isOverdue)
        #expect(FollowUpStatus.dueIn(days: 2).label == "Due in 2d")
        #expect(!FollowUpStatus.dueIn(days: 2).isOverdue)
    }

    @Test func statusesSortNeverThenMostOverdueThenSoonestDue() {
        let statuses: [FollowUpStatus] = [
            .dueIn(days: 2),
            .overdue(days: 1),
            .overdue(days: 9),
            .neverContacted,
            .dueIn(days: 0),
        ]
        #expect(statuses.sorted() == [
            .neverContacted,
            .overdue(days: 9),
            .overdue(days: 1),
            .dueIn(days: 0),
            .dueIn(days: 2),
        ])
    }

    @Test func followUpUsesCalendarDaysAcrossLondonDST() {
        let calendar = fixedTestCalendar()
        let lastContacted = testDate(2026, 3, 1)
        #expect(FollowUpPolicy.standard.status(
            lastContacted: lastContacted,
            priority: .high,
            now: testDate(2026, 3, 31),
            calendar: calendar
        ) == .dueIn(days: 0))
        #expect(FollowUpPolicy.standard.status(
            lastContacted: lastContacted,
            priority: .high,
            now: testDate(2026, 4, 1),
            calendar: calendar
        ) == .overdue(days: 1))
    }
}

@Suite struct InstagramHandleTests {
    @Test(arguments: [
        "https://www.instagram.com/alex.rivera.example/",
        "https://instagram.com/alex.rivera.example?igsh=abc",
        "http://www.instagram.com/alex.rivera.example",
        "@alex.rivera.example",
        "alex.rivera.example",
    ])
    func normalizesSupportedInputs(_ input: String) {
        let handle = InstagramHandle(input)
        #expect(handle?.value == "alex.rivera.example")
        #expect(handle?.canonicalURL.absoluteString == "https://www.instagram.com/alex.rivera.example")
    }

    @Test(arguments: ["https://example.com/user", "@", "bad/handle", "  "])
    func rejectsInvalidInputs(_ input: String) {
        #expect(InstagramHandle(input) == nil)
    }
}

@Suite struct ContactDraftTests {
    @Test func requiresANonblankName() {
        let error = ContactDraft(name: " \n ").validationError(now: testDate(2026, 12, 22))
        #expect(error == .nameRequired)
        #expect(ContactDraftError.nameRequired.errorDescription == "Name is required.")
    }

    @Test func rejectsAnInvalidOptionalEmail() {
        #expect(ContactDraft(name: "Crew", email: "not-email").validationError(now: testDate(2026, 12, 22)) == .invalidEmail)
        #expect(ContactDraftError.invalidEmail.errorDescription == "Enter a valid email address.")
    }

    @Test func rejectsAFutureContactDate() {
        #expect(ContactDraft(name: "Crew", lastContacted: testDate(2026, 12, 23))
            .validationError(now: testDate(2026, 12, 22)) == .futureContactDate)
        #expect(ContactDraftError.futureContactDate.errorDescription == "Last contacted cannot be in the future.")
    }

    @Test func acceptsValidOptionalFields() {
        #expect(ContactDraft(name: " Crew ", email: "crew@example.com")
            .validationError(now: testDate(2026, 12, 22)) == nil)
    }
}

@Suite struct ContactQueryTests {
    private let rows = [
        ContactRow(id: UUID(), name: "Élodie Moreau", instagramHandle: "elodie.film", email: "crew@example.com", phone: nil, styles: ["Narrative"], priority: .high, lastContacted: nil, status: .neverContacted),
        ContactRow(id: UUID(), name: "Sam", instagramHandle: nil, email: "sam@example.com", phone: nil, styles: ["Bike", "Outdoor"], priority: .low, lastContacted: nil, status: .neverContacted),
        ContactRow(id: UUID(), name: "Due", instagramHandle: nil, email: nil, phone: nil, styles: ["Bike"], priority: .medium, lastContacted: testDate(2026, 12, 20), status: .dueIn(days: 28)),
    ]

    @Test(arguments: ["elodie", "ÉLODIE", "CREW@EXAMPLE", "elodie.film"])
    func searchIsCaseAndDiacriticInsensitiveAcrossNameHandleAndEmail(_ query: String) {
        #expect(ContactQuery(searchText: query).filter(rows).map(\.name) == ["Élodie Moreau"])
    }

    @Test func combinesStylePriorityAndOverdueFilters() {
        let query = ContactQuery(styleFilter: "Bike", priorityFilter: .low, overdueOnly: true)
        #expect(query.filter(rows).map(\.name) == ["Sam"])
    }

    @Test func styleFilterMatchesAnyContactStyle() {
        #expect(ContactQuery(styleFilter: "Outdoor").filter(rows).map(\.name) == ["Sam"])
    }

    @Test func overdueOnlyIncludesNeverContactedContacts() {
        #expect(ContactQuery(overdueOnly: true).filter(rows).map(\.name) == ["Élodie Moreau", "Sam"])
    }
}

@Suite struct ContactRowSortingTests {
    @Test func exposesSortableValues() {
        let date = testDate(2026, 12, 22)
        let row = ContactRow(
            id: UUID(),
            name: "Crew",
            instagramHandle: "crew.handle",
            email: "crew@example.com",
            phone: "+44 123",
            styles: ["Outdoor", "Bike"],
            priority: .high,
            lastContacted: date,
            status: .dueIn(days: 30)
        )
        #expect(row.instagramHandleSortKey == ContactTextSortKey(value: "crew.handle"))
        #expect(row.emailSortKey == ContactTextSortKey(value: "crew@example.com"))
        #expect(row.phoneSortKey == ContactTextSortKey(value: "+44 123"))
        #expect(row.styleSortKey == ContactTextSortKey(value: "Outdoor, Bike"))
        #expect(row.lastContactedSortKey == ContactDateSortKey(date: date))
    }

    @Test func recordedDatesSortBeforeMissingDates() {
        let earlier = ContactDateSortKey(date: testDate(2026, 1, 1))
        let later = ContactDateSortKey(date: testDate(2026, 2, 1))
        let never = ContactDateSortKey(date: nil)
        #expect([never, later, earlier].sorted() == [earlier, later, never])
    }

    @Test func presentOptionalTextSortsBeforeMissingText() {
        #expect([
            ContactTextSortKey(value: nil),
            ContactTextSortKey(value: "zebra"),
            ContactTextSortKey(value: "Alpha"),
        ].sorted() == [
            ContactTextSortKey(value: "Alpha"),
            ContactTextSortKey(value: "zebra"),
            ContactTextSortKey(value: nil),
        ])
    }
}
