import Foundation
import SwiftData

enum CrewbaseSchemaV5: VersionedSchema {
    static let versionIdentifier = Schema.Version(5, 0, 0)
    static var models: [any PersistentModel.Type] { [Contact.self, Style.self, DeletedContact.self] }

    @Model
    final class Contact {
        @Attribute(.unique) var id: UUID
        var name: String
        var instagramHandle: String?
        var email: String?
        var phone: String?
        var styles: [String] = []
        var priorityRaw: String
        var lastContacted: Date?
        var createdAt: Date
        var updatedAt: Date = Date.distantPast
        @Attribute(.externalStorage) var profilePhotoData: Data?
        var profilePhotoAttemptedAt: Date?

        init(
            id: UUID = UUID(),
            name: String,
            instagramHandle: String? = nil,
            email: String? = nil,
            phone: String? = nil,
            styles: [String] = [],
            priority: Priority = .medium,
            lastContacted: Date? = nil,
            createdAt: Date = .now,
            updatedAt: Date? = nil,
            profilePhotoData: Data? = nil,
            profilePhotoAttemptedAt: Date? = nil
        ) {
            self.id = id
            self.name = name
            self.instagramHandle = instagramHandle
            self.email = email
            self.phone = phone
            self.styles = styles
            priorityRaw = priority.rawValue
            self.lastContacted = lastContacted
            self.createdAt = createdAt
            self.updatedAt = updatedAt ?? max(createdAt, lastContacted ?? createdAt)
            self.profilePhotoData = profilePhotoData
            self.profilePhotoAttemptedAt = profilePhotoAttemptedAt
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

    @Model
    final class DeletedContact {
        @Attribute(.unique) var id: UUID
        var deletedAt: Date
        @Attribute(.externalStorage) var snapshotData: Data?

        init(id: UUID, deletedAt: Date, snapshotData: Data? = nil) {
            self.id = id
            self.deletedAt = deletedAt
            self.snapshotData = snapshotData
        }
    }
}
