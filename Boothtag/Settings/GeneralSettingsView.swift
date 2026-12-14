import KeyboardShortcuts
import ServiceManagement
import SwiftUI

struct GeneralSettingsView: View {
    let app: AppModel
    let openSetupGuide: () -> Void
    @AppStorage(SwitcherModel.pinPreviousKey) private var pinPrevious = false
    @AppStorage(MissionControlOverlay.enabledKey) private var showInMissionControl = true
    @AppStorage(MissionControlOverlay.centerOnHoverKey) private var centerOnHover = false
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section("Shortcuts") {
                KeyboardShortcuts.Recorder(String(localized: "Open Quick Switcher"), name: .toggleSwitcher)
                KeyboardShortcuts.Recorder(String(localized: "Jump back to previous Space"), name: .jumpBack)
            }
            Section("Quick Switcher") {
                Toggle("Pin the previous Space at the top", isOn: $pinPrevious)
            }
            Section("Mission Control") {
                Toggle("Show Space names in Mission Control", isOn: $showInMissionControl)
                if #available(macOS 27, *) {
                    Toggle(isOn: $centerOnHover) {
                        Text("Center previews on hover (experimental)")
                        Text("Briefly moves the pointer out of the previews and back to center them before switching.")
                    }
                    .disabled(!showInMissionControl)
                }
            }
            Section("Startup") {
                Toggle("Open at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        do {
                            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            NSLog("Boothtag: login item change failed: \(error)")
                        }
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                    }
            }
            Section {
                TimelineView(.periodic(from: .now, by: 2)) { _ in
                    let status = SystemStatus.current(layout: app.layout)
                    VStack(alignment: .leading, spacing: 6) {
                        StatusLine(ok: status.canPostEvents, text: String(localized: "Accessibility access"))
                        StatusLine(ok: status.autoRearrangeOff, text: String(localized: "Spaces keep their order"))
                        StatusLine(ok: status.allDesktopShortcutsOn, text: String(localized: "“Switch to Desktop” shortcuts: \(status.desktopsWithShortcut) of \(min(status.desktopCount, SymbolicHotkeys.maxDesktopShortcut))"))
                    }
                }
                Button("Open Setup Guide…", action: openSetupGuide)
            } header: {
                Text("System")
            }
        }
        .formStyle(.grouped)
    }
}

struct StatusLine: View {
    let ok: Bool
    let text: String

    var body: some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(ok ? .green : .orange)
        }
    }
}
