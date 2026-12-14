import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

/// One magpie Perch knows (1.4 多台电脑). magpie doesn't report a
/// computer name, so the name is the person's, else the 地址's host.
struct Computer: Codable, Equatable, Hashable, Identifiable, Sendable {
    /// A random UUID; also names the computer's Keychain item.
    var id: String
    /// What the person called it, else the host part of the address.
    var name: String
    /// The normalized gateway base URL (see `MagpieAddress.normalize`).
    var address: URL
    /// The last time magpie answered on it.
    var lastConnected: Date?
}

/// Widget kind identifiers shared between the app and PerchWidget.
enum PerchWidgetKind {
    static let quotas = "PerchQuotaWidget"
}

/// Shared App Group storage and Keychain identifiers used by both the main
/// app and `PerchWidget`. Falls back gracefully to standard locations when
/// App Group entitlements are unavailable (e.g. unsigned Simulator builds).
enum SharedStorage {
    static let computersKey = "perch.computers"
    static let currentKey = "perch.computer"
    static let legacyAddressKey = "perch.address"

    /// The main app's bundle identifier, identical across app and widget targets.
    static let appBundleID: String = {
        if let configured = infoString("PerchAppBundleID") { return configured }
        let raw = Bundle.main.bundleIdentifier ?? "perch"
        if raw.hasSuffix(".widget") { return String(raw.dropLast(".widget".count)) }
        return raw
    }()

    /// The App Group identifier shared between Perch and PerchWidget.
    static let appGroupID: String = {
        if let configured = infoString("PerchAppGroup") { return configured }
        return "group.\(appBundleID)"
    }()

    /// The shared Keychain access group (`<TeamPrefix><BundleID>`), or nil
    /// when not configured / unsigned (so Keychain falls back to default).
    static let keychainAccessGroup: String? = {
        guard let raw = infoString("PerchKeychainAccessGroup") else { return nil }
        // Unexpanded `$(AppIdentifierPrefix)` or a bare bundle id without
        // a team prefix isn't a valid shared access group.
        guard raw.contains("."), raw != appBundleID else { return nil }
        return raw
    }()

    /// Shared `UserDefaults` for computers and selection.
    static var userDefaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    /// Shared disk cache directory for `SnapshotCache`.
    static var cacheRoot: URL {
        if let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            return container.appending(path: "Library/Caches/perch", directoryHint: .isDirectory)
        }
        return URL.cachesDirectory.appending(path: "perch", directoryHint: .isDirectory)
    }

    /// Reads saved computers from `defaults`.
    static func loadComputers(from defaults: UserDefaults = userDefaults) -> [Computer] {
        guard let data = defaults.data(forKey: computersKey),
              let list = try? JSONDecoder().decode([Computer].self, from: data)
        else { return [] }
        return list
    }

    /// Reads the currently selected computer id from `defaults`.
    static func currentComputerID(from defaults: UserDefaults = userDefaults) -> String? {
        let list = loadComputers(from: defaults)
        let saved = defaults.string(forKey: currentKey)
        return list.contains { $0.id == saved } ? saved : list.first?.id
    }

    /// Resolves a specific computer id (from widget configuration), falling
    /// back to the app's currently selected computer.
    static func resolveComputer(id: String? = nil, from defaults: UserDefaults = userDefaults) -> Computer? {
        let list = loadComputers(from: defaults)
        if let id, let matched = list.first(where: { $0.id == id }) { return matched }
        let selected = defaults.string(forKey: currentKey)
        return list.first(where: { $0.id == selected }) ?? list.first
    }

    /// One-way, idempotent migration from pre-widget `UserDefaults.standard`
    /// and app-local caches into the shared App Group container.
    static func migrateIfNeeded() {
        let shared = userDefaults
        if shared !== UserDefaults.standard {
            migrateUserDefaults(from: .standard, to: shared)
        }
        let legacyCache = URL.cachesDirectory.appending(path: "perch", directoryHint: .isDirectory)
        let sharedCache = cacheRoot
        if legacyCache.standardizedFileURL != sharedCache.standardizedFileURL {
            migrateCache(from: legacyCache, to: sharedCache)
        }
    }

    /// Copies computer settings from `source` to `destination` when `destination`
    /// does not already hold saved computers.
    static func migrateUserDefaults(from source: UserDefaults, to destination: UserDefaults) {
        guard destination.data(forKey: computersKey) == nil else { return }
        if let data = source.data(forKey: computersKey) {
            destination.set(data, forKey: computersKey)
            if let current = source.string(forKey: currentKey) {
                destination.set(current, forKey: currentKey)
            }
        } else if destination.string(forKey: legacyAddressKey) == nil,
                  let legacy = source.string(forKey: legacyAddressKey) {
            destination.set(legacy, forKey: legacyAddressKey)
        }
    }

    /// Copies cached snapshots from `source` to `destination` without
    /// overwriting newer files already in `destination`.
    static func migrateCache(from source: URL, to destination: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: source.path),
              let computers = try? fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
        else { return }
        for dir in computers {
            let targetDir = destination.appending(path: dir.lastPathComponent, directoryHint: .isDirectory)
            guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            try? fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
            for file in files {
                let targetFile = targetDir.appending(path: file.lastPathComponent, directoryHint: .notDirectory)
                guard !fm.fileExists(atPath: targetFile.path) else { continue }
                try? fm.copyItem(at: file, to: targetFile)
            }
        }
    }

    private static func infoString(_ key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("$(") else { return nil }
        return trimmed
    }
}

/// Triggers a WidgetKit timeline reload for the quota widget.
enum WidgetReload {
    static func quotas() {
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadTimelines(ofKind: PerchWidgetKind.quotas)
        #endif
    }
}
