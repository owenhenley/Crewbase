import AppKit
import SwiftUI

struct ContactAvatarView: View {
    let name: String
    let imageData: Data?
    var size: CGFloat = 24

    var body: some View {
        Group {
            if let imageData, let image = NSImage(data: imageData) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            } else {
                ZStack {
                    Circle()
                        .fill(Color.accentColor.opacity(0.16))
                    Text(Self.initials(for: name))
                        .font(.system(size: size * 0.4, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
        .accessibilityHidden(true)
    }

    static func initials(for name: String) -> String {
        let words = name
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .prefix(2)
        if words.count > 1 {
            return words.map { String($0.prefix(1)).uppercased() }.joined()
        }
        return words.first.map { String($0.prefix(1)).uppercased() } ?? "?"
    }
}
