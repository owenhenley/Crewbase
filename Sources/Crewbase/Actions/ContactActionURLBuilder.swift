import Foundation
import AppKit

enum ContactAction: CaseIterable, Hashable {
    case instagram
    case email
    case phone
    case faceTime
}

struct ContactActionURLBuilder {
    func url(for action: ContactAction, handle: String?, email: String?, phone: String?) -> URL? {
        switch action {
        case .instagram:
            guard let handle = InstagramHandle(handle) else { return nil }
            return handle.canonicalURL
        case .email:
            guard let email, !email.isEmpty else { return nil }
            var components = URLComponents()
            components.scheme = "mailto"
            components.path = email
            return components.url
        case .phone:
            guard let normalized = normalizedPhone(phone) else { return nil }
            return URL(string: "tel:\(normalized)")
        case .faceTime:
            guard let normalized = normalizedPhone(phone) else { return nil }
            return URL(string: "facetime://\(normalized)")
        }
    }

    func normalizedPhone(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = trimmed.filter(\.isNumber)
        guard !digits.isEmpty else { return nil }
        return trimmed.hasPrefix("+") ? "+\(digits)" : digits
    }
}

@MainActor
protocol URLOpening {
    func open(_ url: URL)
}

@MainActor
struct WorkspaceURLOpener: URLOpening {
    func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }
}

@MainActor
protocol BadgePresenting {
    func setOverdueCount(_ count: Int)
}

@MainActor
struct DockBadgePresenter: BadgePresenting {
    func setOverdueCount(_ count: Int) {
        guard let dockTile = NSApp?.dockTile else { return }
        dockTile.badgeLabel = count > 0 ? "\(count)" : nil
    }
}
