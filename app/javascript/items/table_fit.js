// The table of an exercise on a phone (D-445): the drawn table is measured, and one that is wider than the card stacks its rows, each cell with the name of its column
// (prompt.js wrote it there, hidden), as the tables of the lessons and of the exam papers do. A table of single signs or digits says its thing by its columns: it gets
// smaller first and stacks only when that is not enough. All of it is drawn on a phone alone (application.css): a computer has the table as it is.
import { keepFitted, shrink } from "lesson/formula_fit"

// A cell that says its thing by standing in its column.
const ALIGNED = /^\$?[+\-\u2212×0-9]\$?$/

// Whether every cell after the first of each row is a single sign or digit.
export const isAligned = (rows) => rows.length > 0 && rows.every((row) => row.slice(1).every((cell) => ALIGNED.test(String(cell).trim())))

// Whether each row opens with a few characters («x + 1»): a row head that is one thing is not cut over three lines to leave room for the signs.
const SHORT_HEAD = 10
export const hasShortHeads = (rows) => rows.every((row) => String(row[0] ?? "").length <= SHORT_HEAD)

const isWide = ({ box }) => box.scrollWidth > box.clientWidth + 1

function fit(boxes) {
  for (const { box, table } of boxes) {
    table.classList.add("dg-keep")
    box.style.removeProperty("--fit")
  }
  const wide = boxes.filter(isWide)
  const signs = wide.filter(({ table }) => table.classList.contains("is-aligned"))
  shrink(signs.map(({ box }) => box))
  for (const { box, table } of wide.filter((each) => !signs.includes(each) || isWide(each))) {
    table.classList.remove("dg-keep")
    box.style.removeProperty("--fit")
  }
}

// Fits the tables under +root+ now and whenever it changes size. Called once the exercise is in the page: a table is measured where it stands.
export function fitTables(root) {
  const boxes = [...root.querySelectorAll("table.dg-keep")].map((table) => ({ table, box: table.parentElement }))
  if (boxes.length === 0) return
  fit(boxes)
  keepFitted(root, () => fit(boxes))
}
