// Variables used by Scriptable.
// These must be at the very top of the file. Do not edit.
// icon-color: deep-purple; icon-glyph: stopwatch;

// TaskETA sull'iPhone: i task di Claude Code del Mac, letti dal Mac stesso sulla stessa Wi-Fi
// (TaskETA.app > Impostazioni > iPhone). Fuori da quella rete il Mac non si raggiunge e il widget
// mostra gli ultimi dati in grigio. Un solo script per tutte le misure: Home piccolo, medio e
// grande; blocco schermo rotondo, rettangolare e in riga sopra l'ora.
// TaskETA.app scrive qui sotto l'indirizzo e il codice del tuo Mac: non serve toccare altro.

const MAC = "__TASKETA_URL__"
const TOKEN = "__TASKETA_TOKEN__"

// The Mac app's light look: white glass, dark text, the bars' colours light to deep per pace.
const PACE = {
  green: ["#5EE0C4", "#2EBF70"],
  yellow: ["#FFD66B", "#FF9E1C"],
  red: ["#FF8A5C", "#F0386B"],
  grey: ["#A8A8A8", "#737373"],
  neutral: ["#8AB4FF", "#4C7DFF"],
}
// The pace as text: yellow is too light to read on white.
const PACE_TEXT = { green: "#28A745", yellow: "#F28C0D", red: "#F0386B", grey: "#8E8E93", neutral: "#007AFF" }
const PRIMARY = new Color("#1D1D1F")
const SECONDARY = new Color("#86868B")
const TERTIARY = new Color("#AEAEB2")
const ORANGE = "#FF9500"
const GREEN = "#34C759"
const WHITE = Color.white()
const dim = (alpha) => new Color("#FFFFFF", alpha)
const ink = (alpha) => new Color("#000000", alpha)

// ---- data

async function load() {
  const fm = FileManager.local()
  const cache = fm.joinPath(fm.documentsDirectory(), "taskETA-ultimo.json")
  let problem = "Mac fuori rete"
  let detail = null // the error itself, shown when you run the script in the app
  try {
    const req = new Request(MAC + "/status")
    req.headers = { Authorization: "Bearer " + TOKEN }
    req.timeoutInterval = 6
    const data = await req.loadJSON()
    const code = req.response && req.response.statusCode
    if (code === 200 && data && data.v === 1) {
      data.at = Date.now()
      fm.writeString(cache, JSON.stringify(data))
      return { data, online: true, problem: null }
    }
    problem = code === 401 ? "Codice cambiato: rimetti lo script" : "Risposta strana dal Mac"
  } catch (e) {
    detail = (e && e.message) || String(e)
  }
  const old = fm.fileExists(cache) ? JSON.parse(fm.readString(cache)) : null
  return { data: old, online: false, problem, detail }
}

// ---- words and numbers, as on the Mac

function clock(seconds) {
  const s = Math.max(0, Math.round(seconds))
  if (s < 60) return s + "s"
  return Math.floor(s / 60) + "m" + String(s % 60).padStart(2, "0") + "s"
}
const approx = (seconds) => "~" + Math.max(1, Math.round(seconds / 60)) + " min"
function minuteRange(low, high) {
  const lo = Math.max(1, Math.floor(low / 60))
  const hi = Math.max(lo, Math.ceil(high / 60))
  return lo === hi ? lo + " min" : lo + "-" + hi + " min"
}
const live = (t) => t.state === "running" || t.state === "background"
const over = (t) => !!t.over

function hhmm(ms) {
  const df = new DateFormatter()
  df.useNoDateStyle()
  df.useShortTimeStyle()
  return df.string(new Date(ms))
}

// The bar's right side: "stima ~2 min (1-3 min)" while within the estimate, "stima ~2 min" after.
function estimateText(t, short) {
  if (!t.estimate) return short ? "" : "senza stima"
  const est = approx(t.estimate)
  if (short) return est
  if (t.state !== "done" && !over(t) && t.low != null && t.high > t.low) {
    return "stima " + est + " (" + minuteRange(t.low, t.high) + ")"
  }
  return "stima " + est
}

// The note under the bar, as on the Mac.
function noteOf(t) {
  switch (t.state) {
    case "waiting": return t.waiting
    case "running": return t.overText
    case "background": return t.overText || "job in background"
    case "stale": return "fermo"
    case "done": {
      const at = t.end ? "alle " + hhmm(t.end * 1000) : null
      return [t.over, at].filter(Boolean).join(", ") || null
    }
  }
  return null
}

