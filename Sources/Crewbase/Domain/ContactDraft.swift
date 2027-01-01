import Foundation

struct ContactDraft: Equatable {
    var name: String
    var instagramHandle: String
    var email: String
    var phone: String
    var styles: [String]
    var priority: Priority
    var lastContacted: Date?

    init(
        name: String = "",
        instagramHandle: String = "",
        email: String = "",
        phone: String = "",
        styles: [String] = [],
        priority: Priority = .medium,
        lastContacted: Date? = nil
    ) {
        self.name = name
        self.instagramHandle = instagramHandle
        self.email = email
        self.phone = phone
        self.styles = styles
        self.priority = priority
        self.lastContacted = lastContacted
    }

    func validationError(now: Date) -> ContactDraftError? {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .nameRequired }
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanEmail.isEmpty,
           cleanEmail.range(of: #"^[^@\s]+@[^@\s]+\.[^@\s]+$"#, options: .regularExpression) == nil {
            return .invalidEmail
        }
        if let lastContacted, lastContacted > now {
            return .futureContactDate
        }
        return nil
    }
}

enum ContactDraftError: Error, Equatable, LocalizedError {
    case nameRequired
    case invalidEmail
    case futureContactDate

    var errorDescription: String? {
        switch self {
        case .nameRequired: "Name is required."
        case .invalidEmail: "Enter a valid email address."
        case .futureContactDate: "Last contacted cannot be in the future."
        }
    }
}
