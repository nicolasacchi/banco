import { banco } from "banco"

// The smallest game (D-429): one button as large as the window, two presses are a round, and the lamps that are on stay on the next time.
const { saved, fill } = await banco.init()
let lamps = saved?.lamps ?? 0
let turns = 0
let round = 0

const button = document.createElement("button")
button.type = "button"
button.style.width = "100%"
button.style.height = fill ? "calc(100vh - 2rem)" : "12rem"
const draw = () => { button.textContent = `Lampade accese: ${lamps}` }
button.addEventListener("click", () => {
  if (turns === 0 && round === 0) banco.event("interacted", { lamps, fill })
  lamps += 1
  turns += 1
  banco.save({ lamps })
  if (turns === 2) {
    round += 1
    banco.event("done", { round, turns })
    turns = 0
  }
  draw()
})
draw()
document.getElementById("app").append(button)
banco.ready()
