import Foundation
import SwiftUI
import Testing
import ViewInspector
@testable import Crewbase

@Suite @MainActor struct ContactAvatarViewTests {
    @Test func derivesInitialsFromTheFirstTwoWords() {
        #expect(ContactAvatarView.initials(for: "Alex Rivera") == "AR")
        #expect(ContactAvatarView.initials(for: "  Élodie   Moreau ") == "ÉM")
        #expect(ContactAvatarView.initials(for: "Cher") == "C")
        #expect(ContactAvatarView.initials(for: "   ") == "?")
    }

    @Test func showsInitialsWhenThereIsNoPhoto() throws {
        let avatar = ContactAvatarView(name: "Alex Rivera", imageData: nil, size: 24)

        #expect(try avatar.inspect().find(ViewType.Text.self).string() == "AR")
        #expect((try? avatar.inspect().find(ViewType.Image.self)) == nil)
    }

    @Test func showsTheFetchedPhotoWhenDataIsAnImage() throws {
        let imageData = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        let avatar = ContactAvatarView(name: "Alex Rivera", imageData: imageData, size: 24)

        _ = try avatar.inspect().find(ViewType.Image.self)
        #expect((try? avatar.inspect().find(ViewType.Text.self)) == nil)
    }
}