const BADGE = {
  running: ["circle.fill", "in corso", GREEN],
  waiting: ["hand.raised.fill", "ti aspetta", ORANGE],
  background: ["hourglass", "in background", "#8E8E93"],
  stale: ["pause.circle", "fermo", "#8E8E93"],
  done: ["checkmark", "fatto", "#8E8E93"],
}

// The header's counts: "1 ti aspetta  4 in corso", or what finished when nothing runs.
function countParts(d) {
  const parts = []
  if (d.waiting) parts.push([d.waiting + " ti aspetta", ORANGE])
  if (d.running || !d.done) parts.push([d.running + " in corso", null])
  else parts.push([d.done === 1 ? "1 fatto" : d.done + " fatti", null])
  return parts
}

// ---- drawing

function rgb(hex) {
  return [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16))
}
function mix(a, b, t) {
  const [x, y] = [rgb(a), rgb(b)]
  return "#" + x.map((v, i) => Math.round(v + (y[i] - v) * t).toString(16).padStart(2, "0")).join("")
}

function canvas(width, height) {
  const ctx = new DrawContext()
  ctx.size = new Size(width, height)
  ctx.opaque = false
  ctx.respectScreenScale = true
  return ctx
}

// The Mac's bar: grey track, the likely range a shade darker, the elapsed time filled light to
// deep in the pace's colours, stripes past the estimate, light from above, notches at the
// estimate. The capsule comes from the stack's rounded corners.
function barImage(t, width, height, mono) {
  const scale = Math.max(t.elapsed * 1.05, (t.high || 0) * 1.15, (t.estimate || 0) * 1.3, 30)
  const x = (s) => Math.min(width, (Math.max(0, s) / scale) * width)
  const fill = Math.min(width, Math.max(height, x(t.elapsed)))
  const ctx = canvas(width, height)
  ctx.setFillColor(mono ? dim(0.18) : ink(0.07))
  ctx.fillRect(new Rect(0, 0, width, height))
  if (t.low != null && t.high != null && t.high > t.low) {
    ctx.setFillColor(mono ? dim(0.12) : ink(0.06))
    ctx.fillRect(new Rect(x(t.low), 0, Math.max(3, x(t.high) - x(t.low)), height))
  }
  const [a, b] = mono ? ["#FFFFFF", "#FFFFFF"] : PACE[t.pace] || PACE.neutral
  const steps = Math.max(1, Math.ceil(fill / 3))
  for (let i = 0; i < steps; i++) {
    const color = new Color(mix(a, b, steps === 1 ? 1 : i / (steps - 1)), mono ? 0.45 : 1)
    ctx.setFillColor(color)
    ctx.fillRect(new Rect((fill / steps) * i, 0, fill / steps + 0.6, height))
  }
  const est = t.estimate ? x(t.estimate) : null
  if (est != null && est < fill - 1) {
    // Diagonal stripes from the estimate to the end of the fill.
    const stripes = new Path()
    for (let x0 = est - height; x0 < fill; x0 += 6) {
      const t0 = Math.max(0, (est - x0) / height)
      const t1 = Math.min(1, (fill - x0) / height)
      if (t1 <= t0) continue
      stripes.move(new Point(x0 + t0 * height, height - t0 * height))
      stripes.addLine(new Point(x0 + t1 * height, height - t1 * height))
    }
    ctx.addPath(stripes)
    ctx.setStrokeColor(t.pace === "yellow" ? ink(0.15) : dim(0.3))
    ctx.setLineWidth(2)
    ctx.strokePath()
  }
  if (!mono) {
    for (let i = 0; i < 4; i++) {
      ctx.setFillColor(dim(0.32 * (1 - i / 4)))
      ctx.fillRect(new Rect(0, (height / 8) * i, fill, height / 8))
    }
  }
  if (est != null) {
    const notch = Math.max(3, height * 0.2)
    ctx.setFillColor(mono ? dim(0.9) : ink(0.6))
    ctx.fillRect(new Rect(Math.min(width - 1.5, Math.max(0, est - 0.75)), 0, 1.5, notch))
    ctx.fillRect(new Rect(Math.min(width - 1.5, Math.max(0, est - 0.75)), height - notch, 1.5, notch))
  }
  return { image: ctx.getImage(), fill }
}

