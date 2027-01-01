import Foundation

struct CSVContactImporter: ContactImporting {
    let calendar: Calendar

    init(calendar: Calendar) {
        self.calendar = calendar
    }

    func importContacts(from url: URL) throws -> [ImportedContact] {
        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8) else {
            throw ContactImportError.unreadableFile
        }
        return try ContactImportRows.convert(Self.parse(text), calendar: calendar)
    }

    static func parse(_ input: String) throws -> [[String]] {
        let text = input.hasPrefix("\u{FEFF}") ? String(input.dropFirst()) : input
        let bytes = Array(text.utf8)
        var rows: [[String]] = []
        var row: [String] = []
        var field: [UInt8] = []
        var quoted = false
        var index = 0

        while index < bytes.count {
            let byte = bytes[index]
            if quoted {
                if byte == 34 {
                    if index + 1 < bytes.count, bytes[index + 1] == 34 {
                        field.append(34)
                        index += 1
                    } else {
                        quoted = false
                    }
                } else {
                    field.append(byte)
                }
            } else {
                switch byte {
                case 34:
                    if field.isEmpty { quoted = true } else { field.append(byte) }
                case 44:
                    row.append(String(decoding: field, as: UTF8.self))
                    field = []
                case 13, 10:
                    row.append(String(decoding: field, as: UTF8.self))
                    rows.append(row)
                    row = []
                    field = []
                    if byte == 13, index + 1 < bytes.count, bytes[index + 1] == 10 {
                        index += 1
                    }
                default:
                    field.append(byte)
                }
            }
            index += 1
        }

        guard !quoted else { throw ContactImportError.unreadableFile }
        if !field.isEmpty || !row.isEmpty {
            row.append(String(decoding: field, as: UTF8.self))
            rows.append(row)
        }
        return rows
    }
}
