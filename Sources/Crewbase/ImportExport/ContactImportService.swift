import Foundation

struct ImportSummary: Equatable {
    var imported: Int
    var skippedDuplicates: Int
    var skippedInvalid: Int
    var warnings: [String]
}

@MainActor
final class ContactImportService {
    private let contacts: ContactRepository
    private let styles: StyleRepository
    private let dateProvider: DateProvider
    private let xlsxImporter: ContactImporting
    private let csvImporter: ContactImporting

    init(
        contacts: ContactRepository,
        styles: StyleRepository,
        dateProvider: DateProvider,
        calendar: Calendar,
        xlsxImporter: ContactImporting? = nil,
        csvImporter: ContactImporting? = nil
    ) {
        self.contacts = contacts
        self.styles = styles
        self.dateProvider = dateProvider
        self.xlsxImporter = xlsxImporter ?? XLSXContactImporter(calendar: calendar)
        self.csvImporter = csvImporter ?? CSVContactImporter(calendar: calendar)
    }

    func importFile(at url: URL) throws -> ImportSummary {
        let importer: ContactImporting
        switch url.pathExtension.lowercased() {
        case "xlsx": importer = xlsxImporter
        case "csv": importer = csvImporter
        default: throw ContactImportError.unsupportedFile
        }
        let incoming = try importer.importContacts(from: url)
        var existingNames = Set(try contacts.fetchAll().map { Self.nameKey($0.name) })
        var knownStyles = Dictionary(uniqueKeysWithValues: try styles.fetchAll().map { ($0.name.lowercased(), $0.name) })
        var imported = 0
        var skippedDuplicates = 0
        var skippedInvalid = 0
        var warnings: [String] = []
        let now = dateProvider.now()

        for item in incoming {
            if let warning = item.warning { warnings.append("\(item.name): \(warning)") }
            let key = Self.nameKey(item.name)
            guard !key.isEmpty else {
                skippedInvalid += 1
                continue
            }
            guard !existingNames.contains(key) else {
                skippedDuplicates += 1
                continue
            }
            guard item.draft.validationError(now: now) == nil else {
                skippedInvalid += 1
                continue
            }
            var draft = item.draft
            var normalizedStyles: [String] = []
            var seenStyles = Set<String>()
            for style in draft.styles {
                let style = style.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !style.isEmpty else { continue }
                let key = style.folding(options: .caseInsensitive, locale: .current)
                guard seenStyles.insert(key).inserted else { continue }
                if let knownStyle = knownStyles[style.lowercased()] {
                    normalizedStyles.append(knownStyle)
                } else {
                    try styles.create(name: style)
                    knownStyles[style.lowercased()] = style
                    normalizedStyles.append(style)
                }
            }
            draft.styles = normalizedStyles
            _ = try contacts.insert(draft, createdAt: now)
            imported += 1
            existingNames.insert(key)
        }
        return ImportSummary(
            imported: imported,
            skippedDuplicates: skippedDuplicates,
            skippedInvalid: skippedInvalid,
            warnings: warnings
        )
    }

    private static func nameKey(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }
}
