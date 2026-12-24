require "application_system_test_case"
require_relative "../support/lesson_events_world"
require_relative "../support/student_ui_rows"
require_relative "../support/student_session"
require_relative "../support/step_in_view"

# Where the page stands after each step (D-432): the question when an exercise opens, the verdict after an answer, on a phone and on a desktop, at the normal size and at
# «Molto grande», with and without reduced motion. Measured as what a person sees (test/support/step_in_view.rb), not as what the page holds.
class StepInViewTest < ApplicationSystemTestCase
  include LessonEventsWorld
  include StudentUiRows
  include StudentSession
  include StepInView

  TRIAL_HEADERS = { "Remote-User" => "trial-x", "Remote-Groups" => "banco-student" }.freeze
  WALKS = { "390-normal" => [ "390", "normal", false ], "390-larger" => [ "390", "larger", true ], "1280-normal" => [ "1280", "normal", true ], "1280-larger" => [ "1280", "larger", false ] }.freeze
  LONG = "Leggi la situazione, poi abbina ogni frase alla sua spiegazione. Una classe prepara una mostra e ogni gruppo scrive una riga: qualcuno descrive, qualcuno racconta, " \
         "qualcuno chiede. Le frasi sono sei e le spiegazioni sono sette: una avanza.".freeze
  HINTS = [ "Guarda prima il verbo: dice se chi parla descrive, racconta o chiede. Poi rileggi la frase intera e cerca la spiegazione che dice la stessa cosa con altre parole.",
            "Comincia dalla frase più corta e togli le spiegazioni che non possono essere sue.", "Controlla per ultima la riga di cui sei meno sicuro." ].freeze

  setup { @saved_users = ENV["BANCO_STUDENT_USERS"] }

  teardown do
    begin
      reduce_motion!(false)
    rescue StandardError
      nil
    end
    sign_out_env
    @saved_users ? ENV["BANCO_STUDENT_USERS"] = @saved_users : ENV.delete("BANCO_STUDENT_USERS")
  end

  def start_walk(name, student)
    @walk = "#{method_name[/\Atest_(\w+?)_/, 1]}-#{name}"
    screen, size, reduced = WALKS.fetch(name)
    Diagnosis::Preferences.record(student, size: size)
    page.driver.current_page.headers.set(@headers)
    page.current_window.resize_to(*SCREENS.fetch(screen))
    reduce_motion!(reduced)
  end

  # ---- practice --------------------------------------------------------------------------------------------

  # Four long matchings on one skill; the solution is a formula written without dollars, as many stored ones are.
  def build_long_exercises
    build_student_world(approve: false, release: false)
    revisions = Array.new(4) do |n|
      item = Item.create!(subject: @subject, key: "view-item-#{n + 1}", kind: "practice_item")
      body = { schema: "banco.item/1", schema_version: 1, kind: "practice_item", subject: "math", skill: SKILL, component: "matching", level: 1, expected_seconds: 60,
               prompt: { stem_it: LONG }, hints_it: HINTS, answer_format_it: "Scegli una spiegazione per ogni frase.", error_catalogue: [] }
      revision = ItemRevision.create!(item: item, seq: 1, body_json: JSON.generate(body), file_sessions_json: "{}")
      ItemValidation.create!(item_revision: revision, seq: 1, status: "passed", codes_json: "[]")
      left = (1..6).map { |i| { id: "l#{i}", text: "Frase numero #{i} del gruppo #{n + 1}: la mostra apre domani alle nove." } }
      right = (1..7).map { |i| { id: "r#{i}", text: "spiegazione #{i}" } }
      steps = Array.new(7) { |i| { text_it: "Passo #{i + 1}: si porta tutto allo stesso denominatore e si riduce la frazione.", math: "\\dfrac{14}{30} - \\dfrac{25}{30} = -\\dfrac{11}{30}" } }
      ItemInstance.create!(item_revision: revision, seed: 1, display_json: JSON.generate(left: left, right: right), answer_json: JSON.generate((1..6).to_h { |i| [ "l#{i}", "r#{i}" ] }),
                           errors_json: "[]", hints_json: JSON.generate(HINTS), solution_json: JSON.generate(steps: steps, final: "16a^2-24a+9"), fingerprint: Digest::SHA256.hexdigest("view-#{n}"))
      revision
    end
    topic = TopicRevision.create!(lesson: @lesson, seq: 2, course_revision: @course, lesson_revision: @lesson_revision,
                                  body_json: JSON.generate(schema: "banco.topic/1", key: TOPIC, practice: [ { skill: SKILL, items: revisions.map { |r| { item: r.item.key, revision: r.id } } } ]))
    approve_topic!(topic)
    release_course!(@course)
  end

  # Answers row by row by the shown texts: `shift` 0 is right, 1 is wrong in every row; `rows` fewer than six leaves some empty.
  def fill(shift: 0, rows: 6)
    page.execute_script(<<~JS)
      (() => {
        const all = Array.from(document.querySelectorAll(".match-row select"))
        for (const s of all) { s.value = ""; s.dispatchEvent(new Event("change", { bubbles: true })) }
        for (const row of Array.from(document.querySelectorAll(".match-row")).slice(0, #{rows})) {
          const n = Number(row.textContent.match(/Frase numero (\\d)/)[1])
          const select = row.querySelector("select")
          select.value = Array.from(select.options).find((o) => o.textContent === "spiegazione " + (((n - 1 + #{shift}) % 6) + 1)).value
          select.dispatchEvent(new Event("change", { bubbles: true }))
        }
      })()
    JS
  end

  def ready = assert_selector("#check:not([disabled])", wait: 30)
  def serve_id = find("[data-practice-target=itemBox]", visible: :all)["data-comment-serve-id"]

  def next_exercise
    before = serve_id
    press "#next-actions button"
    assert_selector "[data-practice-target=itemBox]:not([data-comment-serve-id='#{before}'])", visible: :all, wait: 30
    ready
  end

  VERDICT = "#feedback .feedback-text, #feedback".freeze

  WALKS.each_key do |name|
    test "practice #{name}: every step shows what it has to say" do
      build_long_exercises
      ENV["BANCO_STUDENT_USERS"] = "trial-x=prova-1"
      sign_in_as :student
      @headers = TRIAL_HEADERS
      start_walk(name, @trial)
      visit "/topics/#{TOPIC}/practice/#{SKILL}"
      ready
      note_step "01 opens", see: ".prompt"

      press "#check"
      assert_text "Scrivi prima una risposta."
      note_step "02 empty", see: "#feedback"

      fill(rows: 5)
      press "#check"
      assert_selector ".match-row.missing", visible: :all
      note_step "03 a row left empty", see: "#feedback"

      sleep 1.6 # the button is inert for a moment after a refusal
      ready
      fill(shift: 1)
      press "#check"
      assert_selector "#hints li", count: 1
      note_step "04 wrong with a hint", see: [ "#feedback .feedback-text", *("#hints li" if name != "390-larger") ]

      press "#check"
      assert_text "È la stessa risposta di prima"
      note_step "05 the same answer", see: "#feedback"

      sleep 1.6
      ready
      press "#hint-button"
      assert_selector "#hints li", count: 2
      note_step "06 a hint asked", see: "#hints li:last-child"
      ready

      fill
      press "#check"
      assert_text "Corretto, con un aiuto."
      note_step "07 right", see: "#feedback .feedback-text"
      # the way on when it is on the screen; a long solution pushes it down, and the focus starts from what is to be read
      assert_includes [ "Soluzione", "Un altro esercizio" ], page.evaluate_script("document.activeElement.textContent")
      note_step "07 the focus", see: ":focus"

      next_exercise
      note_step "08 the next one opens", see: ".prompt", top: ".prompt"

      press "#solution-button"
      assert_selector "#solution ol li"
      note_step "09 the solution", see: "#solution h2"
      assert_selector "#solution li .katex", count: 7
      assert_no_text "\\dfrac"
      assert_no_text "16a^2"

      next_exercise
      fill(shift: 1)
      press "#check"
      assert_selector "#contest-button"
      press "#contest-button"
      assert_text "Ho mandato la tua risposta al docente."
      note_step "10 sent to the teacher", see: "#feedback .feedback-text"
      assert_steps_seen
    end
  end

  # ---- the entry test and the warm-up ------------------------------------------------------------------------

  %w[390-normal 390-larger 1280-normal].each do |name|
    test "sitting #{name}: the number and the question open at the top, and a message is seen" do
      rows = build_ui_subject(components: %w[number testlet choice matching])
      release_diagnosis!
      sign_in_as :student
      @headers = STUDENT_HEADERS
      start_walk(name, rows[:student])
      visit "/diagnosis"
      click_button "Comincia"
      assert_selector "[data-sitting-target=intro]"
      find("[data-action='sitting#begin']").click
      3.times do |i|
        assert_selector "[data-sitting-target=heading]", text: /Domanda #{i + 1}\z/, wait: 20
        assert_selector "[data-controller=sitting][data-ready=true]", wait: 20
        note_step "question #{i + 1}", see: [ ".sitting-head h1", ".sitting-card .item" ], top: ".sitting-head h1"
        press "[data-sitting-target=sendButton]"
        assert_text "Scrivi una risposta prima di continuare."
        note_step "question #{i + 1} empty", see: "[data-sitting-target=status]"
        press "[data-sitting-target=unknownButton]"
      end
      assert_steps_seen
    end
  end

  %w[390-normal 1280-normal].each do |name|
    test "warmup #{name}: each task opens with its number, and «Riprova.» is seen" do
      rows = build_ui_subject
      sign_in_as :student
      @headers = STUDENT_HEADERS
      start_walk(name, rows[:student])
      visit "/diagnosis/warmup"
      Diagnosis::Warmup.tasks.first(5).each_with_index do |task, i|
        assert_text "Compito #{i + 1} di", wait: 20
        assert_selector "[data-warmup-target=itemBox] .answer", wait: 20
        note_step "task #{i + 1}", see: [ ".step-line", "[data-warmup-target=itemBox] .prompt" ], top: (".step-line" if i.positive?)
        press "[data-warmup-target=sendButton]"
        assert_text(/Riprova\.|Bene\./)
        note_step "task #{i + 1} again", see: "[data-warmup-target=status]" if page.has_text?("Riprova.", wait: 0)
        solve_warmup(task)
      end
      assert_steps_seen
    end
  end

  # The right answer posted the way the page posts it: the walk is about where the page stands, not about the components.
  def solve_warmup(task)
    raw = task["answer"].is_a?(String) ? task["answer"] : task["answer"].to_json
    page.execute_script("window.Stimulus.getControllerForElementAndIdentifier(document.querySelector('[data-controller=warmup]'), 'warmup').answer(#{raw.to_json})")
  end

  # ---- the checks of a lesson ----------------------------------------------------------------------------------

  # The lesson with one check of each kind, a long text over each of them: the button «Controlla» is near the bottom of a phone.
  def lesson_body
    @check_kinds ||= begin
      filler = Array.new(6) { |i| "Riga #{i + 1} di un testo lungo che sta sopra la domanda e la spinge in basso, come succede in una lezione vera." }.join(" ")
      source = Rails.root.join("test/fixtures/lesson2/check_kinds.md").read.gsub(/^::: check/, "#{filler}\n\n::: check")
      Lessons::Parser2.call(source, Validation::Findings.new).body.merge("key" => TOPIC)
    end
  end

  # Something in the answer, whatever its kind (an ordering always has one).
  FILL_CHECK = <<~JS.freeze
    (scope) => {
      const card = document.querySelector(scope)
      const text = card.querySelector("input[type=text]")
      if (text) { text.value = "nome"; text.dispatchEvent(new Event("input", { bubbles: true })) }
      card.querySelector(".tiles-bank .tile-bank:not(.is-used), button.span-chip")?.click()
      for (const row of card.querySelectorAll(".match-row")) row.querySelector("input[type=radio]:not(:disabled)")?.click()
      if (!card.querySelector(".match-row")) card.querySelector("input[type=radio]")?.click()
    }
  JS

  # Presses «Controlla» of the check in `scope` when it stands just above the lesson's bar.
  def check_above_bar(scope)
    page.execute_script(<<~JS)
      (() => {
        const button = document.querySelector("#{scope} [type=submit]")
        const bar = document.querySelector(".l2-bar")
        window.scrollBy(0, button.getBoundingClientRect().bottom - (bar.getBoundingClientRect().top - 6))
        button.click()
      })()
    JS
  end

  # The endpoint's reply is the page's own stand-in: the walk needs a wrong and a right one for each kind, not their grading (lesson_check_kinds_test.rb).
  CHECK_REPLIES = <<~'JS'.freeze
    const real = window.fetch.bind(window)
    window.fetch = async (url, options) => {
      if (!/\/lesson\/checks\//.test(String(url))) return real(url, options)
      const wrong = window.__wrong
      const body = wrong ? { verdict: "wrong", try: 1, message_it: "Rileggi la domanda: cerca la parola che dice l'azione." } : { verdict: "right", try: 2, explain_it: "Il verbo dice che cosa succede: corre, legge, dorme." }
      return new Response(JSON.stringify(body), { status: 200, headers: { "content-type": "application/json" } })
    }
  JS

  %w[390-normal 390-larger 1280-normal].each do |name|
    test "lesson #{name}: the verdict of every kind of check is above the bar" do
      build_student_world(approve: true, release: true)
      ENV["BANCO_STUDENT_USERS"] = "trial-x=prova-1"
      sign_in_as :student
      @headers = TRIAL_HEADERS
      start_walk(name, @trial)
      visit "/topics/#{TOPIC}/lesson"
      wait_for_lesson_ready(wait: 30)
      page.execute_script(CHECK_REPLIES)
      cards = stored_body["cards"].flat_map { |c| c["blocks"].select { |b| b["type"] == "check" }.map { |b| [ c["n"], b["component"], "#scheda-#{c['n']} form.check" ] } }
      try_card = stored_body["cards"].find { |c| c["blocks"].any? { |b| b["type"] == "try" } }["n"]
      cards << [ try_card, "exercise", "#scheda-#{try_card} .exercise.is-current form.check" ]
      cards.each do |card, kind, scope|
        page.execute_script("window.lessonApi.goTo(#{card}, { focus: false })")
        assert_selector scope, wait: 10
        page.execute_script("(#{FILL_CHECK})(#{scope.to_json})")
        page.execute_script("window.__wrong = true")
        check_above_bar(scope)
        assert_selector "#{scope} .verdict-wrong", visible: :all
        note_step "#{kind} wrong", see: [ "#{scope} .verdict", "#{scope} .verdict-text" ]
        page.execute_script("window.__wrong = false")
        check_above_bar(scope)
        assert_selector "#{scope} .verdict-right", visible: :all
        note_step "#{kind} right", see: [ "#{scope} .verdict", "#{scope} .verdict-explain" ]
      end
      assert_operator cards.size, :>=, 6
      assert_steps_seen
    end
  end
end
