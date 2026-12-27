require "application_system_test_case"
require_relative "../support/student_session"
require_relative "../support/student_course_world"

# D-445 in Chrome, on a 390 px phone and on a computer: the table of an exercise that is wider than the card stacks its rows with the names of its columns (a table of
# signs gets smaller and keeps its columns), a number and its unit are never on two lines, and an exercise that says how to answer is not told it twice.
class ExercisePhoneTest < ApplicationSystemTestCase
  include StudentCourseWorld
  include StudentSession

  SALES = { header: [ "Prodotto", "Prezzo al chilo", "Quantità venduta", "Incasso" ],
            rows: [ [ "Pane integrale", "4,50 €", "120 kg", "540 €" ], [ "Focaccia", "11 €", "1 250 kg", "13 750 €" ] ] }.freeze
  SIGNS = { header: %w[x -3 -2 -1 0 1 2 3], rows: [ [ "x + 1", *%w[- - 0 + + + +] ], [ "x - 2", *%w[- - - - - 0 +] ] ] }.freeze
  SHORT = { header: %w[x y z], rows: [ %w[1 2 3], %w[4 5 6] ] }.freeze
  # the numbers fall anywhere in the lines: every one is measured, whatever the width of the letters
  STEM = "Un forno vende 120 kg di pane a 4,50 € e 1 250 kg di focaccia a 11 €. Paga il 22 % di tasse, fa 300 km al giorno a 50 km/h e spende $35,5$ € di benzina.".freeze
  OPTIONS = [ "Il guadagno del forno è di circa 14 290 € in un mese, tolte le spese", "Il forno perde in un mese intero 1 000 €", "Ogni giorno il furgone fa 300 km e poi altri 25 km", "Nessuna" ].freeze

  setup do
    build_student_world(approve: false, release: false)
    @lesson_revision = @topic_revision.lesson_revision
    page.current_window.resize_to(390, 844)
  end

  teardown do
    page.current_window.resize_to(1280, 900)
    sign_out_env
  end

  def exercise(component:, display:, answer:, body: {})
    revision = make_practice_item("math-phone-#{component}-#{SecureRandom.hex(2)}", SKILL, component: component, instances: 0)
    body = JSON.parse(revision.body_json).merge(body.deep_stringify_keys)
    revision = ItemRevision.create!(item: revision.item, seq: 2, body_json: JSON.generate(body), file_sessions_json: "{}")
    ItemValidation.create!(item_revision: revision, seq: 1, status: "passed", codes_json: "[]")
    ItemInstance.create!(item_revision: revision, seed: 1, display_json: JSON.generate(display), answer_json: JSON.generate(answer), errors_json: "[]",
                         hints_json: JSON.generate([ "Moltiplica 1 250 kg per il prezzo al chilo, che è di 11 €, e poi togli il 22 % di tasse.", "Somma." ]),
                         solution_json: JSON.generate(steps: [ { text_it: "Passo." } ], final: "Fine."), fingerprint: SecureRandom.hex(16))
    revision
  end

  def open_exercise(**spec)
    topic = make_topic(@lesson_revision, { SKILL => [ exercise(**spec) ] })
    approve_topic!(topic)
    release_course!(@course) unless Course::State.released_revision_id(@subject)
    sign_in_as :student
    visit "/topics/#{TOPIC}/practice/#{SKILL}"
    assert_selector "#item-box .item-body, [data-practice-target=itemBox] .item-body", wait: 15
  end

  # What the table looks like now, once the page has settled.
  def table_now
    page.evaluate_async_script(<<~JS)
      const done = arguments[arguments.length - 1];
      requestAnimationFrame(() => requestAnimationFrame(() => {
        const box = document.querySelector(".prompt .table-wrap"), table = box.querySelector("table");
        const cells = [...table.querySelectorAll("tbody tr:first-child td")];
        done({
          hidden: box.scrollWidth > box.clientWidth + 1, columns: new Set(cells.map((c) => Math.round(c.getBoundingClientRect().left))).size,
          labels: cells.map((c) => c.querySelector(".cell-label")).filter((l) => l && l.offsetWidth > 0).map((l) => l.textContent),
          text: cells.map((c) => c.innerText.trim()), page: document.documentElement.scrollWidth, headHeight: cells[0].clientHeight, font: parseFloat(getComputedStyle(cells[1]).fontSize)
        });
      }));
    JS
  end

  # Every number with its unit that is drawn on two lines: [] when none is.
  def broken_amounts
    page.evaluate_script(<<~JS)
      (() => {
        const out = [];
        for (const box of document.querySelectorAll(".prompt p, .prompt td, .option-text, [data-practice-target=hintList] li")) {
          const walker = document.createTreeWalker(box, NodeFilter.SHOW_TEXT);
          let text = "", spots = [];
          for (let n = walker.nextNode(); n; n = walker.nextNode()) {
            if (n.parentElement.closest(".katex-mathml, .cell-label")) continue;
            for (let i = 0; i < n.data.length; i++) { text += n.data[i]; spots.push([n, i]); }
          }
          for (const m of text.matchAll(/\\d[\\d ]*(?:,\\d+)?\\s(?:€|%|kg|km\\/h|km)/g)) {
            const at = (i) => { const r = document.createRange(); r.setStart(...spots[i]); r.setEnd(spots[i][0], spots[i][1] + 1); return r.getBoundingClientRect(); };
            const first = at(m.index), last = at(m.index + m[0].length - 1);
            out.push([m[0], last.top > first.bottom - 2]);
          }
        }
        return out;
      })()
    JS
  end

  def save_shot(name)
    return unless (dir = ENV["BANCO_SHOT_DIR"])

    FileUtils.mkdir_p(dir)
    # the whole page is one picture: the bar of the buttons stands in its place, and no colour is half way
    page.execute_script("const s = document.createElement('style'); s.textContent = '* { transition: none !important } .sticky-actions, .topbar { position: static !important }'; document.head.appendChild(s); window.scrollTo(0, 0)")
    page.save_screenshot(File.join(dir, "#{name}.png"), full: true)
  end

  def choice(table: nil) = { component: "choice", display: { stem_it: STEM, options: OPTIONS.each_with_index.map { |text, i| { id: "o#{i + 1}", text: text } }, table: table }.compact, answer: "o1" }

  test "a table too wide for the phone stacks its rows with the names of its columns, and is the same table on a computer" do
    open_exercise(**choice(table: SALES))
    phone = table_now
    assert_equal [ false, 1 ], phone.values_at("hidden", "columns"), "nothing is behind a scroll"
    assert_equal SALES[:header].map { |h| "#{h}: " }, phone["labels"]
    assert_equal "Prezzo al chilo: 4,50 €", phone["text"][1]
    assert_operator phone["page"], :<=, 391
    save_shot("tabella-390")

    page.current_window.resize_to(1280, 900)
    assert_selector ".prompt thead th", text: "Prezzo al chilo"
    wide = table_now
    assert_equal [ false, 4, [] ], wide.values_at("hidden", "columns", "labels")
    assert_equal SALES[:rows].first, wide["text"]
    page.execute_script("document.documentElement.dataset.theme = 'dark'")
    save_shot("tabella-1280-dark")
    page.current_window.resize_to(390, 844)
    assert_equal 1, table_now["columns"], "turned back, it stacks again"
  end

  test "a table of signs keeps its columns and gets smaller; a table that fits is left as it is" do
    open_exercise(**choice(table: SIGNS))
    signs = table_now
    assert_equal [ false, 8, [] ], signs.values_at("hidden", "columns", "labels")
    assert_operator signs["headHeight"], :<=, 2.5 * signs["font"], "«x + 1» is on one line"
    save_shot("tabella-segni-390")
    page.reset!
    page.current_window.resize_to(390, 844)
    open_exercise(**choice(table: SHORT))
    short = table_now
    assert_equal [ false, 3, [] ], short.values_at("hidden", "columns", "labels")
    assert_operator short["font"], :>=, signs["font"]
  end

  test "a number and its unit are never on two lines, in the question, the options, the table and a hint, at every width of a phone" do
    open_exercise(**choice(table: SALES))
    find("[data-practice-target=hintButton]").click
    assert_selector "[data-practice-target=hintList] li", text: "Moltiplica"
    (330..430).step(10) do |width|
      page.current_window.resize_to(width, 844)
      amounts = broken_amounts
      assert_operator amounts.size, :>=, 14, "the amounts are found at #{width} px: #{amounts.inspect}"
      assert_empty amounts.select(&:last), "on two lines at #{width} px"
    end
  end

  test "a number answer with its own way to answer shows that line alone, and the box has it as its name" do
    open_exercise(component: "number", display: { stem_it: "In che anno finisce la guerra?" }, answer: "1918", body: { answer_format_it: "Scrivi l'anno con quattro cifre." })
    assert_selector ".answer-format", text: "Scrivi l'anno con quattro cifre."
    assert_no_text "Scrivi il numero"
    assert_equal "Scrivi l'anno con quattro cifre.", find(".item-body input.answer-input")["aria-label"]
    save_shot("numero-390")
  end
end
