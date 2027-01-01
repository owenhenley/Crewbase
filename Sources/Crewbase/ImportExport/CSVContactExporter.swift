import Foundation

struct CSVContactExporter {
    static let headers = ["Name", "IG", "Email", "Phone", "Category", "Priority", "Last contacted"]

    func export(_ rows: [ContactRow], calendar: Calendar) -> Data {
        var lines = [Self.headers.map(Self.escape).joined(separator: ",")]
        lines += rows.map { row in
            let values = [
                row.name,
                row.instagramHandle.flatMap { InstagramHandle($0)?.canonicalURL.absoluteString } ?? "",
                row.email ?? "",
                row.phone ?? "",
                row.styles.joined(separator: ", "),
                row.priority.rawValue,
                row.lastContacted.map { Self.isoDate($0, calendar: calendar) } ?? "",
            ]
            return values.map(Self.escape).joined(separator: ",")
        }
        return Data((lines.joined(separator: "\r\n") + "\r\n").utf8)
    }

    private static func escape(_ value: String) -> String {
        guard value.contains(",") || value.contains("\"") || value.contains("\r") || value.contains("\n") else {
            return value
        }
        return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
    }

    private static func isoDate(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
