import AppKit
import AVFoundation
import SwiftUI

// Mini golf, hidden behind the "in corso" dot and unlocked at its 101st click: hold the dot and
// pull it back like a slingshot, let go, and it flies off bouncing around the list. Where the dot
// was there is now a hole: get the ball back in and fireworks go off. Otherwise it stops somewhere
// and can be pulled again from there.

struct GolfBall: Equatable {
    var position: CGPoint
    var velocity: CGVector
    /// It has been away from the hole: passing over it again now counts.
    var leftHole = false
}

enum Golf {
    static let radius: CGFloat = 6
    static let holeRadius: CGFloat = 14
    /// Share of the speed kept at each bounce, and after one second of rolling.
    static let restitution: CGFloat = 0.8
    static let friction: CGFloat = 0.55
    /// Launch speed per point of pull, and the most it can be.
    static let pullPower: CGFloat = 7
    static let maxSpeed: CGFloat = 1500

    /// One step of the ball: moves, bounces off the edges of the list, slows down. True when it
    /// went over the hole on the way.
    static func advance(_ ball: inout GolfBall, dt: CGFloat, size: CGSize, hole: CGPoint) -> Bool {
        let from = ball.position
        var p = CGPoint(x: from.x + ball.velocity.dx * dt, y: from.y + ball.velocity.dy * dt)
        var v = ball.velocity
        let r = radius
        let maxX = max(r, size.width - r), maxY = max(r, size.height - r)
        if p.x < r { p.x = min(maxX, 2 * r - p.x); v.dx = -v.dx * restitution }
        if p.x > maxX { p.x = max(r, 2 * maxX - p.x); v.dx = -v.dx * restitution }
        if p.y < r { p.y = min(maxY, 2 * r - p.y); v.dy = -v.dy * restitution }
        if p.y > maxY { p.y = max(r, 2 * maxY - p.y); v.dy = -v.dy * restitution }
        let keep = pow(friction, dt)
        v = CGVector(dx: v.dx * keep, dy: v.dy * keep)
        if hypot(v.dx, v.dy) < 12 { v = .zero }
        ball.position = p
        ball.velocity = v
        if !ball.leftHole && hypot(p.x - hole.x, p.y - hole.y) > 28 { ball.leftHole = true }
        return ball.leftHole && distance(from: hole, toSegment: from, p) < holeRadius
    }

    /// Distance from point p to the segment a-b.
    static func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let len2 = dx * dx + dy * dy
        guard len2 > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }
}

/// "Oh yeah! John Cena!", said by the Mac's own voice.
enum JohnCena {
    private static let voice = AVSpeechSynthesizer()

    static func cheer() {
        let line = AVSpeechUtterance(string: "Oh yeah! John Cena!")
        line.voice = AVSpeechSynthesisVoice(language: "en-US")
        line.rate = 0.46
        line.pitchMultiplier = 0.75
        voice.stopSpeaking(at: .immediate)
        voice.speak(line)
    }
}

/// One game, in one list (the panel's or the popover's). The timer runs only while the ball rolls.
final class GolfGame: ObservableObject {
    /// One game per place, kept while the list is rebuilt (the panel pauses when covered).
    private static var games: [String: GolfGame] = [:]
    static func game(_ place: String) -> GolfGame {
        if let game = games[place] { return game }
        let game = GolfGame()
        games[place] = game
        return game
    }

    @Published private(set) var ball: GolfBall?
    @Published private(set) var hole: CGPoint?
    /// While pulling: from the ball to the pointer.
    @Published private(set) var aim: (from: CGPoint, to: CGPoint)?
    @Published private(set) var sunkAt: Double?
    @Published private(set) var shots = 0
    var size: CGSize = .zero
    private var timer: Timer?
    private var lastTick: CFTimeInterval = 0
    private var giveUp: DispatchWorkItem?

    /// Pulling the dot (which becomes the ball, its place the hole) or the ball at rest.
    func pull(from start: CGPoint, to point: CGPoint) {
        if ball == nil {
            hole = start
            ball = GolfBall(position: start, velocity: .zero)
            shots = 0
        }
        guard let b = ball, b.velocity == .zero, sunkAt == nil else { return }
        giveUp?.cancel()
        aim = (b.position, point)
    }

