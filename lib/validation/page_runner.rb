# frozen_string_literal: true

require "base64"

module Validation
  # The validation of a page revision in the server's Chrome (D-290, SPEC B7). The host page (lib/harness/page_host.mjs, token
  # kind prev) embeds the page's shell from the validation mount of the pages app (Host: banco-pages-internal) with the production
  # iframe attributes and plays the parent side of the bridge. Every one of the eight seeds is loaded: ready, errors, network and
  # the ready screenshots; seeds 0 and 1 (page.validate.full_seeds) run the whole list: narrow shot, determinism, axe and the
  # controls, reduced motion, no WebGL, and a scripted session of 60 actions with a visibility cycle and a resize. With kit 1.1 or later (D-429) the
  # first of them also starts the page again from what the session saved, and looks at it in the height of a window (`fill`).
  #
  # The caller holds the ChromeRunner session. Nothing here judges beyond the findings and nothing writes the database.
  # Infrastructure trouble (Chrome gone, the host not answering, a Chrome without WebGL 2 for a page that draws with it) is raised, never a verdict.
  class PageRunner
    Result = Struct.new(:status, :errors, :warnings, :shots, :seeds, :elapsed, :chrome_version, :resources, :webgl2, keyword_init: true) do
      def passed? = status == "passed"
    end

    DEFINED_WAIT = 20
    LOAD_ATTEMPTS = 3
    SETTLE_STEP = 0.3
    SETTLE_MAX_MS = 4000
    SETTLE_WEBGL_MAX_MS = 15_000 # a scene drawn in software on a busy machine: its first picture alone can take seconds
    MOTION_ATTEMPTS = 3
    GAME_STRETCH = 6 # actions of the session of a game before it looks at the controls again
    KEYS = {
      "Tab" => { key: "Tab", code: "Tab", vk: 9 }, "Enter" => { key: "Enter", code: "Enter", vk: 13, text: "\r" }, "Space" => { key: " ", code: "Space", vk: 32, text: " " },
      "Home" => { key: "Home", code: "Home", vk: 36 }, "End" => { key: "End", code: "End", vk: 35 },
      "ArrowRight" => { key: "ArrowRight", code: "ArrowRight", vk: 39 }, "ArrowLeft" => { key: "ArrowLeft", code: "ArrowLeft", vk: 37 }
    }.freeze
    SHELL_PATH = ->(sha, kit) { "/p/#{sha}/k#{kit}/" }

    # seeds: the indices of Pages::SEEDS to run (all eight in production; a test of one misbehaviour runs seed 0)
    def initialize(session, revision:, kit:, seeds: nil, store: PageShots, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
      @session = session
      @revision = revision
      @manifest = revision.manifest
      @kit = kit
      @store = store
      @clock = clock
      @indices = seeds || (0...Pages::SEEDS.size).to_a
      @rule = Rules.get(:page, :validate)
      @errors = []
      @warnings = []
      @shots = []
      @seed_log = []
      @resources = []
      @webgl2 = nil
    end

    def call
      require_webgl2 if @manifest["webgl"]
      @started = @clock.call
      @indices.each do |index|
        seed = Pages::SEEDS.fetch(index)
        if over_budget?
          add("E-PAGE-READY", index, "timeout", "the validation of the revision passed #{@rule['budget_seconds']} s before this seed")
          break
        end
        run_seed(index, seed, full: @rule["full_seeds"].include?(index))
      end
      Result.new(status: @errors.empty? ? "passed" : "failed", errors: @errors, warnings: @warnings, shots: @shots, seeds: @seed_log, elapsed: (@clock.call - @started).round(1),
                 chrome_version: @session.version, resources: @resources.uniq.first(60), webgl2: @webgl2)
    end

    private

    def over_budget? = (@clock.call - @started) > @rule["budget_seconds"]
    def wide = @rule.dig("viewports", "wide")
    def narrow = @rule.dig("viewports", "narrow")
    def game? = @manifest["game"] == true
    def kit11? = Pages::Kit.files(@kit).include?("game.mjs")

    # ---- one seed ---------------------------------------------------------------------------------------------------------
    def run_seed(index, seed, full:)
      @session.context do |ctx|
        page = open(ctx, seed, wide)
        ready = wait_ready(page, index, "ready")
        @seed_log << { "seed_index" => index, "seed" => seed, "ready_ms" => ready&.fetch("ms", nil) }
        return unless ready

        settle(page)
        first_png = png(page)
        shot(page, "ready", index, wide.first)
        collect(page, index, "ready")
        check_resources(page, index)
        next unless full

        full_run(ctx, page, index, seed, first_png)
      end
    end

    # Without WebGL 2 the page would be looked at only in its fallback and would pass: that is no verdict (the job records it as an error).
    def require_webgl2
      answer = webgl2
      @webgl2 = answer["available"] == true
      return if @webgl2

      raise ChromeRunner::Unavailable, "WebGL 2 is not available in the validating Chrome (#{@session.version}: #{answer['why'].presence || 'no reason given'}), so a page with " \
                                       "webgl: true cannot be checked: start it with --use-angle=swiftshader --enable-unsafe-swiftshader and without --disable-gpu"
    end

    # Asked of the browser on an empty page, before any page of the student's: a scene that is being drawn in software keeps its own page busy for seconds, and
    # its silence once passed for a browser without WebGL.
    WEBGL2 = <<~JS
      (() => {
        const canvas = document.createElement("canvas")
        let why = ""
        canvas.addEventListener("webglcontextcreationerror", (e) => { why = e.statusMessage })
        const gl = canvas.getContext("webgl2")
        gl?.getExtension("WEBGL_lose_context")?.loseContext()
        return { available: !!gl, why }
      })()
    JS
    def webgl2
      @session.context do |ctx|
        page = ctx.create_page
        page.go_to("about:blank")
        page.evaluate(WEBGL2, timeout: DEFINED_WAIT)
      end
    end

    def full_run(ctx, page, index, seed, first_png)
      narrow_shot(page, index)
      determinism(ctx, index, seed, first_png)
      a11y(page, index)
      reduced_motion(ctx, index, seed)
      no_webgl(ctx, index, seed) if @manifest["webgl"]
      saved = scripted_session(ctx, index, seed)
      return unless kit11? && index == @rule["full_seeds"].first

      if saved then from_saved(ctx, index, seed, saved)
      elsif game? then add_warning("W-PAGE-SAVED", index, "saved", "the game saved nothing in the scripted session: how it starts again was not checked")
      end
      in_a_window(ctx, index, seed)
    end

    # ---- loading ---------------------------------------------------------------------------------------------------------
    def open(ctx, seed, viewport, reduced: false, nowebgl: false, fill: false, saved: nil, theme: "cream", throttle: true)
      page = ctx.create_page
      page.command("Page.addScriptToEvaluateOnNewDocument", source: "if (window === window.top) window.bancoSaved = #{JSON.generate(saved)}") if saved
      page.command("Emulation.setDeviceMetricsOverride", width: viewport.first, height: viewport.last, deviceScaleFactor: 1, mobile: false)
      page.command("Emulation.setCPUThrottlingRate", rate: @rule["throttle"]) if throttle
      page.command("Emulation.setEmulatedMedia", features: [ { name: "prefers-reduced-motion", value: reduced ? "reduce" : "no-preference" } ])
      url = Harness.page_host_url(Harness.issue("prev", @revision.id), seed: seed, kit: @kit, reduced: reduced, theme: theme, nowebgl: nowebgl, fill: fill)
      LOAD_ATTEMPTS.times do |attempt|
        page.go_to(url)
        break if defined_in?(page)

        raise ChromeRunner::Unavailable, "the page host did not define bancoPageHost" if attempt == LOAD_ATTEMPTS - 1
      end
      page
    end

    def defined_in?(page)
      deadline = @clock.call + DEFINED_WAIT
      loop do
        return true if page.evaluate("typeof window.bancoPageHost !== 'undefined'")
        return false if @clock.call >= deadline

        sleep 0.25
      end
    end

    # The page's `ready` within page.validate.ready_ms at the throttle. A transient load on the host can make one try late: it is
    # tried again once before it counts.
    def wait_ready(page, index, step, retry_once: true)
      limit = @rule["ready_ms"]
      answer = page.evaluate("await window.bancoPageHost.ready(arguments[0])", limit * 5, timeout: (limit * 6 / 1000.0).ceil + 8)
      if answer["ok"] && answer["ms"] > limit
        if retry_once
          page.command("Page.reload")
          return wait_ready(page, index, step, retry_once: false) if defined_in?(page)
        end
        add("E-PAGE-READY", index, step, "ready after #{answer['ms']} ms at #{@rule['throttle']}x slower CPU (at most #{limit} ms)")
      end
      unless answer["ok"]
        collect(page, index, step)
        add("E-PAGE-READY", index, step, "the page did not send ready within #{limit} ms at #{@rule['throttle']}x slower CPU (main.mjs must call await banco.init())")
        return nil
      end
      answer
    rescue Ferrum::TimeoutError # the host page itself was silent: the browser is late, tried again once too
      if retry_once
        page.command("Page.reload")
        return wait_ready(page, index, step, retry_once: false) if defined_in?(page)
      end
      add("E-PAGE-READY", index, step, "the page host did not answer")
      nil
    end

    # Lets the first frames, the fonts and the ResizeObserver settle, then waits for a painted, steady frame: two screenshots 0.3 s apart
    # that are the same (and the same size) with no frame drawn between them, within SETTLE_MAX_MS. The frame is sized by a message of the page, which a loaded host can
    # deliver late, and on a slow runner the frame can still be unpainted (white) well after ready; both once showed up as a false
    # E-PAGE-MOTION, and a blank poster. A page that really moves never gets two equal screenshots; the wait ends at its limit and what
    # follows (the motion check, the ready screenshot) judges the page as it is.
    def settle(page)
      sleep 0.6
      page.evaluate("document.fonts ? document.fonts.ready.then(() => true) : true") rescue nil
      deadline = @clock.call + (@manifest["webgl"] ? SETTLE_WEBGL_MAX_MS : SETTLE_MAX_MS) / 1000.0
      previous = nil
      loop do
        height = frame_height(page)
        current = [ height, png(page, height), audit(page, "frames")["frames"] ]
        return if current == previous || @clock.call >= deadline

        previous = current
        sleep SETTLE_STEP
      end
    end

    # ---- what the host heard ---------------------------------------------------------------------------------------------
    def collect(page, index, step)
      state = page.evaluate("window.bancoPageHost.state()")
      errors = page.evaluate("window.bancoPageHost.log.errors")
      errors.each do |message|
        code = if message.start_with?("csp:") then "E-PAGE-NETWORK"
        elsif message.start_with?("api:") then "E-PAGE-API"
        else "E-PAGE-ERROR"
        end
        add(code, index, step, message)
      end
      add("E-PAGE-NAVIGATION", index, step, "the frame navigated (#{state['loads']} load events)") if state["loads"] > 1
      refused = state["rejected"].tally.map { |reason, n| "#{n} #{reason}" }.join(", ")
      if state["rejected"].size > 50 then add("E-PAGE-ERROR", index, step, "the page around it takes a page away after 50 refused messages: #{refused}")
      elsif refused.present? then add_warning("W-PAGE-MESSAGES", index, step, "messages the page around it refuses: #{refused}")
      end
      check_fallback(state, index, step) unless step == "no-webgl"
      state
    end

    # The fallback text belongs to the pass without WebGL. Shown anywhere else by a page that draws with WebGL and reports no error, the browser gave no context when
    # the page asked for one: what was looked at is not the page, and that is no verdict.
    def check_fallback(state, index, step)
      return unless state["fallback"] && state["errors"].empty?
      raise ChromeRunner::Unavailable, "the page showed fallback_it at #{step} although this Chrome has WebGL 2: it got no context, or it calls banco.fallback() by itself" if @manifest["webgl"]

      add("E-PAGE-ERROR", index, step, "the page showed fallback_it instead of itself")
    end

    # No request outside the bundle, the kit and the declared libraries (the page's own resource timing).
    def check_resources(page, index)
      answer = audit(page, "resources")
      return unless answer["urls"]

      origin = Pages.validation_origin
      allowed = [ "#{origin}#{SHELL_PATH.call(@revision.bundle_sha256, @kit)}", "#{origin}/kit/banco-page@#{@kit}/", "#{origin}/harness/" ] +
                Array(@manifest["libs"]).filter_map { |s| Pages::Libs.parse(s) }.map { |l| "#{origin}/vendor/#{l[:name]}@#{l[:version]}/" }.uniq
      answer["urls"].each do |url|
        @resources << url
        next if allowed.any? { |prefix| url.start_with?(prefix) } || url.start_with?("data:", "blob:")

        add("E-PAGE-NETWORK", index, "network", "a request outside the bundle, the kit and the libraries: #{url.first(120)}")
      end
    end

    def audit(page, what, arg = nil)
      page.evaluate("await window.bancoPageHost.audit(arguments[0], arguments[1])", what, arg, timeout: 12)
    rescue Ferrum::TimeoutError
      { "timeout" => true }
    end

    # ---- screenshots -------------------------------------------------------------------------------------------------------
    def frame_height(page) = [ [ page.evaluate("window.bancoPageHost.rect().height").to_i, 160 ].max, 2400 ].min

    def shot(page, kind, index, width, extra = {})
      height = frame_height(page)
      data = page.command("Page.captureScreenshot", format: "webp", quality: @rule["shot_quality"], captureBeyondViewport: beyond?(width, height), clip: { x: 0, y: 0, width: width, height: height, scale: 1 })["data"]
      bytes = Base64.decode64(data)
      @shots << { "kind" => kind, "seed_index" => index, "width" => width, "height" => height, "viewport" => "#{width}x#{height}", "sha256" => @store.put(bytes), "bytes" => bytes.bytesize }.merge(extra.transform_keys(&:to_s))
    end

    # captureBeyondViewport resizes the viewport for the capture and, on the runner's Chrome, now and then returns a blank frame for the frame
    # of another origin (2 of 300 shots in a probe, none of 300 without it); a frame that fits the viewport is captured without it.
    def beyond?(width, height) = height > (width == narrow.first ? narrow.last : wide.last)

    def png(page, height = frame_height(page))
      page.command("Page.captureScreenshot", format: "png", captureBeyondViewport: beyond?(wide.first, height), clip: { x: 0, y: 0, width: wide.first, height: height, scale: 1 })["data"]
    end

    def narrow_shot(page, index)
      page.command("Emulation.setDeviceMetricsOverride", width: narrow.first, height: narrow.last, deviceScaleFactor: 1, mobile: false)
      sleep 0.6
      shot(page, "ready", index, narrow.first)
      collect(page, index, "narrow")
      page.command("Emulation.setDeviceMetricsOverride", width: wide.first, height: wide.last, deviceScaleFactor: 1, mobile: false)
      sleep 0.4
    end

    # ---- determinism -------------------------------------------------------------------------------------------------------
    def determinism(ctx, index, seed, first_png)
      page = open(ctx, seed, wide)
      return unless wait_ready(page, index, "determinism")

      settle(page)
      again = png(page)
      return if again == first_png

      apart = pixels_apart(ctx, first_png, again)
      return if apart && apart.none? { |name, count| count > @rule.dig("same_picture", name, "pixels") }

      seen = apart ? "#{apart['wide']} pixels, #{apart['strong']} of them strongly" : "another size"
      add_warning("W-PAGE-NONDETERMINISTIC", index, "determinism", "two loads with seed #{seed} gave different ready screenshots (#{seen})")
    end

    # How many pixels of two PNG pictures (base64) differ by more than page.validate.same_picture.delta; nil when their sizes differ. Counted by the browser on
    # an empty page.
    APART = <<~JS
      async (one, other, limits) => {
        const [a, b] = await Promise.all([one, other].map(async (data) => {
          const image = await createImageBitmap(await (await fetch(`data:image/png;base64,${data}`)).blob())
          const g = new OffscreenCanvas(image.width, image.height).getContext("2d")
          g.drawImage(image, 0, 0)
          return g.getImageData(0, 0, image.width, image.height)
        }))
        if (a.width !== b.width || a.height !== b.height) return null
        const apart = Object.fromEntries(Object.keys(limits).map((name) => [name, 0]))
        for (let i = 0; i < a.data.length; i += 4) {
          const by = Math.max(Math.abs(a.data[i] - b.data[i]), Math.abs(a.data[i + 1] - b.data[i + 1]), Math.abs(a.data[i + 2] - b.data[i + 2]))
          if (by) for (const name in limits) if (by > limits[name].delta) apart[name] += 1
        }
        return apart
      }
    JS
    def pixels_apart(ctx, one, other)
      page = ctx.create_page
      page.go_to("about:blank")
      page.evaluate("await (#{APART.strip})(arguments[0], arguments[1], arguments[2])", one, other, @rule["same_picture"], timeout: 20)
    end

    # ---- accessibility -----------------------------------------------------------------------------------------------------
    def a11y(page, index)
      axe = audit(page, "axe")
      if axe["violations"]
        axe["violations"].each do |v|
          message = "axe #{v['id']} (#{v['impact']}): #{v['help']}#{" at #{v['target']}" if v['target']}"
          if %w[serious critical].include?(v["impact"]) then add("E-PAGE-A11Y", index, "axe", message)
          else add_warning("W-PAGE-A11Y", index, "axe", message)
          end
        end
      elsif axe["error"] || axe["timeout"]
        add_warning("W-PAGE-A11Y", index, "axe", "axe did not run: #{axe['error'] || 'timeout'}")
      end
      info = audit(page, "controls")
      @controls = info["controls"] || []
      @canvases = info["canvases"] || []
      @canvases.each { |c| add("E-PAGE-A11Y", index, "canvas", "a canvas has no text alternative (aria-label, role img or text inside)") unless c["text_alternative"] }
      @controls.each { |c| add("E-PAGE-A11Y", index, "name", "a #{c['tag']} control has no accessible name") if c["name"].to_s.strip.empty? }
      tab_through(page, index)
    end

    # Tab reaches every control, each with a visible focus and a name.
    def tab_through(page, index)
      return if @controls.empty?

      page.evaluate("window.bancoPageHost.focusFrame()")
      reached = Set.new
      (@controls.size + 2).times do
        key(page, "Tab")
        sleep 0.05
        active = audit(page, "active")
        next if active["index"].nil? || active["index"] < 0

        reached << active["index"]
        add("E-PAGE-A11Y", index, "focus", "a #{active['tag']} (#{active['name'].to_s.first(30).inspect}) has no visible focus") unless active["ring"]
      end
      missing = @controls.size - reached.size
      add("E-PAGE-A11Y", index, "tab", "Tab reaches #{reached.size} of #{@controls.size} controls (#{missing} cannot be reached with the keyboard)") if missing.positive?
      collect(page, index, "tab")
    end

    # ---- reduced motion ----------------------------------------------------------------------------------------------------
    def reduced_motion(ctx, index, seed)
      page = open(ctx, seed, wide, reduced: true)
      return unless wait_ready(page, index, "reduced")

      shot_taken = false
      MOTION_ATTEMPTS.times do |attempt|
        settle(page)
        shot(page, "reduced", index, wide.first) unless shot_taken
        shot_taken = true
        height = frame_height(page)
        first = png(page, height)
        sleep 1.0
        # A frame that is still being resized (its height message came late) is layout settling, not motion: the pair is taken again from
        # the new size (three tries; a frame still resizing at the last one is reported). Pixels that change at a steady size are motion.
        later = frame_height(page)
        next if attempt < MOTION_ATTEMPTS - 1 && later != height

        add("E-PAGE-MOTION", index, "reduced", "under reduced motion two screenshots one second apart differ") unless later == height && png(page, height) == first
        break
      end
      collect(page, index, "reduced")
    end

    # ---- no WebGL ------------------------------------------------------------------------------------------------------------
    def no_webgl(ctx, index, seed)
      page = open(ctx, seed, wide, nowebgl: true)
      ready = wait_ready(page, index, "no-webgl")
      unless ready
        add("E-PAGE-NO-FALLBACK", index, "no-webgl", "with WebGL missing the page never started (call banco.fallback() when banco.webgl() is false)")
        return
      end
      settle(page)
      state = collect(page, index, "no-webgl")
      text = audit(page, "text")["text"].to_s
      shot(page, "fallback", index, wide.first)
      needle = @manifest["fallback_it"].to_s.split.first(4).join(" ")
      add("E-PAGE-NO-FALLBACK", index, "no-webgl", "with WebGL missing the page did not show fallback_it (banco.fallback())") unless needle.empty? || text.include?(needle)
      _ = state
    end

    # ---- the scripted session --------------------------------------------------------------------------------------------
    def scripted_session(ctx, index, seed)
      page = open(ctx, seed, wide)
      return unless wait_ready(page, index, "session")

      settle(page)
      info = audit(page, "controls")
      @controls = info["controls"] || []
      @canvases = info["canvases"] || []
      page.evaluate("window.bancoPageHost.focusFrame()")
      frames0 = audit(page, "frames")
      started = @clock.call
      actions = build_actions
      shots_at = @rule["session_shots"]
      1.upto(@rule["session_actions"]) do |n|
        actions = next_actions(page) if game? && (n % GAME_STRETCH) == 1 && n > 1
        perform(page, actions.shift || [ :key, "Tab" ])
        shot(page, "session", index, wide.first, "action" => n) if shots_at.include?(n)
        collect(page, index, "action #{n}") if (n % 10).zero?
      end
      measure_frames(page, index, frames0, started)
      page.evaluate("window.bancoPageHost.setVisible(false)")
      sleep 0.4
      page.evaluate("window.bancoPageHost.setVisible(true)")
      sleep 0.4
      page.command("Emulation.setDeviceMetricsOverride", width: narrow.first, height: narrow.last, deviceScaleFactor: 1, mobile: false)
      sleep 0.8
      collect(page, index, "resize")
      idle(page, index)
      budgets(page, index)
      check_resources(page, index)
      page.evaluate("window.bancoPageHost.log.saved")
    end

    # The actions: Tab through every control twice, Enter and Space on each button, the arrows on a thing of the scene, End and Home on each slider, 10 drags on
    # the canvas; cut at the count (60), and Tab presses follow when the page has fewer controls.
    def build_actions
      list = []
      (@controls.size * 2).times { list << [ :key, "Tab" ] }
      list.concat(presses)
      @canvases.first(1).each { |c| 10.times { |k| list << [ :drag, c["rect"], k ] } }
      list
    end

    def presses
      @controls.flat_map do |c|
        at = [ :focus, c["index"] ]
        if c["arrows"] then [ at, [ :key, "Enter" ], at, [ :key, "ArrowRight" ], [ :key, "Enter" ] ]
        elsif c["tag"] == "button" || c["role"] == "button" then [ at, [ :key, "Enter" ], at, [ :key, "Space" ] ]
        elsif c["type"] == "range" || c["role"] == "slider" then [ at, [ :key, "End" ], [ :key, "Home" ], [ :key, "ArrowRight" ] ]
        else []
        end
      end
    end

    # A game changes its controls at every turn: from time to time the session looks at them again, or it would press buttons that are gone. The last
    # control first: «Mostra come si fa» and «Avanti» go through the turns of the round.
    def next_actions(page)
      @controls = audit(page, "controls")["controls"] || []
      @controls = @controls.reverse
      presses
    end

    def perform(page, action)
      case action.first
      when :key then key(page, action[1])
      when :focus then audit(page, "focus", action[1])
      when :drag then drag(page, action[1], action[2])
      end
      sleep 0.03
    end

    def key(page, name)
      spec = KEYS.fetch(name)
      base = { key: spec[:key], code: spec[:code], windowsVirtualKeyCode: spec[:vk], nativeVirtualKeyCode: spec[:vk] }
      page.command("Input.dispatchKeyEvent", **base, type: spec[:text] ? "keyDown" : "rawKeyDown", **(spec[:text] ? { text: spec[:text] } : {}))
      page.command("Input.dispatchKeyEvent", **base, type: "keyUp")
    end

    def drag(page, rect, k)
      frame = page.evaluate("window.bancoPageHost.rect()")
      x0 = frame["x"] + rect["x"] + rect["width"] * 0.2
      y = frame["y"] + rect["y"] + rect["height"] * (0.25 + 0.05 * (k % 10))
      x1 = frame["x"] + rect["x"] + rect["width"] * 0.8
      page.command("Input.dispatchMouseEvent", type: "mouseMoved", x: x0, y: y, button: "none")
      page.command("Input.dispatchMouseEvent", type: "mousePressed", x: x0, y: y, button: "left", buttons: 1, clickCount: 1)
      5.times { |s| page.command("Input.dispatchMouseEvent", type: "mouseMoved", x: x0 + (x1 - x0) * (s + 1) / 5.0, y: y + s, button: "left", buttons: 1) }
      page.command("Input.dispatchMouseEvent", type: "mouseReleased", x: x1, y: y, button: "left", buttons: 0, clickCount: 1)
    end

    # ---- kit 1.1: the page starts from what it saved, and in the height of a window ---------------------------------------------------
    def from_saved(ctx, index, seed, saved)
      page = open(ctx, seed, wide, saved: saved)
      ready = wait_ready(page, index, "saved")
      settle(page) if ready
      state = page.evaluate("window.bancoPageHost.state()")
      check_fallback(state, index, "saved")
      errors = state["errors"]
      add("E-PAGE-SAVED", index, "saved", "the page fails when it starts from what it saved: #{errors.first || 'no ready'}") if errors.any? || !ready
      shot(page, "saved", index, wide.first) if ready
    end

    def in_a_window(ctx, index, seed)
      @rule["fill_viewports"].each do |name, viewport|
        step = "fill #{name}"
        page = open(ctx, seed, viewport, fill: true)
        next unless wait_ready(page, index, step)

        settle(page)
        shot(page, "fill", index, viewport.first)
        collect(page, index, step)
        seen = audit(page, "fill")
        unless seen["innerWidth"] # a page already found at fault (it went away, for one) has its verdict; of a good one the silence is no verdict
          raise ChromeRunner::Timeout, "the page did not answer how it fits its window (#{step})" if @errors.empty?

          next
        end

        size = viewport.join(" x ")
        add("E-PAGE-FILL", index, step, "the page scrolls sideways at #{size}: #{seen['scrollWidth']} px wide") if seen["scrollWidth"].to_i > seen["innerWidth"].to_i
        out = Array(seen["aside"]) | (game? ? Array(seen["below"]) : [])
        add("E-PAGE-FILL", index, step, "outside the window at #{size}: #{out.first(5).join(', ')}") if out.any?
      end
    end

    # ---- frames, idle, long tasks, memory --------------------------------------------------------------------------------
    def measure_frames(page, index, frames0, started)
      frames1 = audit(page, "frames")
      return unless frames0["frames"] && frames1["frames"]
      return if @manifest["webgl"] # drawn in software here: the count says nothing of a graphics card (W-PAGE-DRAW looks at the work instead)

      seconds = [ @clock.call - started, 0.1 ].max
      frames = frames1["frames"] - frames0["frames"]
      fps = frames / seconds
      add_warning("W-PAGE-FPS", index, "fps", "#{fps.round(1)} frames per second during the session at #{@rule['throttle']}x slower CPU (at least #{@rule['min_fps']})") if frames > 10 && fps < @rule["min_fps"]
    end

    def idle(page, index)
      windows, quiet = @rule.values_at("idle_windows", "idle_quiet")
      seconds = @rule["idle_ms"] / 1000.0
      counts = [ audit(page, "frames")["frames"] ]
      drawn = []
      windows.times do
        sleep seconds
        counts << audit(page, "frames")["frames"]
        return add_warning("W-PAGE-IDLE-LOOP", index, "idle", "the page did not answer whether it rests: it keeps its processor busy") if counts.last(2).any?(&:nil?)

        drawn << (counts[-1] - counts[-2])
        return if drawn.size >= quiet && drawn.last(quiet).all?(&:zero?)
      end
      add_warning("W-PAGE-IDLE-LOOP", index, "idle", "the page never rests: #{drawn.join(', ')} frames in the #{windows} times #{seconds.round} s after the last interaction (render on demand: let banco.loop rest)")
    end

    def budgets(page, index)
      tasks = audit(page, "longtasks")
      if tasks["tasks"] && tasks["initAt"]
        long = tasks["tasks"].select { |t| t["start"] > tasks["initAt"] && t["ms"] > @rule["longtask_ms"] }
        add_warning("W-PAGE-LONGTASK", index, "longtask", "#{long.size} tasks over #{@rule['longtask_ms']} ms after ready (the longest #{long.map { |t| t['ms'] }.max} ms)") if long.any?
      end
      calls = audit(page, "draw")["calls"].to_i
      add_warning("W-PAGE-DRAW", index, "draw", "#{calls} draw calls at rest (at most #{@rule['max_draw_calls']}): merge what does not move (model), instance what repeats (many)") if calls > @rule["max_draw_calls"]
      heap = audit(page, "heap")["bytes"]
      add("E-PAGE-MEMORY", index, "heap", "the JavaScript heap is #{heap / 1_048_576} MB (at most #{@rule['heap_mb']} MB)") if heap && heap > @rule["heap_mb"] * 1_048_576
      collect(page, index, "end")
    end

    # ---- findings --------------------------------------------------------------------------------------------------------------
    def add(code, seed_index, step, message)
      return if @errors.any? { |e| e["code"] == code && e["step"] == step && e["message"] == message.to_s.first(300) }

      @errors << { "code" => code, "seed_index" => seed_index, "step" => step, "message" => message.to_s.first(300) }
    end

    def add_warning(code, seed_index, step, message)
      return if @warnings.any? { |e| e["code"] == code && e["step"] == step }

      @warnings << { "code" => code, "seed_index" => seed_index, "step" => step, "message" => message.to_s.first(300) }
    end
  end
end
