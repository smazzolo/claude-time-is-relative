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

// The bar colours of the Mac app, light to deep, per pace.
const PACE = {
  green: ["#5EE0C4", "#2EBF70"],
  yellow: ["#FFD66B", "#FF9E1C"],
  red: ["#FF8A5C", "#F0386B"],
  grey: ["#A8A8A8", "#737373"],
  neutral: ["#8AB4FF", "#4C7DFF"],
}
const BASE = "#15131D"
const WHITE = Color.white()
const dim = (alpha) => new Color("#FFFFFF", alpha)

// ---- data

async function load() {
  const fm = FileManager.local()
  const cache = fm.joinPath(fm.documentsDirectory(), "taskETA-ultimo.json")
  let problem = "Mac fuori rete"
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
  } catch (e) {}
  const old = fm.fileExists(cache) ? JSON.parse(fm.readString(cache)) : null
  return { data: old, online: false, problem }
}

// ---- words and numbers, as on the Mac

function clock(seconds) {
  const s = Math.max(0, Math.round(seconds))
  if (s < 60) return s + "s"
  return Math.floor(s / 60) + "m" + String(s % 60).padStart(2, "0") + "s"
}
const approx = (seconds) => "~" + Math.max(1, Math.round(seconds / 60)) + " min"
const live = (t) => t.state === "running" || t.state === "background"

function hhmm(ms) {
  const df = new DateFormatter()
  df.useNoDateStyle()
  df.useShortTimeStyle()
  return df.string(new Date(ms))
}

