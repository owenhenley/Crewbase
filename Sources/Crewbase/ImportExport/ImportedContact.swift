import Foundation

struct ImportedContact: Equatable {
    var name: String
    var instagramHandle: String?
    var email: String?
    var phone: String?
    var styles: [String] = []
    var priority: Priority
    var lastContacted: Date?
    var warning: String?

    var draft: ContactDraft {
        ContactDraft(
            name: name,
            instagramHandle: instagramHandle ?? "",
            email: email ?? "",
            phone: phone ?? "",
            styles: styles,
            priority: priority,
            lastContacted: lastContacted
        )
    }
}

protocol ContactImporting {
    func importContacts(from url: URL) throws -> [ImportedContact]
}

enum ContactImportError: Error, Equatable, LocalizedError {
    case missingNameHeader
    case unreadableFile
    case unsupportedFile

    var errorDescription: String? {
        switch self {
        case .missingNameHeader: "The file does not contain a Name column."
        case .unreadableFile: "The selected file could not be read."
        case .unsupportedFile: "Choose an .xlsx or .csv file."
        }
    }
}

enum ContactImportRows {
    static let headers = ["Name", "IG", "Email", "Phone", "Category", "Priority", "Last contacted"]
    private static let headerAliases = ["style": "Category"]

    static func convert(_ rows: [[String]], calendar: Calendar) throws -> [ImportedContact] {
        let detection = try header(in: rows)
        let columns = detection.columns
        return rows.dropFirst(detection.row + 1).compactMap { values in
            func field(_ header: String) -> String? {
                guard let index = columns[header], values.indices.contains(index) else { return nil }
                let value = values[index].trimmingCharacters(in: .whitespacesAndNewlines)
                return value.isEmpty ? nil : value
            }

            let priorityText = field("Priority")
            let priority = Priority.parse(priorityText)
            let dateText = field("Last contacted")
            let parsedDate = dateText.flatMap { ImportDateParser.parse($0, calendar: calendar) }
            let dateWarning = dateText != nil && parsedDate == nil
            let isBlankPriority = priority == nil
            let name = field("Name") ?? ""
            guard !name.isEmpty else { return nil }
            return ImportedContact(
                name: name,
                instagramHandle: InstagramHandle(field("IG"))?.value,
                email: field("Email"),
                phone: field("Phone"),
                styles: parseStyles(field("Category")),
                priority: priority ?? .medium,
                lastContacted: parsedDate,
                warning: [
                    isBlankPriority ? "Priority was blank or unknown; used Medium." : nil,
                    dateWarning ? "Last contacted date could not be parsed." : nil,
                ].compactMap { $0 }.joined(separator: " ").nilIfEmpty
            )
        }
    }

    private static func parseStyles(_ value: String?) -> [String] {
        var seen = Set<String>()
        return (value ?? "")
            .split(whereSeparator: { $0 == "," || $0 == ";" })
            .compactMap { component in
                let style = component.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !style.isEmpty else { return nil }
                let key = style.folding(options: .caseInsensitive, locale: .current)
                return seen.insert(key).inserted ? style : nil
            }
    }

    private static func header(in rows: [[String]]) throws -> (row: Int, columns: [String: Int]) {
        for (index, row) in rows.prefix(10).enumerated() {
            let normalized = row.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            guard normalized.contains("name") else { continue }
            var columns: [String: Int] = [:]
            for (offset, header) in normalized.enumerated() {
                let canonical = headerAliases[header]?.lowercased() ?? header
                if let knownHeader = headers.first(where: { $0.lowercased() == canonical }) {
                    columns[knownHeader] = offset
                }
            }
            return (index, columns)
        }
        throw ContactImportError.missingNameHeader
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

enum ImportDateParser {
    static func parse(_ value: String, calendar: Calendar) -> Date? {
        let isoParts = value.split(separator: "-").compactMap { Int($0) }
        if isoParts.count == 3 {
            var components = DateComponents()
            components.calendar = calendar
            components.timeZone = calendar.timeZone
            components.year = isoParts[0]
            components.month = isoParts[1]
            components.day = isoParts[2]
            return calendar.date(from: components)
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "d MMM yyyy"
        return formatter.date(from: value)
    }
}
