import AppKit
import SwiftUI

/// «Feedback al Father»: the week in the mine as a picture and a few lines, sent on Telegram to the
/// father of task-eta (Matteoikari.eth, @matteoikarieth) from the user's own account, so he can post
/// the picture on X. The app writes nothing on Telegram by itself: it draws the picture (in Downloads
/// and on the clipboard), opens Telegram on his chat with the message already written, and the user
/// pastes the picture and sends. Worked out only on the click: nothing at rest.
enum MineShare {
    static let telegram = "matteoikarieth"

    /// The week told: this one, or the one before while this one has no strokes yet (Monday morning).
    static func week(_ stats: MineStats) -> MineStats.Week {
        let this = stats.thisWeek
        return this.strokes > 0 ? this : (stats.lastWeek ?? this)
    }

    /// That week's strokes, oldest first.
    static func hits(_ stats: MineStats, in week: MineStats.Week) -> [MineStats.Hit] {
        let start = week.start.timeIntervalSince1970
        let end = (MineStats.calendar.date(byAdding: .day, value: 7, to: week.start) ?? week.start).timeIntervalSince1970
        return stats.hits.filter { $0.end >= start && $0.end < end }
    }

    /// Good strokes in a row, the longest of these.
    static func bestVein(_ hits: [MineStats.Hit]) -> Int {
        var best = 0, run = 0
        for h in hits { run = h.ore.isGood ? run + 1 : 0; best = max(best, run) }
        return best
    }

    /// The pyramid worth showing off: the beacon's mineral with the most blocks (diamond on a tie).
    static func richest(_ stats: MineStats) -> Ore {
        var best = Ore.diamante
        for ore in Ore.beaconBases where stats.count(ore) / MineStats.perBlock > stats.count(best) / MineStats.perBlock { best = ore }
        return best
    }

    /// The message: the week in four lines, a comment picked by fixed rules (no AI while the app
    /// runs), and the picture offered for X.
    static func message(_ stats: MineStats) -> String {
        let w = week(stats)
        let hits = hits(stats, in: w)
        var lines = [L("Hey Father 👋 my week in the mine with TaskETA (\(w.days)):",
                       "Ehi Father 👋 la mia settimana in miniera con TaskETA (\(w.days)):")]
        if w.strokes > 0 {
            lines.append("⛏️ " + L("\(MineBeacon.strokes(w.strokes)), \(w.percent)% good estimates",
                                   "\(MineBeacon.strokes(w.strokes)), \(w.percent)% di stime buone")
                         + (w.lit ? L(": Surry's Beacon lit 🔦", ": Faro di Surry acceso 🔦") : ""))
            let good = Ore.allCases.filter(\.isGood).compactMap { ore -> String? in
                let n = w.ores[ore] ?? 0
                return n > 0 ? ore.pile(n) : nil
            }
            let bad = w.strokes - w.good
            lines.append("💎 " + (good.isEmpty ? L("no good finds", "nessun minerale buono") : good.joined(separator: ", "))
                         + (bad == 0 ? "" : L(" · \(bad) gone wrong", " · \(bad) \(bad == 1 ? "andato storto" : "andati storti")")))
            let vein = bestVein(hits)
            lines.append("🧱 " + L(stats.blocks == 1 ? "1 block of diamond in all" : "\(stats.blocks) blocks of diamond in all",
                                   stats.blocks == 1 ? "1 blocco di diamante in tutto" : "\(stats.blocks) blocchi di diamante in tutto")
                         + (vein >= 3 ? L(", best vein: \(vein) in a row", ", filone migliore: \(vein) di fila") : ""))
        }
        lines.append(comment(w, hits))
        lines.append(L("The picture is yours: post it on X if you like 😄", "L'immagine è tua: se ti va, postala su X 😄"))
        return lines.joined(separator: "\n")
    }

