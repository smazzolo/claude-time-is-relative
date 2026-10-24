import Charts
import SwiftUI

// The estimates as a round of golf: every finished task with an estimate is a hole and Claude's
// estimate is its par. A hole in one (estimate hit) wins a diamond, a birdie (faster than the
// likely range) a sapphire, a par (inside it) an emerald, a bogey (past it) only a pebble. Points,
// levels, the streak, rounds of 18 holes and a challenge of the day on top, for the dashboard and
// the iPhone widget. Worked out from task-eta's index, nothing is saved.

enum Gem: String, CaseIterable, Codable {
    case diamond, sapphire, emerald, pebble

    init(_ outcome: Outcome) {
        switch outcome {
        case .exact: self = .diamond
        case .faster: self = .sapphire
        case .onTime: self = .emerald
        case .slower: self = .pebble
        }
    }

    /// The golf name of the hole.
    var hole: String {
        switch self {
        case .diamond: return "Hole in one"
        case .sapphire: return "Birdie"
        case .emerald: return "Par"
        case .pebble: return "Bogey"
        }
    }

    var name: String {
        switch self {
        case .diamond: return "Diamante"
        case .sapphire: return "Zaffiro"
        case .emerald: return "Smeraldo"
        case .pebble: return "Sasso"
        }
    }

    /// What earns it, in words.
    var rule: String {
        switch self {
        case .diamond: return "stima centrata"
        case .sapphire: return "più veloce della forchetta"
        case .emerald: return "dentro la forchetta"
        case .pebble: return "oltre la forchetta"
        }
    }

    /// Like the mini golf: a hole in one is worth double.
    var points: Int {
        switch self {
        case .diamond: return 300
        case .sapphire: return 150
        case .emerald: return 100
        case .pebble: return 0
        }
    }

    var isGem: Bool { self != .pebble }

    /// Light, mid and deep tone of the cut, the same on the Mac and on the iPhone.
    var tones: [Color] {
        switch self {
        case .diamond: return [Color(red: 0.89, green: 0.97, blue: 1.00), Color(red: 0.56, green: 0.85, blue: 0.96), Color(red: 0.31, green: 0.70, blue: 0.88)]
        case .sapphire: return [Color(red: 0.54, green: 0.71, blue: 1.00), Color(red: 0.30, green: 0.49, blue: 1.00), Color(red: 0.18, green: 0.33, blue: 0.83)]
        case .emerald: return [Color(red: 0.37, green: 0.88, blue: 0.77), Color(red: 0.18, green: 0.75, blue: 0.44), Color(red: 0.11, green: 0.56, blue: 0.32)]
        case .pebble: return [Color(white: 0.86), Color(white: 0.76), Color(white: 0.64)]
        }
    }
}

/// One hole: a finished task with an estimate.
struct GemHole: Equatable {
    var start: Double
    var end: Double
    var gem: Gem
    var points: Int
    /// Gems in a row before this one: each is worth 25 points more, as in the mini golf (up to 10).
    var streakBefore: Int
}

/// The levels, by points: a golfer's way up.
enum GemLevel {
    static let steps: [(name: String, points: Int)] = [
        ("Principiante", 0), ("Caddie", 4_000), ("Dilettante", 10_000), ("Handicap 18", 20_000),
        ("Handicap 9", 40_000), ("Scratch", 75_000), ("Pro", 125_000), ("Campione", 200_000),
        ("Leggenda del green", 300_000),
    ]

    /// The level reached, its floor and the next one (nil at the top).
    static func of(_ points: Int) -> (name: String, floor: Int, next: (name: String, points: Int)?) {
        let i = steps.lastIndex { $0.points <= points } ?? 0
        return (steps[i].name, steps[i].points, i + 1 < steps.count ? steps[i + 1] : nil)
    }
}

/// The challenge of the day: one of these, the same all day.
enum GemChallenge: Int, CaseIterable {
    case twoDiamonds, threeInARow, birdie, cleanFive, fiveHundred

    var text: String {
        switch self {
        case .twoDiamonds: return "centra 2 stime"
        case .threeInARow: return "3 gemme di fila"
        case .birdie: return "un birdie"
        case .cleanFive: return "5 buche senza bogey"
        case .fiveHundred: return "500 punti"
        }
    }

    var goal: Int {
        switch self {
        case .twoDiamonds: return 2
        case .threeInARow: return 3
        case .birdie: return 1
        case .cleanFive: return 5
        case .fiveHundred: return 500
        }
    }

