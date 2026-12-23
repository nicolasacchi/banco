require "application_system_test_case"
require_relative "../support/lesson_events_world"
require_relative "../support/student_session"

# floor_plan on the student's page in Chrome (D-420, the look gate): every card of the gallery test/fixtures/lesson2/gallery/floor-plan.md (a bilingual english lesson)
# drawn by the real renderer at 390 px and on a desktop: no label over another or outside its figure, nothing wider than the window, the names in the drawing when they
# fit and keys with a list when they do not, the lit pieces of a step, the select checks answered end to end through the real endpoints (the figure names only what it is
# given). Screenshots in BANCO_SHOT_DIR: every card at 390 px in the cream and the dark theme (first and last step) and at 1280 px (the shots the lead looks at).
class FloorPlanFiguresTest < ApplicationSystemTestCase
  include LessonEventsWorld
  include StudentSession

  TRIAL_HEADERS = { "Remote-User" => "trial-x", "Remote-Groups" => "banco-student" }.freeze
  SHOT_DIR = ENV.fetch("BANCO_SHOT_DIR", File.join(Dir.tmpdir, "banco-shots"))
  CARDS = (1..5).freeze

  def lesson_body
    @gallery_body ||= Lessons::Parser2.call(Rails.root.join("test/fixtures/lesson2/gallery/floor-plan.md").read, Validation::Findings.new).body.merge("key" => TOPIC)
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

  def shot(name) = page.driver.save_screenshot(File.join(SHOT_DIR, "floor-plan-#{name}.png"), full: true)

  def open_card(n)
    visit "about:blank"
    visit "/topics/#{TOPIC}/lesson?n=#{SecureRandom.hex(3)}#scheda-#{n}"
    wait_for_lesson_ready(wait: 20)
    assert_selector "#scheda-#{n} .dg-floor_plan", wait: 10
    assert_selector "#scheda-#{n} .dg-stage svg", wait: 10
    assert_no_selector "#scheda-#{n} .dg-failed"
  end

  # The labels of a figure as the browser lays them out: [text, left, top, right, bottom, font size, stage width, stage height], relative to the stage (not the
  # figure's hidden measuring probe, which wears the classes of the last label it measured).
  def label_boxes(n, figure = 0)
    page.evaluate_script(<<~JS)
      (() => {
        const stage = document.querySelectorAll("#scheda-#{n} .dg-floor_plan .dg-stage")[#{figure}].getBoundingClientRect()
        return [...document.querySelectorAll("#scheda-#{n} .dg-floor_plan")[#{figure}].querySelectorAll(".dg-label:not(.dg-measure)")].map((l) => {
          const r = l.getBoundingClientRect()
          return [l.textContent.trim(), r.left - stage.left, r.top - stage.top, r.right - stage.left, r.bottom - stage.top, parseFloat(getComputedStyle(l).fontSize), stage.width, stage.height]
        })
      })()
    JS
  end

  # No label leaves its figure, none is under 18 px, no two overlap (the render check's rules, here on the page the student sees).
  def assert_labels_clear(n, figure = 0)
    boxes = label_boxes(n, figure)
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
    boxes.map(&:first)
  end

  def assert_no_overflow(where)
    over = page.evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth")
    assert_operator over, :<=, 0, "#{where}: the page is #{over} px wider than the window"
  end

  def figure_labels(n, figure = 0) = label_boxes(n, figure).map(&:first)

  test "the flat: keys with the names listed under the plan at 390 px, the names in the drawing on a desktop; a step lights a piece with a plate and an underlined name" do
    open_card(1)
    assert_selector "#scheda-1 .dg-label", text: "A"
    assert_includes assert_labels_clear(1), "living room", "the names stand in the list under the plan"
    assert_selector "#scheda-1 svg .dg-fp-door", count: 4
    assert_no_selector "#scheda-1 svg .dg-fp-lit-item"
    click_button "Passo avanti"
    assert_selector "#scheda-1 .dg-op", text: "The kitchen has a fridge"
    assert_selector "#scheda-1 svg .dg-fp-lit", count: 1
    assert_selector "#scheda-1 svg .dg-fp-lit-item", count: 1
    click_button "Passo avanti"
    assert_selector "#scheda-1 .dg-op", text: "The bed is in the bedroom"
    assert_selector "#scheda-1 svg .dg-fp-lit-item", count: 1
    assert_selector "#scheda-1 .dg-fp-lit-name", text: "4"
    find("#scheda-1 .dg-desc summary").click
    assert_text "Pianta di 4 stanze."
    assert_text "kitchen, in alto a sinistra, con fridge."
    assert_text "Porte: kitchen e living room"
    assert_no_overflow("card 1")
    page.current_window.resize_to(1280, 900)
    open_card(1)
    names = assert_labels_clear(1)
    assert_includes names, "living room"
    assert_not_includes names, "A", "on a wide page the names stand in the drawing"
    assert_no_overflow("card 1 desktop")
  end

  test "the translation of a plan: its panel lists each name with its Italian" do
    open_card(1)
    find("#scheda-1 .dg-tr", visible: :all)
    assert_selector "#scheda-1 .dg-tr-list li", text: "living room → soggiorno", visible: :all
  end

  test "a select over rooms names only the given ones, offers the others as zones and grades the room between them, end to end" do
    open_card(2)
    assert_equal %w[A A C C bathroom kitchen], assert_labels_clear(2).sort, "the two given rooms have a key in the plan and in the list, with their names there, the others nothing"
    assert_selector "#scheda-2 .dg-target", count: 4
    assert_selector "#scheda-2 svg [data-target]", count: 4
    source = page.evaluate_script("document.querySelector('#scheda-2 .dg-floor_plan').outerHTML").downcase
    %w[hall study living bedroom ingresso studio soggiorno].each { |name| assert_not_includes source, name, "the figure names #{name}" }
    within("#scheda-2") do
      find(".dg-target[data-target='t2']").click # the study
      assert_selector ".dg-target.is-on", count: 1
      click_button "Controlla"
      assert_selector ".verdict-wrong", wait: 5
      assert_selector ".feedback", text: "The study is next to the bathroom only."
      find(".dg-target[data-target='t1']").click # the hall
      click_button "Controlla"
      assert_selector ".verdict-right", wait: 5
    end
    assert_no_overflow("card 2")
  end

  test "a select over objects draws the pictures with no names; the lamp of the bedroom is told from the other lamp by the room that is named" do
    open_card(3)
    assert_selector "#scheda-3 .dg-floor_plan", count: 2
    assert_equal [], figure_labels(3, 0), "no name at all in the first figure"
    assert_equal [ "bedroom" ], figure_labels(3, 1), "only the given room in the second"
    within("#scheda-3") do
      all(".check")[0].find(".dg-target[data-target='t1']").click # the first object in reading order: the sofa (north of the living room)
      all(".check")[0].click_button "Controlla"
      assert_selector ".verdict-right", wait: 5
      second = all(".check")[1]
      second.find(".dg-target[data-target='t4']").click # the lamp at the foot of the bedroom
      second.click_button "Controlla"
      assert_selector ".verdict-right", count: 2, wait: 5
    end
  end

  test "the house on a grid of four by four: keys at 390 px with all the names listed once, names in the drawing on a desktop; the classroom keeps its blocks and its two pairs" do
    open_card(4)
    names = assert_labels_clear(4)
    assert_equal 1, names.count("entrance hall")
    assert_includes names, "A"
    assert_selector "#scheda-4 svg .dg-fp-door", count: 8
    open_card(5)
    assert_labels_clear(5)
    assert_selector "#scheda-5 svg .dg-fp-block", count: 2 # the board and the desk are plain blocks
    assert_selector "#scheda-5 svg .dg-fp-lit-item", count: 1
    page.current_window.resize_to(1280, 900)
    open_card(4)
    assert_includes assert_labels_clear(4), "entrance hall"
    assert_no_overflow("card 4 desktop")
  end

  test "every card at 390 px: the figures are drawn, their labels are clear of each other and inside them, and the page is no wider than the window" do
    CARDS.each do |n|
      open_card(n)
      all("#scheda-#{n} .dg-floor_plan").size.times { |i| assert_labels_clear(n, i) }
      count = page.evaluate_script("Number(document.querySelector('#scheda-#{n} .dg').dataset.states)")
      (1..count).each do |step|
        all("#scheda-#{n} .dg-floor_plan").size.times { |i| assert_labels_clear(n, i) }
        click_button "Passo avanti" if step < count
        sleep 0.3 if step < count
      end
      assert_no_overflow("card #{n}")
    end
  end

  [ [ "390", 390, 844 ], [ "1280", 1280, 900 ] ].each do |label, width, height|
    %w[cream dark].each do |theme|
      test "screenshots for the look gate: every card at #{label} px in the #{theme} theme" do
        page.current_window.resize_to(width, height)
        CARDS.each do |n|
          open_card(n)
          page.execute_script("document.documentElement.dataset.theme = '#{theme}'")
          count = page.evaluate_script("Number(document.querySelector('#scheda-#{n} .dg').dataset.states)")
          (count - 1).times { click_button "Passo avanti" } # the last step of a figure with states
          page.execute_script("document.querySelectorAll('.l2-bar').forEach((b) => { b.style.position = 'static' }); window.scrollTo(0, 0)")
          wait_for_lesson_ready
          sleep 0.5 # the moves of a new step (250 ms) are over before the shot
          assert_no_overflow("card #{n} in #{theme}")
          shot("#{label}-#{theme}-card#{n}")
          next unless count > 1

          # the first step too: what the student sees before he presses «Passo avanti»
          open_card(n)
          page.execute_script("document.documentElement.dataset.theme = '#{theme}'")
          page.execute_script("document.querySelectorAll('.l2-bar').forEach((b) => { b.style.position = 'static' }); window.scrollTo(0, 0)")
          sleep 0.3
          shot("#{label}-#{theme}-card#{n}-first")
        end
      end
    end
  end
end
