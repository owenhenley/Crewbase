import Foundation

struct GroupedContactTableItem: Identifiable {
    enum ID: Hashable {
        case group(String)
        case contact(UUID)

        var contactID: UUID? {
            guard case .contact(let id) = self else { return nil }
            return id
        }
    }

    private enum Content {
        case group(String)
        case contact(ContactRow)
    }

    let id: ID
    private let sortGroupIndex: Int
    private let reversesSortOrder: Bool
    private let content: Content

    private init(
        group: ContactRowGroup,
        sortGroupIndex: Int,
        reversesSortOrder: Bool
    ) {
        id = .group(group.id)
        self.sortGroupIndex = sortGroupIndex
        self.reversesSortOrder = reversesSortOrder
        content = .group("\(group.title) · \(group.rows.count)")
    }

    private init(
        contact: ContactRow,
        sortGroupIndex: Int,
        reversesSortOrder: Bool
    ) {
        id = .contact(contact.id)
        self.sortGroupIndex = sortGroupIndex
        self.reversesSortOrder = reversesSortOrder
        content = .contact(contact)
    }

    static func make(
        from groups: [ContactRowGroup],
        sortOrder: [KeyPathComparator<ContactRow>] = []
    ) -> [Self] {
        let reversesSortOrder = sortOrder.first?.order == .reverse
        return groups.enumerated().flatMap { groupIndex, group in
            let sortGroupIndex = reversesSortOrder ? groups.count - groupIndex : groupIndex
            return [Self(
                group: group,
                sortGroupIndex: sortGroupIndex,
                reversesSortOrder: reversesSortOrder
            )] + group.rows.map {
                Self(
                    contact: $0,
                    sortGroupIndex: sortGroupIndex,
                    reversesSortOrder: reversesSortOrder
                )
            }
        }
    }

    var contact: ContactRow? {
        guard case .contact(let row) = content else { return nil }
        return row
    }

    var isGroupHeader: Bool {
        if case .group = content { return true }
        return false
    }

    var groupLabel: String? {
        guard case .group(let title) = content else { return nil }
        return title
    }

    var groupID: String? {
        guard case .group(let id) = self.id else { return nil }
        return id
    }

    var nameSortKey: GroupedTableSortKey<String> {
        sortKey(contact?.name)
    }

    var instagramSortKey: GroupedTableSortKey<ContactTextSortKey> {
        sortKey(contact?.instagramHandleSortKey)
    }

    var emailSortKey: GroupedTableSortKey<ContactTextSortKey> {
        sortKey(contact?.emailSortKey)
    }

    var phoneSortKey: GroupedTableSortKey<ContactTextSortKey> {
        sortKey(contact?.phoneSortKey)
    }

    var stylesSortKey: GroupedTableSortKey<ContactTextSortKey> {
        sortKey(contact?.styleSortKey)
    }

    var prioritySortKey: GroupedTableSortKey<Priority> {
        sortKey(contact?.priority)
    }

    var lastContactedSortKey: GroupedTableSortKey<ContactDateSortKey> {
        sortKey(contact?.lastContactedSortKey)
    }

    var statusSortKey: GroupedTableSortKey<FollowUpStatus> {
        sortKey(contact?.status)
    }

    private func sortKey<Value: Comparable>(_ value: Value?) -> GroupedTableSortKey<Value> {
        GroupedTableSortKey(
            groupIndex: sortGroupIndex,
            headerSortOrder: isGroupHeader == reversesSortOrder ? 1 : 0,
            value: value
        )
    }
}

struct GroupedTableSortKey<Value: Comparable>: Comparable {
    let groupIndex: Int
    let headerSortOrder: Int
    let value: Value?

    static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.groupIndex != rhs.groupIndex {
            return lhs.groupIndex < rhs.groupIndex
        }
        if lhs.headerSortOrder != rhs.headerSortOrder {
            return lhs.headerSortOrder < rhs.headerSortOrder
        }
        return switch (lhs.value, rhs.value) {
        case (nil, nil): false
        case (nil, .some): false
        case (.some, nil): true
        case let (.some(left), .some(right)): left < right
        }
    }
}
