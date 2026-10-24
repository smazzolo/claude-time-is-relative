import Foundation
import SwiftUI

// The mini golf's powers as plain numbers (docs/gioco-progressione.md, "Il minigolf: mazza, ghiaccio
// e biliardo"): the course it is played on (the lawn from the start, the ice at 200 holes played,
// the billiards at 888) and the strong club (hole 4 of Il campo closed). Picked once, when a game
// starts, from CampoNow's engine (read again only when the index changes) and kept until the game
// ends: nothing runs while the game is closed, and the 60-a-second timer still runs only while the
// ball rolls (on the ice it rolls longer, that is all).

struct GolfRules: Equatable {
    var field: CampoMinigolf = .prato
    var strongClub = false

    /// Launch speed per point of pull, and the most it can be: the strong club shoots longer.
    var pullPower: CGFloat { strongClub ? 9 : 7 }
    var maxSpeed: CGFloat { strongClub ? 2100 : 1500 }

    /// Share of the speed kept after one second of rolling, and at each bounce.
    var friction: CGFloat {
        switch field {
        case .prato: return 0.55
        case .ghiaccio: return 0.85
        case .biliardo: return 0.6
        }
    }

    var restitution: CGFloat {
        switch field {
        case .prato: return 0.8
        case .ghiaccio: return 0.9
        case .biliardo: return 0.92
        }
    }

    /// Under this speed (points a second) the ball stops.
    var stopSpeed: CGFloat { field == .ghiaccio ? 5 : 12 }
    var holeRadius: CGFloat { field == .biliardo ? 11 : 14 }
    /// On the ice a ball faster than this jumps over the hole.
    var captureSpeed: CGFloat? { field == .ghiaccio ? 900 : nil }
    /// On the billiards a pocket counts only off a cushion.
    var cushionsNeeded: Int { field == .biliardo ? 1 : 0 }
    /// The billiards has six pockets; the other courses one hole, where the dot was.
    var pockets: Bool { field == .biliardo }

    /// The six pockets of a list of this size: the four corners and the middle of the long sides.
    func pocketCenters(_ size: CGSize) -> [CGPoint] {
        let i = holeRadius, w = size.width, h = size.height
        let corners = [CGPoint(x: i, y: i), CGPoint(x: w - i, y: i), CGPoint(x: i, y: h - i), CGPoint(x: w - i, y: h - i)]
        let middles = w >= h ? [CGPoint(x: w / 2, y: i), CGPoint(x: w / 2, y: h - i)]
                             : [CGPoint(x: i, y: h / 2), CGPoint(x: w - i, y: h / 2)]
        return corners + middles
    }

    /// What the board says while playing: the course in a word, and the club.
    var label: String { strongClub ? "\(GolfRules.short(field)) · mazza forte" : GolfRules.short(field) }

    static func short(_ field: CampoMinigolf) -> String {
        switch field {
        case .prato: return "Prato"
        case .ghiaccio: return "Ghiaccio"
        case .biliardo: return "Biliardo"
        }
    }

    // MARK: - the course chosen

    private static let key = "golfField"

    /// The name kept in the preferences.
    static func id(_ field: CampoMinigolf) -> String {
        switch field {
        case .prato: return "prato"
        case .ghiaccio: return "ghiaccio"
        case .biliardo: return "biliardo"
        }
    }

    /// The course of the next game: the one clicked last if it is open, else the newest open one
    /// (a course just won plays by itself).
    static func pick(open: [CampoMinigolf], chosen: String?) -> CampoMinigolf {
        open.first { id($0) == chosen } ?? open.last ?? .prato
    }

    /// The rules of a game starting now, from the index (holes played, hole 4 closed).
    /// TASKETA_DEBUG_FIELD=ghiaccio or biliardo plays that course before it opens, to try it.
    static func current(_ defaults: UserDefaults = .standard) -> GolfRules {
        let engine = CampoNow.shared.engine()
        let debug = ProcessInfo.processInfo.environment["TASKETA_DEBUG_FIELD"].flatMap { name in
            CampoMinigolf.allCases.first { id($0) == name }
        }
        return GolfRules(field: debug ?? pick(open: engine.fields, chosen: defaults.string(forKey: key)), strongClub: engine.isOn(.strongClub))
    }

    /// A click on the course's name: the next open course, from the next game on.
    static func choose(after field: CampoMinigolf, _ defaults: UserDefaults = .standard) -> CampoMinigolf {
        let open = CampoNow.shared.engine().fields
        let next = open.isEmpty ? .prato : open[((open.firstIndex(of: field) ?? -1) + 1) % open.count]
        defaults.set(id(next), forKey: key)
        return next
    }

    /// The colours of the ball and of the course under the list while playing.
    func ball(_ s: CampoStyle) -> [Color] {
        switch field {
        case .prato: return [Color(red: 0.55, green: 0.95, blue: 0.7), Pace.green.color]
        case .ghiaccio: return [.white, Color(red: 0.62, green: 0.82, blue: 0.95)]
        case .biliardo: return [.white, Color(white: 0.82)]
        }
    }

    func ground(_ s: CampoStyle) -> Color? {
        switch field {
        case .prato: return nil
        case .ghiaccio: return s.ice[1].opacity(0.22)
        case .biliardo: return s.felt.opacity(0.2)
        }
    }
}

