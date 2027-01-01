import Foundation
import Security
import Testing
@testable import Chime

final class InMemoryNotificationStore: NotificationStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [NotificationItem]

    init(items: [NotificationItem] = []) {
        self.items = items
    }

    func load() -> [NotificationItem] {
        lock.withLock { items }
    }

    func save(_ items: [NotificationItem]) {
        lock.withLock { self.items = items }
    }
}

struct MockTokenStore: TokenStoring {
    let token: String?
    func loadToken() throws -> String? { token }
    func saveToken(_ token: String) throws {}
    func deleteToken() throws {}
}

/// A token store whose read fails, like a locked keychain right after wake.
struct FailingTokenStore: TokenStoring {
    func loadToken() throws -> String? { throw KeychainError.unhandledStatus(errSecInteractionNotAllowed) }
    func saveToken(_ token: String) throws {}
    func deleteToken() throws {}
}

final class MutableTokenStore: TokenStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var token: String?
    init(token: String?) { self.token = token }
    func loadToken() throws -> String? { lock.withLock { token } }
    func saveToken(_ token: String) throws { lock.withLock { self.token = token } }
    func deleteToken() throws { lock.withLock { token = nil } }
}

actor Gate {
    private var opened = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    func wait() async {
        if opened { return }
        await withCheckedContinuation { waiters.append($0) }
    }
    func open() {
        opened = true
        waiters.forEach { $0.resume() }
        waiters = []
    }
}

/// Returns `oldResult` for the "old" token only after `gate` opens; any other token gets `newRooms` immediately.
struct GatedAPIClient: ChatworkAPIClientProtocol {
    let gate: Gate
    let oldResult: Result<[ChatworkRoom], Error>
    let newRooms: [ChatworkRoom]

    func validateToken(_ token: String) async throws -> ChatworkMe {
        ChatworkMe(accountId: 1, name: "Tester")
    }

    func fetchRooms(token: String) async throws -> [ChatworkRoom] {
        if token == "old" {
            await gate.wait()
            return try oldResult.get()
        }
        return newRooms
    }
}

func isolatedDefaults() -> UserDefaults {
    UserDefaults(suiteName: "ChimeTests-\(UUID().uuidString)")!
}

struct MockAPIClient: ChatworkAPIClientProtocol {
    var roomsResult: Result<[ChatworkRoom], Error> = .success([])
    var meResult: Result<ChatworkMe, Error> = .success(ChatworkMe(accountId: 1, name: "Tester"))
    var messagesByRoom: [Int: Result<ChatworkMessage?, Error>] = [:]

    func validateToken(_ token: String) async throws -> ChatworkMe {
        try meResult.get()
    }

    func fetchRooms(token: String) async throws -> [ChatworkRoom] {
        try roomsResult.get()
    }

    func fetchLatestMessage(roomId: Int, token: String) async throws -> ChatworkMessage? {
        guard let result = messagesByRoom[roomId] else { return nil }
        return try result.get()
    }
}

final class CountingPreviewAPIClient: ChatworkAPIClientProtocol, @unchecked Sendable {
    private let lock = NSLock()
    var rooms: [ChatworkRoom]
    var messageByRoom: [Int: ChatworkMessage]
    private(set) var fetchCountByRoom: [Int: Int] = [:]

    init(rooms: [ChatworkRoom], messageByRoom: [Int: ChatworkMessage]) {
        self.rooms = rooms
        self.messageByRoom = messageByRoom
    }

    func validateToken(_ token: String) async throws -> ChatworkMe {
        ChatworkMe(accountId: 1, name: "Tester")
    }

    func fetchRooms(token: String) async throws -> [ChatworkRoom] {
        lock.withLock { rooms }
    }

    func fetchLatestMessage(roomId: Int, token: String) async throws -> ChatworkMessage? {
        lock.withLock {
            fetchCountByRoom[roomId, default: 0] += 1
            return messageByRoom[roomId]
        }
    }
}

