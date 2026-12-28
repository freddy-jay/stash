import AppKit
import ServiceManagement

/// Opens Stash at login. macOS keeps the setting, so it always matches
/// System Settings > General > Login Items.
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    static func toggle() {
        let service = SMAppService.mainApp
        do {
            if isOn { try service.unregister() } else { try service.register() }
        } catch {
            log.error("login item: \(error.localizedDescription, privacy: .public)")
            // Turned off in System Settings, which is handled below.
            if service.status != .requiresApproval { return show(error) }
        }
        // Only the user can allow it again, in System Settings.
        if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    private static func show(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Could not change Launch at Login"
        alert.informativeText = error.localizedDescription
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
