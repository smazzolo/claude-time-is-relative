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
    /// The kind of work in Claude's ⏱ line: quick, medium, long or agents.
    var kind: String? = nil
    /// For the useless statistics: Claude's working seconds, the seconds it waited for you, its
    /// tools and the files it changed (by extension), the subagents, and whether you stopped it.
    var active: Double = 0
    var wait: Double = 0
    var toolNames: [String: Int] = [:]
    var editExts: [String: Int] = [:]
    var agents = 0
    var interrupted = false
    /// For the game's clean shot: the times the task stopped and started again, and its tool calls.
    var segments = 1
    var tools = 0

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
                                prompt: String(prompt.prefix(300)), session: t["session"] as? String,
                                kind: t["kind_declared"] as? String,
                                active: sane((t["active_s"] as? NSNumber)?.doubleValue).map { max(0, $0) } ?? real,
                                wait: sane((t["wait_s"] as? NSNumber)?.doubleValue).map { max(0, $0) } ?? 0,
                                toolNames: counts(t["tool_names"]), editExts: counts(t["edit_exts"]),
                                agents: (t["agents"] as? NSNumber)?.intValue ?? 0,
                                interrupted: (t["interrupted"] as? Bool) ?? false,
                                segments: (t["segments"] as? NSNumber)?.intValue ?? 1,
                                tools: (t["tools"] as? NSNumber)?.intValue ?? 0))
        }
        return out.sorted { $0.start > $1.start }
    }

    /// {"Bash": 21, "Read": 14}: names and counts, anything else left out.
    private static func counts(_ value: Any?) -> [String: Int] {
        guard let dict = value as? [String: Any] else { return [:] }
        var out: [String: Int] = [:]
        for (k, v) in dict { if let n = (v as? NSNumber)?.intValue, n > 0, !k.isEmpty { out[String(k.prefix(80))] = n } }
        return out
    }
}

enum DashRange: String, CaseIterable, Identifiable {
    case week, month, all
    var id: String { rawValue }
    var label: String { self == .week ? "7 giorni" : self == .month ? "30 giorni" : "Tutto" }
    /// Whole days, today included: "7 giorni" is today and the 6 before.
    var days: Int? { self == .week ? 7 : self == .month ? 30 : nil }
    /// The period before, for the comparisons: "+12% sui 7 giorni prima".
    var before: String? { self == .week ? "7 giorni prima" : self == .month ? "30 giorni prima" : nil }
}

/// Everything the dashboard shows for one period, worked out once.
struct DashStats {
    struct Day: Identifiable { let date: Date; let hours: Double; var id: Date { date } }
    struct Point: Identifiable { let id: String; let estimate: Double; let real: Double; let outcome: Outcome }
    /// How the estimates of a group went: how many, how many inside the range, and how long the
    /// work took against the estimate (the median of real ÷ estimate: 2 is twice as long).
    struct Accuracy: Identifiable {
        let name: String
        let count: Int
        let inside: Int
        let ratio: Double
        var id: String { name }
        var share: Double { count == 0 ? 0 : Double(inside) / Double(count) }
    }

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
    /// Where the estimates miss: by kind of work, by model, by project.
    var byKind: [Accuracy] = []
    var accuracyByModel: [Accuracy] = []
    var accuracyByProject: [Accuracy] = []
    /// The outcomes of the latest estimates, newest first.
    var recent: [Outcome] = []

    /// The kinds of the ⏱ line in their order, with the words of the dashboard.
    static let kinds: [(key: String, name: String)] = [
        ("quick", "Rapido (1-3)"), ("medium", "Medio (4-15)"), ("long", "Lungo (16+)"), ("agents", "Con subagenti"),
    ]
    /// Every estimate together: the line each group is compared with.
    var overall: Accuracy {
        let ratios = points.map { $0.real / max($0.estimate, 1) }.sorted()
        let mid = ratios.count / 2
        let median = ratios.isEmpty ? 0 : ratios.count % 2 == 1 ? ratios[mid] : (ratios[mid - 1] + ratios[mid]) / 2
        return Accuracy(name: "Tutte le stime", count: withEstimate, inside: inside, ratio: median)
    }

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
        recent = Array(tasks.compactMap(\.outcome).prefix(24))
        let kindOrder = DashStats.kinds.map(\.key)
        byKind = DashStats.accuracy(tasks, minCount: 1) { $0.kind }
            .sorted { (kindOrder.firstIndex(of: $0.name) ?? 9) < (kindOrder.firstIndex(of: $1.name) ?? 9) }
            .map { a in Accuracy(name: DashStats.kinds.first { $0.key == a.name }?.name ?? a.name,
                                 count: a.count, inside: a.inside, ratio: a.ratio) }
        accuracyByModel = DashStats.accuracy(tasks, minCount: 3) { $0.model }
        accuracyByProject = DashStats.accuracy(tasks, minCount: 3) { $0.project }
    }

    /// The groups with at least `minCount` estimates, the biggest first.
    private static func accuracy(_ tasks: [PastTask], minCount: Int, by key: (PastTask) -> String?) -> [Accuracy] {
        var groups: [String: (inside: Int, ratios: [Double])] = [:]
        for t in tasks {
            guard let est = t.estimate, est > 0, let o = t.outcome, let k = key(t) else { continue }
            var g = groups[k] ?? (0, [])
            g.ratios.append(t.real / est)
            if o == .exact || o == .onTime { g.inside += 1 }
            groups[k] = g
        }
        return groups.filter { $0.value.ratios.count >= minCount }
            .map { k, g in
                let r = g.ratios.sorted(), mid = r.count / 2
                return Accuracy(name: k, count: r.count, inside: g.inside,
                                ratio: r.count % 2 == 1 ? r[mid] : (r[mid - 1] + r[mid]) / 2)
            }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }
    }
}

/// Today against yesterday, whatever the period picked.
struct DayFigures {
    var hours = 0.0
    var count = 0
    var yesterdayHours = 0.0
    /// Hours of the tasks started in each hour of today.
    var hourly = Array(repeating: 0.0, count: 24)

    init() {}

    init(_ tasks: [PastTask], now: Date = Date()) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now).timeIntervalSince1970
        let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now))?.timeIntervalSince1970 ?? today - 86400
        for t in tasks where t.start >= yesterday {
            if t.start >= today {
                hours += t.real / 3600
                count += 1
                hourly[calendar.component(.hour, from: Date(timeIntervalSince1970: t.start))] += t.real / 3600
            } else {
                yesterdayHours += t.real / 3600
            }
        }
    }
}

