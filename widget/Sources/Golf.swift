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
    /// Bounces off the edges in this shot: a hole after more of them is worth more.
    var cushions = 0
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
        if p.x < r { p.x = min(maxX, 2 * r - p.x); v.dx = -v.dx * restitution; ball.cushions += 1 }
        if p.x > maxX { p.x = max(r, 2 * maxX - p.x); v.dx = -v.dx * restitution; ball.cushions += 1 }
        if p.y < r { p.y = min(maxY, 2 * r - p.y); v.dy = -v.dy * restitution; ball.cushions += 1 }
        if p.y > maxY { p.y = max(r, 2 * maxY - p.y); v.dy = -v.dy * restitution; ball.cushions += 1 }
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

/// The cheer on a hole, wilder with every cushion: the user's own clip if they put one in the
/// sounds folder (john-cena.mp3, .m4a, .wav, .aiff or .caf), else the Mac's singing voices. Both
/// over an original fanfare made here.
enum JohnCena {
    private static let voice = AVSpeechSynthesizer()

    /// ~/.claude/task-eta/sounds (next to the live folder).
    static var soundsDir: URL {
        TaskStore.defaultDir.deletingLastPathComponent().appendingPathComponent("sounds", isDirectory: true)
    }

    static func customClip() -> URL? {
        ["mp3", "m4a", "wav", "aiff", "caf"].lazy
            .map { soundsDir.appendingPathComponent("john-cena.\($0)") }
            .first { isRegularFile($0.path) }
    }

    /// The dinosaur's entrance: a roar.
    static func roar() {
        NSSound(named: "Submarine")?.play()
        let line = AVSpeechUtterance(string: "Raaawr!")
        line.voice = AVSpeechSynthesisVoice.speechVoices().first { $0.name == "Bad News" }
            ?? AVSpeechSynthesisVoice(language: "en-US")
        line.preUtteranceDelay = 0.3
        voice.speak(line)
    }

    /// level 0: a hole; 1-2: off one or two cushions; 3: three or more.
    static func cheer(level: Int = 0) {
        Fanfare.shared.play(level: level)
        voice.stopSpeaking(at: .immediate)
        if let clip = customClip(), let sound = NSSound(contentsOf: clip, byReference: true) {
            sound.play()
            if level >= 3 { // twice for the big one
                DispatchQueue.main.asyncAfter(deadline: .now() + max(0.6, sound.duration * 0.85)) {
                    NSSound(contentsOf: clip, byReference: true)?.play()
                }
            }
            return
        }
        let lines: [(voice: String, text: String)] = level >= 3
            ? [("Superstar", "Oh yeah! Oh yeah! Oh yeah!"), ("Good News", "John Cena!"), ("Jester", "Woo hoo hoo!")]
            : level >= 1 ? [("Superstar", "Oh yeah! Oh yeah!"), ("Good News", "John Cena!")]
            : [("Good News", "Oh yeah! John Cena!")]
        for (i, line) in lines.enumerated() {
            let u = AVSpeechUtterance(string: line.text)
            u.voice = AVSpeechSynthesisVoice.speechVoices().first { $0.name == line.voice }
                ?? AVSpeechSynthesisVoice(language: "en-US")
            u.preUtteranceDelay = i == 0 ? 0.5 : 0
            voice.speak(u)
        }
    }
}

/// A short brass-like fanfare, made on the spot (rising arpeggios and a final chord), longer and
/// higher with the level. The audio engine runs only while it plays.
final class Fanfare {
    static let shared = Fanfare()
    private var engine: AVAudioEngine?

    typealias Note = (f: Double, at: Double, len: Double)

    /// The notes of a rising run, one every step seconds.
    private static func run(_ freqs: [Double], from at: Double, step: Double) -> [Note] {
        var notes: [Note] = []
        for (i, f) in freqs.enumerated() { notes.append((f, at + Double(i) * step, step + 0.01)) }
        return notes
    }

    private static func notes(level: Int) -> [Note] {
        let c5 = 523.25, e5 = 659.25, g5 = 783.99, c6 = 1046.5, e6 = 1318.5, g6 = 1568.0, g4 = 392.0
        switch level {
        case 0:
            return [(c5, 0, 0.11), (e5, 0.11, 0.11), (g5, 0.22, 0.11), (c6, 0.33, 0.55)]
        case 1, 2:
            return [(g4, 0, 0.1), (c5, 0.1, 0.1), (e5, 0.2, 0.1), (g5, 0.3, 0.1),
                    (c6, 0.42, 0.8), (e6, 0.42, 0.8), (g5, 0.42, 0.8)]
        default:
            let rise: [Note] = run([g4, c5, e5, g5, c6], from: 0, step: 0.08)
            let higher: [Note] = run([c5, e5, g5, c6, e6], from: 0.5, step: 0.08)
            let trill: [Note] = run([e6, g6, e6, g6, e6, g6], from: 0.95, step: 0.07)
            let chord: [Note] = [(c6, 1.4, 1.3), (e6, 1.4, 1.3), (g6, 1.4, 1.3), (c5, 1.4, 1.3)]
            return rise + higher + trill + chord
        }
    }

