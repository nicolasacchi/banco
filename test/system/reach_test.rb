require "application_system_test_case"
require_relative "../support/games_world"
require_relative "../support/exam_world"
require_relative "../support/student_session"

# D-440 in Chrome: from Oggi a paper is three clicks away at most and a game two, on a phone and on a desktop, by finger and by keyboard; the new pages fit a phone at
# the largest text, in English too.
class ReachSystemTest < ApplicationSystemTestCase
  include GamesWorld
  include ExamWorld
  include StudentSession

  PAPER = "Prova 1: equazioni e numeri".freeze
  SIZES = { "a phone" => [ 390, 844 ], "a desktop" => [ 1280, 900 ] }.freeze

  setup do
    @saved_users = ENV.delete("BANCO_STUDENT_USERS")
    with_pages_store!
    @lesson2_name = "equations"
    @pinned = [ lamps_page! ]
    build_exam_world(subjects: %w[math english italian])
    sign_in_as :student
  end

  teardown do
    page.current_window.resize_to(1280, 900)
    sign_out_env
    drop_pages_store!
    ENV["BANCO_STUDENT_USERS"] = @saved_users if @saved_users
  end

  def tap(selector, **options)
    target = find(selector, **options)
    box = target.evaluate_script("(() => { const own = this.getBoundingClientRect(), all = getComputedStyle(this, '::after').position === 'absolute' ? this.closest('li, section').getBoundingClientRect() : own; return [all.width, all.height] })()")
    assert_operator box.min, :>=, 44, "#{selector} is big enough for a finger"
    target.click
    @taps += 1
  end

  def fits(where)
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, page.evaluate_script("window.innerWidth"), "#{where}: the page scrolls sideways"
  end

  SIZES.each do |name, size|
    test "from Oggi with clicks alone, on #{name}: a paper in three, a game in two, by each way" do
      page.current_window.resize_to(*size)
      ways = {
        "«Puoi anche»" => -> { tap("#today-exams a.row-stretch"); tap("#exams-math > summary"); tap("#exams-math .exam-link", text: PAPER) },
        "the menu, to all the papers" => -> { tap("#student-menu-open"); wait_until_still("#student-menu-dialog"); tap("#menu-exams"); assert_selector "h1", text: "Prove d'esame" }
      }
      ways.each do |way, walk|
        visit "/today"
        @taps = 0
        walk.call
        assert_operator @taps, :<=, 3, way
      end
      visit "/today"
      @taps = 0
      ways.values.first.call
      assert_selector "#exam-begin"
      assert_equal 3, @taps
      visit "/today"
      @taps = 0
      tap("#today-games a.row-stretch")
      tap(".game-link", text: "Le lampade")
      assert_selector "#game-page"
      assert_equal 2, @taps
    end

    test "from a subject's page and a topic's page, on #{name}: the papers come on the screen, the game starts" do
      page.current_window.resize_to(*size)
      visit "/subjects/math"
      find("#to-exams").click
      assert_selector "#exams-title"
      top, bottom = page.evaluate_script("(() => { const bar = document.querySelector('.topbar').getBoundingClientRect(), title = document.querySelector('#exams-title').getBoundingClientRect(); return [title.top - bar.bottom, innerHeight - title.bottom] })()")
      assert_operator top, :>=, 0, "the title is under the bar"
      assert_operator bottom, :>, 0
      find("#exams-all").click
      assert_selector "details#exams-math[open] .exam-link", text: PAPER
      visit "/topics/#{TOPIC}"
      find(".topic-game a").click
      assert_selector "#game-page"
    end
  end

  test "with the keyboard alone: Oggi, the papers, the row of a subject, a paper; and the paper left open is one step from Oggi" do
    visit "/today"
    key_to("#today-exams a.row-stretch")
    assert_equal "Prove d'esame", find("h1").text
    key_to("#exams-math > summary")
    assert_selector "details#exams-math[open]"
    key_to("#exams-math .exam-link")
    key_to("#exam-begin")
    assert_selector "#exam-page[data-state=started]"
    visit "/today"
    key_to("#today-exam-continue")
    assert_selector "#exam-page[data-state=started]"
  end

  # Tab until the thing has the focus and shows it, then Enter.
  def key_to(selector)
    assert_selector selector
    80.times do
      type_keys(:tab)
      return type_keys(:enter) if page.evaluate_script("document.activeElement.matches(#{selector.to_json})")
    end
    flunk "the keyboard does not reach #{selector}"
  end

  test "the new pages fit a phone at every text size, in English too" do
    Diagnosis::Preferences.record(@official, language: "en")
    Exams::Progress.new(@official).start!(Exams::Catalog.find(@official, "math.prova-1"))
    page.current_window.resize_to(390, 844)
    %w[/today /exams?subject=math /subjects/math /search?q=exam+equazioni].push("/topics/#{TOPIC}").each do |path|
      visit path
      assert_selector "main"
      Diagnosis::Preferences::SIZES.each do |size|
        page.execute_script("document.documentElement.dataset.size = '#{size}'")
        fits "#{path} at #{size}"
      end
    end
  end
end
