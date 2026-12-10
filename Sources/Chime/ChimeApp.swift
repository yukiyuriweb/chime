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

    private var symbolName: String {
        if store.hasAnyMention {
            return "bell.badge.fill"
        } else if store.badgeCount > 0 {
            return "bell.fill"
        } else {
            return "bell"
        }
    }

    var body: some View {
        Image(systemName: symbolName)
        if let badgeText = store.menuBarBadgeText {
            Text(badgeText)
                .monospacedDigit()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        let alert = NSAlert()
        alert.messageText = String(localized: "Chime is running in the menu bar")
        alert.informativeText = String(localized: "Click the bell icon in the menu bar to view unread Chatwork rooms.")
        alert.addButton(withTitle: String(localized: "OK"))
        alert.addButton(withTitle: String(localized: "Quit Chime"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn {
            NSApp.terminate(nil)
        }
        return false
    }
}