    static func of(_ date: Date = Date()) -> GemChallenge {
        let day = Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0
        return allCases[(day + 2) % allCases.count] // not in step with the mini golf's challenge
    }

    /// How far today's holes (oldest first) go towards it.
    func progress(_ today: [GemHole]) -> Int {
        switch self {
        case .twoDiamonds: return today.filter { $0.gem == .diamond }.count
        case .threeInARow:
            var best = 0, run = 0
            for h in today { run = h.gem.isGem ? run + 1 : 0; best = max(best, run) }
            return best
        case .birdie: return today.filter { $0.gem == .sapphire }.count
        case .cleanFive: return today.reversed().prefix { $0.gem.isGem }.count
        case .fiveHundred: return today.reduce(0) { $0 + $1.points }
        }
    }
}

struct GemStats {
    static let roundHoles = 18
    static let maxStreakBonus = 10

    var holes: [GemHole] = []   // oldest first
    var today: [GemHole] = []
    var now = Date()
    /// Pebbles by project, the last 30 days: where the estimates fall short most.
    var pebblesByProject: [String: Int] = [:]

    init(_ tasks: [PastTask], now: Date = Date()) {
        self.now = now
        var streak = 0
        for t in tasks.sorted(by: { $0.start < $1.start }) {
            guard let outcome = t.outcome else { continue }
            let gem = Gem(outcome)
            let points = gem.isGem ? gem.points + 25 * min(streak, GemStats.maxStreakBonus) : 0
            holes.append(GemHole(start: t.start, end: t.start + t.real, gem: gem, points: points, streakBefore: streak))
            if gem == .pebble, t.start > now.timeIntervalSince1970 - 30 * 86400 { pebblesByProject[t.project, default: 0] += 1 }
            streak = gem.isGem ? streak + 1 : 0
        }
        let dayStart = Calendar.current.startOfDay(for: now).timeIntervalSince1970
        today = holes.filter { $0.end >= dayStart }
    }

    init() {}

    var points: Int { holes.reduce(0) { $0 + $1.points } }
    var todayPoints: Int { today.reduce(0) { $0 + $1.points } }
    var streak: Int { holes.reversed().prefix { $0.gem.isGem }.count }
    var bestStreak: Int {
        var best = 0, run = 0
        for h in holes { run = h.gem.isGem ? run + 1 : 0; best = max(best, run) }
        return best
    }
    var level: (name: String, floor: Int, next: (name: String, points: Int)?) { GemLevel.of(points) }

    func count(_ gem: Gem, today onlyToday: Bool = false) -> Int {
        (onlyToday ? today : holes).filter { $0.gem == gem }.count
    }

    /// Today's holes in rounds of 18: the round being played and its holes so far.
    var round: (number: Int, holes: [GemHole]) {
        guard !today.isEmpty else { return (1, []) }
        let n = (today.count - 1) / GemStats.roundHoles
        return (n + 1, Array(today.dropFirst(n * GemStats.roundHoles)))
    }

    var challenge: GemChallenge { GemChallenge.of(now) }

    /// The last hole when it ended in the last 15 minutes: the widget shows it off.
    var fresh: GemHole? {
        guard let last = holes.last, now.timeIntervalSince1970 - last.end < 15 * 60 else { return nil }
        return last
    }

    struct DayGems: Identifiable {
        let date: Date
        let gem: Gem
        let count: Int
        var id: String { "\(date.timeIntervalSince1970)-\(gem.rawValue)" }
    }

    /// Gems per day, the last `days` days (oldest first), for the dashboard's chart.
    func perDay(_ days: Int) -> [DayGems] {
        let calendar = Calendar.current
        let first = calendar.date(byAdding: .day, value: -(days - 1), to: calendar.startOfDay(for: now)) ?? now
        var counts: [Date: [Gem: Int]] = [:]
        for h in holes where h.end >= first.timeIntervalSince1970 {
            counts[calendar.startOfDay(for: Date(timeIntervalSince1970: h.end)), default: [:]][h.gem, default: 0] += 1
        }
        return counts.keys.sorted().flatMap { day in Gem.allCases.map { DayGems(date: day, gem: $0, count: counts[day]?[$0] ?? 0) } }
    }

