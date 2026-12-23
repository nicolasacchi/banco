require "application_system_test_case"
require_relative "../support/lesson_events_world"
require_relative "../support/student_session"

# geometry and the functions of cartesian on the student's page in Chrome at 390 px (D-414, the look gate): every card of the gallery
# test/fixtures/lesson2/gallery/math.md drawn by the real renderer, with the KaTeX of its labels, no label over another or outside its figure, nothing wider
# than the window, the steps of a proof moving a piece without moving the frame, and the description a screen reader gets. Screenshots in BANCO_SHOT_DIR: every
# card at 390 px in the cream and the dark theme (the shots the lead looks at).
class GeometryFiguresTest < ApplicationSystemTestCase
  include LessonEventsWorld
  include StudentSession

  TRIAL_HEADERS = { "Remote-User" => "trial-x", "Remote-Groups" => "banco-student" }.freeze
  SHOT_DIR = ENV.fetch("BANCO_SHOT_DIR", File.join(Dir.tmpdir, "banco-shots"))
  CARDS = (1..9).freeze

  def lesson_body
    @gallery_body ||= Lessons::Parser2.call(Rails.root.join("test/fixtures/lesson2/gallery/math.md").read, Validation::Findings.new).body.merge("key" => TOPIC)
  end

  setup do
    @saved_users = ENV["BANCO_STUDENT_USERS"]
    ENV["BANCO_STUDENT_USERS"] = "trial-x=prova-1"
    FileUtils.mkdir_p(SHOT_DIR)
    build_student_world(approve: false, release: false)
    sign_in_as :student
    page.driver.current_page.headers.set(TRIAL_HEADERS)
    page.current_window.resize_to(390, 844)
  end

  teardown do
    sign_out_env
    @saved_users ? ENV["BANCO_STUDENT_USERS"] = @saved_users : ENV.delete("BANCO_STUDENT_USERS")
  end

  def shot(name) = page.driver.save_screenshot(File.join(SHOT_DIR, "geometry-#{name}.png"), full: true)

  def open_card(n)
    visit "about:blank"
    visit "/topics/#{TOPIC}/lesson?n=#{SecureRandom.hex(3)}#scheda-#{n}"
    wait_for_lesson_ready(wait: 20)
    assert_selector "#scheda-#{n} .dg", wait: 10
    assert_selector "#scheda-#{n} .dg-stage svg", wait: 10
    assert_no_selector "#scheda-#{n} .dg-failed"
  end

  # The labels of a figure as the browser lays them out: [text, left, top, right, bottom, font size], relative to the stage.
  def label_boxes(n)
    page.evaluate_script(<<~JS)
      (() => {
        const stage = document.querySelector("#scheda-#{n} .dg-stage").getBoundingClientRect()
        return [...document.querySelectorAll("#scheda-#{n} .dg-label")].map((l) => {
          const r = l.getBoundingClientRect()
          return [l.textContent.trim(), r.left - stage.left, r.top - stage.top, r.right - stage.left, r.bottom - stage.top, parseFloat(getComputedStyle(l).fontSize), stage.width, stage.height]
        })
      })()
    JS
  end

  # No label leaves its figure, none is under 18 px, no two overlap (the render check's rules, here on the page the student sees).
  def assert_labels_clear(n)
    boxes = label_boxes(n)
    assert_not_empty boxes, "card #{n} has labels"
    boxes.each do |text, left, top, right, bottom, size, width, height|
      assert_operator left, :>=, -1, "card #{n}: #{text} leaves the figure on the left"
      assert_operator right, :<=, width + 1, "card #{n}: #{text} leaves the figure on the right"
      assert_operator top, :>=, -1, "card #{n}: #{text} leaves the figure at the top"
      assert_operator bottom, :<=, height + 1, "card #{n}: #{text} leaves the figure at the bottom"
      assert_operator size, :>=, 17.9, "card #{n}: #{text} is under 18 px"
    end
    boxes.combination(2).each do |a, b|
      apart = a[3] <= b[1] + 1 || b[3] <= a[1] + 1 || a[4] <= b[2] + 1 || b[4] <= a[2] + 1
      assert apart, "card #{n}: #{a[0]} and #{b[0]} overlap"
    end
  end

  def assert_no_overflow(where)
    over = page.evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth")
    assert_operator over, :<=, 0, "#{where}: the page is #{over} px wider than the window"
  end

  # [left, top, width, height] of an element of the figure, relative to the figure's stage (the page may scroll between two steps)
  def stage_svg_box(n, selector)
    page.evaluate_script(<<~JS)
      (() => {
        const stage = document.querySelector("#scheda-#{n} .dg-stage").getBoundingClientRect()
        const r = document.querySelector(#{"#scheda-#{n} #{selector}".to_json}).getBoundingClientRect()
        return [r.left - stage.left, r.top - stage.top, r.width, r.height].map((v) => Math.round(v * 10) / 10)
      })()
    JS
  end

  test "Pitagora by equivalence: the two steps move the pieces and keep the big square where it is; the formulas are KaTeX; the description is read" do
    open_card(1)
    assert_selector "#scheda-1 .dg-geometry", visible: :all
    assert_selector "#scheda-1 .dg-label .katex", minimum: 1
    assert_selector "#scheda-1 .dg-op", text: "Quattro triangoli e il quadrato sull'ipotenusa"
    assert_labels_clear(1)
    first_outer = stage_svg_box(1, "[data-key='g:outer']")
    first_height = stage_svg_box(1, ".dg-stage")[3]
    assert_selector "#scheda-1 .dg-label", text: "c"
    click_button "Passo avanti"
    assert_selector "#scheda-1 .dg-op", text: "Gli stessi triangoli e i quadrati sui cateti"
    sleep 0.5 # the 250 ms of a moved piece
    assert_equal first_outer, stage_svg_box(1, "[data-key='g:outer']"), "the big square does not move"
    assert_equal first_height, stage_svg_box(1, ".dg-stage")[3], "the figure keeps its height from step to step"
    assert_labels_clear(1)
    assert_selector "#scheda-1 .dg-label .katex", minimum: 2
    find("#scheda-1 .dg-desc summary").click
    assert_text "Il quadrato PQRS."
    assert_text "Il quadrato PTVH, con la scritta «b al quadrato»."
    assert_no_overflow("card 1")
  end

  test "every card at 390 px: the figure is drawn, its labels are clear of each other and inside it, and the page is no wider than the window" do
    CARDS.each do |n|
      open_card(n)
      count = page.evaluate_script("Number(document.querySelector('#scheda-#{n} .dg').dataset.states)")
      (1..count).each do |step|
        assert_labels_clear(n)
        click_button "Passo avanti" if step < count
        sleep 0.3 if step < count
      end
      assert_no_overflow("card #{n}")
    end
  end

  test "a sector draws its fill, its two radii and its arc in their own roles; a height ends in a right angle; parallels carry their arrows" do
    open_card(2)
    assert_selector "#scheda-2 svg path.dg-gfill-tint", count: 1
    assert_selector "#scheda-2 svg .dg-gline.st-left", minimum: 1 # the arc in its role
    assert_selector "#scheda-2 .dg-label", text: "60°"
    open_card(3)
    assert_selector "#scheda-3 svg .dg-gpar", count: 2
    assert_selector "#scheda-3 svg .dg-gangle", count: 2
    open_card(5)
    assert_selector "#scheda-5 svg .dg-gdash", minimum: 2 # the height and the prolongation of the base
    assert_selector "#scheda-5 svg .dg-gangle", count: 1
    open_card(4)
    assert_selector "#scheda-4 svg .dg-gtick", count: 2
  end

  test "Talete lights the small triangle in the second step, thick and tinted, and the description says so" do
    open_card(7)
    assert_no_selector "#scheda-7 svg .dg-glit"
    click_button "Passo avanti"
    assert_selector "#scheda-7 .dg-op", text: "Il triangolo piccolo ADE"
    assert_selector "#scheda-7 svg .dg-glit", count: 1
    assert_selector "#scheda-7 svg .fl-highlight", count: 1
    find("#scheda-7 .dg-desc summary").click
    assert_text "In evidenza: il triangolo rettangolo ADE."
  end

  test "the parabola is one smooth path inside its window, with the points on it and the label of its vertex; the second figure moves the curve" do
    open_card(8)
    assert_selector "#scheda-8 svg path.dg-curve", count: 1
    assert_selector "#scheda-8 svg circle.dg-point", count: 3
    assert_selector "#scheda-8 .dg-label", text: "V"
    inside = page.evaluate_script(<<~JS)
      (() => {
        const plot = document.querySelector("#scheda-8 .dg-plot").getBoundingClientRect()
        const curve = document.querySelector("#scheda-8 path.dg-curve").getBoundingClientRect()
        return curve.left >= plot.left - 1 && curve.right <= plot.right + 1 && curve.top >= plot.top - 1 && curve.bottom <= plot.bottom + 1
      })()
    JS
    assert inside, "the curve stays inside the plot"
    open_card(9)
    assert_selector "#scheda-9 svg path.dg-curve", count: 2
    click_button "Passo avanti"
    assert_selector "#scheda-9 .dg-op", text: "La parabola sale di due"
    assert_selector "#scheda-9 svg path.dg-curve", count: 3
    assert_selector "#scheda-9 svg path.dg-curve.dg-dashed", count: 1
    assert_labels_clear(9)
  end

  %w[cream dark].each do |theme|
    test "screenshots for the look gate: every card at 390 px in the #{theme} theme" do
      CARDS.each do |n|
        open_card(n)
        page.execute_script("document.documentElement.dataset.theme = '#{theme}'")
        count = page.evaluate_script("Number(document.querySelector('#scheda-#{n} .dg').dataset.states)")
        (count - 1).times { click_button "Passo avanti" } # the last step of a figure with states
        page.execute_script("document.querySelectorAll('.l2-bar').forEach((b) => { b.style.position = 'static' }); window.scrollTo(0, 0)")
        wait_for_lesson_ready
        sleep 0.5 # the moves of a new step (250 ms) are over before the shot
        assert_no_overflow("card #{n} in #{theme}")
        shot("390-#{theme}-card#{n}")
        next unless count > 1

        # the first step too: what the student sees before he presses «Passo avanti»
        open_card(n)
        page.execute_script("document.documentElement.dataset.theme = '#{theme}'")
        page.execute_script("document.querySelectorAll('.l2-bar').forEach((b) => { b.style.position = 'static' }); window.scrollTo(0, 0)")
        sleep 0.3
        shot("390-#{theme}-card#{n}-first")
      end
    end
  end
end