function counts(d) {
  const parts = []
  if (d.waiting) parts.push("✋ " + d.waiting)
  parts.push("▶ " + d.running)
  parts.push("✓ " + d.done)
  return parts.join("  ")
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

// The Mac's bar: the likely range in a lighter band, the elapsed time filled light to deep in
// the pace's colours, a white tick at the estimate. On the lock screen (mono) all in white.
function bar(t, width, height, mono) {
  const scale = Math.max(t.elapsed * 1.05, (t.high || 0) * 1.15, (t.estimate || 0) * 1.3, 30)
  const x = (s) => Math.min(width, (s / scale) * width)
  const ctx = canvas(width, height)
  const r = height / 2
  const track = new Path()
  track.addRoundedRect(new Rect(0, 0, width, height), r, r)
  ctx.addPath(track)
  ctx.setFillColor(dim(mono ? 0.25 : 0.14))
  ctx.fillPath()
  if (t.low != null && t.high != null && t.high > t.low) {
    ctx.setFillColor(dim(mono ? 0.2 : 0.12))
    ctx.fillRect(new Rect(x(t.low), 0, Math.max(1, x(t.high) - x(t.low)), height))
  }
  const fill = Math.max(height, x(t.elapsed))
  const [a, b] = mono ? ["#FFFFFF", "#FFFFFF"] : PACE[t.pace] || PACE.neutral
  ctx.setFillColor(new Color(a))
  ctx.fillEllipse(new Rect(0, 0, height, height))
  ctx.setFillColor(new Color(b))
  ctx.fillEllipse(new Rect(fill - height, 0, height, height))
  const steps = Math.max(1, Math.ceil((fill - height) / 3))
  for (let i = 0; i < steps; i++) {
    const x0 = r + ((fill - height) / steps) * i
    ctx.setFillColor(new Color(mix(a, b, steps === 1 ? 1 : i / (steps - 1))))
    ctx.fillRect(new Rect(x0, 0, (fill - height) / steps + 0.6, height))
  }
  if (t.estimate) {
    ctx.setFillColor(mono ? new Color("#000000", 0.6) : WHITE)
    ctx.fillRect(new Rect(Math.min(width - 2, x(t.estimate) - 1), 0, 2, height))
  }
  return ctx.getImage()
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

function text(stack, s, size, o = {}) {
  const t = stack.addText(s)
  t.font = o.mono ? Font.boldMonospacedSystemFont(size)
    : o.bold ? Font.boldRoundedSystemFont(size) : Font.mediumRoundedSystemFont(size)
  t.textColor = o.color || WHITE
  if (o.alpha != null) t.textOpacity = o.alpha
  t.lineLimit = o.lines || 1
  t.minimumScaleFactor = o.scale || 0.75
  return t
}

// A running task's clock ticks by itself between refreshes; any other shows its time.
function time(stack, t, d, online, size) {
  if (online && live(t)) {
    const date = stack.addDate(new Date(d.at - t.elapsed * 1000))
    date.applyTimerStyle()
    date.font = Font.boldRoundedSystemFont(size)
    date.textColor = WHITE
    date.lineLimit = 1
    return date
  }
  if (t.state === "waiting") return text(stack, "✋", size, { bold: true })
  return text(stack, clock(t.elapsed), size, { bold: true, alpha: t.state === "done" ? 0.75 : 0.55 })
}

function background(w, d, online) {
  const lead = d && online ? d.longest || d.tasks.find((t) => t.state === "waiting") : null
  const pace = lead ? (lead.state === "waiting" ? PACE.yellow : PACE[lead.pace] || PACE.neutral)[1] : "#6B6880"
  const g = new LinearGradient()
  g.colors = [new Color(mix(BASE, pace, online ? 0.32 : 0.12)), new Color(BASE), new Color("#0B0A10")]
  g.locations = [0, 0.55, 1]
  g.startPoint = new Point(0, 0)
  g.endPoint = new Point(1, 1)
  w.backgroundGradient = g
}

function header(w, d, online, problem) {
  const row = w.addStack()
  row.layoutHorizontally()
  row.centerAlignContent()
  text(row, "TaskETA", 12, { bold: true, alpha: 0.8 })
  row.addSpacer()
  if (!d) return text(row, problem, 11, { alpha: 0.6 })
  text(row, online ? counts(d) : "fuori rete · " + hhmm(d.at), 11, { alpha: online ? 0.8 : 0.55 })
}

function taskRow(w, t, d, online, width, detail) {
  const box = w.addStack()
  box.layoutVertically()
  box.spacing = 3
  const top = box.addStack()
  top.layoutHorizontally()
  top.centerAlignContent()
  text(top, t.name, 13, { bold: true, alpha: t.state === "done" || t.state === "stale" ? 0.7 : 1 })
  top.addSpacer(6)
  const clockText = time(top, t, d, online, 13)
  if (online && live(t)) clockText.rightAlignText()
  const img = box.addImage(bar(t, width, 5, false))
  img.imageSize = new Size(width, 5)
  if (!detail) return
  const bits = t.state === "waiting" ? [t.waiting] : [t.folder, t.estimate ? "su " + approx(t.estimate) : null, t.over]
  text(box, bits.filter(Boolean).join(" · "), 11, { alpha: 0.6 })
}

function empty(w, d) {
  w.addSpacer()
  text(w, "Nessun task in corso", 15, { bold: true })
  text(w, d.done === 1 ? "1 finito nell'ultima ora" : d.done + " finiti nell'ultima ora", 12, { alpha: 0.65 })
  w.addSpacer()
}

// ---- the sizes

const LAYOUT = {
  small(w, d, online, problem) {
    w.setPadding(14, 14, 14, 14)
    background(w, d, online)
    header(w, d, online, problem)
    if (!d) return
    const t = d.longest || d.tasks[0]
    if (!t) return empty(w, d)
    w.addSpacer(6)
    time(w, t, d, online, 30)
    text(w, t.state === "waiting" ? t.waiting : t.name, 13, { bold: true, lines: 2, alpha: 0.95 })
    w.addSpacer()
    const img = w.addImage(bar(t, 128, 6, false))
    img.imageSize = new Size(128, 6)
    w.addSpacer(5)
    const note = t.over || (t.estimate ? "su " + approx(t.estimate) : t.folder)
    text(w, note, 11, { alpha: 0.65 })
  },

  medium(w, d, online, problem) {
    w.setPadding(14, 16, 14, 16)
    background(w, d, online)
    header(w, d, online, problem)
    if (!d) return
    if (!d.tasks.length) return empty(w, d)
    w.addSpacer(8)
    for (const t of d.tasks.slice(0, 3)) {
      taskRow(w, t, d, online, 290, false)
      w.addSpacer(7)
    }
    w.addSpacer()
  },

  large(w, d, online, problem) {
    w.setPadding(16, 16, 16, 16)
    background(w, d, online)
    header(w, d, online, problem)
    if (!d) return
    if (!d.tasks.length) return empty(w, d)
    w.addSpacer(10)
    for (const t of d.tasks.slice(0, 6)) {
      taskRow(w, t, d, online, 290, true)
      w.addSpacer(9)
    }
    w.addSpacer()
    if (online) text(w, d.mac + " · " + hhmm(d.at), 10, { alpha: 0.4 })
  },

  // Lock screen: monochrome, and the folder instead of the prompt, in view of anyone near.
  accessoryCircular(w, d, online) {
    w.addAccessoryWidgetBackground = true
    const t = d && online ? d.longest : null
    w.backgroundImage = ring(t && t.estimate ? t.elapsed / t.estimate : 0, 76, 6)
    w.addSpacer()
    let big, small
    if (!d || !online) [big, small] = ["–", "fuori rete"]
    else if (d.waiting) [big, small] = ["✋", "ti aspetta"]
    else if (t) [big, small] = [Math.floor(t.elapsed / 60) + "m", "▶ " + d.running]
    else [big, small] = ["✓" + d.done, "fermo"]
    text(w, big, 17, { bold: true, scale: 0.6 }).centerAlignText()
    text(w, small, 9, { alpha: 0.75, scale: 0.6 }).centerAlignText()
    w.addSpacer()
  },

  accessoryRectangular(w, d, online, problem) {
    if (!d || !online) {
      text(w, "TaskETA", 14, { bold: true })
      text(w, d ? "Mac fuori rete" : problem, 13, { alpha: 0.8 })
      if (d) text(w, "ultimo dato " + hhmm(d.at), 12, { alpha: 0.6 })
      return
    }
    const waiting = d.tasks.find((x) => x.state === "waiting")
    if (waiting) {
      text(w, "✋ Claude ti aspetta", 14, { bold: true })
      text(w, waiting.folder, 13, { alpha: 0.85 })
      text(w, waiting.waiting, 12, { alpha: 0.65 })
      return
    }
    const t = d.longest
    if (!t) {
      text(w, "✓ " + d.done + " nell'ultima ora", 14, { bold: true })
      text(w, "Nessun task in corso", 13, { alpha: 0.75 })
      return
    }
    const top = w.addStack()
    top.layoutHorizontally()
    top.centerAlignContent()
    time(top, t, d, online, 17)
    text(top, counts(d), 11, { alpha: 0.75 })
    text(w, t.folder + (t.estimate ? " · su " + approx(t.estimate) : ""), 12, { alpha: 0.85 })
    w.addSpacer(3)
    const img = w.addImage(bar(t, 150, 5, true))
    img.imageSize = new Size(150, 5)
  },

  accessoryInline(w, d, online, problem) {
    let s
    if (!d) s = "TaskETA · " + problem
    else if (!online) s = "TaskETA · fuori rete"
    else if (d.waiting) s = "✋ Claude ti aspetta"
    else if (d.longest) s = "▶ " + d.running + "  ⏱ " + Math.floor(d.longest.elapsed / 60) + " min"
      + (d.longest.estimate ? " su " + approx(d.longest.estimate) : "")
    else s = "✓ " + d.done + " · nessun task in corso"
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

const { data, online, problem } = await load()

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
  alert.message = online ? "Collegato a " + data.mac + "." : problem + "."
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