// The round lock screen widget's ring: the share of the estimate gone by, full once past it.
function ring(frac, size, line) {
  const ctx = canvas(size, size)
  const c = size / 2
  const rad = c - line / 2
  const circle = new Path()
  circle.addEllipse(new Rect(line / 2, line / 2, size - line, size - line))
  ctx.addPath(circle)
  ctx.setStrokeColor(dim(0.25))
  ctx.setLineWidth(line)
  ctx.strokePath()
  const f = Math.min(Math.max(frac, 0), 1)
  if (f > 0) {
    const n = Math.max(2, Math.ceil(90 * f))
    const points = []
    for (let i = 0; i <= n; i++) {
      const angle = -Math.PI / 2 + 2 * Math.PI * f * (i / n)
      points.push(new Point(c + rad * Math.cos(angle), c + rad * Math.sin(angle)))
    }
    const arc = new Path()
    arc.addLines(points)
    ctx.addPath(arc)
    ctx.setStrokeColor(WHITE)
    ctx.setLineWidth(line)
    ctx.strokePath()
    ctx.setFillColor(WHITE)
    for (const p of [points[0], points[points.length - 1]]) {
      ctx.fillEllipse(new Rect(p.x - line / 2, p.y - line / 2, line, line))
    }
  }
  return ctx.getImage()
}

// ---- building blocks

const FONTS = {
  regular: (s) => Font.regularRoundedSystemFont(s),
  medium: (s) => Font.mediumRoundedSystemFont(s),
  semibold: (s) => Font.semiboldRoundedSystemFont(s),
  bold: (s) => Font.boldRoundedSystemFont(s),
  title: (s) => Font.mediumSystemFont(s),
}

function text(stack, s, size, o = {}) {
  const t = stack.addText(s)
  t.font = FONTS[o.weight || "medium"](size)
  t.textColor = o.color || PRIMARY
  if (o.alpha != null) t.textOpacity = o.alpha
  t.lineLimit = o.lines || 1
  t.minimumScaleFactor = o.scale || 0.8
  return t
}

function symbol(stack, name, size, color) {
  const sym = SFSymbol.named(name)
  sym.applyFont(Font.semiboldSystemFont(size))
  const img = stack.addImage(sym.image)
  img.imageSize = new Size(size, size)
  img.tintColor = new Color(color)
  return img
}

// The state on the right of the title: "● in corso", "✋ ti aspetta", "fatto"…
function badge(stack, t, size) {
  const [name, label, color] = BADGE[t.state] || BADGE.running
  const b = stack.addStack()
  b.layoutHorizontally()
  b.centerAlignContent()
  b.spacing = 3
  symbol(b, name, size - 2, color)
  text(b, label, size, { weight: "semibold", color: new Color(color) })
}

// The bar with its times inside: the elapsed time on the left (ticking by itself while the task
// runs), the estimate on the right, each dark over the track and light over the fill.
function bar(parent, t, d, online, width, height, o = {}) {
  const { image, fill } = barImage(t, width, height, o.mono)
  const s = parent.addStack()
  s.size = new Size(width, height)
  s.backgroundImage = image
  s.cornerRadius = height / 2
  s.layoutHorizontally()
  s.centerAlignContent()
  s.setPadding(0, 8, 0, 8)
  const size = Math.min(12, height * 0.62)
  const onFill = (x) => fill >= x
  const lightInk = t.pace === "yellow" ? ink(0.78) : WHITE
  const color = (x) => (o.mono ? WHITE : onFill(x) ? lightInk : PRIMARY)
  if (online && live(t)) {
    const date = s.addDate(new Date(d.at - t.elapsed * 1000))
    date.applyTimerStyle()
    date.font = Font.semiboldRoundedSystemFont(size)
    date.textColor = color(52)
    date.lineLimit = 1
  } else {
    const lead = t.state === "done" && !o.short ? "reale " + clock(t.elapsed) : clock(t.elapsed)
    text(s, lead, size, { weight: "semibold", color: color(lead.length * 6.5 + 10) })
    s.addSpacer()
  }
  const right = estimateText(t, o.short)
  if (right) text(s, right, size, { weight: "medium", color: color(width - right.length * 6 - 10) })
}

