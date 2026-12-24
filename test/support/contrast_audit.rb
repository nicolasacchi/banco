# The contrast of the text a page shows, as Chrome computed it: for every visible text node under `scope`, its colour over what is painted behind it (the
# backgrounds of its ancestors, half transparent ones and the opacity of each included). Answers the texts under `min`: [{ text, where, ratio }].
# A disabled control is left out (WCAG 1.4.3), and so is a text inside an SVG or laid over one (a figure's labels), whose background no style tells. A gradient counts as the
# worst of its colours.
module ContrastAudit
  SCRIPT = <<~JS.freeze
    ((scope, min) => {
      const canvas = Object.assign(document.createElement("canvas"), { width: 1, height: 1 }).getContext("2d", { willReadFrequently: true })
      const cache = new Map()
      const rgba = (css) => {
        if (!cache.has(css)) {
          canvas.clearRect(0, 0, 1, 1)
          canvas.fillStyle = "#000"
          canvas.fillStyle = css
          canvas.fillRect(0, 0, 1, 1)
          const [r, g, b, a] = canvas.getImageData(0, 0, 1, 1).data
          cache.set(css, [r, g, b, a / 255])
        }
        return cache.get(css)
      }
      const over = (top, under) => [0, 1, 2].map((i) => top[i] * top[3] + under[i] * (1 - top[3])).concat(1)
      const light = (c) => {
        const [r, g, b] = c.slice(0, 3).map((v) => v / 255).map((v) => (v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4))
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
      }
      const ratio = (a, b) => (Math.max(light(a), light(b)) + 0.05) / (Math.min(light(a), light(b)) + 0.05)
      const colours = (image) => image.match(/(?:rgba?|color|oklab|oklch|lab)\\((?:[^()]|\\([^()]*\\))*\\)/g) ?? []
      // the backgrounds an element can have, one for each colour of a gradient on the way
      const behind = (node) => {
        const chain = []
        for (let n = node; n; n = n.parentElement) chain.unshift(getComputedStyle(n))
        let unders = [[255, 255, 255, 1]]
        for (const style of chain) {
          const fade = (c) => [c[0], c[1], c[2], c[3] * Number(style.opacity)]
          unders = unders.map((u) => over(fade(rgba(style.backgroundColor)), u))
          const painted = style.backgroundClip === "text" ? [] : colours(style.backgroundImage).map(rgba)
          if (painted.length) unders = unders.flatMap((u) => painted.map((c) => over(fade(c), u)))
        }
        return unders
      }
      const found = []
      const walker = document.createTreeWalker(document.querySelector(scope), NodeFilter.SHOW_TEXT)
      while (walker.nextNode()) {
        const text = walker.currentNode.textContent.trim()
        const node = walker.currentNode.parentElement
        if (!text || node.closest("svg, .dg-labels, :disabled, [aria-disabled=true], .katex-mathml, .sr-only, .dg-measure, script, style")) continue
        const range = document.createRange()
        range.selectNodeContents(walker.currentNode)
        const box = range.getBoundingClientRect()
        const style = getComputedStyle(node)
        if (box.width < 2 || box.height < 2 || style.visibility !== "visible" || !node.checkVisibility({ opacityProperty: true })) continue
        let fade = 1
        for (let n = node; n; n = n.parentElement) fade *= Number(getComputedStyle(n).opacity)
        const own = rgba(style.color)
        const worst = Math.min(...behind(node).map((b) => ratio(over([own[0], own[1], own[2], own[3] * fade], b), b)))
        if (worst < min) found.push({ text: text.slice(0, 40), where: `${node.tagName.toLowerCase()}.${node.getAttribute("class") ?? ""} in ${node.closest("[class]")?.parentElement?.getAttribute("class") ?? ""}`, ratio: Math.round(worst * 100) / 100 })
      }
      return found
    })
  JS

  def low_contrast(page, scope, min: 4.5) = page.evaluate("#{SCRIPT}(#{scope.to_json}, #{min})")
end
