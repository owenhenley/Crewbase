import SwiftData

enum CrewbaseMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [CrewbaseSchemaV1.self, CrewbaseSchemaV2.self, CrewbaseSchemaV3.self, CrewbaseSchemaV4.self, CrewbaseSchemaV5.self]
    }

    static var stages: [MigrationStage] {
        [
            .custom(
                fromVersion: CrewbaseSchemaV1.self,
                toVersion: CrewbaseSchemaV2.self,
                willMigrate: nil,
                didMigrate: { context in
                    let contacts = try context.fetch(FetchDescriptor<CrewbaseSchemaV2.Contact>())
                    for contact in contacts {
                        contact.styles = contact.legacyStyleForMigration.map { [$0] } ?? []
                        contact.legacyStyleForMigration = nil
                    }
                    try context.save()
                }
            ),
            .custom(
                fromVersion: CrewbaseSchemaV2.self,
                toVersion: CrewbaseSchemaV3.self,
                willMigrate: nil,
                didMigrate: { context in
                    let contacts = try context.fetch(FetchDescriptor<CrewbaseSchemaV3.Contact>())
                    for contact in contacts {
                        contact.updatedAt = max(contact.createdAt, contact.lastContacted ?? contact.createdAt)
                    }
                    try context.save()
                }
            ),
            .lightweight(
                fromVersion: CrewbaseSchemaV3.self,
                toVersion: CrewbaseSchemaV4.self
            ),
            .lightweight(
                fromVersion: CrewbaseSchemaV4.self,
                toVersion: CrewbaseSchemaV5.self
            ),
        ]
    }
}
