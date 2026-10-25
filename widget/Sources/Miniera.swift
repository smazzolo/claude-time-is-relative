import AppKit
import SwiftUI

// La miniera, the game's mood of partenza (GameMood.miniera): the estimates as a Minecraft mine.
// Every finished task with Claude's estimate is a stroke of the pickaxe, and what it finds says how
// close the estimate came: five good finds from the diamond (within 5%) to coal, then five bad ones
// from the cobweb to the rotten flesh. No points:
// 9 diamonds make a block of diamond, as on the crafting table, and the blocks are the goal. The
// last 16 strokes say which way the estimates miss. The icons are Minecraft's own, saved by Nick in
// ~/.claude/task-eta/minerali (Mojang's: never in the repo); a missing one is a plain coloured
// square. Worked out from task-eta's index, nothing is saved.

enum Ore: String, CaseIterable {
    case diamante, smeraldo, oro, ferro, carbone, ragnatela, patata, polvere, occhio, marcia

    /// The one rule: how far the real time went from the estimate, either way, and the likely range
    /// (seconds). Five good finds, carbone the last, then five bad ones from the cobweb to the
    /// rotten flesh. Within 5% is a diamond (Nick: "tempo esatto, sotto il 5"), with no floor.
    init(real: Double, estimate est: Double, range: (low: Double, high: Double)?) {
        let q = real / max(est, 1)
        let off = max(q, 1 / max(q, 0.0001))   // times off, longer or shorter
        let r = range ?? (est * 0.7, est * 1.5)
        if abs(real - est) <= est * 0.05 { self = .diamante }
        else if off <= 1.25 { self = .smeraldo }
        else if real >= r.low && real <= r.high { self = .oro }
        else if off <= 1.5 { self = .ferro }
        else if off <= 2 { self = .carbone }
        else if off <= 3 { self = .ragnatela }
        else if off <= 5 { self = .patata }
        else if off <= 7 { self = .polvere }
        else if off <= 10 { self = .occhio }
        else { self = .marcia }
    }

    var name: String {
        switch self {
        case .diamante: return "Diamante"
        case .smeraldo: return "Smeraldo"
        case .oro: return "Lingotto d'oro"
        case .ferro: return "Lingotto di ferro"
        case .carbone: return "Carbone"
        case .ragnatela: return "Ragnatela"
        case .patata: return "Patata velenosa"
        case .polvere: return "Polvere da sparo"
        case .occhio: return "Occhio di ragno"
        case .marcia: return "Carne marcia"
        }
    }

    /// For the Touch Bar and the menu bar.
    var short: String {
        switch self {
        case .oro: return "Oro"
        case .ferro: return "Ferro"
        case .patata: return "Patata"
        case .polvere: return "Polvere"
        case .occhio: return "Occhio"
        default: return name
        }
    }

    /// "Volte" counts either way: twice as long or half as long are both "il doppio".
    var rule: String {
        switch self {
        case .diamante: return "tempo esatto, entro il 5%"
        case .smeraldo: return "entro il 25% della stima"
        case .oro: return "dentro la forchetta"
        case .ferro: return "fuori dalla forchetta, entro una volta e mezza"
        case .carbone: return "entro il doppio"
        case .ragnatela: return "sbagliata fino a 3 volte"
        case .patata: return "sbagliata fino a 5 volte"
        case .polvere: return "sbagliata fino a 7 volte"
        case .occhio: return "sbagliata fino a 10 volte"
        case .marcia: return "sbagliata di oltre 10 volte"
        }
    }

    /// Diamond to coal: an estimate to plan with, more or less.
    var isGood: Bool { Ore.allCases.firstIndex(of: self)! < 5 }

    /// The file of Minecraft's icon in ~/.claude/task-eta/minerali.
    var file: String {
        switch self {
        case .patata: return "patata-velenosa.png"
        case .polvere: return "polvere-da-sparo.png"
        case .occhio: return "occhio-di-ragno.png"
        case .marcia: return "carne-marcia.png"
        default: return rawValue + ".png"
        }
    }

    /// What the beacon's pyramid can be built of: Minecraft's four, and coal, the last good find (Nick's pick).
    static let beaconBases: [Ore] = [.diamante, .smeraldo, .oro, .ferro, .carbone]

    /// The block of 9, for the beacon's pyramid.
    var blockFile: String { "blocco-\(rawValue).png" }

    /// What a thing is made of: «di diamante», «d'oro».
    var ofName: String { self == .oro ? "d'oro" : "di \(blockName)" }

    /// The block's name: «Blocco di diamante».
    var blockName: String {
        switch self {
        case .diamante: return "diamante"
        case .smeraldo: return "smeraldo"
        case .oro: return "oro"
        case .ferro: return "ferro"
        case .carbone: return "carbone"
        default: return name.lowercased()
        }
    }

    /// The square standing in for a missing icon, and the Touch Bar's colours: light and deep.
    var tones: (light: NSColor, deep: NSColor) {
        func c(_ hex: UInt32) -> NSColor {
            NSColor(red: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255, blue: CGFloat(hex & 0xff) / 255, alpha: 1)
        }
        switch self {
        case .diamante: return (c(0x4FD6D0), c(0x137A76))
        case .smeraldo: return (c(0x3CC46A), c(0x0B6E2E))
        case .oro: return (c(0xF0C433), c(0x9C6F08))
        case .ferro: return (c(0xD8D3CE), c(0x8C8782))
        case .carbone: return (c(0x4A4A4A), c(0x0E0E0E))
        case .ragnatela: return (c(0xE6E6E6), c(0x8F969A))
        case .patata: return (c(0xC8C24A), c(0x55682A))
        case .polvere: return (c(0x8A8A8A), c(0x3E3E3E))
        case .occhio: return (c(0xB0203A), c(0x5E0E1E))
        case .marcia: return (c(0xB8683E), c(0x6B3A1E))
        }
    }

