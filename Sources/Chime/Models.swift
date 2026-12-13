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
