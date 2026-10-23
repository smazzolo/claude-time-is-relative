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

/// When the app announces a finished task or one that waits for you.
enum NotifyMode: String, CaseIterable, Identifiable {
    /// Only while the widget is in view: the list open, or the desktop panel on a screen and not
    /// covered by windows. You are watching it, waiting for the task.
    case watching
    case always
    case never

    var id: String { rawValue }

    var label: String {
        switch self {
        case .watching: return "Con il widget a vista"
        case .always: return "Sempre"
        case .never: return "Mai"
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
    /// When to announce: while the widget is in view (the default), always, or never.
    @Published var notifyMode: NotifyMode {
        didSet { UserDefaults.standard.set(notifyMode.rawValue, forKey: "notifyMode") }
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
        notifyMode = defaults.string(forKey: "notifyMode").flatMap(NotifyMode.init(rawValue:)) ?? .watching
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