    /// The end-of-task show for this find, so a 6% emerald gets no diamond's fireworks.
    func celebration(slow: Bool) -> Outcome {
        switch self {
        case .diamante: return .exact
        case .smeraldo, .oro: return .onTime
        default: return slow ? .slower : .faster
        }
    }

    /// Dark text on the light ones (Touch Bar).
    var lightTone: Bool { [.oro, .ferro, .ragnatela, .patata].contains(self) }
}

/// Minecraft's icons, read from the folder Nick fills by hand, again only when a file changes.
enum MineIcons {
    static var dir: URL { TaskStore.indexURL.deletingLastPathComponent().appendingPathComponent("minerali") }
    /// The crafted block, in the card.
    static let block = "blocco-diamante.png"
    /// The beacon on top of its pyramid.
    static let beacon = "faro.png"
    /// Every file the card can use, for the help text.
    static var files: [String] { Ore.allCases.map(\.file) + Ore.beaconBases.map(\.blockFile) + [beacon] }
    /// The ones not in the folder yet.
    static var missing: [String] { files.filter { image($0) == nil } }

    private static var cache: [String: (stamp: String, checked: Double, image: NSImage?)] = [:]

    /// The icon, from memory; the file is looked at again only if 5 seconds have gone by, so a
    /// redraw costs nothing and a new file still shows up.
    static func image(_ file: String) -> NSImage? {
        let now = Date().timeIntervalSince1970
        if let hit = cache[file], now - hit.checked < 5 { return hit.image }
        let path = dir.appendingPathComponent(file).path
        let stamp = fileStamp(path)
        if let hit = cache[file], hit.stamp == stamp {
            cache[file] = (stamp, now, hit.image)
            return hit.image
        }
        let image = stamp.isEmpty ? nil : NSImage(contentsOfFile: path)
        cache[file] = (stamp, now, image)
        return image
    }
}

/// An ore as the card draws it: Minecraft's icon when it is in the folder, sharp pixels, else a
/// coloured square with its edge. nil: an empty slot.
struct OreIcon: View {
    let ore: Ore?
    var file: String? = nil
    var size: CGFloat = 26

    var body: some View {
        if let ore {
            if let image = MineIcons.image(file ?? ore.file) ?? (file != nil ? MineIcons.image(ore.file) : nil) {
                Image(nsImage: image).interpolation(.none).resizable().scaledToFit().frame(width: size, height: size)
                    .accessibilityLabel(ore.name)
            } else {
                Rectangle().fill(Color(nsColor: ore.tones.light))
                    .overlay(Rectangle().strokeBorder(Color(nsColor: ore.tones.deep), lineWidth: max(2, size * 0.12)))
                    .frame(width: size * 0.7, height: size * 0.7)
                    .frame(width: size, height: size)
                    .accessibilityLabel(ore.name)
            }
        } else {
            Color.clear.frame(width: size, height: size)
        }
    }
}

struct MineStats {
    struct Hit: Equatable {
        let start: Double
        let real: Double
        let estimate: Double
        let ore: Ore
        var end: Double { start + real }
        /// Past the estimate: it was too short.
        var slow: Bool { real > estimate }
    }

    static let perBlock = 9
    /// Minecraft goes by 16: the strokes the card reads.
    static let window = 16

    private(set) var hits: [Hit] = []   // oldest first
    private(set) var now = Date()
    /// Worked out once, here: the card reads them many times per redraw.
    private(set) var counts: [Ore: Int] = [:]
    private(set) var weeks: [Week] = []

    init(_ tasks: [PastTask], now: Date = Date()) {
        self.now = now
        hits = tasks.compactMap { t -> Hit? in
            guard let est = t.estimate, est > 0 else { return nil }
            return Hit(start: t.start, real: t.real, estimate: est, ore: Ore(real: t.real, estimate: est, range: t.range))
        }
        .sorted { $0.start < $1.start }
        for h in hits { counts[h.ore, default: 0] += 1 }
        weeks = MineStats.weeks(hits)
    }

    init() {}

    func count(_ ore: Ore) -> Int { counts[ore] ?? 0 }
    /// Blocks of 9 of one mineral, for the beacon's pyramid.
    func blocks(of ore: Ore) -> Int { count(ore) / MineStats.perBlock }

    /// A week from Monday: its strokes and the good ones (diamond to coal).
    struct Week: Equatable {
        let start: Date
        var strokes = 0
        var good = 0
        var share: Double { strokes == 0 ? 0 : Double(good) / Double(strokes) }
        /// Il Faro di Surry: 80% good with at least 20 strokes (Nick: "il beacon è quando raggiungi l'80% per una settimana").
        var lit: Bool { strokes >= MineStats.beaconStrokes && share >= MineStats.beaconShare }
    }

