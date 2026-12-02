import AppKit
import ServiceManagement
import SwiftUI

struct PerformanceSettingsView: View {
    @StateObject private var loginItem = LoginItemPreference()
    @ObservedObject var engine: WallpaperEngine

    init(engine: WallpaperEngine) {
        self.engine = engine
    }

    var body: some View {
        Form {
            Toggle("Open at login", isOn: Binding(get: { loginItem.isEnabled }, set: loginItem.setEnabled))
                .disabled(!loginItem.canToggle)
            if let message = loginItem.statusMessage {
                Text(message).font(.callout).foregroundStyle(.secondary)
            }
            if let failure = loginItem.failure {
                Label(failure, systemImage: "exclamationmark.triangle").font(.callout)
            }
            if loginItem.status == .requiresApproval || loginItem.failure != nil {
                HStack {
                    Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                    if loginItem.status == .requiresApproval {
                        Button("Remove Request") { loginItem.setEnabled(false) }
                    }
                }
            }

            Toggle("Pause wallpapers in Low Power Mode", isOn: Binding {
                engine.profiles.global.pauseInLowPowerMode
            } set: { enabled in
                engine.setLowPowerPreference(enabled)
            })
        }
        .onAppear { loginItem.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginItem.refresh()
        }
        .formStyle(.grouped)
        .frame(width: 360)
        .fixedSize(horizontal: false, vertical: true)
    }
}
