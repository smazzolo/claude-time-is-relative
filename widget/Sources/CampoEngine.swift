import Foundation
import SwiftUI

// The game's engine in one place ("Il campo", docs/gioco-progressione.md): where Nick is on the 9
// holes, which trials are done and why, which powers are on, which mini golf courses are open, and
// Claude's own score on its estimates. The rules are Campo.swift's (CampoCourse, CampoGame) and the
// tasketa-gioco skill's (references/dove-sono.py): this file reads them and adds the reasons, never
// a second copy of a rule. Worked out from task-eta's index (and, for Claude's score, the log of what
// the hook offered); nothing is saved, and it is read again only when those files change.

// MARK: - powers

/// The powers of the course, one per hole, numbered as the hole that lights it.
enum CampoPower: Int, CaseIterable {
    case fairway = 1, caddie, mulligan, strongClub, night, doubleHole, trophy, eagle, greenJacket

    var rule: CampoCourse.Rule { CampoCourse.rules[rawValue - 1] }
    var name: String { rule.power }

    /// Whether the app does it yet: the three widget styles (still won by their old rules in
    /// WidgetTheme, Gems.swift) and the strong club (GolfRules.swift). The others are won but to come.
    var built: Bool { [.fairway, .night, .trophy, .strongClub].contains(self) }
}

// MARK: - Claude's own score

/// What the hook offered for one prompt (suggestions.jsonl): per kind, the estimate and its likely
/// range in seconds, the range nil while the kind is not calibrated.
struct HookOffer {
    typealias Line = (est: Double, low: Double?, high: Double?)
    let ts: Double
    let kinds: [String: Line]
    /// The "with brief subagents" line, when the block had one.
    let brief: Line?

    /// The offers by session, oldest first. Bad lines are skipped.
    static func load(_ url: URL) -> [String: [HookOffer]] {
        guard isRegularFile(url.path), let data = try? Data(contentsOf: url) else { return [:] }
        return parse(data)
    }

    static func parse(_ data: Data) -> [String: [HookOffer]] {
        var out: [String: [HookOffer]] = [:]
        for raw in data.split(separator: UInt8(ascii: "\n")) {
            guard let o = try? JSONSerialization.jsonObject(with: Data(raw)) as? [String: Any],
                  let session = o["session"] as? String, let ts = sane((o["ts"] as? NSNumber)?.doubleValue),
                  let kinds = o["kinds"] as? [String: Any] else { continue }
            var lines: [String: Line] = [:]
            for (k, v) in kinds { if let line = HookOffer.line(v) { lines[k] = line } }
            out[session, default: []].append(HookOffer(ts: ts, kinds: lines, brief: HookOffer.line(o["brief"])))
        }
        return out
    }

    /// [est, low, high] with low and high possibly null.
    private static func line(_ value: Any?) -> Line? {
        guard let a = value as? [Any], a.count == 3, let est = sane((a[0] as? NSNumber)?.doubleValue), est > 0 else { return nil }
        let low = sane((a[1] as? NSNumber)?.doubleValue), high = sane((a[2] as? NSNumber)?.doubleValue)
        guard let lo = low, let hi = high, hi > lo, lo >= 0 else { return (est, nil, nil) }
        return (est, lo, hi)
    }

    /// The offer for a task: same session, made within a minute of its prompt (the hook runs as the
    /// prompt is sent, so it is ~0.3 s off), the closest one.
    static func of(_ task: PastTask, in offers: [String: [HookOffer]]) -> HookOffer? {
        guard let session = task.session, let list = offers[session] else { return nil }
        return list.filter { $0.ts - task.start >= -10 && $0.ts - task.start <= 60 }
            .min { abs($0.ts - task.start) < abs($1.ts - task.start) }
    }
}

/// Claude's own score on its ⏱ estimates, the same rules as task_eta.py's claude_score (the line in
/// the [task-eta] block): each estimate is scored against what the hook offered for the kind Claude
/// declared, never against the range Claude wrote, so it cannot widen it. Hit within 8% (or 10 s),
/// inside the range, too short (real past it) or too long (real under it): for Claude a finish
/// faster than the range is an error too, or declaring a bigger kind would always pay.
/// Tasks Nick stopped, and estimates with no offer in the log, are not scored.
struct ClaudeScore: Equatable {
    enum Mark: String {
        case hit, inside, short, long
        var isInside: Bool { self == .hit || self == .inside }
    }