    static let beaconShare = 0.8
    static let beaconStrokes = 20

    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        c.minimumDaysInFirstWeek = 4
        return c
    }

    /// Every week with a stroke, oldest first.
    private static func weeks(_ hits: [Hit]) -> [Week] {
        let cal = MineStats.calendar
        var out: [Date: Week] = [:]
        for h in hits {
            guard let start = cal.dateInterval(of: .weekOfYear, for: Date(timeIntervalSince1970: h.end))?.start else { continue }
            var w = out[start] ?? Week(start: start)
            w.strokes += 1
            if h.ore.isGood { w.good += 1 }
            out[start] = w
        }
        return out.values.sorted { $0.start < $1.start }
    }

    /// This week so far.
    var thisWeek: Week {
        let start = MineStats.calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        return weeks.first { $0.start == start } ?? Week(start: start)
    }

    /// The beacons lit: the weeks at 80% (this one too, while it holds).
    var beacons: Int { weeks.filter(\.lit).count }
    var diamonds: Int { count(.diamante) }
    var blocks: Int { diamonds / MineStats.perBlock }
    /// Diamonds on the crafting table, toward the next block.
    var toNext: Int { diamonds % MineStats.perBlock }
    var recent: [Hit] { Array(hits.suffix(MineStats.window)) }

    func isToday(_ hit: Hit) -> Bool { hit.end >= Calendar.current.startOfDay(for: now).timeIntervalSince1970 }

    /// The last 16 strokes in words: how many good, and which way the misses go, with what to do.
    var advice: String {
        let r = recent
        guard !r.isEmpty else { return "Nessun colpo ancora: la prima stima di Claude apre la miniera." }
        let good = r.filter(\.ore.isGood).count
        let dia = r.filter { $0.ore == .diamante }.count
        let head = "\(good) buoni su \(r.count)" + (dia == 0 ? "." : dia == 1 ? ", con 1 diamante." : ", con \(dia) diamanti.")
        let miss = r.filter { !$0.ore.isGood }
        guard !miss.isEmpty else { return head + " Nessuna stima sbagliata: puoi organizzarti sui tempi di Claude." }
        let slow = miss.filter(\.slow).count, fast = miss.count - slow
        let short = "il lavoro era più grosso di come sembrava. Chiedi un pezzo alla volta."
        let long = "il lavoro era più semplice del previsto. Puoi chiedere di più in una volta."
        if miss.count == 1 {
            return head + " L'unica stima sbagliata era troppo " + (slow == 1 ? "corta: " + short : "lunga: " + long)
        }
        let of = " Delle \(miss.count) stime sbagliate, "
        if slow >= 2 * fast { return head + of + (slow == 1 ? "1 era troppo corta: " : "\(slow) erano troppo corte: ") + short }
        if fast >= 2 * slow { return head + of + (fast == 1 ? "1 era troppo lunga: " : "\(fast) erano troppo lunghe: ") + long }
        return head + of + "\(slow) troppo corte e \(fast) troppo lunghe: prendile come ordine di grandezza."
    }

    private static var cache: (key: String, stats: MineStats)?

    /// The mine of the index on disk, made again only when it changes or the day turns: one copy
    /// for the Touch Bar and the iPhone's server (main thread).
    static func current(_ index: URL = TaskStore.indexURL) -> MineStats {
        let key = "\(index.path)|\(fileStamp(index.path))|\(Calendar.current.startOfDay(for: Date()).timeIntervalSince1970)"
        if let cache, cache.key == key { return cache.stats }
        let stats = MineStats(PastTask.loadShared(from: index))
        cache = (key, stats)
        return stats
    }

    /// For TASKETA_DEBUG_GEMS and the tests: 20 strokes, 12 of them diamonds.
    static func sample(now: Date = Date()) -> MineStats {
        let t = now.timeIntervalSince1970
        let reals: [Double] = [300, 300, 330, 300, 900, 300, 380, 300, 300, 700, 300, 300, 2400, 300, 120, 300, 340, 300, 300, 650]
        let tasks = reals.enumerated().map { i, real in
            PastTask(id: "m\(i)", start: t - Double(reals.count - i) * 900 - real, real: real, estimate: 300,
                     range: (200, 450), model: "opus-5-5 xhigh", project: "demo", prompt: "", session: nil)
        }
        return MineStats(tasks, now: now)
    }
}

extension PastTask {
    private static var shared: (key: String, tasks: [PastTask])?

    /// The index's tasks, read once per change of the file for every reader on the main thread
    /// (the gems and the mine, for the Touch Bar and the iPhone's server).
    static func loadShared(from index: URL) -> [PastTask] {
        let key = "\(index.path)|\(fileStamp(index.path))"
        if let shared, shared.key == key { return shared.tasks }
        let tasks = PastTask.load(from: index)
        shared = (key, tasks)
        return tasks
    }
}

/// «primo», «quinto», «decimo»: the blocks in words.
func ordinal(_ n: Int) -> String {
    let words = ["primo", "secondo", "terzo", "quarto", "quinto", "sesto", "settimo", "ottavo", "nono", "decimo"]
    return n >= 1 && n <= words.count ? words[n - 1] : "\(n)°"
}

// MARK: - the look: Minecraft's inventory

enum MC {
    static func grey(_ v: Double) -> Color { Color(red: v, green: v, blue: v) }
    static let panel = grey(0.776)      // #C6C6C6
    static let shade = grey(0.333)      // #555555
    static let slot = grey(0.545)       // #8B8B8B
    static let slotEdge = grey(0.216)   // #373737
    static let ink = grey(0.247)        // #3F3F3F
    static let muted = grey(0.333)
    static let button = grey(0.478)     // #7A7A7A
    static let today = Color(red: 1.0, green: 0.85, blue: 0.29)