// One task as a row of the Mac's list: title and state, the bar, folder and model with the note.
function row(parent, t, d, online, width, o = {}) {
  const card = parent.addStack()
  card.layoutVertically()
  card.spacing = 4
  let inner = width
  if (t.state === "waiting") {
    card.backgroundColor = new Color(ORANGE, 0.1)
    card.borderColor = new Color(ORANGE, 0.35)
    card.borderWidth = 1
    card.cornerRadius = 12
    card.setPadding(6, 8, 6, 8)
    inner = width - 16
  }
  const top = card.addStack()
  top.layoutHorizontally()
  top.centerAlignContent()
  text(top, t.name, o.title || 13, { weight: "title", alpha: t.state === "done" || t.state === "stale" ? 0.8 : 1 })
  top.addSpacer(6)
  badge(top, t, 11)
  bar(card, t, d, online, inner, o.barHeight || 16)
  if (o.footer === false) return
  const foot = card.addStack()
  foot.layoutHorizontally()
  foot.centerAlignContent()
  foot.spacing = 5
  text(foot, t.folder, 10.5, { color: SECONDARY })
  if (o.model !== false && t.model) text(foot, t.model, 10.5, { color: TERTIARY })
  foot.addSpacer()
  const note = noteOf(t)
  if (!note) return
  const flagged = over(t) && t.state !== "stale" && t.state !== "done"
  const color = t.state === "waiting" ? ORANGE : flagged ? PACE_TEXT[t.pace] || PACE_TEXT.neutral : "#86868B"
  const pill = foot.addStack()
  if (flagged) {
    pill.backgroundColor = new Color(color, 0.12)
    pill.cornerRadius = 7
    pill.setPadding(1, 6, 1, 6)
  }
  text(pill, note, 10.5, { weight: flagged || t.state === "waiting" ? "semibold" : "regular", color: new Color(color) })
}

function background(w, online) {
  const g = new LinearGradient()
  g.colors = online ? [new Color("#FFFFFF"), new Color("#F2F2F5")] : [new Color("#F4F4F6"), new Color("#E6E6EA")]
  g.locations = [0, 1]
  g.startPoint = new Point(0, 0)
  g.endPoint = new Point(0, 1)
  w.backgroundGradient = g
}

// "⏱ Task di Claude Code" on the left, the counts on the right, as at the top of the Mac's list.
function header(w, d, online, problem, o = {}) {
  const h = w.addStack()
  h.layoutHorizontally()
  h.centerAlignContent()
  h.spacing = 5
  symbol(h, "timer", 13, "#86868B")
  if (!o.short) text(h, "Task di Claude Code", 13, { weight: "semibold", color: SECONDARY })
  h.addSpacer()
  if (!d) return text(h, problem, 11, { color: SECONDARY })
  if (!online) return text(h, "fuori rete dalle " + hhmm(d.at), 11, { weight: "semibold", color: SECONDARY })
  // The small one has room for the first count only: who waits for you, else what runs.
  for (const [label, color] of countParts(d).slice(0, o.short ? 1 : 2)) {
    text(h, label, 12, { weight: "semibold", color: color ? new Color(color) : SECONDARY })
  }
}

function empty(w) {
  w.addSpacer()
  text(w, "Nessun task nell'ultima ora: appena Claude lavora, compare qui.", 12, { color: TERTIARY, lines: 3 })
  w.addSpacer()
}

// The task a small widget shows: the one waiting for you, else the longest running, else the last.
function lead(d) {
  return d.tasks.find((t) => t.state === "waiting") || d.longest || d.tasks[0]
}

// ---- gems: the estimates as a round of golf (computed on the Mac, see Gems.swift)

// Light, mid and deep tone of each cut, as in the dashboard.
const GEM = {
  diamond: { tones: ["#E3F7FF", "#8FD9F5", "#4FB3E0"], hole: "Hole in one", ink: "#2A8FC0" },
  sapphire: { tones: ["#8AB5FF", "#4D7DFF", "#2E54D4"], hole: "Birdie", ink: "#2E54D4" },
  emerald: { tones: ["#5EE0C4", "#2EBF70", "#1C8F52"], hole: "Par", ink: "#1C8F52" },
  pebble: { tones: ["#DBDBDB", "#C2C2C2", "#A3A3A3"], hole: "Bogey", ink: "#8E8E93" },
}

function fmt(n) {
  return String(Math.round(n)).replace(/\B(?=(\d{3})+(?!\d))/g, ".")
}

function poly(ctx, points, color) {
  const p = new Path()
  p.addLines(points)
  p.closeSubpath()
  ctx.addPath(p)
  ctx.setFillColor(color)
  ctx.fillPath()
}