    static let window = 18
    /// Legacy names of the kinds in older index entries (LEGACY_KINDS in task_eta.py).
    static let legacyKinds = ["veloce": "quick", "medio": "medium", "lungo": "long", "agenti": "agents"]

    var marks: [Mark] = []

    init(marks: [Mark] = []) { self.marks = marks }

    init(_ tasks: [PastTask], offers: [String: [HookOffer]]) {
        for t in tasks.sorted(by: { $0.start < $1.start }) {
            guard !t.interrupted, let claudeEst = t.estimate, let raw = t.kind,
                  let offer = HookOffer.of(t, in: offers) else { continue }
            let kind = ClaudeScore.legacyKinds[raw] ?? raw
            guard var line = offer.kinds[kind] else { continue }
            // Two lines for subagents: Claude's own number only says which of the two it copied.
            if kind == "agents", let brief = offer.brief, abs(claudeEst - brief.est) < abs(claudeEst - line.est) { line = brief }
            marks.append(ClaudeScore.mark(real: t.real, line))
        }
    }

    static func mark(real: Double, _ line: HookOffer.Line) -> Mark {
        if abs(real - line.est) <= max(10, line.est * 0.08) { return .hit }
        let low = line.low ?? line.est * 0.7, high = line.high ?? line.est * 1.5
        return real > high ? .short : real < low ? .long : .inside
    }

    var last: ArraySlice<Mark> { marks.suffix(ClaudeScore.window) }
    var inside: Int { last.filter(\.isInside).count }
    var hits: Int { last.filter { $0 == .hit }.count }
    var short: Int { last.filter { $0 == .short }.count }
    var long: Int { last.filter { $0 == .long }.count }
    var streak: Int { marks.reversed().prefix { $0.isInside }.count }
    /// The most estimates inside the range in any 18 in a row.
    var best: Int {
        guard marks.count > ClaudeScore.window else { return inside }
        var n = marks.prefix(ClaudeScore.window).filter(\.isInside).count, top = n
        for i in ClaudeScore.window..<marks.count {
            n += (marks[i].isInside ? 1 : 0) - (marks[i - ClaudeScore.window].isInside ? 1 : 0)
            top = max(top, n)
        }
        return top
    }

    /// «12 dentro la forchetta (8 centrate), 5 troppo corte, 1 troppo lunga».
    var counts: String {
        "\(inside) dentro la forchetta (\(hits) \(hits == 1 ? "centrata" : "centrate")), "
            + "\(short) troppo \(short == 1 ? "corta" : "corte"), \(long) troppo \(long == 1 ? "lunga" : "lunghe")"
    }

    /// For the dashboard and the report, in Italian: «Ultime 18 stime di Claude: 12 dentro ...».
    var line: String {
        guard !marks.isEmpty else { return "Claude non ha ancora stime con l'offerta dell'hook da contare." }
        return "Ultime \(last.count) stime di Claude: \(counts); serie \(streak), record \(best) su \(min(marks.count, ClaudeScore.window))."
    }

    /// Why it is scored this way: the rule that keeps it honest.
    static let why = "Il punteggio di Claude conta contro la forchetta che l'hook offre per il tipo dichiarato, non quella che Claude scrive; "
        + "centrata solo entro l'8%; finire prima della forchetta per Claude è un errore (stima troppo lunga). "
        + "Si misura la stima, mai il lavoro."
}

// MARK: - the engine

/// Where the game is, worked out once from the index: the course, its reasons, the powers on.
struct CampoEngine {
    let gems: GemStats
    let game: CampoGame
    let course: [CampoGame.Hole]
    let claude: ClaudeScore
    let now: Date
    /// How often a clean shot and any other hole end in a pebble; nil with fewer than 5 of either.
    let pebbles: (clean: Double, other: Double, cleanShare: Double)?

