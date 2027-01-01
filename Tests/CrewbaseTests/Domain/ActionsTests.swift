import Foundation
import Testing
@testable import Crewbase

struct ActionsTests {
    @Test func actionURLBuilderNormalizesInstagramEmailPhoneAndFaceTimeUrls() {
        let builder = ContactActionURLBuilder()
        #expect(builder.url(for: .instagram, handle: "@crew.handle", email: nil, phone: nil)?.absoluteString == "https://www.instagram.com/crew.handle")
        #expect(builder.url(for: .email, handle: nil, email: "crew@example.com", phone: nil)?.absoluteString == "mailto:crew@example.com")
        #expect(builder.normalizedPhone(" +44 (0)20-1234 ") == "+440201234")
        #expect(builder.url(for: .phone, handle: nil, email: nil, phone: "+44 (0)20-1234")?.absoluteString == "tel:+440201234")
        #expect(builder.url(for: .faceTime, handle: nil, email: nil, phone: "020 1234")?.absoluteString == "facetime://0201234")
        #expect(builder.url(for: .phone, handle: nil, email: nil, phone: "  ") == nil)
        #expect(builder.url(for: .instagram, handle: "invalid/handle", email: nil, phone: nil) == nil)
    }
}
