require "application_system_test_case"
require_relative "../support/exam_world"
require_relative "../support/student_session"
require_relative "../support/formula_checks"

# D-436, «Prove d'esame» in Chrome, on a phone (390 px) and on a desktop (1280 px): «Comincia», the sheet with its formulas, table and figure drawn by the
# lesson's renderers, a reload, the print view (A4, the sheet alone), «Ho finito» with its question, the solutions; the login that expired meanwhile; a poem; the english paper, whose
# Italian comes only at the end; the page without script.
class ExamsSystemTest < ApplicationSystemTestCase
  include ExamWorld
  include StudentSession
  include FormulaChecks

  MATH = "math.prova-1".freeze
  LONG_CELL = "Biglietto di andata e ritorno per una classe di venticinque studenti".freeze

  setup do
    @saved_users = ENV["BANCO_STUDENT_USERS"]
    ENV.delete("BANCO_STUDENT_USERS")
    @clips_dir = Dir.mktmpdir("exam-clips")
    ENV["BANCO_SPEECH_CLIPS_DIR"] = @clips_dir
    sign_in_as :student
  end

  teardown do
    ENV.delete("BANCO_SPEECH_CLIPS_DIR")
    FileUtils.rm_rf(@clips_dir)
    begin
      page.driver.current_page.command("Emulation.setEmulatedMedia", media: "screen")
      page.driver.current_page.command("Emulation.setScriptExecutionDisabled", value: false)
      page.current_window.resize_to(1280, 900)
    rescue StandardError
      nil
    end
    sign_out_env
    @saved_users ? ENV["BANCO_STUDENT_USERS"] = @saved_users : ENV.delete("BANCO_STUDENT_USERS")
  end

  # The math paper with a fraction alone in an option, a table wider than a phone and a figure.
  def math_paper!
    build_exam_world(subjects: %w[math italian english])
    @math = revise_exam!(MATH) do |body|
      body["parts"][0]["questions"][0]["options"][2]["text_it"] = '$\frac{3}{5}$'
      body["parts"][2]["questions"][0]["figure"] = { "type" => "cartesian", "alt_it" => "Un segmento che sale da sinistra a destra.", "x" => %w[0 40], "y" => %w[0 100], "grid" => true,
                                                     "segments" => [ { "from" => %w[0 0], "to" => %w[10 40], "role" => "known" } ] }
      body["parts"][0]["questions"][1]["solution_it"] += ' Controllo: $\sqrt{(125 - 1)^2 + (314 + 1)^2 - 12345}$.'
      body["parts"][0]["questions"][0]["rubric"][0]["text_it"] += " In lettere: tremiladuecentosettantaseimilaquattrocento."
      table = body["parts"][1]["questions"][1]["table"]
      table["header_it"] = [ "Oggetto", "Prezzo (€)", "Quantità" ]
      table["rows_it"] = [ [ LONG_CELL, "$1,50$", "due per ogni gruppo di studenti" ], [ "Quaderno", "$3$", "uno" ] ]
    end
    approve_exam!(@math)
    [ @math, *@papers.values ].each { |revision| speak_exam!(revision) }
  end

  def drawn(solved: false) = assert_selector(".exam-sheet[data-ready='1'][data-solved='#{solved}']", wait: 30)

  def fits(where)
    width = page.evaluate_script("window.innerWidth")
    20.times { page.evaluate_script("document.documentElement.scrollWidth") <= width ? break : sleep(0.05) } # the sheet answers a new width in the next frame
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, width, "#{where}: the page scrolls sideways"
    out = page.evaluate_script(<<~JS)
      [...document.querySelectorAll("#exam-page *")].filter((e) => e.checkVisibility() && !e.closest(".dg-scroll, .sr-only, .katex, svg, .dg-measure, p.eq-display"))
        .map((e) => [e.tagName + "." + e.className, e.getBoundingClientRect()]).filter(([, r]) => r.width > 1 && (r.right > window.innerWidth + 0.5 || r.left < -0.5)).map(([n]) => n)
    JS
    assert_empty out, "#{where}: out of the window"
    assert_formulas_fit ".exam-sheet .exam-text .math", where
  end

  # The page keeps the place of a step while its figures are still being laid out (items/view.js): a click made meanwhile would land beside the button.
  def settled
    was = nil
    40.times do
      now = page.evaluate_script("[scrollY, document.documentElement.scrollHeight].join()")
      return if now == was

      was = now
      sleep 0.2
    end
  end

  def in_view?(selector) = page.evaluate_script("(() => { const r = document.querySelector('#{selector}').getBoundingClientRect(); return r.top >= 0 && r.bottom <= window.innerHeight })()")

  def emulate(media)
    page.driver.current_page.command("Emulation.setEmulatedMedia", media: media)
    Timeout.timeout(10) { sleep 0.05 until page.evaluate_script("matchMedia('#{media}').matches") }
  end

  def shown_text = page.evaluate_script("document.body.innerText")

  { "a phone" => [ 390, 844 ], "a desktop" => [ 1280, 900 ] }.each do |name, size|
    test "a paper from «Comincia» to the solutions on #{name}: formula, table, figure, reload, print, the question at the end" do
      math_paper!
      page.current_window.resize_to(*size)
      visit "/subjects/math"
      find("#exams-section a", text: "Prova 1: equazioni e numeri").click
      assert_selector "#exam-begin"
      fits "before"
      find("#exam-begin").click
      drawn
      assert_selector "#exam-times", text: "Hai cominciato alle"
      assert_selector "#exam-b1 .math .katex", minimum: 1
      assert_selector "#exam-a1 .exam-options .katex .mfrac", visible: :all, minimum: 1
      assert_selector "#exam-b2 table.dg-table td .katex", minimum: 2
      assert_selector "#exam-b2 figure.dg svg.dg-svg"
      assert_no_selector ".katex-error, figure.dg[data-error]", visible: :all
      assert_no_selector ".exam-solution", visible: :all
      assert_no_selector "figure.dg :is(.dg-desc, .dg-values, .dg-side)", visible: :all
      assert_match(/\Argb/, page.evaluate_script("getComputedStyle(document.querySelector('#exam-c1 .dg-segment')).stroke"), "a line in a colour of the subject is drawn")
      assert_no_match(/C'è un punto su|C'è un segmento da/, page.html) # the description of the figure says what the question asks
      fits "the sheet"
      page.refresh
      drawn
      assert_selector "#exam-b2 figure.dg svg.dg-svg"

      page.execute_script("window.__printed = 0; window.print = () => { window.__printed += 1 }")
      find("#exam-print").click
      assert_equal 1, page.evaluate_script("window.__printed")
      emulate("print")
      %w[.topbar #comment-open-menu #exam-finish #exam-print #exam-running .page-header].each { |selector| assert_no_selector selector, visible: :visible }
      assert_selector ".exam-name", text: "Cognome e nome"
      assert_selector "#exam-b1 .exam-lines i", count: 10
      assert_in_delta 11.5 * 96 / 72, page.evaluate_script("parseFloat(getComputedStyle(document.querySelector('.exam-sheet')).fontSize)"), 0.1
      assert_equal [ "rgb(255, 255, 255)", "rgb(0, 0, 0)" ], page.evaluate_script("[getComputedStyle(document.querySelector('.exam-sheet')).backgroundColor, getComputedStyle(document.querySelector('.exam-sheet')).color]")
      page.execute_script("window.dispatchEvent(new Event('beforeprint'))")
      wide, drawn_for, moving = page.evaluate_script("(() => { const f = document.querySelector('#exam-b2 figure.dg'); return [Math.floor(f.querySelector('.dg-stage').clientWidth), Number(f.dataset.drawnWidth), [...f.querySelectorAll('[data-key]')].filter((e) => e.style.transform).length] })()")
      assert_equal [ wide, 0 ], [ drawn_for, moving ], "the figure is laid out for the paper and stands still"
      assert_operator wide, :<, 673
      page.execute_script("window.dispatchEvent(new Event('afterprint'))")
      pdf = page.driver.current_page.command("Page.printToPDF", preferCSSPageSize: true)["data"].unpack1("m")
      assert_match(%r{/MediaBox\s*\[0 0 59\d(\.\d+)? 84\d}, pdf, "the paper is A4")
      emulate("screen")

      find("#exam-finish").click
      assert_selector "h1", text: "Hai finito la prova?"
      assert_text "Dopo si aprono le soluzioni"
      fits "the question"
      find("#exam-finish-no").click
      drawn
      find("#exam-finish").click
      find("#exam-finish-yes").click
      drawn(solved: true)
      assert_selector "#exam-page[data-state=finished] #exam-teacher-line"
      assert in_view?("#exam-done"), "the page opens on what comes next"
      assert_selector ".exam-solution", count: 1
      assert_selector ".exam-index a", count: 6
      assert_selector "#exam-a1 li[data-right] .exam-right", text: "Risposta giusta"
      find(".exam-index a[href='#exam-b1']").click
      assert_no_selector "#exam-b1 .exam-fold[open]"
      assert_operator top_of("#exam-b1 .exam-explain"), :<, top_of("#exam-b1 .exam-written"), "the explanation comes first"
      all("#exam-b1 .exam-fold > summary").reverse_each(&:click)
      assert_selector "#exam-b1 .exam-solution figure.dg svg.dg-svg"
      assert_selector "#exam-b1 .exam-written .katex", minimum: 3
      fits "the solution of a question"
      find("#exam-next").click
      assert_selector "#exam-b2 figure.dg .dg-desc" # the end is over: the descriptions are back
      settled
      find("#exam-back").click
      assert_selector "#exam-b1"
      fits "the solutions"
      find("#exam-b1 .exam-topics a").click # the boxes he opened stay open
      assert_selector "h1", text: TOPIC_TITLE
    end
  end

  test "a poem keeps its lines, and a line that is too long goes on under itself" do
    math_paper!
    page.current_window.resize_to(390, 844)
    visit "/exams/italian.prova-1"
    find("#exam-begin").click
    drawn
    lines = page.evaluate_script("[...document.querySelectorAll('.verse-line')].map((e) => { const r = e.getBoundingClientRect(); return [e.innerText, r.top, r.left] })")
    assert_equal [ "Nel campo mezzo grigio e mezzo nero", "resta un aratro senza buoi, che pare" ], lines.first(2).map(&:first)
    assert_equal lines.map { |line| line[1] }.uniq.sort, lines.map { |line| line[1] }, "a line for each verse"
    assert_equal 1, lines.map { |line| line[2] }.uniq.size
    fits "the poem"
  end

  test "the english paper has its Italian only at the end, and «Traduzione» hides it" do
    math_paper!
    page.current_window.resize_to(390, 844)
    visit "/exams/english.prova-1"
    find("#exam-begin").click
    drawn
    assert_text "Emma lives in Bath"
    assert_no_match(/Emma vive a Bath|Tom ___ a scuola|un punto sul numero tre/, page.html)
    find("#exam-finish").click
    find("#exam-finish-yes").click
    drawn(solved: true)
    find(".exam-whole").click
    assert_text "Emma vive a Bath"
    assert_selector "#exam-a2 figure.dg .dg-tr", text: "Una linea da zero a cinque"
    assert_selector "#exam-c1 .exam-model .tr", text: "Ciao Sam"
    fits "the solutions"
    settled
    find(".tr-toggle").click
    assert_no_selector ".exam-sheet .tr"
    assert_text "Con la terza persona singolare" # a solution is Italian anyway
  end

  # ---- the solutions, one question at a time, and the explanation step by step ----

  # The paper finished without walking through its pages.
  def solved_paper!(key = MATH, size: [ 390, 844 ], place: "")
    page.current_window.resize_to(*size)
    entry = Exams::Catalog.find(@official, key)
    progress = Exams::Progress.new(@official)
    progress.start!(entry)
    progress.finish!(entry)
    visit "/exams/#{key}#{place}"
    drawn(solved: true)
  end

  def top_of(selector) = page.evaluate_script("document.querySelector('#{selector}').getBoundingClientRect().top")
  def on_screen = all(".exam-question").map { |question| question["id"] }
  def hash = page.evaluate_script("location.hash")

  test "one question at a time: the index, «Avanti», the address, the browser's arrow, a link to a question, «Mostra tutto»" do
    math_paper!
    solved_paper!
    assert_equal %w[exam-a1], on_screen
    assert_selector ".exam-index a[aria-current=true]", text: "A1"
    find("#exam-next", text: "Avanti: domanda A2").click
    assert_selector "#exam-a2"
    assert_equal [ %w[exam-a2], "#exam-a2" ], [ on_screen, hash ]
    assert_in_delta 90, top_of("#exam-a2"), 90, "the question starts at the top of the screen"
    assert_equal "exam-a2", page.evaluate_script("document.activeElement.id")
    page.execute_script("document.querySelector('.exam-index details').open = true")
    find(".exam-index a[href='#exam-c1']").click
    assert_selector "#exam-c1"
    assert in_view?("#exam-part-c"), "the first question of a part opens at the part's title"
    assert_equal "exam-c1", page.evaluate_script("document.activeElement.id")
    assert_no_selector ".exam-index ul" # on a phone the index closes behind him
    page.go_back
    assert_selector "#exam-a2"
    assert_equal %w[exam-a2], on_screen
    page.refresh
    drawn(solved: true)
    assert_equal %w[exam-a2], on_screen
    find(".exam-index summary").click # closed: he came to a question by its address
    assert_equal %w[A1 A2 C1], all(".exam-index a[data-seen] strong").map(&:text)
    { "#exam-b2" => "exam-b2", "#exam-part-b" => "exam-b1" }.each do |place, id|
      visit "about:blank"
      visit "/exams/#{MATH}#{place}"
      drawn(solved: true)
      assert_equal [ id ], on_screen, place
    end
    find(".exam-whole", text: "Mostra tutto").click
    assert_equal 6, on_screen.size
    assert_no_selector "#exam-next"
    assert_no_selector ".example-controls"
    fits "the whole page"
    find(".exam-whole", text: "Una domanda alla volta").click
    assert_equal %w[exam-b1], on_screen
  end

  test "the explanation: one step at a time, brought on the screen, the result at the end, «Mostra tutti i passi»" do
    math_paper!
    solved_paper!(place: "#exam-a2")
    within("#exam-a2 .exam-explain") do
      assert_selector "h5", text: "Che cosa chiede"
      assert_selector ".explain-recall li", count: 2
      assert_selector ".example-step.is-ghost", count: 1
      assert_no_selector ".example-result"
      assert_selector ".explain-ask .speak-block"
      assert_no_selector ".explain-part .speak-block" # nothing to read yet
      assert_selector ".example-steps[aria-live=polite]"
      find("button", text: "Mostra il primo passo").click
      assert_equal [ "Risolvo l'equazione." ], page.evaluate_async_script("const done = arguments[0]; import('lesson/speech').then((m) => done(m.speechOf(document.querySelector('#exam-a2 .explain-part')).map((s) => s.text)))").first(1)
      assert_empty page.evaluate_async_script("const done = arguments[0]; import('lesson/speech').then((m) => done(m.speechOf(document.querySelector('#exam-a2 .explain-part')).map((s) => s.text)))").grep(/passo \d/)
      assert_selector ".explain-part .speak-block"
      assert_selector ".example-step:not(.is-ghost)", count: 1
      assert_text "passo 1 di 2"
      assert in_view?("#exam-a2 .example-step"), "the step is on the screen"
      assert_selector ".work-line .katex", count: 3
      find("button", text: "Mostra il passo successivo").click
      assert_selector ".example-step", count: 2
      assert_selector ".example-result", text: "La frase è falsa"
      assert_no_selector ".example-controls"
    end
    visit "/exams/#{MATH}#exam-b1"
    page.refresh
    drawn(solved: true)
    find("#exam-b1 button", text: "Mostra tutti i passi").click
    assert_selector "#exam-b1 .example-result"
    fits "the explanation"
  end

  test "an explanation in several parts: a list with one open at a time, «Avanti» opens the next" do
    build_exam_world
    approve_exam!(revise_exam!(MATH) do |body|
      explain = body["parts"][1]["questions"][0]["explain"]
      step = { "do_it" => "Leggo la traccia.", "why_it" => "Così so che cosa cercare." }
      explain["parts"] = [ "Il piano", "Scrivo", "Rileggo" ].map { |title| { "title_it" => title, "steps" => [ step, step ], "result_it" => "Ho finito: #{title}." } }
    end)
    solved_paper!(place: "#exam-b1")
    assert_equal [ "Il piano", "Scrivo", "Rileggo" ], all("#exam-b1 .explain-part > summary").map(&:text)
    assert_selector "#exam-b1 .explain-part[open]", count: 1
    find("#exam-b1 .explain-part[open] button", text: "Mostra tutti i passi").click
    find("button", text: "Avanti: Scrivo").click
    assert_selector "#exam-b1 .explain-part[open]", count: 1
    assert_selector "#exam-b1 .explain-part[open] > summary", text: "Scrivo"
    assert in_view?("#exam-b1 .explain-part[open] > summary")
    assert_selector "#exam-b1 .explain-part > summary[data-seen]", count: 1
    find("#exam-b1 .explain-part > summary", text: "Rileggo").click
    assert_selector "#exam-b1 .explain-part[open] > summary", text: "Rileggo", count: 1
    assert in_view?("#exam-b1 .explain-part[open] > summary")
  end

  test "with the keyboard alone: from the index to the last step and to the next question" do
    math_paper!
    solved_paper!(size: [ 1280, 900 ])
    press_until("exam-index a[href='#exam-b1']") { page.evaluate_script("document.activeElement.matches(\".exam-index a[href='#exam-b1']\")") }
    type_keys(:enter)
    assert_equal "exam-b1", page.evaluate_script("document.activeElement.id")
    focused = "document.activeElement.textContent"
    press_until("the first step") { page.evaluate_script(focused).include?("Mostra il primo passo") }
    steps = page.evaluate_script("document.querySelectorAll('#exam-b1 .example-step').length")
    steps.times { type_keys(:enter) }
    assert_selector "#exam-b1 .example-result"
    assert page.evaluate_script("document.activeElement.classList.contains('example-step')"), "the focus goes on from the last step"
    press_until("the next question") { page.evaluate_script("document.activeElement.id") == "exam-next" }
    type_keys(:enter)
    assert_equal %w[exam-b2], on_screen
  end

  def press_until(what)
    60.times do
      type_keys(:tab)
      return if yield
    end
    flunk "the keyboard does not reach #{what}"
  end

  # A player that makes no sound: it says which clips were asked for, and each lasts until the test ends it.
  FAKE_AUDIO = <<~JS.freeze
    window.__clips = [];
    window.Audio = class { play() { window.__clips.push(new URL(this.src, location).pathname); window.__player = this; setTimeout(() => this.onplaying?.(), 0); return Promise.resolve() } pause() {} removeAttribute() {} };
  JS

  test "«Ascolta»: the clip of what is written, the step being read is marked, Escape stops; every clip is one the server knows to make" do
    math_paper!
    page.driver.current_page.command("Page.addScriptToEvaluateOnNewDocument", source: FAKE_AUDIO)
    solved_paper!(place: "#exam-a2")
    find("#exam-a2 button", text: "Mostra tutti i passi").click
    assert_selector "#exam-a2 .speak-block", text: "Ascolta", count: 1 # the question's own; the others are the icon alone
    listen = find("#exam-a2 .explain-part .speak-block")
    assert_equal [ "Ascolta: I passi", "Ascolta: I passi", "" ], [ listen["aria-label"], listen["title"], listen.text ]
    box, title = page.evaluate_script("['.speak-block', 'h5'].map((s) => { const r = document.querySelector(`#exam-a2 .explain-part ${s}`).getBoundingClientRect(); return [r.width, r.height, r.top, r.bottom] })")
    assert_operator box.first(2).min, :>=, 44
    assert box[2] < title[3] && box[3] > title[2], "the button is on the line of the title"
    listen.click
    assert_selector "#exam-a2 .example-step.speaking", count: 1
    assert_equal "Risolvo l'equazione.", find("#exam-a2 .example-step.speaking .step-do").text
    assert_equal [ "/speech/clips/#{Speech::Key.for(Speech::Voices.voice_for("it", 1), "Risolvo l'equazione.")}.mp3" ], page.evaluate_script("window.__clips")
    page.execute_script("window.__player.onended()")
    assert_selector "#exam-a2 .example-step.speaking"
    type_keys(:escape)
    assert_no_selector ".speaking"
    said = page.evaluate_async_script("const done = arguments[0]; import('exam/speech').then((m) => { const a = document.querySelector('.exam-sheet'); const before = a.outerHTML; const s = m.segmentsOf(a); done([s, a.outerHTML === before]) })")
    segments, untouched = said
    assert untouched, "the page is as it was"
    keys = segments.map { |segment| "/speech/clips/#{Speech::Key.for(Speech::Voices.voice_for(segment["lang"], segment["voice"]), segment["text"])}.mp3" }
    assert_empty page.evaluate_script("window.__clips") - keys
    texts = segments.map { |segment| segment["text"] }
    assert_includes texts, "Risolvo l'equazione."
    assert_empty texts.grep(/Risposta giusta|Passo \d|Perché:|Che cosa chiede/), "the words of the interface are not read"
  end

  test "«Ascolta» on the sheet before the end says the reviewed text of a figure, never its description" do
    math_paper!
    visit "/exams/#{MATH}"
    find("#exam-begin").click
    drawn
    assert_selector "#exam-b2 .speak-block"
    texts = page.evaluate_async_script("const done = arguments[0]; import('exam/speech').then((m) => done(m.segmentsOf(document.querySelector('.exam-sheet')).map((s) => s.text)))")
    assert_includes texts, "Retta numerica da meno cinque a cinque con un punto segnato."
    assert_empty texts.grep(/C'è un punto|C'è un segmento/)
  end

  test "a block that needs a clip the server does not have has no button; without clips there is none at all" do
    math_paper!
    speak_exam!(@math, texts: [ "Risolvo l'equazione.", "Ciao." ], missing: [ "Risolvo l'equazione." ])
    solved_paper!(place: "#exam-a2")
    find("#exam-a2 button", text: "Mostra tutti i passi").click
    assert_selector "#exam-a2 .explain-ask .speak-block"
    assert_no_selector "#exam-a2 .explain-part .speak-block"
    speak_exam!(@math, texts: [ "Mai detto." ], missing: [ "Mai detto." ])
    page.refresh
    drawn(solved: true)
    assert_no_selector ".speak-block, .exam-slower"
  end

  test "print: the whole paper without explanations, the explanation on the screen, or all of them from «Mostra tutto»" do
    math_paper!
    solved_paper!(size: [ 1280, 900 ], place: "#exam-b2")
    page.execute_script("window.__printed = []; window.print = () => { window.__printed.push([document.querySelector('.exam-sheet').dataset.print, document.querySelectorAll('.exam-sheet details:not([open])').length]) }")
    emulate("print")
    assert_selector ".exam-question", count: 6
    assert_no_selector ".exam-explain, .exam-index, .exam-tools, .exam-turn, .speak-block"
    emulate("screen")
    print_with("Stampa questa spiegazione") do
      assert_equal %w[exam-b2], on_screen
      assert_selector ".exam-explain", count: 1
      assert_selector ".exam-part", count: 1
      assert_equal page.evaluate_script("document.querySelectorAll('#exam-b2 .example-step').length"), all(".example-step").size
      assert_equal %w[1 block], page.evaluate_script("(() => { const s = document.querySelector('#exam-b2 .is-ghost'); return [getComputedStyle(s).opacity, getComputedStyle(s.querySelector('.step-why')).display] })()"), "a step he has not opened is in ink too"
      assert_equal "avoid", page.evaluate_script("getComputedStyle(document.querySelector('.example-step')).breakInside")
    end
    assert_equal %w[exam-b2], on_screen
    find(".exam-whole").click
    settled
    print_with("Stampa tutte le spiegazioni") do
      assert_selector ".exam-explain", count: 6
      assert_selector ".example-step", count: page.evaluate_script("document.querySelectorAll('.example-step').length")
      assert_selector ".example-result", minimum: 6
    end
    assert_equal [ [ "explained", 0 ] ] * 2, page.evaluate_script("window.__printed")
  end

  def print_with(name)
    find(".exam-print-explained", text: name).click
    emulate("print")
    yield
    emulate("screen")
    page.execute_script("window.dispatchEvent(new Event('afterprint'))")
  end

  test "what is wide on a phone: a table stacks with its column names, signs and digits stay in their columns, and on paper the table is a table" do
    build_exam_world
    signs = [ "Fattore", "$x < -4$", "$-4 < x < -1$", "$-1 < x < 2$", "$2 < x < 4$", "$x > 4$" ]
    approve_exam!(revise_exam!(MATH) do |body|
      question = body["parts"][1]["questions"][1]
      question["table"] = { "header_it" => %w[Particella Protoni Neutroni Elettroni Massa], "rows_it" => [ [ "ione potassio", "19", "20", "18", "39" ], [ "rame", "29", "36", "29", "65" ] ] }
      question["solution_table"] = { "header_it" => signs, "rows_it" => [ [ "$x + 4$", "$-$", "$+$", "$+$", "$+$", "$+$" ], [ "Prodotto", "$+$", "$-$", "$+$", "$-$", "$+$" ] ] }
      question["explain"]["parts"][0]["steps"][0]["work_it"] = '$\\begin{array}{rrrrrrrr}-128&64&32&16&8&4&2&1\\\\\\hline 1&0&1&1&0&1&1&0\\end{array}$'
    end)
    table = "#exam-b2 .exam-ask table"
    grid = "#exam-b2 .exam-written table"
    page.current_window.resize_to(390, 844)
    visit "/exams/#{MATH}"
    find("#exam-begin").click
    drawn
    assert_selector "#{table}:not(.dg-keep) .cell-label", text: "Protoni:", count: 2
    find("#exam-finish").click
    find("#exam-finish-yes").click
    drawn(solved: true)
    find(".exam-whole").click
    assert_selector "#{table}:not(.dg-keep)"
    assert_selector "#{grid}.dg-keep thead th", count: 6
    settled
    [ "#exam-b2 .exam-written .block-table", "#exam-b2 .work-line .math.is-wide" ].each do |box|
      room, content, letters = page.evaluate_script("(() => { const b = document.querySelector('#{box}'); return [b.clientWidth, b.scrollWidth, parseFloat(getComputedStyle(b.querySelector('td, .mord')).fontSize)] })()")
      assert_operator content, :<=, room + 1, "#{box} does not scroll"
      assert_operator letters, :>=, 13, box
    end
    fits "the wide tables"
    page.current_window.resize_to(1280, 900)
    settled
    emulate("print")
    assert_selector "#{table} thead", text: "Protoni"
    assert_no_selector "#{table} .cell-label"
    assert_equal 1, page.evaluate_script("new Set(['#{table}', '#{grid}'].map((t) => getComputedStyle(document.querySelector(t)).fontSize)).size"), "on paper both have the same letters"
    emulate("screen")
  end

  test "the login expired while he wrote: the browser goes to the portal, never stays still, and the address it comes back to goes on" do
    build_exam_world
    with_env("BANCO_AUTH_URL" => "http://localhost:#{Capybara.server_port}") do
      visit "/exams/#{MATH}"
      SessionExpiry.mode = :portal
      find("#exam-begin").click
      left_for_the_portal
      SessionExpiry.mode = nil
      visit "/exams/#{MATH}/start"
      find("#exam-begin").click
      drawn
      find("#exam-finish").click
      assert_selector "#exam-finish-yes"
      SessionExpiry.mode = :portal
      find("#exam-finish-yes").click
      left_for_the_portal
      SessionExpiry.mode = nil
      visit "/exams/#{MATH}/finish"
      find("#exam-finish-yes").click
      drawn(solved: true)
    end
  ensure
    SessionExpiry.reset!
  end

  def left_for_the_portal
    Timeout.timeout(10) { sleep 0.05 until page.current_url.start_with?("http://localhost:") && page.current_url.end_with?("/signin-expired") }
  rescue Timeout::Error
    flunk "the page stayed at #{page.current_url}"
  end

  test "without script: the whole path, with the texts, the tables and the words of the figures" do
    math_paper!
    page.driver.current_page.command("Emulation.setScriptExecutionDisabled", value: true)
    visit "/exams/#{MATH}"
    find("#exam-begin").click
    assert_selector "#exam-b2 table td", text: "1,50"
    assert_selector "#exam-b2 [data-exam-figure]", text: "Retta numerica da meno cinque a cinque"
    assert_no_selector "#exam-print"
    find("#exam-finish").click
    find("#exam-finish-yes").click
    assert_selector ".exam-solution", count: 6
    assert_selector ".example-step", minimum: 12
    assert_no_selector ".exam-tools button", visible: :visible
    assert_selector ".example-result", minimum: 6
    page.driver.current_page.command("Emulation.setScriptExecutionDisabled", value: false)
  end

  test "the three themes and the seven sizes: the sheet fits a phone" do
    math_paper!
    page.current_window.resize_to(390, 844)
    visit "/exams/#{MATH}"
    find("#exam-begin").click
    drawn
    find("#exam-finish").click
    find("#exam-finish-yes").click
    drawn(solved: true)
    find(".exam-whole").click
    Diagnosis::Preferences::SIZES.each do |text_size|
      page.execute_script("document.documentElement.dataset.size = '#{text_size}'")
      fits text_size
    end
    page.execute_script("document.documentElement.dataset.size = 'normal'")
    %w[cream light dark].each do |theme|
      page.execute_script("document.documentElement.dataset.theme = '#{theme}'")
      ink, ground = page.evaluate_script("[getComputedStyle(document.querySelector('.exam-sheet')).color, getComputedStyle(document.querySelector('.exam-sheet')).backgroundColor]")
      assert_operator (luminance(ink) - luminance(ground)).abs, :>, 0.6, theme
    end
  end

  def luminance(colour) = colour.scan(/\d+/).first(3).sum(&:to_i) / 765.0
end
