import SwiftUI

// The mini golf in the dashboard, in the map's style (CampoStyle.swift): the road of its three
// courses, the round of the day as a golf score card, four numbers each with its why next to the map
// of the shots, the leaderboard (the games, the combos, and an online one still to come). The rest
// waits behind three chips that open under the pointer, as in GemsCard. Nothing moves at rest.

extension GolfStats {
    /// Every run of hole in ones (combo and bestCombo are in GolfStats.swift), the longest first
    /// (the latest first among equals), with when its last ace went in: the combos' leaderboard.
    var combos: [(count: Int, end: Double)] {
        var runs: [(count: Int, end: Double)] = []
        var run = 0, end = 0.0
        for g in games {
            if g.sunk && g.shots == 1 {
                run += 1
                end = g.end
            } else {
                if run > 0 { runs.append((run, end)) }
                run = 0
            }
        }
        if run > 0 { runs.append((run, end)) }
        return runs.sorted { ($0.count, $0.end) > ($1.count, $1.end) }
    }

    /// The hole that took the most shots, then the most cushions.
    var hardestHole: GolfRecord? {
        games.filter(\.sunk).max { ($0.shots, $0.totalCushions) < ($1.shots, $1.totalCushions) }
    }

    var fastestGame: GolfRecord? { games.filter(\.sunk).min { $0.seconds < $1.seconds } }

    /// Holes by shots (ace to five or more) and by cushions of the shot that went in (0 to 9 or more).
    var shotMap: [[Int]] {
        var map = Array(repeating: Array(repeating: 0, count: 10), count: 5)
        for g in games where g.sunk { map[min(5, max(1, g.shots)) - 1][min(9, g.cushions)] += 1 }
        return map
    }
}

/// The whole widget: the lawn of the club with the challenge of the day in its corner.
struct MinigolfPlate: View {
    let store: TaskStore?
    let played: Int
    var stats = GolfStats.forDashboard()
    var scrolls = false

    var body: some View {
        let locked = MinigolfCard.isLocked(store, stats)
        let club = CampoNow.shared.engine().isOn(.strongClub)
        CampoPlate(title: "Minigolf",
                   subtitle: locked ? "Il prato del circolo, da sbloccare" : "Il prato del circolo, par 3" + (club ? ", con la mazza forte" : "")) {
            if scrolls {
                ScrollView { MinigolfCard(store: store, played: played, stats: stats).padding(.trailing, 8) }
            } else {
                MinigolfCard(store: store, played: played, stats: stats)
            }
        }
        .overlay(alignment: .topTrailing) {
            if !locked { MinigolfChallenge(stats: stats).padding(.top, 18).padding(.trailing, 18) }
        }
    }
}

/// The challenge of the day, in the plate's corner.
struct MinigolfChallenge: View {
    let stats: GolfStats
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let s = CampoStyle(scheme)
        let done = stats.challengeDoneToday
        let days = stats.challengeStreak
        VStack(alignment: .trailing, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text("Sfida di oggi").font(CampoFont.text(12.5, .semibold)).foregroundStyle(s.muted)
                Text(GolfChallenge.of().text).font(CampoFont.display(15)).foregroundStyle(s.ink)
                CampoState(text: done ? "vinta" : "da fare", color: done ? s.done : s.muted)
            }
            if days > 0 {
                Text((done ? "" : "vinta ieri: ") + "\(days) \(days == 1 ? "giorno" : "giorni") di fila")
                    .font(CampoFont.text(11)).foregroundStyle(s.muted)
            }
        }
    }
}

struct MinigolfCard: View {
    let store: TaskStore?
    /// The holes played in the estimates game: they open the ice and the billiards.
    let played: Int
    var stats = GolfStats.forDashboard()
    @Environment(\.colorScheme) private var scheme
    /// The detail of the chip under the pointer, and the one a click keeps open.
    @State private var hovered: MinigolfDetail?
    @State private var pinned: MinigolfDetail? = MinigolfDetail.debugOpen

    /// Before the dot gives the game away, with no game played yet.
    static func isLocked(_ store: TaskStore?, _ stats: GolfStats) -> Bool {
        !(DashDebug.golf || (store?.golfUnlocked ?? UserDefaults.standard.bool(forKey: "golfUnlocked"))) && stats.games.isEmpty
    }

