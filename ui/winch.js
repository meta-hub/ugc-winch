// The Winch page: the ropes, drawn where Lua says they are on the screen, and
// what the player's own winch is doing. client.lua keeps all the state.

const $ = id => document.getElementById(id)
const canvas = $("ropes")
const ctx = canvas.getContext("2d")
const KEYS = { PAGEUP: "Page Up", PAGEDOWN: "Page Down" }
const key = k => KEYS[k] || k
// Lua sends an empty table as {}, not [].
const list = v => Array.isArray(v) ? v : Object.values(v || {})
const THICK = 0.035 // metres, a little over a real rope so it can be seen
let quiet

function draw(ropes, dot, aims) {
  const w = canvas.width = innerWidth
  const h = canvas.height = innerHeight
  ctx.lineCap = "round"
  // The dark edge of a whole rope first, so its pieces show no seams.
  for (const run of ropes.flatMap(list).map(list)) {
    for (const [colour, more] of [["rgb(20 18 16)", 1.5], ["#b9a27c", 0]]) {
      ctx.strokeStyle = colour
      for (let i = 1; i < run.length; i++) {
        const [x0, y0, d0] = run[i - 1], [x1, y1, d1] = run[i]
        ctx.lineWidth = more + Math.min(14, Math.max(1.5, THICK * h / Math.max(0.5, (d0 + d1) / 2)))
        ctx.beginPath()
        ctx.moveTo(x0 * w, y0 * h)
        ctx.lineTo(x1 * w, y1 * h)
        ctx.stroke()
      }
    }
  }
  if (aims && !dot) {
    ctx.strokeStyle = "rgb(255 255 255 / .7)"
    ctx.lineWidth = 2
    ctx.beginPath()
    ctx.arc(w / 2, h / 2, 6, 0, 7)
    ctx.stroke()
  }
  if (dot) {
    ctx.fillStyle = "#ffb454"
    ctx.strokeStyle = "rgb(20 18 16 / .9)"
    ctx.lineWidth = 2
    ctx.beginPath()
    ctx.arc(dot[0] * w, dot[1] * h, 7, 0, 7)
    ctx.fill()
    ctx.stroke()
  }
}

function hud(s) {
  $("hud").hidden = !s
  if (!s) return
  $("bar").hidden = !!s.hand
  if (s.hand) {
    $("line").textContent = s.on ? `Hook to ${s.on}` : s.why
    $("keys").textContent = s.on ? `${key(s.key)} to hook` : s.aims ? "Look at where the hook should go" : ""
    return
  }
  const doing = s.motor > 0 ? "reeling in" : s.motor < 0 ? "letting out" : "holding"
  $("line").textContent = `Winch ${s.length.toFixed(1)} m · ${doing}`
  $("load").style.width = `${Math.round(s.load * 100)}%`
  $("keys").textContent = `${s.holds ? "Hold " : ""}${key(s.inKey)} in · ${key(s.outKey)} out · ${key(s.key)} twice to unhook`
}

ugc.onMessage(m => {
  if (m.type === "frame") {
    draw(list(m.ropes), m.dot, m.hud && m.hud.aims)
    hud(m.hud)
  } else if (m.type === "said") {
    $("said").textContent = m.text
    $("said").hidden = false
    clearTimeout(quiet)
    quiet = setTimeout(() => { $("said").hidden = true }, 3500)
  }
})