    func play(level: Int) {
        let rate = 44100.0
        let notes = Fanfare.notes(level: level)
        let total = (notes.map { $0.at + $0.len }.max() ?? 1) + 0.25
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(total * rate)),
              let data = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = buffer.frameCapacity
        let frames = Int(buffer.frameLength)
        for i in 0..<frames { data[i] = 0 }
        for note in notes {
            let from = Int(note.at * rate), count = Int((note.len + 0.15) * rate)
            for k in 0..<count where from + k < frames {
                let t = Double(k) / rate
                let env = min(1, t / 0.012) * (t < note.len ? 1 : max(0, 1 - (t - note.len) / 0.15))
                let phase = t * note.f
                let saw = 2 * (phase - (phase + 0.5).rounded(.down))
                let sample = 0.55 * saw + 0.45 * sin(2 * .pi * phase)
                data[from + k] += Float(0.11 * env * sample)
            }
        }
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        guard (try? engine.start()) != nil else { return }
        self.engine?.stop()
        self.engine = engine
        player.scheduleBuffer(buffer) { [weak self] in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                guard self?.engine === engine else { return }
                engine.stop()
                self?.engine = nil
            }
        }
        player.play()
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
    /// Cushions of the shot that went in.
    @Published private(set) var sunkCushions = 0
    /// What the last game was worth (par, points, streak, records), for the sticker.
    @Published private(set) var result: GolfResult?
    /// The ball just brushed the hole: "Uuuh!".
    @Published private(set) var nearMissAt: Double?
    /// The dinosaur of the 69th cushion, once: when it walks in.
    @Published private(set) var dinoAt: Double?
    /// Record, streak and challenge, shown while playing (read when a game starts and ends).
    @Published private(set) var board = GolfBoard()
    var size: CGSize = .zero
    private var gameStart: Double?
    private var totalCushions = 0
    private var nearMisses = 0
    private var nearMissThisShot = false
    private var timer: Timer?
    private var lastTick: CFTimeInterval = 0
    private var giveUp: DispatchWorkItem?

    /// Pulling the dot (which becomes the ball, its place the hole) or the ball at rest.
    func pull(from start: CGPoint, to point: CGPoint) {
        if ball == nil {
            hole = start
            ball = GolfBall(position: start, velocity: .zero)
            shots = 0
            gameStart = Date().timeIntervalSince1970
            totalCushions = 0
            nearMisses = 0
            board = GolfBoard(GolfStats.load())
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
        b.cushions = 0
        ball = b
        shots += 1
        nearMissThisShot = false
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
        let from = b.position
        if Golf.advance(&b, dt: dt, size: size, hole: hole) {
            b.position = hole
            b.velocity = .zero
            ball = b
            stop()
            totalCushions += b.cushions
            sunkCushions = b.cushions
            result = finish(sunk: true, cushions: b.cushions)
            sunkAt = Date().timeIntervalSince1970
            let level = min(3, b.cushions)
            JohnCena.cheer(level: level)
            DispatchQueue.main.asyncAfter(deadline: .now() + HoleInOne.duration(level) + 0.1) { [weak self] in
                self?.reset()
            }
            return
        }
        ball = b
        // A pass close to the hole that did not drop: once a shot.
        if b.leftHole, !nearMissThisShot, Golf.distance(from: hole, toSegment: from, b.position) < Golf.holeRadius * 2.2 {
            nearMissThisShot = true
            nearMisses += 1
            let at = Date().timeIntervalSince1970
            nearMissAt = at
            NSSound(named: "Basso")?.play()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { [weak self] in
                if self?.nearMissAt == at { self?.nearMissAt = nil }
            }
        }
        if b.velocity == .zero {
            stop()
            totalCushions += b.cushions
            // Left alone for a minute and a half, the ball goes back to being the dot: the game is
            // lost (and so is the streak).
            let work = DispatchWorkItem { [weak self] in
                _ = self?.finish(sunk: false, cushions: 0)
                self?.reset()
            }
            giveUp = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 90, execute: work)
        }
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Writes the game in the history.
    private func finish(sunk: Bool, cushions: Int) -> GolfResult? {
        guard let start = gameStart, shots > 0 else { return nil }
        gameStart = nil
        var stats = GolfStats.load()
        let r = stats.finish(start: start, end: Date().timeIntervalSince1970, shots: shots, sunk: sunk,
                             cushions: cushions, totalCushions: totalCushions, nearMisses: nearMisses)
        stats.save()
        board = GolfBoard(stats)
        // 69 cushions in all: the dinosaur comes, once, after the hole's own show.
        if stats.totalCushions >= 69, !UserDefaults.standard.bool(forKey: "dinoSeen") {
            UserDefaults.standard.set(true, forKey: "dinoSeen")
            let delay = sunk ? HoleInOne.duration(min(3, cushions)) : 0
            let at = Date().timeIntervalSince1970 + delay
            dinoAt = at
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { JohnCena.roar() }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay + DinoComingSoon.duration + 0.2) { [weak self] in
                if self?.dinoAt == at { self?.dinoAt = nil }
            }
        }
        return r
    }

    func reset() {
        stop()
        giveUp?.cancel()
        result = nil
        nearMissAt = nil
        gameStart = nil
        ball = nil
        hole = nil
        aim = nil
        sunkAt = nil
        shots = 0
        sunkCushions = 0
    }

    deinit { timer?.invalidate() }
}

