# What is really on the screen after a step (D-432): the first line of a text counts as seen when the point in its middle belongs to it, so a line above the window, under a
# sticky bar or below the fold does not. Used by the system tests of practice, the sitting, the warm-up and the lesson's checks.
module StepInView
  SCREENS = { "390" => [ 390, 844 ], "1280" => [ 1280, 800 ] }.freeze

  PROBE = <<~JS.freeze
    (selector) => {
      const node = Array.from(document.querySelectorAll(selector)).find((n) => n.getClientRects().length > 0);
      if (!node) return { top: null, seen: false };
      const walker = document.createTreeWalker(node, NodeFilter.SHOW_TEXT);
      for (let text = walker.nextNode(); text; text = walker.nextNode()) {
        if (!text.data.trim() || text.parentElement.closest(".katex-mathml, .sr-only")) continue;
        const range = document.createRange();
        range.selectNodeContents(text);
        const line = Array.from(range.getClientRects()).find((r) => r.width > 1 && r.height > 1);
        if (!line) continue;
        const hit = document.elementFromPoint(line.left + Math.min(4, line.width / 2), line.top + line.height / 2);
        return { top: Math.round(line.top), seen: !!hit && (node.contains(hit) || hit.contains(text)) };
      }
      return { top: null, seen: false };
    }
  JS

  def first_line(selector) = page.evaluate_script("(#{PROBE})(#{selector.to_json})")

  # Notes a step: `see` are the texts whose first line must be on the screen, `top` the one that must also start in the upper third (or as high as a short page can go).
  def note_step(name, see:, top: nil)
    sleep 0.4 # the list of exercises, the rating box and the fonts have settled
    @steps ||= []
    Array(see).each do |selector|
      line = first_line(selector)
      ok = line["seen"] && (selector != top || page.evaluate_script("#{line['top'].to_i} < innerHeight / 3 || scrollY + innerHeight >= document.documentElement.scrollHeight - 2"))
      @steps << { walk: @walk, step: name, text: selector, top: line["top"], ok: ok }
    end
    window_shot("#{@walk}-#{name.tr(' ', '-')}")
  end

  # The window as he sees it (the driver's own screenshot starts from the top of the page).
  def window_shot(name)
    dir = ENV["BANCO_SHOT_DIR"].presence or return
    FileUtils.mkdir_p(dir)
    data = page.driver.current_page.command("Page.captureScreenshot", format: "png")["data"]
    File.binwrite(File.join(dir, "#{name}.png"), Base64.decode64(data))
  end

  def assert_steps_seen
    File.write(File.join(ENV["BANCO_SHOT_DIR"], "#{@walk}.json"), JSON.pretty_generate(@steps)) if ENV["BANCO_SHOT_DIR"].present?
    lost = @steps.reject { |s| s[:ok] }.map { |s| "#{s[:walk]}, #{s[:step]}: #{s[:text]} is not on the screen where it should be (first line at #{s[:top].inspect} px)" }
    assert_empty lost, lost.join("\n")
  end

  # A press that does not move the page by itself: the driver's own click first brings the button to the middle of the window, which a person's finger does not do.
  # The button is on the screen when he presses it (`nearest`), as it is for him.
  def press(selector)
    page.execute_script("(() => { const b = Array.from(document.querySelectorAll(#{selector.to_json})).find((n) => n.getClientRects().length > 0); b.scrollIntoView({ block: 'nearest' }); b.focus({ preventScroll: true }); b.click(); })()")
  end

  def reduce_motion!(on = true)
    page.driver.current_page.command("Emulation.setEmulatedMedia", media: "", features: [ { name: "prefers-reduced-motion", value: on ? "reduce" : "no-preference" } ])
  end
end
