import Foundation
import Observation

@MainActor
@Observable
final class ContactEditorViewModel {
    var draft: ContactDraft
    private let dateProvider: DateProvider
    private let profileNameFetcher: ProfilePhotoFetching?
    var instagramLookupMessage: String?
    @ObservationIgnored private var nameLookupTask: Task<Void, Never>?
    @ObservationIgnored private var lastRequestedHandle: String?

    init(
        draft: ContactDraft = ContactDraft(),
        dateProvider: DateProvider,
        profileNameFetcher: ProfilePhotoFetching? = nil
    ) {
        self.draft = draft
        self.dateProvider = dateProvider
        self.profileNameFetcher = profileNameFetcher
    }

    var validationError: ContactDraftError? {
        draft.validationError(now: dateProvider.now())
    }

    var canSave: Bool { validationError == nil }
    var now: Date { dateProvider.now() }

    func updateName(_ value: String) {
        draft.name = value
        if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            instagramLookupMessage = nil
        }
    }

    func updateInstagramHandle(_ value: String) {
        draft.instagramHandle = value
        instagramLookupMessage = nil
        scheduleNameLookupIfNeeded()
    }

    func scheduleNameLookupIfNeeded() {
        guard draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let handle = InstagramHandle(draft.instagramHandle) else {
            lastRequestedHandle = nil
            return
        }
        guard profileNameFetcher != nil, handle.value != lastRequestedHandle else { return }
        lastRequestedHandle = handle.value
        nameLookupTask?.cancel()
        nameLookupTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self, let profileNameFetcher else { return }
            do {
                let name = try await profileNameFetcher.fetchProfileName(for: handle)
                guard !Task.isCancelled else { return }
                guard self.draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      InstagramHandle(self.draft.instagramHandle)?.value == handle.value else { return }
                if let name {
                    self.draft.name = name
                    self.instagramLookupMessage = nil
                } else {
                    self.instagramLookupMessage = "No Instagram name found. Enter it manually."
                }
            } catch {
                guard !Task.isCancelled else { return }
                guard self.draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      InstagramHandle(self.draft.instagramHandle)?.value == handle.value else { return }
                self.instagramLookupMessage = Self.instagramLookupFailureMessage(for: error)
            }
        }
    }

    static func instagramLookupFailureMessage(for error: Error) -> String {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost:
                return "No internet connection. Enter the name manually."
            case .timedOut:
                return "Instagram timed out. Enter the name manually."
            default:
                break
            }
        }
        if let fetchError = error as? ProfilePhotoFetchError {
            switch fetchError {
            case .imageNotFound, .invalidResponse:
                return "Instagram profile not found. Enter the name manually."
            case .invalidImage:
                return "Couldn't read Instagram profile data. Enter the name manually."
            }
        }
        return "Couldn't fetch Instagram profile. Enter the name manually."
    }
}
