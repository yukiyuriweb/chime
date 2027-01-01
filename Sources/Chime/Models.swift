import Foundation

struct ChatworkRoom: Codable, Identifiable, Equatable, Sendable {
    let roomId: Int
    let name: String
    let type: String
    let unreadNum: Int
    let mentionNum: Int
    let iconPath: String?
    let lastUpdateTime: TimeInterval

    var id: Int { roomId }
    var hasMention: Bool { mentionNum > 0 }
    var lastUpdateDate: Date { Date(timeIntervalSince1970: lastUpdateTime) }

    var roomURL: URL? {
        URL(string: "https://www.chatwork.com/#!rid\(roomId)")
    }

    var iconURL: URL? {
        guard let iconPath, !iconPath.isEmpty else { return nil }
        return URL(string: iconPath)
    }

    enum CodingKeys: String, CodingKey {
        case roomId = "room_id"
        case name
        case type
        case unreadNum = "unread_num"
        case mentionNum = "mention_num"
        case iconPath = "icon_path"
        case lastUpdateTime = "last_update_time"
    }

    /// Filters to unread rooms and sorts mentions first, then most recently updated.
    static func unreadSorted(_ rooms: [ChatworkRoom]) -> [ChatworkRoom] {
        rooms
            .filter { $0.unreadNum > 0 }
            .sorted { lhs, rhs in
                if lhs.hasMention != rhs.hasMention {
                    return lhs.hasMention && !rhs.hasMention
                }
                if lhs.lastUpdateTime != rhs.lastUpdateTime {
                    return lhs.lastUpdateTime > rhs.lastUpdateTime
                }
                return lhs.roomId < rhs.roomId
            }
    }
}

struct ChatworkMe: Codable, Equatable, Sendable {
    let accountId: Int
    let name: String

    enum CodingKeys: String, CodingKey {
        case accountId = "account_id"
        case name
    }
}

struct ChatworkMessageAccount: Codable, Equatable, Sendable {
    let accountId: Int
    let name: String
    let avatarImageURL: String?

    enum CodingKeys: String, CodingKey {
        case accountId = "account_id"
        case name
        case avatarImageURL = "avatar_image_url"
    }
}

struct ChatworkMessage: Codable, Identifiable, Equatable, Sendable {
    let messageId: String
    let account: ChatworkMessageAccount
    let body: String
    let sendTime: TimeInterval
    let updateTime: TimeInterval

    var id: String { messageId }

    enum CodingKeys: String, CodingKey {
        case messageId = "message_id"
        case account
        case body
        case sendTime = "send_time"
        case updateTime = "update_time"
    }
}

struct MessagePreview: Equatable, Sendable {
    let senderName: String
    let body: String
    let lastUpdateTime: TimeInterval

    init(senderName: String, body: String, lastUpdateTime: TimeInterval) {
        self.senderName = senderName
        self.body = body
        self.lastUpdateTime = lastUpdateTime
    }

    init(message: ChatworkMessage, lastUpdateTime: TimeInterval) {
        self.senderName = message.account.name
        self.body = Self.formatBody(message.body)
        self.lastUpdateTime = lastUpdateTime
    }

    private static let tagRegex = try? NSRegularExpression(
        pattern: #"\[(?:/?(?:info|title|code|qt|hr|download|preview)|To:\d+|rp\s+[^\]]+|qtmeta\s+[^\]]+|picon(?:name)?:\d+|download:\d+|preview\s+[^\]]+)\]"#,
        options: []
    )

    /// Strips Chatwork markup tags and collapses excess blank lines for compact preview display.
    static func formatBody(_ raw: String) -> String {
        var text = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        // Replace [toall] with a readable label.
        text = text.replacingOccurrences(of: "[toall]", with: "TO ALL")

        // Remove Chatwork markup tags such as [To:123], [rp aid=1 to=2-3], [qtmeta ...], [info], [/info], etc.
        if let regex = tagRegex {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            text = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "")
        }

        // Trim each line and drop empty lines so the first 2-3 lines carry actual content.
        let lines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        return lines.joined(separator: "\n")
    }
}

enum BadgeCountMode: String, CaseIterable, Identifiable, Sendable {
    case unreadMessages
    case unreadRooms

    var id: String { rawValue }
}

// MARK: - Unified Notification Model

enum NotificationPriority: String, Codable, Comparable, Sendable {
    case normal
    case high

    private var sortRank: Int {
        switch self {
        case .normal: 0
        case .high: 1
        }
    }

    static func < (lhs: NotificationPriority, rhs: NotificationPriority) -> Bool {
        lhs.sortRank < rhs.sortRank
    }

    init(parsing raw: String?) {
        switch raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "high", "urgent", "critical":
            self = .high
        default:
            self = .normal
        }
    }
}