@Suite("Chime Core Tests")
struct ChimeTests {
    @Test("Filters unread rooms and sorts mentions first, then latest update")
    func unreadSorting() {
        let rooms = [
            ChatworkRoom(roomId: 1, name: "Read room", type: "group", unreadNum: 0, mentionNum: 0, iconPath: nil, lastUpdateTime: 500),
            ChatworkRoom(roomId: 2, name: "Normal newer", type: "group", unreadNum: 2, mentionNum: 0, iconPath: nil, lastUpdateTime: 400),
            ChatworkRoom(roomId: 3, name: "Mention older", type: "group", unreadNum: 1, mentionNum: 1, iconPath: nil, lastUpdateTime: 100),
            ChatworkRoom(roomId: 4, name: "Mention newer", type: "direct", unreadNum: 5, mentionNum: 2, iconPath: nil, lastUpdateTime: 300),
            ChatworkRoom(roomId: 5, name: "Normal older", type: "group", unreadNum: 3, mentionNum: 0, iconPath: nil, lastUpdateTime: 200),
        ]

        let sorted = ChatworkRoom.unreadSorted(rooms)
        #expect(sorted.map(\.roomId) == [4, 3, 2, 5])
    }

    @Test("Builds Chatwork room URL correctly")
    func roomURL() {
        let room = ChatworkRoom(roomId: 123456, name: "Test", type: "group", unreadNum: 1, mentionNum: 0, iconPath: nil, lastUpdateTime: 0)
        #expect(room.roomURL?.absoluteString == "https://www.chatwork.com/#!rid123456")
    }

    @MainActor
    @Test("Menu bar badge reflects unread messages vs unread rooms and mention indicator")
    func menuBarBadgeFormatting() async {
        let rooms = [
            ChatworkRoom(roomId: 1, name: "Room A", type: "group", unreadNum: 3, mentionNum: 0, iconPath: nil, lastUpdateTime: 200),
            ChatworkRoom(roomId: 2, name: "Room B", type: "group", unreadNum: 4, mentionNum: 1, iconPath: nil, lastUpdateTime: 100),
        ]
        let store = MonitorStore(
            apiClient: MockAPIClient(roomsResult: .success(rooms)),
            tokenStore: MockTokenStore(token: "dummy-token"),
            notificationStore: InMemoryNotificationStore(),
            defaults: isolatedDefaults(),
            startAutomatically: false
        )
        await store.refresh()

        store.badgeCountMode = .unreadMessages
        #expect(store.menuBarBadgeText == "7 (!)")

        store.badgeCountMode = .unreadRooms
        #expect(store.menuBarBadgeText == "2 (!)")
    }

    @MainActor
    @Test("Menu bar badge is nil when unread count is zero")
    func menuBarBadgeEmpty() async {
        let store = MonitorStore(
            apiClient: MockAPIClient(roomsResult: .success([])),
            tokenStore: MockTokenStore(token: "dummy-token"),
            notificationStore: InMemoryNotificationStore(),
            defaults: isolatedDefaults(),
            startAutomatically: false
        )
        await store.refresh()

        #expect(store.menuBarBadgeText == nil)
        #expect(store.unreadRooms.isEmpty)
        #expect(store.errorMessage == nil)
    }

    @MainActor
    @Test("Opens directly in the unified inbox even when no Chatwork token is stored")
    func initialInboxWithoutToken() {
        let store = MonitorStore(
            apiClient: MockAPIClient(),
            tokenStore: MockTokenStore(token: nil),
            notificationStore: InMemoryNotificationStore(),
            defaults: isolatedDefaults(),
            startAutomatically: false
        )
        #expect(store.hasToken == false)
        #expect(store.showingSettings == false)
    }

