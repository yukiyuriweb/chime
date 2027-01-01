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
                    } else if let serverError = store.serverErrorMessage {
                        ErrorBannerCard(message: serverError)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    NotificationsCard(
                        items: store.allItems,
                        isLoading: store.isLoading,
                        onSelect: { item in openItem(item) },
                        onDismiss: { item in store.dismissNotification(id: item.id) }
                    )
                }

                FooterBar(
                    canClear: store.hasDismissibleItems && !store.showingSettings,
                    onClearAll: { store.clearDismissibleNotifications() },
                    onQuit: { NSApp.terminate(nil) }
                )
            }
        }
        .padding(12)
        .frame(width: 400)
        .animation(.smooth(duration: 0.2), value: store.showingSettings)
        .animation(.smooth(duration: 0.2), value: store.errorMessage)
        .animation(.smooth(duration: 0.2), value: store.serverErrorMessage)
    }

    private func openItem(_ item: NotificationItem) {
        if let url = item.url {
            NSWorkspace.shared.open(url)
            dismiss()
        }
    }
}

// MARK: - Header

private struct HeaderCard: View {
    @ObservedObject var store: MonitorStore

    private var statusLabel: String {
        if store.isServerRunning {
            return String(format: ":%d", store.serverPort)
        }
        guard let date = store.lastUpdated else {
            return String(localized: "Ready")
        }
        let time = date.formatted(date: .omitted, time: .shortened)
        return String(format: NSLocalizedString("%@ updated", comment: "Last updated timestamp"), time)
    }

    private var summaryUnit: String {
        store.totalItemCount == 1
            ? String(localized: "notification")
            : String(localized: "notifications")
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
                    HStack(spacing: 4) {
                        if store.isServerRunning {
                            Circle()
                                .fill(.green)
                                .frame(width: 6, height: 6)
                        }
                        Text(statusLabel)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(store.totalItemCount)")
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(summaryUnit)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    if store.hasAnyHighPriority {
                        Text("!")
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
                if store.hasToken {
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
                    .help("Refresh sources")
                }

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
        .animation(.smooth, value: store.totalItemCount)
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

// MARK: - Notifications List

private struct NotificationsCard: View {
    let items: [NotificationItem]
    let isLoading: Bool
    let onSelect: (NotificationItem) -> Void
    let onDismiss: (NotificationItem) -> Void
    @State private var listContentHeight: CGFloat = 0

    private static let maxListHeight: CGFloat = 460

    var body: some View {
        Group {
            if items.isEmpty {
                if isLoading {
                    ProgressView("Refreshing…")
                        .controlSize(.small)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                } else {
                    ContentUnavailableView {
                        Label("All caught up", systemImage: "checkmark.circle")
                    } description: {
                        Text("No unread notifications right now.")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                }
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(items) { item in
                            NotificationRow(
                                item: item,
                                onSelect: { onSelect(item) },
                                onDismiss: { onDismiss(item) }
                            )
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

private struct NotificationRow: View {
    let item: NotificationItem
    let onSelect: () -> Void
    let onDismiss: () -> Void
    @State private var hovering = false

    private var sourceTint: Color {
        switch item.source.lowercased() {
        case "chatwork":
            return .red
        case "alpha":
            return .blue
        case "claude-code", "claudecode", "claude":
            return .orange
        case "antigravity":
            return .purple
        default:
            return .secondary
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                SourceAvatar(item: item, tint: sourceTint)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .top, spacing: 6) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Text(item.sourceDisplayName)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(sourceTint)
                                    .lineLimit(1)

                                if let subtitle = item.subtitle, !subtitle.isEmpty {
                                    Text("·")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                    Text(subtitle)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                }

                                Text("·")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                Text(RelativeTimeFormatter.string(from: item.timestamp))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }

                            Text(item.title)
                                .font(.callout.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                                .truncationMode(.tail)
                                .multilineTextAlignment(.leading)
                        }

                        Spacer(minLength: 4)

                        HStack(spacing: 5) {
                            if item.isHighPriority {
                                Text(item.source == "chatwork" ? "To" : "!")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .glassEffect(.regular.tint(.red.opacity(0.78)), in: .capsule)
                            }

                            if item.count > 1 || item.source == "chatwork" {
                                Text("\(item.count)")
                                    .font(.system(.caption, design: .rounded).weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(item.isHighPriority ? .white : .primary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(
                                        Capsule().fill(
                                            item.isHighPriority
                                                ? AnyShapeStyle(Color.orange.opacity(0.85))
                                                : AnyShapeStyle(.primary.opacity(0.12))
                                        )
                                    )
                            }
                        }
                    }

                    if let bodyText = item.body, !bodyText.isEmpty {
                        Text(bodyText)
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
            .contentShape(.rect)
            .onTapGesture {
                if item.url != nil {
                    onSelect()
                }
            }

            if item.isDismissible {
                Button(action: onDismiss) {
                    Image(systemName: "checkmark")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(.primary.opacity(hovering ? 0.14 : 0.06)))
                }
                .buttonStyle(.plain)
                .help("Dismiss")
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(.primary.opacity(hovering && item.url != nil ? 0.08 : (hovering ? 0.04 : 0)))
        )
        .onHover { h in
            withAnimation(.snappy(duration: 0.15)) { hovering = h }
        }
    }
}

private struct SourceAvatar: View {
    let item: NotificationItem
    let tint: Color

    var body: some View {
        Group {
            if let url = item.iconURL {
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
            Circle().fill(tint.opacity(0.16))
            Image(systemName: item.defaultSourceSymbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
        }
    }
}

// MARK: - Footer

private struct FooterBar: View {
    let canClear: Bool
    let onClearAll: () -> Void
    let onQuit: () -> Void

    var body: some View {
        HStack {
            if canClear {
                Button(action: onClearAll) {
                    Label("Clear pushed", systemImage: "checkmark.circle")
                }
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
