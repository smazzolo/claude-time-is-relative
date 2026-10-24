import AppKit
import Charts
import SwiftUI

// The dashboard: a window with the history of task-eta's index (every finished task, with its real
// time, Claude's estimate, the model and the project). It reads the index only while it is open.

/// A finished task from the index.
struct PastTask: Identifiable {
    let id: String
    let start: Double
    let real: Double          // seconds
    let estimate: Double?     // Claude's ⏱ estimate, seconds
    let range: (low: Double, high: Double)?
    let model: String
    let project: String
    let prompt: String
    let session: String?

    var outcome: Outcome? { estimate.map { outcomeOf(real: real, estimate: $0, range: range) } }

    /// The tasks of an index.json (written by task_eta.py), headless runs left out.
    static func load(from url: URL) -> [PastTask] {
        guard isRegularFile(url.path), let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tasks = root["tasks"] as? [String: Any] else { return [] }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        // The index keeps the folder's name ("MarathonBet"); the home folder is "Home" whatever its
        // form: the full path, its name, or the name Claude Code gives its project folder.
        let homeNames: Set<String> = [home, URL(fileURLWithPath: home).lastPathComponent,
                                      home.replacingOccurrences(of: "/", with: "-")]
        var out: [PastTask] = []
        out.reserveCapacity(tasks.count)
        for (key, value) in tasks {
            guard let t = value as? [String: Any], (t["headless"] as? Bool) != true,
                  let real = sane((t["dur_s"] as? NSNumber)?.doubleValue), real > 0,
                  let start = sane((t["start_ts"] as? NSNumber)?.doubleValue), start > 0 else { continue }
            let est = sane((t["estimate_min"] as? NSNumber)?.doubleValue).flatMap { $0 > 0 ? $0 * 60 : nil }
            var range: (low: Double, high: Double)?
            if let r = t["est_range"] as? [NSNumber], r.count == 2,
               let lo = sane(r[0].doubleValue), let hi = sane(r[1].doubleValue), hi > lo, lo >= 0 {
                range = (lo, hi)
            }
            let cwd = (t["cwd"] as? String) ?? ""
            let project = cwd.isEmpty ? "?" : homeNames.contains(cwd) ? "Home"
                : cwd.contains("/") ? URL(fileURLWithPath: cwd).lastPathComponent : cwd
            let model = [t["model"] as? String, t["effort"] as? String].compactMap { $0 }.joined(separator: " ")
            let prompt = ((t["prompt"] as? String) ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
            out.append(PastTask(id: key, start: start, real: real, estimate: est, range: range,
                                model: model.isEmpty ? "?" : model, project: project,
                                prompt: String(prompt.prefix(300)), session: t["session"] as? String))
        }
        return out.sorted { $0.start > $1.start }
    }
}

enum DashRange: String, CaseIterable, Identifiable {
    case week, month, all
    var id: String { rawValue }
    var label: String { self == .week ? "7 giorni" : self == .month ? "30 giorni" : "Tutto" }
    var seconds: Double? { self == .week ? 7 * 86400 : self == .month ? 30 * 86400 : nil }
}

/// Everything the dashboard shows for one period, worked out once.
struct DashStats {
    struct Day: Identifiable { let date: Date; let hours: Double; var id: Date { date } }
    struct Point: Identifiable { let id: String; let estimate: Double; let real: Double; let outcome: Outcome }

    var count = 0
    var hours = 0.0
    var medianMinutes = 0.0
    var withEstimate = 0
    var inside = 0
    var outcomes: [Outcome: Int] = [:]
    var bestStreak = 0
    var currentStreak = 0
    var days: [Day] = []
    var projects: [(name: String, hours: Double)] = []
    var models: [(name: String, hours: Double)] = []
    var heat = Array(repeating: Array(repeating: 0, count: 24), count: 7)  // Monday first
    var points: [Point] = []

    init() {}

