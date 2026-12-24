require "test_helper"
require "support/chrome_helper"
require "support/validation_servers"
require "support/page_world"

# The validation of a page revision in a real Chrome (D-290, SPEC B7): the sample passes on every seed; each kind of misbehaviour
# gets its code. Skipped without BROWSER_PATH.
class PageRunnerTest < ActiveSupport::TestCase
  include ChromeHelper
  include PageWorld

  setup do
    require_chrome!
    ENV["BANCO_PAGE_SHOTS_DIR"] = Dir.mktmpdir
  end

  teardown do
    FileUtils.rm_rf(ENV.delete("BANCO_PAGE_SHOTS_DIR").to_s)
  end

  # seeds: nil runs all eight; a test of one misbehaviour runs seed 0 (it takes the whole list of steps)
  def run_page(files, scan: true, seeds: [ 0 ], kit: Pages::Kit::DEFAULT)
    revision = store_page!(files, scan: scan)
    Validation::ChromeRunner.session(wait: 900, webgl: revision.manifest["webgl"]) { |session| Validation::PageRunner.new(session, revision: revision, kit: kit, seeds: seeds).call }
  end

  def codes(result) = result.errors.map { |e| e["code"] }.uniq

  test "the sample page passes on all eight seeds with the screenshots and the poster" do
    result = run_page(page_files, seeds: nil)
    assert_equal [], result.errors, "no error"
    assert_equal "passed", result.status
    assert_equal 8, result.seeds.size
    ready = result.shots.select { |s| s["kind"] == "ready" && s["width"] == 1280 }
    assert_equal 8, ready.size
    assert_equal [ 0, 1 ], result.shots.select { |s| s["kind"] == "ready" && s["width"] == 390 }.map { |s| s["seed_index"] }.sort
    session = result.shots.select { |s| s["kind"] == "session" }.group_by { |s| s["seed_index"] }
    assert_equal({ 0 => [ 20, 40, 60 ], 1 => [ 20, 40, 60 ] }, session.transform_values { |list| list.map { |s| s["action"] } })
    assert(result.shots.any? { |s| s["kind"] == "reduced" })
    assert(result.shots.all? { |s| PageShots.exist?(s["sha256"]) })
    assert_equal 8, ready.map { |s| s["seed_index"] }.uniq.size
  end

  test "a page that never calls init is E-PAGE-READY" do
    result = run_page(page_files { |f| f["main.mjs"] = "const x = 1\n" })
    assert_includes codes(result), "E-PAGE-READY"
  end

  test "an uncaught error and a console error are E-PAGE-ERROR" do
    result = run_page(page_files { |f| f["main.mjs"] = %(import { banco } from "banco"\nawait banco.init()\nconsole.error("boom")\nthrow new Error("later")) })
    assert_includes codes(result), "E-PAGE-ERROR"
  end

  test "a network attempt is a CSP violation, E-PAGE-NETWORK" do
    result = run_page(page_files { |f| f["main.mjs"] = %(import { banco } from "banco"\nawait banco.init()\nconst i = document.createElement("canvas")\nwindow.setTimeout?.(1)\nawait Promise.resolve()\ndocument.body.appendChild(i)\nbanco.ready()\n) + %(const img = document.createElement("img")\nimg.setAttribute("src", "http://127.0.0.1:1/x.png")\ndocument.body.appendChild(img)\n) }, scan: false)
    assert_includes codes(result), "E-PAGE-NETWORK"
  end

  test "a stubbed API called is E-PAGE-API" do
    result = run_page(page_files { |f| f["main.mjs"] = %(import { banco } from "banco"\nawait banco.init()\ntry { new RTCPeerConnection() } catch (e) {}\nbanco.ready()\n) }, scan: false)
    assert_includes codes(result), "E-PAGE-API"
  end

  test "a page that navigates its frame is E-PAGE-NAVIGATION" do
    result = run_page(page_files { |f| f["main.mjs"] = %(import { banco } from "banco"\nawait banco.init()\nbanco.ready()\nsetTimeout(() => { document.location = "about:blank#x" }, 100)\n) }, scan: false)
    assert_includes codes(result), "E-PAGE-NAVIGATION"
  end

  test "a slider without a name and a canvas without an alternative are E-PAGE-A11Y" do
    result = run_page(page_files { |f| f["main.mjs"] = %(import { banco } from "banco"\nawait banco.init()\nconst root = document.getElementById("app")\nconst c = document.createElement("canvas")\nconst s = document.createElement("input")\ns.type = "range"\nroot.append(c, s)\nbanco.ready()\n) })
    assert_includes codes(result), "E-PAGE-A11Y"
  end

  test "motion under reduced motion is E-PAGE-MOTION" do
    main = <<~JS
      import { banco } from "banco"
      await banco.init()
      const root = document.getElementById("app")
      const box = document.createElement("div")
      box.setAttribute("role", "img")
      box.setAttribute("aria-label", "Un quadrato che si muove sempre")
      box.style.cssText = "width:40px;height:40px;background:#000;position:relative"
      root.append(box)
      banco.ready()
      const tick = () => { box.style.left = `${(performance.now() / 4) % 300}px`; requestAnimationFrame(tick) }
      tick()
    JS
    result = run_page(page_files { |f| f["main.mjs"] = main }, scan: false)
    assert_includes codes(result), "E-PAGE-MOTION"
    assert(result.warnings.any? { |w| w["code"] == "W-PAGE-IDLE-LOOP" })
  end

  # The frame is sized by a message the page sends when its body changes; on a loaded host the message can come after the first screenshot.
  # A frame that grows once, late, is layout settling (found on a loaded CI runner as a false E-PAGE-MOTION); pixels that change at a
  # steady size stay motion (the test above).
  LATE_GROWTH = <<~JS
    import { banco } from "banco"
    await banco.init()
    const root = document.getElementById("app")
    const note = document.createElement("p")
    note.textContent = "Una pagina ferma che si allunga una volta, in ritardo."
    root.append(note)
    banco.ready()
    window.setTimeout(() => {
      const more = document.createElement("p")
      more.style.cssText = "height:400px;margin:0"
      more.textContent = "Altro testo"
      root.append(more)
      banco.resize()
    }, 1700)
  JS

  test "a frame that grows once, late, is not motion" do
    result = run_page(page_files { |f| f["main.mjs"] = LATE_GROWTH }, scan: false)
    assert_not_includes codes(result), "E-PAGE-MOTION"
  end

  # ---- kit 1.1 (D-429) ------------------------------------------------------------------------------------------------------------

  test "the game of the brief passes with WebGL 2 on, starts again from what it saved, and fits a window" do
    result = run_page(page_files("math.pages-game"))
    assert_equal [], result.errors
    assert_equal true, result.webgl2
    kinds = result.shots.group_by { |s| s["kind"] }
    assert_equal [ [ 1280, 700 ], [ 390, 700 ] ], kinds["fill"].map { |s| s.values_at("width", "height") }
    assert_equal 1, kinds["saved"].size, "the session went through a turn and the page saved"
    assert_not_equal kinds["ready"].first["sha256"], kinds["saved"].first["sha256"], "it goes on where he was"
    assert_empty result.warnings.map { |w| w["code"] } & %w[W-PAGE-IDLE-LOOP W-PAGE-NONDETERMINISTIC W-PAGE-SAVED]
  end

  test "a page that shows something else at each load is W-PAGE-NONDETERMINISTIC" do
    main = <<~JS
      import { banco } from "banco"
      await banco.init()
      const number = document.createElement("p")
      number.textContent = `Numero ${String(crypto.getRandomValues(new Uint32Array(1))[0]).padStart(10, "0")}`
      document.getElementById("app").append(number)
      banco.ready()
    JS
    result = run_page(page_files { |f| f["main.mjs"] = main }, scan: false)
    assert_equal [], result.errors
    assert_includes result.warnings.map { |w| w["code"] }, "W-PAGE-NONDETERMINISTIC"
  end

  NO_PAGE = Struct.new(:manifest).new({}) # for the two measures below, which need no page of ours

  test "W-PAGE-NONDETERMINISTIC counts one colour for another near it, and not the noise of a raster" do
    runner = Validation::PageRunner.new(nil, revision: NO_PAGE, kit: "1.1")
    Validation::ChromeRunner.session do |session|
      session.context do |ctx|
        picture = ->(colour) do
          page = ctx.create_page
          page.go_to("about:blank")
          page.evaluate("document.body.style.margin = 0; document.body.innerHTML = `<div style='width:60px;height:60px;background:${arguments[0]}'></div>`", colour)
          page.screenshot(format: "png", encoding: :base64)
        end
        blue = picture.call("rgb(60,110,190)")
        assert_equal({ "strong" => 0, "wide" => 0 }, runner.send(:pixels_apart, ctx, blue, blue))
        assert_equal({ "strong" => 0, "wide" => 3600 }, runner.send(:pixels_apart, ctx, blue, picture.call("rgb(110,90,200)")))
        assert_equal({ "strong" => 0, "wide" => 0 }, runner.send(:pixels_apart, ctx, blue, picture.call("rgb(66,104,190)")), "the noise of a raster")
      end
    end
  end

  # The frame counter of a page over time, as `idle` reads it: frames(second) is how many are drawn in that second (nil: the page does not answer).
  def warned_idle(&frames)
    runner = Validation::PageRunner.new(nil, revision: NO_PAGE, kit: "1.1")
    now = 0
    runner.define_singleton_method(:sleep) { |seconds| now += seconds }
    runner.define_singleton_method(:audit) { |*| frames.call(now) ? { "frames" => (0...now.round).sum { |s| frames.call(s) } } : { "timeout" => true } }
    runner.send(:idle, nil, 0)
    runner.instance_variable_get(:@warnings).map { |w| w["code"] }
  end

  test "W-PAGE-IDLE-LOOP: a demonstration may end; a page that moves again and again, or does not answer, never rests" do
    assert_empty warned_idle { 0 }
    assert_empty warned_idle { |s| s < 40 && s % 8 < 4 ? 60 : 0 }, "a demonstration of five steps"
    assert_equal %w[W-PAGE-IDLE-LOOP], warned_idle { 1 }
    assert_equal %w[W-PAGE-IDLE-LOOP], warned_idle { |s| s % 6 < 3 ? 60 : 0 }
    assert_equal %w[W-PAGE-IDLE-LOOP], warned_idle { |s| (s % 5).zero? ? 1 : 0 }
    assert_equal %w[W-PAGE-IDLE-LOOP], warned_idle { nil }
  end

  test "fallback_it outside the pass without WebGL is no verdict for a page of WebGL, an error for another" do
    page = ->(webgl) do
      page_files do |f|
        f["main.mjs"] = %(import { banco } from "banco"\nawait banco.init()\nbanco.fallback()\n)
        f["page.json"] = JSON.generate(JSON.parse(f["page.json"]).merge("webgl" => webgl, "fallback_it" => "Questo disegno ha bisogno di un altro dispositivo per essere visto."))
      end
    end
    error = assert_raises(Validation::ChromeRunner::Unavailable) { run_page(page.call(true), seeds: [ 2 ]) }
    assert_match(/fallback_it/, error.message)
    result = run_page(page.call(false), seeds: [ 2 ])
    assert_equal [ [ "E-PAGE-ERROR", "the page showed fallback_it instead of itself" ] ], result.errors.map { |e| e.values_at("code", "message") }.uniq
  end

  test "a page with webgl gets no verdict in a Chrome without WebGL 2" do
    blind = Class.new(Validation::PageRunner) do
      def webgl2 = { "available" => false, "why" => "turned off here" }
    end
    revision = store_page!(page_files("math.pages-game"))
    error = assert_raises(Validation::ChromeRunner::Unavailable) do
      Validation::ChromeRunner.session(wait: 900) { |session| blind.new(session, revision: revision, kit: Pages::Kit::DEFAULT, seeds: [ 0 ]).call }
    end
    assert_match(/WebGL 2 is not available .*turned off here/, error.message)
  end

  test "a good page that does not say how it fits its window gets no verdict" do
    deaf = Class.new(Validation::PageRunner) do
      def audit(page, what, arg = nil) = what == "fill" ? { "timeout" => true } : super
    end
    revision = store_page!(page_files)
    error = assert_raises(Validation::ChromeRunner::Timeout) do
      Validation::ChromeRunner.session(wait: 900) { |session| deaf.new(session, revision: revision, kit: Pages::Kit::DEFAULT, seeds: [ 0 ]).call }
    end
    assert_match(/how it fits its window/, error.message)
  end

  # What only a real scene shows: antialiasing and shadow left out, an arrow right after a new list of targets, an object with several materials that goes
  # away, a drag over the horizon that still gives a point, a stage disposed of while its context is lost.
  HARD_ON_THE_STAGE = <<~JS
    import { banco } from "banco"
    import { BoxGeometry, Mesh, MeshBasicMaterial } from "three"
    import { box, createStage, mesh } from "banco/stage"
    await banco.init()
    if (!banco.webgl2()) banco.fallback()
    else {
      const host = document.createElement("div")
      host.style.cssText = "position:relative;height:320px"
      document.getElementById("app").append(host)
      const stage = createStage(host, { label: "Un cubo", view: { pitch: 0.1 }, antialias: false, shadow: false })
      if (stage.renderer.getContext().getContextAttributes().antialias) throw new Error("antialias was not asked for")
      if (stage.renderer.shadowMap.enabled) throw new Error("the shadow was not asked for")
      const many = Array.from({ length: 6 }, () => new MeshBasicMaterial())
      stage.remove(stage.add(new Mesh(new BoxGeometry(), many)))
      const cube = stage.add(mesh(box(1, 1, 1), "red"))
      const two = [cube, stage.add(mesh(box(1, 1, 1), "blue", { x: 2 }))]
      const list = () => two.map((object, i) => ({ object, name: `Cubo ${i + 1}` }))
      stage.targets(list())
      stage.targets(list()) // as a pick does: the arrow comes before the next frame
      if ([...host.querySelectorAll(".g-target")].some((b) => b.tabIndex !== 0)) throw new Error("a target out of the reach of Tab")
      let arrived = false
      host.querySelectorAll(".g-target")[1].focus = () => { arrived = true } // a frame nobody has touched gets no real focus here
      stage.first().dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowRight", bubbles: true, cancelable: true }))
      if (!arrived) throw new Error("the arrow was lost")
      const phases = []
      stage.targets([{ object: cube, name: "Cubo", drag: (point, phase) => phases.push(phase, point.x, point.z) }])
      await stage.wait(100)
      await stage.wait(100)
      const canvas = stage.canvas
      canvas.setPointerCapture = () => {}
      const r = canvas.getBoundingClientRect()
      const ring = host.querySelector(".g-target").getBoundingClientRect()
      const at = [ring.x + ring.width / 2, ring.y + ring.height / 2]
      const send = (type, x, y) => canvas.dispatchEvent(new PointerEvent(type, { pointerId: 1, pointerType: "mouse", clientX: x, clientY: y, bubbles: true }))
      send("pointerdown", ...at)
      send("pointermove", at[0], r.y + 2)
      send("pointerup", at[0], r.y + 2)
      if (phases.filter((x) => typeof x === "string").join() !== "start,move,end" || !phases.every((x) => typeof x === "string" || Number.isFinite(x))) throw new Error(`drag: ${phases}`)
      stage.renderer.getContext().getExtension("WEBGL_lose_context").loseContext()
      await new Promise((resolve) => canvas.addEventListener("webglcontextlost", resolve))
      stage.dispose()
      stage.wake()
      banco.ready()
    }
  JS

  test "a stage keeps the arrows, several materials, a drag over the horizon and the loss of its context without an error" do
    files = page_files("math.pages-game") do |f|
      f["main.mjs"] = HARD_ON_THE_STAGE
      f["page.json"] = JSON.generate(JSON.parse(f["page.json"]).except("game"))
    end
    assert_equal [], run_page(files, seeds: [ 2 ]).errors # a seed that looks at ready, errors and network only
  end

  RETURNS_BADLY = <<~JS
    import { banco } from "banco"
    const { saved } = await banco.init()
    const go = document.createElement("button")
    go.textContent = saved ? saved.list[3].name : "Salva"
    go.addEventListener("click", () => banco.save({ list: [] }))
    document.getElementById("app").append(go)
    banco.ready()
  JS

  test "a page that fails when it finds what it saved is E-PAGE-SAVED" do
    result = run_page(page_files { |f| f["main.mjs"] = RETURNS_BADLY })
    assert_equal [ "E-PAGE-SAVED" ], codes(result)
  end

  LOW = <<~JS
    import { banco } from "banco"
    const { fill } = await banco.init()
    const go = document.createElement("button")
    go.textContent = "In fondo"
    go.style.marginTop = fill ? "900px" : "0"
    const wide = document.createElement("p")
    wide.textContent = "Una riga larga"
    if (WIDE && fill) wide.style.width = "1400px"
    document.getElementById("app").append(go, wide)
    banco.ready()
  JS

  test "with fill a page may be long but not wide, and a game must fit" do
    page = ->(wide:, game:) do
      run_page(page_files do |f|
        f["main.mjs"] = LOW.sub("WIDE", wide.to_s)
        f["page.json"] = JSON.generate(JSON.parse(f["page.json"]).merge("game" => game))
      end)
    end
    assert_equal [], codes(page.call(wide: false, game: false))
    assert_equal [ "E-PAGE-FILL" ], codes(page.call(wide: true, game: false))
    game = page.call(wide: false, game: true)
    assert_equal [ "E-PAGE-FILL" ], codes(game)
    assert_includes game.warnings.map { |w| w["code"] }, "W-PAGE-SAVED"
  end
end
