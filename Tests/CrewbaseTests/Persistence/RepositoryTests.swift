import Foundation
import SwiftData
import Testing
@testable import Crewbase

@Suite @MainActor struct ContactRepositoryTests {
    @Test func fileStorePersistsContactsAcrossEnvironments() throws {
        let fileManager = FileManager.default
        let temporaryDirectory = fileManager.temporaryDirectory
            .appendingPathComponent("CrewbaseTests-\(UUID())", isDirectory: true)
        defer { try? fileManager.removeItem(at: temporaryDirectory) }
        let storeURL = temporaryDirectory.appendingPathComponent("Crewbase.store")
        let dateProvider = FixedDateProvider()
        let calendar = fixedTestCalendar()

        do {
            let firstEnvironment = try AppEnvironment(
                storeURL: storeURL,
                settingsStore: InMemorySettingsStore(),
                dateProvider: dateProvider,
                urlOpener: RecordingURLOpener(),
                badge: RecordingBadgePresenter(),
                calendar: calendar
            )
            _ = try firstEnvironment.contacts.insert(
                ContactDraft(name: "Persistent Contact", styles: ["Outdoor"]),
                createdAt: dateProvider.now()
            )

            let secondEnvironment = try AppEnvironment(
                storeURL: storeURL,
                settingsStore: InMemorySettingsStore(),
                dateProvider: dateProvider,
                urlOpener: RecordingURLOpener(),
                badge: RecordingBadgePresenter(),
                calendar: calendar
            )

            let persistedContact = try #require(
                secondEnvironment.contacts.fetchAll().first(where: { $0.name == "Persistent Contact" })
            )
            #expect(persistedContact.styles == ["Outdoor"])
        }
    }

    @Test func migratesV1StylesToV2Arrays() throws {
        let fileManager = FileManager.default
        let temporaryDirectory = fileManager.temporaryDirectory
            .appendingPathComponent("CrewbaseMigrationTests-\(UUID())", isDirectory: true)
        try fileManager.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: temporaryDirectory) }
        let storeURL = temporaryDirectory.appendingPathComponent("Crewbase.store")

        func createV1Store() throws {
            let schema = Schema(versionedSchema: CrewbaseSchemaV1.self)
            let container = try ModelContainer(
                for: schema,
                configurations: [ModelConfiguration(url: storeURL)]
            )
            let context = ModelContext(container)
            context.insert(CrewbaseSchemaV1.Contact(name: "Styled", style: "Outdoor"))
            context.insert(CrewbaseSchemaV1.Contact(name: "No Style", style: nil))
            try context.save()
        }

        try createV1Store()
        let environment = try AppEnvironment(
            storeURL: storeURL,
            settingsStore: InMemorySettingsStore(),
            dateProvider: FixedDateProvider(),
            urlOpener: RecordingURLOpener(),
            badge: RecordingBadgePresenter(),
            calendar: fixedTestCalendar()
        )
        let migrated = Dictionary(
            uniqueKeysWithValues: try environment.contacts.fetchAll().map { ($0.name, $0.styles) }
        )
        #expect(migrated["Styled"] == ["Outdoor"])
        #expect(migrated["No Style"] == [])
    }

    @Test func migratesV2UpdatedAtToTheLatestCreationOrContactDate() throws {
        let fileManager = FileManager.default
        let temporaryDirectory = fileManager.temporaryDirectory
            .appendingPathComponent("CrewbaseV2MigrationTests-\(UUID())", isDirectory: true)
        try fileManager.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: temporaryDirectory) }
        let storeURL = temporaryDirectory.appendingPathComponent("Crewbase.store")
        let createdAt = testDate(2025, 4, 1)
        let lastContacted = testDate(2025, 4, 3)

        func createV2Store() throws {
            let schema = Schema(versionedSchema: CrewbaseSchemaV2.self)
            let container = try ModelContainer(
                for: schema,
                configurations: [ModelConfiguration(url: storeURL)]
            )
            let context = ModelContext(container)
            context.insert(CrewbaseSchemaV2.Contact(name: "Created", createdAt: createdAt))
            context.insert(CrewbaseSchemaV2.Contact(
                name: "Contacted",
                lastContacted: lastContacted,
                createdAt: createdAt
            ))
            try context.save()
        }

        try createV2Store()
        let environment = try AppEnvironment(
            storeURL: storeURL,
            settingsStore: InMemorySettingsStore(),
            dateProvider: FixedDateProvider(testDate(2026, 12, 22)),
            urlOpener: RecordingURLOpener(),
            badge: RecordingBadgePresenter(),
            calendar: fixedTestCalendar()
        )
        let migrated = Dictionary(
            uniqueKeysWithValues: try environment.contacts.fetchAll().map { ($0.name, $0.updatedAt) }
        )

        #expect(migrated["Created"] == createdAt)
        #expect(migrated["Contacted"] == lastContacted)
    }

    @Test func migratesV3StoreAndAddsEmptyProfilePhotoFields() throws {
        let fileManager = FileManager.default
        let temporaryDirectory = fileManager.temporaryDirectory
            .appendingPathComponent("CrewbaseV3MigrationTests-\(UUID())", isDirectory: true)
        try fileManager.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: temporaryDirectory) }
        let storeURL = temporaryDirectory.appendingPathComponent("Crewbase.store")

        do {
            let schema = Schema(versionedSchema: CrewbaseSchemaV3.self)
            let container = try ModelContainer(
                for: schema,
                configurations: [ModelConfiguration(url: storeURL)]
            )
            let context = ModelContext(container)
            context.insert(CrewbaseSchemaV3.Contact(
                name: "Legacy",
                instagramHandle: "legacy.handle",
                styles: ["Outdoor"]
            ))
            try context.save()
        }

        let environment = try AppEnvironment(
            storeURL: storeURL,
            settingsStore: InMemorySettingsStore(),
            dateProvider: FixedDateProvider(),
            urlOpener: RecordingURLOpener(),
            badge: RecordingBadgePresenter(),
            calendar: fixedTestCalendar()
        )
        let migrated = try #require(environment.contacts.fetchAll().first)
        #expect(migrated.name == "Legacy")
        #expect(migrated.instagramHandle == "legacy.handle")
        #expect(migrated.styles == ["Outdoor"])
        #expect(migrated.profilePhotoData == nil)
        #expect(migrated.profilePhotoAttemptedAt == nil)
    }

    @Test func updatesAnExistingContact() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(name: "Before", styles: ["Outdoor"])

        try context.environment.contacts.update(
            ContactDraft(name: "After", styles: ["Bike"], priority: .high),
            id: contact.id
        )
        let saved = try #require(context.environment.contacts.fetchAll().first)
        #expect(saved.name == "After")
        #expect(saved.styles == ["Bike"])
        #expect(saved.priority == .high)
    }

    @Test func insertAndUpdateNormalizeMultipleStyles() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(
            name: "Crew",
            styles: [" Outdoor ", "", "OUTDOOR", "Bike", " bike ", "Social"]
        )
        #expect(contact.styles == ["Outdoor", "Bike", "Social"])

        try context.environment.contacts.update(
            ContactDraft(name: "Crew", styles: [" Social ", "social", "Photography"]),
            id: contact.id
        )
        #expect(try context.environment.contacts.fetchAll().first?.styles == ["Social", "Photography"])
    }

    @Test func deletesAnExistingContact() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(name: "Delete Me")
        try context.environment.contacts.delete(id: contact.id)
        #expect(try context.environment.contacts.fetchAll().isEmpty)
    }

    @Test func deleteStoresARestorableSnapshotAndRestoreBringsTheContactBack() throws {
        let context = try CrewbaseTestContext(now: testDate(2026, 5, 1))
        let contact = try context.insert(
            name: "Snapshot Contact",
            handle: "@snapshot.handle",
            email: "snapshot@example.com",
            phone: "+44 123",
            styles: ["Outdoor"],
            priority: .high,
            lastContacted: testDate(2026, 4, 20)
        )
        let imageData = Data([1, 2, 3])
        try context.environment.contacts.setProfilePhoto(
            imageData,
            attemptedAt: testDate(2026, 5, 1),
            id: contact.id
        )

        context.dateProvider.instant = testDate(2026, 5, 2)
        try context.environment.contacts.delete(id: contact.id)
        #expect(try context.environment.contacts.fetchAll().isEmpty)

        context.dateProvider.instant = testDate(2026, 5, 3)
        try context.environment.contacts.restoreDeleted(id: contact.id)

        let restored = try #require(context.environment.contacts.fetchAll().first)
        #expect(restored.id == contact.id)
        #expect(restored.name == "Snapshot Contact")
        #expect(restored.instagramHandle == "snapshot.handle")
        #expect(restored.email == "snapshot@example.com")
        #expect(restored.phone == "+44 123")
        #expect(restored.styles == ["Outdoor"])
        #expect(restored.priority == .high)
        #expect(restored.lastContacted == testDate(2026, 4, 20))
        #expect(restored.profilePhotoData == imageData)
        #expect(restored.updatedAt == testDate(2026, 5, 3))
        #expect(try context.environment.contacts.fetchDeleted().isEmpty)
    }

    @Test func marksAnExistingContactAtTheInjectedInstant() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(name: "Crew")
        let contactedAt = testDate(2026, 12, 21)

        try context.environment.contacts.markContacted(id: contact.id, now: contactedAt)
        #expect(try context.environment.contacts.fetchAll().first?.lastContacted == contactedAt)
    }

    @Test func everyLocalContactMutationUpdatesTimestampAndDeleteRecordsATombstone() throws {
        let context = try CrewbaseTestContext(now: testDate(2026, 5, 1))
        let contact = try context.insert(name: "Crew")
        #expect(contact.updatedAt == testDate(2026, 5, 1))

        context.dateProvider.instant = testDate(2026, 5, 2)
        try context.environment.contacts.update(ContactDraft(name: "Updated"), id: contact.id)
        #expect(try context.environment.contacts.fetchAll().first?.updatedAt == testDate(2026, 5, 2))

        context.dateProvider.instant = testDate(2026, 5, 3)
        try context.environment.contacts.setPriority(id: contact.id, priority: .high)
        #expect(try context.environment.contacts.fetchAll().first?.updatedAt == testDate(2026, 5, 3))

        let contactedAt = testDate(2026, 5, 4)
        try context.environment.contacts.markContacted(id: contact.id, now: contactedAt)
        #expect(try context.environment.contacts.fetchAll().first?.updatedAt == contactedAt)

        context.dateProvider.instant = testDate(2026, 5, 5)
        try context.environment.contacts.delete(id: contact.id)
        #expect(try context.environment.contacts.fetchDeleted().map(\.deletedAt) == [testDate(2026, 5, 5)])
    }

    @Test func applyingRemoteContactKeepsItsTimestamp() throws {
        let context = try CrewbaseTestContext(now: testDate(2026, 6, 1))
        let id = UUID()
        let remoteUpdatedAt = testDate(2026, 5, 1)
        let remote = SyncContact(
            id: id,
            name: "Remote",
            instagramHandle: "@remote.example",
            email: nil,
            phone: nil,
            styles: ["Outdoor"],
            priority: .high,
            lastContacted: nil,
            createdAt: testDate(2026, 4, 1),
            updatedAt: remoteUpdatedAt
        )

        try context.environment.contacts.upsert(remote)

        let saved = try #require(context.environment.contacts.fetchAll().first)
        #expect(saved.id == id)
        #expect(saved.name == "Remote")
        #expect(saved.updatedAt == remoteUpdatedAt)

        let deletedAt = testDate(2026, 5, 2)
        #expect(deletedAt >= saved.updatedAt)
        try context.environment.contacts.applyDeletion(
            SyncDeletedContact(id: id, deletedAt: deletedAt)
        )
        #expect(try context.environment.contacts.fetchAll().isEmpty)
        #expect(try context.environment.contacts.fetchDeleted().first?.deletedAt == deletedAt)
    }


    @Test func updateOfUnknownIDThrowsNotFound() throws {
        let context = try CrewbaseTestContext()
        #expect(throws: RepositoryError.notFound) {
            try context.environment.contacts.update(ContactDraft(name: "Missing"), id: UUID())
        }
    }

    @Test func markContactedOfUnknownIDThrowsNotFound() throws {
        let context = try CrewbaseTestContext()
        #expect(throws: RepositoryError.notFound) {
            try context.environment.contacts.markContacted(id: UUID(), now: context.dateProvider.now())
        }
    }

    @Test func setPriorityPersistsAndUnknownIDThrowsNotFound() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(name: "Priority Contact", priority: .high)

        try context.environment.contacts.setPriority(id: contact.id, priority: .low)
        #expect(try context.environment.contacts.fetchAll().first?.priority == .low)
        #expect(throws: RepositoryError.notFound) {
            try context.environment.contacts.setPriority(id: UUID(), priority: .medium)
        }
    }

    @Test func setLastContactedPersistsClearsAndUnknownIDThrowsNotFound() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(name: "Date Contact")
        let contactedAt = testDate(2026, 12, 1)
        context.dateProvider.instant = testDate(2026, 12, 2)

        try context.environment.contacts.setLastContacted(id: contact.id, date: contactedAt)
        let saved = try #require(context.environment.contacts.fetchAll().first)
        #expect(saved.lastContacted == contactedAt)
        #expect(saved.updatedAt == testDate(2026, 12, 2))

        try context.environment.contacts.setLastContacted(id: contact.id, date: nil)
        #expect(try context.environment.contacts.fetchAll().first?.lastContacted == nil)
        #expect(throws: RepositoryError.notFound) {
            try context.environment.contacts.setLastContacted(id: UUID(), date: contactedAt)
        }
    }

    @Test func setProfilePhotoStoresTheImageWithoutChangingTheContactEditTimestamp() throws {
        let context = try CrewbaseTestContext(now: testDate(2026, 5, 1))
        let contact = try context.insert(name: "Photo Contact", handle: "photo.handle")
        let imageData = Data([1, 2, 3, 4])
        let attemptedAt = testDate(2026, 5, 3)

        try context.environment.contacts.setProfilePhoto(imageData, attemptedAt: attemptedAt, id: contact.id)

        let saved = try #require(context.environment.contacts.fetchAll().first)
        #expect(saved.profilePhotoData == imageData)
        #expect(saved.profilePhotoAttemptedAt == attemptedAt)
        #expect(saved.updatedAt == testDate(2026, 5, 1))
        #expect(throws: RepositoryError.notFound) {
            try context.environment.contacts.setProfilePhoto(nil, attemptedAt: attemptedAt, id: UUID())
        }
    }

    @Test func deleteOfUnknownIDRemainsANoop() throws {
        let context = try CrewbaseTestContext()
        try context.environment.contacts.delete(id: UUID())
        #expect(try context.environment.contacts.fetchAll().isEmpty)
        #expect(RepositoryError.notFound.errorDescription == "The contact no longer exists.")
    }

    @Test func remoteUpsertResurrectsAContactAndClearsItsTombstone() throws {
        let context = try CrewbaseTestContext(now: testDate(2026, 5, 1))
        let contact = try context.insert(name: "Crew")
        try context.environment.contacts.delete(id: contact.id)
        #expect(try context.environment.contacts.fetchDeleted().map(\.id) == [contact.id])

        let updatedAt = testDate(2026, 5, 2)
        try context.environment.contacts.upsert(SyncContact(
            id: contact.id,
            name: "Restored",
            instagramHandle: nil,
            email: nil,
            phone: nil,
            styles: [],
            priority: .medium,
            lastContacted: nil,
            createdAt: testDate(2026, 4, 1),
            updatedAt: updatedAt
        ))

        #expect(try context.environment.contacts.fetchAll().map(\.name) == ["Restored"])
        #expect(try context.environment.contacts.fetchAll().first?.updatedAt == updatedAt)
        #expect(try context.environment.contacts.fetchDeleted().isEmpty)
    }

    @Test func applyingAnOlderDeletionKeepsTheNewerTombstone() throws {
        let context = try CrewbaseTestContext()
        let id = UUID()
        let newer = testDate(2026, 5, 3)
        try context.environment.contacts.applyDeletion(SyncDeletedContact(id: id, deletedAt: newer))
        try context.environment.contacts.applyDeletion(
            SyncDeletedContact(id: id, deletedAt: testDate(2026, 5, 2))
        )
        #expect(try context.environment.contacts.fetchDeleted().map(\.deletedAt) == [newer])

        let newest = testDate(2026, 5, 4)
        try context.environment.contacts.applyDeletion(SyncDeletedContact(id: id, deletedAt: newest))
        #expect(try context.environment.contacts.fetchDeleted().map(\.deletedAt) == [newest])
    }

    @Test func unknownStoredPriorityFallsBackToMedium() {
        let contact = Contact(name: "Crew")
        contact.priorityRaw = "Unknown"
        #expect(contact.priority == .medium)
    }
}

