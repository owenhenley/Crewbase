import Foundation
import SwiftData

enum RepositoryError: Error, Equatable, LocalizedError {
    case notFound

    var errorDescription: String? {
        switch self {
        case .notFound: "The contact no longer exists."
        }
    }
}

@MainActor
protocol ContactRepository {
    func fetchAll() throws -> [Contact]
    func observedContacts() -> [Contact]?
    func changes() -> AsyncStream<Void>
    func insert(_ draft: ContactDraft, createdAt: Date) throws -> Contact
    func update(_ draft: ContactDraft, id: UUID) throws
    func setPriority(id: UUID, priority: Priority) throws
    func setLastContacted(id: UUID, date: Date?) throws
    func setProfilePhoto(_ data: Data?, attemptedAt: Date, id: UUID) throws
    func delete(id: UUID) throws
    func markContacted(id: UUID, now: Date) throws
    func fetchDeleted() throws -> [DeletedContact]
    func restoreDeleted(id: UUID) throws
    func upsert(_ contact: SyncContact) throws
    func applyDeletion(_ deletion: SyncDeletedContact) throws
    func pruneDeletions(olderThan date: Date) throws
}

extension ContactRepository {
    func observedContacts() -> [Contact]? { nil }
    func changes() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        continuation.finish()
        return stream
    }
    func fetchDeleted() throws -> [DeletedContact] { [] }
    func restoreDeleted(id: UUID) throws {}
    func upsert(_ contact: SyncContact) throws {}
    func applyDeletion(_ deletion: SyncDeletedContact) throws {}
    func pruneDeletions(olderThan date: Date) throws {}
    func setProfilePhoto(_ data: Data?, attemptedAt: Date, id: UUID) throws {}
}

@MainActor
final class SwiftDataContactRepository: ContactRepository {
    private let context: ModelContext
    private let dateProvider: DateProvider
    private let resultsObserver: ResultsObserver<Contact, Never>
    private let observedChanges: ObservableChangeStream

    init(context: ModelContext, dateProvider: DateProvider = SystemDateProvider()) throws {
        self.context = context
        self.dateProvider = dateProvider
        let resultsObserver = try ResultsObserver<Contact, Never>(modelContext: context)
        self.resultsObserver = resultsObserver
        observedChanges = ObservableChangeStream {
            _ = resultsObserver.results.count
            for contact in resultsObserver.results {
                _ = contact.id
                _ = contact.name
                _ = contact.instagramHandle
                _ = contact.email
                _ = contact.phone
                _ = contact.styles
                _ = contact.priorityRaw
                _ = contact.lastContacted
                _ = contact.createdAt
                _ = contact.updatedAt
                _ = contact.profilePhotoData
                _ = contact.profilePhotoAttemptedAt
            }
        }
    }

    func fetchAll() throws -> [Contact] {
        try context.fetch(FetchDescriptor<Contact>())
    }

    func observedContacts() -> [Contact]? {
        trackObservedResults()
        return (try? context.fetch(FetchDescriptor<Contact>())) ?? Array(resultsObserver.results)
    }

    func changes() -> AsyncStream<Void> {
        observedChanges.stream()
    }

    private func trackObservedResults() {
        _ = resultsObserver.results.count
        for contact in resultsObserver.results {
            _ = contact.id
            _ = contact.name
            _ = contact.instagramHandle
            _ = contact.email
            _ = contact.phone
            _ = contact.styles
            _ = contact.priorityRaw
            _ = contact.lastContacted
            _ = contact.createdAt
            _ = contact.updatedAt
            _ = contact.profilePhotoData
            _ = contact.profilePhotoAttemptedAt
        }
    }

    func insert(_ draft: ContactDraft, createdAt: Date) throws -> Contact {
        let contact = Contact(
            name: draft.name.trimmingCharacters(in: .whitespacesAndNewlines),
            instagramHandle: InstagramHandle(draft.instagramHandle)?.value,
            email: clean(draft.email),
            phone: clean(draft.phone),
            styles: clean(draft.styles),
            priority: draft.priority,
            lastContacted: draft.lastContacted,
            createdAt: createdAt,
            updatedAt: createdAt
        )
        context.insert(contact)
        try context.save()
        return contact
    }

    func update(_ draft: ContactDraft, id: UUID) throws {
        guard let contact = try fetchAll().first(where: { $0.id == id }) else {
            throw RepositoryError.notFound
        }
        contact.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        contact.instagramHandle = InstagramHandle(draft.instagramHandle)?.value
        contact.email = clean(draft.email)
        contact.phone = clean(draft.phone)
        contact.styles = clean(draft.styles)
        contact.priorityRaw = draft.priority.rawValue
        contact.lastContacted = draft.lastContacted
        contact.updatedAt = dateProvider.now()
        try context.save()
    }