    init(_ tasks: [PastTask]) {
        count = tasks.count
        hours = tasks.reduce(0) { $0 + $1.real } / 3600
        let reals = tasks.map(\.real).sorted()
        if !reals.isEmpty {
            let mid = reals.count / 2
            medianMinutes = (reals.count % 2 == 1 ? reals[mid] : (reals[mid - 1] + reals[mid]) / 2) / 60
        }
        let calendar = Calendar.current
        var byDay: [Date: Double] = [:]
        var byProject: [String: Double] = [:]
        var byModel: [String: Double] = [:]
        for t in tasks {
            let date = Date(timeIntervalSince1970: t.start)
            byDay[calendar.startOfDay(for: date), default: 0] += t.real / 3600
            byProject[t.project, default: 0] += t.real / 3600
            byModel[t.model, default: 0] += t.real / 3600
            let weekday = (calendar.component(.weekday, from: date) + 5) % 7  // Sunday 1 -> 6, Monday 2 -> 0
            heat[weekday][calendar.component(.hour, from: date)] += 1
            if let est = t.estimate, let o = t.outcome {
                withEstimate += 1
                outcomes[o, default: 0] += 1
                if o == .exact || o == .onTime { inside += 1 }
                points.append(Point(id: t.id, estimate: est, real: t.real, outcome: o))
            }
        }
        days = byDay.map { Day(date: $0.key, hours: $0.value) }.sorted { $0.date < $1.date }
        projects = byProject.sorted { $0.value > $1.value }.prefix(6).map { ($0.key, $0.value) }
        models = byModel.sorted { $0.value > $1.value }.prefix(6).map { ($0.key, $0.value) }
        var run = 0
        for t in tasks.reversed() { // oldest first
            guard let o = t.outcome else { continue }
            run = (o == .exact || o == .onTime) ? run + 1 : 0
            bestStreak = max(bestStreak, run)
        }
        currentStreak = run
    }
}

final class DashboardModel: ObservableObject {
    @Published private(set) var all: [PastTask] = []
    @Published private(set) var stats = DashStats()
    @Published private(set) var loading = false
    @Published var range: DashRange = .all { didSet { recompute() } }
    @Published var query = ""
    /// Rows of the history at most: the newest; a search finds the others.
    var historyLimit = 200
    let indexURL: URL
    let chatLink: (String) -> URL?

    init(indexURL: URL, chatLink: @escaping (String) -> URL?) {
        self.indexURL = indexURL
        self.chatLink = chatLink
    }

    /// The index is read away from the main thread: 1-2 MB of JSON.
    func reload() {
        loading = true
        let url = indexURL
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let tasks = PastTask.load(from: url)
            DispatchQueue.main.async {
                self?.all = tasks
                self?.loading = false
                self?.recompute()
            }
        }
    }

    /// The same, on the calling thread (snapshots and tests).
    func loadNow() {
        all = PastTask.load(from: indexURL)
        recompute()
    }

    /// Frees the history when the window closes.
    func drop() {
        all = []
        stats = DashStats()
    }

    var inRange: [PastTask] {
        guard let span = range.seconds else { return all }
        let from = Date().timeIntervalSince1970 - span
        return all.filter { $0.start >= from }
    }

    var history: [PastTask] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let list = q.isEmpty ? inRange : inRange.filter { $0.prompt.lowercased().contains(q) || $0.project.lowercased().contains(q) }
        return Array(list.prefix(historyLimit))
    }

    private func recompute() { stats = DashStats(inRange) }
}

// MARK: - the view

func decimal(_ value: Double, _ digits: Int = 1) -> String {
    String(format: "%.\(digits)f", value).replacingOccurrences(of: ".", with: ",")
}

/// "45s", "3m", "1h" for the log axes.
private func axisTime(_ s: Double) -> String {
    s < 60 ? "\(safeInt(s))s" : s < 3600 ? "\(safeInt(s / 60))m" : "\(safeInt(s / 3600))h"
}

private extension Outcome {
    var symbol: BasicChartSymbolShape {
        switch self {
        case .exact: return .triangle
        case .faster: return .square
        case .onTime: return .circle
        case .slower: return .diamond
        }
    }
}

struct DashCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
    }
}

struct DashboardView: View {
    @ObservedObject var model: DashboardModel

    var body: some View {
        ScrollView {
            DashboardContent(model: model).padding(20)
        }
        .frame(minWidth: 860, minHeight: 600)
    }
}

/// The dashboard without its scroll view (the snapshot draws this).
struct DashboardContent: View {
    @ObservedObject var model: DashboardModel