@Suite @MainActor struct StyleRepositoryTests {
    @Test func renamingAStyleUpdatesContactsThatUseIt() throws {
        let context = try CrewbaseTestContext()
        try context.environment.styles.create(name: "Test Style")
        let contact = try context.insert(name: "Style Contact", styles: ["Test Style", "Outdoor"])

        context.dateProvider.instant = testDate(2026, 12, 23)
        try context.environment.styles.rename(from: "Test Style", to: "Renamed")
        let updated = try #require(context.environment.contacts.fetchAll().first(where: { $0.id == contact.id }))
        #expect(updated.styles == ["Renamed", "Outdoor"])
        #expect(updated.updatedAt == context.dateProvider.now())
    }

    @Test func deletingAStyleClearsItFromContacts() throws {
        let context = try CrewbaseTestContext()
        try context.environment.styles.create(name: "Test Style")
        let contact = try context.insert(name: "Style Contact", styles: ["Test Style", "Outdoor"])

        context.dateProvider.instant = testDate(2026, 12, 23)
        try context.environment.styles.delete(name: "Test Style")
        let updated = try #require(context.environment.contacts.fetchAll().first(where: { $0.id == contact.id }))
        #expect(updated.styles == ["Outdoor"])
        #expect(updated.updatedAt == context.dateProvider.now())
    }

    @Test func styleRepositoryReordersStyles() throws {
        let context = try CrewbaseTestContext()
        try context.environment.styles.move(from: 0, to: 1)
        #expect(try context.environment.styles.fetchAll().prefix(2).map(\.name) == ["Sports", "Outdoor"])
    }

    @Test func styleSeederDoesNotCreateDuplicateDefaults() throws {
        let context = try CrewbaseTestContext()
        let originalNames = try context.environment.styles.fetchAll().map(\.name)
        try StyleSeeder(repository: context.environment.styles).seedIfNeeded()
        #expect(try context.environment.styles.fetchAll().map(\.name) == originalNames)
    }

    @Test func invalidStyleOperationsDoNotChangeTheCatalog() throws {
        let context = try CrewbaseTestContext()
        let styles = context.environment.styles
        let originalNames = try styles.fetchAll().map(\.name)

        try styles.create(name: "  ")
        try styles.create(name: "outdoor")
        try styles.rename(from: "Outdoor", to: " ")
        try styles.rename(from: "Outdoor", to: "Sports")
        try styles.move(from: -1, to: 0)
        try styles.move(from: 0, to: 99)
        try styles.move(from: 0, to: 0)
        #expect(try styles.fetchAll().map(\.name) == originalNames)
    }
}