extension Golf {
    /// One step of the ball under these rules: moves, bounces off the edges of the list, slows
    /// down. The hole it dropped in on the way, if any: only once it has been away from them, on
    /// the ice only if slow enough, on the billiards only off a cushion.
    static func advance(_ ball: inout GolfBall, dt: CGFloat, size: CGSize, holes: [CGPoint], rules: GolfRules) -> CGPoint? {
        let from = ball.position
        let speed = hypot(ball.velocity.dx, ball.velocity.dy)
        var p = CGPoint(x: from.x + ball.velocity.dx * dt, y: from.y + ball.velocity.dy * dt)
        var v = ball.velocity
        let r = radius, e = rules.restitution
        let maxX = max(r, size.width - r), maxY = max(r, size.height - r)
        if p.x < r { p.x = min(maxX, 2 * r - p.x); v.dx = -v.dx * e; ball.cushions += 1 }
        if p.x > maxX { p.x = max(r, 2 * maxX - p.x); v.dx = -v.dx * e; ball.cushions += 1 }
        if p.y < r { p.y = min(maxY, 2 * r - p.y); v.dy = -v.dy * e; ball.cushions += 1 }
        if p.y > maxY { p.y = max(r, 2 * maxY - p.y); v.dy = -v.dy * e; ball.cushions += 1 }
        let keep = pow(rules.friction, dt)
        v = CGVector(dx: v.dx * keep, dy: v.dy * keep)
        if hypot(v.dx, v.dy) < rules.stopSpeed { v = .zero }
        ball.position = p
        ball.velocity = v
        if !ball.leftHole && holes.allSatisfy({ hypot(p.x - $0.x, p.y - $0.y) > 28 }) { ball.leftHole = true }
        guard ball.leftHole, ball.cushions >= rules.cushionsNeeded, speed <= (rules.captureSpeed ?? .infinity) else { return nil }
        return holes.first { distance(from: $0, toSegment: from, p) < rules.holeRadius }
    }
}

// MARK: - selftest

enum GolfRulesTest {
    /// The physics of each course, for `--selftest`: the failures, empty when all pass.
    static func failures() -> [String] {
        var out: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { out.append(what) } }
        let lawn = GolfRules(), ice = GolfRules(field: .ghiaccio), pool = GolfRules(field: .biliardo)
        let club = GolfRules(strongClub: true)

        // The lawn is today's game, number for number; the strong club shoots longer on any course.
        check(lawn.pullPower == 7 && lawn.maxSpeed == 1500 && lawn.friction == 0.55 && lawn.restitution == 0.8
              && lawn.stopSpeed == 12 && lawn.holeRadius == 14 && lawn.captureSpeed == nil && !lawn.pockets, "lawn numbers")
        check(club.pullPower == 9 && club.maxSpeed == 2100 && GolfRules(field: .biliardo, strongClub: true).maxSpeed == 2100, "strong club")

        // The same shot rolls farther on the ice than on the lawn, and stops later.
        func roll(_ rules: GolfRules) -> (distance: CGFloat, steps: Int) {
            var ball = GolfBall(position: CGPoint(x: 10, y: 500), velocity: CGVector(dx: 300, dy: 0), leftHole: true)
            var steps = 0
            while ball.velocity != .zero && steps < 20_000 {
                _ = Golf.advance(&ball, dt: 1.0 / 60, size: CGSize(width: 100_000, height: 1000), holes: [], rules: rules)
                steps += 1
            }
            return (ball.position.x - 10, steps)
        }
        let onLawn = roll(lawn), onIce = roll(ice)
        check(onIce.distance > 3 * onLawn.distance && onIce.steps > onLawn.steps, "ice glides: \(onIce) vs \(onLawn)")

        // On the ice a fast ball jumps the hole, a slow one drops; on the lawn the fast one drops too.
        func pass(_ speed: CGFloat, _ rules: GolfRules) -> Bool {
            var ball = GolfBall(position: CGPoint(x: 20, y: 50), velocity: CGVector(dx: speed, dy: 0), leftHole: true)
            return Golf.advance(&ball, dt: 40 / speed, size: CGSize(width: 3000, height: 100), holes: [CGPoint(x: 40, y: 51)], rules: rules) != nil
        }
        check(!pass(1200, ice) && pass(400, ice) && pass(1200, lawn), "ice: fast over the hole")

        // The billiards: six pockets, and one counts only off a cushion.
        let pockets = pool.pocketCenters(CGSize(width: 360, height: 200))
        check(pockets.count == 6 && pockets.contains(CGPoint(x: 180, y: 11)) && pockets.contains(CGPoint(x: 349, y: 189)), "pockets: \(pockets)")
        check(GolfRules(field: .biliardo).pocketCenters(CGSize(width: 200, height: 400)).contains(CGPoint(x: 11, y: 200)), "pockets on tall lists")
        var straight = GolfBall(position: CGPoint(x: 60, y: 11), velocity: CGVector(dx: -400, dy: 0), leftHole: true)
        check(Golf.advance(&straight, dt: 0.1, size: CGSize(width: 360, height: 200), holes: pockets, rules: pool) == nil, "billiards: no pocket without a cushion")
        var bank = GolfBall(position: CGPoint(x: 60, y: 11), velocity: CGVector(dx: -400, dy: 0), leftHole: true, cushions: 1)
        check(Golf.advance(&bank, dt: 0.1, size: CGSize(width: 360, height: 200), holes: pockets, rules: pool) == CGPoint(x: 11, y: 11),
              "billiards: a pocket off a cushion")
        check(pool.restitution == 0.92 && pool.friction == 0.6 && pool.holeRadius == 11 && pool.cushionsNeeded == 1, "billiards numbers")

        // A course just won plays by itself; one clicked stays, while it is open.
        check(GolfRules.pick(open: [.prato, .ghiaccio], chosen: nil) == .ghiaccio
              && GolfRules.pick(open: [.prato, .ghiaccio], chosen: "prato") == .prato
              && GolfRules.pick(open: [.prato], chosen: "biliardo") == .prato, "course picked")
        return out
    }
}
