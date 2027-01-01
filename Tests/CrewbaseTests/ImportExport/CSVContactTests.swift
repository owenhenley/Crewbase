import Foundation
import Testing
@testable import Crewbase

struct CSVParserCase: Sendable {
    let input: String
    let expected: [[String]]
}

@Suite struct CSVParserTests {
    @Test(arguments: [
        CSVParserCase(
            input: "\u{FEFF}Name,Email,Note\r\n\"Crew, \"\"Ace\"\"\",ace@example.com,\"First line\r\nsecond line\"\r\n",
            expected: [
                ["Name", "Email", "Note"],
                ["Crew, \"Ace\"", "ace@example.com", "First line\r\nsecond line"],
            ]
        ),
        CSVParserCase(
            input: "Name,Style\nCrew,\"Narrative, Bike\"\n",
            expected: [["Name", "Style"], ["Crew", "Narrative, Bike"]]
        ),
    ])
    func parsesCSVQuotingLineEndingsAndBOM(_ testCase: CSVParserCase) throws {
        #expect(try CSVContactImporter.parse(testCase.input) == testCase.expected)
    }

    @Test(arguments: ["Name,Email\n\"unterminated", "Name,Email\nCrew,\"bad"])
    func rejectsUnterminatedQuotedFields(_ input: String) {
        #expect(throws: ContactImportError.unreadableFile) {
            try CSVContactImporter.parse(input)
        }
    }
}

@Suite struct CSVExporterTests {
    @Test func quotesCarriageReturnsAndKeepsMissingFieldsEmpty() throws {
        let row = ContactRow(
            id: UUID(),
            name: "Crew\rMember",
            instagramHandle: nil,
            email: nil,
            phone: nil,
            styles: [],
            priority: .low,
            lastContacted: nil,
            status: .neverContacted
        )
        let data = CSVContactExporter().export([row], calendar: fixedTestCalendar())
        #expect(data == Data(
            "Name,IG,Email,Phone,Category,Priority,Last contacted\r\n\"Crew\rMember\",,,,,Low,\r\n".utf8
        ))
    }

    @Test func exportsTheSpreadsheetContactsAsExactGoldenCSVBytes() throws {
        var contacts = try spreadsheetContacts()
        contacts[0].styles = ["Outdoor", "Bike"]
        let data = CSVContactExporter().export(rows(for: contacts), calendar: fixedTestCalendar())
        let expected = [
            "Name,IG,Email,Phone,Category,Priority,Last contacted",
            "Alex Rivera,https://www.instagram.com/alex.rivera.example,,,\"Outdoor, Bike\",High,2026-12-22",
            "Sam Okafor,https://www.instagram.com/sam.okafor.example,,,Photography,High,2026-12-20",
            "Jordan Lee,https://www.instagram.com/jordan.lee.example,,,Bike,High,",
            "Priya Shah,https://www.instagram.com/priya.shah.example,,,Sports,Medium,2026-12-17",
            "Tom Becker,https://www.instagram.com/tom.becker.example,,,Sports,Medium,2026-12-16",
            "Mia Novak,https://www.instagram.com/mia.novak.example,,,Outdoor,Medium,",
        ].joined(separator: "\r\n") + "\r\n"
        #expect(data == Data(expected.utf8))
    }

    @Test func exportedSpreadsheetContactsImportLosslessly() throws {
        var contacts = try spreadsheetContacts()
        contacts[0].styles = ["Outdoor", "Bike"]
        let data = CSVContactExporter().export(rows(for: contacts), calendar: fixedTestCalendar())
        let text = try #require(String(data: data, encoding: .utf8))
        let parsedRows = try CSVContactImporter.parse(text)
        let importedAgain = try ContactImportRows.convert(parsedRows, calendar: fixedTestCalendar())
        #expect(importedAgain == contacts)
    }

    private func spreadsheetContacts() throws -> [ImportedContact] {
        try XLSXContactImporter(calendar: fixedTestCalendar())
            .importContacts(from: fixtureURL("Sample Crew.xlsx"))
    }

    private func rows(for contacts: [ImportedContact]) -> [ContactRow] {
        contacts.map {
            ContactRow(
                id: UUID(),
                name: $0.name,
                instagramHandle: $0.instagramHandle,
                email: $0.email,
                phone: $0.phone,
                styles: $0.styles,
                priority: $0.priority,
                lastContacted: $0.lastContacted,
                status: .neverContacted
            )
        }
    }
}
