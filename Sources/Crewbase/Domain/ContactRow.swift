import Foundation

struct ContactRow: Identifiable, Equatable {
    let id: UUID
    var name: String
    var instagramHandle: String?
    var email: String?
    var phone: String?
    var styles: [String]
    var priority: Priority
    var lastContacted: Date?
    var status: FollowUpStatus
    var profilePhotoData: Data? = nil

    var instagramHandleSortKey: ContactTextSortKey { ContactTextSortKey(value: instagramHandle) }
    var emailSortKey: ContactTextSortKey { ContactTextSortKey(value: email) }
    var phoneSortKey: ContactTextSortKey { ContactTextSortKey(value: phone) }
    var styleSortKey: ContactTextSortKey {
        ContactTextSortKey(value: styles.isEmpty ? nil : styles.joined(separator: ", "))
    }
    var lastContactedSortKey: ContactDateSortKey {
        ContactDateSortKey(date: lastContacted)
    }
}

struct ContactTextSortKey: Comparable, Equatable {
    let value: String?

    static func < (lhs: ContactTextSortKey, rhs: ContactTextSortKey) -> Bool {
        switch (lhs.value, rhs.value) {
        case (nil, nil): false
        case (nil, .some): false
        case (.some, nil): true
        case let (.some(left), .some(right)):
            left.localizedStandardCompare(right) == .orderedAscending
        }
    }
}

struct ContactDateSortKey: Comparable, Equatable {
    let date: Date?

    static func < (lhs: ContactDateSortKey, rhs: ContactDateSortKey) -> Bool {
        switch (lhs.date, rhs.date) {
        case (nil, nil): false
        case (nil, .some): false
        case (.some, nil): true
        case let (.some(left), .some(right)): left < right
        }
    }
}

struct ContactQuery: Equatable {
    var searchText = ""
    var styleFilter: String?
    var priorityFilter: Priority?
    var overdueOnly = false

    func filter(_ rows: [ContactRow]) -> [ContactRow] {
        rows.filter { row in
            if let styleFilter, !row.styles.contains(styleFilter) { return false }
            if let priorityFilter, row.priority != priorityFilter { return false }
            if overdueOnly, !row.status.isOverdue { return false }
            let search = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !search.isEmpty else { return true }
            let needle = search.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            return [row.name, row.instagramHandle, row.email]
                .compactMap { $0 }
                .contains { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current).contains(needle) }
        }
    }
}