    var body: some View {
        let s = CampoStyle(scheme)
        let locked = MinigolfCard.isLocked(store, stats)
        VStack(alignment: .leading, spacing: 18) {
            MinigolfRoad(played: played)
            if locked {
                hint(s)
            } else {
                roundCard(s)
                HStack(alignment: .top, spacing: 26) {
                    figures(s).frame(maxWidth: .infinity, alignment: .leading)
                    shotMap(s).frame(width: 440)
                }
                leaderboard(s)
            }
            details(s, locked: locked)
        }
    }

    // MARK: - locked

    private func hint(_ s: CampoStyle) -> some View {
        let clicks = dotClicks
        return HStack(spacing: 14) {
            CampoLock(size: 24)
            VStack(alignment: .leading, spacing: 5) {
                Text("Nel pallino verde di «in corso» si nasconde qualcosa.").font(CampoFont.display(16)).foregroundStyle(s.ink)
                Text("Clic finora: \(clicks) di \(TaskStore.golfClicks). A \(TaskStore.golfClicks) si apre il minigolf.")
                    .font(CampoFont.text(11.5)).foregroundStyle(s.muted)
                Text("In una raffica senza fermarti, a 8 e a 69 clic c'è una sorpresa: torna ogni volta che ricominci.")
                    .font(CampoFont.text(11.5)).foregroundStyle(s.muted)
                CampoBar(share: Double(clicks) / Double(TaskStore.golfClicks)).frame(maxWidth: 280)
            }
        }
    }

    // MARK: - the round of the day