    /// Let go: off it goes, opposite to the pull, faster the longer the pull.
    func release() {
        guard var b = ball, let a = aim else { return }
        aim = nil
        var v = CGVector(dx: (a.from.x - a.to.x) * Golf.pullPower, dy: (a.from.y - a.to.y) * Golf.pullPower)
        let speed = hypot(v.dx, v.dy)
        guard speed > 40 else {
            if shots == 0 { reset() } // a press without a pull: the dot goes back in its place
            return
        }
        if speed > Golf.maxSpeed { v = CGVector(dx: v.dx / speed * Golf.maxSpeed, dy: v.dy / speed * Golf.maxSpeed) }
        b.velocity = v
        ball = b
        shots += 1
        NSSound(named: "Tink")?.play()
        lastTick = CACurrentMediaTime()
        timer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(0.05, now - lastTick))
        lastTick = now
        guard var b = ball, let hole, size.width > 0 else { return stop() }
        if Golf.advance(&b, dt: dt, size: size, hole: hole) {
            b.position = hole
            b.velocity = .zero
            ball = b
            stop()
            sunkAt = Date().timeIntervalSince1970
            NSSound(named: "Glass")?.play()
            JohnCena.cheer()
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.4) { [weak self] in self?.reset() }
            return
        }
        ball = b
        if b.velocity == .zero {
            stop()
            // Left alone for a minute and a half, the ball goes back to being the dot.
            let work = DispatchWorkItem { [weak self] in self?.reset() }
            giveUp = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 90, execute: work)
        }
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
    }

    func reset() {
        stop()
        giveUp?.cancel()
        ball = nil
        hole = nil
        aim = nil
        sunkAt = nil
        shots = 0
    }

    deinit { timer?.invalidate() }
}

private struct GolfKey: EnvironmentKey {
    static let defaultValue: GolfGame? = nil
}

extension EnvironmentValues {
    /// The list's game, once unlocked: the "in corso" dot can then be pulled.
    var golf: GolfGame? {
        get { self[GolfKey.self] }
        set { self[GolfKey.self] = newValue }
    }
}

/// The hole, the ball, the slingshot's band and, on a hit, fireworks across the list.
struct GolfLayer: View {
    @ObservedObject var game: GolfGame

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in draw(&ctx) }
                    .allowsHitTesting(false)
                if let ball = game.ball, game.sunkAt == nil {
                    Circle()
                        .fill(RadialGradient(colors: [Color(red: 0.55, green: 0.95, blue: 0.7), Pace.green.color],
                                             center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: Golf.radius * 1.4))
                        .frame(width: Golf.radius * 2, height: Golf.radius * 2)
                        .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                        .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("golf"))
                            .onChanged { game.pull(from: ball.position, to: $0.location) }
                            .onEnded { _ in game.release() })
                        .reportsClickFrame()
                        .position(ball.position)
                        .help("Tira e lascia")
                }
                if let sunk = game.sunkAt {
                    HoleInOne(start: sunk, shots: game.shots)
                }
            }
            .onAppear { game.size = geo.size }
            .onChange(of: geo.size) { _, size in game.size = size }
        }
    }

    private func draw(_ ctx: inout GraphicsContext) {
        if let hole = game.hole {
            ctx.fill(Path(ellipseIn: CGRect(x: hole.x - Golf.holeRadius, y: hole.y - Golf.holeRadius * 0.6,
                                            width: Golf.holeRadius * 2, height: Golf.holeRadius * 1.2)),
                     with: .color(.black.opacity(0.55)))
            ctx.draw(Text("⛳").font(.system(size: 15)), at: CGPoint(x: hole.x + 6, y: hole.y - 13))
        }
        guard let aim = game.aim else { return }
        // The band, from the ball to the pointer, and where the shot goes.
        var band = Path()
        band.move(to: aim.from)
        band.addLine(to: aim.to)
        ctx.stroke(band, with: .color(.secondary.opacity(0.8)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        let dx = aim.from.x - aim.to.x, dy = aim.from.y - aim.to.y
        let power = min(1, hypot(dx, dy) * Golf.pullPower / Golf.maxSpeed)
        var shot = Path()
        shot.move(to: aim.from)
        shot.addLine(to: CGPoint(x: aim.from.x + dx * 1.2, y: aim.from.y + dy * 1.2))
        let color = power > 0.75 ? Pace.red.color : power > 0.4 ? Pace.yellow.color : Pace.green.color
        ctx.stroke(shot, with: .color(color), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [5, 5]))
    }
}

/// Fireworks over the whole list and a sticker, for three seconds.
struct HoleInOne: View {
    let start: Double
    let shots: Int

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSince1970 - start
            if t >= 0 && t < 3.3 {
                ZStack {
                    Canvas { ctx, size in Particles(outcome: .exact, t: t, size: size).draw(in: &ctx) }
                    Text(shots == 1 ? "⛳ Hole in one!" : "⛳ Buca in \(shots)")
                        .font(.system(size: 17, weight: .black, design: .rounded))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color(nsColor: .windowBackgroundColor).opacity(0.92)))
                        .overlay(Capsule().strokeBorder(Outcome.exact.palette[0], lineWidth: 2))
                        .rotationEffect(.degrees(-5))
                        .scaleEffect(min(1, 0.3 + t * 2.5))
                }
                .opacity(min(1, (3.3 - t) / 0.5))
            }
        }
        .allowsHitTesting(false)
    }
}
