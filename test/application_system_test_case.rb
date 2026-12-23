require "test_helper"
require "capybara/dsl"
require "capybara/minitest"
require "capybara/cuprite"

# Ferrum waits after a click, and after every navigation (go_to, so every `visit`, and back, forward and refresh), for the page to finish loading,
# and on Chrome 154 and 155 (once the CI runner's) that wait never ended although the page had loaded: the first, initial main frame stayed in the state
# :canceled and never reaches :stopped_loading, so Ferrum's "all frames idle" never holds, every click that navigates timed out and each visit waited
# the whole 30 s command timeout before carrying on (then swallowed, as pending_connection_errors is off). That was about 60 to 90 s per test and four
# hours for the system step (it is 9 minutes with the Playwright shell). Capybara's retrying finders do the waiting after a click.
#
# Measured again on Chrome 158.0.8127.88 (the runner's Google Chrome today): the wait does not hang any more there (88 tests of navigation-heavy files take
# 245 s without the three changes below and 240 s with them, both green). They are kept as the guard against the regression coming back with a later Chrome, not
# because 158 needs them; drop them together (this paragraph, NAVIGATION_WAIT, NavigateWithoutAwaiting, VisitWaitsForDocument) once a Chrome that had the
# problem is no longer in use anywhere.
#
# After a click the wait is switched off (Ferrum 0.22 reads one constant, Page::NAVIGATION_WAIT, when a click or a `trigger` is made, so it can be set
# here whenever Ferrum was loaded: 0 means the click is sent and nothing is awaited). A navigation has no such switch (the wait is made even with a watch
# of 0 once the page has started to navigate), so Page#navigate! sends the command and awaits nothing, as GOTO_WAIT = 0 did; the wait that was meant is
# the one below: the document of the main frame is complete (a probe on the runner showed it is, 0.1 s after the call).
Ferrum::Page.send(:remove_const, :NAVIGATION_WAIT)
Ferrum::Page.const_set(:NAVIGATION_WAIT, 0.0)

module NavigateWithoutAwaiting
  private

  def navigate!(_url, _deadline) = yield
end
Ferrum::Page.prepend(NavigateWithoutAwaiting)

module VisitWaitsForDocument
  DOCUMENT_WAIT_SECONDS = 30

  def visit(*args)
    result = begin
      super
    rescue Ferrum::StatusError => e
      # An error status with an empty body (a 403 or a 404 of the app) is reported by Chrome as a failed navigation; the tests read the
      # status (page.status_code) and the page, as they did while the wait above timed out before this check was reached.
      raise unless e.message.include?("ERR_HTTP_RESPONSE_CODE_FAILURE")
    end
    wait_for_document
    result
  end

  private

  def wait_for_document
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + DOCUMENT_WAIT_SECONDS
    loop do
      state = begin
        current_page.evaluate("document.readyState")
      rescue Ferrum::BrowserError
        nil # the new document has no execution context yet (NoExecutionContextError), or the old one was destroyed by the navigation (ExecutionContextDestroyedError)
      end
      return if state == "complete" || Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline

      sleep 0.02
    end
  end
end
Capybara::Cuprite::Driver.prepend(VisitWaitsForDocument)

# Ferrum 0.22 takes the browser's implicit context (the one of a startup window, which no reset can dispose) from any target that lies in a context it did
# not create: of any type, and `browser.page` (the page Cuprite drives) is the first target that context ever sees, whatever its type. Chrome 158's
# Google Chrome (the CI runner's, not Chrome for Testing nor the Playwright shell) has a service worker of its own in the default profile soon after it starts,
# and when it is there by the time Ferrum asks for the targets (a quick start, an unloaded machine) the "implicit context" is found although there is no window
# (we start with --no-startup-window) and its first target, the service worker, becomes the page Cuprite connects to: it has no session, every command is sent
# with `sessionId: null` ("Message may have string 'sessionId' property") and, as that context is never disposed, so is every later test (0.00 s each). Only a page is
# the sign of a startup window: the implicit context is found from the page targets alone (and with --no-startup-window there is none: Ferrum creates a context of
# its own, which the reset between tests disposes).
module ImplicitContextFromPagesOnly
  private

  def find_implicit_context
    created = @client.command("Target.getBrowserContexts", timeout: Ferrum::Client::PROTOCOL_TIMEOUT)["browserContextIds"]
    infos = @client.command("Target.getTargets", timeout: Ferrum::Client::PROTOCOL_TIMEOUT)["targetInfos"]
    implicit_id = (infos.select { |t| t["type"] == "page" }.filter_map { |t| t["browserContextId"] } - created).first
    return unless implicit_id

    context = Ferrum::Context.new(@client, self, implicit_id, implicit: true)
    @contexts[implicit_id] = context
    prepare_downloads(context)
    context
  end
