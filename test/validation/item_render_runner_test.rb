require "test_helper"
require "net/http"
require_relative "../support/validation_servers"
require_relative "../support/chrome_helper"
require_relative "../support/student_ui_rows"

# The item shots in the server's Chrome (D-336): every instance of an item revision drawn as the student's phone draws it (390 x 844, cream, device scale 1),
# the whole page pictured, the findings per instance. Needs Chrome (BROWSER_PATH); skips without.
class ItemRenderRunnerTest < ActiveSupport::TestCase
  include ChromeHelper
  include StudentUiRows

  SVG = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 300 160" width="300" height="160"><rect x="10" y="10" width="280" height="140" fill="#cde"/>' \
        '<path d="M20 140L150 20L280 140Z" fill="#69c"/></svg>'.freeze
  KEY = "7391,25".freeze
  WRONG = "8888".freeze

  setup do
    require_chrome!
    @shots_dir = Dir.mktmpdir("item-shots")
    @assets_dir = Dir.mktmpdir("item-assets")
    ENV["BANCO_LESSON_SHOTS_DIR"] = @shots_dir
    Rails.application.config.x.item_assets_dir = @assets_dir
    @world = build_ui_subject(components: %w[choice number fraction matching ordering expression], approve: false)
    @session = AgentSession.find_by!(label: "ui-author")
  end

  teardown do
    ENV.delete("BANCO_LESSON_SHOTS_DIR")
    Rails.application.config.x.item_assets_dir = nil
    FileUtils.rm_rf([ @shots_dir, @assets_dir ])
  end

  # BANCO_SHOT_DIR=/some/dir keeps the shots as files for the eye.
  def draw(revision)
    Validation::ItemRenderCheck.new(revision).call
    row = ItemRender.latest_for(revision)
    if ENV["BANCO_SHOT_DIR"]
      FileUtils.mkdir_p(ENV["BANCO_SHOT_DIR"])
      row.shots.each { |s| File.binwrite(File.join(ENV["BANCO_SHOT_DIR"], "item#{revision.id}-#{JSON.parse(revision.body_json)['component']}-instance#{s['instance']}.webp"), LessonShots.read(s["sha256"])) }
    end
    row
  end

  def dump(row) = row.result["errors"].map { |e| "#{e['code']} instance #{e['instance']}: #{e['message']} (#{e['where']})" }.join("\n")

  # The host page of instance 1 of a revision, loaded in the context and ready: the module script of the host can run after the load event, so the test
  # waits for its global as the runner does and says what the page showed when it never comes.
  def open_host(ctx, revision, number = 1)
    page = ctx.create_page
    page.command("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: false) # the phone, as the runner has it
    page.go_to(Validation::Harness.item_page_url(Validation::Harness.issue("irev", revision.id), number))
    assert Validation::ItemRenderRunner.wait_defined(page, 20), "the host did not define bancoItemRender: #{Validation::ItemRenderRunner.describe(page)}"
    assert page.evaluate("await window.bancoItemRender.ready", timeout: 20)["ok"]
    page
  end

  # [width, height] of a WebP file, from its first chunk (lossy, lossless or extended).
  def webp_size(bytes)
    assert_equal "RIFF", bytes[0, 4]
    assert_equal "WEBP", bytes[8, 4]
    case bytes[12, 4]
    when "VP8 " then bytes[26, 4].unpack("v2").map { |v| v & 0x3fff }
    when "VP8L"
      bits = bytes[21, 4].unpack1("V")
      [ (bits & 0x3fff) + 1, ((bits >> 14) & 0x3fff) + 1 ]
    when "VP8X"
      w, h = bytes[24, 6].unpack("C3C3").each_slice(3).map { |a, b, c| (a | (b << 8) | (c << 16)) + 1 }
      [ w, h ]
    else flunk "a WebP chunk this test does not know: #{bytes[12, 4].inspect}"
    end
  end

  # An item revision made by hand: one body, instances given as [display, answer, errors].
  def revision_with(component, body: {}, files: nil, instances:)
    item = Item.create!(subject: @world[:subject], key: "shot-#{component}-#{SecureRandom.hex(3)}", kind: "diagnosis_item")
    full = { schema: "banco.item/1", schema_version: 1, kind: "diagnosis_item", subject: "math", skill: skill_key("math", component), component: component,
             expected_seconds: 60, prompt: { stem_it: "Domanda di prova." } }.merge(body)
    revision = ItemRevision.create!(item: item, seq: 1, body_json: full.to_json, author_session: @session, file_sessions_json: "{}", brief_sha256: "0" * 64,
                                    files_json: files && JSON.generate(files))
    ItemValidation.create!(item_revision: revision, seq: 1, status: "passed")
    instances.each_with_index do |(display, answer, errors, solution), i|
      ItemInstance.create!(item_revision: revision, seed: i + 1, display_json: display.to_json, answer_json: answer.to_json, errors_json: (errors || []).to_json,
                           solution_json: solution&.to_json, fingerprint: Digest::SHA256.hexdigest("#{revision.id}-#{i}-#{display.to_json}"))
    end
    revision
  end

  test "every component's instances get a whole-page shot 390 CSS px wide, with the seed and the order of the choices" do
    figured = build_ui_revision(@world[:subject], @session, "choice", skill_key("math", "choice"), figure_svg: SVG)
    revisions = @world[:revisions].merge("choice with a figure" => figured)
    revisions.each do |label, revision|
      row = draw(revision)
      assert_equal "passed", row.status, "#{label}: #{dump(row)}"
      assert_equal Validation::Harness.item_version, row.harness_version
      assert row.chrome_version.present?
      stored = revision.instances.order(:id).to_a
      shots = row.shots
      assert_equal (1..stored.size).to_a, shots.map { |s| s["instance"] }, label
      shots.each do |shot|
        bytes = LessonShots.read(shot["sha256"])
        assert bytes, "#{label}: the file of instance #{shot['instance']} exists"
        assert_equal 390, shot["width"], label
        assert_equal 1, shot["scale"], label
        assert_equal "390x844-cream", shot["viewport"]
        width, height = webp_size(bytes)
        assert_equal 390, width, "#{label} instance #{shot['instance']}: the picture is 390 px wide (device scale 1)"
        assert_equal shot["height"], height, label
        assert_operator height, :>=, 200, label
        assert_equal "item-shots|#{revision.id}|#{shot['instance']}", shot["seed"]
      end
      ids = %w[o1 o2 o3 o4]
      assert_equal ids.sort, shots.first["shown_order"]["options"].sort, label if label.start_with?("choice")
    end
    # the figure drew: the page's <img> has its size
    drawn = Validation::ChromeRunner.session do |session|
      session.context do |ctx|
        page = open_host(ctx, figured)
        page.evaluate("[...document.querySelectorAll('.item img')].map((i) => i.naturalWidth)")
      end
    end
    assert_equal [ 300 ], drawn
  end

  test "the page holds no key, error value, hint or solution, in the frame of the page the student meets the item in, and the maths field is there" do
    solution = { steps: [ { text_it: "Il risultato è #{KEY}." } ], final: KEY }
    instances = [ [ { stem_it: "$3+4$" }, KEY, [ { code: "adds_wrong", value: WRONG } ], solution ] ]
    practice = revision_with("number", body: { kind: "practice_item", hints_it: [ "Parti da #{KEY}.", "Quasi #{KEY}." ] }, instances: instances)
    sitting = revision_with("number", instances: instances)
    expression = @world[:revisions]["expression"]
    pages = [ practice, sitting, expression ].map do |revision|
      Validation::ChromeRunner.session do |session|
        session.context do |ctx|
          page = open_host(ctx, revision)
          { html: page.evaluate("document.documentElement.outerHTML"), text: page.evaluate("document.body.innerText"),
            fields: page.evaluate("document.querySelectorAll('math-field').length"), checked: page.evaluate("document.querySelectorAll('input:checked').length") }
        end
      end
    end
    practice_page, sitting_page, expression_page = pages
    assert_includes practice_page[:text], "Controlla"
    assert_includes practice_page[:text], "Mostra un aiuto (1 di 2)"
    assert_includes practice_page[:text], "Mostrami la soluzione"
    assert_includes sitting_page[:text], "Invia"
    assert_includes sitting_page[:text], "Non lo so"
    assert_includes sitting_page[:text], "Come si risponde"
    assert_equal 1, expression_page[:fields], "the expression item draws MathLive's field"
    [ practice_page, sitting_page ].each do |page|
      [ KEY, "7391", WRONG, "adds_wrong", "Parti da", "Quasi" ].each { |secret| refute_includes page[:html], secret, "the DOM holds #{secret}" }
    end
    # and the host's own HTML, before any script runs
    served = Net::HTTP.get(URI(Validation::Harness.item_page_url(Validation::Harness.issue("irev", practice.id), 1)))
    [ KEY, "7391", WRONG, "adds_wrong", "Parti da", "Quasi" ].each { |secret| refute_includes served, secret }
  end

  test "practice items laid out as in production give no finding: the action bar bleeds to the card's edges on purpose" do
    options = (1..4).map { |n| { id: "o#{n}", text: "Risposta #{n}" } }
    hints = { kind: "practice_item", hints_it: [ "Primo aiuto.", "Secondo aiuto." ] }
    number = revision_with("number", body: hints.merge(unit: "cm"), instances: [ [ { stem_it: "$3+4$" }, "7", [] ], [ { stem_it: "Quanto fa $12+30$?" }, "42", [] ] ])
    choice = revision_with("choice", body: hints, instances: [ [ { options: options }, "o1", [] ], [ { options: options, stem_it: "Quale è giusta?" }, "o2", [] ] ])
    [ number, choice ].each do |revision|
      row = draw(revision)
      assert_equal "passed", row.status, dump(row)
      assert_empty row.result["errors"], dump(row)
      assert_equal 2, row.shots.size
    end
  end

  # D-335 (items 29 and 30): the help line of a number says nothing of decimals when the key is whole; a program line in a table cell is a code span, and a
  # word that fits its cell is never broken at 390 px (`overflow-wrap: break-word`, not `anywhere`).
  test "a whole-number item says no word of decimals, and a decimal one still does" do
    whole = revision_with("number", body: { kind: "practice_item" }, instances: [ [ { stem_it: "$3+4$" }, "7", [] ] ])
    decimal = revision_with("number", body: { kind: "practice_item" }, instances: [ [ { stem_it: "$3+4$" }, "7,5", [] ] ])
    accepted = revision_with("number", body: { kind: "practice_item", accept: [ "7,0" ] }, instances: [ [ { stem_it: "$3+4$" }, "7", [] ] ])
    texts = [ whole, decimal, accepted ].map do |revision|
      Validation::ChromeRunner.session { |session| session.context { |ctx| open_host(ctx, revision).evaluate("document.body.innerText") } }
    end
    assert_includes texts[0], "Scrivi il numero intero con le cifre."
    refute_includes texts[0], "decimali"
    assert_includes texts[1], "Per i decimali usa la virgola."
    assert_includes texts[2], "Per i decimali usa la virgola.", "an accepted decimal form is a decimal answer"
  end

  test "a table with a code column at 390 px: program lines in the code span, no word that fits is broken, the short header stays on one line" do
    table = { header: [ "N.", "Codice", "Cosa fa" ],
              rows: [ [ "1", "[[code:CInt(x)]]", "Legge un dato per x" ], [ "2", "[[code:x \\ 100]]", "Fa x per 100" ], [ "3", "[[code:Write(x)]]", "Dà x al video" ] ] }
    revision = revision_with("choice", body: { prompt: { stem_it: "Quale riga legge un intero? Usa [[code:CInt(x)]] come esempio.", table: table } },
                                       instances: [ [ { options: (1..4).map { |n| { id: "o#{n}", text: "Riga [[code:x = #{n}]]" } } }, "o1", [] ] ])
    row = draw(revision)
    assert_equal "passed", row.status, dump(row)
    assert_empty row.result["errors"], dump(row)
    facts = Validation::ChromeRunner.session do |session|
      session.context do |ctx|
        page = open_host(ctx, revision)
        page.evaluate(<<~JS)
          (() => {
            const lines = (node) => new Set([...node.getClientRects()].map((r) => Math.round(r.top))).size
            return {
              codes: [...document.querySelectorAll(".code-span")].map((c) => ({ text: c.textContent, lines: lines(c), font: getComputedStyle(c).fontFamily })),
              raw: document.body.innerText.includes("[[code:"),
              header: [...document.querySelectorAll("th")].map((th) => { const range = document.createRange(); range.selectNodeContents(th); return { text: th.textContent, lines: lines(range) } }),
              wrap: getComputedStyle(document.querySelector("td")).overflowWrap
            }
          })()
        JS
      end
    end
    assert_equal false, facts["raw"], "a code span is drawn, not printed as it was written"
    texts = facts["codes"].map { |c| c["text"] }
    assert_equal [ "CInt(x)", "CInt(x)", "x \\ 100", "Write(x)", "x = 1", "x = 2", "x = 3", "x = 4" ].sort, texts.sort
    facts["codes"].each { |c| assert_equal 1, c["lines"], "#{c['text']} is on one line at 390 px" }
    assert_equal "break-word", facts["wrap"]
    facts["header"].select { |h| h["text"] == "N." }.each { |h| assert_equal 1, h["lines"], "the short header N. is on one line" }
  end

  # D-335 (item 35): a program line is one word, so with `break-word` alone its column grew past the card and half of it hid behind a sideways scroll. A
  # <wbr> after a dot, a bracket or a comma (and before = and &) in a long word is a break point the table's width respects: the line breaks at a dot.
  test "a three-line program in a table at 390 px: no sideways scroll, no break inside a name, the text unchanged" do
    table = { caption_it: "Il programma di una riga per volta", header: [ "N.", "Istruzione" ],
              rows: [ [ "1", "[[code:CInt(Console.ReadLine())]]" ], [ "2", "[[code:Console.WriteLine(\"Livello \" & x)]]" ], [ "3", "[[code:livello = quota \\ 100]]" ] ] }
    revision = revision_with("choice", body: { kind: "practice_item", prompt: { stem_it: "Che cosa fa il programma?", table: table } },
                                       instances: [ [ { options: (1..4).map { |n| { id: "o#{n}", text: "Risposta #{n}" } } }, "o1", [] ] ])
    row = draw(revision)
    assert_equal "passed", row.status, "the table does not scroll sideways: #{dump(row)}"
    assert_empty row.result["errors"], dump(row)
    facts = Validation::ChromeRunner.session do |session|
      session.context do |ctx|
        page = open_host(ctx, revision)
        page.evaluate(<<~JS)
          (() => {
            const wrap = document.querySelector(".table-wrap")
            const split = []
            for (const code of document.querySelectorAll("td .code-span")) {
              const walker = document.createTreeWalker(code, NodeFilter.SHOW_TEXT)
              for (let node = walker.nextNode(); node; node = walker.nextNode()) {
                for (const m of node.nodeValue.matchAll(/[A-Za-z]{3,}/g)) {
                  const range = document.createRange()
                  range.setStart(node, m.index)
                  range.setEnd(node, m.index + m[0].length)
                  if (new Set([...range.getClientRects()].map((r) => Math.round(r.top))).size > 1) split.push(m[0])
                }
              }
            }
            const header = document.querySelector("th")
            const range = document.createRange()
            range.selectNodeContents(header)
            return {
              scrolls: wrap.scrollWidth > wrap.clientWidth + 1, split,
              texts: [...document.querySelectorAll("td .code-span")].map((c) => c.textContent),
              wbrs: document.querySelectorAll("td wbr").length, header: header.textContent, headerLines: new Set([...range.getClientRects()].map((r) => Math.round(r.top))).size
            }
          })()
        JS
      end
    end
    assert_equal false, facts["scrolls"]
    assert_empty facts["split"], "a name is broken across two lines: #{facts['split']}"
    assert_equal [ "CInt(Console.ReadLine())", "Console.WriteLine(\"Livello \" & x)", "livello = quota \\ 100" ], facts["texts"], "the text, and so its copy, is as written"
    assert_operator facts["wbrs"], :>=, 4
    assert_equal [ "N.", 1 ], [ facts["header"], facts["headerLines"] ]
  end

  # D-410: the shot of a writing task is «Scrivi tu» as the student's topic page draws it, not the practice question page: the task once (the prompt's stem and the
  # instance's are the same text), its answer format and the word range, the empty box and «Consegna»; no «Non lo so», no «Come si risponde».
  test "a writing task is pictured as Scrivi tu draws it: the task once with its plan as a list, the answer format and the range, no Non lo so and no Come si risponde" do
    stem = "Racconta come hai risolto l'equazione.\n\n1. Che cosa hai fatto prima.\n2. Che cosa dopo.\n3. Come hai verificato."
    rubric = { points: [ { id: "steps", weight: 2, expected_it: "Nomina i passaggi." }, { id: "check", weight: 1, expected_it: "Nomina la verifica." } ], threshold: 0.6,
               model_answer_it: "Un testo che nomina i passaggi e la verifica." }
    revision = revision_with("short_answer", body: { kind: "short_answer", prompt: { stem_it: stem }, answer_format_it: "Scrivi al passato prossimo e usa «prima» e «poi».",
                                                     words_min: 20, words_max: 60, rubric: rubric, teacher_notes_it: "Guarda i tempi." },
                                             instances: [ [ { stem_it: stem }, rubric, [], { model_answer_it: rubric[:model_answer_it] } ] ])
    row = draw(revision)
    assert_equal "passed", row.status, dump(row)
    assert_empty row.result["errors"], dump(row)
    facts = Validation::ChromeRunner.session do |session|
      session.context do |ctx|
        open_host(ctx, revision).evaluate(<<~JS)
          (() => {
            const text = document.body.innerText
            return {
              text: text,
              stems: text.split("Racconta come hai risolto").length - 1,
              items: [...document.querySelectorAll("#item-box ol li")].map((li) => li.textContent),
              format: document.querySelector("#item-box .answer-format")?.textContent,
              range: document.querySelector("#item-box .writing-range")?.textContent,
              buttons: [...document.querySelectorAll("button")].map((b) => b.textContent.trim()),
              box: document.querySelectorAll("textarea").length,
              raw: text.includes("1. Che cosa")
            }
          })()
        JS
      end
    end
    assert_equal 1, facts["stems"], "the task is drawn once, not as the prompt and again as the instance's own stem"
    assert_equal [ "Che cosa hai fatto prima.", "Che cosa dopo.", "Come hai verificato." ], facts["items"], "the plan is a list, drawn by the items' markup"
    assert_equal "Scrivi al passato prossimo e usa «prima» e «poi».", facts["format"]
    assert_equal "Da 20 a 60 parole.", facts["range"]
    assert_equal [ "Consegna" ], facts["buttons"]
    assert_equal 1, facts["box"]
    refute_includes facts["text"], "Non lo so"
    refute_includes facts["text"], "Come si risponde"
    assert_equal false, facts["raw"]
  end

  # D-445: a program task and the text it is about, drawn by the same partial.
  test "a program task about a text is pictured with the text above it, the range of lines and the box of a program" do
    rubric = { points: [ { id: "loop", weight: 2, expected_it: "Usa un ciclo." }, { id: "print", weight: 1, expected_it: "Stampa." } ], threshold: 0.6, model_answer_it: "for i in range(3):\n    print(i)" }
    revision = revision_with("short_answer", body: { kind: "short_answer", prompt: { stem_it: "Scrivi il programma del negozio." }, passage_it: "Un negozio vende **pane**.\n\nOgni sera conta i pezzi.",
                                                     lines_min: 4, lines_max: 12, rubric: rubric, teacher_notes_it: "Guarda i rientri." },
                                             instances: [ [ { stem_it: "Scrivi il programma del negozio." }, rubric, [], { model_answer_it: rubric[:model_answer_it] } ] ])
    row = draw(revision)
    assert_equal "passed", row.status, dump(row)
    facts = Validation::ChromeRunner.session do |session|
      session.context do |ctx|
        open_host(ctx, revision).evaluate(<<~JS)
          (() => ({
            order: [...document.querySelectorAll("#item-box .passage, #item-box .writing-stem")].map((n) => n.className),
            paragraphs: document.querySelectorAll("#item-box .passage p").length, bold: document.querySelector("#item-box .passage strong")?.textContent,
            range: document.querySelector(".writing-range").textContent, font: getComputedStyle(document.querySelector("textarea")).fontFamily,
            count: document.querySelector(".writing-meta").textContent
          }))()
        JS
      end
    end
    assert_equal [ %w[passage writing-stem], 2, "pane" ], facts.values_at("order", "paragraphs", "bold")
    assert_equal "Da 4 a 12 righe. Le righe vuote non contano.", facts["range"]
    assert_match(/monospace/, facts["font"])
    assert_match(/\A0 righe/, facts["count"])
  end

  test "an instance that runs out of the phone's width is reported, the others are not, and every instance is still pictured" do
    long = (1..40).map { |n| "x_{#{n}}" }.join("+")
    options = (1..4).map { |n| { id: "o#{n}", text: "Risposta #{n}" } }
    revision = revision_with("choice", instances: [
      [ { options: options }, "o1", [] ],
      # a formula in the line that says how to answer: no scroll box of its own, so it widens the page
      [ { options: options, answer_format_it: "Scrivi la somma $#{long}$." }, "o2", [] ]
    ])
    row = draw(revision)
    assert_equal "failed", row.status, dump(row)
    overflow = row.result["errors"].select { |e| e["code"] == "E-ITEM-OVERFLOW" }
    assert_equal [ 2 ], overflow.map { |e| e["instance"] }.uniq, dump(row)
    puts dump(row) if ENV["BANCO_SHOT_DIR"]
    assert_equal [ 1, 2 ], row.shots.map { |s| s["instance"] }
    assert row.shots.all? { |s| LessonShots.exist?(s["sha256"]) }
  end

  # D-393: KaTeX draws parts of a formula past its last glyph (mhchem's invisible \rlap{\phantom{X}} after every subscript, the negative margin of a root's
  # index); in the scrolling box of an inline formula that was scrollable width, so a short formula drew a scrollbar of its own and E-ITEM-OVERFLOW.
  test "a short inline formula, chemistry or a root, draws no scroll box of its own at 390 px, a long one scrolls inside its box and the page stays as wide as the phone" do
    short = "Bilancia $\\ce{Fe(OH)3}$, $\\ce{Cu(OH)2}$ e $\\ce{H2SO4}$, poi calcola $\\sqrt[4]{\\square}$."
    long = "Scrivi $\\ce{#{(1..14).map { |n| "Fe(OH)#{n}" }.join(' + ')}}$ per intero."
    revision = revision_with("number", body: { kind: "practice_item", hints_it: [ "Primo aiuto." ] },
                                       instances: [ [ { stem_it: short }, "7", [] ], [ { stem_it: long }, "7", [] ] ])
    probe = <<~JS
      (() => {
        const boxes = [...document.querySelectorAll(".item .math")].map((box) => ({ text: box.textContent.slice(0, 24), scroll: box.scrollWidth, client: box.clientWidth }))
        return { boxes: boxes, page: document.documentElement.scrollWidth, window: window.innerWidth, katex: document.querySelectorAll(".item .katex").length }
      })()
    JS
    facts = Validation::ChromeRunner.session do |session|
      session.context do |ctx|
        [ 1, 2 ].map { |number| open_host(ctx, revision, number).evaluate(probe) }
      end
    end
    shorts, longs = facts
    assert_equal 4, shorts["katex"], "the four formulas are drawn (mhchem loaded): #{shorts}"
    assert_equal 4, shorts["boxes"].size, shorts.to_s
    shorts["boxes"].each { |box| assert_operator box["scroll"], :<=, box["client"], "a short formula makes its own scroll box: #{box}" }
    assert_operator shorts["page"], :<=, 390
    assert_equal 1, longs["boxes"].size, longs.to_s
    assert_operator longs["boxes"].first["scroll"], :>, longs["boxes"].first["client"], "a formula longer than the line scrolls inside its own box"
    assert_operator longs["page"], :<=, 390, "and never widens the page"
    # the shots say the same: no finding on the short instance, only the long one is reported (it really scrolls)
    row = draw(revision)
    assert_equal [ 2 ], row.result["errors"].select { |e| e["code"] == "E-ITEM-OVERFLOW" }.map { |e| e["instance"] }.uniq, dump(row)
  end

  test "a figure that does not draw is reported" do
    broken = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"><path d="M0 0L10 10"'
    revision = revision_with("choice", files: { "assets/broken.svg" => broken }, instances: [
      [ { options: (1..4).map { |n| { id: "o#{n}", text: "Risposta #{n}" } }, figure: { asset: "assets/broken.svg", alt_it: "Un disegno rotto." } }, "o1", [] ]
    ])
    row = draw(revision)
    assert_equal "failed", row.status, dump(row)
    assert_match(/a figure did not draw/, row.result["errors"].first["message"])
  end

  test "a revision with more instances than the cap is pictured to the cap and says so" do
    Validation::Rules.with(item_render: { max_instances: 2 }) do
      row = draw(@world[:revisions]["number"])
      assert_equal "passed", row.status, dump(row)
      assert_equal 2, row.shots.size
      assert_equal 5, row.result["instances_total"]
      assert_equal 2, row.result["instances"]
      assert_equal [ "note" ], row.result["errors"].map { |e| e["level"] }
    end
  end
end