    /// One line on how the week went; the first rule that holds wins.
    static func comment(_ w: MineStats.Week, _ hits: [MineStats.Hit]) -> String {
        if w.strokes == 0 {
            return L("Quiet week: the pickaxe stayed on the wall.", "Settimana di ferie: il piccone è rimasto appeso al muro.")
        }
        if w.lit {
            return w.percent >= 90
                ? L("Claude now knows how long it takes better than I do. Your task-eta works almost too well.",
                    "Claude ormai sa quanto ci mette meglio di me. Il tuo task-eta funziona fin troppo bene.")
                : L("Beacon lit: Claude's estimates hit the mark, your hook does its job.",
                    "Faro acceso: le stime di Claude ci prendono, il tuo hook fa il suo lavoro.")
        }
        let made = (w.ores[.diamante] ?? 0) / MineStats.perBlock
        if made > 0 {
            return L("\(made == 1 ? "A block" : "\(made) blocks") of diamond in a single week: the estimates are getting scary.",
                     "\(made == 1 ? "Un blocco" : "\(made) blocchi") di diamante in una settimana sola: le stime fanno quasi paura.")
        }
        if w.share >= MineStats.beaconShare {
            let n = MineStats.beaconStrokes - w.strokes
            return L("Already at 80%: \(n == 1 ? "1 more stroke" : "\(n) more strokes") and the beacon lights.",
                     "All'80% ci sono già: \(n == 1 ? "manca 1 colpo" : "mancano \(n) colpi") e il faro si accende.")
        }
        if w.percent >= 70 {
            let n = Int(MineStats.beaconShare * 100) - w.percent
            return L("The beacon is \(n == 1 ? "1 point" : "\(n) points") away. Next week it lights up.",
                     "Il faro è a \(n == 1 ? "1 punto" : "\(n) punti"). La prossima settimana si accende.")
        }
        let miss = hits.filter { !$0.ore.isGood }
        let slow = miss.filter(\.slow).count, fast = miss.count - slow
        if slow >= 2 * max(fast, 1) {
            return L("Claude underestimated the jobs: my fault, prompts too big. One piece at a time, promise.",
                     "Claude ha sottovalutato i lavori: colpa mia, prompt troppo grossi. Un pezzo alla volta, promesso.")
        }
        if fast >= 2 * max(slow, 1) {
            return L("Claude played it safe and finished early. Better than the other way round.",
                     "Claude si è tenuto largo e ha finito prima. Meglio così che il contrario.")
        }
        return L("An ordinary miner's week: a few diamonds, a few cobwebs.", "Settimana da minatore qualunque: qualche diamante, qualche ragnatela.")
    }

    /// The joke of the week for the picture, in English like all of it, from the week's own strokes;
    /// the first rule that holds wins. Never the same line as `comment`.
    static func meme(_ w: MineStats.Week, _ hits: [MineStats.Hit]) -> String {
        func minutes(_ s: Double) -> String { s < 60 ? "\(Int(s.rounded())) seconds" : "\(Int((s / 60).rounded())) min" }
        if w.strokes == 0 { return "Pickaxe on the wall. Even Claude took a week off." }
        if w.lit {
            return w.percent >= 90 ? "Claude now knows how long it takes better than I know how long anything takes."
                : "Beacon lit: Claude's estimates are more reliable than my weekend plans."
        }
        let worst = hits.filter(\.slow).max { $0.real / max($0.estimate, 1) < $1.real / max($1.estimate, 1) }
        if let worst, worst.real >= worst.estimate * 3 {
            return "Claude: “\(minutes(worst.estimate)), tops.”\nAlso Claude, \(minutes(worst.real)) later: “Almost done.”"
        }
        let miss = hits.filter { !$0.ore.isGood }
        let slow = miss.filter(\.slow).count, fast = miss.count - slow
        if fast >= 2 * max(slow, 1) { return "Claude estimated a marathon and ran a sprint. Sandbagging champion." }
        let bad = Ore.allCases.filter { !$0.isGood }
        if let top = bad.max(by: { (w.ores[$0] ?? 0) < (w.ores[$1] ?? 0) }), (w.ores[top] ?? 0) >= 5 {
            return "Top bad find: \(top.name) ×\(w.ores[top] ?? 0). Some estimates aged like milk."
        }
        return "An honest week of mining: some diamonds, some cobwebs, zero creepers."
    }

    /// Strict percent-encoding: a «+» or an «&» in the message must reach Telegram as written.
    static func encode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    /// His chat with the draft written: the Telegram app, or Telegram on the web when it is missing.
    static func chatURL(_ text: String, app: Bool) -> URL? {
        URL(string: app ? "tg://resolve?domain=\(telegram)&text=\(encode(text))" : "https://t.me/\(telegram)?text=\(encode(text))")
    }

    /// The picture, at twice its size: 2400 × 1350, a 16:9 that X shows whole. Always in English,
    /// item names too (Nick: it is made for X), whatever the app's language.
    @MainActor
    static func png(_ stats: MineStats) -> Data? {
        let renderer = ImageRenderer(content: MineShareCard(stats: stats).environment(\.colorScheme, .light))
        renderer.scale = 2
        renderer.proposedSize = ProposedViewSize(MineShareCard.size)
        guard let cg = Loc.testing(.en, { renderer.cgImage }) else { return nil }
        return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
    }

    struct Sent {
        let file: URL
        let message: String
        let app: Bool
    }