    var body: some View {
            VStack(alignment: .leading, spacing: 14) {
                header
                if model.loading && model.all.isEmpty {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                } else if model.stats.count == 0 {
                    Text("Nessun task in questo periodo: prova con un periodo più lungo.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 200)
                } else {
                    KPIRow(stats: model.stats)
                    InsightsCard(insights: WeeklyInsights.load())
                    OutcomesCard(stats: model.stats)
                    HStack(alignment: .top, spacing: 14) {
                        ScatterCard(stats: model.stats)
                        DaysCard(stats: model.stats)
                    }
                    HStack(alignment: .top, spacing: 14) {
                        DashCard(title: "Dove va il tempo, per progetto") { HoursBars(rows: model.stats.projects) }
                        DashCard(title: "Per modello") { HoursBars(rows: model.stats.models) }
                    }
                    HeatCard(stats: model.stats)
                    // The game: the estimates' gems and the mini golf, side by side in the page.
                    Text("Il gioco").font(.system(size: 17, weight: .bold, design: .rounded)).padding(.top, 6)
                    GemsCard(stats: ProcessInfo.processInfo.environment["TASKETA_DEBUG_GEMS"] != nil
                             ? GemStats.sample() : GemStats(model.all))
                    MinigolfCard(store: DashboardController.shared.store)
                    HistoryCard(model: model)
                }
            }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Analytics dei task").font(.system(size: 22, weight: .bold, design: .rounded))
            Text("Yako").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            Spacer()
            Picker("Periodo", selection: $model.range) {
                ForEach(DashRange.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 260)
            Button { model.reload() } label: { Image(systemName: "arrow.clockwise") }
                .help("Rileggi l'indice (⌘R)")
                .keyboardShortcut("r")
                .dwellClick { model.reload() }
            Button { SettingsController.shared.show() } label: { Image(systemName: "gearshape") }
                .help("Impostazioni (⌘,)")
                .dwellClick { SettingsController.shared.show() }
            // ⌘1, ⌘2, ⌘3: the periods, from the keyboard.
            ForEach(Array(DashRange.allCases.enumerated()), id: \.offset) { i, range in
                Button("") { model.range = range }
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
                    .frame(width: 0, height: 0)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
        }
    }
}

struct KPIRow: View {
    let stats: DashStats

    var body: some View {
        HStack(spacing: 14) {
            tile("Task", "\(stats.count)", "mediana \(decimal(stats.medianMinutes)) min")
            tile("Ore di lavoro", decimal(stats.hours), "di Claude, non tue")
            tile("Stime azzeccate",
                 stats.withEstimate == 0 ? "–" : "\(safeInt(Double(stats.inside) / Double(stats.withEstimate) * 100))%",
                 "\(stats.inside) su \(stats.withEstimate) nella forbice")
            tile("Serie migliore", "\(stats.bestStreak) di fila", "ora: \(stats.currentStreak)")
        }
    }

    private func tile(_ label: String, _ value: String, _ sub: String) -> some View {
        DashCard(title: label) {
            VStack(alignment: .leading, spacing: 2) {
                Text(value).font(.system(size: 26, weight: .bold, design: .rounded).monospacedDigit())
                Text(sub).font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
    }
}

struct OutcomesCard: View {
    let stats: DashStats

    var body: some View {
        DashCard(title: "Gli esiti delle stime") {
            HStack(spacing: 12) {
                ForEach([Outcome.exact, .faster, .onTime, .slower], id: \.self) { o in
                    let n = stats.outcomes[o] ?? 0
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(o.emoji).font(.system(size: 22))
                            Text("\(n)").font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                            Text(stats.withEstimate == 0 ? "" : "\(safeInt(Double(n) / Double(stats.withEstimate) * 100))%")
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        Text(String(o.stamp.dropFirst(2))).font(.system(size: 12, weight: .medium))
                        if let aside = o.aside {
                            Text("sempre con \(aside) a lato").font(.system(size: 10.5)).foregroundStyle(.secondary)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10).fill(o.palette[0].opacity(0.12)))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(o.palette[0].opacity(0.45), lineWidth: 0.8))
                }
            }
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach([Outcome.exact, .faster, .onTime, .slower], id: \.self) { o in
                        let share = stats.withEstimate == 0 ? 0 : Double(stats.outcomes[o] ?? 0) / Double(stats.withEstimate)
                        Capsule().fill(LinearGradient(colors: Array(o.palette.prefix(2)), startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(0, geo.size.width * share - 2))
                    }
                }
            }
            .frame(height: 10)
        }
    }
}

struct ScatterCard: View {
    let stats: DashStats

