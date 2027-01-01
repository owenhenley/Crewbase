import AppKit
import Foundation

@MainActor
protocol ProfilePhotoFetching {
    func fetchProfilePhoto(for handle: InstagramHandle) async throws -> Data
    func fetchProfileName(for handle: InstagramHandle) async throws -> String?
}

extension ProfilePhotoFetching {
    func fetchProfileName(for handle: InstagramHandle) async throws -> String? { nil }
}

enum ProfilePhotoFetchError: Error, Equatable, LocalizedError {
    case imageNotFound
    case invalidResponse
    case invalidImage

    var errorDescription: String? {
        switch self {
        case .imageNotFound:
            "No Instagram profile photo was found."
        case .invalidResponse:
            "Instagram returned an unexpected response."
        case .invalidImage:
            "Instagram did not return a valid image."
        }
    }
}

@MainActor
final class InstagramProfilePhotoFetcher: ProfilePhotoFetching {
    private static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
        + "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

    private let session: URLSession
    private var warmupTask: Task<Void, Error>?

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpShouldSetCookies = true
            configuration.httpCookieAcceptPolicy = .always
            configuration.timeoutIntervalForRequest = 20
            configuration.timeoutIntervalForResource = 40
            self.session = URLSession(configuration: configuration)
        }
    }

    func fetchProfileName(for handle: InstagramHandle) async throws -> String? {
        let html = try await fetchProfilePage(for: handle.value)
        return InstagramProfilePageParser.fullName(fromHTML: html)
    }

    func fetchProfilePhoto(for handle: InstagramHandle) async throws -> Data {
        let html = try await fetchProfilePage(for: handle.value)
        guard let imageURL = InstagramProfilePageParser.profileImageURL(fromHTML: html) else {
            throw ProfilePhotoFetchError.imageNotFound
        }

        var request = URLRequest(url: imageURL)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("https://www.instagram.com/\(handle.value)/", forHTTPHeaderField: "Referer")
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              200..<300 ~= httpResponse.statusCode else {
            throw ProfilePhotoFetchError.invalidResponse
        }
        guard !data.isEmpty, NSImage(data: data) != nil else {
            throw ProfilePhotoFetchError.invalidImage
        }
        return data
    }

    private func fetchProfilePage(for handle: String) async throws -> String {
        try await warmUpSession()
        let (data, response) = try await session.data(for: Self.profileRequest(for: handle))
        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            throw ProfilePhotoFetchError.invalidResponse
        }
        guard let html = String(data: data, encoding: .utf8) else {
            throw ProfilePhotoFetchError.invalidResponse
        }
        return html
    }

    private func warmUpSession() async throws {
        if let warmupTask {
            try await warmupTask.value
            return
        }
        let task = Task { @MainActor [session] in
            _ = try await session.data(for: Self.homepageRequest())
        }
        warmupTask = task
        do {
            try await task.value
        } catch {
            warmupTask = nil
            throw error
        }
    }

    private static func homepageRequest() -> URLRequest {
        var request = URLRequest(url: URL(string: "https://www.instagram.com/")!)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(
            "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
            forHTTPHeaderField: "Accept"
        )
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        return request
    }

    private static func profileRequest(for handle: String) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://www.instagram.com/\(handle)/")!)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(
            "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
            forHTTPHeaderField: "Accept"
        )
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        request.setValue("same-origin", forHTTPHeaderField: "Sec-Fetch-Site")
        request.setValue("navigate", forHTTPHeaderField: "Sec-Fetch-Mode")
        request.setValue("document", forHTTPHeaderField: "Sec-Fetch-Dest")
        request.setValue("https://www.instagram.com/", forHTTPHeaderField: "Referer")
        return request
    }
}

enum InstagramProfilePageParser {
    static func fullName(fromHTML html: String) -> String? {
        guard let escaped = jsonStringValue(after: "\"full_name\":\"", in: html),
              let decoded = decodeJSONString(escaped) else {
            return nil
        }
        let trimmed = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func profileImageURL(fromHTML html: String) -> URL? {
        for key in ["\"profile_pic_url_hd\":\"", "\"profile_pic_url\":\""] {
            if let escaped = jsonStringValue(after: key, in: html),
               let decoded = decodeJSONString(escaped),
               let url = URL(string: decoded) {
                return url
            }
        }
        for pattern in [
            #"<meta[^>]+(?:property|name)=["'](?:og:image|twitter:image)["'][^>]*content=["']([^"']+)["']"#,
            #"<meta[^>]+content=["']([^"']+)["'][^>]*(?:property|name)=["'](?:og:image|twitter:image)["']"#,
        ] {
            if let content = firstCapture(pattern: pattern, in: html) {
                let decoded = decodeHTMLEntities(content)
                if let url = URL(string: decoded) {
                    return url
                }
            }
        }
        return nil
    }

    private static func jsonStringValue(after key: String, in html: String) -> String? {
        guard let keyRange = html.range(of: key) else { return nil }
        var escaped = ""
        var isEscaping = false
        var index = keyRange.upperBound
        while index < html.endIndex {
            let character = html[index]
            if isEscaping {
                escaped.append("\\")
                escaped.append(character)
                isEscaping = false
            } else if character == "\\" {
                isEscaping = true
            } else if character == "\"" {
                return escaped
            } else {
                escaped.append(character)
            }
            index = html.index(after: index)
        }
        return nil
    }

    private static func decodeJSONString(_ escaped: String) -> String? {
        guard let data = "\"\(escaped)\"".data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(String.self, from: data)
    }

    private static func firstCapture(pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let captureRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[captureRange])
    }

    private static func decodeHTMLEntities(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
    }
}
