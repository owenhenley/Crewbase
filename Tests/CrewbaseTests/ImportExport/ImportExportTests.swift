import Foundation
import Testing
@testable import Crewbase

@Suite struct XLSXContactImporterTests {
    @Test func sampleWorkbookImportsExactlyTheSixNamedContactsAndSkipsTheBlankRow() throws {
        let contacts = try importWorkbook("Sample Crew.xlsx")

        #expect(contacts.map(\.name) == [
            "Alex Rivera", "Sam Okafor", "Jordan Lee", "Priya Shah", "Tom Becker", "Mia Novak",
        ])
        #expect(contacts.map(\.instagramHandle) == [
            "alex.rivera.example", "sam.okafor.example", "jordan.lee.example",
            "priya.shah.example", "tom.becker.example", "mia.novak.example",
        ])
        #expect(contacts.map(\.styles) == [
            ["Outdoor"], ["Photography"], ["Bike"], ["Sports"], ["Sports"], ["Outdoor"],
        ])
        #expect(contacts.map(\.priority) == [.high, .high, .high, .medium, .medium, .medium])
        #expect(contacts.map(\.lastContacted) == [
            testDate(2026, 12, 22),
            testDate(2026, 12, 20),
            nil,
            testDate(2026, 12, 17),
            testDate(2026, 12, 16),
            nil,
        ])
        #expect(contacts.allSatisfy { $0.email == nil && $0.phone == nil && $0.warning == nil })
    }

    @Test func mapsReorderedColumnsByHeader() throws {
        let contact = try #require(importWorkbook("reordered_columns.xlsx").first)
        #expect(contact.name == "Reordered")
        #expect(contact.instagramHandle == "ride.name")
        #expect(contact.priority == .high)
        #expect(contact.lastContacted == testDate(2026, 12, 22))
    }

    @Test func allowsMissingOptionalColumns() throws {
        let contact = try #require(importWorkbook("missing_optional.xlsx").first)
        #expect(contact.name == "Minimal")
        #expect(contact.priority == .low)
        #expect(contact.instagramHandle == nil)
        #expect(contact.styles.isEmpty)
    }

    @Test func reportsAMissingNameHeader() throws {
        #expect(throws: ContactImportError.missingNameHeader) {
            try importWorkbook("missing_name.xlsx")
        }
    }

    @Test func honorsTheWorkbook1904DateSystem() throws {
        let contact = try #require(importWorkbook("date1904.xlsx").first)
        #expect(contact.lastContacted == testDate(2026, 12, 22))
    }

    @Test func parsesTextDateFormats() throws {
        let contacts = try importWorkbook("text_dates.xlsx")
        #expect(contacts.map(\.lastContacted) == [testDate(2026, 12, 22), testDate(2026, 12, 20)])
    }

    @Test func parsesInlineStrings() throws {
        let contact = try #require(importWorkbook("inline_strings.xlsx").first)
        #expect(contact.name == "Inline")
        #expect(contact.instagramHandle == "inline.person")
        #expect(contact.styles == ["Social"])
    }

    @Test func joinsRichTextRunsAndReadsStringTypedCells() throws {
        let contact = try #require(importWorkbook("rich_text_runs.xlsx").first)
        #expect(contact.name == "Rich Text")
        #expect(contact.priority == .high)
    }

    @Test func preservesDuplicateNamesForTheImportServiceToResolve() throws {
        #expect(try importWorkbook("duplicate_names.xlsx").map(\.name) == ["Same Name", "same name"])
    }

    @Test func preservesUnknownStylesForAutomaticCreation() throws {
        #expect(try importWorkbook("unknown_style.xlsx").first?.styles == ["Underwater"])
    }

    @Test func splitsAndDeduplicatesMultipleStyles() throws {
        let contact = try #require(importWorkbook("multi_style.xlsx").first)
        #expect(contact.styles == ["Outdoor", "Bike", "Social"])
    }

    @Test func blankPriorityDefaultsToMediumAndAddsAWarning() throws {
        let contact = try #require(importWorkbook("blank_priority.xlsx").first)
        #expect(contact.priority == .medium)
        #expect(contact.warning?.contains("used Medium") == true)
    }

    @Test(arguments: [
        "invalid_archive.xlsx",
        "missing_workbook.xlsx",
        "missing_sheet_relationship.xlsx",
        "invalid_sheet_relationship.xlsx",
    ])
    func rejectsMalformedWorkbooks(_ filename: String) throws {
        #expect(throws: ContactImportError.unreadableFile) {
            try importWorkbook(filename)
        }
    }

    @Test func reportsImportErrorDescriptions() {
        #expect(ContactImportError.missingNameHeader.errorDescription == "The file does not contain a Name column.")
        #expect(ContactImportError.unreadableFile.errorDescription == "The selected file could not be read.")
        #expect(ContactImportError.unsupportedFile.errorDescription == "Choose an .xlsx or .csv file.")
    }

    private func importWorkbook(_ name: String) throws -> [ImportedContact] {
        try XLSXContactImporter(calendar: fixedTestCalendar())
            .importContacts(from: fixtureURL(name))
    }
}