    /// Today's round as a golf score card: the cushions each hole asks for, the obstacles from hole
    /// 6, the shots with the golf's marks (a dash for a ball left alone), the cushions of the shot
    /// that went in, the hole to play next lit, and the score against par of the holes made.
    private func roundCard(_ s: CampoStyle) -> some View {
        let card = stats.round()
        let next = card.nextHole
        return VStack(alignment: .leading, spacing: 7) {
            CampoScoreCard {
                HStack(spacing: 0) {
                    Text("GIRO DI OGGI").frame(width: 92, alignment: .leading).padding(.leading, 10)
                    ForEach(1...GolfRound.holes, id: \.self) { Text("\($0)").frame(maxWidth: .infinity) }
                    Text("SUL PAR").frame(width: 76)
                }
            } rows: {
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        row("Chieste", height: 24, next: next, s) { i in
                            // From hole 10 the cushions are exact: "=3".
                            Text(card.needs.indices.contains(i) ? (GolfRound.exact(hole: i + 1) ? "=" : "") + "\(card.needs[i])" : "–")
                                .font(CampoFont.display(13)).foregroundStyle(s.ink)
                        }
                        Rectangle().fill(s.line).frame(height: 1)
                        row("Ostacoli", height: 16, next: next, s) { i in
                            HStack(spacing: 2) {
                                ForEach(0..<GolfRound.obstacles(hole: i + 1), id: \.self) { _ in
                                    Circle().fill(s.ink.opacity(0.55)).frame(width: 4.5, height: 4.5)
                                }
                            }
                        }
                        Rectangle().fill(s.line).frame(height: 1)
                        row("Tiri", height: 34, next: next, s) { i in
                            if i < card.shots.count {
                                if card.shots[i] > 0 { CampoShots(shots: card.shots[i]) }
                                else { Text("–").font(CampoFont.display(14)).foregroundStyle(s.todo) }
                            }
                        }
                        Rectangle().fill(s.line).frame(height: 1)
                        row("Sponde", height: 22, next: next, s) { i in
                            if i < card.shots.count, card.shots[i] > 0 {
                                // Off an exact hole's number: red, minus 50 points a cushion.
                                Text("\(card.cushions[i])").font(CampoFont.display(12, .semibold))
                                    .foregroundStyle(card.offBy(hole: i + 1) > 0 ? s.flag : s.muted)
                            }
                        }
                    }
                    Text(card.holesMade == 0 ? "–" : CampoData.signed(card.overPar, par: true))
                        .font(CampoFont.display(22)).foregroundStyle(card.overPar < 0 && card.holesMade > 0 ? s.done : s.ink)
                        .frame(width: 76).frame(maxHeight: .infinity)
                        .overlay(alignment: .leading) { Rectangle().fill(s.line).frame(width: 1) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            (Text(roundLine(card) + " ").font(CampoFont.text(12, .semibold)).foregroundStyle(s.ink)
             + Text("Cerchio: sotto il par (due: ace). Quadrato: sopra. Trattino: pallina lasciata lì. Dalla buca 6 la palla parte a caso. Dalla 10 la palla entra sempre, ma le sponde vanno fatte esatte (=): ogni sponda in più o in meno vale −\(GolfRound.pointsPerCushionOff) punti, e la buca sbagliata è in rosso.")
                .font(CampoFont.text(12)).foregroundStyle(s.muted))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Where the round stands, in a sentence: the hole to play and what it asks, or the score at the end.
    private func roundLine(_ card: GolfRoundCard) -> String {
        let lost = card.pointsLost > 0 ? " Sponde sbagliate: −\(card.pointsLost) punti." : ""
        guard let next = card.nextHole else {
            return "Giro finito: \(CampoData.signed(card.overPar, par: true)) sul par, \(card.holesMade) buche fatte su \(GolfRound.holes).\(lost) \(quip(card.overPar, card.holesMade)) Domani c'è un giro nuovo."
        }
        let need = card.needs.indices.contains(next - 1) ? card.needs[next - 1] : 0, blocks = GolfRound.obstacles(hole: next)
        let exact = GolfRound.exact(hole: next)
        let asks = (need == 0 ? (exact ? "va dritta, senza sponde" : "nessuna sponda chiesta")
                    : "chiede \(Golf.cushions(need, exact: exact))")
            + (blocks == 0 ? "" : ", \(blocks) \(blocks == 1 ? "ostacolo" : "ostacoli")")
        if card.shots.isEmpty { return "Il giro di oggi parte dalla buca 1: \(asks)." }
        let score = card.holesMade == 0 ? "Ancora nessuna buca fatta" : "\(CampoData.signed(card.overPar, par: true)) sul par con \(card.holesMade) buche fatte"
        return "\(score) su \(card.shots.count) \(card.shots.count == 1 ? "giocata" : "giocate").\(lost) Ora la buca \(next): \(asks)."
    }

    private func row<Cell: View>(_ label: String, height: CGFloat, next: Int?, _ s: CampoStyle,
                                 @ViewBuilder cell: @escaping (Int) -> Cell) -> some View {
        HStack(spacing: 0) {
            Text(label).font(CampoFont.text(12, .semibold)).foregroundStyle(s.muted)
                .frame(width: 92, alignment: .leading).padding(.leading, 10)
            ForEach(0..<GolfRound.holes, id: \.self) { i in
                // Color.clear keeps the width of a hole not played yet, whose cell is empty.
                ZStack { Color.clear; cell(i) }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(next == i + 1 ? s.flag.opacity(0.12) : .clear)
                    .overlay(alignment: .leading) { Rectangle().fill(s.line).frame(width: 1) }
            }
        }
        .frame(height: height)
    }

    /// A line on the score, light: Augusta's record when it is beaten.
    private func quip(_ toPar: Int, _ holes: Int) -> String {
        guard holes > 0 else { return "" }
        if toPar <= -18 { return "Tiger ad Augusta, nel 1997, chiuse a −18 in quattro giri." }
        if toPar < 0 { return "Sotto il par: il prato ti vuole bene." }
        if toPar == 0 { return "In par, come da cartellino." }
        return "Sopra il par: oggi il prato è in salita."
    }

    // MARK: - numbers and the map of the shots

    private func figures(_ s: CampoStyle) -> some View {
        let holes = stats.holes
        let combo = stats.combo
        let cushions = holes == 0 ? 0 : Double(stats.games.filter(\.sunk).reduce(0) { $0 + $1.cushions }) / Double(holes)
        return Grid(alignment: .topLeading, horizontalSpacing: 22, verticalSpacing: 16) {
            GridRow {
                MinigolfFigure(value: grouped(holes), label: holes == 1 ? "buca" : "buche",
                               why: "in \(grouped(stats.games.count)) partite e \(grouped(stats.shots)) tiri")
                MinigolfFigure(value: holes == 0 ? "–" : "\(CampoData.percent(Double(stats.aces) / Double(holes)))%", label: "ace",
                               why: "\(grouped(stats.aces)) \(stats.aces == 1 ? "buca" : "buche") su \(grouped(holes)) al primo tiro")
            }
            GridRow {
                MinigolfFigure(value: "\(stats.bestCombo)", label: "ace di fila",
                               why: "la combo record; " + (combo > 0 ? "ora sei a \(combo)" : "riparte dal prossimo ace"),
                               accent: combo > 0 && combo == stats.bestCombo ? s.done : nil)
                MinigolfFigure(value: holes == 0 ? "–" : decimal(cushions), label: "sponde a buca",
                               why: "di media nel tiro che entra; il record è \(stats.bestCushions)")
            }
        }
    }

    /// The holes by shots and cushions: where the game really goes.
    private func shotMap(_ s: CampoStyle) -> some View {
        let map = stats.shotMap
        let top = map.flatMap { $0 }.max() ?? 0
        let rows = ["Ace", "Birdie", "Par", "Bogey", "Doppio"]
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("La mappa dei colpi").font(CampoFont.display(16)).foregroundStyle(s.ink)
                Text("buche per tiri e sponde").font(CampoFont.text(11.5)).foregroundStyle(s.muted)
            }
            Grid(horizontalSpacing: 3, verticalSpacing: 3) {
                GridRow {
                    Text("sponde").font(CampoFont.text(10.5)).foregroundStyle(s.muted).gridColumnAlignment(.leading)
                    ForEach(0..<10, id: \.self) { c in
                        Text(c == 9 ? "9+" : "\(c)").font(CampoFont.display(11, .semibold)).foregroundStyle(s.muted)
                            .frame(maxWidth: .infinity)
                    }
                }
                ForEach(0..<5, id: \.self) { r in
                    GridRow {
                        Text(rows[r]).font(CampoFont.text(11.5, .semibold)).foregroundStyle(s.ink)
                            .frame(width: 54, alignment: .leading)
                        ForEach(0..<10, id: \.self) { c in heatCell(map[r][c], top: top, s) }
                    }
                }
            }
            Text(signature(map, top: top, rows: rows)).font(CampoFont.text(11.5)).foregroundStyle(s.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func heatCell(_ n: Int, top: Int, _ s: CampoStyle) -> some View {
        let share = top == 0 ? 0 : Double(n) / Double(top)
        let fill: Color = n == 0 ? s.ink.opacity(0.06) : n == top ? s.flag
            : share <= 1.0 / 3 ? s.lane.opacity(0.35) : share <= 2.0 / 3 ? s.lane.opacity(0.7) : s.lane
        return RoundedRectangle(cornerRadius: 3, style: .continuous).fill(fill)
            .frame(height: 20)
            .overlay {
                if n > 0 {
                    Text("\(n)").font(CampoFont.display(11.5))
                        .foregroundStyle(share > 1.0 / 3 ? s.onLane : s.ink)
                }
            }
    }

    /// "Il tuo colpo: ace con 3 o 5 sponde, 5 volte ciascuno."
    private func signature(_ map: [[Int]], top: Int, rows: [String]) -> String {
        guard top > 0 else { return "Si colora a ogni buca: più è scura, più colpi così." }
        let cells = (0..<5).flatMap { r in (0..<10).filter { map[r][$0] == top }.map { (r, $0) } }
        let row = cells[0].0
        let same = cells.filter { $0.0 == row }.map { $0.1 == 9 ? "9 o più" : "\($0.1)" }
        let times = top == 1 ? "1 volta" : "\(top) volte"
        let one = same.count == 1 && same[0] == "1"
        return "Il tuo colpo: \(rows[row].lowercased()) con \(same.joined(separator: " o ")) \(one ? "sponda" : "sponde"), \(times)\(same.count > 1 ? " ciascuno" : "")."
    }

    // MARK: - the leaderboard

    private func leaderboard(_ s: CampoStyle) -> some View {
        HStack(alignment: .top, spacing: 26) {
            board("Le partite", "per punti", s) {
                let best = stats.bestGames.prefix(3)
                if best.isEmpty { empty("La prima buca apre la classifica.", s) }
                ForEach(Array(best.enumerated()), id: \.offset) { i, g in
                    place(i) {
                        CampoShots(shots: g.shots)
                        Text("\(g.cushions) \(g.cushions == 1 ? "sponda" : "sponde")").font(CampoFont.display(14)).foregroundStyle(s.ink)
                        Text(day(g.end)).font(CampoFont.text(11)).foregroundStyle(s.muted)
                        Spacer(minLength: 4)
                        Text(grouped(g.points)).font(CampoFont.display(15)).foregroundStyle(s.ink)
                    }
                }
            }
            board("Le combo", "ace di fila", s) {
                let best = stats.combos.filter { $0.count > 1 }.prefix(3)
                if best.isEmpty { empty("Due ace di fila aprono la classifica.", s) }
                ForEach(Array(best.enumerated()), id: \.offset) { i, c in
                    place(i) {
                        Text("\(c.count) di fila").font(CampoFont.display(15)).foregroundStyle(s.ink)
                        Spacer(minLength: 4)
                        Text("fino al " + day(c.end)).font(CampoFont.text(11)).foregroundStyle(s.muted)
                    }
                }
            }
            board("Online", "con gli altri giocatori", s) {
                place(0) {
                    Text("Tu").font(CampoFont.display(15)).foregroundStyle(s.ink)
                    Text("per ora sei primo: giochi solo tu").font(CampoFont.text(11)).foregroundStyle(s.muted).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(grouped(stats.bestPoints)).font(CampoFont.display(15)).foregroundStyle(s.ink)
                }
                VStack(spacing: 0) {
                    ForEach(1..<3, id: \.self) { i in
                        place(i) {
                            Capsule().fill(s.ink.opacity(0.12)).frame(width: i == 1 ? 92 : 70, height: 9)
                            Spacer(minLength: 4)
                            Text("???").font(CampoFont.display(15)).foregroundStyle(s.todo)
                        }
                    }
                }
                .overlay(alignment: .trailing) {
                    CampoPlaque(title: "Coming soon", how: "la classifica online", earned: true)
                        .fixedSize()
                        .rotationEffect(.degrees(-4))
                        .padding(.trailing, 30)
                }
            }
        }
    }

    private func board<Rows: View>(_ title: String, _ what: String, _ s: CampoStyle, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(title).font(CampoFont.display(16)).foregroundStyle(s.ink)
                Text(what).font(CampoFont.text(11.5)).foregroundStyle(s.muted)
            }
            .padding(.bottom, 6)
            rows()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A place on a board: the badge, gold for the first, and a thin line above.
    private func place<Content: View>(_ i: Int, @ViewBuilder content: () -> Content) -> some View {
        let s = CampoStyle(scheme)
        return HStack(spacing: 8) {
            CampoBadge(number: i + 1, color: i == 0 ? s.flag : s.done)
            content()
        }
        .frame(height: 30)
        .overlay(alignment: .top) { Rectangle().fill(s.line).frame(height: 1) }
    }

    private func empty(_ text: String, _ s: CampoStyle) -> some View {
        Text(text).font(CampoFont.text(12)).foregroundStyle(s.muted)
            .frame(height: 30)
            .overlay(alignment: .top) { Rectangle().fill(s.line).frame(height: 1) }
    }

    // MARK: - the chips

    /// The chips and, under them, the detail open: instant, no animation.
    private func details(_ s: CampoStyle, locked: Bool) -> some View {
        let open = hovered ?? pinned
        let shown = MinigolfDetail.allCases.filter { !locked || $0 != .records }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ForEach(shown) { d in chip(d, open: open == d, s) }
                Spacer(minLength: 0)
            }
            if let d = open, shown.contains(d) {
                panel(d, s)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(s.lift))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(s.line, lineWidth: 1))
            }
        }
        .contentShape(Rectangle())
        .onHover { inside in if !inside { hovered = nil } }
        .transaction { $0.animation = nil }
    }

