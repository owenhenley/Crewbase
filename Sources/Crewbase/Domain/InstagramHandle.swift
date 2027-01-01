import Foundation

struct InstagramHandle: Equatable, Hashable {
    let value: String

    var canonicalURL: URL {
        URL(string: "https://www.instagram.com/\(value)")!
    }

    init?(_ input: String?) {
        guard let input else { return nil }
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let candidate: String
        if let components = URLComponents(string: trimmed),
           let scheme = components.scheme,
           scheme.lowercased() == "https" || scheme.lowercased() == "http" {
            guard let host = components.host?.lowercased(),
                  host == "instagram.com" || host == "www.instagram.com",
                  let pathHandle = components.path.split(separator: "/").first else {
                return nil
            }
            candidate = String(pathHandle)
        } else {
            candidate = trimmed.hasPrefix("@") ? String(trimmed.dropFirst()) : trimmed
        }

        guard !candidate.isEmpty,
              candidate.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "_") }) else {
            return nil
        }
        value = candidate
    }
}