    var body: some View {
        DashCard(title: "Stima contro tempo reale") {
            HStack(spacing: 12) {
                ForEach([Outcome.exact, .faster, .onTime, .slower], id: \.self) { o in
                    HStack(spacing: 4) {
                        Circle().fill(o.palette[0]).frame(width: 8, height: 8)
                        Text(String(o.stamp.dropFirst(2))).font(.system(size: 10.5)).foregroundStyle(.secondary)
                    }
                }
            }
            let lo = 5.0, hi = max(3600.0, (stats.points.map { max($0.real, $0.estimate) }.max() ?? 0) * 1.2)
            Chart {
                ForEach([lo, hi], id: \.self) { v in
                    LineMark(x: .value("Stima", v), y: .value("Reale", v), series: .value("Linea", "stima perfetta"))
                        .foregroundStyle(Color.secondary.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
                ForEach(stats.points) { p in
                    PointMark(x: .value("Stima", max(lo, p.estimate)), y: .value("Reale", max(lo, p.real)))
                        .foregroundStyle(p.outcome.palette[0])
                        .symbol(p.outcome.symbol)
                        .symbolSize(36)
                }
            }
            .chartXScale(domain: lo...hi, type: .log)
            .chartYScale(domain: lo...hi, type: .log)
            .chartXAxis { logAxis }
            .chartYAxis { logAxis }
            .chartXAxisLabel("stima")
            .chartYAxisLabel("reale")
            .frame(height: 240)
        }
    }

    private var logAxis: some AxisContent {
        AxisMarks(values: [10.0, 60, 300, 1800, 3600 * 3]) { value in
            AxisGridLine()
            AxisValueLabel { if let v = value.as(Double.self) { Text(axisTime(v)) } }
        }
    }
}

struct DaysCard: View {
    let stats: DashStats

    var body: some View {
        DashCard(title: "Ore per giorno") {
            Chart(stats.days) { day in
                BarMark(x: .value("Giorno", day.date, unit: .day), y: .value("Ore", day.hours))
                    .foregroundStyle(LinearGradient(colors: [Color(red: 0.37, green: 0.88, blue: 0.77),
                                                             Color(red: 0.18, green: 0.62, blue: 0.84)],
                                                    startPoint: .bottom, endPoint: .top))
                    .cornerRadius(4)
            }
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: labelStride)) { _ in
                AxisValueLabel(format: .dateTime.day().month(.defaultDigits))
            } }
            .frame(height: 262)
        }
    }
}

extension DaysCard {
    /// About six dates on the axis, whatever the period.
    var labelStride: Int {
        guard let first = stats.days.first?.date, let last = stats.days.last?.date else { return 1 }
        return max(1, Int(last.timeIntervalSince(first) / 86400 / 6))
    }
}

struct HoursBars: View {
    let rows: [(name: String, hours: Double)]

    var body: some View {
        let top = max(rows.map(\.hours).max() ?? 1, 0.01)
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(row.name).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text("\(decimal(row.hours)) h").font(.timer(11, .medium)).foregroundStyle(.secondary)
                    }
                    GeometryReader { geo in
                        Capsule().fill(Pace.neutral.gradient).frame(width: max(6, geo.size.width * row.hours / top))
                    }
                    .frame(height: 7)
                }
            }
        }
    }
}

struct HeatCard: View {
    let stats: DashStats
    private let days = ["lun", "mar", "mer", "gio", "ven", "sab", "dom"]