final class DashboardModel: ObservableObject {
    @Published private(set) var all: [PastTask] = []
    @Published private(set) var stats = DashStats()
    /// The period of the same length just before (nil for "Tutto"): the figures compare with it.
    @Published private(set) var previous: DashStats?
    @Published private(set) var today = DayFigures()
    @Published private(set) var loading = false
    /// The period, remembered; the first time the last 7 days, where every figure has the week
    /// before to compare with.
    @Published var range: DashRange = DashboardModel.savedRange {
        didSet {
            if !DashDebug.snapshot { UserDefaults.standard.set(range.rawValue, forKey: "dashboardRange") }
            recompute()
        }
    }
    @Published var query = ""
    /// Rows of the history at most: the newest; a search finds the others.
    var historyLimit = 200
    let indexURL: URL
    let chatLink: (String) -> URL?

    /// TASKETA_DEBUG_DASH can pick it for a snapshot: week, month, everything.
    private static var savedRange: DashRange {
        let flags = DashDebug.flags
        if flags.contains("week") { return .week }
        if flags.contains("month") { return .month }
        if flags.contains("everything") { return .all }
        return UserDefaults.standard.string(forKey: "dashboardRange").flatMap(DashRange.init(rawValue:)) ?? .week
    }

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
        previous = nil
        today = DayFigures()
    }

    var inRange: [PastTask] {
        guard range.days != nil else { return all }
        let from = periodStart.timeIntervalSince1970
        return all.filter { $0.start >= from }
    }

    var history: [PastTask] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let list = q.isEmpty ? inRange : inRange.filter { $0.prompt.lowercased().contains(q) || $0.project.lowercased().contains(q) }
        return Array(list.prefix(historyLimit))
    }

    /// The projects of the whole history, most hours first: the ones to give a logo to.
    var projectNames: [String] {
        var hours: [String: Double] = [:]
        for t in all { hours[t.project, default: 0] += t.real }
        return hours.sorted { $0.value > $1.value }.prefix(14).map(\.key)
    }

    /// The first day of the period: the start of the charts' axis.
    var periodStart: Date {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        if let days = range.days { return calendar.date(byAdding: .day, value: 1 - days, to: today) ?? today }
        return calendar.startOfDay(for: Date(timeIntervalSince1970: all.last?.start ?? Date().timeIntervalSince1970))
    }

    /// The period in words, for the widgets' subtitles.
    var periodText: String {
        switch range {
        case .week: return "ultimi 7 giorni"
        case .month: return "ultimi 30 giorni"
        case .all: return "dal " + periodStart.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "it_IT")))
        }
    }

    private func recompute() {
        stats = DashStats(inRange)
        today = DayFigures(all)
        if let days = range.days {
            let end = periodStart
            let start = Calendar.current.date(byAdding: .day, value: -days, to: end) ?? end
            previous = DashStats(all.filter { $0.start >= start.timeIntervalSince1970 && $0.start < end.timeIntervalSince1970 })
        } else {
            previous = nil
        }
    }
}

// MARK: - the view

func decimal(_ value: Double, _ digits: Int = 1) -> String {
    String(format: "%.\(digits)f", value).replacingOccurrences(of: ".", with: ",")
}

/// "+12% sui 7 giorni prima": the change against the period before; nil with nothing to compare.
func changeText(_ now: Double, _ before: Double, _ label: String) -> String? {
    guard before > 0, now.isFinite, before.isFinite else { return nil }
    let ratio = now / before
    if ratio >= 2 { return "×\(decimal(ratio)) sui \(label)" }
    let pct = safeInt(((ratio - 1) * 100).rounded())
    return pct == 0 ? "come nei \(label)" : "\(pct > 0 ? "+" : "−")\(abs(pct))% sui \(label)"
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

extension Outcome {
    /// The outcome in plain words: what the dashboard writes, so a figure reads without a key.
    var name: String {
        switch self {
        case .exact: return "Stima centrata"
        case .faster: return "Più veloce"
        case .onTime: return "Nella forchetta"
        case .slower: return "Sforata"
        }
    }
    /// The sticker's words without the emoji ("This is fine"): only a small aside now.
    var meme: String { String(stamp.dropFirst(2)) }
    /// The order of the dashboard: from the bullseye to the overrun.
    static let dashOrder: [Outcome] = [.exact, .faster, .onTime, .slower]
}

private struct DashCardBareKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Set by a widget that draws its own frame and title around a whole card (the game's).
    var dashCardBare: Bool {
        get { self[DashCardBareKey.self] }
        set { self[DashCardBareKey.self] = newValue }
    }
}

struct DashCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @Environment(\.dashCardBare) private var bare

    var body: some View {
        if bare {
            VStack(alignment: .leading, spacing: 10) { content }
                .frame(maxWidth: .infinity, alignment: .topLeading)
        } else {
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
}

struct DashboardView: View {
    @ObservedObject var model: DashboardModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                DashboardContent(model: model, scroll: proxy).padding(20)
            }
        }
        .frame(minWidth: 860, minHeight: 600)
    }
}

