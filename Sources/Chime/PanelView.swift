import AppKit
import SwiftUI

struct PanelView: View {
    @ObservedObject var store: MonitorStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            VStack(spacing: 10) {
                if store.showingSettings {
                    SettingsView(store: store)
                        .transition(.opacity)
                } else {
                    HeaderCard(store: store)

                    if let errorMessage = store.errorMessage {
                        ErrorBannerCard(message: errorMessage)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    RoomsCard(
                        rooms: store.unreadRooms,
                        previews: store.messagePreviews,
                        hasLoaded: store.lastUpdated != nil,
                        isLoading: store.isLoading
                    ) { room in
                        openRoom(room)
                    }
                }

                FooterBar(
                    onOpenChatwork: { openChatworkTop() },
                    onQuit: { NSApp.terminate(nil) }
                )
            }
        }
        .padding(12)
        .frame(width: 380)
        .animation(.smooth(duration: 0.2), value: store.showingSettings)
        .animation(.smooth(duration: 0.2), value: store.errorMessage)
    }

    private func openRoom(_ room: ChatworkRoom) {
        if let url = room.roomURL {
            NSWorkspace.shared.open(url)
        }
        dismiss()
    }

    private func openChatworkTop() {
        if let url = URL(string: "https://www.chatwork.com/") {
            NSWorkspace.shared.open(url)
        }
        dismiss()
    }
}

// MARK: - Header

private struct HeaderCard: View {
    @ObservedObject var store: MonitorStore

    private var updatedLabel: String {
        guard let date = store.lastUpdated else {
            return String(localized: "Not updated yet")
        }
        let time = date.formatted(date: .omitted, time: .shortened)
        return String(format: NSLocalizedString("%@ updated", comment: "Last updated timestamp"), time)
    }

    private var summaryUnit: String {
        store.unreadRoomCount == 1
            ? String(localized: "unread room")
            : String(localized: "unread rooms")
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("Chime")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("·")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    Text(updatedLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(store.unreadRoomCount)")
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(summaryUnit)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    if store.hasAnyMention {
                        Text("To")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .glassEffect(.regular.tint(.red.opacity(0.75)), in: .capsule)
                    }
                }
            }

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                Button {
                    store.manualRefresh()
                } label: {
                    Group {
                        if store.isLoading {
                            ProgressView()
                                .controlSize(.small)
                                .frame(width: 14, height: 14)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.callout.weight(.medium))
                                .frame(width: 14, height: 14)
                        }
                    }
                }
                .buttonStyle(.glass)
                .controlSize(.regular)
                .disabled(store.isLoading || store.isManualRefreshCoolingDown)
                .help("Refresh now")

                Button {
                    store.showingSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.callout.weight(.medium))
                        .frame(width: 14, height: 14)
                }
                .buttonStyle(.glass)
                .controlSize(.regular)
                .help("Settings")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .animation(.smooth, value: store.unreadRoomCount)
    }
}

// MARK: - Error Banner

private struct ErrorBannerCard: View {
    let message: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(.orange)
            Text(message)
                .font(.caption)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular.tint(.orange.opacity(0.18)), in: .rect(cornerRadius: 16))
    }
}

// MARK: - Rooms List

private struct RoomsCard: View {
    let rooms: [ChatworkRoom]
    let previews: [Int: MessagePreview]
    let hasLoaded: Bool
    let isLoading: Bool
    let onSelect: (ChatworkRoom) -> Void
    @State private var listContentHeight: CGFloat = 0

    private static let maxListHeight: CGFloat = 440

    var body: some View {
        Group {
            if !hasLoaded && rooms.isEmpty {
                // Nothing fetched yet: don't claim the user is caught up.
                Group {
                    if isLoading {
                        ProgressView("Loading unread rooms…")
                            .controlSize(.small)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        ContentUnavailableView {
                            Label("Unread rooms not loaded", systemImage: "tray")
                        } description: {
                            Text("They will appear after the next successful refresh.")
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            } else if rooms.isEmpty {
                ContentUnavailableView {
                    Label("No unread messages", systemImage: "checkmark.circle")
                } description: {
                    Text("You're all caught up.")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(rooms) { room in
                            RoomRow(room: room, preview: previews[room.roomId]) {
                                onSelect(room)
                            }
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.height
                    } action: { newHeight in
                        listContentHeight = newHeight
                    }
                }
                .scrollIndicators(.never)
                .frame(height: listContentHeight > 0 ? min(listContentHeight, Self.maxListHeight) : nil)
                .frame(maxHeight: Self.maxListHeight)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }
}

private struct RoomRow: View {
    let room: ChatworkRoom
    let preview: MessagePreview?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                RoomAvatar(url: room.iconURL, roomType: room.type)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .center, spacing: 6) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(room.name)
                                .font(.callout.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .truncationMode(.tail)

                            HStack(spacing: 4) {
                                if let preview, room.type != "direct", !preview.senderName.isEmpty {
                                    Text(preview.senderName)
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    Text("·")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }

                                Text(RelativeTimeFormatter.string(from: room.lastUpdateDate))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }

                        Spacer(minLength: 4)

                        HStack(spacing: 5) {
                            if room.hasMention {
                                Text("To")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .glassEffect(.regular.tint(.red.opacity(0.78)), in: .capsule)
                            }

                            Text("\(room.unreadNum)")
                                .font(.system(.caption, design: .rounded).weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(room.hasMention ? .white : .primary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(
                                    Capsule().fill(
                                        room.hasMention
                                            ? AnyShapeStyle(Color.orange.opacity(0.85))
                                            : AnyShapeStyle(.primary.opacity(0.12))
                                    )
                                )
                        }
                    }

                    if let preview, !preview.body.isEmpty {
                        Text(preview.body)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                            .truncationMode(.tail)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(.primary.opacity(hovering ? 0.08 : 0))
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { h in
            withAnimation(.snappy(duration: 0.15)) { hovering = h }
        }
    }
}

private struct RoomAvatar: View {
    let url: URL?
    let roomType: String

    private var fallbackSymbol: String {
        switch roomType {
        case "direct": "person.fill"
        case "my": "bookmark.fill"
        default: "person.2.fill"
        }
    }

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: 28, height: 28)
        .clipShape(Circle())
    }

    private var placeholder: some View {
        ZStack {
            Circle().fill(.primary.opacity(0.1))
            Image(systemName: fallbackSymbol)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Footer

private struct FooterBar: View {
    let onOpenChatwork: () -> Void
    let onQuit: () -> Void

    var body: some View {
        HStack {
            Button(action: onOpenChatwork) {
                Label("Open Chatwork", systemImage: "arrow.up.forward.app")
            }

            Spacer()

            Button(action: onQuit) {
                Text("Quit")
            }
        }
        .buttonStyle(.glass)
        .controlSize(.regular)
    }
}
