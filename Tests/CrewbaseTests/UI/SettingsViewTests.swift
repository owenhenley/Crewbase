import AppKit
import SwiftUI
import Testing
import ViewInspector
@testable import Crewbase

struct IntervalStepperCase: Sendable {
    let identifier: String
    let initialValue: Int
    let tooltip: String
}

@Suite @MainActor struct SettingsViewTests {
    @Test func commandShortcutOpensSettingsAfterActivatingAndShowingTheMainWindow() throws {
        let context = try CrewbaseTestContext()
        let contactList = context.environment.makeContactListViewModel()
        var events: [String] = []

        openSettings(
            for: contactList,
            activateApplication: { events.append("activate") },
            showFirstWindow: { events.append("show") }
        )

        #expect(events == ["activate", "show"])
        #expect(contactList.isShowingSettings)
        #expect(CrewbaseApp.settingsKeyboardShortcut.key == KeyEquivalent(","))
        #expect(CrewbaseApp.settingsKeyboardShortcut.modifiers == .command)
    }

    @Test func quitShortcutIsCommandQAndTerminatesFromAnyState() {
        var terminated = false
        let delegate = CrewbaseAppDelegate(terminateApplication: { terminated = true })
        let commandQ = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: .command,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "q",
            charactersIgnoringModifiers: "q",
            isARepeat: false,
            keyCode: 12
        )!
        let plainQ = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "q",
            charactersIgnoringModifiers: "q",
            isARepeat: false,
            keyCode: 12
        )!

        #expect(CrewbaseAppDelegate.isQuitKeyEquivalent(commandQ))
        #expect(!CrewbaseAppDelegate.isQuitKeyEquivalent(plainQ))
        #expect(delegate.handleQuitKeyEvent(plainQ) === plainQ)
        #expect(delegate.handleQuitKeyEvent(commandQ) == nil)
        #expect(terminated)
    }

    @Test func newContactShortcutIsCommandN() {
        #expect(CrewbaseApp.newContactKeyboardShortcut.key == KeyEquivalent("n"))
        #expect(CrewbaseApp.newContactKeyboardShortcut.modifiers == .command)
    }

    @Test func settingsShowsPhotoRefreshAndKeyboardShortcuts() throws {
        let context = try CrewbaseTestContext()
        let listModel = context.environment.makeContactListViewModel()
        let model = context.environment.makeSettingsViewModel(contactList: listModel)
        let view = SettingsView(model: model)
        let texts = try view.inspect().findAll(ViewType.Text.self).map { try $0.string() }

        #expect(texts.contains("Profile photos"))
        #expect(texts.contains("Keyboard Shortcuts"))
        #expect(texts.contains("New contact"))
        #expect(texts.contains("Search contacts"))
        #expect(texts.contains("Edit selected contact"))
        #expect(texts.contains("Quick actions"))
        #expect(texts.contains("Set priority High / Medium / Low"))
        #expect(try !view.inspect()
            .find(viewWithAccessibilityIdentifier: "refreshAllPhotos")
            .button()
            .isDisabled())
    }

    @Test func numberKeysSetPriorityForTheSelectedContact() throws {
        let context = try CrewbaseTestContext()
        let contact = try context.insert(name: "Priority Keys", priority: .high)
        let model = context.environment.makeContactListViewModel()
        model.selection = [contact.id]
        let delegate = CrewbaseAppDelegate(terminateApplication: {})
        delegate.setContactList(model)
        let key = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "2",
            charactersIgnoringModifiers: "2",
            isARepeat: false,
            keyCode: 19
        )!

        #expect(delegate.handlePriorityKeyEvent(key) == nil)
        #expect(model.selectedContact?.priority == .medium)
    }

    @Test func refreshAllPhotosButtonShowsUpdatedAndDisablesUntilReset() async throws {
        let fetcher = RecordingProfilePhotoFetcher()
        let context = try CrewbaseTestContext(profilePhotoFetcher: fetcher)
        _ = try context.insert(name: "Photo Contact", handle: "photo.contact")
        let listModel = context.environment.makeContactListViewModel()
        let model = context.environment.makeSettingsViewModel(contactList: listModel)
        let view = SettingsView(model: model)
        let button = try view.inspect()
            .find(viewWithAccessibilityIdentifier: "refreshAllPhotos")
            .button()

        try button.tap()
        for _ in 0..<100 where model.photoRefreshState != .updated {
            try await Task.sleep(for: .milliseconds(10))
        }

        let updatedButton = try view.inspect()
            .find(viewWithAccessibilityIdentifier: "refreshAllPhotos")
            .button()
        #expect(model.photoRefreshButtonTitle == "Updated")
        #expect(try updatedButton.isDisabled())
        #expect(try view.inspect().find(text: "Updated").string() == "Updated")

        model.resetCompletedPhotoRefresh()
        let resetButton = try view.inspect()
            .find(viewWithAccessibilityIdentifier: "refreshAllPhotos")
            .button()
        #expect(try !resetButton.isDisabled())
        #expect(try view.inspect().find(text: "Refresh All Photos").string() == "Refresh All Photos")
    }

    @Test func contentViewPresentsSettingsAndCloseDismissesWithTheCancelShortcut() throws {
        let context = try CrewbaseTestContext()
        let contactList = context.environment.makeContactListViewModel()
        let settings = context.environment.makeSettingsViewModel()
        contactList.isShowingSettings = true
        let view = ContentView(model: contactList).environment(settings)
        let sheet = try view.inspect().group().sheet(1)
        let closeButton = try sheet.find(viewWithAccessibilityIdentifier: "closeSettings").button()

        #expect(try sheet.find(text: "Settings").string() == "Settings")
        #expect(try sheet.find(viewWithAccessibilityIdentifier: "appVersion")
            .findAll(ViewType.Text.self)
            .map { try $0.string() } == ["Crewbase", "Version \(AppInfo.version) (Build \(AppInfo.build))"])
        #expect(try closeButton.help().string() == "Close Settings")
        #expect(SettingsView.closeKeyboardShortcut.key == .escape)
        #expect(SettingsView.closeKeyboardShortcut.modifiers == [])
        try closeButton.tap()

        #expect(!contactList.isShowingSettings)
        #expect((try? view.inspect().group().sheet(1)) == nil)
    }

    @Test func addsAStyleToTheSharedCatalog() throws {
        let context = try CrewbaseTestContext()
        let model = context.environment.makeSettingsViewModel()
        let listModel = context.environment.makeContactListViewModel()
        let view = SettingsView(model: model)
        let sectionTitles = try view.inspect().findAll(ViewType.Text.self).map { try $0.string() }
        #expect(sectionTitles.contains("Categories"))
        #expect(!sectionTitles.contains("Styles"))
        #expect(try view.inspect().findAll(ViewType.ScrollView.self).count == 1)
        #expect(try view.inspect().findAll(ViewType.Form.self).isEmpty)
        #expect(try view.inspect().find(viewWithAccessibilityIdentifier: "newStyleName").textField().help().string() ==
            "Enter a name for a new category")
        #expect(try view.inspect().find(viewWithAccessibilityIdentifier: "addStyle").button().help().string() ==
            "Add this category to the list")

        try view.inspect().find(viewWithAccessibilityIdentifier: "newStyleName").textField().setInput("Documentary")
        try view.inspect().find(viewWithAccessibilityIdentifier: "addStyle").button().tap()
        #expect(model.styleNames.contains("Documentary"))
        #expect(context.environment.styleCatalog.names.contains("Documentary"))
        #expect(listModel.stylesList.contains("Documentary"))
        #expect(model.newStyleName.isEmpty)

        let styleMenu = try ContactFilterMenus(model: listModel).inspect().find(ViewType.Menu.self)
        let documentaryOption = try styleMenu.find(ViewType.Button.self) { button in
            try button.labelView().findAll(ViewType.Text.self).contains { try $0.string() == "Documentary" }
        }
        #expect(try documentaryOption.labelView().find(ViewType.Text.self).string() == "Documentary")
    }

    @Test func renamesAStyle() throws {
        let context = try CrewbaseTestContext()
        let model = context.environment.makeSettingsViewModel()
        let view = SettingsView(model: model)

        let rename = try view.inspect().find(viewWithAccessibilityLabel: "Rename Outdoor").button()
        #expect(try rename.help().string() == "Rename Outdoor")
        try rename.tap()
        try view.inspect().find(viewWithAccessibilityIdentifier: "editStyleName").textField().setInput("Locations")
        try view.inspect().find(viewWithAccessibilityIdentifier: "saveStyleName").button().tap()
        #expect(model.styleNames.contains("Locations"))
        #expect(!model.styleNames.contains("Outdoor"))
    }

    @Test func accessibilityActionsMoveStylesAndArrowButtonsAreGone() throws {
        let context = try CrewbaseTestContext()
        let model = context.environment.makeSettingsViewModel()
        let view = SettingsView(model: model)
        let inspection = try view.inspect()
        let buttonIdentifiers = inspection.findAll(ViewType.Button.self).compactMap {
            try? $0.accessibilityIdentifier()
        }

        #expect(!buttonIdentifiers.contains("moveStyleUp.Sports"))
        #expect(!buttonIdentifiers.contains("moveStyleDown.Sports"))

        model.moveStyleUp(named: "Sports")
        #expect(model.styleNames.first == "Sports")

        model.moveStyleDown(named: "Sports")
        #expect(model.styleNames.first == "Outdoor")
    }

    @Test func deletesAStyle() throws {
        let context = try CrewbaseTestContext()
        let model = context.environment.makeSettingsViewModel()
        let view = SettingsView(model: model)

        try view.inspect().find(viewWithAccessibilityIdentifier: "deleteStyle.Social").button().tap()
        #expect(!model.styleNames.contains("Social"))
    }

    @Test func styleRepositoryFailureAppearsInSettingsAlert() throws {
        let model = SettingsViewModel(
            settings: FollowUpSettings(store: InMemorySettingsStore()),
            styles: StyleCatalog(repository: FailingStyleRepository())
        )
        model.newStyleName = "Crew"
        model.addStyle()
        let alert = try SettingsView(model: model).inspect().find(ViewType.Alert.self)

        #expect(try alert.title().string() == "Settings")
        #expect(try alert.message().find(ViewType.Text.self).string() == "Injected repository failure.")
        try alert.dismiss()
        #expect(model.errorMessage == nil)
    }

    @Test(arguments: [
        IntervalStepperCase(identifier: "highInterval", initialValue: 30, tooltip: "Set the high priority follow-up interval"),
        IntervalStepperCase(identifier: "mediumInterval", initialValue: 60, tooltip: "Set the medium priority follow-up interval"),
        IntervalStepperCase(identifier: "lowInterval", initialValue: 90, tooltip: "Set the low priority follow-up interval"),
    ])
    func eachIntervalStepperSupportsIncrementAndDecrement(_ testCase: IntervalStepperCase) throws {
        let context = try CrewbaseTestContext()
        let model = context.environment.makeSettingsViewModel()
        let stepper = try SettingsView(model: model).inspect()
            .find(viewWithAccessibilityIdentifier: testCase.identifier)
            .stepper()

        #expect(try stepper.help().string() == testCase.tooltip)
        try stepper.increment()
        #expect(intervalValue(testCase.identifier, in: model) == testCase.initialValue + 1)
        try stepper.decrement()
        #expect(intervalValue(testCase.identifier, in: model) == testCase.initialValue)
    }

    @Test func resetIntervalsRestoresTheStandardPolicy() throws {
        let context = try CrewbaseTestContext()
        let model = context.environment.makeSettingsViewModel()
        model.policy = FollowUpPolicy(high: 10, medium: 20, low: 30)

        let reset = try SettingsView(model: model).inspect()
            .find(viewWithAccessibilityIdentifier: "resetIntervals")
            .button()
        #expect(try reset.help().string() == "Restore the default follow-up intervals")
        try reset.tap()
        #expect(model.policy == .standard)
    }

    @Test func appearancePickerChangesTheAppAppearance() throws {
        let context = try CrewbaseTestContext()
        let model = context.environment.makeSettingsViewModel()
        let picker = try SettingsView(model: model).inspect()
            .find(viewWithAccessibilityIdentifier: "appearancePicker")
            .picker()

        #expect(try picker.help().string() == "Choose the app appearance")
        #expect(try picker.selectedValue(AppAppearance.self) == .system)
        let labels = try picker.findAll(ViewType.Text.self).map { try $0.string() }
        #expect(labels.contains("System"))
        #expect(labels.contains("Light"))
        #expect(labels.contains("Dark"))
        try picker.select(value: AppAppearance.dark)

        #expect(model.appearance == .dark)
        #expect(context.environment.settings.appearance == .dark)
    }

    @Test func overdueBadgePickerPersistsAndExplainsItsOptions() throws {
        let context = try CrewbaseTestContext()
        let model = context.environment.makeSettingsViewModel()
        let view = SettingsView(model: model)
        let picker = try view.inspect().find(viewWithAccessibilityIdentifier: "overdueBadgeMode").picker()

        #expect(model.overdueBadgeMode == .dockAndApp)
        #expect(try picker.help().string() == "Choose where overdue counts are shown")
        #expect(try picker.selectedValue(OverdueBadgeMode.self) == .dockAndApp)
        let optionLabels = try picker.findAll(ViewType.Text.self).map { try $0.string() }
        #expect(optionLabels.contains("Dock and app"))
        #expect(optionLabels.contains("App only"))
        #expect(optionLabels.contains("Off"))
        #expect(try view.inspect().find(text: "Shows how many contacts are overdue for a follow-up.").string() ==
            "Shows how many contacts are overdue for a follow-up.")
        try picker.select(value: OverdueBadgeMode.appOnly)

        #expect(model.overdueBadgeMode == .appOnly)
        #expect(context.environment.settings.overdueBadgeMode == .appOnly)
        try picker.select(value: OverdueBadgeMode.off)
        #expect(model.overdueBadgeMode == .off)
    }

    @Test func iCloudSyncControlsShowStatusAndRespectTheEnabledSetting() throws {
        let context = try CrewbaseTestContext()
        let model = context.environment.makeSettingsViewModel()
        let view = SettingsView(model: model)
        let inspection = try view.inspect()
        let toggle = try inspection.find(viewWithAccessibilityIdentifier: "iCloudSyncToggle").toggle()
        let syncNow = try inspection.find(viewWithAccessibilityIdentifier: "syncNow").button()

        #expect(model.syncEnabled)
        #expect(model.syncAvailable)
        #expect(!toggle.isDisabled())
        #expect(!syncNow.isDisabled())
        #expect(inspection.findAll(where: {
            try $0.accessibilityIdentifier() == "syncUnavailableNotice"
        }).isEmpty)
        #expect(try inspection.find(viewWithAccessibilityIdentifier: "syncStatus").text().string() == "Not synced yet")
        #expect(try toggle.help().string() ==
            "Keep contacts, categories and follow-up intervals in sync through iCloud Drive")
        #expect(try syncNow.help().string() == "Sync contacts and settings with iCloud Drive now")

        try toggle.tap()

        #expect(!model.syncEnabled)
        #expect(model.syncStatus == .disabled)
        #expect(try view.inspect().find(viewWithAccessibilityIdentifier: "syncNow").button().isDisabled())
    }

    @Test func unavailableICloudSyncShowsOnlyTheNotice() throws {
        let context = try CrewbaseTestContext(syncFileStore: InMemorySyncFileStore(isAvailable: false))
        let model = context.environment.makeSettingsViewModel()
        let inspection = try SettingsView(model: model).inspect()
        let notice = try inspection.find(viewWithAccessibilityIdentifier: "syncUnavailableNotice")

        #expect(!model.syncAvailable)
        #expect(!model.syncEnabled)
        #expect(model.syncStatus == .unavailable)
        #expect(try notice.help().string() == "iCloud Drive isn't turned on, so sync can't run")
        #expect(try inspection.find(text: "iCloud Drive is off on this Mac").string() ==
            "iCloud Drive is off on this Mac")
        #expect(try inspection.find(text: "Crewbase syncs through iCloud Drive. To use it, turn on iCloud Drive in System Settings → your name → iCloud, then come back here.").string() ==
            "Crewbase syncs through iCloud Drive. To use it, turn on iCloud Drive in System Settings → your name → iCloud, then come back here.")
        for identifier in ["iCloudSyncToggle", "syncNow", "syncStatus"] {
            #expect(inspection.findAll(where: {
                try $0.accessibilityIdentifier() == identifier
            }).isEmpty)
        }
    }

    @Test func availabilityFlipOnSettingsAppearanceShowsControlsAndStartsSync() async throws {
        let store = InMemorySyncFileStore(isAvailable: false)
        let context = try CrewbaseTestContext(syncFileStore: store)
        let model = context.environment.makeSettingsViewModel()
        let view = SettingsView(model: model)
        let unavailable = try view.inspect()

        #expect(!model.syncAvailable)
        #expect(unavailable.findAll(where: {
            try $0.accessibilityIdentifier() == "syncUnavailableNotice"
        }).count == 1)

        store.isAvailable = true
        try unavailable.vStack().callOnAppear()
        for _ in 0..<100 where store.writeCount == 0 {
            await Task.yield()
        }

        let available = try view.inspect()
        #expect(model.syncAvailable)
        #expect(model.syncEnabled)
        #expect(store.readCount == 1)
        #expect(store.writeCount == 1)
        #expect(available.findAll(where: {
            try $0.accessibilityIdentifier() == "syncUnavailableNotice"
        }).isEmpty)
        #expect(available.findAll(where: {
            try $0.accessibilityIdentifier() == "iCloudSyncToggle"
        }).count == 1)
        #expect(available.findAll(where: {
            try $0.accessibilityIdentifier() == "syncStatus"
        }).count == 1)
        #expect(available.findAll(where: {
            try $0.accessibilityIdentifier() == "syncNow"
        }).count == 1)
    }

    @Test func syncNowButtonStartsASync() async throws {
        let store = InMemorySyncFileStore()
        let context = try CrewbaseTestContext(syncFileStore: store)
        let model = context.environment.makeSettingsViewModel()
        let syncNow = try SettingsView(model: model).inspect()
            .find(viewWithAccessibilityIdentifier: "syncNow")
            .button()

        try syncNow.tap()
        for _ in 0..<100 where store.writeCount == 0 {
            await Task.yield()
        }

        #expect(store.writeCount == 1)
        #expect(model.syncStatus == .synced(context.dateProvider.now()))
    }

    private func intervalValue(_ identifier: String, in model: SettingsViewModel) -> Int {
        switch identifier {
        case "highInterval": model.policy.high
        case "mediumInterval": model.policy.medium
        default: model.policy.low
        }
    }
}
