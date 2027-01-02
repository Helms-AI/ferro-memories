import CoreFoundation
import Foundation

// MARK: - Darwin Cross-Process Notification Helper

public final class DarwinNotificationToken: @unchecked Sendable {
    private var active = true
    private let name: String
    private let observerPointer: UnsafeMutableRawPointer

    fileprivate init(name: String, observerPointer: UnsafeMutableRawPointer) {
        self.name = name
        self.observerPointer = observerPointer
    }

    public func cancel() {
        guard active else { return }
        active = false
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let cfName = CFNotificationName(name as CFString)
        CFNotificationCenterRemoveObserver(center, observerPointer, cfName, nil)
        Unmanaged<AnyObject>.fromOpaque(observerPointer).release()
    }

    deinit {
        cancel()
    }
}

public enum DarwinNotify {
    private final class Box: @unchecked Sendable {
        let handler: @Sendable () -> Void
        init(_ handler: @escaping @Sendable () -> Void) { self.handler = handler }
    }

    public static func post(_ name: String) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let cfName = CFNotificationName(name as CFString)
        CFNotificationCenterPostNotification(center, cfName, nil, nil, true)
    }

    public static func observe(_ name: String, handler: @escaping @Sendable () -> Void) -> DarwinNotificationToken {
        let box = Box(handler)
        let ptr = Unmanaged.passRetained(box).toOpaque()
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let callback: CFNotificationCallback = { _, observer, _, _, _ in
            guard let observer else { return }
            let box = Unmanaged<Box>.fromOpaque(observer).takeUnretainedValue()
            box.handler()
        }
        CFNotificationCenterAddObserver(
            center,
            ptr,
            callback,
            name as CFString,
            nil,
            .deliverImmediately
        )
        return DarwinNotificationToken(name: name, observerPointer: ptr)
    }
}

// MARK: - Persisted Preferences (`~/.ferro-memories/preferences.json`)

public struct AppPreferences: Codable, Sendable, Equatable {
    public var themeId: String
    public var defaultLanding: String
    public var pinnedPillars: [String]
    public var trayOnlyMode: Bool
    public var sleepSchedule: String
    public var selectedSleepLlmId: String
    public var autoPruneEnabled: Bool
    public var stageAirlockEnabled: Bool
    public var enabledTransports: [String]
    public var selectedCoreMlModel: String
    public var activeLens: ContextLens
    public var activeEmbedderId: String

    public static let defaultPinnedPillars: [String] = [
        "brain_overview",
        "knowledge_graph",
        "search_debugger",
        "brain_activity_sleep",
        "synapse_mesh",
        "vaults_routing",
        "harness_embedder",
        "settings_cli_mcp",
    ]

    public init(
        themeId: String = "system",
        defaultLanding: String = "brain_overview",
        pinnedPillars: [String] = AppPreferences.defaultPinnedPillars,
        trayOnlyMode: Bool = false,
        sleepSchedule: String = "Idle on AC (Recommended)",
        selectedSleepLlmId: String = "apple-foundation-models",
        autoPruneEnabled: Bool = true,
        stageAirlockEnabled: Bool = true,
        enabledTransports: [String] = ["git-ref"],
        selectedCoreMlModel: String = "bge-small-en-v1.5",
        activeLens: ContextLens = .auto,
        activeEmbedderId: String = SmartAutoDetect.recommendedEmbedderId()
    ) {
        self.themeId = themeId
        self.defaultLanding = defaultLanding
        self.pinnedPillars = pinnedPillars
        self.trayOnlyMode = trayOnlyMode
        self.sleepSchedule = sleepSchedule
        self.selectedSleepLlmId = selectedSleepLlmId
        self.autoPruneEnabled = autoPruneEnabled
        self.stageAirlockEnabled = stageAirlockEnabled
        self.enabledTransports = enabledTransports
        self.selectedCoreMlModel = selectedCoreMlModel
        self.activeLens = activeLens
        self.activeEmbedderId = activeEmbedderId
    }