end
Ferrum::Contexts.prepend(ImplicitContextFromPagesOnly)

# System tests drive a real Chrome through Cuprite. BROWSER_PATH points at the
# Playwright headless shell locally and at the runner's Chrome in CI.
#
# Flags are curated: Ferrum's defaults are ignored because they include
# disable-web-security and disable-dev-shm-usage, which hide real problems.
CHROME_FLAGS = {
  "headless" => nil,
  "disable-gpu" => nil,
  "hide-scrollbars" => nil,
  "mute-audio" => nil,
  "no-first-run" => nil,
  "no-default-browser-check" => nil,
  "disable-background-networking" => nil,
  "disable-extensions" => nil,
  "disable-sync" => nil,
  "disable-breakpad" => nil,
  "force-color-profile" => "srgb",
  "password-store" => "basic",
  "use-mock-keychain" => nil,
  "remote-allow-origins" => "*",
  # Ferrum's own default, kept although the defaults are ignored: Chrome starts without a window of its own in its implicit context, so that Ferrum opens the first page in a context
  # it made, which Cuprite's reset between tests disposes (a startup window lives in the implicit context, which no reset disposes: the driver would find it again, unknown to it).
  "no-startup-window" => nil
}.freeze

# The server's Capybara Puma binds WEB_PORT, so the listener tag (local port of
# the accepted socket) sees the web listener, like production.
Capybara.server_port = Banco::Listeners.ports.fetch(:web)
Capybara.server_host = "127.0.0.1"
Capybara.server = :puma, { Silent: true }

# The Cuprite driver of the system tests: the curated flags, a window of 1280 x 900 and the waits the tests rely on (browser_options and options of a driver of its own, such as
# test/system/preferences_test.rb's, are added to them).
module BancoCuprite
  def self.driver(app, browser_options: {}, **options)
    flags = CHROME_FLAGS.merge(browser_options)
    flags["no-sandbox"] = nil if ENV["BANCO_CHROME_NO_SANDBOX"] == "1"
    driver = Capybara::Cuprite::Driver.new(
      app,
      **{
        browser_path: ENV["BROWSER_PATH"],
        ignore_default_browser_options: true,
        browser_options: flags,
        process_timeout: 60,
        timeout: 30,
        # Real Chrome can keep a speculative connection open (favicon, preconnect);
        # tests assert on responses and content, not on network idleness.
        pending_connection_errors: false,
        window_size: [ 1280, 900 ]
      }.merge(options)
    )
    # Cuprite 0.22 adds --disable-web-security to the flags whatever they are (Ferrum had it in its default flags, which are ignored above; Cuprite 0.18 did not add it):
    # the browser starts when the driver is first used, so the flag is taken out of the options it will be given. A page under test meets Chrome's web security as a student's does.
    driver.options[:browser_options].delete(:"disable-web-security")
    driver
  end
end

Capybara.register_driver(:banco_cuprite) { |app| BancoCuprite.driver(app) }

# The host is often heavily loaded: pages that fetch their items need patience.
Capybara.default_max_wait_time = 10

# The system tests share one Capybara server on WEB_PORT, so they never run in parallel processes (they would all
# bind the same port). Rails parallelizes a run of more than 50 tests; the system suite has outgrown that.
ActiveSupport::TestCase.parallelize(workers: :number_of_processors, threshold: Float::INFINITY)

