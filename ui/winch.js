// The Winch page: the mark where the hook would go, and a line when something
// goes wrong. The keys are the game's own prompts and the rope is its own too.

const $ = id => document.getElementById(id)
let quiet

ugc.onMessage(m => {
  if (m.type === "aim") {
    $("ring").hidden = !m.on || !!m.dot
    $("dot").hidden = !m.on || !m.dot
    if (m.dot) {
      $("dot").style.left = `${m.dot[0] * 100}%`
      $("dot").style.top = `${m.dot[1] * 100}%`
    }
  } else if (m.type === "said") {
    $("said").textContent = m.text
    $("said").hidden = false
    clearTimeout(quiet)
    quiet = setTimeout(() => { $("said").hidden = true }, 3500)
  }
})
