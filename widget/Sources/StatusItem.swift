import AppKit
import Combine
import SwiftUI

/// Menu bar item. While a task runs: its time and its estimate ("2m10s / ~4 min", coloured once
/// past the estimate) and how many others run. A hand when a task waits for you. Otherwise a tick
/// and the tasks finished in the last 30 minutes. A click opens the list; resting the pointer on
/// the item opens it too, and it closes again when the pointer goes away.
final class StatusController: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let store: TaskStore
    private let prefs: Prefs
    private var subscription: AnyCancellable?
    private var shownSymbol = ""
    private var hoverTimer: Timer?
    private var leaveTimer: Timer?
    private var openedByHover = false
    private var awayTicks = 0

    init(store: TaskStore, prefs: Prefs) {
        self.store = store
        self.prefs = prefs
        super.init()
        let host = NSHostingController(rootView: MenuView(store: store, prefs: prefs))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient
        if let button = item.button {
            button.target = self
            button.action = #selector(toggle(_:))
            button.imagePosition = .imageLeft
            button.addTrackingArea(NSTrackingArea(rect: .zero,
                                                  options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                                  owner: self, userInfo: nil))
        }
        // A click inside a list opened by hovering keeps it open, like one opened by a click.
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil,
                                               queue: .main) { [weak self] _ in self?.openedByHover = false }
        subscription = store.$now.sink { [weak self] _ in
            DispatchQueue.main.async { self?.refresh() }
        }
    }

    var titleForDebug: String { "title='\(item.button?.attributedTitle.string ?? "")'" }

    /// Opens the popover, saves a picture of it and closes it again (tests only).
    func dumpPopoverForDebug(to url: URL) {
        guard let button = item.button else { return }
        popover.appearance = NSAppearance(named: .aqua) // the capture has no background: dark text
        toggle(button)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, let view = self.popover.contentViewController?.view,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
            self.popover.performClose(nil)
            self.popover.appearance = nil
        }
    }

    @objc private func toggle(_ sender: NSStatusBarButton) {
        hoverTimer?.invalidate()
        if popover.isShown && openedByHover {
            openedByHover = false // a click on the item keeps the list open
            NSApp.activate(ignoringOtherApps: true)
        } else if popover.isShown {
            popover.performClose(sender)
        } else {
            openedByHover = false
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        }
    }

    // MARK: - opening on hover

    @objc func mouseEntered(_ event: NSEvent) {
        guard prefs.hoverOpen, !popover.isShown else { return }
        hoverTimer?.invalidate()
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self] _ in
            self?.openByHover()
        }
    }

    @objc func mouseExited(_ event: NSEvent) {
        hoverTimer?.invalidate()
        hoverTimer = nil
    }

    /// Without taking the focus from the app in front: the list only shows, and scrolls.
    private func openByHover() {
        guard let button = item.button, !popover.isShown else { return }
        openedByHover = true
        awayTicks = 0
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        leaveTimer?.invalidate()
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.checkPointer() }
        RunLoop.main.add(timer, forMode: .common)
        leaveTimer = timer
    }

    /// A list opened by hovering closes once the pointer has been away from it and the item for
    /// about a second.
    private func checkPointer() {
        guard popover.isShown, openedByHover else {
            leaveTimer?.invalidate()
            leaveTimer = nil
            return
        }
        let p = NSEvent.mouseLocation
        let areas = [item.button?.window?.frame, popover.contentViewController?.view.window?.frame]
            .compactMap { $0?.insetBy(dx: -16, dy: -16) }
        if areas.contains(where: { $0.contains(p) }) {
            awayTicks = 0
            return
        }
        awayTicks += 1
        if awayTicks >= 4 { popover.performClose(nil) }
    }

    // MARK: - the item

    private func refresh() {
        guard let button = item.button else { return }
        let now = store.now
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let title = NSMutableAttributedString()
        func add(_ text: String, _ color: NSColor? = nil) {
            var attrs: [NSAttributedString.Key: Any] = [.font: font]
            if let color { attrs[.foregroundColor] = color }
            title.append(NSAttributedString(string: text, attributes: attrs))
        }
        var tips: [String] = []
        let waiting = store.waitingCount
        if waiting > 0 {
            setSymbol("hand.raised.fill", tint: .systemOrange)
            add(" \(waiting)", .systemOrange)
            tips.append(waiting == 1 ? "1 task ti aspetta" : "\(waiting) task ti aspettano")
        }
        if let active = store.active {
            if waiting == 0 { setSymbol("timer", tint: nil) }
            let elapsed = active.elapsed(at: now)
            let over = active.overrun(at: now) != nil
            add(" " + clock(elapsed), over ? active.pace(at: now).menuColor : nil)
            if let est = active.estimateText { add(" / " + est) }
            let others = store.runningCount - 1
            if others > 0 { add("  +\(others)") }
            var tip = "In corso: \(active.shownName(hidePrompts: store.hidePrompts)), \(clock(elapsed))"
            if let est = active.estimateText { tip += " su \(est)" }
            if let overText = active.overrunText(at: now) { tip += ", \(overText)" }
            tips.append(tip)
            if others > 0 { tips.append(others == 1 ? "Un altro task in corso" : "Altri \(others) task in corso") }
        } else if waiting == 0 {
            setSymbol("checkmark.circle", tint: nil)
            let done = store.doneRecentlyCount
            if done > 0 { add(" \(done)") }
            tips.append(done == 1 ? "1 task finito negli ultimi 30 minuti"
                        : "\(done) task finiti negli ultimi 30 minuti")
        }
        button.attributedTitle = title
        button.toolTip = tips.joined(separator: "\n")
    }

    /// The item's symbol, replaced only when it changes.
    private func setSymbol(_ name: String, tint: NSColor?) {
        let key = name + (tint == nil ? "" : "+tint")
        guard key != shownSymbol, let button = item.button else { return }
        shownSymbol = key
        var image = NSImage(systemSymbolName: name, accessibilityDescription: "Task di Claude Code")
        if let tint {
            image = image?.withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [tint]))
            image?.isTemplate = false
        } else {
            image?.isTemplate = true
        }
        button.image = image
    }
}