    init(_ tasks: [PastTask], offers: [String: [HookOffer]] = [:], now: Date = Date()) {
        self.now = now
        gems = GemStats(tasks, now: now)
        game = CampoGame(tasks, points: gems.points, now: now)
        course = game.course()
        claude = ClaudeScore(tasks, offers: offers)
        let clean = game.holes.filter(\.isClean), other = game.holes.filter { !$0.isClean }
        if clean.count >= 5, other.count >= 5 {
            pebbles = (Double(CampoGame.bogeys(clean)) / Double(clean.count), Double(CampoGame.bogeys(other)) / Double(other.count),
                       Double(clean.count) / Double(game.holes.count))
        } else {
            pebbles = nil
        }
    }

    var points: Int { gems.points }
    /// Holes played: every task with an estimate, the bogeys too.
    var played: Int { game.holes.count }
    var currentIndex: Int? { course.firstIndex { !$0.closed } }
    var current: CampoGame.Hole? { currentIndex.map { course[$0] } }
    var closed: [CampoGame.Hole] { course.filter(\.closed) }
    var title: String? { closed.last?.rule.title }

    func isOn(_ power: CampoPower) -> Bool { course[power.rawValue - 1].closed }
    var powersOn: [CampoPower] { CampoPower.allCases.filter(isOn) }

    /// "Fairway, Mazza forte; vinti, ancora da costruire: Mulligan".
    var powersText: String {
        let on = powersOn.filter(\.built).map(\.name), later = powersOn.filter { !$0.built }.map(\.name)
        guard !powersOn.isEmpty else { return "nessuno" }
        return (on.isEmpty ? "nessuno in funzione" : on.joined(separator: ", "))
            + (later.isEmpty ? "" : "; vinti, ancora da costruire: " + later.joined(separator: ", "))
    }

    /// The mini golf's courses open now (the lawn always), and the next one with the holes it needs.
    var fields: [CampoMinigolf] { CampoMinigolf.allCases.filter { played >= $0.need } }
    var nextField: CampoMinigolf? { CampoMinigolf.allCases.first { played < $0.need } }

    // MARK: reasons

    /// A hole in one sentence: closed and why, being played and what is missing, or still to play.
    func why(_ hole: CampoGame.Hole) -> String {
        let r = hole.rule
        let green = points >= r.green
            ? (r.green == 0 ? "green da subito" : "green a \(g(r.green)) raggiunto (\(g(points)) punti)")
            : "green a \(g(r.green)), ne mancano \(g(r.green - points))"
        let trials = zip(r.trials, hole.trials).map { "\($1.name), \(evidence($0, $1))" }
        if hole.closed {
            return "Buca \(r.number) chiusa: " + ([green] + trials).joined(separator: "; ") + ". Potere: \(r.power)."
        }
        if r.number - 1 == currentIndex {
            var out = "Buca \(r.number) in corso: " + ([green] + trials).joined(separator: "; ") + "."
            if points < r.green, let eta = CampoData.eta(gems, green: r, now: now) { out += " " + eta }
            if let tip = tip(for: hole) { out += " Cosa fare: " + tip }
            return out
        }
        let done = zip(r.trials, hole.trials).filter { $0.1.done }.map { $0.1.name }
        return "Buca \(r.number) da giocare: si gioca dopo la \(r.number - 1)."
            + (done.isEmpty ? "" : " Già fatta, e resta fatta: \(done.joined(separator: ", ")).")
    }