    enum CodingKeys: String, CodingKey {
        case themeId, defaultLanding, pinnedPillars, trayOnlyMode
        case sleepSchedule, selectedSleepLlmId, autoPruneEnabled, stageAirlockEnabled
        case enabledTransports, selectedCoreMlModel, activeLens, activeEmbedderId
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppPreferences()
        self.themeId = try c.decodeIfPresent(String.self, forKey: .themeId) ?? d.themeId
        self.defaultLanding = try c.decodeIfPresent(String.self, forKey: .defaultLanding) ?? d.defaultLanding
        self.pinnedPillars = try c.decodeIfPresent([String].self, forKey: .pinnedPillars) ?? d.pinnedPillars
        self.trayOnlyMode = try c.decodeIfPresent(Bool.self, forKey: .trayOnlyMode) ?? d.trayOnlyMode
        self.sleepSchedule = try c.decodeIfPresent(String.self, forKey: .sleepSchedule) ?? d.sleepSchedule
        self.selectedSleepLlmId = try c.decodeIfPresent(String.self, forKey: .selectedSleepLlmId) ?? d.selectedSleepLlmId
        self.autoPruneEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoPruneEnabled) ?? d.autoPruneEnabled
        self.stageAirlockEnabled = try c.decodeIfPresent(Bool.self, forKey: .stageAirlockEnabled) ?? d.stageAirlockEnabled
        self.enabledTransports = try c.decodeIfPresent([String].self, forKey: .enabledTransports) ?? d.enabledTransports
        self.selectedCoreMlModel = try c.decodeIfPresent(String.self, forKey: .selectedCoreMlModel) ?? d.selectedCoreMlModel
        self.activeLens = try c.decodeIfPresent(ContextLens.self, forKey: .activeLens) ?? d.activeLens
        self.activeEmbedderId = try c.decodeIfPresent(String.self, forKey: .activeEmbedderId) ?? d.activeEmbedderId
    }
}

public final class PreferencesStore: @unchecked Sendable {
    public let fileURL: URL
    private let lock = NSLock()
    private var prefs: AppPreferences
    private let postsNotifications: Bool

    public static func defaultURL() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".ferro-memories", isDirectory: true)
            .appendingPathComponent("preferences.json")
    }

    public init(fileURL: URL = PreferencesStore.defaultURL(), postsNotifications: Bool = true) {
        self.fileURL = fileURL
        self.postsNotifications = postsNotifications
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(AppPreferences.self, from: data) {
            self.prefs = decoded
        } else {
            self.prefs = AppPreferences()
        }
    }

    public var current: AppPreferences {
        lock.lock()
        defer { lock.unlock() }
        return prefs
    }

    /// The settings as they are on disk now, for a process that runs beside the app.
    public var latest: AppPreferences {
        reload()
        return current
    }

    public func update(_ transform: (inout AppPreferences) -> Void) {
        lock.lock()
        transform(&prefs)
        let updated = prefs
        lock.unlock()
        save(updated)
    }

    public func replace(_ prefs: AppPreferences) {
        lock.lock()
        self.prefs = prefs
        lock.unlock()
        save(prefs)
    }

    public func reload() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(AppPreferences.self, from: data) else {
            return
        }
        lock.lock()
        prefs = decoded
        lock.unlock()
    }

    public func observeChanges(handler: @escaping @Sendable () -> Void) -> DarwinNotificationToken {
        DarwinNotify.observe(FerroMemoriesConstants.prefsChangedNotification) { [weak self] in
            self?.reload()
            handler()
        }
    }

    private func save(_ prefs: AppPreferences) {
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(prefs) {
            try? data.write(to: fileURL, options: .atomic)
            if postsNotifications {
                DarwinNotify.post(FerroMemoriesConstants.prefsChangedNotification)
            }
        }
    }
}
