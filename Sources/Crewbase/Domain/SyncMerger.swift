import Foundation

enum SyncMerger {
    static func merge(_ first: SyncSnapshot, _ second: SyncSnapshot) -> SyncSnapshot {
        if first == second { return first }

        var contacts = Dictionary<UUID, SyncContact>()
        for contact in first.contacts + second.contacts {
            if let existing = contacts[contact.id] {
                contacts[contact.id] = newer(existing, contact)
            } else {
                contacts[contact.id] = contact
            }
        }

        var deletions = Dictionary<UUID, SyncDeletedContact>()
        for deletion in first.deletedContacts + second.deletedContacts {
            if let existing = deletions[deletion.id] {
                if deletion.deletedAt > existing.deletedAt {
                    deletions[deletion.id] = deletion
                }
            } else {
                deletions[deletion.id] = deletion
            }
        }

        resolveDeletions(contacts: &contacts, deletions: &deletions)
        collapseSameNames(contacts: &contacts, deletions: &deletions)
        resolveDeletions(contacts: &contacts, deletions: &deletions)

        var styles = newer(first.styles, second.styles)
        appendMissingStyles(to: &styles.names, usedBy: contacts.values)

        let metadata = preferredMetadata(first, second)
        return SyncSnapshot(
            formatVersion: max(first.formatVersion, second.formatVersion),
            writtenAt: metadata.writtenAt,
            writtenBy: metadata.writtenBy,
            contacts: contacts.values.sorted { $0.id.uuidString < $1.id.uuidString },
            deletedContacts: deletions.values.sorted { $0.id.uuidString < $1.id.uuidString },
            styles: styles,
            followUpPolicy: newer(first.followUpPolicy, second.followUpPolicy)
        )
    }

    private static func newer(_ first: SyncContact, _ second: SyncContact) -> SyncContact {
        if first.updatedAt != second.updatedAt {
            return first.updatedAt > second.updatedAt ? first : second
        }
        return stableKey(first) <= stableKey(second) ? first : second
    }

    private static func newer(_ first: SyncStyles, _ second: SyncStyles) -> SyncStyles {
        if first.updatedAt != second.updatedAt {
            return first.updatedAt > second.updatedAt ? first : second
        }
        return stableKey(first) <= stableKey(second) ? first : second
    }

    private static func newer(
        _ first: SyncFollowUpPolicy,
        _ second: SyncFollowUpPolicy
    ) -> SyncFollowUpPolicy {
        if first.updatedAt != second.updatedAt {
            return first.updatedAt > second.updatedAt ? first : second
        }
        return stableKey(first) <= stableKey(second) ? first : second
    }

    private static func preferredMetadata(
        _ first: SyncSnapshot,
        _ second: SyncSnapshot
    ) -> (writtenAt: Date, writtenBy: String) {
        if first.writtenAt != second.writtenAt {
            let preferred = first.writtenAt > second.writtenAt ? first : second
            return (preferred.writtenAt, preferred.writtenBy)
        }
        let writer = min(first.writtenBy, second.writtenBy)
        return (first.writtenAt, writer)
    }

    private static func resolveDeletions(
        contacts: inout [UUID: SyncContact],
        deletions: inout [UUID: SyncDeletedContact]
    ) {
        for id in Array(contacts.keys) {
            guard let contact = contacts[id], let deletion = deletions[id] else { continue }
            if deletion.deletedAt >= contact.updatedAt {
                contacts.removeValue(forKey: id)
            } else {
                deletions.removeValue(forKey: id)
            }
        }
    }

    private static func collapseSameNames(
        contacts: inout [UUID: SyncContact],
        deletions: inout [UUID: SyncDeletedContact]
    ) {
        let groups = Dictionary(grouping: contacts.values) { contact in
            contact.name.trimmingCharacters(in: .whitespacesAndNewlines)
                .folding(
                    options: [.caseInsensitive, .diacriticInsensitive],
                    locale: Locale(identifier: "en_US_POSIX")
                )
        }

        for (name, group) in groups where !name.isEmpty && group.count > 1 {
            let orderedByCreation = group.sorted {
                if $0.createdAt != $1.createdAt {
                    return $0.createdAt < $1.createdAt
                }
                return $0.id.uuidString < $1.id.uuidString
            }
            guard let survivor = orderedByCreation.first else { continue }
            let winningFields = group.reduce(survivor, newer)
            let latestUpdate = group.map(\.updatedAt).max() ?? survivor.updatedAt
            var mergedContact = winningFields
            mergedContact.id = survivor.id
            mergedContact.createdAt = survivor.createdAt
            mergedContact.updatedAt = latestUpdate

            for contact in group {
                contacts.removeValue(forKey: contact.id)
                guard contact.id != survivor.id else { continue }
                deletions[contact.id] = SyncDeletedContact(id: contact.id, deletedAt: latestUpdate)
            }
            contacts[survivor.id] = mergedContact
        }
    }

    private static func appendMissingStyles(
        to names: inout [String],
        usedBy contacts: Dictionary<UUID, SyncContact>.Values
    ) {
        var known = Set(names.map(styleKey))
        for contact in contacts.sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            for style in contact.styles {
                let trimmed = style.trimmingCharacters(in: .whitespacesAndNewlines)
                let key = styleKey(trimmed)
                guard !trimmed.isEmpty, known.insert(key).inserted else { continue }
                names.append(trimmed)
            }
        }
    }

    private static func styleKey(_ name: String) -> String {
        name.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
    }

    private static func stableKey<Value: Encodable>(_ value: Value) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(ISO8601.string(from: date))
        }
        guard let data = try? encoder.encode(value) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}

enum ISO8601 {
    static func string(from date: Date) -> String {
        let interval = date.timeIntervalSince1970
        var seconds = floor(interval)
        var nanoseconds = Int64(((interval - seconds) * 1_000_000_000).rounded())
        if nanoseconds == 1_000_000_000 {
            seconds += 1
            nanoseconds = 0
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        let wholeSecond = formatter.string(from: Date(timeIntervalSince1970: seconds))
        let fraction = String(format: "%09lld", nanoseconds)
        return wholeSecond.replacingOccurrences(of: "Z", with: ".\(fraction)Z")
    }

    static func date(from string: String) -> Date? {
        guard let decimal = string.lastIndex(of: ".") else {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime]
            return formatter.date(from: string)
        }
        let timeStart = string.firstIndex(of: "T") ?? string.startIndex
        let timezoneStart = string[timeStart...].firstIndex(where: { $0 == "Z" || $0 == "+" || $0 == "-" })
        guard let timezoneStart else { return nil }
        let fractionalDigits = string[string.index(after: decimal)..<timezoneStart]
        guard !fractionalDigits.isEmpty,
              fractionalDigits.allSatisfy(\.isNumber),
              let fraction = Double("0." + String(fractionalDigits)) else { return nil }
        let base = String(string[..<decimal]) + String(string[timezoneStart...])
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        guard let wholeSecond = formatter.date(from: base) else { return nil }
        return wholeSecond.addingTimeInterval(fraction)
    }
}