// A cut gem seen from the side: table, crown and pavilion facets, a glint. Mono (lock screen):
// the same facets in shades of white. A pebble is a round stone; null, an empty slot.
function drawGem(ctx, kind, x, y, s, mono) {
  if (!kind) {
    ctx.setStrokeColor(mono ? dim(0.35) : ink(0.16))
    ctx.setLineWidth(1)
    ctx.strokeEllipse(new Rect(x + s * 0.22, y + s * 0.22, s * 0.56, s * 0.56))
    return
  }
  const g = GEM[kind] || GEM.pebble
  const tone = (i, a = 1) => (mono ? dim([0.95, 0.7, 0.45][i] * a) : new Color(g.tones[i], a))
  if (kind === "pebble") {
    ctx.setFillColor(mono ? dim(0.35) : new Color(g.tones[1]))
    ctx.fillEllipse(new Rect(x + s * 0.12, y + s * 0.32, s * 0.76, s * 0.52))
    ctx.setFillColor(mono ? dim(0.2) : new Color(g.tones[0]))
    ctx.fillEllipse(new Rect(x + s * 0.28, y + s * 0.38, s * 0.3, s * 0.14))
    return
  }
  const P = (px, py) => new Point(x + px * s, y + py * s)
  const c = 0.34
  poly(ctx, [P(0.26, 0.08), P(0.74, 0.08), P(0.62, c), P(0.38, c)], tone(0))
  poly(ctx, [P(0.26, 0.08), P(0.38, c), P(0.04, c)], tone(1))
  poly(ctx, [P(0.74, 0.08), P(0.96, c), P(0.62, c)], tone(1, 0.85))
  poly(ctx, [P(0.04, c), P(0.38, c), P(0.5, 0.95)], tone(1))
  poly(ctx, [P(0.38, c), P(0.62, c), P(0.5, 0.95)], tone(0, 0.9))
  poly(ctx, [P(0.62, c), P(0.96, c), P(0.5, 0.95)], tone(2))
  if (!mono) {
    ctx.setFillColor(dim(0.95))
    ctx.fillEllipse(new Rect(x + s * 0.34, y + s * 0.12, s * 0.1, s * 0.08))
  }
}

// Today's round: one slot per hole of the 18, the played ones with their gem, in `rows` rows.
function scorecard(holes, size, gap, rows, mono, slots = 18) {
  const perRow = Math.ceil(slots / rows)
  const ctx = canvas(perRow * size + (perRow - 1) * gap, rows * size + (rows - 1) * gap)
  for (let i = 0; i < slots; i++) {
    const r = Math.floor(i / perRow), col = i % perRow
    drawGem(ctx, holes[i] || null, col * (size + gap), r * (size + gap), size, mono)
  }
  return ctx.getImage()
}

function gemImage(kind, size, mono) {
  const ctx = canvas(size, size)
  drawGem(ctx, kind, 0, 0, size, mono)
  return ctx.getImage()
}

// The way to the next level: a thin bar of the app, emerald.
function levelBar(g, width, height) {
  const ctx = canvas(width, height)
  const r = height / 2
  const track = new Path()
  track.addRoundedRect(new Rect(0, 0, width, height), r, r)
  ctx.addPath(track)
  ctx.setFillColor(ink(0.07))
  ctx.fillPath()
  const share = g.next ? Math.min(1, Math.max(0, (g.points - g.floor) / Math.max(1, g.next - g.floor))) : 1
  const fill = Math.max(height, width * share)
  const steps = Math.max(1, Math.ceil(fill / 3))
  for (let i = 0; i < steps; i++) {
    ctx.setFillColor(new Color(mix(PACE.green[0], PACE.green[1], steps === 1 ? 1 : i / (steps - 1))))
    ctx.fillRect(new Rect(r + ((fill - height) / steps) * i, 0, (fill - height) / steps + 0.6, height))
  }
  ctx.setFillColor(new Color(PACE.green[0]))
  ctx.fillEllipse(new Rect(0, 0, height, height))
  ctx.setFillColor(new Color(PACE.green[1]))
  ctx.fillEllipse(new Rect(fill - height, 0, height, height))
  return ctx.getImage()
}

function image(stack, img, w, h) {
  const i = stack.addImage(img)
  i.imageSize = new Size(w, h)
  return i
}

const gemsToday = (g) => ["diamond", "sapphire", "emerald"].reduce((n, k) => n + (g.todayGems[k] || 0), 0)
const challengeText = (g) => g.challengeProgress >= g.challengeGoal
  ? "Sfida di oggi vinta: " + g.challenge
  : "Sfida di oggi: " + g.challenge + ", " + fmt(Math.min(g.challengeProgress, g.challengeGoal)) + " di " + fmt(g.challengeGoal)