    @MainActor
    @Test("Mixes Chatwork and pushed notifications sorted by priority then newest timestamp")
    func unifiedMixedSortingAndUpsert() async {
        let rooms = [
            ChatworkRoom(roomId: 1, name: "Chatwork Normal", type: "group", unreadNum: 3, mentionNum: 0, iconPath: nil, lastUpdateTime: 300),
            ChatworkRoom(roomId: 2, name: "Chatwork Mention", type: "direct", unreadNum: 1, mentionNum: 1, iconPath: nil, lastUpdateTime: 100),
        ]
        let persistence = InMemoryNotificationStore()
        let store = MonitorStore(
            apiClient: MockAPIClient(roomsResult: .success(rooms)),
            tokenStore: MockTokenStore(token: "dummy-token"),
            notificationStore: persistence,
            defaults: isolatedDefaults(),
            startAutomatically: false
        )
        await store.refresh()

        store.receive(NotificationItem(
            id: "alpha:us-stock",
            source: "alpha",
            title: "US Stock Report",
            priority: .high,
            timestamp: Date(timeIntervalSince1970: 200)
        ))
        store.receive(NotificationItem(
            id: "claude-code:task-1",
            source: "claude-code",
            title: "Build finished",
            priority: .normal,
            timestamp: Date(timeIntervalSince1970: 400)
        ))

        // High priority first (alpha 200, chatwork 100), then normal newest first (claude-code 400, chatwork 300).
        #expect(store.allItems.map(\.id) == ["alpha:us-stock", "chatwork:2", "claude-code:task-1", "chatwork:1"])
        #expect(store.totalItemCount == 4)
        #expect(store.totalUnreadMessages == 6)

        // Upserting same id updates instead of duplicating.
        store.receive(NotificationItem(
            id: "alpha:us-stock",
            source: "alpha",
            title: "US Stock Report v2",
            priority: .normal,
            timestamp: Date(timeIntervalSince1970: 500)
        ))
        #expect(store.pushedItems.count == 2)
        #expect(store.allItems.first?.id == "chatwork:2")

        // Dismiss removes only pushed item.
        #expect(store.dismissNotification(id: "alpha:us-stock") == true)
        #expect(store.dismissNotification(id: "chatwork:2") == false)
        #expect(persistence.load().map(\.id) == ["claude-code:task-1"])

        store.clearDismissibleNotifications()
        #expect(store.pushedItems.isEmpty)
        #expect(store.unreadRooms.count == 2)
    }