/// The dashboard without its scroll view (the snapshot draws this).
struct DashboardContent: View {
    @ObservedObject var model: DashboardModel
    /// The window's scroll view: a widget brought back from "Aggiungi" is scrolled into view.
    var scroll: ScrollViewProxy?
    @StateObject private var grid = DashGridModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            header
            if model.loading && model.all.isEmpty {
                ProgressView().frame(maxWidth: .infinity, minHeight: 200)
            } else if model.stats.count == 0 {
                Text("Nessun task in questo periodo: Claude si è preso una vacanza. Prova un periodo più lungo.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 200)
            } else {
                DashboardGrid(model: model, grid: grid)
                if DashDebug.flags.contains("editors") {
                    HStack(alignment: .top, spacing: 14) {
                        FunStatsEditor().background(RoundedRectangle(cornerRadius: 12).fill(DashColor.plate))
                        ProjectLogosEditor(projects: Array(model.projectNames.prefix(6)))
                            .background(RoundedRectangle(cornerRadius: 12).fill(DashColor.plate))
                    }
                }
                if DashDebug.flags.contains("cards") {
                    // The game's cards whole, as they scroll inside their widgets.
                    CampoPlate(title: GameMood.current.cardTitle) { GemsCard(stats: GemStats(model.all)) }
                        .fixedSize(horizontal: false, vertical: true)
                    CampoPlate(title: "Minigolf") {
                        MinigolfCard(store: DashboardController.shared.store, played: model.all.filter { $0.estimate != nil }.count)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onChange(of: grid.added) { _, widget in
            guard let widget else { return }
            grid.added = nil
            DispatchQueue.main.async {
                withAnimation(.easeInOut(duration: 0.35)) { scroll?.scrollTo(widget, anchor: .center) }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Analytics dei task").font(.system(size: 24, weight: .bold))
                    Text("Yako").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                }
                Text(grid.editing ? "Trascina un widget su un altro per spostarlo. In alto a destra la dimensione, a sinistra lo nascondi."
                     : periodLine)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            if grid.editing {
                Menu {
                    ForEach(grid.hidden, id: \.widget) { entry in
                        Button(entry.widget.title) { grid.show(entry.widget) }
                    }
                } label: {
                    Label("Aggiungi", systemImage: "plus")
                }
                .fixedSize()
                .disabled(grid.hidden.isEmpty)
                .help(grid.hidden.isEmpty ? "Tutti i widget sono già nella dashboard" : "Rimetti un widget nascosto")
                Button("Ripristina") { grid.reset() }
                    .disabled(grid.isStandard)
                    .help("Torna alla disposizione iniziale")
                Button("Fine") { grid.editing = false }
                    .keyboardShortcut("e")
                    .buttonStyle(.borderedProminent)
                    .help("Fine delle modifiche (⌘E)")
                Button("") { grid.editing = false }
                    .keyboardShortcut(.cancelAction)
                    .frame(width: 0, height: 0)
                    .opacity(0)
                    .accessibilityHidden(true)
            } else {
                Picker("Periodo", selection: $model.range) {
                    ForEach(DashRange.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 240)
                Button { model.reload() } label: { Image(systemName: "arrow.clockwise") }
                    .help("Rileggi l'indice (⌘R)")
                    .keyboardShortcut("r")
                    .dwellClick { model.reload() }
                Button { SettingsController.shared.show() } label: { Image(systemName: "gearshape") }
                    .help("Impostazioni (⌘,)")
                    .dwellClick { SettingsController.shared.show() }
                Button("Modifica") { grid.editing = true }
                    .keyboardShortcut("e")
                    .help("Sposta, ridimensiona, nascondi e aggiungi i widget (⌘E)")
            }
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

    /// The period in full under the title: what every figure below counts.
    private var periodLine: String {
        let it = Locale(identifier: "it_IT")
        let from = model.periodStart.formatted(.dateTime.day().month(.wide).locale(it))
        switch model.range {
        case .week: return "Ultimi 7 giorni, dal \(from) a oggi"
        case .month: return "Ultimi 30 giorni, dal \(from) a oggi"
        case .all: return "Tutto lo storico, dal \(from) a oggi"
        }
    }
}

// MARK: - figures (1×1 and 2×1)

/// The hours of each day from the start of the period to today, zeros included: a sparkline.
private func dailySeries(_ days: [DashStats.Day], from start: Date) -> [Double] {
    let calendar = Calendar.current
    let today = calendar.startOfDay(for: Date())
    let count = max(1, (calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: today).day ?? 0) + 1)
    var out = Array(repeating: 0.0, count: min(count, 400))
    for day in days {
        let i = calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: day.date).day ?? -1
        if i >= 0 && i < out.count { out[i] = day.hours }
    }
    return out
}

private func barsWidth(_ size: WidgetSize) -> CGFloat { size.width > 1 ? 230 : 96 }

struct TodayWidget: View {
    @ObservedObject var model: DashboardModel
    let size: WidgetSize

    var body: some View {
        let t = model.today
        WidgetChrome(role: .figure, title: "Oggi") {
            FigureView(number: t.hours, format: { decimal($0) }, unit: "h",
                       caption: Text(t.count == 0 ? "ancora niente: Claude si sta stiracchiando. Ieri \(decimal(t.yesterdayHours)) h"
                                                  : "\(t.count) task, ieri \(decimal(t.yesterdayHours)) h")) {
                MiniBars(values: t.hourly).frame(maxWidth: barsWidth(size))
                    .help("Ore di lavoro per ora di inizio, da mezzanotte")
            }
        }
    }
}

struct HoursWidget: View {
    @ObservedObject var model: DashboardModel
    let size: WidgetSize

    var body: some View {
        let s = model.stats
        let change = model.range.before.flatMap { label in model.previous.flatMap { changeText(s.hours, $0.hours, label) } }
        WidgetChrome(role: .figure, title: "Ore di lavoro") {
            FigureView(number: s.hours, format: { decimal($0) }, unit: "h",
                       caption: Text([model.periodText, change].compactMap { $0 }.joined(separator: ", "))) {
                MiniBars(values: dailySeries(s.days, from: model.periodStart)).frame(maxWidth: barsWidth(size))
                    .help("Ore al giorno nel periodo")
            }
        }
    }
}

struct HitRateWidget: View {
    @ObservedObject var model: DashboardModel
    let size: WidgetSize

    var body: some View {
        let s = model.stats
        let pct = s.withEstimate == 0 ? nil : Double(s.inside) / Double(s.withEstimate) * 100
        let before = model.previous.flatMap { $0.withEstimate == 0 ? nil : Double($0.inside) / Double($0.withEstimate) * 100 }
        WidgetChrome(role: .figure, title: "Stime nella forchetta") {
            FigureView(number: pct ?? 0, format: { pct == nil ? "–" : "\(safeInt($0.rounded()))" }, unit: "%", caption: caption(pct, before)) {
                MiniBars(values: Outcome.dashOrder.map { Double(s.outcomes[$0] ?? 0) },
                         colors: Outcome.dashOrder.map { $0.palette[0] })
                    .frame(maxWidth: size.width > 1 ? 120 : 52)
                    .help(Outcome.dashOrder.map { "\($0.name): \(s.outcomes[$0] ?? 0)" }.joined(separator: "\n"))
            }
        }
    }

    /// "95 su 153 stime", and the change in points against the period before, green or orange.
    private func caption(_ pct: Double?, _ before: Double?) -> Text {
        let s = model.stats
        let base = Text("\(s.inside) su \(s.withEstimate) stime")
        guard let pct, let before, let label = model.range.before else { return base }
        let d = safeInt((pct - before).rounded())
        if d == 0 { return base + Text(", come nei \(label)") }
        return base + Text(", ") + Text("\(d > 0 ? "+" : "−")\(abs(d)) punti").foregroundStyle(d > 0 ? DashColor.good : DashColor.bad)
            + Text(" sui \(label)")
    }
}

struct TasksWidget: View {
    @ObservedObject var model: DashboardModel
    let size: WidgetSize

    var body: some View {
        let s = model.stats
        let change = model.range.before.flatMap { label in model.previous.flatMap { changeText(Double(s.count), Double($0.count), label) } }
        WidgetChrome(role: .figure, title: "Task") {
            FigureView(number: Double(s.count), format: { "\(safeInt($0.rounded()))" },
                       caption: Text(["mediana \(decimal(s.medianMinutes)) min l'uno", change].compactMap { $0 }.joined(separator: ", ")))
        }
    }
}

struct StreakWidget: View {
    let stats: DashStats
    let size: WidgetSize

    var body: some View {
        WidgetChrome(role: .figure, title: "Serie migliore") {
            FigureView(number: Double(stats.bestStreak), format: { "\(safeInt($0.rounded()))" }, unit: "di fila",
                       caption: Text("stime nella forchetta una dopo l'altra, ora \(stats.currentStreak)")) {
                // The latest outcomes, newest on the right: filled when inside the range.
                HStack(spacing: 3) {
                    ForEach(Array(stats.recent.prefix(size.width > 1 ? 20 : 8).reversed().enumerated()), id: \.offset) { _, o in
                        let inside = o == .exact || o == .onTime
                        Circle()
                            .fill(inside ? o.palette[0] : Color.clear)
                            .overlay(Circle().strokeBorder(o.palette[0], lineWidth: inside ? 0 : 1.5))
                            .frame(width: 8, height: 8)
                    }
                }
                .accessibilityHidden(true)
            }
        }
    }
}

// MARK: - now

/// The tasks running or waiting for you, with the panel's own rows and bars.
struct NowWidget: View {
    @ObservedObject var store: TaskStore
    let size: WidgetSize

    var body: some View {
        let open = store.visible.filter { $0.state == .running || $0.state == .waiting || $0.state == .background }
        let waiting = open.filter { $0.state == .waiting }.count
        let running = open.count - waiting
        let summary = open.isEmpty ? lastDone
            : [running > 0 ? "\(running) in corso" : nil, waiting > 0 ? "\(waiting) ti \(waiting == 1 ? "aspetta" : "aspettano")" : nil]
                .compactMap { $0 }.joined(separator: ", ")
        if size == .s1x1 {
            WidgetChrome(role: .figure, title: "Adesso") {
                FigureView(value: "\(open.count)", unit: "in corso",
                           caption: waiting > 0 ? Text("\(waiting) ti \(waiting == 1 ? "aspetta" : "aspettano")").foregroundStyle(Color.orange)
                                                : Text(open.isEmpty ? lastDone : "nessuno ti aspetta"))
            }
        } else {
            WidgetChrome(role: .plate, title: "Adesso", subtitle: summary) {
                let done = store.visible.filter { $0.state == .done }
                if open.isEmpty && (done.isEmpty || size.height == 1) {
                    Text("Claude è in pausa caffè. Appena riparte, il task compare qui con la sua barra.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                } else if open.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(done.prefix(2 * (size.height - 1) * (size.width >= 3 ? 2 : 1))) {
                            TaskRow(item: $0, now: store.now, hidePrompts: store.hidePrompts)
                        }
                    }
                } else if size.height == 1 {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(open.prefix(1)) { CompactRow(item: $0, now: store.now, hidePrompts: store.hidePrompts) }
                    }
                } else {
                    let perColumn = 2 * (size.height - 1)
                    let columns = size.width >= 3 ? 2 : 1
                    let shown = Array(open.prefix(perColumn * columns))
                    VStack(alignment: .leading, spacing: 10) {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 24, alignment: .top), count: columns),
                                  alignment: .leading, spacing: 14) {
                            ForEach(shown) { TaskRow(item: $0, now: store.now, hidePrompts: store.hidePrompts) }
                        }
                        if open.count > shown.count {
                            Text("Altri \(open.count - shown.count) nel pannello").font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private var lastDone: String {
        guard let last = store.visible.first(where: { $0.state == .done }) else { return "nessun task in corso" }
        let end = Date(timeIntervalSince1970: last.data.endTs ?? last.data.startTs)
        return "nessun task in corso, l'ultimo è finito alle " + end.formatted(date: .omitted, time: .shortened)
    }
}

// MARK: - hours

struct DaysWidget: View {
    @ObservedObject var model: DashboardModel
    let size: WidgetSize

    @Environment(\.dashIntro) private var intro

    var body: some View {
        let s = model.stats
        let worked = s.days.filter { $0.hours > 0 }
        let top = max(1, (s.days.map(\.hours).max() ?? 0) * 1.05)
        let average = worked.isEmpty ? 0 : s.hours / Double(worked.count)
        let start = model.periodStart
        let end = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date())) ?? Date()
        let span = max(1, Int(end.timeIntervalSince(start) / 86400))
        let short = size.height == 1
        WidgetChrome(role: .plate, title: "Ore al giorno",
                     subtitle: "\(model.periodText), media \(decimal(average)) h nei giorni di lavoro") {
            Chart {
                ForEach(s.days) { day in
                    BarMark(x: .value("Giorno", day.date, unit: .day), y: .value("Ore", day.hours * intro))
                        .foregroundStyle(DashColor.data)
                        .cornerRadius(2)
                }
                if average > 0 {
                    RuleMark(y: .value("Media", average))
                        .foregroundStyle(Color.primary.opacity(0.45))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
            }
            .chartXScale(domain: start...end)
            .chartYScale(domain: 0...top)
            .chartXAxis {
                AxisMarks(values: labelDays(start: start, span: span, every: max(1, span / (size.width >= 3 ? 10 : 5)))) { _ in
                    AxisValueLabel(format: .dateTime.day().month(.defaultDigits))
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine()
                    AxisValueLabel { if let h = value.as(Double.self) { Text("\(safeInt(h)) h") } }
                }
            }
            .chartXAxis(short && size.width < 4 ? .hidden : .automatic)
            .chartYAxis(short ? .hidden : .automatic)
        }
    }
}

/// Every `every` days from the start; when they skip days, none in the last stretch, where the
/// label would be cut at the edge.
private func labelDays(start: Date, span: Int, every: Int) -> [Date] {
    stride(from: 0, to: max(1, span - (every > 1 ? max(1, every / 2) : 0)), by: every).compactMap {
        Calendar.current.date(byAdding: .day, value: $0, to: start)
    }
}

/// Hours by project or by model: who takes the time.
struct HoursListWidget: View {
    let projects: Bool
    @ObservedObject var model: DashboardModel
    let size: WidgetSize

    var body: some View {
        let rows = projects ? model.stats.projects : model.stats.models
        let total = max(model.stats.hours, 0.000_1)
        if size == .s1x1 {
            let top = rows.first
            WidgetChrome(role: .figure, title: projects ? "Progetto principale" : "Modello principale") {
                FigureView(value: top?.name ?? "–",
                           caption: Text(top.map { "\(decimal($0.hours)) h, il \(safeInt(($0.hours / total * 100).rounded()))% del tempo" } ?? model.periodText),
                           isName: true) {
                    if let name = top?.name {
                        if projects { ProjectMark(project: name, size: 30) } else { ModelGlyph(model: name, size: 22) }
                    }
                }
            }
        } else {
            WidgetChrome(role: .plate, title: projects ? "Progetti" : "Modelli",
                         subtitle: projects ? "dove vanno le ore di Claude, \(model.periodText)" : "chi ha lavorato di più, \(model.periodText)") {
                HoursBars(rows: Array(rows.prefix(size.height == 1 ? 2 : 5)), total: total, inline: size.height == 1,
                          marks: projects ? .project : .model)
            }
        }
    }
}

/// Which mark goes before a name: a project's, a model's, or none.
enum MarkKind { case none, project, model }

/// The mark of a name, small, before it in a row.
@ViewBuilder
func markView(_ kind: MarkKind, _ name: String, size: CGFloat = 15) -> some View {
    switch kind {
    case .project: ProjectMark(project: name, size: size)
    case .model: ModelGlyph(model: name, size: size * 0.8).frame(width: size, height: size)
    case .none: EmptyView()
    }
}

struct HoursBars: View {
    let rows: [(name: String, hours: Double)]
    var total: Double = 0
    /// One line a row, the bar between the name and the hours (the short widgets).
    var inline = false
    var marks = MarkKind.none
    @Environment(\.dashIntro) private var intro

    var body: some View {
        let top = max(rows.map(\.hours).max() ?? 1, 0.01)
        VStack(alignment: .leading, spacing: inline ? 6 : 9) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                if inline {
                    HStack(spacing: 8) {
                        HStack(spacing: 6) {
                            markView(marks, row.name)
                            Text(row.name).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                        }
                        .frame(width: 140, alignment: .leading)
                        bar(row.hours / top)
                        figures(row.hours)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .center, spacing: 6) {
                            markView(marks, row.name)
                            Text(row.name).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 6)
                            figures(row.hours)
                        }
                        bar(row.hours / top)
                    }
                }
            }
        }
    }

