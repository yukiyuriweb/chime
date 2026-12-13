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
