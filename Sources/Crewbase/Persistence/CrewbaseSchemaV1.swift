import Foundation
import SwiftData

enum CrewbaseSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] { [Contact.self, Style.self] }

    @Model
    final class Contact {
        @Attribute(.unique) var id: UUID
        var name: String
        var instagramHandle: String?
        var email: String?
        var phone: String?
        var style: String?
        var priorityRaw: String
        var lastContacted: Date?
        var createdAt: Date

        init(
            id: UUID = UUID(),
            name: String,
            instagramHandle: String? = nil,
            email: String? = nil,
            phone: String? = nil,
            style: String? = nil,
            priority: Priority = .medium,
            lastContacted: Date? = nil,
            createdAt: Date = .now
        ) {
            self.id = id
            self.name = name
            self.instagramHandle = instagramHandle
            self.email = email
            self.phone = phone
            self.style = style
            priorityRaw = priority.rawValue
            self.lastContacted = lastContacted
            self.createdAt = createdAt
        }

        var priority: Priority {
            Priority.parse(priorityRaw) ?? .medium
        }
    }

    @Model
    final class Style {
        @Attribute(.unique) var name: String
        var sortOrder: Int

        init(name: String, sortOrder: Int) {
            self.name = name
            self.sortOrder = sortOrder
        }
    }
}