# A system test that has not finished in this long is stopped and reported by name: a stuck Chrome is one failed test with its name, not a
# step that sits for hours (the slowest test takes about 35 s on the runner).
class SystemTestHang < Exception # not a StandardError, so that no rescue in a test or a helper swallows it
end

class ApplicationSystemTestCase < ActiveSupport::TestCase
  include Capybara::DSL
  include Capybara::Minitest::Assertions

  TEST_TIMEOUT_SECONDS = Integer(ENV.fetch("BANCO_SYSTEM_TEST_TIMEOUT", "300"))

  # The lesson page is ready when its controller has drawn the cards (data-ready) and every figure on show has been drawn at the width it has now
  # (draw.js: data-drawn, data-drawn-width; data-settling while a resize waits to be drawn) with the faces it measures in: a figure draws again,
  # and replaces its nodes, when a web font finishes loading (draw.js onFontsLoaded), which is later than the first draw on a cold browser. A late
  # redraw after a resize, a lazy module load or a font can no longer replace a node a test has just found.
  FIGURES_SETTLED = <<~JS.freeze
    (() => document.fonts.status !== "loading" && [...document.querySelectorAll("#lesson-root figure.dg")].filter((f) => f.offsetParent !== null && f.querySelector(".dg-stage")).every((f) => {
      if (f.dataset.error) return true
      const stage = f.querySelector(".dg-stage")
      return f.dataset.drawn && !f.dataset.settling && Math.abs(Number(f.dataset.drawnWidth) - Math.floor(stage.clientWidth)) <= 1
    }))()
  JS

  def wait_for_lesson_ready(wait: 20)
    assert_selector "#lesson-root[data-ready='1']", wait: wait
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + wait
    until page.evaluate_script(FIGURES_SETTLED)
      flunk "the figures of the lesson were not drawn and settled within #{wait} s" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      sleep 0.05
    end
  end

  # The figures of a page that a test draws by itself (outside #lesson-root) draw again when a font loads: wait for the faces before taking their nodes.
  def wait_for_fonts(wait: 10)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + wait
    until page.evaluate_script('document.fonts.status !== "loading"')
      flunk "the fonts were still loading after #{wait} s" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      sleep 0.05
    end
  end

  # On a phone the menu dialog slides up (sheet-in); a click on a link while it moves can land on the backdrop (and close it) or on the item that
  # passes under the pointer. Waits for the end of the element's animations.
  def wait_until_still(selector, wait: 10)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + wait
    until page.evaluate_script("document.querySelector(#{selector.to_json}).getAnimations().length === 0")
      flunk "#{selector} was still animating after #{wait} s" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      sleep 0.05
    end
  end

  def run
    Timeout.timeout(TEST_TIMEOUT_SECONDS, SystemTestHang, "#{self.class}##{name} took more than #{TEST_TIMEOUT_SECONDS} s: the browser or the server did not answer") { super }
  end

  setup do
    skip "BROWSER_PATH is not set (no Chrome to drive)" if ENV["BROWSER_PATH"].to_s.empty?
    skip "BROWSER_PATH #{ENV['BROWSER_PATH']} is not executable" unless File.executable?(ENV["BROWSER_PATH"])
    Capybara.current_driver = :banco_cuprite
    Capybara.app = Rails.application
    # Every test starts with an empty cookie jar. On the CI runner's Chrome the reset between
    # tests did not always empty it: the student-device cookie that one test sets (D-08) then
    # switched off the decision buttons of the tests that came after it.
    page.driver.browser.cookies.clear
    # The browser is shared by every test and many resize it (phone widths): each test starts at the driver's size, so that
    # a narrow window left by another test (and the order the seed picks) never changes the layout under test.
    page.current_window.resize_to(1280, 900)
  end

  teardown do
    page.driver.browser.cookies.clear
    Capybara.reset_sessions!
    Capybara.use_default_driver
  end
end