    /// A chip that stands up from the lawn, with its edge under it; the open one is the lane's green.
    private func chip(_ d: MinigolfDetail, open: Bool, _ s: CampoStyle) -> some View {
        let label = label(d)
        return Button { pinned = pinned == d ? nil : d } label: {
            Text(label).font(CampoFont.text(12.5, .semibold)).lineLimit(1)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .foregroundStyle(open ? s.onLane : s.ink)
                .background {
                    ZStack {
                        Capsule().fill(open ? s.laneDeep : s.edge).offset(y: 2.5)
                        Capsule().fill(open ? s.lane : s.lift)
                    }
                }
                .overlay(Capsule().strokeBorder(pinned == d ? s.flag : open ? s.laneDeep : s.edge, lineWidth: pinned == d ? 1.5 : 1))
                .padding(.bottom, 2.5)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { inside in if inside { hovered = d } }
        .help(pinned == d ? "Clic: chiudi" : "Clic: tienilo aperto")
        .accessibilityLabel(label)
        .accessibilityHint("Si apre passandoci sopra; un clic lo tiene aperto")
    }

    private func label(_ d: MinigolfDetail) -> String {
        switch d {
        case .records: return "Record"
        case .achievements:
            let all = achievements
            return "Traguardi \(all.filter(\.earned).count) di \(all.count)"
        case .courses: return "I campi"
        }
    }

    @ViewBuilder
    private func panel(_ d: MinigolfDetail, _ s: CampoStyle) -> some View {
        switch d {
        case .records: records(s)
        case .achievements:
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 10)], spacing: 10) {
                ForEach(achievements) { a in CampoPlaque(title: a.title, how: a.how, earned: a.earned) }
            }
        case .courses: courses(s)
        }
    }

    /// The records worth a laugh: the points, the hardest and the fastest hole, the streak, the near misses.
    private func records(_ s: CampoStyle) -> some View {
        let hard = stats.hardestHole, fast = stats.fastestGame
        return VStack(alignment: .leading, spacing: 14) {
          HStack(alignment: .top, spacing: 22) {
            MinigolfFigure(value: grouped(stats.points), label: "punti",
                           why: "la partita migliore \(grouped(stats.bestPoints)); 100 a buca, +50 a sponda, ×2 al primo tiro")
            MinigolfFigure(value: hard.map { "\($0.shots)" } ?? "–", label: hard?.shots == 1 ? "tiro" : "tiri",
                           why: hard.map { "la buca più sofferta: \($0.totalCushions) sponde e \(seconds($0.seconds)), il \(day($0.end))" } ?? "nessuna buca ancora")
            MinigolfFigure(value: fast.map { seconds($0.seconds, short: true) } ?? "–", label: "la più veloce",
                           why: fast.map { "dal primo tiro alla buca, il \(day($0.end))" } ?? "nessuna buca ancora")
            MinigolfFigure(value: "\(stats.bestStreak)", label: "di fila",
                           why: "la serie record di buche senza lasciare la pallina; ora \(stats.streak)")
            MinigolfFigure(value: grouped(stats.nearMisses), label: "quasi buche", why: "palline passate a un soffio dalla buca")
          }
          dotFigures(s)
        }
    }

    /// The dot's clicks: in all, in this sitting, and the longest run without stopping.
    private func dotFigures(_ s: CampoStyle) -> some View {
        HStack(alignment: .top, spacing: 22) {
            MinigolfFigure(value: grouped(dotClicks), label: "clic sul pallino", why: "in tutto, da sempre")
            MinigolfFigure(value: grouped(store?.dotSession ?? 0), label: "in questa sessione", why: "da quando hai aperto TaskETA")
            MinigolfFigure(value: grouped(store?.dotBestRun ?? UserDefaults.standard.integer(forKey: "dotBestRun")), label: "raffica record",
                           why: "clic senza fermarti più di \(String(format: "%.1f", TaskStore.runGap).replacingOccurrences(of: ".", with: ",")) secondi: a 8, 69 e 101 nella stessa raffica tornano le sorprese, ogni volta")
        }
    }

    private func courses(_ s: CampoStyle) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(CampoMinigolf.allCases, id: \.self) { c in
                (Text(c.name + ": ").font(CampoFont.text(12, .semibold)).foregroundStyle(s.ink)
                 + Text(c.need == 0 ? c.what : "\(c.what) Si apre a \(grouped(c.need)) buche fatte.").font(CampoFont.text(12)).foregroundStyle(s.muted))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Buche fatte: ogni task con la stima di Claude, anche un bogey. Le conta il gioco delle stime, non il minigolf. La mazza forte, potere della buca 4, tira più lungo su tutti i campi.")
                .font(CampoFont.text(12)).foregroundStyle(s.muted).fixedSize(horizontal: false, vertical: true)
            Text("In arrivo: il biliardo diventa un gioco dentro il gioco, al bar della mappa.")
                .font(CampoFont.text(12, .semibold)).foregroundStyle(s.ink)
        }
    }

    // MARK: - helpers

    private var dotClicks: Int { store?.dotClicks ?? UserDefaults.standard.integer(forKey: "dotClicks") }

    private var achievements: [GolfAchievement] {
        // "scorrimento": the slide along "in corso" of v2.3, the shortcut before the keys.
        let byKeys = ["tasti", "scorrimento"].contains(UserDefaults.standard.string(forKey: "golfUnlockedBy") ?? "")
        return stats.achievements(dotClicks: dotClicks, unlocked: !MinigolfCard.isLocked(store, stats), unlockedByKeys: byKeys)
    }

    private func day(_ time: Double) -> String {
        Date(timeIntervalSince1970: time).formatted(.dateTime.day().month(.twoDigits).hour().minute().locale(Locale(identifier: "it_IT")))
    }

    /// "68 secondi", or "0,4 s" when short.
    private func seconds(_ t: Double, short: Bool = false) -> String {
        if short { return t < 10 ? "\(decimal(t)) s" : clock(t) }
        let n = safeInt(t.rounded())
        return n < 600 ? "\(n) \(n == 1 ? "secondo" : "secondi")" : clock(t)
    }

    private func grouped(_ n: Int) -> String { CampoData.grouped(n) }
}