    private func bar(_ share: Double) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(DashColor.track)
                Capsule().fill(DashColor.data).frame(width: max(4, geo.size.width * share * intro))
            }
        }
        .frame(height: 5)
    }

    private func figures(_ hours: Double) -> some View {
        HStack(spacing: 6) {
            Text("\(decimal(hours)) h").font(.timer(11.5, .medium))
            if total > 0 {
                Text("\(safeInt((hours / total * 100).rounded()))%").font(.timer(11, .regular)).foregroundStyle(.secondary)
                    .frame(width: 30, alignment: .trailing)
            }
        }
        .fixedSize()
    }
}

// MARK: - estimates

/// The outcomes of the estimates as one bar, each outcome as wide as its share: the panel's bar,
/// at the size of the page. The one loud thing in the dashboard.
struct OutcomesWidget: View {
    let stats: DashStats
    let size: WidgetSize

    var body: some View {
        let wide = size.width >= 4
        let n = stats.withEstimate
        WidgetChrome(role: .hero, title: "Gli esiti delle stime",
                     subtitle: n == 0 ? "nessuna stima nel periodo" : "\(n) task con la stima di Claude") {
            VStack(alignment: .leading, spacing: 9) {
                OutcomeBar(stats: stats, height: wide ? 34 : 26)
                if wide {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(Outcome.dashOrder, id: \.self) { legend($0, rule: true).frame(maxWidth: .infinity, alignment: .leading) }
                    }
                } else {
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 3) {
                        GridRow { legend(.exact, rule: false); legend(.faster, rule: false) }
                        GridRow { legend(.onTime, rule: false); legend(.slower, rule: false) }
                    }
                }
            }
        }
    }

    private func legend(_ o: Outcome, rule: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(o.palette[0]).frame(width: 9, height: 9).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
            VStack(alignment: .leading, spacing: 1) {
                Text(o.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                if rule { Text(o.meme).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1) }
            }
        }
    }
}

