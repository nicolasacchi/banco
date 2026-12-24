require "test_helper"
require_relative "../support/validation_servers"
require_relative "../support/chrome_helper"
require_relative "../support/lesson_render_world"
require_relative "../support/lesson2_fixtures"
require_relative "../support/page_world"
require_relative "../support/contrast_audit"

# What a reviewer sees in the control pictures of a lesson (D-435), in the server's Chrome: the band «Prova un numero al posto di x» over the cases is read
# in the three themes, a figure's drawing stays under its labels and its tap targets while the stage is wider than the last layout (the pictures are taken
# in that moment), and the poster of a free page is there.
class LessonRenderDrawingTest < ActiveSupport::TestCase
  include ChromeHelper
  include LessonRenderWorld
  include PageWorld
  include ContrastAudit

  # A 1 x 1 lossless WebP: a real picture, so that Chrome can decode it.
  WEBP = Base64.decode64("UklGRhoAAABXRUJQVlA4TA0AAAAvAAAAEAcQERGIiP4HAA==").freeze

  setup do
    require_chrome!
    @dir = Dir.mktmpdir("lesson-drawing")
    %w[BANCO_LESSON_SHOTS_DIR BANCO_PAGES_DIR BANCO_PAGE_SHOTS_DIR].each { |name| ENV[name] = File.join(@dir, name.downcase) }
  end

  teardown do
    %w[BANCO_LESSON_SHOTS_DIR BANCO_PAGES_DIR BANCO_PAGE_SHOTS_DIR].each { |name| ENV.delete(name) }
    FileUtils.rm_rf(@dir) if @dir
  end

  # The render host of the revision at one viewport.
  def with_host(revision, width: 390, height: 844)
    token = Validation::Harness.issue("lrev", revision.id)
    Validation::ChromeRunner.session do |session|
      session.context do |ctx|
        page = ctx.create_page
        page.command("Emulation.setDeviceMetricsOverride", width: width, height: height, deviceScaleFactor: 1, mobile: false)
        open_lesson_host(page, Validation::Harness.lesson_page_url(token))
        answer = page.evaluate("await window.bancoLessonRender.ready", timeout: 30)
        assert answer["ok"], answer.inspect
        yield page
      end
    end
  end

  def inspect_card(page, n) = page.evaluate("await window.bancoLessonRender.inspect(#{n}, null)", timeout: 30)

  def balance_case(title, left, right, extra = {})
    { "title_it" => title, "condition_it" => "$a \\neq 0$", "text_it" => "Prova un numero.",
      "diagram" => { "type" => "balance", "alt_it" => "Una bilancia con le scatole a sinistra e i pesi a destra.", "left" => left, "right" => right }.merge(extra) }
  end

  test "the number tried in the cases is read in every theme" do
    cases = { "type" => "cases", "cases" => [ balance_case("Una soluzione", { "x" => 3 }, { "units" => 6 }, "x_value" => "2", "try" => { "from" => 0, "to" => 4 }),
                                              balance_case("Nessuna", { "x" => 1 }, { "x" => 1, "units" => 4 }) ] }
    revision = store_lesson2!(with_card(served("equations"), [ cases ]))
    n = revision.body["cards"].map { |c| c["n"] }.max
    low = {}
    with_host(revision, width: 1280, height: 800) do |page|
      inspect_card(page, n)
      assert_equal "x = 0", page.evaluate("document.querySelector('#scheda-#{n} .cases-try .dg-tryvalue').textContent")
      page.evaluate("document.querySelector('#scheda-#{n} .cases-try .dg-round:last-child').click()") # so that neither button is disabled
      %w[cream light dark].each do |theme|
        page.evaluate("document.documentElement.dataset.theme = '#{theme}'; 1")
        page.evaluate("await new Promise((done) => setTimeout(done, 400))", timeout: 5) # the colours of the buttons change in a transition
        low[theme] = low_contrast(page, "#scheda-#{n}")
      end
    end
    assert_equal({ "cream" => [], "light" => [], "dark" => [] }, low)
  end

  # The first good vector of a type whose labels lie over the drawing.
  def figure(type)
    vectors = JSON.parse(Rails.root.join("test/fixtures/diagrams/types/#{type}.json").read)["vectors"]
    { "type" => "diagram", "diagram" => vectors.find { |v| v.values_at("schema", "semantic", "layout") == %w[valid ok ok] }.fetch("data") }
  end

  test "a drawing stays under its labels and its targets while the stage is wider than the last layout" do
    formula = { "type" => "formula", "alt_it" => "Due molecole di acqua con i loro atomi e i simboli dentro.", "formulas" => [ "2 H2O" ], "show" => [ "count", "molecules" ] }
    cell = { "type" => "check", "component" => "select", "prompt_it" => "Tocca il bordo sottile.", "targets" => "parts", "pick" => "one",
             "diagram" => { "type" => "cell", "alt_it" => "Una cellula senza scritte con le sue parti.", "cells" => [ { "kind" => "plant", "parts" => %w[wall membrane cytoplasm nucleus ribosomes vacuole] } ] } }
    others = %w[strand periodic_table register column_calc].map { |type| figure(type) }
    revision = store_lesson2!(with_card(served("equations"), [ { "type" => "diagram", "diagram" => formula }, cell, *others ]))
    n = revision.body["cards"].map { |c| c["n"] }.max
    found = with_host(revision) do |page|
      inspect_card(page, n)
      # wider by a scrollbar, and measured at once: the redraw comes 60 ms later
      page.evaluate(<<~JS)
        (() => {
          const card = document.querySelector("#scheda-#{n}")
          const middle = (node) => { const r = node.getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2] }
          const far = ([a, b], [c, d]) => Math.hypot(a - c, b - d)
          for (const figure of card.querySelectorAll(".dg")) figure.style.cssText = `width: ${figure.getBoundingClientRect().width + 15}px; max-width: none`
          const atoms = [...card.querySelectorAll(".dg-formula .dg-atom")].map(middle)
          const letters = [...card.querySelectorAll(".dg-formula .dg-atomtext")].map(middle)
          const zones = [...card.querySelectorAll(".dg-cell svg [data-target]")]
          return {
            letters: letters.map((p) => Math.min(...atoms.map((a) => far(a, p)))),
            buttons: zones.map((z) => far(middle(z), middle(card.querySelector(`.dg-target[data-target='${z.dataset.target}']`)))),
            corners: Object.fromEntries([...card.querySelectorAll(".dg")].map((f) => [f.dataset.type, f.querySelector(".dg-svg").getBoundingClientRect().x - f.querySelector(".dg-labels").getBoundingClientRect().x]))
          }
        })()
      JS
    end
    assert_equal 6, found["letters"].size
    assert_operator found["letters"].max, :<, 2, "a letter is not in the middle of its atom: #{found['letters'].inspect}"
    assert_equal 6, found["buttons"].size
    assert_operator found["buttons"].max, :<, 1.5, "a button is not on its part: #{found['buttons'].inspect}"
    assert_equal %w[cell column_calc formula periodic_table register strand], found["corners"].keys.sort
    assert found["corners"].values.all? { |x| x.abs < 0.5 }, found["corners"].inspect
  end

  test "the poster of a free page is a picture in the render check" do
    page_revision = store_page!
    sha = PageShots.put(WEBP)
    pass_page!(page_revision, shots: [ { "kind" => "ready", "seed_index" => 0, "width" => 1280, "height" => 300, "sha256" => sha, "bytes" => WEBP.bytesize } ])
    body = with_card(served("equations"), [ { "type" => "page", "page" => "math.pages-sample", "revision" => page_revision.id, "caption_it" => "Prova tu." } ])
    revision = store_lesson2!(body)
    n = body["cards"].map { |c| c["n"] }.max
    shown = with_host(revision) do |page|
      inspect_card(page, n)
      page.evaluate("(() => { const img = document.querySelector('#scheda-#{n} img.free-page-poster'); return [new URL(img.src).pathname, img.complete, img.naturalWidth] })()")
    end
    assert_equal [ "/page-posters/#{sha}", true, 1 ], shown
  end
end