@Suite struct ImportedContactConversionTests {
    @Test func invalidDatesAndPrioritiesProduceWarningsAndKeepOptionalFields() throws {
        let rows = [
            ["Name", "IG", "Email", "Phone", "Category", "Priority", "Last contacted"],
            ["Date warning", "@date.warning", "date@example.com", "+44 123", "Narrative", "Unknown", "not a date"],
        ]
        let row = try #require(ContactImportRows.convert(rows, calendar: fixedTestCalendar()).first)

        #expect(row.warning?.contains("used Medium") == true)
        #expect(row.warning?.contains("date could not be parsed") == true)
        #expect(row.lastContacted == nil)
        #expect(row.draft == ContactDraft(
            name: "Date warning",
            instagramHandle: "date.warning",
            email: "date@example.com",
            phone: "+44 123",
            styles: ["Narrative"],
            priority: .medium
        ))
    }
}

@Suite @MainActor struct ContactImportServiceTests {
    @Test func skipsBlankNamesAsInvalidRows() throws {
        let context = try CrewbaseTestContext()
        let service = service(for: context, xlsxImporter: FixedContactImporter(contacts: [
            ImportedContact(name: " \n ", priority: .medium),
        ]))

        let summary = try service.importFile(at: URL(fileURLWithPath: "/CrewbaseTests/blank.xlsx"))
        #expect(summary.imported == 0)
        #expect(summary.skippedInvalid == 1)
    }

    @Test func countsRowsThatFailDraftValidationAsInvalid() throws {
        let context = try CrewbaseTestContext(now: testDate(2026, 12, 22))
        let service = service(for: context, xlsxImporter: FixedContactImporter(contacts: [
            ImportedContact(name: "Bad Email", email: "not-an-email", priority: .medium),
            ImportedContact(
                name: "Future Contact",
                priority: .medium,
                lastContacted: testDate(2026, 12, 23)
            ),
        ]))

        let summary = try service.importFile(at: URL(fileURLWithPath: "/CrewbaseTests/invalid.xlsx"))
        #expect(summary.imported == 0)
        #expect(summary.skippedInvalid == 2)
        #expect(try context.environment.contacts.fetchAll().isEmpty)
    }

    @Test func rejectsUnsupportedFileTypes() throws {
        let context = try CrewbaseTestContext()
        #expect(throws: ContactImportError.unsupportedFile) {
            try service(for: context).importFile(at: URL(fileURLWithPath: "/CrewbaseTests/contacts.json"))
        }
    }

    @Test func skipsCaseInsensitiveDuplicatesAgainstTheStoreAndWithinTheFile() throws {
        let context = try CrewbaseTestContext()
        _ = try context.insert(name: "Existing", styles: ["Outdoor"])
        let csv = """
        Name,IG,Email,Phone,Style,Priority,Last contacted
        existing,,,,Outdoor,High,
        New Crew,@new.crew,,,,Medium,
        new crew,,,,Bike,Low,
        """
        let url = try temporaryCSV(csv)
        defer { try? FileManager.default.removeItem(at: url) }

        let summary = try service(for: context).importFile(at: url)
        #expect(summary.imported == 1)
        #expect(summary.skippedDuplicates == 2)
        #expect(try context.environment.contacts.fetchAll().map(\.name).sorted() == ["Existing", "New Crew"])
    }

    @Test func createsStylesEncounteredDuringImport() throws {
        let context = try CrewbaseTestContext()
        let summary = try service(for: context).importFile(at: fixtureURL("unknown_style.xlsx"))
        #expect(summary.imported == 1)
        #expect(try context.environment.styles.fetchAll().map(\.name).contains("Underwater"))
    }

    @Test func importsCSVStyleListsAndCreatesEveryUnknownStyle() throws {
        let context = try CrewbaseTestContext()
        let url = try temporaryCSV("""
        Name,Style,Priority
        Multi Style Crew,"Outdoor, Bike; Social",High
        """)
        defer { try? FileManager.default.removeItem(at: url) }

        let summary = try service(for: context).importFile(at: url)
        let contact = try #require(context.environment.contacts.fetchAll().first)
        #expect(summary.imported == 1)
        #expect(contact.styles == ["Outdoor", "Bike", "Social"])
        #expect(Set(try context.environment.styles.fetchAll().map(\.name)).isSuperset(of: ["Outdoor", "Bike", "Social"]))
    }

    @Test func invalidPriorityIsCountedAsAWarning() throws {
        let context = try CrewbaseTestContext()
        let summary = try service(for: context).importFile(at: fixtureURL("blank_priority.xlsx"))
        #expect(summary.imported == 1)
        #expect(summary.warnings.count == 1)
        #expect(try context.environment.contacts.fetchAll().first?.priority == .medium)
    }

    @Test func importingAndReimportingTheSampleWorkbookSkipsSixDuplicates() throws {
        let context = try CrewbaseTestContext()
        let service = service(for: context)
        let file = try fixtureURL("Sample Crew.xlsx")

        let first = try service.importFile(at: file)
        #expect(first.imported == 6)
        #expect(first.skippedDuplicates == 0)
        #expect(first.skippedInvalid == 0)

        let second = try service.importFile(at: file)
        #expect(second.imported == 0)
        #expect(second.skippedDuplicates == 6)
        #expect(try context.environment.contacts.fetchAll().count == 6)
    }

    private func service(
        for context: CrewbaseTestContext,
        xlsxImporter: ContactImporting? = nil
    ) -> ContactImportService {
        ContactImportService(
            contacts: context.environment.contacts,
            styles: context.environment.styles,
            dateProvider: context.dateProvider,
            calendar: context.calendar,
            xlsxImporter: xlsxImporter
        )
    }

    private func temporaryCSV(_ text: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".csv")
        try Data(text.utf8).write(to: url)
        return url
    }
}