/// What the player sees while playing: the record, the streak, the challenge of the day.
struct GolfBoard: Equatable {
    var record = 0
    var streak = 0
    var challenge = GolfChallenge.of().text
    var challengeDone = false

    init() {}

    init(_ stats: GolfStats) {
        record = stats.bestCushions
        streak = stats.streak
        challenge = GolfChallenge.of().text
        challengeDone = stats.challengeDoneToday
    }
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
    /// The pointer on the record, streak and challenge line: shown in full only then.
    @State private var boardHover = false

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
                if game.ball != nil, game.sunkAt == nil {
                    // Muted while you play; the pointer on it brings it up. Only the line itself
                    // takes the pointer, the rest of the list stays playable.
                    boardView
                        .opacity(boardHover ? 1 : 0.3)
                        .onHover { inside in withAnimation(.easeOut(duration: 0.18)) { boardHover = inside } }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, 2)
                }
                if game.nearMissAt != nil, let hole = game.hole {
                    Text("😱 Uuuh!")
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color(nsColor: .windowBackgroundColor).opacity(0.9)))
                        .position(x: hole.x, y: max(12, hole.y - 26))
                        .transition(.scale.combined(with: .opacity))
                        .allowsHitTesting(false)
                }
                if let sunk = game.sunkAt {
                    HoleInOne(start: sunk, shots: game.shots, cushions: game.sunkCushions, result: game.result)
                }
                if let dino = game.dinoAt {
                    DinoComingSoon(start: dino)
                }
            }
            .onAppear { game.size = geo.size }
            .onChange(of: geo.size) { _, size in game.size = size }
        }
    }

    /// Record, streak and today's challenge, at the foot of the list while playing: muted, on a
    /// background only with the pointer on it.
    private var boardView: some View {
        HStack(spacing: 10) {
            Text("🏆 \(game.board.record) sponde")
            Text("🔥 \(game.board.streak) di fila")
            Text(game.board.challengeDone ? "📅 sfida vinta" : "📅 \(game.board.challenge)")
                .lineLimit(1)
        }
        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color(nsColor: .windowBackgroundColor).opacity(boardHover ? 0.88 : 0)))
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

/// The show on a hole, bigger with every cushion: fireworks over the whole list and a sticker; off
/// cushions also more waves of fireworks and bouncing dots; off three or more, confetti, 101 dots
/// and a shaking sticker.
struct HoleInOne: View {
    let start: Double
    let shots: Int
    var cushions = 0
    var result: GolfResult? = nil

    /// Under the title: par, points, streak, and the news of the hole.
    private var details: [String] {
        guard let r = result else { return [] }
        var line = ["\(r.par)", "+\(r.record.points) punti"]
        if r.streak >= 2 { line.append("🔥 \(r.streak) di fila") }
        var out = [line.joined(separator: "   ")]
        if r.newCushionRecord { out.append("🏆 Nuovo record di sponde!") }
        if r.challengeDone { out.append("📅 Sfida del giorno vinta!") }
        return out
    }

    static func duration(_ level: Int) -> Double { level >= 3 ? 5.5 : level >= 1 ? 4.2 : 3.3 }

    private var level: Int { min(3, cushions) }

    private var title: String {
        switch level {
        case 0: return shots == 1 ? "⛳ Hole in one!" : "⛳ Buca in \(shots)"
        case 1: return "⛳ Di sponda!"
        case 2: return "⛳ 2 sponde!"
        default: return "🔥 \(cushions) SPONDE! 🔥"
        }
    }