    func setPriority(id: UUID, priority: Priority) throws {
        guard let contact = try fetchAll().first(where: { $0.id == id }) else {
            throw RepositoryError.notFound
        }
        contact.priorityRaw = priority.rawValue
        contact.updatedAt = dateProvider.now()
        try context.save()
    }

    func setLastContacted(id: UUID, date: Date?) throws {
        guard let contact = try fetchAll().first(where: { $0.id == id }) else {
            throw RepositoryError.notFound
        }
        contact.lastContacted = date
        contact.updatedAt = dateProvider.now()
        try context.save()
    }

    func setProfilePhoto(_ data: Data?, attemptedAt: Date, id: UUID) throws {
        guard let contact = try fetchAll().first(where: { $0.id == id }) else {
            throw RepositoryError.notFound
        }
        contact.profilePhotoData = data
        contact.profilePhotoAttemptedAt = attemptedAt
        try context.save()
    }

    func delete(id: UUID) throws {
        if let contact = try fetchAll().first(where: { $0.id == id }) {
            let deletedAt = dateProvider.now()
            let snapshotData = try? JSONEncoder().encode(Self.snapshot(of: contact))
            context.delete(contact)
            if let existing = try fetchDeleted().first(where: { $0.id == id }) {
                existing.deletedAt = deletedAt
                existing.snapshotData = snapshotData
            } else {
                context.insert(DeletedContact(id: id, deletedAt: deletedAt, snapshotData: snapshotData))
            }
            try context.save()
        }
    }

    func markContacted(id: UUID, now: Date) throws {
        guard let contact = try fetchAll().first(where: { $0.id == id }) else {
            throw RepositoryError.notFound
        }
        contact.lastContacted = now
        contact.updatedAt = now
        try context.save()
    }

    func fetchDeleted() throws -> [DeletedContact] {
        try context.fetch(FetchDescriptor<DeletedContact>())
    }

    func restoreDeleted(id: UUID) throws {
        guard let deletion = try fetchDeleted().first(where: { $0.id == id }),
              let snapshotData = deletion.snapshotData,
              let snapshot = try? JSONDecoder().decode(DeletedContactSnapshot.self, from: snapshotData) else {
            throw RepositoryError.notFound
        }
        let restoredUpdatedAt = max(
            dateProvider.now(),
            deletion.deletedAt.addingTimeInterval(0.001)
        )
        if let existing = try fetchAll().first(where: { $0.id == id }) {
            existing.name = snapshot.name
            existing.instagramHandle = snapshot.instagramHandle
            existing.email = snapshot.email
            existing.phone = snapshot.phone
            existing.styles = snapshot.styles
            existing.priorityRaw = snapshot.priority.rawValue
            existing.lastContacted = snapshot.lastContacted
            existing.createdAt = snapshot.createdAt
            existing.updatedAt = restoredUpdatedAt
            existing.profilePhotoData = snapshot.profilePhotoData
            existing.profilePhotoAttemptedAt = snapshot.profilePhotoAttemptedAt
        } else {
            let contact = Contact(
                id: id,
                name: snapshot.name,
                instagramHandle: snapshot.instagramHandle,
                email: snapshot.email,
                phone: snapshot.phone,
                styles: snapshot.styles,
                priority: snapshot.priority,
                lastContacted: snapshot.lastContacted,
                createdAt: snapshot.createdAt,
                updatedAt: restoredUpdatedAt,
                profilePhotoData: snapshot.profilePhotoData,
                profilePhotoAttemptedAt: snapshot.profilePhotoAttemptedAt
            )
            context.insert(contact)
        }
        context.delete(deletion)
        try context.save()
    }

    private static func snapshot(of contact: Contact) -> DeletedContactSnapshot {
        DeletedContactSnapshot(
            name: contact.name,
            instagramHandle: contact.instagramHandle,
            email: contact.email,
            phone: contact.phone,
            styles: contact.styles,
            priority: contact.priority,
            lastContacted: contact.lastContacted,
            createdAt: contact.createdAt,
            updatedAt: contact.updatedAt,
            profilePhotoData: contact.profilePhotoData,
            profilePhotoAttemptedAt: contact.profilePhotoAttemptedAt
        )
    }

    func upsert(_ snapshot: SyncContact) throws {
        let contact: Contact
        if let existing = try fetchAll().first(where: { $0.id == snapshot.id }) {
            contact = existing
        } else {
            contact = Contact(id: snapshot.id, name: snapshot.name)
            context.insert(contact)
        }
        contact.name = snapshot.name
        contact.instagramHandle = snapshot.instagramHandle
        contact.email = snapshot.email
        contact.phone = snapshot.phone
        contact.styles = snapshot.styles
        contact.priorityRaw = snapshot.priority.rawValue
        contact.lastContacted = snapshot.lastContacted
        contact.createdAt = snapshot.createdAt
        contact.updatedAt = snapshot.updatedAt
        for deletion in try fetchDeleted() where deletion.id == snapshot.id {
            context.delete(deletion)
        }
        try context.save()
    }

