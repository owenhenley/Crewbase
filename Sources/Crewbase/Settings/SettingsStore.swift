import Foundation
import Observation

protocol SettingsStore: AnyObject {
    func data(forKey key: String) -> Data?
    func set(_ value: Data?, forKey key: String)
}

final class UserDefaultsSettingsStore: SettingsStore {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func data(forKey key: String) -> Data? {
        defaults.data(forKey: key)
    }

    func set(_ value: Data?, forKey key: String) {
        defaults.set(value, forKey: key)
    }
}

final class InMemorySettingsStore: SettingsStore {
    private var values: [String: Data] = [:]

    func data(forKey key: String) -> Data? {
        values[key]
    }

    func set(_ value: Data?, forKey key: String) {
        values[key] = value
    }
}

@MainActor
@Observable
final class FollowUpSettings {
    private let store: SettingsStore
    private let policyKey = "followUpPolicy"
    private let badgeModeKey = "overdueBadgeMode"
    private let legacyBadgeKey = "showOverdueBadges"
    private let visibleColumnsKey = "visibleColumns"
    private let contactGroupingKey = "contactGrouping"
    private let appearanceKey = "appAppearance"
    private let syncEnabledKey = "iCloudSyncEnabled"
    private let deviceIDKey = "syncDeviceID"
    private let stylesUpdatedAtKey = "syncStylesUpdatedAt"
    private let policyUpdatedAtKey = "syncPolicyUpdatedAt"
    private let dateProvider: DateProvider
    private var isApplyingRemotePolicy = false
    private var isApplyingDefaultSyncPreference = false

    var onPolicyChange: (() -> Void)?
    var onSyncEnabledChange: (() -> Void)?

    var policy: FollowUpPolicy {
        didSet {
            guard policy != oldValue else {
                savePolicy()
                return
            }
            savePolicy()
            guard !isApplyingRemotePolicy else { return }
            policyUpdatedAt = dateProvider.now()
            save(policyUpdatedAt, forKey: policyUpdatedAtKey)
            onPolicyChange?()
        }
    }

    var overdueBadgeMode: OverdueBadgeMode {
        didSet { saveBadgeMode() }
    }

    var visibleColumns: Set<ContactColumn> {
        didSet { saveVisibleColumns() }
    }

    var contactGrouping: ContactGrouping {
        didSet { saveContactGrouping() }
    }

    var appearance: AppAppearance {
        didSet { saveAppearance() }
    }

    var syncEnabled: Bool {
        didSet {
            guard syncEnabled != oldValue else { return }
            if !isApplyingDefaultSyncPreference {
                hasExplicitSyncPreference = true
            }
            guard let data = try? JSONEncoder().encode(syncEnabled) else { return }
            store.set(data, forKey: syncEnabledKey)
            if !isApplyingDefaultSyncPreference {
                onSyncEnabledChange?()
            }
        }
    }

    let deviceID: UUID
    private(set) var hasExplicitSyncPreference: Bool
    private(set) var stylesUpdatedAt: Date
    private(set) var policyUpdatedAt: Date
    private(set) var needsInitialStylesTimestampBootstrap: Bool

