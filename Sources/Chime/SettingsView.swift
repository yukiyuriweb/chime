import AppKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: MonitorStore

    @State private var tokenInput = ""
    @State private var revealToken = false
    @State private var isValidating = false
    @State private var validationError: String?
    @State private var loginItemError: String?
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @State private var copiedCurl = false

    private var sampleCurl: String {
        "curl -X POST http://127.0.0.1:\(store.serverPort)/notify -H 'Content-Type: application/json' -d '{\"source\":\"alpha\",\"title\":\"Report ready\",\"body\":\"US stocks updated\",\"priority\":\"high\"}'"
    }

    var body: some View {
        VStack(spacing: 10) {
            headerCard
            receiverCard
            chatworkCard
            preferencesCard
        }
        .onAppear {
            tokenInput = store.currentToken()
            openAtLogin = SMAppService.mainApp.status == .enabled
            validationError = nil
            loginItemError = nil
            copiedCurl = false
        }
    }

    private var headerCard: some View {
        HStack(spacing: 10) {
            Button {
                store.showingSettings = false
            } label: {
                Image(systemName: "chevron.left")
                    .font(.callout.weight(.semibold))
                    .frame(width: 14, height: 14)
            }
            .buttonStyle(.glass)
            .controlSize(.regular)
            .help("Back")

            Text("Settings")
                .font(.headline)

            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }

    private var receiverCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Local HTTP Receiver")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                HStack(spacing: 5) {
                    Circle()
                        .fill(store.isServerRunning ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                    Text(store.isServerRunning ? "Running" : "Stopped")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }

            HStack {
                Text("http://127.0.0.1:\(store.serverPort)/notify")
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(sampleCurl, forType: .string)
                    copiedCurl = true
                } label: {
                    Text(copiedCurl ? "Copied" : "Copy curl")
                        .font(.caption2.weight(.medium))
                }
                .buttonStyle(.glass)
                .controlSize(.small)
            }

            Text("Accepts POST JSON from Alpha, Claude Code, Antigravity, or any local script.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }

    private var chatworkCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Chatwork Source (Optional)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if store.hasToken {
                    Button("Disconnect") {
                        store.removeChatworkToken()
                        tokenInput = ""
                        validationError = nil
                    }
                    .buttonStyle(.plain)
                    .font(.caption2)
                    .foregroundStyle(.red)
                }
            }

            HStack(spacing: 6) {
                Group {
                    if revealToken {
                        TextField("API Token", text: $tokenInput)
                    } else {
                        SecureField("API Token", text: $tokenInput)
                    }
                }
                .textFieldStyle(.roundedBorder)
                .disabled(isValidating)
                .onSubmit { saveToken() }

                Button {
                    revealToken.toggle()
                } label: {
                    Image(systemName: revealToken ? "eye.slash" : "eye")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help(revealToken ? "Hide token" : "Show token")
            }

            if let validationError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                    Text(validationError)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack {
                Text("Stored securely in macOS Keychain.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                Button {
                    saveToken()
                } label: {
                    if isValidating {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 36)
                    } else {
                        Text("Save")
                    }
                }
                .buttonStyle(.glassProminent)
                .controlSize(.regular)
                .disabled(isValidating || tokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }

    private var preferencesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Menu Bar Badge")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Picker("Menu Bar Badge", selection: Binding(
                    get: { store.badgeCountMode },
                    set: { store.badgeCountMode = $0 }
                )) {
                    Text("Total Count").tag(BadgeCountMode.unreadMessages)
                    Text("Items").tag(BadgeCountMode.unreadRooms)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            Divider()
                .opacity(0.4)

            Toggle("Open at Login", isOn: Binding(
                get: { openAtLogin },
                set: { enabled in
                    loginItemError = nil
                    do {
                        if enabled {
                            try SMAppService.mainApp.register()
                        } else {
                            try SMAppService.mainApp.unregister()
                        }
                    } catch {
                        loginItemError = error.localizedDescription
                    }
                    openAtLogin = SMAppService.mainApp.status == .enabled
                }
            ))
            .toggleStyle(.switch)
            .font(.callout)

            if let loginItemError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                    Text(loginItemError)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }

    private func saveToken() {
        guard !isValidating else { return }
        isValidating = true
        validationError = nil
        Task {
            let error = await store.saveAndValidateToken(tokenInput)
            isValidating = false
            validationError = error
        }
    }
}