    /// One trial's evidence: the number that decides it, when and where it happened.
    func evidence(_ trial: CampoTrial, _ t: CampoGame.Trial) -> String {
        switch trial {
        case .firstRound:
            if let first = game.rounds.first {
                return "fatto: il primo giro da 18 buche si è chiuso \(day(first.day)); \(game.rounds.count) giri in tutto"
            }
            return "oggi \(gems.today.count) buche su 18: il giro si chiude alla 18ª stima del giorno"
        case .streak(let n):
            return run(game.holes, n)
        case .kindStreak(let kind, let n):
            return run(game.holes.filter { $0.kind == kind }, n, kind: kind)
        case .roundChallenge:
            return t.progress
        case .roundMaxBogeys(let n):
            guard let r = bestRound(CampoGame.bogeys) else { return "nessun giro chiuso" }
            let b = CampoGame.bogeys(r.holes)
            return t.done ? "fatto nel giro \(r.number) \(of(r.day)), con \(b) bogey"
                : "il giro migliore (giro \(r.number) \(of(r.day))) ne ha \(b): ne servono \(n == 0 ? "zero" : "\(n) o meno") in 18 buche"
        case .roundNoQuickBogey:
            guard let r = bestRound(CampoEngine.quickBogeys) else { return "nessun giro chiuso" }
            let b = CampoEngine.quickBogeys(r.holes)
            return t.done ? "fatto nel giro \(r.number) \(of(r.day))"
                : "il giro migliore (giro \(r.number) \(of(r.day))) ha \(GameMood.current.bads(b)) sui quick"
        case .roundNoDisaster:
            guard let r = bestRound(CampoGame.disasters) else { return "nessun giro chiuso" }
            let d = CampoGame.disasters(r.holes)
            let worst = r.holes.filter(\.isDisaster).max { $0.real / $0.estimate < $1.real / $1.estimate }
            return t.done ? "fatto nel giro \(r.number) \(of(r.day))"
                : "il giro migliore (giro \(r.number) \(of(r.day))) ne ha \(d)" + (worst.map { ": \(disaster($0))" } ?? "")
        case .roundToPar(let n):
            guard let r = bestRound(CampoEngine.toPar) else { return "nessun giro chiuso" }
            let p = CampoData.signed(CampoEngine.toPar(r.holes), par: true)
            return t.done ? "fatto nel giro \(r.number) \(of(r.day)), a \(p)"
                : "il giro migliore (giro \(r.number) \(of(r.day))) è a \(p), serve \(CampoData.signed(n)) o meglio"
        case .cleanRoundsInARow, .daysAtGoalInMonth:
            return t.progress
        case .daysAtGoal:
            return t.progress + " (contano i giorni con almeno \(CampoCourse.workdayHoles) buche)"
        }
    }

    /// The best run of gems, when it ended and how many of it were clean shots.
    private func run(_ holes: [CampoHole], _ n: Int, kind: String? = nil) -> String {
        var best = 0, bestEnd = -1, len = 0
        for (i, h) in holes.enumerated() {
            len = h.gem.isGem ? len + 1 : 0
            if len > best { best = len; bestEnd = i }
        }
        guard best > 0 else { let m = GameMood.current
        return kind.map { "ancora nessuna \(m.good) sui \($0)" } ?? "ancora nessuna \(m.good)" }
        let streak = holes[(bestEnd - best + 1)...bestEnd]
        let clean = streak.filter(\.isClean).count
        let when = day(streak[streak.endIndex - 1].end)
        if best >= n {
            return "fatto: record di \(best) di fila, finito \(when); \(clean) su \(best) erano colpi puliti"
        }
        return "il record è \(best), finito \(when): ne mancano \(n - best) per arrivare a \(n)"
    }

    /// What to do for the trials still open: a sentence from the numbers, never generic.
    func tip(for hole: CampoGame.Hole) -> String? {
        let open = zip(hole.rule.trials, hole.trials).filter { !$0.1.done }.map { $0.0 }
        guard !open.isEmpty else { return nil }
        let p = pebbles
        func cleanLine(_ p: (clean: Double, other: Double, cleanShare: Double)) -> String {
            "i colpi puliti (un turno solo, rimasti del loro tipo) finiscono in \(GameMood.current.bad) nel \(CampoData.percent(p.clean))% dei casi, gli altri nel \(CampoData.percent(p.other))%: una richiesta, scritta tutta all'inizio."
        }
        for trial in open {
            switch trial {
            case .roundNoQuickBogey:
                let quick = game.holes.filter { $0.kind == "quick" }
                let many = quick.filter { $0.tools > 3 }
                if many.count >= 3 {
                    let share = CampoData.percent(Double(CampoGame.bogeys(many)) / Double(many.count))
                    return "i quick con più di 3 strumenti finiscono in \(GameMood.current.bad) nel \(share)% dei casi: se servono più di 3 strumenti, è un medium."
                }
            case .daysAtGoal, .daysAtGoalInMonth:
                if let p, p.other > p.clean { return "un giorno al 70% vuol dire 7 \(GameMood.current.goods) su 10; " + cleanLine(p) }
                return "un giorno al 70% vuol dire 7 \(GameMood.current.goods) su 10, con almeno \(CampoCourse.workdayHoles) buche."
            case .roundNoDisaster, .cleanRoundsInARow:
                return "un disastro è un task oltre 5 volte la stima: spezza i lavori grossi in passi più piccoli."
            default:
                if let p, p.other - p.clean >= 0.15 { return cleanLine(p) }
            }
        }
        return nil
    }