/// A number on the lawn: big, with its name beside it and its why under it. No paper behind.
struct MinigolfFigure: View {
    let value: String
    let label: String
    let why: String
    var accent: Color?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let s = CampoStyle(scheme)
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(value).font(CampoFont.display(28)).foregroundStyle(accent ?? s.ink).lineLimit(1)
                Text(label).font(CampoFont.display(15, .semibold)).foregroundStyle(s.ink).lineLimit(1)
            }
            Text(why).font(CampoFont.text(11.5)).foregroundStyle(s.muted).lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// The three courses as a road, as on the map: the lawn, the ice, the billiards, joined by the
/// fairway; the ball sits where the holes played are on the way to the next one.
struct MinigolfRoad: View {
    let played: Int
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let s = CampoStyle(scheme)
        let ice = CampoMinigolf.ghiaccio.need, pool = CampoMinigolf.biliardo.need
        let first = min(1, Double(played) / Double(ice))
        let second = played < ice ? 0 : min(1, Double(played - ice) / Double(pool - ice))
        let here = GolfRules.current().field
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                CampoCourseDrawing(course: .prato, open: true)
                lane(first, ball: played < ice, s)
                CampoCourseDrawing(course: .ghiaccio, open: played >= ice)
                lane(second, ball: played >= ice && played < pool, s)
                CampoCourseDrawing(course: .biliardo, open: played >= pool)
            }
            ZStack {
                stop(.prato, here: here, s).frame(maxWidth: .infinity, alignment: .leading)
                stop(.ghiaccio, here: here, s).frame(maxWidth: .infinity, alignment: .center)
                stop(.biliardo, here: here, s).frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, 8)
        }
    }

    private func stop(_ course: CampoMinigolf, here: CampoMinigolf, _ s: CampoStyle) -> some View {
        let open = played >= course.need
        let align: HorizontalAlignment = course == .prato ? .leading : course == .ghiaccio ? .center : .trailing
        return VStack(alignment: align, spacing: 1) {
            Text(course.name).font(CampoFont.display(16)).foregroundStyle(s.ink)
            if open {
                Text(course == here ? "si gioca qui" : "aperto").font(CampoFont.text(11.5, .semibold)).foregroundStyle(s.done)
            } else {
                (Text("tra \(CampoData.grouped(course.need - played)) buche fatte").font(CampoFont.text(11.5, .semibold)).foregroundStyle(course.need - played <= 25 ? s.ink : s.muted)
                 + Text(" (\(CampoData.grouped(played)) di \(CampoData.grouped(course.need)))").font(CampoFont.text(11)).foregroundStyle(s.muted))
            }
        }
        .multilineTextAlignment(course == .prato ? .leading : course == .ghiaccio ? .center : .trailing)
    }

    /// The fairway between two courses: green as far as the holes played, the ball at that point.
    private func lane(_ share: Double, ball: Bool, _ s: CampoStyle) -> some View {
        Canvas { ctx, size in
            let mid = size.height / 2
            let outer = CGRect(x: 0, y: mid - 8, width: size.width, height: 16)
            ctx.fill(Path(roundedRect: outer, cornerRadius: 8), with: .color(s.laneEdge))
            let inner = outer.insetBy(dx: 3, dy: 3)
            ctx.fill(Path(roundedRect: inner, cornerRadius: 5), with: .color(s.laneOff))
            if share > 0 {
                let w = max(10, inner.width * share)
                ctx.fill(Path(roundedRect: CGRect(x: inner.minX, y: inner.minY, width: w, height: inner.height), cornerRadius: 5), with: .color(s.lane))
            }
            if ball {
                let x = min(inner.maxX - 6, max(inner.minX + 6, inner.minX + inner.width * share))
                let r = CGRect(x: x - 5.5, y: mid - 5.5, width: 11, height: 11)
                ctx.fill(Path(ellipseIn: r), with: .color(s.ball))
                ctx.stroke(Path(ellipseIn: r), with: .color(s.ink), lineWidth: 1.2)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 64)
        .accessibilityHidden(true)
    }
}

