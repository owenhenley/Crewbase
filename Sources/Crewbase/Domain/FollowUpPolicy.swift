import Foundation

struct FollowUpPolicy: Equatable, Codable {
    var high: Int
    var medium: Int
    var low: Int

    static let `default` = FollowUpPolicy(high: 30, medium: 60, low: 90)
    static let standard = `default`

    func interval(for priority: Priority) -> Int {
        switch priority {
        case .high: high
        case .medium: medium
        case .low: low
        }
    }

    func status(
        lastContacted: Date?,
        priority: Priority,
        now: Date,
        calendar: Calendar
    ) -> FollowUpStatus {
        guard let lastContacted else { return .neverContacted }
        let lastDay = calendar.startOfDay(for: lastContacted)
        let today = calendar.startOfDay(for: now)
        let elapsed = calendar.dateComponents([.day], from: lastDay, to: today).day ?? 0
        let remaining = interval(for: priority) - elapsed
        return remaining < 0 ? .overdue(days: -remaining) : .dueIn(days: remaining)
    }
}

enum FollowUpStatus: Equatable, Comparable {
    case neverContacted
    case overdue(days: Int)
    case dueIn(days: Int)

    static func < (lhs: FollowUpStatus, rhs: FollowUpStatus) -> Bool {
        switch (lhs, rhs) {
        case (.neverContacted, .neverContacted):
            false
        case (.neverContacted, _):
            true
        case (_, .neverContacted):
            false
        case let (.overdue(left), .overdue(right)):
            left > right
        case (.overdue, .dueIn):
            true
        case (.dueIn, .overdue):
            false
        case let (.dueIn(left), .dueIn(right)):
            left < right
        }
    }

    var label: String {
        switch self {
        case .neverContacted: "Never contacted"
        case .overdue(let days): "Overdue \(days)d"
        case .dueIn(let days): "Due in \(days)d"
        }
    }

    var isOverdue: Bool {
        switch self {
        case .neverContacted, .overdue: true
        case .dueIn: false
        }
    }
}