struct OutcomeBar: View {
    let stats: DashStats
    var height: CGFloat = 34
    @Environment(\.dashIntro) private var intro

    var body: some View {
        GeometryReader { geo in
            let shown = Outcome.dashOrder.filter { (stats.outcomes[$0] ?? 0) > 0 }
            let total = Double(max(1, stats.withEstimate))
            let room = geo.size.width - CGFloat(max(0, shown.count - 1)) * 2
            HStack(spacing: 2) {
                ForEach(shown, id: \.self) { o in
                    let n = stats.outcomes[o] ?? 0
                    let w = room * CGFloat(Double(n) / total * intro)
                    ZStack(alignment: .leading) {
                        Rectangle().fill(o.palette[0])
                        if w > 30 {
                            HStack(alignment: .firstTextBaseline, spacing: 5) {
                                Text("\(n)").font(.timer(height > 28 ? 16 : 12.5, .bold))
                                if w > 70 { Text("\(safeInt((Double(n) / total * 100).rounded()))%").font(.timer(11, .medium)).opacity(0.75) }
                            }
                            .foregroundStyle(Color.black.opacity(0.8))
                            .padding(.leading, 9)
                        }
                    }
                    .frame(width: max(2, w))
                    .help("\(o.name): \(n)")
                }
            }
            .frame(width: geo.size.width, alignment: .leading)
            .background(DashColor.track)
            .clipShape(RoundedRectangle(cornerRadius: height > 28 ? 8 : 6, style: .continuous))
        }
        .frame(height: height)
    }
}

/// Where the estimates miss: by kind of work, by model, by project, as small tables.
struct MissesWidget: View {
    let stats: DashStats
    let period: String
    let size: WidgetSize