    /// A day of tasks for the dashboard's preview and the snapshot.
    static func sample(now: Date = Date()) -> GemStats {
        let t = now.timeIntervalSince1970
        let outcomes: [Outcome] = [.onTime, .exact, .onTime, .slower, .faster, .onTime, .exact, .onTime, .onTime, .slower, .exact]
        let tasks = outcomes.enumerated().map { i, o -> PastTask in
            let est = 300.0
            let real: Double = o == .exact ? 300 : o == .faster ? 120 : o == .onTime ? 360 : 700
            return PastTask(id: "s\(i)", start: t - Double(outcomes.count - i) * 900 - real, real: real, estimate: est,
                            range: (200, 450), model: "opus-5-5 xhigh", project: "demo", prompt: "", session: nil)
        }
        return GemStats(tasks, now: now)
    }
}

/// The iPhone widget's styles past light and dark: each one won with the gems, an easter egg.
/// The widget takes one when its name is written in the widget's Parameter field.
enum WidgetTheme: String, CaseIterable {
    case fairway, notte, oro

    var name: String {
        switch self {
        case .fairway: return "Fairway"
        case .notte: return "Golf di notte"
        case .oro: return "Trofeo"
        }
    }

    var emoji: String {
        switch self {
        case .fairway: return "⛳"
        case .notte: return "🌙"
        case .oro: return "🏆"
        }
    }

    var how: String {
        switch self {
        case .fairway: return "arriva a Dilettante (10.000 punti)"
        case .notte: return "fai 10 gemme di fila"
        case .oro: return "arriva a Handicap 9 (40.000 punti)"
        }
    }

    func isUnlocked(_ s: GemStats) -> Bool {
        switch self {
        case .fairway: return s.points >= 10_000
        case .notte: return s.bestStreak >= 10
        case .oro: return s.points >= 40_000
        }
    }
}

/// The gems for the iPhone widget, in /status.
struct PhoneGame: Encodable {
    var level: String
    var nextLevel: String?
    var points: Int
    var floor: Int
    var next: Int?
    var todayPoints: Int
    var streak: Int
    var bestStreak: Int
    var round: Int
    var holes: [String]        // the round's gems, oldest first
    var todayGems: [String: Int]
    var challenge: String
    var challengeProgress: Int
    var challengeGoal: Int
    var fresh: String?         // the gem of a hole that ended in the last 15 minutes
    var freshPoints: Int?
    var themes: [String]       // the widget styles won so far
    var themeHints: [String: String]  // how to win the others

    init(_ s: GemStats) {
        let level = s.level
        self.level = level.name
        nextLevel = level.next?.name
        points = s.points
        floor = level.floor
        next = level.next?.points
        todayPoints = s.todayPoints
        streak = s.streak
        bestStreak = s.bestStreak
        round = s.round.number
        holes = s.round.holes.map(\.gem.rawValue)
        todayGems = Dictionary(uniqueKeysWithValues: Gem.allCases.map { ($0.rawValue, s.count($0, today: true)) })
        challenge = s.challenge.text
        challengeProgress = s.challenge.progress(s.today)
        challengeGoal = s.challenge.goal
        fresh = s.fresh?.gem.rawValue
        freshPoints = s.fresh?.points
        themes = WidgetTheme.allCases.filter { $0.isUnlocked(s) }.map(\.rawValue)
        themeHints = Dictionary(uniqueKeysWithValues: WidgetTheme.allCases.filter { !$0.isUnlocked(s) }.map { ($0.rawValue, $0.how) })
    }
}

// MARK: - drawing

/// A cut gem seen from the side: table, crown and pavilion facets in three tones, a glint on top.
/// The pebble is a plain round stone.
struct GemView: View {
    let gem: Gem?   // nil: an empty slot of the round
    var size: CGFloat = 18

