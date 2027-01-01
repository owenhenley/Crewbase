import Foundation

struct DeletedContactSnapshot: Codable, Equatable, Sendable {
    var name: String
    var instagramHandle: String?
    var email: String?
    var phone: String?
    var styles: [String]
    var priority: Priority
    var lastContacted: Date?
    var createdAt: Date
    var updatedAt: Date
    var profilePhotoData: Data?
    var profilePhotoAttemptedAt: Date?
}