    init(
        store: SettingsStore,
        dateProvider: DateProvider = SystemDateProvider(),
        syncAvailable: Bool = false
    ) {
        self.store = store
        self.dateProvider = dateProvider
        var migratedLegacyBadgeMode = false
        if let data = store.data(forKey: policyKey),
           let decoded = try? JSONDecoder().decode(FollowUpPolicy.self, from: data) {
            policy = decoded
        } else {
            policy = .standard
        }
        if let data = store.data(forKey: badgeModeKey) {
            overdueBadgeMode = (try? JSONDecoder().decode(OverdueBadgeMode.self, from: data)) ?? .dockAndApp
        } else if let data = store.data(forKey: legacyBadgeKey),
                  let wasEnabled = try? JSONDecoder().decode(Bool.self, from: data) {
            overdueBadgeMode = wasEnabled ? .dockAndApp : .off
            migratedLegacyBadgeMode = true
        } else {
            overdueBadgeMode = .dockAndApp
        }
        if let data = store.data(forKey: visibleColumnsKey),
           let rawValues = try? JSONDecoder().decode([String].self, from: data) {
            visibleColumns = Set(rawValues.compactMap(ContactColumn.init(rawValue:)))
        } else {
            visibleColumns = Set(ContactColumn.allCases)
        }
        if let data = store.data(forKey: contactGroupingKey),
           let decoded = try? JSONDecoder().decode(ContactGrouping.self, from: data) {
            contactGrouping = decoded
        } else {
            contactGrouping = .none
        }
        if let data = store.data(forKey: appearanceKey),
           let decoded = try? JSONDecoder().decode(AppAppearance.self, from: data) {
            appearance = decoded
        } else {
            appearance = .system
        }
        if let data = store.data(forKey: syncEnabledKey),
           let decoded = try? JSONDecoder().decode(Bool.self, from: data) {
            hasExplicitSyncPreference = true
            syncEnabled = decoded
        } else {
            hasExplicitSyncPreference = false
            syncEnabled = syncAvailable
        }
        if let data = store.data(forKey: deviceIDKey),
           let decoded = UUID(uuidString: String(decoding: data, as: UTF8.self)) {
            deviceID = decoded
        } else {
            let newID = UUID()
            deviceID = newID
            store.set(Data(newID.uuidString.utf8), forKey: deviceIDKey)
        }
        stylesUpdatedAt = Self.decodeDate(store.data(forKey: stylesUpdatedAtKey)) ?? .distantPast
        policyUpdatedAt = Self.decodeDate(store.data(forKey: policyUpdatedAtKey))
            ?? (store.data(forKey: policyKey) == nil ? .distantPast : dateProvider.now())
        needsInitialStylesTimestampBootstrap = store.data(forKey: stylesUpdatedAtKey) == nil
        if store.data(forKey: stylesUpdatedAtKey) == nil {
            save(stylesUpdatedAt, forKey: stylesUpdatedAtKey)
        }
        if store.data(forKey: policyUpdatedAtKey) == nil {
            save(policyUpdatedAt, forKey: policyUpdatedAtKey)
        }
        if migratedLegacyBadgeMode {
            saveBadgeMode()
        }
    }

    func reset() {
        policy = .standard
    }

    func enableSyncByDefaultIfNeeded() {
        guard !hasExplicitSyncPreference else { return }
        isApplyingDefaultSyncPreference = true
        syncEnabled = true
        isApplyingDefaultSyncPreference = false
    }

    func markStylesChanged(at date: Date) {
        stylesUpdatedAt = date
        needsInitialStylesTimestampBootstrap = false
        save(date, forKey: stylesUpdatedAtKey)
    }

    func applyRemoteStylesUpdatedAt(_ date: Date) {
        stylesUpdatedAt = date
        needsInitialStylesTimestampBootstrap = false
        save(date, forKey: stylesUpdatedAtKey)
    }

    func applyRemotePolicy(_ policy: FollowUpPolicy, updatedAt: Date) {
        isApplyingRemotePolicy = true
        self.policy = policy
        policyUpdatedAt = updatedAt
        isApplyingRemotePolicy = false
        savePolicy()
        save(updatedAt, forKey: policyUpdatedAtKey)
    }

    private func savePolicy() {
        guard let data = try? JSONEncoder().encode(policy) else { return }
        store.set(data, forKey: policyKey)
    }

    private func saveBadgeMode() {
        guard let data = try? JSONEncoder().encode(overdueBadgeMode) else { return }
        store.set(data, forKey: badgeModeKey)
    }

    private func saveVisibleColumns() {
        let rawValues = ContactColumn.allCases
            .filter(visibleColumns.contains)
            .map(\.rawValue)
        guard let data = try? JSONEncoder().encode(rawValues) else { return }
        store.set(data, forKey: visibleColumnsKey)
    }

    private func saveContactGrouping() {
        guard let data = try? JSONEncoder().encode(contactGrouping) else { return }
        store.set(data, forKey: contactGroupingKey)
    }

    private func saveAppearance() {
        guard let data = try? JSONEncoder().encode(appearance) else { return }
        store.set(data, forKey: appearanceKey)
    }

    private func save(_ date: Date, forKey key: String) {
        guard let data = try? JSONEncoder().encode(date) else { return }
        store.set(data, forKey: key)
    }

    private static func decodeDate(_ data: Data?) -> Date? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(Date.self, from: data)
    }
}
