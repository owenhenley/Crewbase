import AppKit
import Foundation
import Testing
@testable import Crewbase

@Suite struct InstagramProfilePageParserTests {
    @Test func extractsAndUnescapesTheJSONProfilePhotoURL() {
        let html = #"<script>{"profile_pic_url":"https:\/\/scontent.example.com\/pic.jpg?x=1\u0026y=2"}</script>"#

        #expect(
            InstagramProfilePageParser.profileImageURL(fromHTML: html)?.absoluteString ==
                "https://scontent.example.com/pic.jpg?x=1&y=2"
        )
    }

    @Test func prefersTheHDProfilePhotoURLWhenPresent() {
        let html = #"{"profile_pic_url":"https:\/\/cdn.example.com\/small.jpg","profile_pic_url_hd":"https:\/\/cdn.example.com\/large.jpg"}"#

        #expect(
            InstagramProfilePageParser.profileImageURL(fromHTML: html)?.absoluteString ==
                "https://cdn.example.com/large.jpg"
        )
    }

    @Test func fallsBackToOpenGraphMetaImage() {
        let html = """
        <html><head><meta property="og:image" content="https://cdn.example.com/avatar.jpg?a=1&amp;b=2" /></head></html>
        """

        #expect(
            InstagramProfilePageParser.profileImageURL(fromHTML: html)?.absoluteString ==
                "https://cdn.example.com/avatar.jpg?a=1&b=2"
        )
    }

    @Test func extractsTheProfileFullName() {
        let html = #"{"full_name":"Crew Member","username":"crew.member"}"#
        #expect(InstagramProfilePageParser.fullName(fromHTML: html) == "Crew Member")
        #expect(InstagramProfilePageParser.fullName(fromHTML: #"{"full_name":"   "}"#) == nil)
        #expect(InstagramProfilePageParser.fullName(fromHTML: "<html></html>") == nil)
    }

    @Test func returnsNilWhenThePageHasNoProfilePhoto() {
        #expect(InstagramProfilePageParser.profileImageURL(fromHTML: "<html><body>Nothing here</body></html>") == nil)
    }
}

@Suite(.serialized) @MainActor struct InstagramProfilePhotoFetcherTests {
    @Test func fetchesTheProfilePageAndDownloadsThePhoto() async throws {
        let imageData = Self.sampleImageData
        let handle = try #require(InstagramHandle("crew.handle"))
        StubURLProtocol.handler = { request in
            switch request.url?.absoluteString {
            case "https://www.instagram.com/":
                return (200, [:], Data("<html></html>".utf8))
            case "https://www.instagram.com/crew.handle/":
                return (200, [:], Data(#"{"profile_pic_url":"https:\/\/cdn.example.com\/avatar.png"}"#.utf8))
            case "https://cdn.example.com/avatar.png":
                return (200, ["Content-Type": "image/png"], imageData)
            default:
                return (404, [:], Data())
            }
        }
        defer { StubURLProtocol.handler = nil }
        let fetcher = InstagramProfilePhotoFetcher(session: Self.stubSession())

        let result = try await fetcher.fetchProfilePhoto(for: handle)

        #expect(result == imageData)
    }

    @Test func fetchesTheProfileFullNameFromThePage() async throws {
        let handle = try #require(InstagramHandle("crew.member"))
        StubURLProtocol.handler = { request in
            (200, [:], Data(#"{"full_name":"Crew Member","username":"crew.member"}"#.utf8))
        }
        defer { StubURLProtocol.handler = nil }
        let fetcher = InstagramProfilePhotoFetcher(session: Self.stubSession())

        let name = try await fetcher.fetchProfileName(for: handle)

        #expect(name == "Crew Member")
    }

    @Test func throwsWhenTheProfilePageHasNoPhoto() async throws {
        let handle = try #require(InstagramHandle("crew.handle"))
        StubURLProtocol.handler = { request in
            (200, [:], Data("<html><body>No photo</body></html>".utf8))
        }
        defer { StubURLProtocol.handler = nil }
        let fetcher = InstagramProfilePhotoFetcher(session: Self.stubSession())

        do {
            _ = try await fetcher.fetchProfilePhoto(for: handle)
            Issue.record("Expected the missing photo to throw")
        } catch let error as ProfilePhotoFetchError {
            #expect(error == .imageNotFound)
            #expect(error.errorDescription == "No Instagram profile photo was found.")
        }
    }

    @Test func throwsWhenTheDownloadedDataIsNotAnImage() async throws {
        let handle = try #require(InstagramHandle("crew.handle"))
        StubURLProtocol.handler = { request in
            switch request.url?.absoluteString {
            case "https://cdn.example.com/avatar.png":
                return (200, ["Content-Type": "text/plain"], Data("not an image".utf8))
            default:
                return (200, [:], Data(#"{"profile_pic_url":"https:\/\/cdn.example.com\/avatar.png"}"#.utf8))
            }
        }
        defer { StubURLProtocol.handler = nil }
        let fetcher = InstagramProfilePhotoFetcher(session: Self.stubSession())

        do {
            _ = try await fetcher.fetchProfilePhoto(for: handle)
            Issue.record("Expected invalid image data to throw")
        } catch let error as ProfilePhotoFetchError {
            #expect(error == .invalidImage)
        }
    }

    private static var sampleImageData: Data {
        Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
    }

    private static func stubSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }
}

private final class StubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (Int, [String: String], Data))?

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (status, headers, data) = try handler(request)
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: status,
                httpVersion: "HTTP/1.1",
                headerFields: headers
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
