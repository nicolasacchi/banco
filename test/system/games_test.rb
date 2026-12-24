require "application_system_test_case"
require_relative "../support/games_world"
require_relative "../support/student_session"
require_relative "../support/chrome_helper"
require_relative "../support/english_audit"

# D-429, «Giochi» in Chrome: from the shelf to a game that starts by itself, two presses are a round, the line with the exercises, back with the browser's
# arrow, and the next time the game finds what it had saved on the device. The game is the small fixture page math.pages-lamps, on the real pages origin.
class GamesSystemTest < ApplicationSystemTestCase
  include GamesWorld
  include StudentSession
  include ChromeHelper
  include EnglishAudit

  KEY = "math.pages-lamps".freeze
  STORE = "localStorage.getItem('banco.page.%s.#{KEY}')".freeze

  setup do
    require_chrome!
    @saved_users = ENV.delete("BANCO_STUDENT_USERS")
    with_pages_store!
    @origin = start_pages_origin!
  end

  teardown do
    begin
      page.current_window.resize_to(1280, 900)
      page.driver.current_page.network.clear_traffic # the tests after must not see the pages origin as a foreign request
    rescue StandardError
      nil
    end
    sign_out_env
    stop_pages_origin!
    drop_pages_store!
    ENV["BANCO_STUDENT_USERS"] = @saved_users if @saved_users
  end

  def wait_until(seconds = 15)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
    until (value = yield)
      flunk "not true within #{seconds} s" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      sleep 0.05
    end
    value
  end

  def assert_running
    assert_selector "#game-page[data-state=running]", wait: 40
    assert_no_selector "#game-wait"
    sleep 0.5 # the page draws its button right after `init`
  end

  # A press in the middle of the frame, as a finger does it: the driver does not have to see inside the sandboxed frame.
  def press!
    x, y = page.evaluate_script("(() => { const r = document.querySelector('iframe.free-page').getBoundingClientRect(); return [r.left + r.width / 2, r.top + r.height / 2] })()")
    page.driver.current_page.mouse.click(x: x, y: y)
  end

  # A click on the line under the frame, once it is drawn. Chrome sends a press where the last drawn picture says: until the line is on the screen, its place
  # still belongs to the frame, and the driver is quick enough to press there (a person presses what he sees). `:hover` goes the same way as a press.
  def click_in_line(selector)
    button = find(selector, wait: 10)
    wait_until do
      button.hover
      page.evaluate_script("document.querySelector('#{selector}').matches(':hover')")
    end
    button.click
  end

  def events(kind) = LessonEvent.where(kind: "page_event").order(:id).map(&:payload).select { |p| p["kind"] == kind }

  def fits = page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")

  test "the whole walk: the shelf, a round, the exercises, back, and the game remembers" do
    build_games_world([ lamps_page!(poster: nil) ])
    sign_in_as :student
    visit "/today"
    find("#today-games a").click
    assert_selector "h1", text: "Giochi"
    find(".game-card", text: "Le lampade").find("a").click
    assert_running
    assert_equal "/games/#{KEY}", page.current_path
    # the frame has the window but for the bar, and no way to scroll the page around it
    assert_operator page.evaluate_script("document.querySelector('iframe.free-page').getBoundingClientRect().height"), :>, 780
    assert_equal 0, page.evaluate_script("document.documentElement.scrollHeight - window.innerHeight")
    iframe = find("iframe.free-page")
    assert_equal [ "allow-scripts", "no-referrer", "Le lampade" ], [ iframe[:sandbox], iframe[:referrerpolicy], iframe[:title] ]
    assert iframe[:src].start_with?("#{@origin}/p/")
    assert_no_selector "#game-next"
    press!
    wait_until { events("interacted").any? }
    assert_equal({ "block" => 2, "from" => "games", "kind" => "interacted", "data" => { "lamps" => 0, "fill" => true } }, events("interacted").last)
    assert_no_selector "#game-next"
    press!
    assert_selector "#game-next", text: "Vuoi provare 3 esercizi su questo argomento?", wait: 10
    wait_until { events("done").any? }
    assert_equal({ "round" => 1, "turns" => 2 }, events("done").last["data"])
    wait_until { page.evaluate_script(STORE % "student") == '{"lamps":2}' }
    assert_equal 1, LessonEvent.where(kind: "page_opened").count
    assert_equal 0, PracticeEvent.count + PracticeServe.count, "nothing in a game counts"

    page.go_back
    assert_selector "#games-shelf", wait: 15
    find(".game-card a").click
    assert_running
    press!
    wait_until { events("interacted").size == 2 }
    assert_equal 2, events("interacted").last["data"]["lamps"], "the lamps are still on"
    press!
    assert_selector "#game-next", wait: 10
    click_in_line("#game-next-close")
    assert_no_selector "#game-next"
    find("#game-back").click
    assert_selector "#games-shelf", wait: 15
    find(".game-card a").click
    assert_running
    2.times { press! }
    click_in_line("#game-practice")
    assert_selector "main.practice", wait: 15
    assert_equal "/topics/#{TOPIC}/practice/#{SKILL}", page.current_path
  end

  test "a game that does not start gives its place to the text and «Riprova», and the line about exercises never comes" do
    stuck = page_files("math.pages-lamps") { |f| f["main.mjs"] = %(import { banco } from "banco"\nawait new Promise(() => {})\n) }
    revision = store_page!(stuck, scan: false)
    pass_page!(revision, kit: "1.1")
    build_games_world([ revision ])
    sign_in_as :student
    visit "/games/#{KEY}"
    assert_selector "#game-wait", text: "Sto caricando il gioco", wait: 10
    assert_selector "#game-page[data-state=failed]", wait: 40
    assert_no_selector "iframe.free-page"
    assert_text "Il gioco non si è avviato."
    assert_text "Le lampade non partono su questo dispositivo."
    assert_link "Torna ai giochi"
    wait_until { LessonEvent.where(kind: "page_failed").exists? }
    assert_equal({ "block" => 2, "from" => "games", "limit" => "ready" }, LessonEvent.find_by(kind: "page_failed").payload)
    click_button "Riprova"
    assert_selector "#game-page[data-state=loading] iframe.free-page"
  end

  test "the teacher's preview plays the same game, keeps its own lamps and writes nothing" do
    build_games_world([ lamps_page!(poster: nil) ])
    sign_in_as :teacher
    visit "/teacher/preview/games/#{KEY}"
    assert_running
    2.times { press! }
    assert_selector "#game-next", wait: 10
    owner = Student.where(kind: "preview").last.key
    wait_until { page.evaluate_script(STORE % owner) == '{"lamps":2}' }
    assert_nil page.evaluate_script(STORE % "student")
    sleep 1
    assert_equal 0, LessonEvent.count
  end

  { "on a desktop" => :desktop!, "on a 390 px phone" => :phone! }.each do |where, size|
    test "English, and the seven sizes, #{where}: the shelf and a game" do
      build_games_world([ lamps_page!(poster: nil), lamps_page!(key: "#{KEY}-due", title: "Le lampade della seconda stanza", poster: nil) ])
      student = Student.find_by!(key: "student")
      Diagnosis::Preferences.record(student, language: "en")
      sign_in_as :student
      audit_setup
      allow_content(lesson_body)
      send(size)
      [ *Diagnosis::Preferences::SIZES - [ "normal" ], "normal" ].each do |text_size|
        Diagnosis::Preferences.record(student, size: text_size)
        visit "/games"
        assert_selector ".game-card", count: 2
        assert fits, "/games scrolls sideways at #{text_size}"
        check_page "The games, #{text_size}"
        visit "/games/#{KEY}"
        assert_running
        assert fits, "a game scrolls sideways at #{text_size}"
        assert_operator page.evaluate_script("document.querySelector('iframe.free-page').getBoundingClientRect().height"), :>, 440, text_size
        @log_problems.reject! { |line| line.include?("Permissions-Policy") } # the frame's header names a feature that not every Chrome knows
      end
      2.times { press! }
      assert_selector "#game-next", text: en("games.next.same"), wait: 10
      check_page "A game, after a round"
      # the end panel of a game is made for a frame of 700 px on a phone (page.validate.fill_viewports): the line must leave it that much
      assert_operator page.evaluate_script("document.querySelector('iframe.free-page').getBoundingClientRect().height"), :>=, 700
      assert_equal 0, page.evaluate_script("document.documentElement.scrollHeight - window.innerHeight")
      assert_no_findings
    ensure
      audit_teardown
    end
  end
end
