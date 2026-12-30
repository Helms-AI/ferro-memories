import Foundation
import os

// MARK: - Append-Only Redacted Audit Log (`~/.ferro-memories/audit.jsonl`)

public final class AuditLogStore: @unchecked Sendable {
    public let fileURL: URL
    private let lock = OSAllocatedUnfairLock<Void>(initialState: ())
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let postsNotifications: Bool

    public static func defaultURL() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".ferro-memories", isDirectory: true)
            .appendingPathComponent("audit.jsonl")
    }

    public init(fileURL: URL = AuditLogStore.defaultURL(), postsNotifications: Bool = true) {
        self.fileURL = fileURL
        self.postsNotifications = postsNotifications
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.sortedKeys]
        self.encoder = enc
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec
    }

    public func append(_ rawEvent: AuditEvent) {
        let redactedDetail = RedactorChain.shared.redact(rawEvent.detail).text
        let safeEvent = AuditEvent(
            id: rawEvent.id,
            timestamp: rawEvent.timestamp,
            command: rawEvent.command,
            harness: rawEvent.harness,
            atomId: rawEvent.atomId,
            detail: redactedDetail,
            ok: rawEvent.ok,
            errorCode: rawEvent.errorCode,
            latencyMs: rawEvent.latencyMs
        )
        let didWrite = lock.withLock { () -> Bool in
            let dir = fileURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            guard var line = try? encoder.encode(safeEvent) else { return false }
            line.append(0x0A)
            if !FileManager.default.fileExists(atPath: fileURL.path) {
                FileManager.default.createFile(atPath: fileURL.path, contents: nil)
            }
            guard let handle = try? FileHandle(forWritingTo: fileURL) else { return false }
            defer { try? handle.close() }
            do {
                try handle.seekToEnd()
                try handle.write(contentsOf: line)
                return true
            } catch {
                return false
            }
        }
        if didWrite && postsNotifications {
            DarwinNotify.post(FerroMemoriesConstants.auditChangedNotification)
        }
    }

    public func allEvents() -> [AuditEvent] {
        lock.withLock {
            guard let data = try? Data(contentsOf: fileURL),
                  let text = String(data: data, encoding: .utf8) else {
                return []
            }
            return text.split(separator: "\n").compactMap { line in
                try? decoder.decode(AuditEvent.self, from: Data(line.utf8))
            }
        }
    }

    public func tail(limit: Int = 50) -> [AuditEvent] {
        guard limit > 0 else { return [] }
        let events = allEvents()
        if events.count <= limit { return events }
        return Array(events.suffix(limit))
    }

    public func clear() {
        lock.withLock {
            try? FileManager.default.removeItem(at: fileURL)
        }
        if postsNotifications {
            DarwinNotify.post(FerroMemoriesConstants.auditChangedNotification)
        }
    }

    public func observeChanges(_ handler: @escaping @Sendable () -> Void) -> DarwinNotificationToken {
        DarwinNotify.observe(FerroMemoriesConstants.auditChangedNotification) {
            handler()
        }
    }
}
