import Foundation

enum ContactGrouping: String, CaseIterable, Codable, Identifiable, Sendable {
    case none
    case priority
    case status

    var id: Self { self }

    var title: String {
        switch self {
        case .none: "None"
        case .priority: "Priority"
        case .status: "Status"
        }
    }
}
