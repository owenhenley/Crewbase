import Foundation
import Observation
import SwiftData
import Testing
@testable import Crewbase

@Suite @MainActor struct SwiftDataObserverTests {
    @Test func resultsObserverPublishesInsertPropertyEditAndDeleteInMemory() async throws {
        let schema = Schema(versionedSchema: CrewbaseSchemaV5.self)
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = ModelContext(container)
        let observer = try ResultsObserver<Contact, Never>(modelContext: context)

        let inserted = try await observesChange(observer) {
            context.insert(Contact(name: "Before"))
            try context.save()
        }
        #expect(inserted)
        let contact = try #require(context.fetch(FetchDescriptor<Contact>()).first)

        let edited = try await observesChange(observer) {
            contact.name = "After"
            try context.save()
        }
        #expect(edited)

        let deleted = try await observesChange(observer) {
            context.delete(contact)
            try context.save()
        }
        #expect(deleted)
        #expect(observer.results.isEmpty)
    }

    @Test func resultsObserverPublishesChangesFromAnotherContextInMemory() async throws {
        let schema = Schema(versionedSchema: CrewbaseSchemaV5.self)
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let observedContext = ModelContext(container)
        let writerContext = ModelContext(container)
        let observer = try ResultsObserver<Contact, Never>(modelContext: observedContext)

        let inserted = try await observesChange(observer) {
            writerContext.insert(Contact(name: "Remote"))
            try writerContext.save()
        }
        #expect(inserted)
        let contact = try #require(writerContext.fetch(FetchDescriptor<Contact>()).first)

        let edited = try await observesChange(observer) {
            contact.name = "Remote Edit"
            try writerContext.save()
        }
        #expect(edited)

        let deleted = try await observesChange(observer) {
            writerContext.delete(contact)
            try writerContext.save()
        }
        #expect(deleted)
        #expect(observer.results.isEmpty)
    }

    @Test func repositoryChangeStreamPublishesRemoteInsertEditAndDelete() async throws {
        let schema = Schema(versionedSchema: CrewbaseSchemaV5.self)
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let observedContext = ModelContext(container)
        let writerContext = ModelContext(container)
        writerContext.author = "sync"
        let repository = try SwiftDataContactRepository(context: observedContext)
        let stream = repository.changes()
        var iterator = stream.makeAsyncIterator()

        let contact = Contact(name: "Remote")
        writerContext.insert(contact)
        try writerContext.save()
        #expect(await iterator.next() != nil)

        contact.name = "Edited Remotely"
        try writerContext.save()
        #expect(await iterator.next() != nil)

        writerContext.delete(contact)
        try writerContext.save()
        #expect(await iterator.next() != nil)
        #expect(try repository.fetchAll().isEmpty)
    }

    @Test func cancellingOneRepositoryChangeStreamKeepsOtherStreamsAlive() async throws {
        let schema = Schema(versionedSchema: CrewbaseSchemaV5.self)
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let observedContext = ModelContext(container)
        let writerContext = ModelContext(container)
        let repository = try SwiftDataContactRepository(context: observedContext)

        var abandoned: AsyncStream<Void>? = repository.changes()
        var abandonedIterator: AsyncStream<Void>.AsyncIterator? = abandoned?.makeAsyncIterator()
        let stream = repository.changes()
        var iterator = stream.makeAsyncIterator()
        abandonedIterator = nil
        abandoned = nil
        try await Task.sleep(for: .milliseconds(10))

        writerContext.insert(Contact(name: "Still Observed"))
        try writerContext.save()

        #expect(await iterator.next() != nil)
        #expect(try repository.fetchAll().map(\.name) == ["Still Observed"])
    }

    @Test func historyObserverCountsCommittedSavesAndFiltersAuthorsOnDisk() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("CrewbaseHistoryObserver-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let schema = Schema(versionedSchema: CrewbaseSchemaV5.self)
        let configuration = ModelConfiguration(
            schema: schema,
            url: root.appendingPathComponent("Crewbase.store"),
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let localContext = ModelContext(container)
        localContext.author = "local"
        let syncContext = ModelContext(container)
        syncContext.author = "sync"
        let filtered = try HistoryObserver(
            observedModels: [Contact.self],
            authors: ["local"],
            modelContainer: container
        )
        let unfiltered = try HistoryObserver(
            observedModels: [Contact.self],
            modelContainer: container
        )

        var counter = filtered.eventCounter
        let contact = Contact(name: "History")
        localContext.insert(contact)
        try localContext.save()
        #expect(await waitForCounter(filtered, greaterThan: counter))
        #expect(filtered.eventCounter == counter + 1)

        counter = filtered.eventCounter
        contact.name = "Edited"
        try localContext.save()
        #expect(await waitForCounter(filtered, greaterThan: counter))
        #expect(filtered.eventCounter == counter + 1)

        counter = filtered.eventCounter
        localContext.delete(contact)
        try localContext.save()
        #expect(await waitForCounter(filtered, greaterThan: counter))
        #expect(filtered.eventCounter == counter + 1)

        let filteredBeforeSyncSave = filtered.eventCounter
        let unfilteredBeforeSyncSave = unfiltered.eventCounter
        syncContext.insert(Contact(name: "Remote"))
        try syncContext.save()
        #expect(await waitForCounter(unfiltered, greaterThan: unfilteredBeforeSyncSave))
        #expect(filtered.eventCounter == filteredBeforeSyncSave)
    }

    @Test func historyObserverCountsCommittedSavesInMemory() async throws {
        let schema = Schema(versionedSchema: CrewbaseSchemaV5.self)
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let observer = try HistoryObserver(
            observedModels: [Contact.self],
            authors: ["local"],
            modelContainer: container
        )
        let context = ModelContext(container)
        context.author = "local"
        let baseline = observer.eventCounter
        context.insert(Contact(name: "Memory History"))
        try context.save()

        #expect(await waitForCounter(observer, greaterThan: baseline))
        #expect(observer.eventCounter == baseline + 1)
    }

    private func observesChange(
        _ observer: ResultsObserver<Contact, Never>,
        mutation: () throws -> Void
    ) async throws -> Bool {
        let changeFlag = ChangeFlag()
        withObservationTracking {
            _ = observer.results.count
            _ = observer.results.first?.name
        } onChange: {
            changeFlag.set()
        }
        try mutation()
        for _ in 0..<100 {
            if changeFlag.isSet { return true }
            try await Task.sleep(for: .milliseconds(1))
        }
        return changeFlag.isSet
    }

    private func waitForCounter(_ observer: HistoryObserver, greaterThan baseline: Int) async -> Bool {
        for _ in 0..<100 {
            if observer.eventCounter > baseline { return true }
            try? await Task.sleep(for: .milliseconds(1))
        }
        return observer.eventCounter > baseline
    }
}

private final class ChangeFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var isSet: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set() {
        lock.lock()
        value = true
        lock.unlock()
    }
}
