require "application_system_test_case"
require_relative "../support/student_ui_rows"
require_relative "../support/student_session"

# The automatic second sitting (operator Q11): when a sitting uses up its time with
# the frontier still open, the student reads "C'è ancora una parte", no solutions,
# and the rest is for another day.
class SecondSittingTest < ApplicationSystemTestCase
  include StudentUiRows
  include StudentSession

  setup do
    @rows = build_ui_subject(components: %w[number choice ordering matching], sitting_minutes: 10)
    release_diagnosis!
    sign_in_as :student
    # An earlier day: one item served and answered, taking the whole budget.
    clock = Diagnosis::FakeClock.new(Time.current - 3 * 86_400)
    @run = Diagnosis::Conductor.run_for(@rows[:student], @rows[:subject])
    conductor = Diagnosis::Conductor.new(@run, clock: clock)
    step = conductor.step!
    clock.advance(650)
    Diagnosis::AnswerRecorder.new(student: @rows[:student], context: "diagnosis", clock: clock)
                             .call(served_event_id: step.event.id, client_attempt_id: SecureRandom.uuid, raw: Grading::DONT_KNOW_RAW, source: "button")
  end

  teardown { sign_out_env }

  # The solutions of `build_ui_subject`, written as formulas with no dollars when a test asks for it.
  def ui_instance_spec(component, index)
    spec = super
    return spec unless @bare_latex

    spec.merge(solution: { steps: [ { text_it: "Stesso denominatore.", math: "\\dfrac{14}{30} - \\dfrac{25}{30} = -\\dfrac{11}{30}" } ], final: "16a^2-24a+9" })
  end

  test "the sitting ends with C'è ancora una parte, then the subject waits for the next day" do
    visit "/diagnosis"
    assert_selector "li.subject[data-subject=math] .subject-state", text: "In pausa"
    click_button "Riprendi"
    assert_text "Test d'ingresso · Matematica"
    click_button "Riprendi"
    assert_selector "h1", text: "C'è ancora una parte"
    assert_text "Il resto di Matematica lo fai domani, in una seconda parte."
    assert_no_text "Soluzione"
    assert_no_text "Hai finito"
    assert_equal 1, @run.events.where(kind: "sitting_closed").count

    visit "/diagnosis"
    assert_selector "li.subject[data-subject=math] .subject-state", text: "Resta una parte da fare"
    assert_no_selector "li.subject[data-subject=math] form", wait: 1

    # A bookmarked page does not let the student start the second part today.
    visit "/diagnosis/runs/#{@run.id}"
    assert_text "Test d'ingresso · Matematica · seconda parte"
    click_button "Comincia"
    assert_selector "h1", text: "Per oggi basta così."
    assert_text "Puoi riprendere domani."
  end

  # D-432: the sitting that ends on a retry (the connection was down) stops the retry: left running, it would start the second sitting by itself after midnight.
  test "a page left open after the end of a sitting never starts the next one" do
    script = "(() => { const real = window.setInterval.bind(window); window.setInterval = (f, ms, ...rest) => real(f, ms === 20000 ? 200 : ms, ...rest) })()"
    watch = page.driver.current_page.command("Page.addScriptToEvaluateOnNewDocument", source: script)["identifier"]
    visit "/diagnosis/runs/#{@run.id}"
    assert_text "Test d'ingresso · Matematica"
    page.driver.current_page.network.offline = true
    click_button "Riprendi"
    assert_text "Non riesco a caricare la domanda ora."
    page.driver.current_page.network.offline = false
    assert_selector "h1", text: "C'è ancora una parte"
    travel_to(1.day.from_now) { sleep 1.5 }
    assert_equal 1, @run.events.where(kind: "sitting_started").count
    assert_selector "h1", text: "C'è ancora una parte"
  ensure
    page.driver.current_page.command("Page.removeScriptToEvaluateOnNewDocument", identifier: watch) if watch
  end

  # D-432: when the last question is answered nothing is left for tomorrow: the page goes to the results, and there a solution written as bare LaTeX is a formula.
  test "a test that is finished ends on its results, with the solutions as formulas" do
    @bare_latex = true
    build_ui_subject(key: "chemistry", name: "Chimica", position: 2, components: %w[number])
    visit "/diagnosis"
    within("li.subject[data-subject=chemistry]") { click_button "Comincia" }
    click_button "Comincia"
    questions = 0
    loop do
      questions += 1
      assert_selector "[data-sitting-target=heading]", text: /Domanda #{questions}\z/
      assert_selector "[data-controller=sitting][data-ready=true]"
      click_button "Non lo so"
      assert_text(/Domanda #{questions + 1}|Hai finito Scienze integrate Chimica\./, wait: 20)
      break if page.has_text?("Hai finito", wait: 0)
    end
    assert_match %r{/runs/\d+/results\z}, page.current_path
    assert_selector "article.solution", count: questions
    assert_no_text "\\dfrac"
    assert_no_text "16a^2"
    assert_selector "article.solution ol .katex", count: questions
  end
end