    var body: some View {
        let rows = size.height >= 3 ? 9 : 5
        let all = stats.overall
        WidgetChrome(role: .plate, title: "Dove sbagliano le stime",
                     subtitle: "\(period), in tutto \(safeInt((all.share * 100).rounded()))% nella forchetta e reale/stima ×\(decimal(all.ratio)): in arancione chi fa peggio") {
            if size.width >= 3 {
                HStack(alignment: .top, spacing: 26) {
                    AccuracyTable(title: "Per tipo di lavoro", rows: Array(stats.byKind.prefix(rows)), overall: all)
                        .help("Il tipo scritto da Claude nel ⏱: quanti strumenti pensa di usare")
                    AccuracyTable(title: "Per modello", rows: Array(stats.accuracyByModel.prefix(rows)), overall: all, marks: .model)
                    if size.width >= 4 {
                        AccuracyTable(title: "Per progetto", rows: Array(stats.accuracyByProject.prefix(rows)), overall: all, marks: .project)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    AccuracyTable(title: "Per tipo di lavoro", rows: Array(stats.byKind.prefix(4)), overall: all)
                    if let worst = worst {
                        Text(worst).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            }
        }
    }

    /// For the narrow form: the model and the project that miss the most.
    private var worst: String? {
        let floor = stats.overall.share - 0.1
        let pick = { (rows: [DashStats.Accuracy]) in rows.filter { $0.count >= 5 && $0.share < floor }.min { $0.share < $1.share } }
        let parts = [pick(stats.accuracyByModel).map { "\($0.name) \(safeInt(($0.share * 100).rounded()))%" },
                     pick(stats.accuracyByProject).map { "\($0.name) \(safeInt(($0.share * 100).rounded()))%" }].compactMap { $0 }
        return parts.isEmpty ? nil : "Più spesso fuori: " + parts.joined(separator: ", ")
    }
}

struct AccuracyTable: View {
    let title: String
    let rows: [DashStats.Accuracy]
    /// All the estimates: a group 10 points under it, or 1,5 times its real/estimate, is in orange.
    var overall: DashStats.Accuracy?
    var marks = MarkKind.none
    @Environment(\.dashIntro) private var intro

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("stime").frame(width: 28, alignment: .trailing)
                Text("in forchetta").frame(width: 70, alignment: .trailing)
                Text("reale/stima").frame(width: 56, alignment: .trailing)
            }
            .font(.system(size: 10.5))
            .foregroundStyle(.tertiary)
            .lineLimit(1)
            Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 0.5)
            if rows.isEmpty {
                Text("Ancora poche stime.").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            ForEach(rows) { line($0) }
        }
    }

    private func line(_ r: DashStats.Accuracy) -> some View {
        let pct = safeInt((r.share * 100).rounded())
        let worse = r.share < (overall?.share ?? 0.5) - 0.1
        let slower = r.ratio >= max(1.5, (overall?.ratio ?? 1) * 1.5)
        return HStack(alignment: .center, spacing: 8) {
            HStack(spacing: 5) {
                markView(marks, r.name, size: 12)
                Text(r.name).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(r.name)
            Text("\(r.count)").font(.timer(11, .regular)).foregroundStyle(.secondary).frame(width: 28, alignment: .trailing)
            HStack(spacing: 6) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(DashColor.track)
                        Capsule().fill(DashColor.good.opacity(0.85)).frame(width: max(3, geo.size.width * r.share * intro))
                    }
                }
                .frame(width: 28, height: 5)
                Text("\(pct)%").font(.timer(12, .semibold))
                    .foregroundStyle(worse ? DashColor.bad : Color.primary)
                    .frame(width: 36, alignment: .trailing)
            }
            .frame(width: 70, alignment: .trailing)
            Text("×\(decimal(r.ratio))").font(.timer(12, .medium))
                .foregroundStyle(slower ? DashColor.bad : Color.primary)
                .frame(width: 56, alignment: .trailing)
                .help(r.ratio >= 1 ? "di solito dura \(decimal(r.ratio)) volte la stima" : "di solito finisce prima della stima")
        }
    }
}

struct ScatterWidget: View {
    let stats: DashStats
    let size: WidgetSize
    @Environment(\.dashIntro) private var intro

    var body: some View {
        WidgetChrome(role: .plate, title: "Stima e tempo reale",
                     subtitle: "un punto per task: in orizzontale la stima, in verticale il tempo reale") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    ForEach(Outcome.dashOrder, id: \.self) { o in
                        HStack(spacing: 4) {
                            Circle().fill(o.palette[0]).frame(width: 7, height: 7)
                            Text(o.name).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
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
                            .foregroundStyle(p.outcome.palette[0].opacity(intro))
                            .symbol(p.outcome.symbol)
                            .symbolSize(30)
                    }
                }
                .chartXScale(domain: lo...hi, type: .log)
                .chartYScale(domain: lo...hi, type: .log)
                .chartXAxis { logAxis }
                .chartYAxis { logAxis }
                .padding(.top, 10)
            }
        }
    }

    private var logAxis: some AxisContent {
        AxisMarks(values: [10.0, 60, 300, 1800, 3600 * 3]) { value in
            AxisGridLine()
            AxisValueLabel { if let v = value.as(Double.self) { Text(axisTime(v)) } }
        }
    }
}

// MARK: - when

struct HeatWidget: View {
    let stats: DashStats
    let size: WidgetSize
    @Environment(\.dashIntro) private var intro
    private let days = ["lun", "mar", "mer", "gio", "ven", "sab", "dom"]