// A hole that just ended, shown off: its gem, its golf name and its points.
function freshLine(stack, g, size) {
  const row = stack.addStack()
  row.layoutHorizontally()
  row.centerAlignContent()
  row.spacing = 5
  image(row, gemImage(g.fresh, size + 4), size + 4, size + 4)
  const gem = GEM[g.fresh] || GEM.pebble
  text(row, gem.hole + (g.fresh === "pebble" ? "" : "!"), size, { weight: "bold", color: new Color(gem.ink) })
  if (g.freshPoints) text(row, "+" + fmt(g.freshPoints), size, { weight: "semibold", color: SECONDARY })
}

// The round under the tasks: the gems of the 18 holes, then where you are and today's points.
function roundStrip(w, g, width, size) {
  const gap = (width - 18 * size) / 17
  image(w, scorecard(g.holes, size, gap, 1, false), width, size)
  w.addSpacer(4)
  const cap = w.addStack()
  cap.layoutHorizontally()
  text(cap, "Giro " + g.round + ", buca " + g.holes.length + " di 18", 10.5, { color: SECONDARY })
  cap.addSpacer()
  text(cap, (g.streak ? g.streak + " di fila, " : "") + "+" + fmt(g.todayPoints) + " oggi", 10.5,
    { weight: "semibold", color: SECONDARY })
}

// ---- the sizes

