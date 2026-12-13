import AppKit
import Combine
import Foundation
import SwiftUI

@MainActor
final class MonitorStore: ObservableObject {
    static let pollIntervalSeconds: UInt64 = 60
    static let manualRefreshCooldownSeconds: UInt64 = 5
    static let wakeDelaySeconds: UInt64 = 2
    static let maxPreviewFetchPerRefresh = 20

    @Published private(set) var unreadRooms: [ChatworkRoom] = []
    @Published private(set) var messagePreviews: [Int: MessagePreview] = [:]
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var hasToken: Bool
    @Published private(set) var isManualRefreshCoolingDown = false
    @Published var showingSettings: Bool
    @AppStorage var badgeCountModeRaw: String

    private let apiClient: any ChatworkAPIClientProtocol
    private let tokenStore: any TokenStoring
    private var pollTask: Task<Void, Never>?
    private var cooldownTask: Task<Void, Never>?
    private var wakeTask: Task<Void, Never>?
    private var wakeObserver: AnyCancellable?
    /// Bumped whenever a refresh starts; a refresh whose generation is no longer current discards its result.
    private var refreshGeneration = 0

    init(
        apiClient: any ChatworkAPIClientProtocol = ChatworkAPIClient(),
        tokenStore: any TokenStoring = KeychainStore(),
        defaults: UserDefaults = .standard,
        startAutomatically: Bool = true
    ) {
        self.apiClient = apiClient
        self.tokenStore = tokenStore
        self._badgeCountModeRaw = AppStorage(
            wrappedValue: BadgeCountMode.unreadMessages.rawValue,
            "badgeCountMode",
            store: defaults
        )
        let tokenExists: Bool
        do {
            tokenExists = try tokenStore.loadToken()?.isEmpty == false
        } catch {
            // The keychain may be temporarily unreadable (e.g. locked); assume the token is
            // still there so polling continues and the next refresh reports the error.
            tokenExists = true
        }
        self.hasToken = tokenExists
        self.showingSettings = !tokenExists

        if startAutomatically {
            startMonitoring()
        }
    }

    var badgeCountMode: BadgeCountMode {
        get { BadgeCountMode(rawValue: badgeCountModeRaw) ?? .unreadMessages }
        set {
            badgeCountModeRaw = newValue.rawValue
            objectWillChange.send()
        }
    }

    var totalUnreadMessages: Int {
        unreadRooms.reduce(0) { $0 + $1.unreadNum }
    }

    var unreadRoomCount: Int {
        unreadRooms.count
    }

    var hasAnyMention: Bool {
        unreadRooms.contains { $0.hasMention }
    }

    var badgeCount: Int {
        switch badgeCountMode {
        case .unreadMessages:
            return totalUnreadMessages
        case .unreadRooms:
            return unreadRoomCount
        }
    }

    var menuBarBadgeText: String? {
        let count = badgeCount
        guard count > 0 else { return nil }
        return hasAnyMention ? "\(count) (!)" : "\(count)"
    }

    func currentToken() -> String {
        (try? tokenStore.loadToken()) ?? ""
    }

    func startMonitoring() {
        stopMonitoring()

        if hasToken {
            Task { await refresh() }
        }

        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.pollIntervalSeconds))
                guard !Task.isCancelled, let self else { break }
                if self.hasToken {
                    await self.refresh()
                }
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didWakeNotification)
            .sink { [weak self] _ in
                guard let self else { return }
                self.wakeTask?.cancel()
                self.wakeTask = Task { @MainActor [weak self] in
                    // Wait briefly so network interfaces finish reconnecting after wake.
                    try? await Task.sleep(for: .seconds(Self.wakeDelaySeconds))
                    guard !Task.isCancelled, let self, self.hasToken else { return }
                    await self.refresh()
                }
            }
    }

    func stopMonitoring() {
        pollTask?.cancel()
        pollTask = nil
        cooldownTask?.cancel()
        cooldownTask = nil
        wakeTask?.cancel()
        wakeTask = nil
        wakeObserver?.cancel()
        wakeObserver = nil
    }

    func manualRefresh() {
        guard !isLoading, !isManualRefreshCoolingDown, hasToken else { return }
        isManualRefreshCoolingDown = true
        cooldownTask?.cancel()
        cooldownTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.manualRefreshCooldownSeconds))
            guard !Task.isCancelled, let self else { return }
            self.isManualRefreshCoolingDown = false
        }
        Task { await refresh() }
    }

    func refresh() async {
        await performRefresh(supersedingInFlight: false)
    }

    /// With `supersedingInFlight`, starts even while another refresh is running and makes
    /// that one discard its result (used after the token changes).
    private func performRefresh(supersedingInFlight: Bool) async {
        guard supersedingInFlight || !isLoading else { return }

        let token: String
        do {
            guard let stored = try tokenStore.loadToken(), !stored.isEmpty else {
                hasToken = false
                showingSettings = true
                return
            }
            token = stored
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        refreshGeneration += 1
        let generation = refreshGeneration
        isLoading = true
        defer {
            if generation == refreshGeneration {
                isLoading = false
            }
        }

        do {
            let rooms = try await apiClient.fetchRooms(token: token)
            guard generation == refreshGeneration else { return }
            let sortedUnread = ChatworkRoom.unreadSorted(rooms)
            unreadRooms = sortedUnread
            lastUpdated = Date()
            errorMessage = nil

            let unreadIds = Set(sortedUnread.map(\.roomId))
            messagePreviews = messagePreviews.filter { unreadIds.contains($0.key) }

            await refreshPreviews(for: sortedUnread, token: token, generation: generation)
        } catch is CancellationError {
            // Cancelled by shutdown or a superseding refresh; not a user-facing error.
        } catch {
            guard generation == refreshGeneration else { return }
            errorMessage = error.localizedDescription
        }
    }

    private func refreshPreviews(
        for rooms: [ChatworkRoom],
        token: String,
        generation: Int
    ) async {
        let roomsToFetch = rooms
            .filter { messagePreviews[$0.roomId]?.lastUpdateTime != $0.lastUpdateTime }
            .prefix(Self.maxPreviewFetchPerRefresh)

        for room in roomsToFetch {
            guard generation == refreshGeneration, !Task.isCancelled else { return }
            do {
                let message = try await apiClient.fetchLatestMessage(roomId: room.roomId, token: token)
                guard generation == refreshGeneration else { return }
                let preview = message.map { MessagePreview(message: $0, lastUpdateTime: room.lastUpdateTime) }
                if let preview, !preview.body.isEmpty {
                    messagePreviews[room.roomId] = preview
                } else {
                    messagePreviews[room.roomId] = MessagePreview(
                        senderName: "",
                        body: "",
                        lastUpdateTime: room.lastUpdateTime
                    )
                }
            } catch ChatworkAPIError.rateLimited, ChatworkAPIError.unauthorized {
                // Stop fetching further previews for this refresh cycle to avoid exhausting quota.
                return
            } catch is CancellationError {
                return
            } catch {
                // Keep room list intact even if a single room's preview fails to load.
                continue
            }
        }
    }

    /// Validates the token via GET /v2/me, saves it on success, and returns an error message on failure.
    func saveAndValidateToken(_ rawToken: String) async -> String? {
        let trimmed = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return ChatworkAPIError.emptyToken.errorDescription
        }

        do {
            _ = try await apiClient.validateToken(trimmed)
            try tokenStore.saveToken(trimmed)
            hasToken = true
            errorMessage = nil
            messagePreviews = [:]
            showingSettings = false
            await performRefresh(supersedingInFlight: true)
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
