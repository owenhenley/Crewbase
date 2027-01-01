import Foundation
import ZIPFoundation

struct XLSXContactImporter: ContactImporting {
    let calendar: Calendar

    init(calendar: Calendar) {
        self.calendar = calendar
    }

    func importContacts(from url: URL) throws -> [ImportedContact] {
        do {
            let archive = try Archive(url: url, accessMode: .read)
            let metadata = try workbookMetadata(from: archive)
            let sharedStrings = try sharedStrings(from: archive)
            let worksheetData = try data(for: metadata.worksheetPath, in: archive)
            let worksheetParser = WorksheetParser(sharedStrings: sharedStrings)
            let parser = XMLParser(data: worksheetData)
            parser.delegate = worksheetParser
            parser.shouldResolveExternalEntities = false
            guard parser.parse() else { throw ContactImportError.unreadableFile }
            return try ContactImportRows.convert(
                Self.rowsWithISODateStrings(worksheetParser.rows, date1904: metadata.date1904),
                calendar: calendar
            )
        } catch let error as ContactImportError {
            throw error
        } catch {
            throw ContactImportError.unreadableFile
        }
    }

    private func workbookMetadata(from archive: Archive) throws -> WorkbookMetadata {
        let workbookParser = WorkbookPropertiesParser()
        let workbookXML = XMLParser(data: try data(for: "xl/workbook.xml", in: archive))
        workbookXML.delegate = workbookParser
        workbookXML.shouldResolveExternalEntities = false
        guard workbookXML.parse(), let relationshipID = workbookParser.firstSheetRelationshipID else {
            throw ContactImportError.unreadableFile
        }

        let relationshipsParser = WorksheetRelationshipParser(relationshipID: relationshipID)
        let relationshipsXML = XMLParser(data: try data(for: "xl/_rels/workbook.xml.rels", in: archive))
        relationshipsXML.delegate = relationshipsParser
        relationshipsXML.shouldResolveExternalEntities = false
        guard relationshipsXML.parse(), let target = relationshipsParser.target else {
            throw ContactImportError.unreadableFile
        }

        return WorkbookMetadata(
            worksheetPath: Self.normalizedWorksheetPath(target),
            date1904: workbookParser.date1904
        )
    }

    private func sharedStrings(from archive: Archive) throws -> [String] {
        guard archive["xl/sharedStrings.xml"] != nil else { return [] }
        let stringParser = SharedStringsParser()
        let parser = XMLParser(data: try data(for: "xl/sharedStrings.xml", in: archive))
        parser.delegate = stringParser
        parser.shouldResolveExternalEntities = false
        guard parser.parse() else { throw ContactImportError.unreadableFile }
        return stringParser.strings
    }

    private func data(for path: String, in archive: Archive) throws -> Data {
        guard let entry = archive[path] else { throw ContactImportError.unreadableFile }
        var result = Data()
        _ = try archive.extract(entry) { result.append($0) }
        return result
    }

    private static func normalizedWorksheetPath(_ target: String) -> String {
        let path = target.hasPrefix("/") ? String(target.dropFirst()) : (target.hasPrefix("xl/") ? target : "xl/\(target)")
        var components: [Substring] = []
        for component in path.split(separator: "/") {
            switch component {
            case ".": continue
            case "..": if !components.isEmpty { components.removeLast() }
            default: components.append(component)
            }
        }
        return components.joined(separator: "/")
    }

    private static func rowsWithISODateStrings(_ rows: [[String]], date1904: Bool) -> [[String]] {
        guard let headerRow = rows.prefix(10).first(where: { row in
            row.contains {
                $0.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare("Name") == .orderedSame
            }
        }),
              let dateColumn = headerRow.firstIndex(where: {
                  $0.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare("Last contacted") == .orderedSame
              }) else {
            return rows
        }
        return rows.map { row in
            guard row.indices.contains(dateColumn),
                  let serial = Double(row[dateColumn]),
                  let date = excelDate(serial, date1904: date1904) else {
                return row
            }
            var converted = row
            converted[dateColumn] = isoDate(date)
            return converted
        }
    }

