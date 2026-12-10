import Foundation
import Testing
@testable import Chime

struct MockTokenStore: TokenStoring {
    let token: String?
    func loadToken() -> String? { token }
    func saveToken(_ token: String) throws {}
    func deleteToken() throws {}
}

struct MockAPIClient: ChatworkAPIClientProtocol {
    var roomsResult: Result<[ChatworkRoom], Error> = .success([])
    var meResult: Result<ChatworkMe, Error> = .success(ChatworkMe(accountId: 1, name: "Tester"))

    func validateToken(_ token: String) async throws -> ChatworkMe {
        try meResult.get()
    }

    func fetchRooms(token: String) async throws -> [ChatworkRoom] {
        try roomsResult.get()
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
            startAutomatically: false
        )
        await store.refresh()

        #expect(store.menuBarBadgeText == nil)
        #expect(store.unreadRooms.isEmpty)
        #expect(store.errorMessage == nil)
    }

    @MainActor
    @Test("Shows settings directly on first launch when no token is stored")
    func initialSettingsRouting() {
        let store = MonitorStore(
            apiClient: MockAPIClient(),
            tokenStore: MockTokenStore(token: nil),
            startAutomatically: false
        )
        #expect(store.hasToken == false)
        #expect(store.showingSettings == true)
    }

    @MainActor
    @Test("Keeps app running and surfaces error message on API failure")
    func errorHandling() async {
        let store = MonitorStore(
            apiClient: MockAPIClient(roomsResult: .failure(ChatworkAPIError.rateLimited)),
            tokenStore: MockTokenStore(token: "dummy-token"),
            startAutomatically: false
        )
        await store.refresh()
        #expect(store.errorMessage != nil)
    }
}
