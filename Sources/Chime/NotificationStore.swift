import Foundation
import os

protocol NotificationStoring: Sendable {
    func load() -> [NotificationItem]
    func save(_ items: [NotificationItem])
}

struct FileNotificationStore: NotificationStoring {
    private static let logger = Logger(subsystem: "local.chime", category: "NotificationStore")
    let fileURL: URL

    init(fileURL: URL = Self.defaultFileURL()) {
        self.fileURL = fileURL
    }

    static func defaultFileURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return appSupport
            .appendingPathComponent("Chime", isDirectory: true)
            .appendingPathComponent("notifications.json")
    }

    func load() -> [NotificationItem] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return []
        }
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            Self.logger.error("Failed to read notifications file: \(error.localizedDescription, privacy: .public)")
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode([NotificationItem].self, from: data)
        } catch {
            Self.logger.error("Failed to decode notifications file: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    func save(_ items: [NotificationItem]) {
        do {
            let directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(items)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            Self.logger.error("Failed to persist notifications: \(error.localizedDescription, privacy: .public)")
        }
    }
}
