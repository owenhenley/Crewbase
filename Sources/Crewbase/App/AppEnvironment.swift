import Foundation
import SwiftData

@MainActor
final class AppEnvironment {
    let container: ModelContainer
    let contacts: ContactRepository
    let styles: StyleRepository
    let styleCatalog: StyleCatalog
    let settings: FollowUpSettings
    let calendar: Calendar
    let dateProvider: DateProvider
    let urlOpener: URLOpening
    let badge: BadgePresenting
    let syncFileStore: SyncFileStore
    let syncService: SyncService
    let profilePhotoFetcher: ProfilePhotoFetching?
    let profilePhotoContacts: ContactRepository

    init(
        inMemory: Bool = false,
        storeURL: URL? = nil,
        settingsStore: SettingsStore = UserDefaultsSettingsStore(),
        dateProvider: DateProvider = SystemDateProvider(),
        urlOpener: URLOpening = WorkspaceURLOpener(),
        badge: BadgePresenting = DockBadgePresenter(),
        calendar: Calendar = .current,
        syncFileStore: SyncFileStore? = nil,
        syncDebounceScheduler: SyncDebounceScheduling? = nil,
        profilePhotoFetcher: ProfilePhotoFetching? = nil
    ) throws {
        self.calendar = calendar
        let configuration: ModelConfiguration
        if inMemory {
            configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        } else {
            let resolvedStoreURL = try storeURL ?? Self.defaultStoreURL()
            try FileManager.default.createDirectory(
                at: resolvedStoreURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            configuration = ModelConfiguration(url: resolvedStoreURL)
        }
        container = try ModelContainer(
            for: Schema(versionedSchema: CrewbaseSchemaV5.self),
            migrationPlan: CrewbaseMigrationPlan.self,
            configurations: [configuration]
        )
        let context = ModelContext(container)
        context.author = "local"
        let contactRepository = try SwiftDataContactRepository(context: context, dateProvider: dateProvider)
        let styleRepository = SwiftDataStyleRepository(context: context, dateProvider: dateProvider)
        let syncContext = ModelContext(container)
        syncContext.author = "sync"
        let syncContactRepository = try SwiftDataContactRepository(context: syncContext, dateProvider: dateProvider)
        let syncStyleRepository = SwiftDataStyleRepository(context: syncContext, dateProvider: dateProvider)
        let photoContext = ModelContext(container)
        photoContext.author = "profile-photo"
        let photoContactRepository = try SwiftDataContactRepository(context: photoContext, dateProvider: dateProvider)
        profilePhotoContacts = photoContactRepository
        let historyObserver = try HistoryObserver(
            observedModels: [Contact.self, Style.self, DeletedContact.self],
            authors: ["local"],
            modelContainer: container
        )
        contacts = contactRepository
        styles = styleRepository
        let resolvedSyncFileStore = syncFileStore ?? {
            if inMemory || storeURL != nil {
                return UnavailableSyncFileStore()
            }
            return ICloudDriveSyncFileStore(directory: ICloudDriveSyncFileStore.defaultDirectory())
        }()
        self.syncFileStore = resolvedSyncFileStore
        let resolvedProfilePhotoFetcher: ProfilePhotoFetching? = if let profilePhotoFetcher {
            profilePhotoFetcher
        } else if inMemory || storeURL != nil {
            nil
        } else {
            InstagramProfilePhotoFetcher()
        }
        self.profilePhotoFetcher = resolvedProfilePhotoFetcher
        let followUpSettings = FollowUpSettings(
            store: settingsStore,
            dateProvider: dateProvider,
            syncAvailable: resolvedSyncFileStore.isAvailable
        )
        settings = followUpSettings
        self.dateProvider = dateProvider
        self.urlOpener = urlOpener
        self.badge = badge
        let catalog = StyleCatalog(
            repository: styleRepository,
            settings: followUpSettings,
            dateProvider: dateProvider
        )
        try catalog.reload()
        styleCatalog = catalog
        let service = SyncService(
            contacts: contactRepository,
            styles: styleRepository,
            applyingContacts: syncContactRepository,
            applyingStyles: syncStyleRepository,
            styleCatalog: catalog,
            settings: followUpSettings,
            dateProvider: dateProvider,
            fileStore: resolvedSyncFileStore,
            historyObserver: historyObserver,
            scheduler: syncDebounceScheduler ?? TaskSyncDebounceScheduler()
        )
        syncService = service
        let hadNoStyles = try styleRepository.fetchAll().isEmpty
        try StyleSeeder(repository: styleRepository).seedIfNeeded()
        try catalog.reload()
        if !hadNoStyles,
           followUpSettings.needsInitialStylesTimestampBootstrap,
           !catalog.names.isEmpty {
            followUpSettings.markStylesChanged(at: dateProvider.now())
        }
    }

    private static func defaultStoreURL() throws -> URL {
        let applicationSupportURL = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let applicationDirectory = applicationSupportURL.appendingPathComponent("Crewbase", isDirectory: true)
        try FileManager.default.createDirectory(
            at: applicationDirectory,
            withIntermediateDirectories: true
        )
        return applicationDirectory.appendingPathComponent("Crewbase.store")
    }

    func makeContactListViewModel() -> ContactListViewModel {
        ContactListViewModel(
            contacts: contacts,
            styles: styles,
            styleCatalog: styleCatalog,
            settings: settings,
            dateProvider: dateProvider,
            urlOpener: urlOpener,
            badge: badge,
            calendar: calendar,
            profilePhotoFetcher: profilePhotoFetcher,
            profilePhotoRepository: profilePhotoContacts
        )
    }

    func makeSettingsViewModel(contactList: ContactListViewModel? = nil) -> SettingsViewModel {
        SettingsViewModel(
            settings: settings,
            styles: styleCatalog,
            syncService: syncService,
            contacts: contacts,
            contactList: contactList
        )
    }
}
