import AppKit
import SwiftUI

@main
struct ChimeApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @StateObject private var store = MonitorStore()

    var body: some Scene {
        MenuBarExtra {
            PanelView(store: store)
        } label: {
            MenuBarLabel(store: store)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarLabel: View {
    @ObservedObject var store: MonitorStore

    private static let highPriorityColor = NSColor(srgbRed: 0.941, green: 0.216, blue: 0.282, alpha: 1.0)
    private static let activeColor = NSColor.controlAccentColor

    private var symbolName: String {
        if store.hasAnyHighPriority {
            return "bell.badge.fill"
        } else if store.badgeCount > 0 {
            return "bell.fill"
        } else {
            return "bell"
        }
    }

    var body: some View {
        if store.hasAnyHighPriority, let coloredIcon = Self.tintedMenuBarIcon(symbolName: symbolName, color: Self.highPriorityColor) {
            Image(nsImage: coloredIcon)
        } else if store.badgeCount > 0, let coloredIcon = Self.tintedMenuBarIcon(symbolName: symbolName, color: Self.activeColor) {
            Image(nsImage: coloredIcon)
        } else if let dimmedIcon = Self.dimmedTemplateIcon(symbolName: symbolName, alpha: 0.38) {
            Image(nsImage: dimmedIcon)
        } else {
            Image(systemName: symbolName)
        }
        if let badgeText = store.menuBarBadgeText {
            Text(badgeText)
                .monospacedDigit()
        }
    }

    /// Renders a subtle translucent template icon when there are no pending notifications.
    private static func dimmedTemplateIcon(symbolName: String, alpha: CGFloat) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
        guard let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        else {
            return nil
        }

        let rendered = NSImage(size: symbol.size, flipped: false) { rect in
            symbol.draw(in: rect, from: .zero, operation: .sourceOver, fraction: alpha)
            return true
        }
        rendered.isTemplate = true
        return rendered
    }

    /// Renders a non-template NSImage so macOS menu bar preserves the status color.
    private static func tintedMenuBarIcon(symbolName: String, color: NSColor) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color, color]))
        guard let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        else {
            return nil
        }

        let size = symbol.size
        let rendered = NSImage(size: size, flipped: false) { rect in
            symbol.draw(in: rect)
            return true
        }
        rendered.isTemplate = false
        return rendered
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        let alert = NSAlert()
        alert.messageText = String(localized: "Chime is running in the menu bar")
        alert.informativeText = String(localized: "Click the bell icon in the menu bar to view your notifications.")
        alert.addButton(withTitle: String(localized: "OK"))
        alert.addButton(withTitle: String(localized: "Quit Chime"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn {
            NSApp.terminate(nil)
        }
        return false
    }
}