    /// A power: on and which hole lit it, or which hole gives it.
    func why(_ power: CampoPower) -> String {
        let r = power.rule
        return isOn(power) ? "\(r.power): acceso dalla buca \(r.number) chiusa\(power.built ? "" : ", ancora da costruire nell'app"). \(r.powerText)"
            : "\(r.power): si accende chiudendo la buca \(r.number) · \(r.title). \(r.powerText)"
    }

    /// A course of the mini golf: open, or how many holes played it still needs.
    func why(_ field: CampoMinigolf) -> String {
        if field.need == 0 { return "\(field.name): aperto da subito." }
        return played >= field.need ? "\(field.name): aperto, \(g(played)) buche fatte su \(g(field.need))."
            : "\(field.name): \(g(played)) buche fatte su \(g(field.need)), ne mancano \(g(field.need - played)). Ogni task con la stima è una buca fatta, anche un bogey."
    }

    // MARK: helpers

    static func quickBogeys(_ r: [CampoHole]) -> Int { r.filter { $0.gem == .pebble && $0.kind == "quick" }.count }
    static func toPar(_ r: [CampoHole]) -> Int { r.reduce(0) { $0 + $1.toPar } }

    /// The first full round with the lowest score: the one the trial's "il migliore" speaks of.
    private func bestRound(_ score: ([CampoHole]) -> Int) -> CampoGame.Round? {
        var best: CampoGame.Round?
        for r in game.rounds where best == nil || score(r.holes) < score(best!.holes) { best = r }
        return best
    }

    private func disaster(_ h: CampoHole) -> String {
        "\(clock(h.real)) invece di \(clock(h.estimate)), \(CampoData.grouped(safeInt((h.real / h.estimate).rounded()))) volte la stima"
    }

    private func clock(_ seconds: Double) -> String {
        seconds < 90 ? "\(safeInt(seconds.rounded())) s" : "\(safeInt((seconds / 60).rounded())) min"
    }

    /// "oggi" or "il 23/10"; of(): "di oggi" or "del 23/10".
    private func day(_ d: CampoGame.Day) -> String { d.ordinal == game.today ? "oggi" : "il \(d.day)/\(d.month)" }
    private func of(_ d: CampoGame.Day) -> String { d.ordinal == game.today ? "di oggi" : "del \(d.day)/\(d.month)" }

    private func day(_ ts: Double) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: ts))
        let ordinal = CampoGame.ordinal(c.year ?? 1970, c.month ?? 1, c.day ?? 1)
        return ordinal == game.today ? "oggi" : "il \(c.day ?? 1)/\(c.month ?? 1)"
    }

    private func g(_ n: Int) -> String { CampoData.grouped(n) }

    // MARK: the report

    /// `TaskETA --course-report`: where Nick is, in Italian, with every reason.
    var report: String {
        let it = Locale(identifier: "it_IT")
        var out = ["Il campo, \(now.formatted(.dateTime.day().month(.twoDigits).hour().minute().locale(it)))"]
        let gemShare = played == 0 ? 0 : CampoData.percent(Double(game.holes.filter(\.gem.isGem).count) / Double(played))
        out.append("- \(g(points)) punti, \(g(played)) buche fatte, \(gemShare)% di \(GameMood.current.goods), serie \(gems.streak) (record \(gems.bestStreak))")
        let closedList = closed.map { String($0.rule.number) }.joined(separator: ", ")
        out.append("- Titolo: " + (title ?? "nessuno") + "; buche chiuse: " + closedList.ifEmpty("nessuna"))
        out.append("- Poteri: " + powersText)
        for hole in course {
            out.append("- " + why(hole))
            if hole.rule.number - 1 == currentIndex {
                for (trial, t) in zip(hole.rule.trials, hole.trials) {
                    out.append("    \(t.done ? "✓" : "·") \(t.name): \(evidence(trial, t))")
                }
            }
        }
        if let next = current.flatMap({ CampoPower(rawValue: $0.rule.number) }) { out.append("- Prossimo potere: " + why(next)) }
        out.append("- Minigolf: " + CampoMinigolf.allCases.map { why($0) }.joined(separator: " "))
        if let p = pebbles {
            out.append("- Colpi puliti: \(CampoData.percent(p.cleanShare))% delle buche; in \(GameMood.current.bad) \(CampoData.percent(p.clean))% contro \(CampoData.percent(p.other))% delle altre")
        }
        out.append("- Claude gioca: \(claude.line)")
        out.append("  \(ClaudeScore.why)")
        return out.joined(separator: "\n")
    }
}

