import AppKit
import ServiceManagement

/// Open at login through the system Login Items (System Settings > General > Login Items).
enum LoginItem {
    static var status: SMAppService.Status { SMAppService.mainApp.status }

    @discardableResult
    static func set(_ on: Bool) -> String? {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

final class Prefs: ObservableObject {
    @Published var panelVisible: Bool {
        didSet {
            UserDefaults.standard.set(panelVisible, forKey: "panelVisible")
            onPanel?(panelVisible)
        }
    }
    /// Resting the pointer on the menu bar item opens the list.
    @Published var hoverOpen: Bool {
        didSet { UserDefaults.standard.set(hoverOpen, forKey: "hoverOpen") }
    }
    /// macOS notifications when a task finishes and when Claude waits for you.
    @Published var notifyDone: Bool {
        didSet { UserDefaults.standard.set(notifyDone, forKey: "notifyDone") }
    }
    @Published var notifyWaiting: Bool {
        didSet { UserDefaults.standard.set(notifyWaiting, forKey: "notifyWaiting") }
    }
    @Published private(set) var loginOn = false
    @Published private(set) var loginNote: String?
    /// Set when macOS blocks the notifications.
    @Published var notifyNote: String?
    var onPanel: ((Bool) -> Void)?

    init() {
        let defaults = UserDefaults.standard
        panelVisible = defaults.object(forKey: "panelVisible") as? Bool ?? false
        hoverOpen = defaults.object(forKey: "hoverOpen") as? Bool ?? true
        notifyDone = defaults.object(forKey: "notifyDone") as? Bool ?? true
        notifyWaiting = defaults.object(forKey: "notifyWaiting") as? Bool ?? true
        readLogin()
    }

    func setLogin(_ on: Bool) {
        let error = LoginItem.set(on)
        readLogin()
        if let error { loginNote = "Non riuscito: \(error)" }
        if LoginItem.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    private func readLogin() {
        let status = LoginItem.status
        loginOn = status == .enabled || status == .requiresApproval
        loginNote = status == .requiresApproval
            ? "Approvalo in Impostazioni di Sistema > Generali > Elementi login." : nil
    }

    /// Shows the folder in the Finder. Never `open`: that would launch whatever sits at the path.
    func openLiveFolder(_ dir: URL) {
        let fm = FileManager.default
        let target = fm.fileExists(atPath: dir.path) ? dir : dir.deletingLastPathComponent()
        NSWorkspace.shared.activateFileViewerSelecting([target])
    }
}
