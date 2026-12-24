require "application_system_test_case"
require_relative "../support/lesson_events_world"
require_relative "../support/student_session"

# cell and nested on the student's page in Chrome (D-312): the numbers and the key, Avanti lighting the four shared parts, a tap that reads a part's job
# or the author's note (on any shape of the part, not only on its button), "Solo le differenze", the water of the vacuole, the select checks over a
# cell's parts (one cell and two, never with chips; the wall's and the membrane's buttons each on its own band; the part that is tapped lights, D-435) and the levels (neither the drawing nor
# the page source names a candidate), an example that moves its linked cell and asks the kind of a cell only its label names, the focus moving out
# through the levels, and reduced motion. The gallery test/fixtures/lesson2/gallery/science-biology.md is the lesson.
# D-415: the lysosomes, the cytoskeleton (fibres) and the rough and the smooth reticulum (cards 13 to 15 of the gallery) at 390 px: drawn, named, read on a tap
# of the part's own shape, lit one at a time, apart from the ribosomes' dots, and the select over them.
# Screenshots in BANCO_SHOT_DIR: the look gate, every card at 390 and 1280 px in the cream and the dark theme.
class BiologyFiguresTest < ApplicationSystemTestCase
  include LessonEventsWorld
  include StudentSession

  TRIAL_HEADERS = { "Remote-User" => "trial-x", "Remote-Groups" => "banco-student" }.freeze
  SHOT_DIR = ENV.fetch("BANCO_SHOT_DIR", File.join(Dir.tmpdir, "banco-shots"))
  PART_NAMES = %w[wall membrane cytoplasm nucleoid nucleus dna ribosomes mitochondria chloroplasts vacuole er er_rough er_smooth golgi vesicles lysosome cytoskeleton flagellum].freeze

  def lesson_body
    @gallery_body ||= Lessons::Parser2.call(Rails.root.join("test/fixtures/lesson2/gallery/science-biology.md").read, Validation::Findings.new).body.merge("key" => TOPIC)
  end

  setup do
    @saved_users = ENV["BANCO_STUDENT_USERS"]
    ENV["BANCO_STUDENT_USERS"] = "trial-x=prova-1"
    FileUtils.mkdir_p(SHOT_DIR)
    build_student_world(approve: false, release: false)
    sign_in_as :student
    page.driver.current_page.headers.set(TRIAL_HEADERS)
    page.current_window.resize_to(1280, 900)
  end

  teardown do
    begin
      page.driver.current_page.command("Emulation.setEmulatedMedia", media: "", features: [ { name: "prefers-reduced-motion", value: "no-preference" } ])
      page.current_window.resize_to(1280, 900)
    rescue StandardError
      nil
    end
    sign_out_env
    @saved_users ? ENV["BANCO_STUDENT_USERS"] = @saved_users : ENV.delete("BANCO_STUDENT_USERS")
  end

  def shot(name) = page.driver.save_screenshot(File.join(SHOT_DIR, "biology-#{name}.png"), full: true)

  def open_card(n, size: [ 1280, 900 ])
    page.current_window.resize_to(*size)
    visit "about:blank"
    visit "/topics/#{TOPIC}/lesson?n=#{SecureRandom.hex(3)}#scheda-#{n}"
    wait_for_lesson_ready(wait: 20)
    assert_selector "#scheda-#{n} .dg", wait: 10
  end

  # Does the select button `target` of the card's figure cover a point of the shapes (`stroke`: their line only, as Chrome hit-tests it; else their
  # fill too)? Every pixel of the button is tried.
  def button_covers?(card, target, shapes, stroke: false)
    page.evaluate_script(<<~JS)
      (() => {
        const fig = document.querySelector("#scheda-#{card} .dg")
        const svg = fig.querySelector("svg.dg-svg")
        const b = fig.querySelector(".dg-target[data-target='#{target}']").getBoundingClientRect()
        const s = svg.getBoundingClientRect()
        const nodes = [...svg.querySelectorAll("#{shapes}")]
        if (nodes.length === 0) throw new Error("no #{shapes}")
        for (let x = Math.floor(b.left); x <= b.right; x++) for (let y = Math.floor(b.top); y <= b.bottom; y++) {
          const p = new DOMPoint(x - s.left, y - s.top)
          if (nodes.some((n) => n.isPointInStroke(p) || (#{!stroke} && n.isPointInFill(p)))) return true
        }
        return false
      })()
    JS
  end

  # A real tap at a point of the page (CSS px from the window's top left).
  def tap_at(x, y) = page.driver.current_page.mouse.click(x: x, y: y)

  # The figure's wall and membrane buttons (t1 and t2 in a cell whose first parts are wall and membrane) each keep to their own band.
  def assert_wall_and_membrane_apart(card)
    assert button_covers?(card, "t1", "path.dg-cp-band"), "card #{card}: the wall's button is on its band"
    assert_not button_covers?(card, "t1", "path.dg-cp-edge", stroke: true), "card #{card}: the wall's button reaches the membrane"
    assert button_covers?(card, "t2", "path.dg-cp-edge", stroke: true), "card #{card}: the membrane's button is on its line"
    assert_not button_covers?(card, "t2", "path.dg-cp-band"), "card #{card}: the membrane's button reaches the wall"
  end

  test "two cells with one key; Avanti lights the four shared parts and dims the rest; a tap reads a part's job or the author's note" do
    open_card(1)
    assert_selector "#scheda-1 .dg-cell .dg-ctitle", text: "Batterio"
    assert_selector "#scheda-1 .dg-ckey", text: "DNA (nucleoide)"
    assert_selector "#scheda-1 .dg-ckey", text: "mitocondri"
    assert_no_selector "#scheda-1 .dg-cp.is-lit"
    click_button "Passo avanti"
    assert_selector "#scheda-1 .dg-op", text: "Le quattro parti di tutte e due"
    assert_selector "#scheda-1 .dg-cp-nucleoid.is-lit"
    assert_selector "#scheda-1 .dg-cp-dna.is-lit"
    assert_selector "#scheda-1 .dg-cp-mitochondria.is-dim"
    assert_selector "#scheda-1 .dg-cp-halo", minimum: 4
    find("#scheda-1 .dg-hit[aria-label^='Ribosomi']", match: :first).click
    assert_selector "#scheda-1 .dg-question", text: "Ribosomi: Costruiscono le proteine."
    find("#scheda-1 .dg-hit[aria-label^='DNA (nucleoide)']").click
    assert_selector "#scheda-1 .dg-question", text: "DNA (nucleoide): Il DNA sta nel citoplasma: intorno non c'è un nucleo."
    find("#scheda-1 .dg-desc summary").click
    assert_text "Evidenziate: membrana, citoplasma, DNA e ribosomi."
  end

  test "Solo le differenze lights the wall, the chloroplasts and the vacuole of the plant cell and says so" do
    open_card(2)
    chip = find("#scheda-2 .dg-chipbtn", text: "Solo le differenze")
    assert_equal "false", chip["aria-pressed"]
    chip.click
    assert_equal "true", chip["aria-pressed"]
    assert_selector "#scheda-2 .dg-cp-vacuole.is-lit"
    assert_selector "#scheda-2 .dg-cp-wall.is-lit"
    assert_selector "#scheda-2 .dg-cp-nucleus.is-dim", minimum: 2 # the shared parts dim in both cells
    assert_selector "#scheda-2 .dg-live", text: "Accese le parti che ha solo una delle due cellule: parete cellulare, cloroplasti e vacuolo.", visible: :all
    shot "compare-on-1280"
  end

  test "names on a tap only, with the author's note; the vacuole empties and the membrane pulls away from the wall" do
    open_card(4, size: [ 390, 844 ])
    within("#scheda-4 .dg-labels") { assert_no_text "cloroplasti" }
    assert_text "Tocca una parte per leggere il suo nome e che cosa fa."
    find("#scheda-4 .dg-hit[aria-label^='Cloroplasti']").click
    assert_selector "#scheda-4 .dg-question", text: "Cloroplasti: Nelle radici sotto terra i cloroplasti non ci sono."
    # on a phone no outline shows the buttons: a tap on any shape of a part reads it. The first chloroplast drawn is far from the chloroplasts' button,
    # and the top of the wall far from the wall's (on the left edge).
    find("#scheda-4 .dg-hit[aria-label^='Ribosomi']").click
    assert_selector "#scheda-4 .dg-question", text: "Ribosomi:"
    page.execute_script("document.querySelector('#scheda-4 .dg').scrollIntoView({ block: 'center' })")
    where = page.evaluate_script(<<~JS)
      (() => {
        const centre = (r) => [r.left + r.width / 2, r.top + r.height / 2]
        const leaf = document.querySelector("#scheda-4 path.dg-cp-chloroplasts").getBoundingClientRect()
        const button = document.querySelector("#scheda-4 .dg-hit[aria-label^='Cloroplasti']").getBoundingClientRect()
        const wall = document.querySelector("#scheda-4 path.dg-cp-wall").getBoundingClientRect()
        const wallButton = document.querySelector("#scheda-4 .dg-hit[aria-label^='Parete']").getBoundingClientRect()
        return { leaf: centre(leaf), button: centre(button), size: button.width, wall: [wall.left + wall.width * 0.6, wall.top + 4], wallButton: centre(wallButton) }
      })()
    JS
    assert_operator Math.hypot(where["leaf"][0] - where["button"][0], where["leaf"][1] - where["button"][1]), :>, 2 * where["size"], "a chloroplast away from the button"
    tap_at(*where["leaf"])
    assert_selector "#scheda-4 .dg-question", text: "Cloroplasti: Nelle radici sotto terra i cloroplasti non ci sono."
    assert_operator Math.hypot(where["wall"][0] - where["wallButton"][0], where["wall"][1] - where["wallButton"][1]), :>, 2 * where["size"]
    tap_at(*where["wall"])
    assert_selector "#scheda-4 .dg-question", text: "Parete cellulare: Uno strato rigido fuori dalla membrana"
    open_card(5, size: [ 390, 844 ])
    width = -> { page.evaluate_script("document.querySelector('#scheda-5 .dg-cp-vacuole').getBBox().width") }
    full = width.call
    2.times { click_button "Passo avanti" }
    assert_selector "#scheda-5 .dg-op", text: "Poca acqua"
    assert_operator width.call, :<, full * 0.7
  end

  test "select over a cell's parts: neutral zones, no part named anywhere in the figure, the answer graded" do
    open_card(7, size: [ 390, 844 ])
    assert_selector "#scheda-7 .dg-target", count: 5
    html = find("#scheda-7 .dg")["outerHTML"]
    PART_NAMES.each { |p| assert_no_match(/dg-cp-#{p}\b|:#{p}\b/, html, "the select figure names #{p}") }
    assert_no_match(/nucleoide|ribosomi|parete/i, html)
    assert_equal "zona 1 di 5, Parte 1 di 5", find("#scheda-7 .dg-target[data-target='t1']")["aria-label"]
    assert_wall_and_membrane_apart(7)
    find("#scheda-7 .dg-target[data-target='t5']").click
    click_button "Controlla"
    assert_selector "#scheda-7 .verdict-wrong", wait: 5
    assert_text "Quelli sono i ribosomi"
    find("#scheda-7 .dg-target[data-target='t4']").click
    click_button "Controlla"
    assert_selector "#scheda-7 .verdict-right", wait: 5
    open_card(8, size: [ 390, 844 ])
    assert_selector "#scheda-8 .dg-target", count: 8
    assert_wall_and_membrane_apart(8)
    open_card(8)
    assert_selector "#scheda-8 .dg-target", count: 8
    assert_wall_and_membrane_apart(8)
    %w[t1 t7 t8].each { |t| find("#scheda-8 .dg-target[data-target='#{t}']").click }
    click_button "Controlla"
    assert_selector "#scheda-8 .verdict-right", wait: 5
  end

  # Every target of the card's select figure: its box, and whether a tap in the middle of the box reaches its own button.
  def targets_of(card)
    page.evaluate_script(<<~JS)
      [...document.querySelectorAll("#scheda-#{card} .dg-target")].map((b) => {
        b.scrollIntoView({ block: "center" })
        const r = b.getBoundingClientRect()
        const hit = document.elementFromPoint(r.x + r.width / 2, r.y + r.height / 2)
        return { id: b.dataset.target, x: r.x + window.scrollX, y: r.y + window.scrollY, w: r.width, h: r.height, own: b.contains(hit) }
      })
    JS
  end

  # A point of the window on a shape of the target that no button covers, or nil: where a finger lands on the part itself.
  def point_on_part(card, target)
    page.evaluate_script(<<~JS)
      (() => {
        const shapes = [...document.querySelectorAll("#scheda-#{card} [data-hit-for='#{target}']")].filter((s) => s.matches(".dg-cp-neutral"))
        for (const shape of shapes) {
          const m = shape.getScreenCTM()
          for (let k = 0; k < 60; k++) {
            const p = shape.getPointAtLength((shape.getTotalLength() * k) / 60).matrixTransform(m)
            if (document.elementFromPoint(p.x, p.y)?.dataset?.hitFor === "#{target}") return [p.x, p.y]
          }
          const r = shape.getBoundingClientRect() // the cytoplasm: its outline is the membrane's, so a point inside
          for (let k = 0; k < 400; k++) {
            const [x, y] = [r.x + (r.width * ((k % 20) + 0.5)) / 20, r.y + (r.height * (Math.floor(k / 20) + 0.5)) / 20]
            if (document.elementFromPoint(x, y)?.dataset?.hitFor === "#{target}") return [x, y]
          }
        }
        return null
      })()
    JS
  end

  # D-435: the student sees what he taps. The cards are a leaf's cell, a bacterium with a cheek's cell, an animal cell with the new parts.
  { 320 => 24, 390 => 28, 1280 => 36 }.each do |width, least|
    test "select over a cell at #{width} px: no button covers another, a tap on the part itself chooses it, and the whole part lights" do
      [ 8, 10, 15 ].each do |card|
        open_card(card, size: [ width, width < 600 ? 844 : 900 ])
        list = targets_of(card)
        assert list.all? { |t| t["own"] && [ t["w"], t["h"] ].min >= least }, "card #{card}: #{list.inspect}"
        list.combination(2) do |a, b|
          both = %w[x y].zip(%w[w h]).map { |at, side| [ a[at] + a[side], b[at] + b[side] ].min - [ a[at], b[at] ].max }
          assert_operator both.min, :<=, width == 320 ? 4 : 0.5, "card #{card}: #{a['id']} and #{b['id']} overlap" # at 320 px a button keeps 28 px
        end
        page.execute_script("document.querySelector('#scheda-#{card} .dg').scrollIntoView({ block: 'center' })")
        list.each do |t|
          on = -> { page.evaluate_script("[...new Set([...document.querySelectorAll('#scheda-#{card} .dg-cp.is-selected')].map((s) => s.dataset.hitFor))]") }
          point = point_on_part(card, t["id"])
          assert point, "card #{card}: #{t['id']} has no point to tap outside the buttons"
          tap_at(*point)
          assert_selector "#scheda-#{card} .dg-target[data-target='#{t['id']}'][aria-pressed='true']"
          assert_includes on.call, t["id"]
          tap_at(*point)
          assert_selector "#scheda-#{card} .dg-target[data-target='#{t['id']}'][aria-pressed='false']"
          assert_not_includes on.call, t["id"]
        end
        find("#scheda-#{card} .dg-target[data-target='t2']").click
        shot("select-#{width}-card#{card}")
      end
    end
  end

  test "an example moves its linked cell step by step, its blank asks the kind of a cell the figure never names, and the answer opens the next states" do
    open_card(9, size: [ 390, 844 ])
    within("#scheda-9") do
      assert_no_button "Passo avanti" # the steps drive the figure
      click_button "Mostra il primo passo"
      assert_selector ".dg-op", text: "Il nucleo"
      assert_selector ".dg-cp-nucleus.is-lit", minimum: 2
      click_button "Mostra tutto"
      assert_selector ".step-blank", visible: :visible
      assert_selector ".dg-op", text: "Parete e cloroplasti" # the state of the blank's step waits for its answer
      find(".dg-desc summary").click
      assert_text "La seconda, Seconda cellula:"
      assert_no_match(/animale|vegetale/, find(".dg-desc p").text, "the description does not answer the blank")
      all(".dg-hit", visible: :all).each { |b| assert_no_match(/animale|vegetale/, b["aria-label"]) }
      find("label.option", text: "un batterio").click
      click_button "Controlla"
      assert_selector ".verdict-wrong", wait: 5
      assert_text "Ha il nucleo: non è un batterio."
      find("label.option", text: "animale, per esempio della guancia").click
      click_button "Controlla"
      assert_selector ".verdict-right", wait: 5
      assert_selector ".dg-op", text: "Intorno solo la membrana" # the server's figure has the states of the steps now open
      click_button "Mostra il passo successivo"
      assert_selector ".dg-op", text: "I mitocondri"
      assert_selector ".example-result", text: "La prima è di una foglia"
    end
  end

  test "select over two cells: the first cell's parts then the second's, no chips, the answer graded" do
    open_card(10, size: [ 390, 844 ])
    within("#scheda-10") do
      assert_selector ".dg-target", count: 10
      assert_no_selector ".dg-chipbtn" # two cells that differ: the comparison is never offered in a select check
      assert_no_text "Solo le differenze"
      html = find(".dg")["outerHTML"]
      PART_NAMES.each { |p| assert_no_match(/dg-cp-#{p}\b|:#{p}\b/, html, "the select figure names #{p}") }
    end
    assert_wall_and_membrane_apart(10)
    within("#scheda-10") do
      find(".dg-target[data-target='t8']").click # the nucleus of the cheek cell alone
      click_button "Controlla"
      assert_selector ".verdict-wrong", wait: 5
      assert_text "Anche il batterio ha il DNA"
      find(".dg-target[data-target='t4']").click # and the nucleoid of the bacterium
      click_button "Controlla"
      assert_selector ".verdict-right", wait: 5
    end
  end

  test "nested: the focus moves out level by level; select over the levels keeps the examples and hides the names" do
    open_card(11, size: [ 390, 844 ])
    assert_selector "#scheda-11 .dg-nbox", count: 5
    assert_selector "#scheda-11 .dg-nbox.is-focus", count: 1
    assert_selector "#scheda-11 .dg-nname-focus", text: "cellula"
    click_button "Passo avanti"
    assert_selector "#scheda-11 .dg-nname-focus", text: "tessuto"
    assert_selector "#scheda-11 .dg-ninside-name", text: "organuli"
    open_card(12)
    assert_selector "#scheda-12 .dg-target", count: 5
    within("#scheda-12 .dg") do
      assert_text "il cervello"
      assert_no_text "organo"
    end
    # nor does the page source: the check's figure in the lesson's body (its stem names the level it asks for: "Tocca il riquadro dell'organo.")
    body = JSON.parse(page.evaluate_script("document.getElementById('lesson-body').textContent"))
    check = body["cards"].flat_map { |c| c["blocks"] }.find { |b| b["type"] == "check" && b["targets"] == "levels" }
    figure = check.fetch("diagram").to_json
    assert_no_match(/organo|organ/, figure)
    assert_includes figure, "il cervello"
    assert_no_match(/organ/, find("#scheda-12 .dg")["outerHTML"])
    find("#scheda-12 .dg-target[data-target='t4']").click
    click_button "Controlla"
    assert_selector "#scheda-12 .verdict-wrong", wait: 5
    find("#scheda-12 .dg-target[data-target='t3']").click
    click_button "Controlla"
    assert_selector "#scheda-12 .verdict-right", wait: 5
  end

  test "reduced motion: the arrow of a state appears without the fade, the parts without a transition" do
    page.driver.current_page.command("Emulation.setEmulatedMedia", media: "", features: [ { name: "prefers-reduced-motion", value: "reduce" } ])
    open_card(3)
    assert page.evaluate_script("matchMedia('(prefers-reduced-motion: reduce)').matches")
    click_button "Passo avanti"
    assert_selector "#scheda-3 .dg-cpath", count: 1
    assert_no_selector "#scheda-3 .dg-enter"
    assert_equal "0s", page.evaluate_script("getComputedStyle(document.querySelector('#scheda-3 .dg-cp')).transitionDuration")
  end

  # One test per size and theme: 12 cards each. One test over all 48 shots took 225 s on the runner against a 300 s limit for a test, and a slow
  # runner stopped it in `visit` (SystemTestHang) and held the whole step for an hour.
  [ [ 390, 844 ], [ 1280, 900 ] ].each do |w, h|
    %w[cream dark].each do |theme|
      test "screenshots for the look gate: every card at #{w} px in the #{theme} theme, with no overflow" do
        (1..12).each do |n|
          open_card(n, size: [ w, h ])
          page.execute_script("document.documentElement.dataset.theme = '#{theme}'")
          find("#scheda-9 button", text: "Mostra tutto").click if n == 9 # the example's steps up to its blank
          if [ 1, 3, 5, 11 ].include?(n) # the figures with states: the last one
            count = page.evaluate_script("Number(document.querySelector('#scheda-#{n} .dg').dataset.states)") - 1
            count.times { find("#scheda-#{n} button", text: "Passo avanti").click }
          end
          find("#scheda-2 .dg-chipbtn").click if n == 2
          overflow = page.evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth")
          assert_operator overflow, :<=, 0, "card #{n} at #{w} in #{theme} scrolls sideways"
          assert_no_selector "#scheda-#{n} .dg-failed"
          # in a full-page shot the bars stay where the window is: the top one at the top, the bottom one after the card, not over the figure
          page.execute_script("document.querySelectorAll('.l2-bar').forEach((n) => { n.style.position = 'static' }); window.scrollTo(0, 0)")
          wait_for_lesson_ready
          sleep 0.5 # the moves of a new state (250 ms) are over before the shot
          shot("#{w}-#{theme}-card#{n}")
        end
      end
    end
  end
  # D-415: the four parts the programme names and the figure did not draw.
  test "organelles at 390 px: lysosomes, fibres, the rough reticulum with its ribosomes, the smooth one as tubes; named in the key, read on a tap, lit one at a time" do
    open_card(13, size: [ 390, 844 ])
    within("#scheda-13") do
      assert_selector ".dg-cp-lysosome:not(.dg-cp-grain)", count: 2
      assert_selector ".dg-cp-lysosome.dg-cp-grain", count: 6
      assert_selector ".dg-cp-cytoskeleton.dg-cp-fibre", count: 6
      assert_selector ".dg-cp-er_smooth.dg-cp-tube", count: 3
      assert_selector ".dg-cp-er_smooth.dg-cp-tubecore", count: 3
      assert_selector ".dg-cp-er_rough:not(.dg-cp-dot)", count: 3
      assert_operator all(".dg-cp-er_rough.dg-cp-dot").size, :>=, 5, "the rough reticulum has ribosomes on it"
      # the smooth one has none: no dot of the ribosomes lies on its tubes
      assert_equal 0, page.evaluate_script(<<~JS)
        (() => {
          const tubes = [...document.querySelectorAll("#scheda-13 .dg-cp-tube")].map((t) => t.getBoundingClientRect())
          const left = Math.min(...tubes.map((r) => r.left)), right = Math.max(...tubes.map((r) => r.right)), top = Math.min(...tubes.map((r) => r.top)), bottom = Math.max(...tubes.map((r) => r.bottom))
          return [...document.querySelectorAll("#scheda-13 .dg-cp-ribosomes.dg-cp-dot")].filter((d) => { const r = d.getBoundingClientRect(); return r.left > left && r.right < right && r.top > top && r.bottom < bottom }).length
        })()
      JS
      # on a phone the names are numbers and one key; the four parts are in it with their Italian names
      %w[lisosomi citoscheletro].each { |name| assert_selector ".dg-ckey", text: name }
      assert_selector ".dg-ckey", text: "reticolo endoplasmatico rugoso"
      assert_selector ".dg-ckey", text: "reticolo endoplasmatico liscio"
    end
    assert_operator page.evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth"), :<=, 0
    # a tap on the shape itself reads the part, as the buttons do
    page.execute_script("document.querySelector('#scheda-13 .dg svg').scrollIntoView({ block: 'start' }); window.scrollBy(0, -110)") # under the page's top bar
    # where along its shape to tap: the fibres lie under the organelles, so the last fibre is tapped near the membrane, clear of them
    {
      "lysosome" => [ "circle.dg-cp-lysosome:not(.dg-cp-grain)", 0.5 ], "cytoskeleton" => [ "path.dg-cp-fibre", 0.93 ], "er_smooth" => [ "path.dg-cp-tube", 0.5 ],
      "er_rough" => [ "path.dg-cp-er_rough:not(.dg-cp-dot)", 0.5 ]
    }.each do |part, (selector, along)|
      point = page.evaluate_script(<<~JS)
        (() => {
          const el = [...document.querySelectorAll("#scheda-13 #{selector}")].at(-1) // the last one: the first lysosome lies under its own number
          const len = el.getTotalLength ? el.getTotalLength() : 0
          const p = len ? el.getPointAtLength(len * #{along}) : new DOMPoint(Number(el.getAttribute("cx")), Number(el.getAttribute("cy")))
          const m = el.getScreenCTM()
          return [m.a * p.x + m.c * p.y + m.e, m.b * p.x + m.d * p.y + m.f]
        })()
      JS
      tap_at(*point)
      name = { "lysosome" => "Lisosomi: Digeriscono", "cytoskeleton" => "Citoscheletro: Una rete di fibre", "er_smooth" => "Reticolo endoplasmatico liscio: Una rete di tubi senza ribosomi", "er_rough" => "Reticolo endoplasmatico rugoso: Una rete di membrane con i ribosomi" }[part]
      assert_selector "#scheda-13 .dg-question", text: name, wait: 3
    end
    # the states light one part each, with a halo, and dim the others
    { 1 => "lysosome", 2 => "cytoskeleton", 3 => "er_rough", 4 => "er_smooth" }.each do |state, part|
      click_button "Passo avanti"
      assert_selector "#scheda-13 .dg-op", text: [ "", "I lisosomi", "Il citoscheletro", "Il reticolo rugoso", "Il reticolo liscio" ][state]
      assert_selector "#scheda-13 .dg-cp-#{part}.is-lit", minimum: 1
      assert_selector "#scheda-13 .dg-cp-halo", minimum: 1
      assert_selector "#scheda-13 .dg-cp-mitochondria.is-dim", minimum: 1
    end
    assert_selector "#scheda-13 .dg-cp-er_smooth.dg-cp-tube.is-lit", count: 3
    assert_selector "#scheda-13 .dg-cpath", count: 1
    shot "organelles-390"
  end

  test "organelles: a plant cell has the split reticulum and the fibres but no lysosomes; the smooth reticulum's note reads on a tap" do
    open_card(14, size: [ 390, 844 ])
    within("#scheda-14") do
      assert_no_selector ".dg-cp-lysosome"
      assert_selector ".dg-cp-cytoskeleton.dg-cp-fibre", count: 6
      assert_selector ".dg-cp-er_smooth.dg-cp-tube", count: 3
      assert_selector ".dg-cp-er_rough.dg-cp-dot", minimum: 4
    end
    find("#scheda-14 .dg-hit[aria-label^='Reticolo endoplasmatico liscio']").click
    assert_selector "#scheda-14 .dg-question", text: "Reticolo endoplasmatico liscio: Qui non ci sono ribosomi: i lipidi nascono nei tubi."
    find("#scheda-14 .dg-hit[aria-label^='Citoscheletro']").click
    assert_selector "#scheda-14 .dg-question", text: "Citoscheletro: Una rete di fibre"
    assert_operator page.evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth"), :<=, 0
  end

  test "organelles: select over the rough and the smooth reticulum, the lysosomes and the fibres; no part named, the answer graded" do
    open_card(15, size: [ 390, 844 ])
    assert_selector "#scheda-15 .dg-target", count: 8
    html = find("#scheda-15 .dg")["outerHTML"]
    PART_NAMES.each { |p| assert_no_match(/dg-cp-#{p}\b|:#{p}\b/, html, "the select figure names #{p}") }
    assert_no_match(/lisosom|citoschel|reticolo|rugoso|liscio/i, html)
    find("#scheda-15 .dg-target[data-target='t5']").click # the rough one
    click_button "Controlla"
    assert_selector "#scheda-15 .verdict-wrong", wait: 5
    assert_text "Quello è il reticolo rugoso"
    find("#scheda-15 .dg-target[data-target='t6']").click
    click_button "Controlla"
    assert_selector "#scheda-15 .verdict-right", wait: 5
    shot "organelles-select-390"
  end

  # The look gate of D-415 (cards 13 to 15): both sizes, both themes, no overflow; one test each, as the twelve cards above.
  [ [ 390, 844 ], [ 1280, 900 ] ].each do |w, h|
    %w[cream dark].each do |theme|
      test "screenshots for the look gate: the organelle cards at #{w} px in the #{theme} theme, with no overflow" do
        (13..15).each do |n|
          open_card(n, size: [ w, h ])
          page.execute_script("document.documentElement.dataset.theme = '#{theme}'")
          if n == 13
            page.evaluate_script("Number(document.querySelector('#scheda-13 .dg').dataset.states)").pred.times { find("#scheda-13 button", text: "Passo avanti").click }
          end
          assert_operator page.evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth"), :<=, 0, "card #{n} at #{w} in #{theme} scrolls sideways"
          assert_no_selector "#scheda-#{n} .dg-failed"
          page.execute_script("document.querySelectorAll('.l2-bar').forEach((n) => { n.style.position = 'static' }); window.scrollTo(0, 0)")
          wait_for_lesson_ready
          sleep 0.5
          shot("#{w}-#{theme}-card#{n}")
        end
      end
    end
  end
end