    var body: some View {
        Canvas { ctx, s in
            let w = s.width, h = s.height
            guard let gem else {
                ctx.stroke(Path(ellipseIn: CGRect(x: w * 0.2, y: h * 0.2, width: w * 0.6, height: h * 0.6)),
                           with: .color(.primary.opacity(0.18)), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                return
            }
            let t = gem.tones
            if gem == .pebble {
                let r = CGRect(x: w * 0.12, y: h * 0.3, width: w * 0.76, height: h * 0.55)
                ctx.fill(Path(ellipseIn: r), with: .linearGradient(Gradient(colors: [t[0], t[2]]),
                         startPoint: CGPoint(x: w / 2, y: r.minY), endPoint: CGPoint(x: w / 2, y: r.maxY)))
                return
            }
            let crown = h * 0.34
            func poly(_ points: [CGPoint], _ color: Color) {
                var p = Path()
                p.addLines(points)
                p.closeSubpath()
                ctx.fill(p, with: .color(color))
            }
            let p = { (x: CGFloat, y: CGFloat) in CGPoint(x: x * w, y: y * h) }
            let c = crown / h
            poly([p(0.26, 0.08), p(0.74, 0.08), p(0.62, c), p(0.38, c)], t[0])           // table
            poly([p(0.26, 0.08), p(0.38, c), p(0.04, c)], t[1])                           // crown, left
            poly([p(0.74, 0.08), p(0.96, c), p(0.62, c)], t[1].opacity(0.85))             // crown, right
            poly([p(0.04, c), p(0.38, c), p(0.5, 0.95)], t[1])                            // pavilion, left
            poly([p(0.38, c), p(0.62, c), p(0.5, 0.95)], t[0].opacity(0.9))               // pavilion, middle
            poly([p(0.62, c), p(0.96, c), p(0.5, 0.95)], t[2])                            // pavilion, right
            ctx.fill(Path(ellipseIn: CGRect(x: w * 0.34, y: h * 0.12, width: w * 0.1, height: h * 0.08)),
                     with: .color(.white.opacity(0.9)))
        }
        .frame(width: size, height: size)
        .accessibilityLabel(gem.map { "\($0.name), \($0.hole)" } ?? "buca da giocare")
    }
}

// MARK: - dashboard

/// The gems in the dashboard: level and points, today's round, the collection, the streak, the
/// challenge of the day and the gems of the last two weeks.
struct GemsCard: View {
    let stats: GemStats

    var body: some View {
        let level = stats.level
        DashCard(title: "Gemme delle stime") {
            HStack(spacing: 10) {
                tile("Livello", level.name, level.next.map {
                    "\(grouped(stats.points)) punti, \(grouped($0.points - stats.points)) a \($0.name)"
                } ?? "\(grouped(stats.points)) punti, in cima")
                tile("Oggi", "+\(grouped(stats.todayPoints))",
                     "\(stats.today.filter(\.gem.isGem).count) gemme su \(stats.today.count) buche")
                tile("Serie", "\(stats.streak) di fila", "migliore \(stats.bestStreak)")
                let c = stats.challenge
                let done = c.progress(stats.today) >= c.goal
                tile("Sfida di oggi", done ? "✅ vinta" : "\(min(c.progress(stats.today), c.goal)) di \(c.goal)", c.text)
            }
            if let next = level.next {
                // The way to the next level, as a bar of the app.
                let share = min(1, max(0, Double(stats.points - level.floor) / Double(max(1, next.points - level.floor))))
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.07))
                        Capsule().fill(Pace.green.gradient).frame(width: max(8, geo.size.width * share))
                    }
                }
                .frame(height: 8)
            }
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Giro \(stats.round.number) di oggi").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    let holes = stats.round.holes
                    HStack(spacing: 4) {
                        ForEach(0..<GemStats.roundHoles, id: \.self) { i in
                            GemView(gem: i < holes.count ? holes[i].gem : nil, size: 22)
                        }
                    }
                    Text(holes.isEmpty ? "Nessuna buca oggi: la prima stima di Claude apre il giro."
                         : "Buca \(holes.count) di \(GemStats.roundHoles)")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                    Text("Collezione").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 6)
                    ForEach(Gem.allCases, id: \.self) { gem in
                        HStack(spacing: 8) {
                            GemView(gem: gem, size: 20)
                            Text(gem.hole).font(.system(size: 12, weight: .semibold))
                            Text("\(gem.name.lowercased()), \(gem.rule)").font(.system(size: 11)).foregroundStyle(.secondary)
                            Spacer()
                            Text("\(stats.count(gem))").font(.timer(13, .bold))
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Gemme per giorno, ultime 2 settimane").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    Chart(stats.perDay(14)) { row in
                        BarMark(x: .value("Giorno", row.date, unit: .day), y: .value("Buche", row.count))
                            .foregroundStyle(by: .value("Gemma", row.gem.name))
                            .cornerRadius(3)
                    }
                    .chartForegroundStyleScale(domain: Gem.allCases.map(\.name), range: Gem.allCases.map { $0.tones[1] })
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .day)) { _ in
                            AxisGridLine()
                            AxisValueLabel(format: .dateTime.day().month(.abbreviated), centered: true)
                        }
                    }
                    .frame(height: 190)
                }
                .frame(maxWidth: .infinity)
            }
            GemsGuide(stats: stats)
            Text("Stili del widget iPhone").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach(WidgetTheme.allCases, id: \.self) { theme in
                    let won = theme.isUnlocked(stats)
                    HStack(spacing: 8) {
                        Text(won ? theme.emoji : "🔒").font(.system(size: 20))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(theme.name).font(.system(size: 12, weight: .semibold))
                            Text(won ? "scrivi «\(theme.rawValue)» nel Parameter del widget" : theme.how)
                                .font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 10).fill(won ? Gem.emerald.tones[1].opacity(0.12) : Color.primary.opacity(0.04)))
                    .opacity(won ? 1 : 0.65)
                }
            }
            Text("Come si contano: ogni task con la stima di Claude è una buca e la stima è il suo par. Una gemma vale i suoi punti più 25 per ogni gemma di fila prima, fino a +250.")
                .font(.system(size: 10.5)).foregroundStyle(.secondary)
        }
    }

    private func tile(_ label: String, _ value: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 11)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            Text(sub).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(2)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
    }

    private func grouped(_ n: Int) -> String { n.formatted(.number.locale(Locale(identifier: "it_IT"))) }
}