const LAYOUT = {
  small(w, d, online, problem) {
    w.setPadding(12, 12, 12, 12)
    background(w, online)
    const g = d && d.game
    const t = d && lead(d)
    if (d && g && (!t || !(live(t) || t.state === "waiting"))) {
      // Nothing running: today's scorecard.
      const h = w.addStack()
      h.layoutHorizontally()
      h.centerAlignContent()
      symbol(h, "flag.fill", 11, GEM.emerald.ink)
      h.addSpacer(4)
      text(h, "Giro " + g.round, 12, { weight: "semibold", color: SECONDARY })
      h.addSpacer()
      text(h, online ? "+" + fmt(g.todayPoints) : "fuori rete", 12, { weight: "semibold", color: SECONDARY })
      w.addSpacer(6)
      text(w, g.level, 17, { weight: "bold" })
      text(w, fmt(g.points) + " punti", 11, { color: SECONDARY })
      w.addSpacer()
      image(w, scorecard(g.holes, 17, 5, 3, false), 6 * 17 + 5 * 5, 3 * 17 + 2 * 5)
      w.addSpacer()
      text(w, g.fresh ? (GEM[g.fresh] || GEM.pebble).hole + "!  +" + fmt(g.freshPoints || 0)
        : g.streak + " di fila, migliore " + g.bestStreak, 10.5,
        { weight: "semibold", color: g.fresh ? new Color((GEM[g.fresh] || GEM.pebble).ink) : SECONDARY })
      return
    }
    header(w, d, online, problem, { short: true })
    if (!d) return
    if (!t) return empty(w)
    w.addSpacer()
    text(w, t.name, 13, { weight: "title", lines: 2 })
    w.addSpacer(3)
    const b = w.addStack()
    badge(b, t, 11)
    w.addSpacer(7)
    bar(w, t, d, online, 130, 18, { short: true })
    w.addSpacer(6)
    if (g) {
      // The round's last holes under the bar.
      const foot = w.addStack()
      foot.layoutHorizontally()
      foot.centerAlignContent()
      const last = g.holes.slice(-6)
      image(foot, scorecard(last, 11, 3, 1, false, 6), 6 * 11 + 5 * 3, 11)
      foot.addSpacer()
      text(foot, "+" + fmt(g.todayPoints), 10.5, { weight: "semibold", color: SECONDARY })
    } else {
      text(w, t.state === "waiting" ? t.waiting : t.over || t.folder, 10.5, { color: SECONDARY })
    }
  },

  medium(w, d, online, problem) {
    w.setPadding(12, 14, 12, 14)
    background(w, online)
    header(w, d, online, problem)
    if (!d) return
    const g = d.game
    const t = lead(d)
    const busy = t && (live(t) || t.state === "waiting")
    if (!busy && g) {
      // Nothing running: the level, the round, the challenge.
      w.addSpacer(8)
      const top = w.addStack()
      top.layoutHorizontally()
      top.bottomAlignContent()
      text(top, g.level, 20, { weight: "bold" })
      top.addSpacer(8)
      text(top, fmt(g.points) + " punti", 12, { color: SECONDARY })
      top.addSpacer()
      if (g.fresh) freshLine(top, g, 12)
      w.addSpacer(5)
      image(w, levelBar(g, 300, 6), 300, 6)
      w.addSpacer(9)
      roundStrip(w, g, 300, 14)
      w.addSpacer(5)
      text(w, challengeText(g), 10.5, { color: g.challengeProgress >= g.challengeGoal ? new Color(GEM.emerald.ink) : SECONDARY })
      w.addSpacer()
      return
    }
    if (!d.tasks.length) return empty(w)
    w.addSpacer(8)
    row(w, t, d, online, 300, { model: false })
    if (g) {
      w.addSpacer(9)
      roundStrip(w, g, 300, 13)
    } else if (d.tasks[1]) {
      w.addSpacer(8)
      row(w, d.tasks[1], d, online, 300, { model: false })
    }
    w.addSpacer()
  },

  large(w, d, online, problem) {
    w.setPadding(16, 16, 14, 16)
    background(w, online)
    header(w, d, online, problem)
    if (!d) return
    const g = d.game
    if (!d.tasks.length && !g) return empty(w)
    w.addSpacer(10)
    d.tasks.slice(0, g ? 3 : 5).forEach((t, i) => {
      if (i) w.addSpacer(9)
      row(w, t, d, online, 300)
    })
    if (!g) return w.addSpacer()
    w.addSpacer()
    // Today's scorecard.
    const top = w.addStack()
    top.layoutHorizontally()
    top.centerAlignContent()
    symbol(top, "flag.fill", 11, GEM.emerald.ink)
    top.addSpacer(5)
    text(top, "Giro " + g.round + " di oggi", 12, { weight: "semibold", color: SECONDARY })
    top.addSpacer()
    if (g.fresh) freshLine(top, g, 12)
    else text(top, "+" + fmt(g.todayPoints) + " oggi", 12, { weight: "semibold", color: SECONDARY })
    w.addSpacer(6)
    image(w, scorecard(g.holes, 14.5, (300 - 18 * 14.5) / 17, 1, false), 300, 14.5)
    w.addSpacer(8)
    const lvl = w.addStack()
    lvl.layoutHorizontally()
    lvl.bottomAlignContent()
    text(lvl, g.level, 15, { weight: "bold" })
    lvl.addSpacer(6)
    text(lvl, fmt(g.points) + " punti", 11, { color: SECONDARY })
    lvl.addSpacer()
    text(lvl, g.nextLevel ? fmt(g.next - g.points) + " a " + g.nextLevel : "in cima", 11, { color: SECONDARY })
    w.addSpacer(4)
    image(w, levelBar(g, 300, 6), 300, 6)
    w.addSpacer(6)
    const foot = w.addStack()
    foot.layoutHorizontally()
    foot.centerAlignContent()
    foot.spacing = 4
    for (const k of ["diamond", "sapphire", "emerald", "pebble"]) {
      image(foot, gemImage(k, 12), 12, 12)
      text(foot, String(g.todayGems[k] || 0), 11, { weight: "semibold", color: SECONDARY })
      foot.addSpacer(4)
    }
    foot.addSpacer()
    text(foot, g.streak + " di fila", 11, { weight: "semibold", color: g.streak ? new Color(GEM.emerald.ink) : SECONDARY })
    w.addSpacer(3)
    text(w, challengeText(g), 10.5, { color: g.challengeProgress >= g.challengeGoal ? new Color(GEM.emerald.ink) : SECONDARY })
  },

  // Lock screen: iOS draws it in one colour over your wallpaper, and the folder stands in for
  // the prompt, in view of anyone near.
  accessoryCircular(w, d, online) {
    w.addAccessoryWidgetBackground = true
    const t = d && online ? d.longest : null
    const g = d && d.game
    let frac = 0
    if (t && t.estimate) frac = t.elapsed / t.estimate
    else if (g && !t) frac = g.challengeProgress / Math.max(1, g.challengeGoal)
    w.backgroundImage = ring(frac, 76, 6)
    w.addSpacer()
    let big, small
    if (!d || !online) [big, small] = ["–", "fuori rete"]
    else if (d.waiting) [big, small] = ["✋", "ti aspetta"]
    else if (t) [big, small] = [Math.floor(t.elapsed / 60) + "m", d.running + " in corso"]
    else if (g) [big, small] = [String(gemsToday(g)), gemsToday(g) === 1 ? "gemma" : "gemme"]
    else [big, small] = [String(d.done), d.done === 1 ? "fatto" : "fatti"]
    text(w, big, 17, { weight: "bold", color: WHITE, scale: 0.6 }).centerAlignText()
    text(w, small, 9, { weight: "semibold", color: WHITE, alpha: 0.8, scale: 0.6 }).centerAlignText()
    w.addSpacer()
  },

  accessoryRectangular(w, d, online, problem) {
    const white = { color: WHITE }
    if (!d || !online) {
      text(w, "Task di Claude Code", 13, { ...white, weight: "semibold" })
      text(w, d ? "Mac fuori rete" : problem, 13, { ...white, alpha: 0.85 })
      if (d) text(w, "ultimo dato alle " + hhmm(d.at), 12, { ...white, alpha: 0.6 })
      return
    }
    const waiting = d.tasks.find((x) => x.state === "waiting")
    if (waiting) {
      text(w, "✋ " + waiting.folder + " ti aspetta", 13, { ...white, weight: "semibold" })
      text(w, waiting.waiting, 12, { ...white, alpha: 0.85, lines: 2 })
      return
    }
    const t = d.longest
    const g = d.game
    if (!t) {
      if (g) {
        // Nothing running: the round in white gems.
        text(w, "Giro " + g.round + ", buca " + g.holes.length, 13, { ...white, weight: "semibold" })
        w.addSpacer(3)
        image(w, scorecard(g.holes, 8, 0.5, 1, true), 18 * 8 + 17 * 0.5, 8)
        w.addSpacer(3)
        text(w, g.level + ", " + g.streak + " di fila", 11, { ...white, alpha: 0.75 })
        return
      }
      text(w, "Task di Claude Code", 13, { ...white, weight: "semibold" })
      text(w, "Nessuno in corso", 13, { ...white, alpha: 0.85 })
      text(w, d.done === 1 ? "1 fatto nell'ultima ora" : d.done + " fatti nell'ultima ora", 12, { ...white, alpha: 0.6 })
      return
    }
    const top = w.addStack()
    top.layoutHorizontally()
    text(top, t.folder, 13, { ...white, weight: "semibold" })
    top.addSpacer()
    text(top, d.running + " in corso", 11, { ...white, alpha: 0.75 })
    w.addSpacer(3)
    bar(w, t, d, online, 150, 16, { mono: true, short: true })
    w.addSpacer(3)
    text(w, t.overText || estimateText(t, false), 11, { ...white, alpha: 0.75 })
  },

  accessoryInline(w, d, online, problem) {
    let s
    const g = d && d.game
    if (!d) s = "Task di Claude Code, " + problem.toLowerCase()
    else if (!online) s = "Task di Claude Code, fuori rete"
    else if (d.waiting) s = d.waiting + " ti aspetta"
    else if (d.longest) s = d.running + " in corso, " + clock(d.longest.elapsed)
      + (d.longest.estimate ? " su " + approx(d.longest.estimate) : "")
    else if (g) s = gemsToday(g) + (gemsToday(g) === 1 ? " gemma" : " gemme") + " oggi, " + g.streak + " di fila"
    else s = (d.done === 1 ? "1 fatto" : d.done + " fatti") + " nell'ultima ora"
    w.addText(s)
  },
}

