import AppKit
import Combine
import UserNotifications

/// Opens a session's chat in the Claude app (a claude://code/continue link), else the app itself.
func openChat(_ url: URL?) {
    if let url, url.scheme == "claude" {
        NSWorkspace.shared.open(url)
        return
    }
    if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop") {
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
    }
}

/// macOS notifications when a task finishes or starts waiting for you. Only changes seen while
/// the app runs count: what was already done or waiting at start-up is not announced again.
/// A click on a notification opens the session's chat.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private let store: TaskStore
    private let prefs: Prefs
    private let center = UNUserNotificationCenter.current()
    private let startedAt = Date().timeIntervalSince1970
    private var seen: [String: TaskState] = [:]
    /// Finished tasks, announced a few seconds later: a turn that ends with a question shows up
    /// first as done, then as waiting, and only "waiting" should be announced.
    private var pendingDone: [String: Double] = [:]
    private var primed = false
    private var subscriptions: Set<AnyCancellable> = []

    /// Wait before announcing a finished task.
    static let doneDelay: Double = 3

    init(store: TaskStore, prefs: Prefs) {
        self.store = store
        self.prefs = prefs
        super.init()
        center.delegate = self
        store.$items.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.check() }
            .store(in: &subscriptions)
        prefs.$notifyDone.combineLatest(prefs.$notifyWaiting)
            .sink { [weak self] done, waiting in if done || waiting { self?.authorize() } }
            .store(in: &subscriptions)
    }

    private func check() {
        let now = Date().timeIntervalSince1970
        var next: [String: TaskState] = [:]
        for item in store.items where store.showAutomated || !item.automated {
            let key = item.key
            let state = item.state
            let before = seen[key]
            next[key] = state
            guard primed else { continue }
            if state == .waiting, before != .waiting {
                pendingDone[key] = nil
                if prefs.notifyWaiting { post(item, waiting: true) }
            } else if state == .done, before != .done, before != .waiting,
                      before != nil || item.data.startTs > startedAt {
                pendingDone[key] = pendingDone[key] ?? now
            }
            if state == .done, let since = pendingDone[key], now - since >= Notifier.doneDelay {
                pendingDone[key] = nil
                if prefs.notifyDone { post(item, waiting: false) }
            }
        }
        pendingDone = pendingDone.filter { next[$0.key] == .done }
        seen = next
        primed = true
    }

    private func post(_ item: TaskItem, waiting: Bool) {
        let hide = store.hidePrompts
        let now = Date().timeIntervalSince1970
        let content = UNMutableNotificationContent()
        content.title = waiting ? "Claude ti aspetta" : "Task finito"
        content.subtitle = item.shownName(hidePrompts: hide)
        if waiting {
            content.body = item.waitingText(hidePrompts: hide)
        } else {
            var parts = ["Reale \(clock(item.elapsed(at: now)))"]
            if let est = item.estimateText { parts.append("stima \(est)") }
            if let over = item.overrunText(at: now) { parts.append(over) }
            content.body = parts.joined(separator: ", ")
        }
        content.sound = .default
        content.threadIdentifier = item.data.session ?? item.id
        if let url = item.chatURL { content.userInfo = ["url": url.absoluteString] }
        let id = "\(item.key)|\(waiting ? "waiting" : "done")"
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    private func authorize() {
        center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, _ in
            DispatchQueue.main.async {
                self?.prefs.notifyNote = granted ? nil
                    : "macOS blocca le notifiche di TaskETA: attivale in Impostazioni di Sistema > Notifiche."
            }
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    /// Shown even while the list is open.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let raw = response.notification.request.content.userInfo["url"] as? String
        DispatchQueue.main.async { openChat(raw.flatMap { URL(string: $0) }) }
        completionHandler()
    }
}