/// The mini golf as a widget: the whole card (scrolling inside), or a line with the next course
/// and the challenge of the day.
struct MinigolfWidget: View {
    let store: TaskStore?
    let played: Int
    let size: WidgetSize

    var body: some View {
        let stats = GolfStats.forDashboard()
        if size.height >= 2 {
            MinigolfPlate(store: store, played: played, stats: stats, scrolls: !DashDebug.snapshot)
        } else {
            let locked = MinigolfCard.isLocked(store, stats)
            let clicks = store?.dotClicks ?? UserDefaults.standard.integer(forKey: "dotClicks")
            let next = CampoMinigolf.allCases.first { played < $0.need }
            CampoPlate(title: "Minigolf",
                       subtitle: locked ? "da sbloccare: clic finora \(clicks) di \(TaskStore.golfClicks)"
                           : "\(CampoData.grouped(stats.holes)) buche, \(CampoData.grouped(stats.points)) punti, combo record \(stats.bestCombo)",
                       compact: true) {
                MinigolfLine(text: locked ? "Nel pallino verde di «in corso» si nasconde qualcosa."
                             : roundText(stats.round()) + (next.map { " \($0.name) tra \(CampoData.grouped($0.need - played)) buche fatte." } ?? ""))
            }
        }
    }
}

