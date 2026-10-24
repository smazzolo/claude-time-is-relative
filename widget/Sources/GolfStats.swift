import Foundation

// The mini golf's history and its game layer: every game is kept (the last 500), and from them the
// streaks, the par of each hole, the points, the challenge of the day and the achievements. All in
// the app's own preferences, nothing leaves the Mac.

/// One game: from the first pull of the dot until the ball drops in, or is left alone.
struct GolfRecord: Codable, Equatable {
    var start: Double
    var end: Double
    var shots: Int
    var sunk: Bool
    /// Cushions of the shot that went in.
    var cushions: Int
    /// Cushions of all the game's shots.
    var totalCushions: Int
    var nearMisses: Int
    var points: Int

    var seconds: Double { max(0, end - start) }
}

/// What a hole is worth against par 3.
enum GolfPar {
    static let par = 3

    static func label(shots: Int) -> String {
        switch shots {
        case 1: return "Ace"
        case 2: return "Birdie"
        case 3: return "Par"
        case 4: return "Bogey"
        default: return "Doppio bogey"
        }
    }

    /// 100 for a hole, 50 more per cushion, doubled for an ace, 25 per hole of the streak before it.
    static func points(shots: Int, cushions: Int, streakBefore: Int) -> Int {
        (100 + 50 * cushions) * (shots == 1 ? 2 : 1) + 25 * streakBefore
    }
}

/// The challenge of the day: one of these, the same all day.
enum GolfChallenge: Int, CaseIterable {
    case bank2, twoShots, ace, oneCushion, fast, streak3

    var text: String {
        switch self {
        case .bank2: return "buca con almeno 2 sponde"
        case .twoShots: return "buca in 2 tiri esatti"
        case .ace: return "hole in one"
        case .oneCushion: return "buca con 1 sponda esatta"
        case .fast: return "buca in meno di 10 secondi"
        case .streak3: return "3 buche di fila"
        }
    }

    static func of(_ date: Date = Date()) -> GolfChallenge {
        let day = Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0
        return allCases[day % allCases.count]
    }

    func isMet(by game: GolfRecord, streak: Int) -> Bool {
        guard game.sunk else { return false }
        switch self {
        case .bank2: return game.cushions >= 2
        case .twoShots: return game.shots == 2
        case .ace: return game.shots == 1
        case .oneCushion: return game.cushions == 1
        case .fast: return game.seconds < 10
        case .streak3: return streak >= 3
        }
    }
}

/// The outcome of a finished game, for the sticker.
struct GolfResult: Equatable {
    var record: GolfRecord
    var par: String
    var streak: Int
    var newCushionRecord: Bool
    var challengeDone: Bool
}

struct GolfAchievement: Identifiable {
    let id: String
    let emoji: String
    let title: String
    let how: String
    let earned: Bool
}

/// The history, kept in the app's preferences.
struct GolfStats {
    var games: [GolfRecord] = []
    /// Days (yyyy-MM-dd) the challenge was met.
    var challengeDays: [String] = []

    private static let gamesKey = "golfGames"
    private static let daysKey = "golfChallengeDays"

    /// What the dashboard shows: the saved games, or the sample ones with TASKETA_DEBUG_GOLF.
    static func forDashboard() -> GolfStats { DashDebug.golf ? sample() : load() }

    static func load(_ defaults: UserDefaults = .standard) -> GolfStats {
        var stats = GolfStats()
        if let data = defaults.data(forKey: gamesKey),
           let games = try? JSONDecoder().decode([GolfRecord].self, from: data) {
            stats.games = games
        }
        stats.challengeDays = defaults.stringArray(forKey: daysKey) ?? []
        return stats
    }

    func save(_ defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(Array(games.suffix(500))) { defaults.set(data, forKey: GolfStats.gamesKey) }
        defaults.set(Array(challengeDays.suffix(400)), forKey: GolfStats.daysKey)
    }