function widgetFor(family, d, online, problem) {
  const w = new ListWidget()
  ;(LAYOUT[family] || LAYOUT.medium)(w, d, online, problem)
  // Sooner while something runs; iOS decides in the end (often every 15 minutes or so).
  const minutes = d && online && d.running ? 1 : online ? 10 : 15
  w.refreshAfterDate = new Date(Date.now() + minutes * 60 * 1000)
  return w
}

// ---- run

const { data, online, problem, detail } = await load()

if (config.runsInWidget || config.runsInAccessoryWidget) {
  Script.setWidget(widgetFor(config.widgetFamily, data, online, problem))
} else {
  // In the app: a preview of each size, and whether the Mac answers.
  const sizes = [
    ["Home piccolo", "small", "presentSmall"],
    ["Home medio", "medium", "presentMedium"],
    ["Home grande", "large", "presentLarge"],
    ["Blocco schermo rotondo", "accessoryCircular", "presentAccessoryCircular"],
    ["Blocco schermo rettangolare", "accessoryRectangular", "presentAccessoryRectangular"],
    ["Blocco schermo in riga", "accessoryInline", "presentAccessoryInline"],
  ]
  const alert = new Alert()
  alert.title = "TaskETA"
  alert.message = online ? "Collegato a " + data.mac + "."
    : problem + "." + "\n\nIndirizzo: " + MAC + (detail ? "\nErrore: " + detail : "")
  for (const [label] of sizes) alert.addAction(label)
  alert.addCancelAction("Chiudi")
  const pick = await alert.presentSheet()
  if (pick >= 0) {
    const [, family, present] = sizes[pick]
    const w = widgetFor(family, data, online, problem)
    await (typeof w[present] === "function" ? w[present]() : w.presentSmall())
  }
}
Script.complete()