    /// Pixelify Sans (OFL, in Resources/miniera/fonts), registered once; false when it is missing.
    static let ready: Bool = {
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("miniera/fonts") else { return false }
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        for url in files where url.pathExtension == "ttf" {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return NSFont(name: "Pixelify Sans", size: 12) != nil || NSFont(name: "PixelifySans-Regular", size: 12) != nil
    }()

    private static var fonts: [String: Font] = [:]

    /// The face at a weight of its own axis, with the ligatures off: Pixelify's «fi» drew as an «A».
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let w: Double = weight == .bold ? 700 : weight == .semibold ? 600 : weight == .medium ? 500 : 400
        let key = "\(size)|\(w)"
        if let hit = fonts[key] { return hit }
        guard ready, let base = NSFont(name: "Pixelify Sans", size: size) ?? NSFont(name: "PixelifySans-Regular", size: size) else {
            return .system(size: size, weight: weight, design: .monospaced)
        }
        let descriptor = base.fontDescriptor.addingAttributes([
            .featureSettings: [[NSFontDescriptor.FeatureKey.typeIdentifier: kLigaturesType,
                                NSFontDescriptor.FeatureKey.selectorIdentifier: kCommonLigaturesOffSelector]],
            .variation: [NSNumber(value: 0x7767_6874): w],   // 'wght'
        ])
        let font = Font(NSFont(descriptor: descriptor, size: size) ?? base)
        fonts[key] = font
        return font
    }

    /// Pixelify's 5 reads as an S and its 2 as a Z: digits come from VT323 (OFL), a pixel face with
    /// clear ones, a little bigger to match.
    static func digits(_ size: CGFloat) -> Font {
        let key = "digits|\(size)"
        if let hit = fonts[key] { return hit }
        guard ready, let face = NSFont(name: "VT323-Regular", size: size * 1.3) else { return font(size) }
        let font = Font(face)
        fonts[key] = font
        return font
    }

    /// A line in the mine's type: letters in Pixelify, digits in VT323.
    static func text(_ s: String, _ size: CGFloat, _ weight: Font.Weight = .regular) -> Text {
        var out = Text(verbatim: "")
        var run = ""
        var inDigits: Bool?
        func flush() {
            guard !run.isEmpty else { return }
            out = out + Text(verbatim: run).font(inDigits == true ? digits(size) : font(size, weight))
            run = ""
        }
        for ch in s {
            let digit = ch.isASCII && ch.isNumber
            if let inDigits, inDigits != digit { flush() }
            inDigits = digit
            run.append(ch)
        }
        flush()
        return out
    }

    /// A line with its key words in bold, marked **like this**.
    static func rich(_ text: String, _ size: CGFloat) -> Text {
        text.components(separatedBy: "**").enumerated().reduce(Text(verbatim: "")) { line, part in
            line + self.text(part.element, size, part.offset % 2 == 1 ? .bold : .regular)
        }
    }
}

/// Light on the top and left edges, dark on the bottom and right: the raised or sunk look of the GUI.
struct Bevel: ViewModifier {
    let top: Color
    let bottom: Color
    var width: CGFloat = 3

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) { top.frame(height: width) }
            .overlay(alignment: .leading) { top.frame(width: width) }
            .overlay(alignment: .bottom) { bottom.frame(height: width) }
            .overlay(alignment: .trailing) { bottom.frame(width: width) }
    }
}

extension View {
    func bevel(_ top: Color, _ bottom: Color, _ width: CGFloat = 3) -> some View { modifier(Bevel(top: top, bottom: bottom, width: width)) }

    /// The inventory's panel: light grey, raised, with a black outline.
    func mcPanel() -> some View {
        background(MC.panel).bevel(.white, MC.shade, 4).padding(2).background(Color.black)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
    }

    /// White text with the hard shadow of Minecraft's labels.
    func mcLabel() -> some View { foregroundStyle(.white).shadow(color: MC.ink, radius: 0, x: 1.5, y: 1.5) }
}

/// A slot of the inventory, sunk: an icon in it, the stack's count in its corner, today's strokes
/// with a yellow bottom edge.
struct MCSlot<Content: View>: View {
    var size: CGFloat = 40
    var count: Int? = nil
    var today = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack { MC.slot; content() }
            .frame(width: size, height: size)
            .bevel(MC.slotEdge, today ? MC.today : .white, 2)
            .overlay(alignment: .bottomTrailing) {
                if let count, count > 0 {
                    MC.text("\(count)", size * 0.34, .medium).mcLabel().padding(.trailing, 3).padding(.bottom, 1)
                }
            }
    }
}

/// The crafting table's grey arrow, as on the recipe.
struct MCArrow: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            var p = Path()
            p.addRect(CGRect(x: 0, y: h * 0.36, width: w * 0.55, height: h * 0.28))
            p.move(to: CGPoint(x: w * 0.5, y: h * 0.12))
            p.addLine(to: CGPoint(x: w, y: h * 0.5))
            p.addLine(to: CGPoint(x: w * 0.5, y: h * 0.88))
            p.closeSubpath()
            ctx.fill(p, with: .color(MC.slot))
        }
        .frame(width: 40, height: 30)
        .accessibilityHidden(true)
    }
}

/// What the mine card keeps behind a button.
enum MineDetail: String, CaseIterable, Identifiable {
    case inventory, guide, styles
    var id: String { rawValue }

    var title: String {
        switch self {
        case .inventory: return "Inventario"
        case .guide: return "A cosa serve"
        case .styles: return "Stili iPhone"
        }
    }

    static var debugOpen: MineDetail? { DashDebug.flags.lazy.compactMap { MineDetail(rawValue: $0) }.first }
}

// MARK: - the card

