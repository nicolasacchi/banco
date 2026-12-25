# How the formulas of a drawn page sit in their lines (D-335, D-437): lesson/formula_fit.js and its rules in lesson.css. +scope+ is the selector of the formulas.
module FormulaChecks
  # Drawn past the end of their own box, where the next words are.
  def self.over_its_box(scope) = <<~JS
    [...document.querySelectorAll(#{scope.to_json})].filter((math) => !math.matches(".is-wide")).map((math) => math.querySelector(".katex-html"))
      .filter((box) => box?.checkVisibility() && getComputedStyle(box).display !== "inline" &&
        [...box.querySelectorAll(".katex-base")].some((piece) => piece.getBoundingClientRect().right > box.getBoundingClientRect().right + 1.5)).map((box) => box.textContent)
  JS

  # On more than one line, when they would fit on one, also a little smaller (SNUG and MIN_PX of formula_fit.js).
  def self.broken(scope) = <<~JS
    [...document.querySelectorAll(#{scope.to_json})].filter((math) => math.checkVisibility()).filter((math) => {
      const pieces = [...math.querySelectorAll(".katex-base")].map((piece) => piece.getBoundingClientRect())
      let line = math.parentElement
      while (getComputedStyle(line).display === "inline") line = line.parentElement
      const smaller = parseFloat(getComputedStyle(math).fontSize) * 0.87 >= 13 ? 0.87 : 1
      return pieces.some((piece, i) => i > 0 && piece.left < pieces[i - 1].right - 1) &&
        pieces.reduce((sum, piece) => sum + piece.width, 0) * smaller < line.clientWidth - 24
    }).map((math) => math.textContent)
  JS

  # Broken inside a bracket that would fit on a line.
  def self.cut_brackets(scope) = <<~JS
    [...document.querySelectorAll(#{scope.to_json})].filter((math) => math.checkVisibility() && math.matches(".is-broken") && !math.querySelector(".is-loose")).filter((math) => {
      const depths = new Map()
      for (const piece of math.querySelectorAll(".katex-base")) {
        const line = Math.round(piece.getBoundingClientRect().bottom / 8)
        const open = [...piece.children].reduce((sum, atom) => sum + (atom.matches(".mopen") ? 1 : atom.matches(".mclose") ? -1 : 0), 0)
        depths.set(line, (depths.get(line) ?? 0) + open)
      }
      return [...depths.values()].some((depth) => depth !== 0)
    }).map((math) => math.textContent)
  JS

  # They are fitted in the frame after a change of size.
  def assert_formulas_fit(scope, where)
    { FormulaChecks.over_its_box(scope) => "runs over the words after it", FormulaChecks.broken(scope) => "fits on a line and breaks inside",
      FormulaChecks.cut_brackets(scope) => "breaks inside a bracket" }.each do |script, what|
      20.times { page.evaluate_script(script).empty? ? break : sleep(0.05) }
      assert_empty page.evaluate_script(script), "#{where}: a formula #{what}"
    end
  end
end
