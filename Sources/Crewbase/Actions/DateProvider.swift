import Foundation

@MainActor
protocol DateProvider {
    func now() -> Date
}

@MainActor
struct SystemDateProvider: DateProvider {
    func now() -> Date { .now }
}
