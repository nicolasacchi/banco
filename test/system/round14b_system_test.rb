require "application_system_test_case"
require_relative "../support/lesson2_page_world"
require_relative "../support/student_session"

# Round 14b (D-419), in the student's page at 390 and 1280 px, from the gallery test/fixtures/lesson2/gallery/round14b.md: the value written inside a
# coloured part of a bar_model is readable on the part's own fill (4.5:1, computed from the colours the browser draws) in the cream, light and dark
# themes. BANCO_SHOT_DIR keeps screenshots.
class Round14bSystemTest < ApplicationSystemTestCase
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
    body = Lessons::Parser2.call(Rails.root.join("test/fixtures/lesson2/gallery/round14b.md").read, findings).body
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
    sleep 0.4 # the figure of the card is drawn
  end

  def shot(name) = page.driver.save_screenshot(File.join(SHOT_DIR, "round14b-#{name}.png"), full: true)

  # For every value label inside a part: [text, class of the part, WCAG contrast of the label's colour on the part's fill].
  CONTRAST_JS = <<~JS.freeze
    (() => {
      const channel = (v) => { v /= 255; return v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4 }
      const lum = (css) => { const [r, g, b] = css.match(/[\\d.]+/g).map(Number); return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b) }
      const ratio = (a, b) => { const [hi, lo] = [lum(a), lum(b)].sort((x, y) => y - x); return (hi + 0.05) / (lo + 0.05) }
      const stage = document.querySelector("#scheda-1 .dg-stage")
      const parts = [...stage.querySelectorAll("svg rect.dgq-part")]
      return [...stage.querySelectorAll(".dg-label.dgq-value")].map((label) => {
        const box = label.getBoundingClientRect()
        const cx = box.left + box.width / 2
        const cy = box.top + box.height / 2
        const part = parts.find((p) => { const r = p.getBoundingClientRect(); return cx >= r.left && cx <= r.right && cy >= r.top && cy <= r.bottom })
        return [label.textContent, part.getAttribute("class"), ratio(getComputedStyle(label).color, getComputedStyle(part).fill)]
      })
    })()
  JS

  [ [ 390, 844 ], [ 1280, 900 ] ].each do |w, h|
    %w[cream light dark].each do |theme|
      test "at #{w} px in the #{theme} theme the value inside a coloured part of a bar is readable on that part (4.5:1)" do
        open_lesson([ w, h ])
        go 1
        page.execute_script("document.documentElement.setAttribute('data-theme', '#{theme}')")
        sleep 0.2
        rows = page.evaluate_script(CONTRAST_JS)
        coloured = rows.select { |_, cls, _| cls.match?(/\bmk-/) }
        assert_equal %w[30 50 10], coloured.map(&:first), rows.inspect
        assert_equal 4, page.all("#scheda-1 svg rect.dgq-part", visible: :all).size
        coloured.each { |text, cls, ratio| assert_operator ratio, :>=, 4.5, "«#{text}» on #{cls} in #{theme} at #{w} px: #{ratio.round(2)}:1" }
        shot "bar-#{w}-#{theme}"
      end
    end
  end
end