/// What the gems are for: what they measure, what yours say now (with something to do about it)
/// and a goal to keep.
struct GemsGuide: View {
    let stats: GemStats
    /// Gems in the last 18 holes: from here on the estimates are good enough to plan with.
    static let goal = 0.7

    var body: some View {
        let recent = Array(stats.holes.suffix(GemStats.roundHoles))
        let gems = recent.filter(\.gem.isGem).count
        let share = recent.isEmpty ? 0 : Double(gems) / Double(recent.count)
        HStack(alignment: .top, spacing: 12) {
            block("💡 A cosa servono",
                  "Misurano quanto puoi fidarti del ⏱ che Claude scrive all'inizio di ogni risposta. Non danno un voto a te né a Claude: dicono se quel «~10 min» è un tempo su cui puoi organizzarti.")
            block("🔎 Cosa ti dicono adesso", reading(recent) + worstProject)
            VStack(alignment: .leading, spacing: 6) {
                Text("🎯 Il fine").font(.system(size: 12, weight: .bold))
                Text("Tenere almeno il \(safeInt(GemsGuide.goal * 100))% di gemme nelle ultime \(GemStats.roundHoles) buche: vuol dire stime su cui puoi pianificare la giornata.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.07))
                        Capsule().fill(share >= GemsGuide.goal ? Pace.green.gradient : Pace.yellow.gradient)
                            .frame(width: max(8, geo.size.width * share))
                        Rectangle().fill(Color.primary.opacity(0.55)).frame(width: 2)
                            .offset(x: geo.size.width * GemsGuide.goal - 1)
                    }
                }
                .frame(height: 9)
                Text(recent.isEmpty ? "Ancora nessuna buca."
                     : "Sei al \(safeInt(share * 100))%: \(gems) gemme su \(recent.count) buche\(share >= GemsGuide.goal ? ", obiettivo raggiunto" : "").")
                    .font(.system(size: 11, weight: .semibold))
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
        }
    }

    /// The reading of the last holes, with a piece of advice.
    private func reading(_ recent: [GemHole]) -> String {
        let n = Double(recent.count)
        guard recent.count >= 5 else {
            return "Ancora poche buche (\(recent.count)): dopo 5 stime qui trovi cosa dicono."
        }
        let pebbles = Double(recent.filter { $0.gem == .pebble }.count) / n
        let sapphires = Double(recent.filter { $0.gem == .sapphire }.count) / n
        let gems = Double(recent.filter(\.gem.isGem).count) / n
        if pebbles >= 0.4 {
            return "Tanti sassi: i task si rivelano più grossi di come li chiedi. Spezzali in passi più piccoli o dai più contesto nel prompt, e le stime torneranno affidabili."
        }
        if sapphires >= 0.35 {
            return "Tanti zaffiri: Claude si tiene largo e finisce prima del previsto. Puoi chiedergli di più in una volta sola."
        }
        if gems >= GemsGuide.goal {
            return "Stime affidabili: usale per organizzarti. Un «~10 min» è un caffè, un «~30 min» una call."
        }
        return "Stime a metà: prendile come ordine di grandezza, non come orario preciso."
    }

    private var worstProject: String {
        guard let worst = stats.pebblesByProject.max(by: { $0.value < $1.value }), worst.value >= 2 else { return "" }
        return " Sfora di più in \(worst.key): \(worst.value) sassi negli ultimi 30 giorni."
    }

    private func block(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12, weight: .bold))
            Text(text).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
    }
}
