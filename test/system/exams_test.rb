require "application_system_test_case"
require_relative "../support/exam_world"
require_relative "../support/student_session"

# D-436, «Prove d'esame» in Chrome, on a phone (390 px) and on a desktop (1280 px): «Comincia», the sheet with its formulas, table and figure drawn by the
# lesson's renderers, a reload, the print view (A4, the sheet alone), «Ho finito» with its question, the solutions; the login that expired meanwhile; a poem; the english paper, whose
# Italian comes only at the end; the page without script.
class ExamsSystemTest < ApplicationSystemTestCase
  include ExamWorld
  include StudentSession

  MATH = "math.prova-1".freeze
  LONG_CELL = "Biglietto di andata e ritorno per una classe di venticinque studenti".freeze

  setup do
    @saved_users = ENV["BANCO_STUDENT_USERS"]
    ENV.delete("BANCO_STUDENT_USERS")
    sign_in_as :student
  end

  teardown do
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
    approve_exam!(revise_exam!(MATH) do |body|
      body["parts"][0]["questions"][0]["options"][2]["text_it"] = '$\frac{3}{5}$'
      body["parts"][2]["questions"][0]["figure"] = { "type" => "cartesian", "alt_it" => "Un segmento che sale da sinistra a destra.", "x" => %w[0 40], "y" => %w[0 100], "grid" => true,
                                                     "segments" => [ { "from" => %w[0 0], "to" => %w[10 40], "role" => "known" } ] }
      body["parts"][0]["questions"][1]["solution_it"] += ' Controllo: $\sqrt{(125 - 1)^2 + (314 + 1)^2 - 12345}$.'
      body["parts"][0]["questions"][0]["rubric"][0]["text_it"] += " In lettere: tremiladuecentosettantaseimilaquattrocento."
      table = body["parts"][1]["questions"][1]["table"]
      table["header_it"] = [ "Oggetto", "Prezzo (€)", "Quantità" ]
      table["rows_it"] = [ [ LONG_CELL, "$1,50$", "due per ogni gruppo di studenti" ], [ "Quaderno", "$3$", "uno" ] ]
    end)
  end

  def drawn(solved: false) = assert_selector(".exam-sheet[data-ready='1'][data-solved='#{solved}']", wait: 30)

  def fits(where)
    width = page.evaluate_script("window.innerWidth")
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, width, "#{where}: the page scrolls sideways"
    out = page.evaluate_script(<<~JS)
      [...document.querySelectorAll("#exam-page *")].filter((e) => e.checkVisibility() && !e.closest(".dg-scroll, .sr-only, .katex, svg, .dg-measure, p.eq-display"))
        .map((e) => [e.tagName + "." + e.className, e.getBoundingClientRect()]).filter(([, r]) => r.width > 1 && (r.right > window.innerWidth + 0.5 || r.left < -0.5)).map(([n]) => n)
    JS
    assert_empty out, "#{where}: out of the window"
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
      assert_selector ".exam-solution", count: 6
      assert_selector "#exam-a1 li[data-right] .exam-right", text: "Risposta giusta"
      assert_selector "#exam-b1 .exam-solution figure.dg svg.dg-svg"
      assert_selector "#exam-b1 .exam-solution .katex", minimum: 3
      assert_selector "#exam-b2 figure.dg .dg-desc" # the end is over: the descriptions are back
      fits "the solutions"
      find("#exam-b1 .exam-topics a").click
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
    assert_text "Emma vive a Bath"
    assert_selector "#exam-a2 figure.dg .dg-tr", text: "Una linea da zero a cinque"
    assert_selector "#exam-c1 .exam-model .tr", text: "Ciao Sam"
    fits "the solutions"
    find(".tr-toggle").click
    assert_no_text "Emma vive a Bath"
    assert_text "Con la terza persona singolare" # a solution is Italian anyway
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
    assert_selector ".exam-solution", minimum: 6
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