    @Test("Parses incoming notification payloads and validates required fields")
    func incomingPayloadParsing() throws {
        let payload = IncomingNotificationPayload(
            id: "alpha:daily",
            source: "Alpha",
            title: "Dashboard Updated",
            subtitle: "Macro",
            body: "New snapshot available.",
            url: "/Users/yuki/foundry/Alpha/outputs/report.html",
            priority: "urgent",
            count: nil,
            timestamp: 1000
        )
        let item = try payload.toNotificationItem()
        #expect(item.id == "alpha:daily")
        #expect(item.source == "alpha")
        #expect(item.sourceDisplayName == "Alpha")
        #expect(item.priority == .high)
        #expect(item.url?.isFileURL == true)
        #expect(item.count == 1)
        #expect(item.isDismissible == true)

        let missingTitle = IncomingNotificationPayload(
            id: nil,
            source: "antigravity",
            title: "   ",
            subtitle: nil,
            body: nil,
            url: nil,
            priority: nil,
            count: nil,
            timestamp: nil
        )
        #expect(throws: NotificationPayloadError.missingTitle) {
            try missingTitle.toNotificationItem()
        }
    }

    @Test("HTTPRequestParser handles complete, fragmented, and invalid requests")
    func httpRequestParser() {
        let body = #"{"source":"alpha","title":"Hi"}"#
        let raw = "POST /notify?v=1 HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)"
        let data = Data(raw.utf8)

        guard case .request(let req) = HTTPRequestParser.parse(data) else {
            Issue.record("Expected parsed request")
            return
        }
        #expect(req.method == "POST")
        #expect(req.path == "/notify")
        #expect(String(data: req.body, encoding: .utf8) == body)

        let partial = data.dropLast(3)
        guard case .needMoreData = HTTPRequestParser.parse(Data(partial)) else {
            Issue.record("Expected needMoreData for partial body")
            return
        }

        let hugeLength = Data("POST /notify HTTP/1.1\r\nContent-Length: \(Int.max)\r\n\r\n".utf8)
        guard case .invalid = HTTPRequestParser.parse(hugeLength) else {
            Issue.record("Expected invalid for overflowing Content-Length")
            return
        }

        let unsafeURLItem = NotificationItem(
            id: "unsafe:1",
            source: "custom",
            title: "Test",
            urlString: "javascript:alert(1)"
        )
        #expect(unsafeURLItem.url == nil)

        let protocolRelativeItem = NotificationItem(
            id: "unsafe:2",
            source: "custom",
            title: "Test",
            urlString: "//example.com/path"
        )
        #expect(protocolRelativeItem.url == nil)

        let hugeCountItem = NotificationItem(
            id: "count:1",
            source: "custom",
            title: "Test",
            count: Int.max
        )
        #expect(hugeCountItem.count == 9_999)

        let prefixed = Data("IGNORE".utf8) + data
        let slice = prefixed[6...]
        guard case .request(let slicedReq) = HTTPRequestParser.parse(slice) else {
            Issue.record("Expected parsed request from non-zero startIndex Data slice")
            return
        }
        #expect(slicedReq.path == "/notify")
    }

    @MainActor
    @Test("Keeps app running and surfaces error message on API failure")
    func errorHandling() async {
        let store = MonitorStore(
            apiClient: MockAPIClient(roomsResult: .failure(ChatworkAPIError.rateLimited)),
            tokenStore: MockTokenStore(token: "dummy-token"),
            notificationStore: InMemoryNotificationStore(),
            defaults: isolatedDefaults(),
            startAutomatically: false
        )
        await store.refresh()
        #expect(store.errorMessage != nil)
    }

    @MainActor
    @Test("A keychain read error keeps the token state and surfaces the error")
    func keychainReadError() async {
        let store = MonitorStore(
            apiClient: MockAPIClient(),
            tokenStore: FailingTokenStore(),
            notificationStore: InMemoryNotificationStore(),
            defaults: isolatedDefaults(),
            startAutomatically: false
        )
        #expect(store.hasToken == true)
        await store.refresh()
        #expect(store.hasToken == true)
        #expect(store.errorMessage != nil)
    }

    @MainActor
    @Test("Saving a new token refreshes with it and discards the in-flight result for the old token")
    func tokenChangeDuringRefresh() async {
        let newRooms = [ChatworkRoom(roomId: 2, name: "New", type: "group", unreadNum: 2, mentionNum: 0, iconPath: nil, lastUpdateTime: 2)]
        let gate = Gate()
        let store = MonitorStore(
            apiClient: GatedAPIClient(gate: gate, oldResult: .failure(ChatworkAPIError.unauthorized), newRooms: newRooms),
            tokenStore: MutableTokenStore(token: "old"),
            notificationStore: InMemoryNotificationStore(),
            defaults: isolatedDefaults(),
            startAutomatically: false
        )

        let oldRefresh = Task { await store.refresh() }
        while !store.isLoading { await Task.yield() }

        let error = await store.saveAndValidateToken("new")
        #expect(error == nil)
        #expect(store.unreadRooms.map(\.roomId) == [2])

        await gate.open()
        await oldRefresh.value
        #expect(store.unreadRooms.map(\.roomId) == [2])
        #expect(store.errorMessage == nil)
        #expect(store.isLoading == false)
    }

    @MainActor
    @Test("Cancellation is not reported as an error")
    func cancellationIgnored() async {
        let store = MonitorStore(
            apiClient: MockAPIClient(roomsResult: .failure(CancellationError())),
            tokenStore: MockTokenStore(token: "dummy-token"),
            notificationStore: InMemoryNotificationStore(),
            defaults: isolatedDefaults(),
            startAutomatically: false
        )
        await store.refresh()
        #expect(store.errorMessage == nil)
    }

    @Test("A cancelled URL request surfaces as CancellationError, not a network error")
    func apiCancellation() async {
        let client = ChatworkAPIClient(session: CancellingURLSession.make())
        do {
            _ = try await client.fetchRooms(token: "dummy-token")
            Issue.record("Expected an error")
        } catch {
            #expect(error is CancellationError)
        }
    }

    @Test("Formats Chatwork message body by stripping markup tags and blank lines")
    func messagePreviewFormatting() {
        let raw = """
        [To:12345]山田 太郎さん

        [info][title]お知らせ[/title]
        本日の定例は15時からです。
        [/info]
        """
        let formatted = MessagePreview.formatBody(raw)
        #expect(formatted == "山田 太郎さん\nお知らせ\n本日の定例は15時からです。")

        let replyRaw = "[rp aid=12 to=34-56]佐藤さん\n[toall] 確認お願いします"
        #expect(MessagePreview.formatBody(replyRaw) == "佐藤さん\nTO ALL 確認お願いします")
    }

    @MainActor
    @Test("Fetches and caches message previews by lastUpdateTime and prunes read rooms")
    func messagePreviewCaching() async {
        let room1 = ChatworkRoom(roomId: 10, name: "General", type: "group", unreadNum: 2, mentionNum: 0, iconPath: nil, lastUpdateTime: 100)
        let msg1 = ChatworkMessage(
            messageId: "1",
            account: ChatworkMessageAccount(accountId: 9, name: "Alice", avatarImageURL: nil),
            body: "[To:1]お疲れ様です\n確認お願いします。",
            sendTime: 100,
            updateTime: 0
        )
        let client = CountingPreviewAPIClient(rooms: [room1], messageByRoom: [10: msg1])
        let store = MonitorStore(
            apiClient: client,
            tokenStore: MockTokenStore(token: "dummy-token"),
            notificationStore: InMemoryNotificationStore(),
            defaults: isolatedDefaults(),
            startAutomatically: false
        )

        await store.refresh()
        #expect(store.messagePreviews[10]?.senderName == "Alice")
        #expect(store.messagePreviews[10]?.body == "お疲れ様です\n確認お願いします。")
        #expect(client.fetchCountByRoom[10] == 1)

        // Second refresh with same lastUpdateTime uses cached preview.
        await store.refresh()
        #expect(client.fetchCountByRoom[10] == 1)

        // Updated lastUpdateTime triggers a fresh fetch.
        client.rooms = [ChatworkRoom(roomId: 10, name: "General", type: "group", unreadNum: 3, mentionNum: 0, iconPath: nil, lastUpdateTime: 200)]
        client.messageByRoom[10] = ChatworkMessage(
            messageId: "2",
            account: ChatworkMessageAccount(accountId: 9, name: "Alice", avatarImageURL: nil),
            body: "追記です",
            sendTime: 200,
            updateTime: 0
        )
        await store.refresh()
        #expect(client.fetchCountByRoom[10] == 2)
        #expect(store.messagePreviews[10]?.body == "追記です")

        // Tag-only message updates cache to empty preview and avoids repeated refetch.
        client.rooms = [ChatworkRoom(roomId: 10, name: "General", type: "group", unreadNum: 4, mentionNum: 0, iconPath: nil, lastUpdateTime: 300)]
        client.messageByRoom[10] = ChatworkMessage(
            messageId: "3",
            account: ChatworkMessageAccount(accountId: 9, name: "Alice", avatarImageURL: nil),
            body: "[preview id=123 ht=150]",
            sendTime: 300,
            updateTime: 0
        )
        await store.refresh()
        #expect(client.fetchCountByRoom[10] == 3)
        #expect(store.messagePreviews[10]?.body == "")
        #expect(store.messagePreviews[10]?.senderName == "")

        await store.refresh()
        #expect(client.fetchCountByRoom[10] == 3)

        // When room is read, its preview is pruned.
        client.rooms = []
        await store.refresh()
        #expect(store.messagePreviews.isEmpty)
    }

    @MainActor
    @Test("Preview fetch failure does not break room list or surface error banner")
    func previewFailureNonFatal() async {
        let rooms = [
            ChatworkRoom(roomId: 1, name: "Room A", type: "group", unreadNum: 1, mentionNum: 0, iconPath: nil, lastUpdateTime: 100),
        ]
        let store = MonitorStore(
            apiClient: MockAPIClient(
                roomsResult: .success(rooms),
                messagesByRoom: [1: .failure(ChatworkAPIError.rateLimited)]
            ),
            tokenStore: MockTokenStore(token: "dummy-token"),
            notificationStore: InMemoryNotificationStore(),
            defaults: isolatedDefaults(),
            startAutomatically: false
        )
        await store.refresh()
        #expect(store.unreadRooms.map(\.roomId) == [1])
        #expect(store.messagePreviews.isEmpty)
        #expect(store.errorMessage == nil)
    }
}

/// URLProtocol that fails every request with URLError(.cancelled).
final class CancellingURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        client?.urlProtocol(self, didFailWithError: URLError(.cancelled))
    }
    override func stopLoading() {}
}

enum CancellingURLSession {
    static func make() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [CancellingURLProtocol.self]
        return URLSession(configuration: config)
    }
}
