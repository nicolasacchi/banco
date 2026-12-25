require "application_system_test_case"
require_relative "../support/decision_world"
require_relative "../support/student_session"
require_relative "../support/exam_world"

# D-436 in Chrome: the teacher finds the paper to approve, reads the sheet with its corrections (formulas, figures, table), prints the two versions, approves with a
# reason, and the paper is approved in the list. Any JavaScript error or CSP violation fails.
class TeacherExamsSystemTest < ApplicationSystemTestCase
  include DecisionWorld
  include StudentSession
  include ExamWorld

  KEY = "math.prova-1".freeze
  # Pictures only when asked: SHOT_DIR=... bin/rails test test/system/teacher_exams_test.rb
  SHOT_DIR = ENV["SHOT_DIR"].presence

  WATCH = <<~JS.freeze
    (() => {
      window.__problems = []; window.__printed = [];
      window.print = () => window.__printed.push(document.documentElement.dataset.examPrint);
      const note = (kind, text) => window.__problems.push(kind + ": " + text);
      const consoleError = console.error.bind(console);
      console.error = (...args) => { note("console.error", args.map(String).join(" ")); consoleError(...args); };
      window.addEventListener("error", (e) => note("error", (e.message || "") + " " + (e.filename || "")));
      window.addEventListener("unhandledrejection", (e) => note("unhandledrejection", String(e.reason && e.reason.stack || e.reason)));
      document.addEventListener("securitypolicyviolation", (e) => note("csp", e.violatedDirective + " " + e.blockedURI));
    })();
  JS

  setup do
    build_exam_world(approve: false)
    @paper = @papers.fetch(KEY)
    second = AgentSession.create!(label: "second", role: "reviewer", agent: "omp", model: "gemini-3-pro")
    review_exam!(@paper, session: second, findings: [ exam_finding("minor", question: "a2", quote: "$2x = 0$", problem_it: "Il testo è un po' secco."), exam_finding("major") ])
    sign_in_as :teacher
    @watch_id = page.driver.current_page.command("Page.addScriptToEvaluateOnNewDocument", source: WATCH)["identifier"]
  end

  teardown do
    page.driver.current_page.command("Emulation.setEmulatedMedia", media: "")
    page.driver.current_page.command("Page.removeScriptToEvaluateOnNewDocument", identifier: @watch_id) if @watch_id
    sign_out_env
  end

  def shot(name) = (page.driver.save_screenshot(File.join(SHOT_DIR, "#{name}.png"), full: true) if SHOT_DIR)

  def pdf(name)
    return unless SHOT_DIR

    data = page.driver.current_page.command("Page.printToPDF", preferCSSPageSize: true, printBackground: false)["data"]
    File.binwrite(File.join(SHOT_DIR, "#{name}.pdf"), Base64.decode64(data))
  end

  def assert_clean(where)
    assert_empty page.evaluate_script("window.__problems"), "#{where}: the browser reported problems"
    assert_operator page.evaluate_script("document.documentElement.scrollWidth - window.innerWidth"), :<=, 1, "#{where}: no sideways scroll"
  end

  # What the paper shows when the button prints it.
  def printed(button, mode)
    click_button button
    assert_equal mode, page.evaluate_script("window.__printed.at(-1)")
    page.driver.current_page.command("Emulation.setEmulatedMedia", media: "print")
    text = page.evaluate_script("document.body.innerText")
    ticks = page.evaluate_script("[...document.querySelectorAll('.exam-box .ic')].filter((node) => node.checkVisibility()).length")
    lines = page.evaluate_script("[...document.querySelectorAll('.exam-lines i')].filter((node) => node.checkVisibility()).length")
    pdf("stampa-#{mode}")
    page.driver.current_page.command("Emulation.setEmulatedMedia", media: "")
    page.execute_script("window.dispatchEvent(new Event('afterprint'))")
    assert_nil page.evaluate_script("document.documentElement.dataset.examPrint ?? null"), "the choice goes when the dialog closes"
    [ text, ticks, lines ]
  end

  test "find the paper, read it with its corrections, print both versions, approve it with a reason" do
    visit "/teacher"
    find("#menu-exams").click
    assert_selector "[data-exam='#{KEY}'][data-state=ready]"
    shot("elenco-1280")
    assert_clean "the list"
    within("[data-exam='#{KEY}']") { click_link "Leggi e approva" }

    assert_selector ".exam-sheet[data-ready='1']", wait: 20
    assert_selector ".exam-solution .math .katex", minimum: 3
    assert_selector ".exam-solution figure.dg svg"
    assert_selector ".exam-sheet table", text: "Quaderno"
    assert_selector "#exam-notes", text: EXAM_NOTES
    assert_selector "#exam-findings .finding-quote .katex"
    shot("prova-1280")
    click_link "Parte B, domanda 1"
    assert_operator page.evaluate_script("document.getElementById('exam-b1').getBoundingClientRect().top"), :<, 200

    sheet, ticks, lines = printed("Stampa il foglio", "sheet")
    assert_includes sheet, "Domande brevi"
    [ "Verifica scritta.", "Risposta giusta", EXAM_NOTES, "Approvazione", "Cruscotto", "Rilievi" ].each { |text| assert_not_includes sheet, text }
    assert_equal 0, ticks
    assert_operator lines, :>, 20
    correction, ticks, lines = printed("Stampa la correzione", "correction")
    [ "Domande brevi", "Verifica scritta.", EXAM_NOTES ].each { |text| assert_includes correction, text }
    [ "Approvazione", "Cruscotto", "Rilievi" ].each { |text| assert_not_includes correction, text }
    assert_equal [ 2, 0 ], [ ticks, lines ]

    check "exam-confirm-seen"
    fill_in "exam-reason", with: "Il testo è chiaro così."
    click_button "Approva questa prova"
    assert_selector ".flash", text: "Prova approvata"
    assert_selector "#exam-approve[data-approved=true]", text: "Hai approvato questa revisione."
    assert_equal @paper, Exams::Approvals.current(@paper.exam)
    assert_clean "the paper"

    visit "/teacher/subjects/math/course"
    assert_selector "#course-exams [data-exam='#{KEY}'][data-state=approved]"
    shot("corso-1280")
  end

  test "on a phone the list and an English paper with its Italian fit the screen" do
    page.current_window.resize_to(390, 844)
    visit "/teacher/exams"
    assert_selector "[data-exam]", count: 3
    shot("elenco-390")
    assert_clean "the list"
    visit "/teacher/exams/english.prova-1"
    assert_selector ".exam-sheet[data-ready='1']", wait: 20
    assert_selector ".exam-sheet .tr", text: "Emma va a scuola in macchina.", visible: :visible
    shot("inglese-390")
    assert_clean "the paper"
  end
end