private extension String {
    func ifEmpty(_ other: String) -> String { isEmpty ? other : self }
}

// MARK: - one place to read it

/// The engine of the index on disk, made again only when the index or the hook's log changes (or
/// the day does): the mini golf reads its powers here when a game starts, the dashboard its card.
final class CampoNow {
    static let shared = CampoNow()
    private var key = ""
    private var cached: CampoEngine?

    static var indexURL: URL { TaskStore.defaultDir.deletingLastPathComponent().appendingPathComponent("index.json") }

    func engine(_ index: URL = CampoNow.indexURL) -> CampoEngine {
        let offers = index.deletingLastPathComponent().appendingPathComponent("suggestions.jsonl")
        let k = "\(GameMood.current.rawValue)|\(fileStamp(index.path))|\(fileStamp(offers.path))|\(Calendar.current.startOfDay(for: Date()).timeIntervalSince1970)"
        if let cached, k == key { return cached }
        let engine = CampoEngine(PastTask.load(from: index), offers: HookOffer.load(offers))
        key = k
        cached = engine
        return engine
    }
}

// MARK: - in the dashboard

/// Il campo in the gems card: the hole being played, the mini golf and Claude's own score as three
/// numbers with their why, then the trials of the hole with their reasons. From CampoNow: two file
/// stamps per drawing, the index parsed again only when it changed.
struct CampoGameCard: View {
    @Environment(\.colorScheme) private var scheme
    /// Read so the card draws again when the mood changes: the engine's words follow it.
    @AppStorage(GameMood.key) private var moodRaw = GameMood.fallback.rawValue

    var body: some View {
        let _ = moodRaw
        let s = CampoStyle(scheme)
        VStack(alignment: .leading, spacing: 8) {
            Text("IL CAMPO").campoEyebrow(s)
            content(CampoNow.shared.engine(), s)
        }
    }