    func applyDeletion(_ snapshot: SyncDeletedContact) throws {
        var deletedContactSnapshot: Data?
        if let contact = try fetchAll().first(where: { $0.id == snapshot.id }),
           snapshot.deletedAt >= contact.updatedAt {
            deletedContactSnapshot = try? JSONEncoder().encode(Self.snapshot(of: contact))
            context.delete(contact)
        }
        if let existing = try fetchDeleted().first(where: { $0.id == snapshot.id }) {
            if snapshot.deletedAt > existing.deletedAt {
                existing.deletedAt = snapshot.deletedAt
            }
            if existing.snapshotData == nil {
                existing.snapshotData = deletedContactSnapshot
            }
        } else {
            context.insert(DeletedContact(
                id: snapshot.id,
                deletedAt: snapshot.deletedAt,
                snapshotData: deletedContactSnapshot
            ))
        }
        try context.save()
    }

    func pruneDeletions(olderThan date: Date) throws {
        for deletion in try fetchDeleted() where deletion.deletedAt < date {
            context.delete(deletion)
        }
        try context.save()
    }

    private func clean(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.compactMap { value in
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let key = trimmed.folding(options: .caseInsensitive, locale: .current)
            return seen.insert(key).inserted ? trimmed : nil
        }
    }

    private func clean(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

@MainActor
protocol StyleRepository {
    func fetchAll() throws -> [Style]
    func create(name: String) throws
    func rename(from oldName: String, to newName: String) throws
    func delete(name: String) throws
    func move(from source: Int, to destination: Int) throws
    func replaceAll(with names: [String]) throws
}

extension StyleRepository {
    func replaceAll(with names: [String]) throws {}
}

@MainActor
final class SwiftDataStyleRepository: StyleRepository {
    private let context: ModelContext
    private let dateProvider: DateProvider

    init(context: ModelContext, dateProvider: DateProvider = SystemDateProvider()) {
        self.context = context
        self.dateProvider = dateProvider
    }

    func fetchAll() throws -> [Style] {
        try context.fetch(FetchDescriptor<Style>(sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.name)]))
    }

    func create(name: String) throws {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty,
              try !fetchAll().contains(where: { $0.name.caseInsensitiveCompare(cleanName) == .orderedSame }) else {
            return
        }
        context.insert(Style(name: cleanName, sortOrder: (try fetchAll().count)))
        try context.save()
    }

    func rename(from oldName: String, to newName: String) throws {
        let cleanName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty,
              let style = try fetchAll().first(where: { $0.name == oldName }),
              !(try fetchAll().contains(where: { $0.name != oldName && $0.name.caseInsensitiveCompare(cleanName) == .orderedSame })) else {
            return
        }
        let updatedAt = dateProvider.now()
        for contact in try context.fetch(FetchDescriptor<Contact>()) where contact.styles.contains(oldName) {
            contact.styles = contact.styles.map { $0 == oldName ? cleanName : $0 }
            contact.updatedAt = updatedAt
        }
        style.name = cleanName
        try context.save()
    }

    func delete(name: String) throws {
        guard let style = try fetchAll().first(where: { $0.name == name }) else { return }
        let updatedAt = dateProvider.now()
        for contact in try context.fetch(FetchDescriptor<Contact>()) where contact.styles.contains(name) {
            contact.styles.removeAll { $0 == name }
            contact.updatedAt = updatedAt
        }
        context.delete(style)
        try context.save()
    }

    func move(from source: Int, to destination: Int) throws {
        var styles = try fetchAll()
        guard styles.indices.contains(source), styles.indices.contains(destination), source != destination else { return }
        let style = styles.remove(at: source)
        styles.insert(style, at: destination)
        for (index, item) in styles.enumerated() {
            item.sortOrder = index
        }
        try context.save()
    }

    func replaceAll(with names: [String]) throws {
        let cleaned = names.compactMap { value -> String? in
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        var seen = Set<String>()
        let uniqueNames = cleaned.filter { seen.insert($0.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )).inserted }
        let existing = try fetchAll()
        var remaining = existing
        for (index, name) in uniqueNames.enumerated() {
            if let match = remaining.first(where: {
                $0.name.caseInsensitiveCompare(name) == .orderedSame
            }) {
                match.name = name
                match.sortOrder = index
                remaining.removeAll { $0 === match }
            } else {
                context.insert(Style(name: name, sortOrder: index))
            }
        }
        for style in remaining {
            context.delete(style)
        }
        try context.save()
    }
}

@MainActor
struct StyleSeeder {
    static let defaults = ["Outdoor", "Sports", "Narrative", "Bike", "Commercial", "Photography", "Other", "Social"]

    let repository: StyleRepository

    func seedIfNeeded() throws {
        guard try repository.fetchAll().isEmpty else { return }
        for name in Self.defaults {
            try repository.create(name: name)
        }
    }
}