    private func shakeAmount(_ t: Double) -> Double {
        level >= 3 ? sin(t * 55) * 3 * max(0, 1 - t / 2) : 0
    }

    private func stickerScale(_ t: Double) -> CGFloat {
        let pop: Double = min(1, 0.3 + t * 2.5)
        let beat: Double = level >= 3 ? 1 + 0.06 * sin(t * 9) : 1
        return CGFloat(pop * beat)
    }

    var body: some View {
        let duration = HoleInOne.duration(level)
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSince1970 - start
            if t >= 0 && t < duration {
                ZStack {
                    Canvas { ctx, size in
                        Particles(outcome: .exact, t: t, size: size).draw(in: &ctx)
                        if level >= 1 { Particles(outcome: .exact, t: t - 0.7, size: size).draw(in: &ctx) }
                        if level >= 3 {
                            Particles(outcome: .onTime, t: t, size: size).draw(in: &ctx)
                            Particles(outcome: .exact, t: t - 1.6, size: size).draw(in: &ctx)
                        }
                    }
                    let shake: Double = shakeAmount(t)
                    VStack(spacing: 2) {
                        Text(title)
                            .font(.system(size: level >= 3 ? 21 : 17, weight: .black, design: .rounded))
                        ForEach(details, id: \.self) { line in
                            Text(line).font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(.secondary)
                        }
                    }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color(nsColor: .windowBackgroundColor).opacity(0.92)))
                        .overlay(Capsule().strokeBorder(level >= 3 ? Pace.red.color : Outcome.exact.palette[0], lineWidth: 2))
                        .rotationEffect(.degrees(-5 + shake))
                        .offset(x: shake)
                        .scaleEffect(stickerScale(t))
                }
                .opacity(min(1, (duration - t) / 0.5))
            }
        }
        .overlay {
            if level >= 1 { DotBurstView(burst: DotBurst(count: level >= 3 ? 101 : 30, start: start)) }
        }
        .allowsHitTesting(false)
    }
}

/// At 69 cushions in all (once): a dinosaur walks in holding a sign, "Coming soon", turns the sign
/// over ("Dai tempo al tempo, che nessuno mi sta pagando") and walks off.
struct DinoComingSoon: View {
    let start: Double
    static let duration: Double = 8.5

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation) { timeline in
                let t = timeline.date.timeIntervalSince1970 - start
                if t >= 0 && t < DinoComingSoon.duration {
                    VStack(spacing: -4) {
                        DinoSign(flip: min(180, max(0, (t - 2.4) / 0.7 * 180)))
                        Text("🦖")
                            .font(.system(size: 46))
                            .scaleEffect(x: -1, y: 1) // the emoji faces left: this one walks right
                    }
                    .position(x: x(t, width: geo.size.width), y: geo.size.height / 2 - bob(t))
                    .opacity(min(1, (DinoComingSoon.duration - t) / 0.4))
                }
            }
        }
        .allowsHitTesting(false)
    }

    /// In from the left in 1.6 s, stays, out to the right after 7 s.
    private func x(_ t: Double, width: CGFloat) -> CGFloat {
        let mid = width / 2
        func ease(_ p: Double) -> CGFloat { CGFloat(p * p * (3 - 2 * p)) }
        if t < 1.6 { return -80 + (mid + 80) * ease(t / 1.6) }
        if t > 7 { return mid + (mid + 110) * ease(min(1, (t - 7) / 1.5)) }
        return mid
    }

    /// A walk bobs; standing, it breathes.
    private func bob(_ t: Double) -> CGFloat {
        CGFloat(t < 1.6 || t > 7 ? abs(sin(t * 11)) * 5 : sin(t * 2.2) * 1.5)
    }
}

/// The sign on its stick; past 90 degrees of the flip its back shows.
struct DinoSign: View {
    let flip: Double

    var body: some View {
        let back = flip > 90
        VStack(spacing: 0) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(white: 0.98))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color(red: 0.55, green: 0.38, blue: 0.22), lineWidth: 3))
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
                if back {
                    Text("Dai tempo al tempo,\nche nessuno mi sta pagando")
                        .font(.system(size: 12.5, weight: .heavy, design: .rounded))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Color(white: 0.15))
                        .scaleEffect(x: -1, y: 1) // the flip mirrors it: mirror it back
                } else {
                    Text("Coming soon")
                        .font(.system(size: 17, weight: .black, design: .rounded))
                        .foregroundStyle(Color(white: 0.15))
                }
            }
            .frame(width: 200, height: 58)
            .rotation3DEffect(.degrees(flip), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
            Rectangle()
                .fill(Color(red: 0.55, green: 0.38, blue: 0.22))
                .frame(width: 5, height: 20)
        }
    }
}
