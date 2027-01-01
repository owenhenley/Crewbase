import Foundation

struct SyncContact: Codable, Equatable, Sendable, Identifiable {
    var id: UUID
    var name: String
    var instagramHandle: String?
    var email: String?
    var phone: String?
    var styles: [String]
    var priority: Priority
    var lastContacted: Date?
    var createdAt: Date
    var updatedAt: Date
}

struct SyncDeletedContact: Codable, Equatable, Sendable, Identifiable {
    var id: UUID
    var deletedAt: Date
}

struct SyncStyles: Codable, Equatable, Sendable {
    var names: [String]
    var updatedAt: Date
}

struct SyncFollowUpPolicy: Codable, Equatable, Sendable {
    var high: Int
    var medium: Int
    var low: Int
    var updatedAt: Date

    var policy: FollowUpPolicy {
        FollowUpPolicy(high: high, medium: medium, low: low)
    }

    init(policy: FollowUpPolicy, updatedAt: Date) {
        high = policy.high
        medium = policy.medium
        low = policy.low
        self.updatedAt = updatedAt
    }

    init(high: Int, medium: Int, low: Int, updatedAt: Date) {
        self.high = high
        self.medium = medium
        self.low = low
        self.updatedAt = updatedAt
    }
}

struct SyncSnapshot: Codable, Equatable, Sendable {
    static let currentFormatVersion = 1

    var formatVersion: Int
    var writtenAt: Date
    var writtenBy: String
    var contacts: [SyncContact]
    var deletedContacts: [SyncDeletedContact]
    var styles: SyncStyles
    var followUpPolicy: SyncFollowUpPolicy

    func hasSameContent(as other: SyncSnapshot) -> Bool {
        formatVersion == other.formatVersion
            && contacts == other.contacts
            && deletedContacts == other.deletedContacts
            && styles == other.styles
            && followUpPolicy == other.followUpPolicy
    }

    func canonicalizingDates() -> SyncSnapshot {
        func rounded(_ date: Date) -> Date {
            Date(timeIntervalSince1970: (date.timeIntervalSince1970 * 1000).rounded() / 1000)
        }
        var copy = self
        copy.writtenAt = rounded(writtenAt)
        copy.contacts = contacts.map { contact in
            var contact = contact
            contact.createdAt = rounded(contact.createdAt)
            contact.updatedAt = rounded(contact.updatedAt)
            contact.lastContacted = contact.lastContacted.map(rounded)
            return contact
        }
        copy.deletedContacts = deletedContacts.map { deletion in
            var deletion = deletion
            deletion.deletedAt = rounded(deletion.deletedAt)
            return deletion
        }
        copy.styles.updatedAt = rounded(styles.updatedAt)
        copy.followUpPolicy.updatedAt = rounded(followUpPolicy.updatedAt)
        return copy
    }
}