    var body: some View {
        let top = max(1, stats.heat.flatMap { $0 }.max() ?? 1)
        if size == .s1x1 {
            let peak = (0..<7).flatMap { d in (0..<24).map { (d, $0) } }.max { stats.heat[$0.0][$0.1] < stats.heat[$1.0][$1.1] }
            let longDays = ["lunedì", "martedì", "mercoledì", "giovedì", "venerdì", "sabato", "domenica"]
            WidgetChrome(role: .figure, title: "Ora di punta") {
                FigureView(value: peak.map { "\($0.1):00" } ?? "–",
                           caption: Text(peak.map { "il \(longDays[$0.0]), \(top) task avviati in quell'ora" } ?? "nessun task"))
            }
        } else {
            WidgetChrome(role: .plate, title: "Quando lavori", subtitle: "task avviati per giorno della settimana e ora") {
                VStack(spacing: 3) {
                    HStack(spacing: 3) {
                        Text("").frame(width: 28)
                        ForEach(0..<24, id: \.self) { h in
                            Text(h % (size.width >= 3 ? 3 : 6) == 0 ? "\(h)" : "").font(.system(size: 9.5)).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    ForEach(0..<7, id: \.self) { d in
                        HStack(spacing: size.width >= 3 ? 3 : 2) {
                            Text(days[d]).font(.system(size: 10.5)).foregroundStyle(.secondary).frame(width: 28, alignment: .leading)
                            ForEach(0..<24, id: \.self) { h in
                                let n = stats.heat[d][h]
                                RoundedRectangle(cornerRadius: 2.5)
                                    .fill(n == 0 ? Color.primary.opacity(0.05) : DashColor.data.opacity((0.2 + 0.8 * Double(n) / Double(top)) * intro))
                                    .frame(maxWidth: .infinity, maxHeight: 22)
                                    .help("\(days[d]) ore \(h): \(n) task")
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - history

struct HistoryWidget: View {
    @ObservedObject var model: DashboardModel
    let size: WidgetSize

    var body: some View {
        let rows = model.history
        let wide = size.width >= 3
        WidgetChrome(role: .plate, title: "Storico", subtitle: "\(model.stats.count) task, \(model.periodText)") {
            TextField("Cerca nei prompt o nei progetti", text: $model.query)
                .textFieldStyle(.roundedBorder)
                .frame(width: wide ? 260 : 170)
        } content: {
            if rows.isEmpty {
                Text("Nessun prompt contiene questo testo. Magari l'avevi scritto con un refuso?").font(.system(size: 12)).foregroundStyle(.secondary)
            } else if DashDebug.snapshot {
                list(Array(rows.prefix(max(1, (size.height * 126 - 104) / 43))), wide: wide)
            } else {
                ScrollView {
                    list(rows, wide: wide).padding(.trailing, 8)
                    if rows.count == model.historyLimit {
                        Text("Mostrati i \(model.historyLimit) più recenti: cerca per trovarne altri.")
                            .font(.system(size: 11)).foregroundStyle(.secondary).padding(.top, 6)
                    }
                }
            }
        }
    }

    private func list(_ rows: [PastTask], wide: Bool) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { task in
                HistoryRow(task: task, link: task.session.flatMap(model.chatLink), wide: wide)
                Rectangle().fill(Color.primary.opacity(0.07)).frame(height: 0.5)
            }
        }
    }
}

struct HistoryRow: View {
    let task: PastTask
    let link: URL?
    var wide = true

    var body: some View {
        HStack(spacing: 10) {
            Text(Date(timeIntervalSince1970: task.start).formatted(.dateTime.day().month(.twoDigits).hour().minute()))
                .font(.timer(11, .regular)).foregroundStyle(.secondary).frame(width: 84, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(task.prompt.isEmpty ? "…" : task.prompt).font(.system(size: 12)).lineLimit(1).truncationMode(.tail)
                    .help(task.prompt)
                HStack(spacing: 4) {
                    ProjectMark(project: task.project, size: 11)
                    Text(task.project)
                    ModelGlyph(model: task.model, size: 9).padding(.leading, 6)
                    Text(task.model)
                }
                .font(.system(size: 10.5)).foregroundStyle(.tertiary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(task.estimate.map { "\(clock(task.real)) su \(approxEstimate($0))" } ?? clock(task.real))
                .font(.timer(11, .medium)).foregroundStyle(.secondary).fixedSize()
            HStack(spacing: 6) {
                if let o = task.outcome {
                    RoundedRectangle(cornerRadius: 2).fill(o.palette[0]).frame(width: 8, height: 8)
                    if wide { Text(o.name).font(.system(size: 11, weight: .medium)).lineLimit(1) }
                }
            }
            .frame(width: wide ? 138 : 10, alignment: .leading)
            .help(task.outcome?.name ?? "senza stima")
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
                    .help("Su «Leggi l'analisi», «Apri la dashboard», le cartelle e «Altri»: si apre appena ci passi sopra, senza cliccare.")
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
            Section("Gioco") {
                GameMoodPicker()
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

/// The mini golf as the lawn of the club, in the map's style: its figures each with its why, the
/// three courses opened by the holes played, the best games as a golf score card and the
/// achievements as wooden plaques. Before it is unlocked, a hint and the plaques still to win.
struct MinigolfCard: View {
    let store: TaskStore?
    /// The holes played in the estimates game: they open the ice and the billiards.
    let played: Int
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let s = CampoStyle(scheme)
        let sample = ProcessInfo.processInfo.environment["TASKETA_DEBUG_GOLF"] != nil
        let stats = sample ? GolfStats.sample() : GolfStats.load()
        let unlocked = sample || (store?.golfUnlocked ?? false)
        let clicks = store?.dotClicks ?? 0
        // "scorrimento": the slide along "in corso" of v2.3, the shortcut before the keys.
        let bySlide = ["tasti", "scorrimento"].contains(UserDefaults.standard.string(forKey: "golfUnlockedBy") ?? "")
        VStack(alignment: .leading, spacing: 16) {
            if !unlocked && stats.games.isEmpty {
                HStack(spacing: 14) {
                    CampoLock(size: 24)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Nel pallino verde di «in corso» si nasconde qualcosa.").font(CampoFont.display(16)).foregroundStyle(s.ink)
                        Text("Clic finora: \(clicks) di 101. A 101 si apre il minigolf.").font(CampoFont.text(11.5)).foregroundStyle(s.muted)
                        CampoBar(share: Double(clicks) / 101).frame(maxWidth: 280)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .campoPaper(s)
            } else {
                let streakDays = stats.challengeStreak == 0 ? "cambia ogni giorno"
                    : "vinta \(stats.challengeStreak == 1 ? "1 giorno" : "\(stats.challengeStreak) giorni") di fila"
                HStack(alignment: .top, spacing: 10) {
                    CampoFigure(label: "Partite", value: grouped(stats.games.count),
                                why: "\(grouped(stats.shots)) tiri: una partita parte dal primo tiro")
                    CampoFigure(label: "Buche", value: grouped(stats.holes),
                                why: stats.games.isEmpty ? "nessuna partita ancora"
                                    : "\(safeInt(Double(stats.holes) / Double(stats.games.count) * 100))% delle partite finiscono in buca")
                    CampoFigure(label: "Serie", value: "\(stats.streak) di fila",
                                why: "buche di fila senza lasciare la pallina; la migliore \(stats.bestStreak)")
                    CampoFigure(label: "Punti", value: grouped(stats.points),
                                why: "100 a buca, +50 a sponda, ×2 al primo tiro; la partita migliore \(grouped(stats.bestPoints))")
                    CampoFigure(label: "Sfida di oggi", value: stats.challengeDoneToday ? "vinta" : "da fare",
                                why: "oggi: \(GolfChallenge.of().text); \(streakDays)",
                                accent: stats.challengeDoneToday ? s.done : nil)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 7) {
                Text("I CAMPI").campoEyebrow(s)
                HStack(alignment: .top, spacing: 10) {
                    ForEach(CampoMinigolf.allCases, id: \.self) { CampoCourseTile(course: $0, played: played) }
                }
                .fixedSize(horizontal: false, vertical: true)
                Text("Buche fatte: ogni task con la stima di Claude, anche un bogey. Le conta il gioco delle stime, non il minigolf.")
                    .font(CampoFont.text(11)).foregroundStyle(s.muted)
            }
            if unlocked || !stats.games.isEmpty {
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("LE MIGLIORI PARTITE").campoEyebrow(s)
                        scoreCard(stats.bestGames, s)
                        Text("Cerchio: sotto il par, due per l'ace. Quadrato: sopra il par. Punti: 100 a buca, +50 a sponda, ×2 al primo tiro, +25 per ogni buca di fila prima.")
                            .font(CampoFont.text(11)).foregroundStyle(s.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 7) {
                        Text("BUCHE PER PAR").campoEyebrow(s)
                        parBars(stats.parCounts, s)
                        Text("Il par è 3 tiri: ace 1, birdie 2, par 3, bogey 4, doppio bogey 5 o più.")
                            .font(CampoFont.text(11)).foregroundStyle(s.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(width: 250)
                }
                HStack(alignment: .top, spacing: 10) {
                    CampoFigure(label: "Tiri per buca", value: stats.shotsPerHole.map { decimal($0) } ?? "–",
                                why: "il par è 3: sotto il 3 batti il par")
                    CampoFigure(label: "Quasi buche", value: grouped(stats.nearMisses), why: "palline passate a un soffio dalla buca")
                    CampoFigure(label: "Buca più veloce", value: stats.fastestHole.map { clock($0) } ?? "–",
                                why: "dal primo tiro alla pallina in buca")
                    CampoFigure(label: "Record sponde", value: "\(stats.bestCushions)",
                                why: "sponde nel tiro che entra; \(grouped(stats.totalCushions)) in tutto")
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 7) {
                Text("TRAGUARDI").campoEyebrow(s)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 10)], spacing: 10) {
                    ForEach(stats.achievements(dotClicks: clicks, unlocked: unlocked, unlockedBySlide: bySlide)) { a in
                        CampoPlaque(title: a.title, how: a.how, earned: a.earned)
                    }
                }
            }
        }
    }

    /// The five best games as a golf score card.
    private func scoreCard(_ games: [GolfRecord], _ s: CampoStyle) -> some View {
        CampoScoreCard {
            HStack(spacing: 0) {
                Text("#").frame(width: 36)
                Text("GIORNO").frame(width: 56, alignment: .leading)
                Text("TIRI").frame(width: 44)
                Text("SPONDE").frame(width: 58)
                Text("RISULTATO").frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 6)
                Text("PUNTI").frame(width: 70, alignment: .trailing).padding(.trailing, 12)
            }
        } rows: {
            if games.isEmpty {
                Text("Ancora nessuna buca: la prima partita finita arriva qui.")
                    .font(CampoFont.text(12)).foregroundStyle(s.muted)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }
            ForEach(Array(games.enumerated()), id: \.offset) { i, game in
                HStack(spacing: 0) {
                    CampoBadge(number: i + 1, color: i == 0 ? s.flag : s.done).frame(width: 36)
                    Text(Date(timeIntervalSince1970: game.end).formatted(.dateTime.day().month(.twoDigits).locale(Locale(identifier: "it_IT"))))
                        .font(CampoFont.text(12)).foregroundStyle(s.muted).frame(width: 56, alignment: .leading)
                    CampoShots(shots: game.shots).frame(width: 44)
                    Text("\(game.cushions)").font(CampoFont.display(14)).foregroundStyle(s.ink).frame(width: 58)
                    Text(GolfPar.label(shots: game.shots)).font(CampoFont.text(12.5, .semibold)).foregroundStyle(s.ink)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 6)
                    Text(grouped(game.points)).font(CampoFont.display(15)).foregroundStyle(s.ink)
                        .frame(width: 70, alignment: .trailing).padding(.trailing, 12)
                }
                .frame(height: 32)
                .overlay(alignment: .top) { if i > 0 { Rectangle().fill(s.line).frame(height: 1) } }
            }
        }
    }

    /// The holes by score against par 3, as five columns.
    private func parBars(_ counts: [(label: String, count: Int)], _ s: CampoStyle) -> some View {
        let top = max(1, counts.map(\.count).max() ?? 1)
        return HStack(alignment: .bottom, spacing: 8) {
            ForEach(counts, id: \.label) { row in
                VStack(spacing: 4) {
                    Text("\(row.count)").font(CampoFont.display(14)).foregroundStyle(s.ink)
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(row.count > 0 ? s.lane : s.ink.opacity(0.1))
                        .frame(height: row.count > 0 ? max(4, 84 * Double(row.count) / Double(top)) : 2)
                    Text(row.label).font(CampoFont.text(10.5)).foregroundStyle(s.muted)
                        .multilineTextAlignment(.center).lineLimit(2).frame(height: 26, alignment: .top)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(10)
        .frame(height: 150, alignment: .bottom)
        .campoPaper(s, radius: 8)
    }

    private func grouped(_ n: Int) -> String { CampoData.grouped(n) }
}

/// The mini golf as a widget: a short summary, or the whole card (scrolling inside).
struct MinigolfWidget: View {
    let store: TaskStore?
    let played: Int
    let size: WidgetSize

    var body: some View {
        let sample = ProcessInfo.processInfo.environment["TASKETA_DEBUG_GOLF"] != nil
        let stats = sample ? GolfStats.sample() : GolfStats.load()
        let locked = !(sample || (store?.golfUnlocked ?? false)) && stats.games.isEmpty
        let clicks = store?.dotClicks ?? 0
        if size.height >= 2 {
            CampoPlate(title: "Minigolf", subtitle: locked ? "Il prato del circolo, da sbloccare" : "Il prato del circolo, par 3") {
                if DashDebug.snapshot {
                    MinigolfCard(store: store, played: played)
                } else {
                    ScrollView { MinigolfCard(store: store, played: played).padding(.trailing, 8) }
                }
            }
        } else {
            CampoPlate(title: "Minigolf",
                       subtitle: locked ? "da sbloccare: clic finora \(clicks) di 101"
                           : "\(stats.games.count) partite, \(stats.holes) buche, \(CampoData.grouped(stats.points)) punti",
                       compact: true) {
                MinigolfLine(text: locked ? "Nel pallino verde di «in corso» si nasconde qualcosa."
                             : "Serie \(stats.streak) di fila, migliore \(stats.bestStreak). Sfida di oggi: \(stats.challengeDoneToday ? "vinta" : GolfChallenge.of().text).")
            }
        }
    }
}

/// The line of a small game widget, in the map's face.
struct MinigolfLine: View {
    let text: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(text).font(CampoFont.text(12)).foregroundStyle(CampoStyle(scheme).muted).lineLimit(2)
    }
}