/// "Giro di oggi: buca 7 di 18, −3 sul par."
private func roundText(_ card: GolfRoundCard) -> String {
    guard let next = card.nextHole else { return "Giro di oggi finito: \(CampoData.signed(card.overPar, par: true)) sul par." }
    return "Giro di oggi: buca \(next) di \(GolfRound.holes)" + (card.holesMade == 0 ? "." : ", \(CampoData.signed(card.overPar, par: true)) sul par.")
}

/// The line of a small game widget, in the map's face.
struct MinigolfLine: View {
    let text: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(text).font(CampoFont.text(12)).foregroundStyle(CampoStyle(scheme).muted).lineLimit(2)
    }
}

/// What the card keeps behind a chip.
enum MinigolfDetail: String, CaseIterable, Identifiable {
    case records, achievements, courses
    var id: String { rawValue }

    /// For a snapshot: TASKETA_DEBUG_DASH with "golf-" and a detail's name opens it (golf-records…).
    static var debugOpen: MinigolfDetail? {
        DashDebug.flags.lazy.compactMap { $0.hasPrefix("golf-") ? MinigolfDetail(rawValue: String($0.dropFirst(5))) : nil }.first
    }
}

private extension CampoStyle {
    /// A surface raised from the lawn: the open detail and the chips. At night lighter than the
    /// lawn, not darker, so it does not read as a hole.
    var lift: Color { dark ? Color(red: 0x26 / 255, green: 0x42 / 255, blue: 0x2f / 255) : plate }
    /// The edge under a chip.
    var edge: Color { dark ? Color(red: 0x12 / 255, green: 0x22 / 255, blue: 0x18 / 255) : Color(red: 0xa9 / 255, green: 0xc2 / 255, blue: 0x99 / 255) }
    var laneDeep: Color { Color(red: 0x2a / 255, green: 0x63 / 255, blue: 0x37 / 255) }
}