/// The mine in the dashboard: the crafting table with the diamonds toward the next block, the
/// blocks made, the last 16 strokes (today's with a yellow edge) and what they say, the next style
/// to win. Inventory, what it is for and the iPhone's styles wait behind their buttons: open as
/// soon as the pointer is on one, kept open by a click. Nothing moves.
struct MinieraCard: View {
    let stats: MineStats
    /// For the iPhone's styles won with the golf's rules too.
    var gems = GemStats()
    /// The beacon beside the rest (a wide widget) or under it.
    var wide = true
    @State private var hovered: MineDetail?
    @State private var pinned: MineDetail? = MineDetail.debugOpen

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if wide {
                HStack(alignment: .top, spacing: 24) {
                    main.frame(maxWidth: .infinity, alignment: .leading)
                    MineBeacon(stats: stats).frame(width: 230)
                }
            } else {
                main
                MineBeacon(stats: stats).frame(maxWidth: .infinity)
            }
            details
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .mcPanel()
    }

    private var main: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                MC.text("La miniera", 22, .medium).foregroundStyle(MC.ink)
                MC.text("Ogni stima esatta (entro il 5%) è un diamante. Con 9 diamanti fai un blocco.", 14).foregroundStyle(MC.muted).fixedSize(horizontal: false, vertical: true)
            }
            crafting
            recent
            MC.text(stats.advice, 15).foregroundStyle(MC.ink).fixedSize(horizontal: false, vertical: true)
            MC.text(nextStyle, 15).foregroundStyle(MC.ink).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The crafting table: the diamonds so far toward the next block, the arrow, the blocks made.
    private var crafting: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<3, id: \.self) { col in
                            MCSlot(size: 40) { OreIcon(ore: row * 3 + col < stats.toNext ? .diamante : nil, size: 28) }
                        }
                    }
                }
            }
            MCArrow()
            MCSlot(size: 56, count: stats.blocks) {
                if stats.blocks > 0 { OreIcon(ore: .diamante, file: MineIcons.block, size: 40) }
            }
            VStack(alignment: .leading, spacing: 3) {
                MC.text(stats.blocks == 1 ? "1 blocco di diamante" : "\(stats.blocks) blocchi di diamante", 20, .medium).foregroundStyle(MC.ink)
                MC.text("\(stats.toNext) \(stats.toNext == 1 ? "diamante" : "diamanti") su 9 verso il \(ordinal(stats.blocks + 1)).", 15).foregroundStyle(MC.ink)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    /// The last 16 strokes, two rows of 8.
    private var recent: some View {
        let r = stats.recent
        let anyToday = r.contains { stats.isToday($0) }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                MC.text("Ultimi \(MineStats.window) colpi", 16).foregroundStyle(MC.ink)
                if anyToday { MC.text("bordo giallo: oggi", 13).foregroundStyle(MC.muted) }
            }
            if r.isEmpty {
                MC.text("Ancora nessun colpo.", 14).foregroundStyle(MC.muted)
            } else {
                VStack(spacing: 0) {
                    ForEach(0..<2, id: \.self) { row in
                        HStack(spacing: 0) {
                            ForEach(0..<8, id: \.self) { col in
                                let i = row * 8 + col
                                if i < r.count {
                                    let h = r[i]
                                    MCSlot(size: 40, today: stats.isToday(h)) { OreIcon(ore: h.ore, size: 28) }
                                        .help("\(h.ore.name): \(clock(h.real)) su \(clock(h.estimate)) di stima")
                                } else {
                                    MCSlot(size: 40) { EmptyView() }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var nextStyle: String {
        let won = WidgetTheme.won(gems: gems, mine: stats)
        guard let next = WidgetTheme.allCases.first(where: { !won.contains($0) }) else {
            return "Tutti gli stili del widget iPhone sono tuoi."
        }
        return "Al \(ordinal(next.blocks)) blocco: lo stile \(next.title(.miniera)) del widget iPhone."
    }

    /// The buttons and, under them, the detail open: instant, no animation.
    private var details: some View {
        let open = hovered ?? pinned
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ForEach(MineDetail.allCases) { d in button(d, open: open == d) }
                Spacer(minLength: 0)
            }
            if let d = open {
                panel(d)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .background(MC.grey(0.70))
                    .bevel(MC.slotEdge, .white, 2)
            }
        }
        .contentShape(Rectangle())
        .onHover { inside in if !inside { hovered = nil } }
        .transaction { $0.animation = nil }
    }

    private func button(_ d: MineDetail, open: Bool) -> some View {
        Button { pinned = pinned == d ? nil : d } label: {
            MC.text(d.title, 15).mcLabel()
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(open ? MC.grey(0.55) : MC.button)
                .bevel(MC.grey(0.66), MC.grey(0.29), 2)
                .padding(2).background(pinned == d ? MC.today : Color.black)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in if inside { hovered = d } }
        .help(pinned == d ? "Clic: chiudi" : "Clic: tienilo aperto")
        .accessibilityLabel(d.title)
        .accessibilityHint("Si apre passandoci sopra; un clic lo tiene aperto")
    }

    @ViewBuilder
    private func panel(_ d: MineDetail) -> some View {
        switch d {
        case .inventory: inventory
        case .guide: guide
        case .styles:
            PhoneThemeTiles(won: WidgetTheme.won(gems: gems, mine: stats).map(\.rawValue), mood: .miniera)
        }
    }

    /// Every ore found so far, as stacks, with what earns it.
    private var inventory: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), alignment: .topLeading)], alignment: .leading, spacing: 10) {
                ForEach(Ore.allCases, id: \.self) { ore in
                    HStack(alignment: .top, spacing: 8) {
                        MCSlot(size: 44, count: stats.count(ore)) { OreIcon(ore: ore, size: 30) }
                        VStack(alignment: .leading, spacing: 1) {
                            MC.text(ore.name, 15, .medium).foregroundStyle(MC.ink)
                            MC.text(ore.rule, 13).foregroundStyle(MC.muted).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            MC.text("Le prime cinque sono stime buone, dal diamante al carbone; le altre cinque sbagliate, dalla meno grave alla peggiore. «Volte» vale nei due sensi: il doppio o la metà della stima.", 13).foregroundStyle(MC.muted).fixedSize(horizontal: false, vertical: true)
            if !MineIcons.missing.isEmpty {
                MC.text("Icone di Minecraft che mancano in ~/.claude/task-eta/minerali: \(MineIcons.missing.joined(separator: ", ")). Finché mancano, al loro posto c'è un quadrato colorato.", 13).foregroundStyle(MC.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var guide: some View {
        VStack(alignment: .leading, spacing: 14) {
            MineChain()
            MineScale()
            VStack(alignment: .leading, spacing: 6) {
                MC.rich("Misura quanto puoi **fidarti della stima** che Claude scrive all'inizio di ogni risposta («circa 10 min»). **Non dà un voto** a te né a Claude.", 14)
                MC.rich("Ogni task con la stima è **un colpo di piccone**: più il tempo vero è vicino alla stima, più è prezioso quello che trovi. **Dal diamante al carbone** sono stime su cui puoi organizzarti; **dalla ragnatela alla carne marcia** la stima era lontana, troppo lunga o troppo corta.", 14)
                MC.rich("Il fine: **9 diamanti fanno un blocco**, e **una settimana con l'80% di stime buone accende un Faro di Surry**. Ogni settimana riuscita è un faro in più. Niente punti da contare.", 14)
                MC.rich("Sotto gli ultimi 16 colpi c'è **da che parte sbagliano le stime**: troppo corte vuol dire task più grossi di come sembravano, troppo lunghe task più semplici.", 14)
            }
            .foregroundStyle(MC.ink).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The game in one line: a task, the find, 9 diamonds, a block, the beacon lit.
struct MineChain: View {
    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            step("un task con la stima") {
                Image(systemName: "timer").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
            }
            MCArrow().scaleEffect(0.7).padding(.top, 12)
            step("stima entro il 5%: un diamante") { OreIcon(ore: .diamante, size: 28) }
            MCArrow().scaleEffect(0.7).padding(.top, 12)
            step("9 diamanti") {
                VStack(spacing: 1) {
                    ForEach(0..<3, id: \.self) { _ in
                        HStack(spacing: 1) { ForEach(0..<3, id: \.self) { _ in OreIcon(ore: .diamante, size: 10) } }
                    }
                }
            }
            MCArrow().scaleEffect(0.7).padding(.top, 12)
            step("1 blocco") { BlockCell(ore: .diamante, size: 28) }
            MCArrow().scaleEffect(0.7).padding(.top, 12)
            step("una settimana all'80%: il Faro di Surry") {
                if let image = MineIcons.image(MineIcons.beacon) {
                    Image(nsImage: image).interpolation(.none).resizable().scaledToFit().frame(width: 30, height: 30)
                } else {
                    BlockCell(ore: .diamante, size: 28)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func step<Icon: View>(_ caption: String, @ViewBuilder icon: () -> Icon) -> some View {
        let drawn = icon()
        return VStack(spacing: 5) {
            MCSlot(size: 44) { drawn }
            MC.text(caption, 12).foregroundStyle(MC.ink).multilineTextAlignment(.center)
                .frame(width: 92).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The ten finds in order, best to worst, with when each comes: five good, then five bad.
struct MineScale: View {
    private let marks = ["5%", "25%", "forchetta", "×1,5", "×2", "×3", "×5", "×7", "×10", "oltre"]

    var body: some View {
        let ores = Ore.allCases
        HStack(alignment: .top, spacing: 14) {
            group("Stime buone", Array(ores.prefix(5)), Array(marks.prefix(5)), good: true)
            group("Stime sbagliate", Array(ores.suffix(5)), Array(marks.suffix(5)), good: false)
        }
        .accessibilityElement(children: .combine)
    }

    private func group(_ title: String, _ ores: [Ore], _ marks: [String], good: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            MC.text(title, 13, .bold).foregroundStyle(good ? Color(red: 0.12, green: 0.42, blue: 0.20) : Color(red: 0.55, green: 0.13, blue: 0.13))
            HStack(spacing: 0) {
                ForEach(Array(zip(ores, marks)), id: \.0) { ore, mark in
                    VStack(spacing: 3) {
                        MCSlot(size: 38) { OreIcon(ore: ore, size: 26) }.help("\(ore.name): \(ore.rule)")
                        MC.text(mark, 11).foregroundStyle(MC.ink).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(width: 44)
                }
            }
        }
    }
}

/// Il Faro di Surry, Minecraft's beacon, on its pyramid seen from the side: three levels of 3, 5 and
/// 7 blocks, 15 in all. The pyramid is this week: it fills as the week's good estimates go toward
/// 80%, and the light goes on at 80% with at least 20 strokes. Every week that makes it is one more
/// beacon. The slider picks what the pyramid is built of (diamond, emerald, gold, iron or coal) and
/// says how many blocks of it you have. Nothing moves.
struct MineBeacon: View {
    let stats: MineStats
    @State private var base: Ore = MineBeacon.debugBase ?? .diamante
    /// For a snapshot: TASKETA_DEBUG_DASH=faro-oro (or faro-ferro…) starts the slider there.
    static var debugBase: Ore? { DashDebug.flags.lazy.compactMap { $0.hasPrefix("faro-") ? Ore(rawValue: String($0.dropFirst(5))) : nil }.first }
    /// The levels, top to bottom.
    static let rows = [3, 5, 7]
    static var size: Int { rows.reduce(0, +) }
    private let cell: CGFloat = 26

    /// Blocks in each level, top to bottom, the pyramid laid from the bottom row.
    static func fill(_ placed: Int) -> [Int] {
        var left = max(0, placed)
        return rows.reversed().map { row -> Int in
            let n = min(row, left)
            left -= n
            return n
        }.reversed()
    }

    /// «1 colpo», «20 colpi».
    static func strokes(_ n: Int) -> String { n == 1 ? "1 colpo" : "\(n) colpi" }

    /// Blocks laid for a week at this share: all 15 at 80%.
    static func placed(share: Double) -> Int { min(size, Int((Double(size) * share / MineStats.beaconShare).rounded(.down))) }

    var body: some View {
        let week = stats.thisWeek
        let lit = week.lit
        let placed = MineBeacon.placed(share: week.share)
        let pct = Int((week.share * 100).rounded(.down))   // 79.5% must not read «80%» while the beacon is off
        VStack(spacing: 10) {
            MC.text("Il Faro di Surry", 18, .medium).foregroundStyle(MC.ink)
            MCSlider(options: Ore.beaconBases, selection: $base)
            MC.text("La piramide è fatta \(base.ofName)", 12).foregroundStyle(MC.muted)
            VStack(spacing: 0) {
                light(lit)
                beaconBlock(lit)
                ForEach(Array(zip(MineBeacon.rows, MineBeacon.fill(placed)).enumerated()), id: \.offset) { _, level in
                    HStack(spacing: 0) {
                        ForEach(0..<level.0, id: \.self) { i in
                            if i < level.1 { BlockCell(ore: base, size: cell) } else { emptyCell }
                        }
                    }
                }
            }
            MC.rich(week.strokes == 0 ? "Questa settimana nessun colpo ancora: il faro si accende con **l'80% di stime buone** (dal diamante al carbone)."
                    : lit ? "**Acceso**: questa settimana \(pct)% di stime buone (dal diamante al carbone) su \(MineBeacon.strokes(week.strokes))."
                    : "La piramide è questa settimana: **\(placed == 1 ? "1 blocco" : "\(placed) blocchi") su \(MineBeacon.size)**. Stime buone (dal diamante al carbone) al **\(pct)%** su \(MineBeacon.strokes(week.strokes)); il faro si accende all'**80%**"
                        + (week.strokes < MineStats.beaconStrokes ? ", con almeno \(MineStats.beaconStrokes) colpi." : "."), 14)
                .foregroundStyle(MC.ink).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 4) {
                MC.text(stats.beacons == 1 ? "1 faro acceso" : "\(stats.beacons) fari accesi", 14, .medium).foregroundStyle(MC.ink)
                ForEach(0..<min(stats.beacons, 8), id: \.self) { _ in
                    if let image = MineIcons.image(MineIcons.beacon) {
                        Image(nsImage: image).interpolation(.none).resizable().frame(width: 16, height: 16)
                    }
                }
            }
            .help("Una settimana da lunedì a domenica con l'80% di stime buone (dal diamante al carbone) e almeno 20 colpi è un faro in più.")
        }
        .accessibilityElement(children: .combine)
    }

    /// The light from the beacon up, white in a pale cyan: there only once it is lit.
    private func light(_ lit: Bool) -> some View {
        ZStack {
            if lit {
                Rectangle().fill(Color(red: 0.72, green: 0.94, blue: 1.0).opacity(0.6)).frame(width: cell * 0.9)
                Rectangle().fill(Color.white.opacity(0.95)).frame(width: cell * 0.36)
            }
        }
        .frame(height: lit ? 70 : 18)   // off, only a little room above the beacon
    }

    @ViewBuilder
    private func beaconBlock(_ lit: Bool) -> some View {
        if let image = MineIcons.image(MineIcons.beacon) {
            Image(nsImage: image).interpolation(.none).resizable().scaledToFit().frame(width: cell, height: cell)
                .saturation(lit ? 1 : 0.15).brightness(lit ? 0 : -0.3)   // off: grey and dark, lit: its own cyan
        } else {
            Rectangle().fill(lit ? Color(red: 0.72, green: 0.94, blue: 1.0) : MC.grey(0.42))
                .overlay(Rectangle().strokeBorder(lit ? Color(red: 0.2, green: 0.6, blue: 0.7) : MC.slotEdge, lineWidth: 2))
                .overlay(Rectangle().fill(lit ? Color.white : MC.grey(0.3)).frame(width: cell * 0.35, height: cell * 0.35))
                .frame(width: cell, height: cell)
        }
    }

    private var emptyCell: some View {
        MC.slot.opacity(0.45).frame(width: cell, height: cell).bevel(MC.grey(0.45), MC.grey(0.85), 1)
    }
}

/// A block of 9 of a mineral: Minecraft's block when it is in the folder, else a full square of its colour.
struct BlockCell: View {
    let ore: Ore
    var size: CGFloat = 26

    var body: some View {
        if let image = MineIcons.image(ore.blockFile) {
            Image(nsImage: image).interpolation(.none).resizable().scaledToFit().frame(width: size, height: size)
        } else {
            Rectangle().fill(Color(nsColor: ore.tones.light))
                .overlay(Rectangle().strokeBorder(Color(nsColor: ore.tones.deep), lineWidth: 2))
                .frame(width: size, height: size)
        }
    }
}

/// A slider in Minecraft's look: the minerals as stops on a sunk track, the knob a raised button
/// under the one picked. Drag along it or click a stop.
struct MCSlider: View {
    let options: [Ore]
    @Binding var selection: Ore
    private let stop: CGFloat = 44

    var body: some View {
        let i = CGFloat(options.firstIndex(of: selection) ?? 0)
        ZStack(alignment: .topLeading) {
            MC.slot.bevel(MC.slotEdge, .white, 2)   // a slot's grey, so the coal shows
            MC.button.frame(width: stop - 4, height: stop - 4).bevel(MC.grey(0.66), MC.grey(0.29), 2)
                .offset(x: i * stop + 2, y: 2)
            HStack(spacing: 0) {
                ForEach(options, id: \.self) { o in
                    OreIcon(ore: o, size: 26).frame(width: stop, height: stop).opacity(o == selection ? 1 : 0.7)
                        .help("Piramide \(o.ofName)")
                }
            }
        }
        .frame(width: stop * CGFloat(options.count), height: stop)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { v in
            let k = min(options.count - 1, max(0, Int(v.location.x / stop)))
            if options[k] != selection { selection = options[k] }
        })
        .accessibilityElement()
        .accessibilityLabel("Minerale del faro")
        .accessibilityValue(selection.name)
        .accessibilityAdjustableAction { direction in
            let k = options.firstIndex(of: selection) ?? 0
            switch direction {
            case .increment: selection = options[min(options.count - 1, k + 1)]
            case .decrement: selection = options[max(0, k - 1)]
            @unknown default: break
            }
        }
    }
}

/// The mine in a widget one row high: the blocks and the diamonds toward the next.
struct MinieraStrip: View {
    let stats: MineStats

    var body: some View {
        HStack(spacing: 12) {
            MCSlot(size: 40, count: stats.blocks) { OreIcon(ore: .diamante, file: MineIcons.block, size: 28) }
            VStack(alignment: .leading, spacing: 2) {
                MC.text(stats.blocks == 1 ? "1 blocco di diamante" : "\(stats.blocks) blocchi di diamante", 16, .medium).foregroundStyle(MC.ink)
                MC.text("\(stats.toNext) su 9 verso il \(ordinal(stats.blocks + 1))", 13).foregroundStyle(MC.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .mcPanel()
    }
}

enum MineTest {
    static func failures() -> [String] {
        var out: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { out.append(what) } }
        let range = (low: 200.0, high: 450.0)
        func ore(_ real: Double, est: Double = 300) -> Ore { Ore(real: real, estimate: est, range: range) }
        check(ore(300) == .diamante && ore(315) == .diamante && ore(285) == .diamante && ore(324) == .smeraldo, "diamond within 5%")
        check(Ore(real: 34, estimate: 24, range: nil) != .diamante, "no 10 second floor")
        check(ore(360) == .smeraldo && ore(245) == .smeraldo, "emerald within 25%")
        check(ore(420) == .oro && ore(210) == .oro, "gold inside the range")
        check(Ore(real: 420, estimate: 300, range: (250, 400)) == .ferro, "iron outside the range, within 1.5 times")
        check(ore(500) == .carbone && ore(160) == .carbone, "coal within twice")
        check(ore(800) == .ragnatela && ore(110) == .ragnatela, "cobweb up to 3 times")
        check(ore(1400) == .patata && ore(70) == .patata, "potato up to 5 times")
        check(ore(2000) == .polvere && ore(50) == .polvere, "gunpowder up to 7 times")
        check(ore(2900) == .occhio && ore(31) == .occhio, "spider eye up to 10 times")
        check(ore(3100) == .marcia && ore(25) == .marcia, "rotten flesh past 10 times")
        check(Ore.allCases.filter(\.isGood).count == 5 && !Ore.ragnatela.isGood && Ore.carbone.isGood, "five good, five bad")
        check(MineBeacon.fill(8) == [0, 1, 7] && MineBeacon.fill(15) == [3, 5, 7] && MineBeacon.fill(40) == [3, 5, 7], "the pyramid from the bottom")
        check(MineBeacon.placed(share: 0.8) == 15 && MineBeacon.placed(share: 0.4) == 7 && MineBeacon.placed(share: 1) == 15, "the week fills the pyramid")
        let week = MineStats.Week(start: Date(), strokes: 20, good: 16)
        check(week.lit && !MineStats.Week(start: Date(), strokes: 19, good: 19).lit && !MineStats.Week(start: Date(), strokes: 30, good: 23).lit, "a beacon at 80% with 20 strokes")
        let s = MineStats.sample()
        check(s.diamonds == 12 && s.blocks == 1 && s.toNext == 3, "blocks of 9: \(s.diamonds) \(s.blocks) \(s.toNext)")
        check(s.recent.count == 16, "the last 16")
        check(s.weeks.reduce(0) { $0 + $1.strokes } == s.hits.count, "weeks hold every stroke")
        check(MineStats().advice.hasPrefix("Nessun colpo"), "advice when empty")
        check(s.advice.contains("troppo corte"), "advice on the misses: \(s.advice)")
        check(ordinal(1) == "primo" && ordinal(10) == "decimo" && ordinal(12) == "12°", "ordinals")
        check(WidgetTheme.allCases.map(\.blocks) == [1, 5, 10], "styles by blocks")
        return out
    }
}