    @ViewBuilder
    private func content(_ e: CampoEngine, _ s: CampoStyle) -> some View {
        let c = e.claude
        HStack(alignment: .top, spacing: 10) {
            CampoFigure(label: "Buca in corso",
                        value: e.current.map { "\($0.rule.number) · \($0.rule.title)" } ?? "campo finito",
                        why: (e.title.map { "Titolo \($0), buche chiuse \(e.closed.count) di 9. " } ?? "Nessuna buca chiusa. ")
                            + "Poteri: \(e.powersText).")
            CampoFigure(label: "Minigolf",
                        value: e.nextField.map { "\(CampoData.grouped(e.played)) di \(CampoData.grouped($0.need))" } ?? "tutti aperti",
                        why: (e.nextField.map { "buche fatte verso il \($0.name); " } ?? "")
                            + "si gioca su: \(e.fields.map(\.name).joined(separator: ", "))"
                            + (e.isOn(.strongClub) ? ", con la mazza forte (buca 4)." : "."))
            CampoFigure(label: "Anche Claude gioca",
                        value: c.marks.isEmpty ? "–" : "\(c.inside) su \(c.last.count)",
                        why: c.marks.isEmpty ? "ancora nessuna stima da contare"
                            : "stime nelle ultime \(c.last.count): \(c.counts), contro la forchetta dell'hook; serie \(c.streak), record \(c.best)",
                        accent: !c.marks.isEmpty && Double(c.inside) >= 0.7 * Double(c.last.count) ? s.done : nil)
        }
        .fixedSize(horizontal: false, vertical: true)
        if let hole = e.current {
            VStack(alignment: .leading, spacing: 5) {
                Text("Buca \(hole.rule.number) · \(hole.rule.title), \(hole.rule.zone)").font(CampoFont.display(15)).foregroundStyle(s.ink)
                if hole.rule.green > e.points {
                    Text("Green a \(CampoData.grouped(hole.rule.green)) punti: ne mancano \(CampoData.grouped(hole.rule.green - e.points)).")
                        .font(CampoFont.text(11.5)).foregroundStyle(s.ink)
                }
                ForEach(Array(zip(hole.rule.trials, hole.trials).enumerated()), id: \.offset) { _, pair in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(pair.1.done ? "fatta" : "da fare").font(CampoFont.display(11, .semibold))
                            .foregroundStyle(pair.1.done ? s.done : s.muted).frame(width: 46, alignment: .leading)
                        Text("\(pair.1.name): \(e.evidence(pair.0, pair.1))")
                            .font(CampoFont.text(11.5)).foregroundStyle(s.ink).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let tip = e.tip(for: hole) {
                    Text("Cosa fare: " + tip).font(CampoFont.text(11)).foregroundStyle(s.muted).fixedSize(horizontal: false, vertical: true)
                }
                if let next = CampoPower(rawValue: hole.rule.number) {
                    Text("Chiusa la buca si accende \(next.name). \(next.rule.powerText)")
                        .font(CampoFont.text(11)).foregroundStyle(s.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(11).frame(maxWidth: .infinity, alignment: .leading).campoPaper(s)
        }
        Text(ClaudeScore.why).font(CampoFont.text(11)).foregroundStyle(s.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - selftest

enum CampoEngineTest {
    /// The engine's checks, for `--selftest`: the failures, empty when all pass.
    static func failures() -> [String] {
        var out: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { out.append(what) } }

        // The powers line up with the holes of Campo.swift.
        check(CampoPower.allCases.count == CampoCourse.rules.count && CampoPower.strongClub.name == "Mazza forte"
              && CampoPower.doubleHole.name == "Buca doppia" && CampoPower.greenJacket.name == "Giacca verde", "campo powers")

        // A morning of 18 holes, each estimate 300 s: 12 gems in a row, then pebbles.
        let cal = Calendar.current
        let morning = cal.date(from: DateComponents(year: 2026, month: 10, day: 20, hour: 8))?.timeIntervalSince1970 ?? 0
        func task(_ i: Int, real: Double, kind: String = "quick", tools: Int = 2, segments: Int = 1, session: String = "s",
                  interrupted: Bool = false, day: Double = 0) -> PastTask {
            PastTask(id: "e\(i)-\(day)", start: morning + day * 86400 + Double(i) * 600, real: real, estimate: 300, range: (200, 450),
                     model: "opus-5-5", project: "demo", prompt: "", session: session, kind: kind,
                     interrupted: interrupted, segments: segments, tools: tools)
        }
        let round = (0..<18).map { i in task(i, real: i < 12 ? 300 : 2000, tools: i < 12 ? 2 : 9) }
        let e = CampoEngine(round, now: Date(timeIntervalSince1970: morning + 86400))
        check(e.played == 18 && e.closed.map(\.rule.number) == [1, 2] && e.currentIndex == 2 && e.title == "Caddie",
              "campo engine holes: \(e.closed.map(\.rule.number))")
        check(e.powersOn == [.fairway, .caddie] && !e.isOn(.strongClub)
              && e.powersText == "Fairway; vinti, ancora da costruire: Il consiglio del caddie", "campo engine powers: \(e.powersText)")
        check(e.fields == [.prato] && e.nextField == .ghiaccio, "campo engine fields")
        let one = e.why(e.course[0]), two = e.why(e.course[1]), three = e.why(e.course[2])
        check(one.hasPrefix("Buca 1 chiusa:") && one.contains("20/10") && one.hasSuffix("Potere: Fairway."), "why hole 1: \(one)")
        check(two.contains("record di 12 di fila") && two.contains("12 su 12 erano colpi puliti"), "why hole 2: \(two)")
        check(three.hasPrefix("Buca 3 in corso:") && three.contains("ne mancano"), "why hole 3: \(three)")
        // The evidence speaks of the same round as Campo.swift's progress.
        let four = e.course[3]
        if case .roundMaxBogeys = four.rule.trials[1] {
            let ev = e.evidence(four.rule.trials[1], four.trials[1])
            check(ev.contains("ne ha 6") && four.trials[1].progress == "il migliore ne ha 6", "why bogeys: \(ev) / \(four.trials[1].progress)")
        } else {
            out.append("hole 4's second trial moved")
        }
        // Clean shots against the rest: 0 of 12 pebbles against 6 of 6.
        check(e.pebbles.map { $0.clean == 0 && $0.other == 1 } ?? false, "campo clean shots")

        // The courses of the mini golf open at 200 and 888 holes played.
        let many = (0..<200).map { i in task(i % 100, real: 300, day: Double(i / 100) + 2) }
        check(CampoEngine(Array(many.prefix(199))).fields == [.prato], "199 holes: lawn only")
        check(CampoEngine(many).fields == [.prato, .ghiaccio] && CampoEngine(many).nextField == .biliardo, "200 holes: ice")

        // Claude's score: against the hook's own offer, never the range Claude wrote.
        let t0 = morning
        let offers: [String: [HookOffer]] = ["c": (0..<6).map { i -> HookOffer in
            let kinds: [String: HookOffer.Line] = ["quick": (300, 200, 450), "agents": (2000, nil, nil)]
            let brief: HookOffer.Line? = i == 5 ? (600, 400, 900) : nil
            return HookOffer(ts: t0 + Double(i) * 600 + 0.3, kinds: kinds, brief: brief)
        }]
        func ct(_ i: Int, real: Double, kind: String = "quick", interrupted: Bool = false, est: Double = 300) -> PastTask {
            PastTask(id: "c\(i)", start: t0 + Double(i) * 600, real: real, estimate: est, range: (0, 99_999), model: "m",
                     project: "p", prompt: "", session: "c", kind: kind, interrupted: interrupted)
        }
        let cs = ClaudeScore([ct(0, real: 310), ct(1, real: 420), ct(2, real: 1000), ct(3, real: 100),
                              ct(4, real: 60, interrupted: true), ct(5, real: 650, kind: "agents", est: 600)], offers: offers)
        // 310: hit; 420: inside; 1000: too short though Claude wrote 0 to 99999; 100: too long;
        // the stopped one is not scored; the brief subagents line is the one Claude copied.
        check(cs.marks == [.hit, .inside, .short, .long, .inside], "claude marks: \(cs.marks)")
        check(cs.inside == 3 && cs.hits == 1 && cs.short == 1 && cs.long == 1 && cs.streak == 1, "claude counts")
        check(ClaudeScore(marks: Array(repeating: .inside, count: 15) + Array(repeating: .short, count: 10)).best == 15
              && ClaudeScore(marks: Array(repeating: .inside, count: 15) + Array(repeating: .short, count: 10)).streak == 0, "claude best")
        check(ClaudeScore.mark(real: 330, (300, nil, nil)) == .inside && ClaudeScore.mark(real: 451, (300, nil, nil)) == .short
              && ClaudeScore.mark(real: 323, (300, 200, 450)) == .hit && ClaudeScore.mark(real: 15, (10, 5, 12)) == .hit, "claude mark")
        let line = Data("""
        {"ts": 1.5, "session": "a", "kinds": {"quick": [29, 19, 45], "agents": [2041, null, null]}, "brief": null}
        not json
        {"ts": 2, "session": "a", "kinds": {"medium": [120, 60, "x"]}}
        """.utf8)
        let parsed = HookOffer.parse(line)["a"] ?? []
        check(parsed.count == 2 && parsed[0].kinds["quick"]?.low == 19 && parsed[0].kinds["agents"]?.low == nil
              && parsed[1].kinds["medium"]?.est == 120 && parsed[1].kinds["medium"]?.high == nil, "hook offers parse")
        return out
    }
}