    fileprivate static func columnIndex(_ reference: String) -> Int? {
        let letters = reference.prefix { $0.isLetter }
        guard !letters.isEmpty else { return nil }
        return letters.uppercased().unicodeScalars.reduce(0) { value, scalar in
            value * 26 + Int(scalar.value - 64)
        } - 1
    }

    private static func excelDate(_ serial: Double, date1904: Bool) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let epoch = date1904
            ? DateComponents(year: 1904, month: 1, day: 1)
            : DateComponents(year: 1899, month: 12, day: 30)
        guard let base = calendar.date(from: epoch) else { return nil }
        return calendar.date(byAdding: .second, value: Int((serial * 86_400).rounded()), to: base)
    }

    private static func isoDate(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year ?? 0, components.month ?? 0, components.day ?? 0)
    }

    fileprivate static func localName(_ elementName: String) -> Substring {
        elementName.split(separator: ":").last ?? elementName[...]
    }
}

private struct WorkbookMetadata {
    let worksheetPath: String
    let date1904: Bool
}

private final class WorkbookPropertiesParser: NSObject, XMLParserDelegate {
    private(set) var date1904 = false
    private(set) var firstSheetRelationshipID: String?

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        switch XLSXContactImporter.localName(elementName) {
        case "workbookPr":
            date1904 = attributeDict["date1904"] == "1" || attributeDict["date1904"]?.lowercased() == "true"
        case "sheet" where firstSheetRelationshipID == nil:
            firstSheetRelationshipID = attributeDict["r:id"] ?? attributeDict["id"]
        default:
            break
        }
    }
}

private final class WorksheetRelationshipParser: NSObject, XMLParserDelegate {
    private let relationshipID: String
    private(set) var target: String?

    init(relationshipID: String) {
        self.relationshipID = relationshipID
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        guard XLSXContactImporter.localName(elementName) == "Relationship",
              attributeDict["Id"] == relationshipID,
              attributeDict["Type"]?.hasSuffix("/worksheet") == true else {
            return
        }
        target = attributeDict["Target"]
    }
}

private final class SharedStringsParser: NSObject, XMLParserDelegate {
    private(set) var strings: [String] = []
    private var currentString: String?
    private var isReadingText = false

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        switch XLSXContactImporter.localName(elementName) {
        case "si":
            currentString = ""
        case "t" where currentString != nil:
            isReadingText = true
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if isReadingText {
            currentString?.append(string)
        }
    }

    func parser(_ parser: XMLParser, foundCDATA data: Data) {
        if isReadingText, let string = String(data: data, encoding: .utf8) {
            currentString?.append(string)
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        switch XLSXContactImporter.localName(elementName) {
        case "t":
            isReadingText = false
        case "si":
            strings.append(currentString ?? "")
            currentString = nil
        default:
            break
        }
    }
}

private final class WorksheetParser: NSObject, XMLParserDelegate {
    private struct Cell {
        let reference: String
        let type: String?
        var text = ""
    }

    private let sharedStrings: [String]
    private(set) var rows: [[String]] = []
    private var currentRow: [Int: String]?
    private var currentCell: Cell?
    private var isReadingText = false

    init(sharedStrings: [String]) {
        self.sharedStrings = sharedStrings
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        switch XLSXContactImporter.localName(elementName) {
        case "row":
            currentRow = [:]
        case "c":
            currentCell = Cell(reference: attributeDict["r"] ?? "", type: attributeDict["t"])
        case "v" where currentCell != nil, "t" where currentCell != nil:
            isReadingText = true
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if isReadingText {
            currentCell?.text.append(string)
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        switch XLSXContactImporter.localName(elementName) {
        case "v", "t":
            isReadingText = false
        case "c":
            if let cell = currentCell,
               let column = XLSXContactImporter.columnIndex(cell.reference) {
                currentRow?[column] = resolve(cell)
            }
            currentCell = nil
        case "row":
            if let currentRow, let lastColumn = currentRow.keys.max() {
                rows.append((0...lastColumn).map { currentRow[$0] ?? "" })
            } else {
                rows.append([])
            }
            currentRow = nil
        default:
            break
        }
    }

    private func resolve(_ cell: Cell) -> String {
        guard cell.type == "s", let index = Int(cell.text), sharedStrings.indices.contains(index) else {
            return cell.text
        }
        return sharedStrings[index]
    }
}
