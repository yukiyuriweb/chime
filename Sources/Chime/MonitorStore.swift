import AppKit
import Combine
import Foundation
import SwiftUI

@MainActor
final class MonitorStore: ObservableObject {
    static let pollIntervalSeconds: UInt64 = 60
    static let manualRefreshCooldownSeconds: UInt64 = 5
    static let wakeDelaySeconds: UInt64 = 2

    @Published private(set) var unreadRooms: [ChatworkRoom] = []
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var hasToken: Bool
    @Published private(set) var isManualRefreshCoolingDown = false
    @Published var showingSettings: Bool
    @AppStorage("badgeCountMode") var badgeCountModeRaw: String = BadgeCountMode.unreadMessages.rawValue

    private let apiClient: any ChatworkAPIClientProtocol
    private let tokenStore: any TokenStoring
    private var pollTask: Task<Void, Never>?
    private var cooldownTask: Task<Void, Never>?
    private var wakeTask: Task<Void, Never>?
    private var wakeObserver: AnyCancellable?

    init(
        apiClient: any ChatworkAPIClientProtocol = ChatworkAPIClient(),
        tokenStore: any TokenStoring = KeychainStore(),
        startAutomatically: Bool = true
    ) {
        self.apiClient = apiClient
        self.tokenStore = tokenStore
        let tokenExists = tokenStore.loadToken()?.isEmpty == false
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
        tokenStore.loadToken() ?? ""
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
        guard !isLoading else { return }
        guard let token = tokenStore.loadToken(), !token.isEmpty else {
            hasToken = false
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            let rooms = try await apiClient.fetchRooms(token: token)
            unreadRooms = ChatworkRoom.unreadSorted(rooms)
            lastUpdated = Date()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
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
            showingSettings = false
            await refresh()
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
