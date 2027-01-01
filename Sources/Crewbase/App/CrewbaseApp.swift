import AppKit
import SwiftUI

@main
@MainActor
struct CrewbaseApp: App {
    static let settingsKeyboardShortcut = KeyboardShortcut(",", modifiers: .command)
    static let newContactKeyboardShortcut = KeyboardShortcut("n", modifiers: .command)

    @NSApplicationDelegateAdaptor(CrewbaseAppDelegate.self) var appDelegate
    @AppStorage("com.crewbase.toolbarLabelStyle")
    private var toolbarLabelStyle: ToolbarLabelStyle = .titleAndIcon
    private let contactList: ContactListViewModel
    @State private var settings: SettingsViewModel
    private let syncService: SyncService

    init() {
        do {
            let environment = try AppEnvironment()
            let contactList = environment.makeContactListViewModel()
            self.contactList = contactList
            _settings = State(initialValue: environment.makeSettingsViewModel(contactList: contactList))
            syncService = environment.syncService
        } catch {
            fatalError("Could not initialize Crewbase: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                ContentView(model: contactList)
                    .environment(settings)
            }
            .frame(minWidth: 900, minHeight: 560)
            .preferredColorScheme(settings.appearance.colorScheme)
            .onAppear {
                appDelegate.setContactList(contactList)
            }
            .task {
                syncService.start()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                Task { await syncService.syncNow() }
            }
        }
        .windowToolbarLabelStyle($toolbarLabelStyle)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Contact") {
                    contactList.requestNewContact()
                }
                .keyboardShortcut(Self.newContactKeyboardShortcut)
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    openSettings(for: contactList)
                }
                .keyboardShortcut(Self.settingsKeyboardShortcut)
            }
            CommandGroup(after: .newItem) {
                Button("Find…") {
                    contactList.requestFocusSearch()
                }
                .keyboardShortcut("f", modifiers: .command)

                Button("Edit Selected Contact") {
                    contactList.requestEditSelected()
                }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(contactList.selectedContact == nil)

                Button("Quick Actions…") {
                    contactList.requestQuickActions()
                }
                .keyboardShortcut("k", modifiers: .command)
            }
            CommandGroup(replacing: .appTermination) {
                Button("Quit \(AppInfo.name)") {
                    appDelegate.requestQuit()
                }
                .keyboardShortcut("q", modifiers: .command)
            }
        }
    }
}

@MainActor
func openSettings(
    for viewModel: ContactListViewModel,
    activateApplication: () -> Void = { NSApp.activate(ignoringOtherApps: true) },
    showFirstWindow: () -> Void = { NSApp.windows.first?.makeKeyAndOrderFront(nil) }
) {
    activateApplication()
    showFirstWindow()
    viewModel.isShowingSettings = true
}

@MainActor
final class CrewbaseAppDelegate: NSObject, NSApplicationDelegate {
    private weak var contactList: ContactListViewModel?
    private let terminateApplication: @MainActor () -> Void
    private var quitKeyMonitor: Any?
    private var priorityKeyMonitor: Any?
    private var isQuitPending = false
    private var isTerminationApproved = false

    override convenience init() {
        self.init(terminateApplication: { NSApp.terminate(nil) })
    }

    init(
        terminateApplication: @escaping @MainActor () -> Void = { NSApp.terminate(nil) }
    ) {
        self.terminateApplication = terminateApplication
        super.init()
    }

    func setContactList(_ contactList: ContactListViewModel) {
        self.contactList = contactList
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installQuitKeyMonitor()
        installPriorityKeyMonitor()
        installQuitAppleEventHandler()
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let quitKeyMonitor {
            NSEvent.removeMonitor(quitKeyMonitor)
            self.quitKeyMonitor = nil
        }
        if let priorityKeyMonitor {
            NSEvent.removeMonitor(priorityKeyMonitor)
            self.priorityKeyMonitor = nil
        }
        NSAppleEventManager.shared().removeEventHandler(
            forEventClass: Self.quitEventClass,
            andEventID: Self.quitEventID
        )
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        .terminateNow
    }

    func requestQuit() {
        guard !isQuitPending else { return }
        finishQuit()
    }

    func handleQuitKeyEvent(_ event: NSEvent) -> NSEvent? {
        guard Self.isQuitKeyEquivalent(event) else { return event }
        requestQuit()
        return nil
    }

    func handlePriorityKeyEvent(_ event: NSEvent) -> NSEvent? {
        guard event.type == .keyDown,
              event.modifierFlags.intersection([.command, .shift, .option, .control]).isEmpty,
              let character = event.charactersIgnoringModifiers?.lowercased(),
              let priority = Self.priority(for: character),
              let contactList,
              let selectedID = contactList.selectedContact?.id,
              !contactList.isShowingSettings,
              NSApplication.shared.keyWindow?.sheetParent == nil,
              !Self.isEditingText() else {
            return event
        }
        contactList.setPriority(priority, for: selectedID)
        return nil
    }

    private static func priority(for character: String) -> Priority? {
        switch character {
        case "1": .high
        case "2": .medium
        case "3": .low
        default: nil
        }
    }

    private static func isEditingText() -> Bool {
        let responder = NSApplication.shared.keyWindow?.firstResponder
        return responder is NSTextView || responder is NSTextField
    }

    private func finishQuit() {
        isQuitPending = false
        isTerminationApproved = true
        contactList?.isShowingSettings = false
        Self.dismissAttachedSheets()
        terminateApplication()
    }

    /// Routes Dock-icon, Apple-menu and system-shutdown quits through `requestQuit`,
    /// because AppKit ignores `NSApp.terminate` while a sheet is attached.
    @objc func handleQuitAppleEvent(
        _ event: NSAppleEventDescriptor,
        withReplyEvent reply: NSAppleEventDescriptor
    ) {
        requestQuit()
    }

    private static let quitEventClass = AEEventClass(kCoreEventClass)
    private static let quitEventID = AEEventID(kAEQuitApplication)

    private func installQuitAppleEventHandler() {
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleQuitAppleEvent(_:withReplyEvent:)),
            forEventClass: Self.quitEventClass,
            andEventID: Self.quitEventID
        )
    }

    private func installPriorityKeyMonitor() {
        guard priorityKeyMonitor == nil else { return }
        let handledEvent = QuitKeyEventBox()
        priorityKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            MainActor.assumeIsolated {
                handledEvent.value = self.handlePriorityKeyEvent(event)
            }
            return handledEvent.value
        }
    }

    private func installQuitKeyMonitor() {
        guard quitKeyMonitor == nil else { return }
        let handledEvent = QuitKeyEventBox()
        quitKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            MainActor.assumeIsolated {
                handledEvent.value = self.handleQuitKeyEvent(event)
            }
            return handledEvent.value
        }
    }

    static func isQuitKeyEquivalent(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard modifiers == .command else { return false }
        return event.charactersIgnoringModifiers?.lowercased() == "q"
    }

    static func dismissAttachedSheets() {
        for window in NSApplication.shared.windows {
            if let sheet = window.attachedSheet {
                window.endSheet(sheet)
            }
        }
    }
}

/// Carries the monitor's `NSEvent?` result back across the `MainActor.assumeIsolated`
/// boundary (NSEvent is not Sendable, but the monitor always runs on the main thread).
private final class QuitKeyEventBox: @unchecked Sendable {
    var value: NSEvent?
}

extension AppAppearance {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}