    static func dayKey(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    // MARK: - figures

    var holes: Int { games.filter(\.sunk).count }
    var aces: Int { games.filter { $0.sunk && $0.shots == 1 }.count }
    var shots: Int { games.reduce(0) { $0 + $1.shots } }
    var points: Int { games.reduce(0) { $0 + $1.points } }
    var nearMisses: Int { games.reduce(0) { $0 + $1.nearMisses } }
    var totalCushions: Int { games.reduce(0) { $0 + $1.totalCushions } }
    var bestCushions: Int { games.filter(\.sunk).map(\.cushions).max() ?? 0 }
    var bestPoints: Int { games.map(\.points).max() ?? 0 }
    var fastestHole: Double? { games.filter(\.sunk).map(\.seconds).min() }
    var shotsPerHole: Double? { holes == 0 ? nil : Double(games.filter(\.sunk).reduce(0) { $0 + $1.shots }) / Double(holes) }

    /// Holes in a row at the end of the history, and the longest run ever.
    var streak: Int { games.reversed().prefix { $0.sunk }.count }
    var bestStreak: Int {
        var best = 0, run = 0
        for g in games {
            run = g.sunk ? run + 1 : 0
            best = max(best, run)
        }
        return best
    }

    /// Days in a row, up to today or yesterday, with the challenge met.
    var challengeStreak: Int {
        let done = Set(challengeDays)
        var day = Date()
        if !done.contains(GolfStats.dayKey(day)) { day = day.addingTimeInterval(-86400) }
        var n = 0
        while done.contains(GolfStats.dayKey(day)) {
            n += 1
            day = day.addingTimeInterval(-86400)
        }
        return n
    }

    var challengeDoneToday: Bool { challengeDays.contains(GolfStats.dayKey(Date())) }

    /// Holes by par label, in order: Ace, Birdie, Par, Bogey, Doppio bogey.
    var parCounts: [(label: String, count: Int)] {
        let sunk = games.filter(\.sunk)
        return (1...5).map { shots in
            (GolfPar.label(shots: shots), sunk.filter { shots == 5 ? $0.shots >= 5 : $0.shots == shots }.count)
        }
    }

    var bestGames: [GolfRecord] {
        Array(games.filter(\.sunk).sorted { ($0.points, -$0.shots) > ($1.points, -$1.shots) }.prefix(5))
    }

    // MARK: - a game ends

    /// Adds the game and says what it was worth.
    mutating func finish(start: Double, end: Double, shots: Int, sunk: Bool, cushions: Int,
                         totalCushions: Int, nearMisses: Int) -> GolfResult {
        let before = streak
        let oldBest = bestCushions
        var game = GolfRecord(start: start, end: end, shots: shots, sunk: sunk, cushions: sunk ? cushions : 0,
                              totalCushions: totalCushions, nearMisses: nearMisses, points: 0)
        if sunk { game.points = GolfPar.points(shots: shots, cushions: cushions, streakBefore: before) }
        games.append(game)
        let now = streak
        let today = GolfStats.dayKey(Date(timeIntervalSince1970: end))
        var challengeDone = false
        if !challengeDays.contains(today), GolfChallenge.of(Date(timeIntervalSince1970: end)).isMet(by: game, streak: now) {
            challengeDays.append(today)
            challengeDone = true
        }
        return GolfResult(record: game, par: GolfPar.label(shots: shots), streak: now,
                          newCushionRecord: sunk && cushions > oldBest && cushions > 0, challengeDone: challengeDone)
    }

    /// A few games, for snapshots and tests (TASKETA_DEBUG_GOLF shows them in the dashboard).
    static func sample(now: Double = Date().timeIntervalSince1970) -> GolfStats {
        var s = GolfStats()
        let games: [(shots: Int, sunk: Bool, cushions: Int, near: Int)] = [
            (3, true, 0, 1), (1, true, 0, 0), (2, true, 1, 2), (4, false, 0, 1), (2, true, 3, 0), (1, true, 2, 1), (3, true, 0, 0),
        ]
        for (i, g) in games.enumerated() {
            let start = now - Double(games.count - i) * 600
            _ = s.finish(start: start, end: start + 6 + Double(g.shots) * 4, shots: g.shots, sunk: g.sunk,
                         cushions: g.cushions, totalCushions: g.cushions + 1, nearMisses: g.near)
        }
        return s
    }

    // MARK: - achievements

    func achievements(dotClicks: Int, unlocked: Bool, unlockedByKeys: Bool) -> [GolfAchievement] {
        [
            GolfAchievement(id: "curious", emoji: "🟢", title: "Curioso", how: "8 clic sul pallino", earned: dotClicks >= 8),
            GolfAchievement(id: "nice", emoji: "😏", title: "Nice", how: "69 clic sul pallino", earned: dotClicks >= 69),
            GolfAchievement(id: "unlocked", emoji: "🔓", title: "Sbloccato", how: "apri il minigolf", earned: unlocked),
            GolfAchievement(id: "slide", emoji: "⌨️", title: "Scorciatoia", how: "scopri l'altra strada", earned: unlockedByKeys),
            GolfAchievement(id: "first", emoji: "⛳", title: "Prima buca", how: "fai una buca", earned: holes >= 1),
            GolfAchievement(id: "ace", emoji: "🎯", title: "Ace", how: "buca al primo tiro", earned: aces >= 1),
            GolfAchievement(id: "bank", emoji: "🎱", title: "Di sponda", how: "buca con una sponda", earned: bestCushions >= 1),
            GolfAchievement(id: "billiard", emoji: "🔥", title: "Biliardo", how: "buca con 3 sponde", earned: bestCushions >= 3),
            GolfAchievement(id: "streak3", emoji: "🔁", title: "Serie da 3", how: "3 buche di fila", earned: bestStreak >= 3),
            GolfAchievement(id: "near", emoji: "😱", title: "Quasi!", how: "5 volte a un soffio", earned: nearMisses >= 5),
            GolfAchievement(id: "points", emoji: "💯", title: "Mille", how: "1000 punti in tutto", earned: points >= 1000),
            GolfAchievement(id: "daily", emoji: "📅", title: "Sfida del giorno", how: "vinci una sfida", earned: !challengeDays.isEmpty),
            GolfAchievement(id: "daily3", emoji: "🗓️", title: "Tre giorni", how: "sfide 3 giorni di fila", earned: challengeStreak >= 3),
            GolfAchievement(id: "dino", emoji: "🦖", title: "Coming soon", how: "69 sponde in tutto", earned: totalCushions >= 69),
        ]
    }
}
