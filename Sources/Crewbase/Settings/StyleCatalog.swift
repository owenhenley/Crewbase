import Observation

@MainActor
@Observable
final class StyleCatalog {
    private let repository: StyleRepository
    private let settings: FollowUpSettings?
    private let dateProvider: DateProvider
    private(set) var names: [String] = []

    init(
        repository: StyleRepository,
        settings: FollowUpSettings? = nil,
        dateProvider: DateProvider = SystemDateProvider()
    ) {
        self.repository = repository
        self.settings = settings
        self.dateProvider = dateProvider
    }

    func reload() throws {
        names = try repository.fetchAll().map(\.name)
    }

    func create(name: String) throws {
        let previousNames = names
        try repository.create(name: name)
        try reload()
        recordChange(from: previousNames)
    }

    func rename(from oldName: String, to newName: String) throws {
        let previousNames = names
        try repository.rename(from: oldName, to: newName)
        try reload()
        recordChange(from: previousNames)
    }

    func delete(name: String) throws {
        let previousNames = names
        try repository.delete(name: name)
        try reload()
        recordChange(from: previousNames)
    }

    func move(from source: Int, to destination: Int) throws {
        let previousNames = names
        try repository.move(from: source, to: destination)
        try reload()
        recordChange(from: previousNames)
    }

    private func recordChange(from previousNames: [String]) {
        guard names != previousNames else { return }
        settings?.markStylesChanged(at: dateProvider.now())
    }
}
