import Foundation

enum ContactColumn: String, CaseIterable, Codable, Sendable {
    case instagram
    case email
    case phone
    case styles
    case priority
    case lastContacted
    case status


    var title: String {
        switch self {
        case .instagram: "Instagram"
        case .email: "Email"
        case .phone: "Phone"
        case .styles: "Category"
        case .priority: "Priority"
        case .lastContacted: "Last contacted"
        case .status: "Status"
        }
    }

    var sortKeyPath: PartialKeyPath<ContactRow> {
        switch self {
        case .instagram: \ContactRow.instagramHandleSortKey
        case .email: \ContactRow.emailSortKey
        case .phone: \ContactRow.phoneSortKey
        case .styles: \ContactRow.styleSortKey
        case .priority: \ContactRow.priority
        case .lastContacted: \ContactRow.lastContactedSortKey
        case .status: \ContactRow.status
        }
    }
}