struct NotificationItem: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let source: String
    let title: String
    let subtitle: String?
    let body: String?
    let urlString: String?
    let iconURLString: String?
    let iconSymbol: String?
    let priority: NotificationPriority
    let count: Int
    let timestamp: Date
    let isDismissible: Bool

    var isHighPriority: Bool { priority == .high }

    private static let allowedURLSchemes: Set<String> = ["http", "https", "file"]

    var url: URL? {
        guard let urlString, !urlString.isEmpty else { return nil }
        if urlString.hasPrefix("/"), !urlString.hasPrefix("//") {
            return URL(fileURLWithPath: urlString)
        }
        guard let parsed = URL(string: urlString),
              let scheme = parsed.scheme?.lowercased(),
              Self.allowedURLSchemes.contains(scheme)
        else {
            return nil
        }
        return parsed
    }

    var iconURL: URL? {
        guard let iconURLString, !iconURLString.isEmpty else { return nil }
        return URL(string: iconURLString)
    }

    var sourceDisplayName: String {
        switch source.lowercased() {
        case "chatwork":
            return "Chatwork"
        case "alpha":
            return "Alpha"
        case "claude-code", "claudecode", "claude":
            return "Claude Code"
        case "antigravity":
            return "Antigravity"
        default:
            return source
        }
    }

    var defaultSourceSymbol: String {
        if let iconSymbol, !iconSymbol.isEmpty {
            return iconSymbol
        }
        switch source.lowercased() {
        case "chatwork":
            return "bubble.left.and.bubble.right.fill"
        case "alpha":
            return "chart.line.uptrend.xyaxis"
        case "claude-code", "claudecode", "claude":
            return "terminal.fill"
        case "antigravity":
            return "sparkles"
        default:
            return "bell.fill"
        }
    }

    init(
        id: String,
        source: String,
        title: String,
        subtitle: String? = nil,
        body: String? = nil,
        urlString: String? = nil,
        iconURLString: String? = nil,
        iconSymbol: String? = nil,
        priority: NotificationPriority = .normal,
        count: Int = 1,
        timestamp: Date = Date(),
        isDismissible: Bool = true
    ) {
        self.id = id
        self.source = source
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.urlString = urlString
        self.iconURLString = iconURLString
        self.iconSymbol = iconSymbol
        self.priority = priority
        self.count = min(max(1, count), 9_999)
        self.timestamp = timestamp
        self.isDismissible = isDismissible
    }

    static func fromChatworkRoom(_ room: ChatworkRoom, preview: MessagePreview?) -> NotificationItem {
        let subtitle: String?
        if let preview, room.type != "direct", !preview.senderName.isEmpty {
            subtitle = preview.senderName
        } else {
            subtitle = nil
        }

        let fallbackSymbol: String
        switch room.type {
        case "direct": fallbackSymbol = "person.fill"
        case "my": fallbackSymbol = "bookmark.fill"
        default: fallbackSymbol = "person.2.fill"
        }

        let trimmedBody = preview?.body.trimmingCharacters(in: .whitespacesAndNewlines)
        return NotificationItem(
            id: "chatwork:\(room.roomId)",
            source: "chatwork",
            title: room.name,
            subtitle: subtitle,
            body: (trimmedBody?.isEmpty == false) ? trimmedBody : nil,
            urlString: room.roomURL?.absoluteString,
            iconURLString: room.iconPath,
            iconSymbol: fallbackSymbol,
            priority: room.hasMention ? .high : .normal,
            count: room.unreadNum,
            timestamp: room.lastUpdateDate,
            isDismissible: false
        )
    }

    /// Sorts high-priority items first, then newest timestamp, then id for deterministic ordering.
    static func sorted(_ items: [NotificationItem]) -> [NotificationItem] {
        items.sorted { lhs, rhs in
            if lhs.priority != rhs.priority {
                return lhs.priority > rhs.priority
            }
            if lhs.timestamp != rhs.timestamp {
                return lhs.timestamp > rhs.timestamp
            }
            return lhs.id < rhs.id
        }
    }
}

enum NotificationPayloadError: LocalizedError, Equatable, Sendable {
    case missingTitle
    case invalidJSON

    var errorDescription: String? {
        switch self {
        case .missingTitle:
            return "Field 'title' is required."
        case .invalidJSON:
            return "Invalid JSON payload."
        }
    }
}

struct IncomingNotificationPayload: Codable, Sendable {
    let id: String?
    let source: String?
    let title: String?
    let subtitle: String?
    let body: String?
    let url: String?
    let priority: String?
    let count: Int?
    let timestamp: TimeInterval?

    func toNotificationItem() throws -> NotificationItem {
        let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmedTitle.isEmpty else {
            throw NotificationPayloadError.missingTitle
        }

        let trimmedSource = source?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let normalizedSource = trimmedSource.isEmpty ? "custom" : trimmedSource.lowercased()

        let trimmedID = id?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolvedID = trimmedID.isEmpty ? "\(normalizedSource):\(UUID().uuidString.lowercased())" : trimmedID

        let trimmedSubtitle = subtitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBody = body?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedURL = url?.trimmingCharacters(in: .whitespacesAndNewlines)

        return NotificationItem(
            id: resolvedID,
            source: normalizedSource,
            title: trimmedTitle,
            subtitle: (trimmedSubtitle?.isEmpty == false) ? trimmedSubtitle : nil,
            body: (trimmedBody?.isEmpty == false) ? trimmedBody : nil,
            urlString: (trimmedURL?.isEmpty == false) ? trimmedURL : nil,
            priority: NotificationPriority(parsing: priority),
            count: max(1, count ?? 1),
            timestamp: timestamp.map { Date(timeIntervalSince1970: $0) } ?? Date(),
            isDismissible: true
        )
    }
}

enum RelativeTimeFormatter {
    static func string(from date: Date, relativeTo now: Date = Date()) -> String {
        let elapsed = max(0, now.timeIntervalSince(date))
        if elapsed < 60 {
            return String(localized: "Just now")
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: now)
    }
}
