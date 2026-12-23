require "application_system_test_case"
require_relative "../support/lesson2_page_world"
require_relative "../support/student_session"

# Round 12c (D-415), in the student's page at 390 and 1280 px, from the gallery test/fixtures/lesson2/gallery/round12c.md:
# - a card of one sentence and one `schema table` draws the sentence first (the picture-first rule moved the table above its introductory sentence),
#   a card of one picture and one sentence still draws the picture first;
# - a legal `source` whose marked spans are longer than a line wraps them inside the card (a `.role` is `white-space: nowrap`).
# BANCO_SHOT_DIR keeps screenshots.
class Round12cSystemTest < ApplicationSystemTestCase
  include Lesson2PageWorld
  include StudentSession

  TRIAL_HEADERS = { "Remote-User" => "trial-x", "Remote-Groups" => "banco-student" }.freeze
  SHOT_DIR = ENV.fetch("BANCO_SHOT_DIR", File.join(Dir.tmpdir, "banco-shots"))

  setup do
    @saved_users = ENV["BANCO_STUDENT_USERS"]
    ENV["BANCO_STUDENT_USERS"] = "trial-x=prova-1"
    FileUtils.mkdir_p(SHOT_DIR)
  end

  teardown do
    begin
      page.current_window.resize_to(1280, 900)
    rescue StandardError
      nil
    end
    sign_out_env
    @saved_users ? ENV["BANCO_STUDENT_USERS"] = @saved_users : ENV.delete("BANCO_STUDENT_USERS")
  end

  def lesson_body
    findings = Validation::Findings.new
    body = Lessons::Parser2.call(Rails.root.join("test/fixtures/lesson2/gallery/round12c.md").read, findings).body
    assert_empty findings.errors.map(&:to_h)
    body.merge("key" => TOPIC)
  end

  def open_lesson(size)
    build_lesson2_world(name: nil, approve: false, release: false)
    sign_in_as :student
    page.driver.current_page.headers.set(TRIAL_HEADERS)
    page.current_window.resize_to(*size)
    visit "about:blank"
    visit "/topics/#{TOPIC}/lesson?n=#{SecureRandom.hex(3)}"
    wait_for_lesson_ready(wait: 20)
    assert_selector ".l2-cover, .l2-card", wait: 10
  end

  def go(n)
    page.execute_script("window.lessonApi.goTo(#{n}, { focus: true })")
    assert_selector "#scheda-#{n}", visible: :visible
    sleep 0.4 # the figures of the card are drawn
  end

  def shot(name) = page.driver.save_screenshot(File.join(SHOT_DIR, "round12c-#{name}.png"), full: true)

  # [top of the sentence, top of the figure] on the page
  def tops(card, text, figure)
    page.evaluate_script("[document.querySelector('#scheda-#{card} #{text}'), document.querySelector('#scheda-#{card} #{figure}')].map((n) => n.getBoundingClientRect().top)")
  end

  [ [ 390, 844 ], [ 1280, 900 ] ].each do |w, h|
    test "at #{w} px a table written after its sentence is drawn after it, and a picture written after its sentence still comes first" do
      open_lesson([ w, h ])
      go 1
      assert_selector "#scheda-1 .card-body > .block-text + .block-diagram table.dg-table"
      assert_no_selector "#scheda-1 .card-body.is-split"
      text, table = tops(1, ".block-text", ".block-diagram .dg-table")
      assert_operator text, :<, table, "the sentence is above the table (#{text}, #{table})"
      assert_equal "0", page.evaluate_script("getComputedStyle(document.querySelector('#scheda-1 .block-diagram')).order")
      shot "table-#{w}"

      go 2
      assert_selector "#scheda-2 .card-body.is-split"
      text, figure = tops(2, ".block-text", ".block-diagram .dg-svg")
      assert_operator figure, :<, text, "a picture is drawn before its sentence (#{figure}, #{text})"
      shot "picture-#{w}"
    end
  end

  test "at 390 px the marked spans of a legal source wrap inside the card, in both views, and the page does not scroll sideways" do
    open_lesson([ 390, 844 ])
    go 3
    click_button "Testo della legge"
    assert_selector "#scheda-3 .source-original .source-mark", count: 2, visible: :visible
    report = page.evaluate_script(<<~JS)
      (() => {
        const card = document.querySelector("#scheda-3 .source").getBoundingClientRect()
        const marks = [...document.querySelectorAll("#scheda-3 .source-mark")]
        return {
          white: marks.map((m) => getComputedStyle(m).whiteSpace),
          lines: marks.map((m) => new Set([...m.getClientRects()].map((r) => Math.round(r.top))).size),
          outside: marks.flatMap((m) => [...m.getClientRects()]).filter((r) => r.right > card.right + 0.5 || r.left < card.left - 0.5).length,
          scroll: document.documentElement.scrollWidth - document.documentElement.clientWidth,
          box: document.querySelector("#scheda-3 .source").scrollWidth - document.querySelector("#scheda-3 .source").clientWidth
        }
      })()
    JS
    assert_equal %w[normal normal], report["white"], report.inspect
    assert(report["lines"].all? { |n| n >= 2 }, "each long mark takes more than one line (#{report.inspect})")
    assert_equal 0, report["outside"], report.inspect
    assert_operator report["scroll"], :<=, 0, report.inspect
    assert_operator report["box"], :<=, 0, report.inspect
    shot "source-390"
  end
end
