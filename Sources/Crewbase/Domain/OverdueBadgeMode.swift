import Foundation

enum OverdueBadgeMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case dockAndApp
    case appOnly
    case off

    var id: Self { self }

    var title: String {
        switch self {
        case .dockAndApp: "Dock and app"
        case .appOnly: "App only"
        case .off: "Off"
        }
    }
}