    var body: some View {
        let top = max(1, stats.heat.flatMap { $0 }.max() ?? 1)
        DashCard(title: "Quando lavori (task avviati)") {
            VStack(spacing: 3) {
                HStack(spacing: 3) {
                    Text("").frame(width: 28)
                    ForEach(0..<24, id: \.self) { h in
                        Text(h % 3 == 0 ? "\(h)" : "").font(.system(size: 9.5)).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                ForEach(0..<7, id: \.self) { d in
                    HStack(spacing: 3) {
                        Text(days[d]).font(.system(size: 10.5)).foregroundStyle(.secondary).frame(width: 28, alignment: .leading)
                        ForEach(0..<24, id: \.self) { h in
                            let n = stats.heat[d][h]
                            RoundedRectangle(cornerRadius: 3)
                                .fill(n == 0 ? Color.primary.opacity(0.05)
                                      : Color(red: 0.18, green: 0.62, blue: 0.84).opacity(0.25 + 0.75 * Double(n) / Double(top)))
                                .frame(height: 16)
                                .frame(maxWidth: .infinity)
                                .help("\(days[d]) ore \(h): \(n) task")
                        }
                    }
                }
            }
        }
    }
}

struct HistoryCard: View {
    @ObservedObject var model: DashboardModel

    var body: some View {
        DashCard(title: "Storico") {
            TextField("Cerca nei prompt o nei progetti", text: $model.query)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 320)
            let rows = model.history
            if rows.isEmpty {
                Text("Nessun task contiene questo testo.").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(rows) { task in
                    HistoryRow(task: task, link: task.session.flatMap(model.chatLink))
                    Divider().opacity(0.4)
                }
            }
            if rows.count == model.historyLimit {
                Text("Mostrati i \(model.historyLimit) più recenti: cerca per trovarne altri.").font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
    }
}

struct HistoryRow: View {
    let task: PastTask
    let link: URL?

    var body: some View {
        HStack(spacing: 10) {
            Text(Date(timeIntervalSince1970: task.start).formatted(.dateTime.day().month(.twoDigits).hour().minute()))
                .font(.timer(11, .regular)).foregroundStyle(.secondary).frame(width: 92, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(task.prompt.isEmpty ? "…" : task.prompt).font(.system(size: 12)).lineLimit(1).truncationMode(.tail)
                    .help(task.prompt)
                Text("\(task.project)  \(task.model)").font(.system(size: 10.5)).foregroundStyle(.tertiary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(task.estimate.map { "\(clock(task.real)) su \(approxEstimate($0))" } ?? clock(task.real))
                .font(.timer(11, .medium)).foregroundStyle(.secondary).fixedSize()
            if let o = task.outcome {
                Text(o.stamp).font(.system(size: 10.5, weight: .semibold)).lineLimit(1).fixedSize()
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Capsule().fill(o.palette[0].opacity(0.14)))
                    .overlay(Capsule().strokeBorder(o.palette[0].opacity(0.6), lineWidth: 0.8))
            }
            if let link {
                Button { openChat(link) } label: { Image(systemName: "arrow.up.forward.square") }
                    .buttonStyle(.borderless)
                    .help("Apri la chat")
            } else {
                Image(systemName: "arrow.up.forward.square").foregroundStyle(.quaternary)
                    .help("La chat non è nell'app Claude")
            }
        }
        .padding(.vertical, 6)
    }
}

// MARK: - the window

/// The dashboard window: one, made on first use, its history dropped when closed.
final class DashboardController: NSObject, NSWindowDelegate {
    static let shared = DashboardController()
    /// The live store: where the index is, and the app's sessions for the chat links.
    var store: TaskStore?
    private var window: NSWindow?
    private var model: DashboardModel?

    func show() {
        guard let store else { return }
        if window == nil {
            let model = DashboardModel(indexURL: store.dir.deletingLastPathComponent().appendingPathComponent("index.json"),
                                       chatLink: { [weak store] cli in store?.appSession(forCLI: cli)?.id.flatMap {
                                           URL(string: "claude://code/continue?session=\($0)") } })
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 820),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.title = "Analytics dei task"
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            window.contentViewController = NSHostingController(rootView: DashboardView(model: model))
            window.setContentSize(NSSize(width: 980, height: 820))
            window.center()
            window.setFrameAutosaveName("TaskETADashboard")
            window.delegate = self
            self.window = window
            self.model = model
        }
        model?.reload()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { model?.drop() }
}

// MARK: - settings

/// The settings in a window of their own: the same as behind the gear, reachable from the
/// TaskETA menu (⌘,) and from the dashboard.
struct SettingsView: View {
    @ObservedObject var store: TaskStore
    @ObservedObject var prefs: Prefs
    @ObservedObject var phone: PhoneServer
    @State private var scriptNote: String?

    var body: some View {
        Form {
            Section("Dove vederli") {
                Toggle("Pannello sul desktop", isOn: $prefs.panelVisible)
                Toggle("Pannello corto, solo i conteggi", isOn: $store.compact)
                Toggle("Apri la lista passando sul simbolo", isOn: $prefs.hoverOpen)
                Toggle("Pulsante nella Touch Bar", isOn: $prefs.touchBarOn)
                Toggle("Clic restando sopra con il puntatore", isOn: $prefs.dwellClick)
                    .help("Su «Leggi l'analisi», «Apri la dashboard», le cartelle e «Altri»: una linea si riempie e poi è come un clic.")
            }
            Section("Avvisi") {
                Picker("Quando", selection: $prefs.notifyMode) {
                    ForEach(NotifyMode.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Quando un task finisce", isOn: $prefs.notifyDone)
                    .disabled(prefs.notifyMode == .never)
                Toggle("Quando Claude ti aspetta", isOn: $prefs.notifyWaiting)
                    .disabled(prefs.notifyMode == .never)
            }
            Section("Privacy") {
                Toggle("Nascondi prompt e titoli (condivisione schermo)", isOn: $store.hidePrompts)
                Toggle("Mostra le run automatiche (claude -p)", isOn: $store.showAutomated)
            }
            Section("iPhone") {
                Toggle("Widget sull'iPhone (stessa Wi-Fi del Mac)", isOn: $prefs.phoneOn)
                if prefs.phoneOn {
                    ForEach([phone.note, phone.scriptNote].compactMap { $0 }, id: \.self) { note in
                        Text(note).font(.system(size: 11)).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    HStack {
                        Button("Copia lo script") { copyScript() }
                        Button("Mettilo in Scriptable") { saveScript() }
                            .disabled(!FileManager.default.fileExists(atPath: PhoneScript.iCloudFolder.path))
                        Button("Nuovo codice") { newToken() }
                    }
                    Text(scriptNote ?? "Lo script si aggiorna da solo in iCloud Drive > Scriptable: sull'iPhone compare in Scriptable come TaskETA. Senza iCloud, «Copia lo script» lo mette negli appunti per incollarlo in un nuovo script.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            Section("Sistema") {
                Toggle("Apri al login", isOn: Binding(get: { prefs.loginOn }, set: { prefs.setLogin($0) }))
                ForEach([prefs.loginNote, prefs.notifyNote].compactMap { $0 }, id: \.self) { note in
                    Text(note).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                HStack {
                    Button("Apri la dashboard") { DashboardController.shared.show() }
                        .dwellClick { DashboardController.shared.show() }
                    Button("Mostra la cartella dei file live") { prefs.openLiveFolder(store.dir) }
                        .dwellClick { prefs.openLiveFolder(store.dir) }
                }
                HStack {
                    Button("Cartella dei suoni") {
                        try? FileManager.default.createDirectory(at: JohnCena.soundsDir, withIntermediateDirectories: true)
                        NSWorkspace.shared.activateFileViewerSelecting([JohnCena.soundsDir])
                    }
                    Button("Prova l'esultanza") { JohnCena.cheer(level: 3) }
                }
                Text("Metti in questa cartella un tuo audio chiamato john-cena (mp3, m4a, wav o aiff): lo sentirai quando fai buca.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 470)
    }

    private func copyScript() {
        guard let text = PhoneScript.text(token: prefs.phoneToken) else {
            scriptNote = "Script non trovato nell'app: rifai la build."
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        scriptNote = "Copiato. Sull'iPhone: Scriptable > + > incolla, e chiamalo TaskETA."
    }

    private func saveScript() {
        let url = PhoneScript.iCloudFolder.appendingPathComponent("TaskETA.js")
        guard let text = PhoneScript.text(token: prefs.phoneToken),
              (try? text.write(to: url, atomically: true, encoding: .utf8)) != nil else {
            scriptNote = "Non riuscito a scrivere in iCloud Drive > Scriptable."
            return
        }
        scriptNote = "Salvato in iCloud Drive > Scriptable > TaskETA: tra poco è anche sull'iPhone."
        phone.syncScript()
    }

    /// A new code locks out the scripts already on the iPhone: the one in iCloud is rewritten.
    private func newToken() {
        prefs.phoneToken = Prefs.newToken()
        let saved = PhoneScript.iCloudFolder.appendingPathComponent("TaskETA.js")
        if FileManager.default.fileExists(atPath: saved.path) {
            saveScript()
        } else {
            scriptNote = "Codice nuovo: rimetti lo script sull'iPhone, quello vecchio non entra più."
        }
    }
}

final class SettingsController {
    static let shared = SettingsController()
    var store: TaskStore?
    var prefs: Prefs?
    var phone: PhoneServer?
    private var window: NSWindow?

    func show() {
        guard let store, let prefs, let phone else { return }
        if window == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 470, height: 520),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Impostazioni di TaskETA"
            window.isReleasedWhenClosed = false
            let host = NSHostingController(rootView: SettingsView(store: store, prefs: prefs, phone: phone))
            host.sizingOptions = .preferredContentSize
            window.contentViewController = host
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

// MARK: - mini golf

/// The mini golf's figures, best games and achievements. Before it is unlocked, only a hint and
/// the achievements, greyed out.
struct MinigolfCard: View {
    let store: TaskStore?

    var body: some View {
        let sample = ProcessInfo.processInfo.environment["TASKETA_DEBUG_GOLF"] != nil
        let stats = sample ? GolfStats.sample() : GolfStats.load()
        let unlocked = sample || (store?.golfUnlocked ?? false)
        let clicks = store?.dotClicks ?? 0
        // "scorrimento": the slide along "in corso" of v2.3, the shortcut before the keys.
        let bySlide = ["tasti", "scorrimento"].contains(UserDefaults.standard.string(forKey: "golfUnlockedBy") ?? "")
        DashCard(title: "Minigolf") {
            if !unlocked && stats.games.isEmpty {
                HStack(spacing: 12) {
                    Text("🔒").font(.system(size: 30))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Nel pallino verde di «in corso» si nasconde qualcosa.")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Clic finora: \(clicks) di 101").font(.system(size: 11)).foregroundStyle(.secondary)
                        ProgressView(value: min(1, Double(clicks) / 101)).frame(maxWidth: 260)
                    }
                }
            } else {
                HStack(spacing: 10) {
                    stat("Partite", "\(stats.games.count)", "\(stats.shots) tiri")
                    stat("Buche", "\(stats.holes)",
                         stats.games.isEmpty ? "–" : "\(safeInt(Double(stats.holes) / Double(stats.games.count) * 100))% delle partite")
                    stat("Serie", "\(stats.streak) di fila", "migliore \(stats.bestStreak)")
                    stat("Record sponde", "\(stats.bestCushions)", "\(stats.totalCushions) sponde in tutto")
                    stat("Punti", "\(stats.points)", "migliore partita \(stats.bestPoints)")
                }
                HStack(spacing: 10) {
                    stat("Tiri per buca", stats.shotsPerHole.map { decimal($0) } ?? "–", "par 3")
                    stat("Quasi buche", "\(stats.nearMisses)", "😱 a un soffio")
                    stat("Buca più veloce", stats.fastestHole.map { clock($0) } ?? "–", "dal primo tiro")
                    stat("Sfida di oggi", stats.challengeDoneToday ? "✅ vinta" : "📅 da fare",
                         "\(GolfChallenge.of().text), \(stats.challengeStreak) \(stats.challengeStreak == 1 ? "giorno" : "giorni") di fila")
                }
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Buche per par").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                        Chart(stats.parCounts, id: \.label) { row in
                            BarMark(x: .value("Par", row.label), y: .value("Buche", row.count))
                                .foregroundStyle(Pace.green.gradient)
                                .cornerRadius(4)
                        }
                        .frame(height: 150)
                    }
                    .frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Le migliori partite").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                        if stats.bestGames.isEmpty {
                            Text("Ancora nessuna buca.").font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                        ForEach(Array(stats.bestGames.enumerated()), id: \.offset) { i, game in
                            HStack(spacing: 8) {
                                Text(["🥇", "🥈", "🥉", "4.", "5."][i]).frame(width: 22)
                                Text(GolfPar.label(shots: game.shots)).font(.system(size: 12, weight: .semibold))
                                Text("\(game.shots) \(game.shots == 1 ? "tiro" : "tiri"), \(game.cushions) \(game.cushions == 1 ? "sponda" : "sponde")")
                                    .font(.system(size: 11)).foregroundStyle(.secondary)
                                Spacer()
                                Text("\(game.points) punti").font(.timer(12, .bold))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            Text("Traguardi").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                ForEach(stats.achievements(dotClicks: clicks, unlocked: unlocked, unlockedBySlide: bySlide)) { a in
                    HStack(spacing: 8) {
                        Text(a.earned ? a.emoji : "❔").font(.system(size: 20)).grayscale(a.earned ? 0 : 1)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(a.title).font(.system(size: 12, weight: .semibold))
                            Text(a.how).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 10).fill(a.earned ? Outcome.exact.palette[0].opacity(0.14) : Color.primary.opacity(0.04)))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(a.earned ? Outcome.exact.palette[0].opacity(0.6) : Color.primary.opacity(0.08), lineWidth: 0.8))
                    .opacity(a.earned ? 1 : 0.6)
                }
            }
        }
    }

    private func stat(_ label: String, _ value: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 11)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
            Text(sub).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(2)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
    }
}