    /// The click: the picture to Downloads and the clipboard, then his chat opens with the message.
    @MainActor
    static func send(_ stats: MineStats) -> Sent? {
        guard let data = png(stats) else { return nil }
        let day = DateFormatter()
        day.dateFormat = "yyyy-MM-dd"
        let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        let file = dir.appendingPathComponent("TaskETA-\(L("mine", "miniera"))-\(day.string(from: Date())).png")
        guard (try? data.write(to: file)) != nil else { return nil }
        let board = NSPasteboard.general
        board.clearContents()
        if let image = NSImage(data: data) { board.writeObjects([image]) }
        let text = message(stats)
        let app = chatURL(text, app: true).flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) } != nil
        if let url = chatURL(text, app: app) { NSWorkspace.shared.open(url) }
        return Sent(file: file, message: text, app: app)
    }
}

// MARK: - the picture

/// The week in the mine for X: this week's finds as stacks, the blocks of diamond, the beacon on the
/// richest pyramid, on Minecraft's night sky. 1200 × 675, drawn twice as big.
struct MineShareCard: View {
    let stats: MineStats
    static let size = CGSize(width: 1200, height: 675)
    private let cell: CGFloat = 40

    var body: some View {
        let w = MineShare.week(stats)
        let hits = MineShare.hits(stats, in: w)
        VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 26) {
                week(w, hits).frame(width: 690, height: 584, alignment: .topLeading).mcPanel()
                beacon(w, hits).frame(width: 396, height: 584, alignment: .top).mcPanel()
            }
            MC.text(L("Claude Code's estimates, timed by task-eta · TaskETA, Yako's Mode",
                      "Le stime di Claude Code, cronometrate da task-eta · TaskETA, Yako's Mode"), 19)
                .foregroundStyle(Color.white.opacity(0.78))
        }
        .frame(width: MineShareCard.size.width, height: MineShareCard.size.height)
        .background(sky)
    }

    /// Minecraft's night: deep blue to the horizon, square stars in fixed places.
    private var sky: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.04, green: 0.06, blue: 0.16), Color(red: 0.12, green: 0.18, blue: 0.34)],
                           startPoint: .top, endPoint: .bottom)
            Canvas { ctx, size in
                var seed: UInt64 = 7
                func next() -> CGFloat {
                    seed = seed &* 6364136223846793005 &+ 1442695040888963407
                    return CGFloat(seed >> 33) / CGFloat(UInt32.max >> 1)
                }
                for _ in 0..<70 {
                    let s: CGFloat = next() > 0.8 ? 4 : 2
                    ctx.fill(Path(CGRect(x: next() * size.width, y: next() * size.height, width: s, height: s)),
                             with: .color(.white.opacity(0.35 + 0.5 * next())))
                }
            }
        }
    }

    private func week(_ w: MineStats.Week, _ hits: [MineStats.Hit]) -> some View {
        let vein = MineShare.bestVein(hits)
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                MC.text(L("My week in the mine", "La mia settimana in miniera"), 34, .medium).foregroundStyle(MC.ink)
                MC.text(w.days, 24).foregroundStyle(MC.muted)
            }
            MC.rich(w.strokes == 0 ? L("No strokes this week.", "Nessun colpo questa settimana.")
                    : L("**\(w.percent)% good estimates** out of \(MineBeacon.strokes(w.strokes))",
                        "**\(w.percent)% di stime buone** su \(MineBeacon.strokes(w.strokes))"), 26)
                .foregroundStyle(MC.ink)
            VStack(alignment: .leading, spacing: 0) {
                ForEach([Array(Ore.allCases.prefix(5)), Array(Ore.allCases.suffix(5))], id: \.first) { row in
                    HStack(spacing: 0) {
                        ForEach(row, id: \.self) { ore in
                            let n = w.ores[ore] ?? 0
                            MCSlot(size: 84, count: n) { OreIcon(ore: ore, size: 58).opacity(n > 0 ? 1 : 0.3) }
                        }
                    }
                }
            }
            MC.text(L("Top row, good estimates: Diamond (within 5%) to Coal (within 2×). Bottom row, wrong ones: Cobweb (up to 3× off) to Rotten Flesh (over 10×).",
                      "Sopra le stime buone: dal diamante (entro il 5%) al carbone (entro il doppio). Sotto quelle sbagliate: dalla ragnatela (fino a 3 volte) alla carne marcia (oltre 10)."), 18)
                .foregroundStyle(MC.muted).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 16) {
                MCSlot(size: 84, count: stats.blocks) {
                    if stats.blocks > 0 { OreIcon(ore: .diamante, file: MineIcons.block, size: 60) }
                }
                VStack(alignment: .leading, spacing: 4) {
                    MC.text(L(stats.blocks == 1 ? "1 Block of Diamond" : "\(stats.blocks) Blocks of Diamond",
                              stats.blocks == 1 ? "1 blocco di diamante" : "\(stats.blocks) blocchi di diamante"), 26, .medium)
                        .foregroundStyle(MC.ink)
                    MC.text(vein >= 2 ? L("Best vein this week: \(vein) good in a row", "Filone migliore: \(vein) colpi buoni di fila")
                            : L("9 exact estimates make a block", "9 stime esatte fanno un blocco"), 20)
                        .foregroundStyle(MC.ink)
                }
            }
            Spacer(minLength: 0)
            MC.text("«" + MineShare.comment(w, hits) + "»", 22).foregroundStyle(MC.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(26)
    }

    private func beacon(_ w: MineStats.Week, _ hits: [MineStats.Hit]) -> some View {
        let base = MineShare.richest(stats)
        let have = stats.count(base)
        let piles = MineBeacon.pyramids(have)
        let blocks = have / MineStats.perBlock
        return VStack(spacing: 8) {
            MC.text(L("Surry's Beacon", "Il Faro di Surry"), 28, .medium).foregroundStyle(MC.ink)
            if piles.finished > 0 {
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(0..<min(piles.finished, MineBeacon.behindShown), id: \.self) { k in
                        pyramid(base, placed: MineBeacon.size, size: cell * (0.42 - 0.08 * CGFloat(k))).opacity(0.9 - 0.2 * Double(k))
                    }
                    if piles.finished > MineBeacon.behindShown {
                        MC.text("+\(piles.finished - MineBeacon.behindShown)", 18, .medium).foregroundStyle(MC.muted)
                    }
                }
            }
            VStack(spacing: 0) {
                ZStack {
                    if w.lit {
                        Rectangle().fill(Color(red: 0.72, green: 0.94, blue: 1.0).opacity(0.6)).frame(width: cell * 0.9)
                        Rectangle().fill(Color.white.opacity(0.95)).frame(width: cell * 0.36)
                    }
                }
                .frame(height: w.lit ? 80 : 20)
                if let image = MineIcons.image(MineIcons.beacon) {
                    Image(nsImage: image).interpolation(.none).resizable().scaledToFit().frame(width: cell, height: cell)
                        .saturation(w.lit ? 1 : 0.15).brightness(w.lit ? 0 : -0.3)
                } else {
                    Rectangle().fill(w.lit ? Color(red: 0.72, green: 0.94, blue: 1.0) : MC.grey(0.42)).frame(width: cell, height: cell)
                }
                pyramid(base, placed: piles.building, size: cell)
            }
            MC.rich(L("Pyramid **\(base.ofName)**: \(blocks == 1 ? "1 block" : "\(blocks) blocks")",
                      "Piramide **\(base.ofName)**: \(blocks == 1 ? "1 blocco" : "\(blocks) blocchi")"), 20)
                .foregroundStyle(MC.ink).multilineTextAlignment(.center)
            MC.rich(w.lit ? L("**Lit** this week", "**Acceso** questa settimana")
                    : L("Off: **\(w.percent)%** of the 80% it needs", "Spento: **\(w.percent)%** sull'80% che serve"), 22)
                .foregroundStyle(MC.ink).multilineTextAlignment(.center)
            if stats.beacons > 0 { HStack(spacing: 6) {
                MC.text(L(stats.beacons == 1 ? "1 beacon lit in all" : "\(stats.beacons) beacons lit in all",
                          stats.beacons == 1 ? "1 faro acceso in tutto" : "\(stats.beacons) fari accesi in tutto"), 20)
                    .foregroundStyle(MC.ink)
                ForEach(0..<min(stats.beacons, 6), id: \.self) { _ in MineIconImage(file: MineIcons.beacon, size: 20) }
            } }
            Spacer(minLength: 0)
            VStack(spacing: 6) {
                MC.text("Meme of the week", 16, .medium).foregroundStyle(MC.muted)
                MC.text(MineShare.meme(w, hits), 19).foregroundStyle(MC.ink).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(MC.grey(0.70))
            .bevel(MC.slotEdge, .white, 2)
        }
        .padding(.vertical, 26).padding(.horizontal, 18)
    }

    /// Three levels of 3, 5 and 7 blocks, laid from the bottom, the empty ones as dim slots.
    private func pyramid(_ base: Ore, placed: Int, size: CGFloat) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(zip(MineBeacon.rows, MineBeacon.fill(placed)).enumerated()), id: \.offset) { _, level in
                HStack(spacing: 0) {
                    ForEach(0..<level.0, id: \.self) { i in
                        if i < level.1 {
                            BlockCell(ore: base, size: size)
                        } else {
                            MC.slot.opacity(0.45).frame(width: size, height: size).bevel(MC.grey(0.45), MC.grey(0.85), 1)
                        }
                    }
                }
            }
        }
    }
}
