import Foundation

enum Priority: String, CaseIterable, Codable, Comparable, Identifiable, Sendable {
    case high = "High"
    case medium = "Medium"
    case low = "Low"

    var id: String { rawValue }

    static func < (lhs: Priority, rhs: Priority) -> Bool {
        lhs.rank < rhs.rank
    }

    private var rank: Int {
        switch self {
        case .high: 0
        case .medium: 1
        case .low: 2
        }
    }

    static func parse(_ value: String?) -> Priority? {
        guard let value else { return nil }
        return allCases.first { $0.rawValue.caseInsensitiveCompare(value.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame }
    }
}
