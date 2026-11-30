require "test_helper"
require "minitest/mock"
require_relative "../support/lesson2_fixtures"
require_relative "../support/lesson_checks_wave2_world"
require_relative "../support/validation_fixtures"

# Round 12a (D-413): the grader, validator and tooling points of waves 7 to 9, one test each (the API side is test/integration/round12a_api_test.rb).
class Round12aTest < ActiveSupport::TestCase
  include LessonChecksWave2World
  F = Lesson2Fixtures

  def grade_text(raw, answer: "=INDIRETTO(C2)", **item)
    spec = Grading::Spec.from_hash({ "component" => "normalized_text", "subject" => "computer_science", "skill" => "computer_science.spreadsheet", "answer" => answer }.merge(item))
    Grading::Closed.grade(spec, raw)
  end

  def run_check(check, subject: "computer_science", path: "/cards/1/blocks/0")
    findings = Validation::Findings.new
    ctx = Lessons::Blocks::Context.new(subject: subject, findings: findings)
    ctx.at(path, 7) { Lessons::Blocks::Check.check(check, ctx) }
    findings.map { |f| [ f.code, f.field ] }
  end

  # ---- 1. the spreadsheet formula option -----------------------------------------------------------------------

  test "formula sheet: spaces outside the literals, the case and a leading = are nothing; a literal and a trailing ; or . are not" do
    assert_equal "correct", grade_text("= INDIRETTO ( C2 )", formula: "sheet").verdict
    assert_equal "correct", grade_text("indiretto(c2 )", formula: "sheet").verdict
    assert_equal "wrong", grade_text("=INDIRETTO(C2);", formula: "sheet").verdict, "a trailing ; is refused"
    assert_equal "wrong", grade_text("=INDIRETTO(C2).", formula: "sheet").verdict
    cat = { answer: "=A2&\" \"&B2", formula: "sheet" }
    assert_equal "correct", grade_text("=A2 & \" \" & B2", **cat).verdict
    assert_equal "wrong", grade_text("=A2&\"  \"&B2", **cat).verdict, "two spaces in a literal are another result"
    assert_equal "wrong", grade_text("=A2&\"\"&B2", **cat).verdict
    se = { answer: "=SE(A1>5;\"Sì\";\"No\")", formula: "sheet" }
    assert_equal "wrong", grade_text("=se(a1>5;\"sì\";\"No\")", **se).verdict, "a literal keeps its case"
    assert_equal "correct", grade_text("=se(a1>5;\"Sì\";\"No\")", **se).verdict
    assert_equal "wrong", grade_text("=SE(A1>5;\"Si\";\"No\")", **se).verdict, "no accent reading inside a formula"
  end

  test "formula sheet is off unless asked: the same text is graded as a text" do
    assert_equal "wrong", grade_text("=INDIRETTO ( C2 )").verdict
    assert_equal "correct", grade_text("=INDIRETTO(C2).").verdict, "a final full stop is ignored in a plain text answer"
    assert_nil Grading::Spec.from_hash("component" => "normalized_text", "answer" => "x", "formula" => "other").formula
    assert_nil Grading::Spec.from_hash("component" => "number", "answer" => "1", "formula" => "sheet").formula, "normalized_text only"
  end

  test "formula sheet: a declared error value is read the same way, an accepted formula needs no leading =" do
    item = { answer: "=SOMMA(A1:A3)", accept: [ "SUM(A1:A3)" ], errors: [ { "code" => "range_short", "value" => "=SOMMA(A1:A2)" } ], formula: "sheet" }
    graded = grade_text("= somma ( a1:a2 )", **item)
    assert_equal [ "typical_error", [ "range_short" ] ], [ graded.verdict, graded.error_codes ]
    right = grade_text("sum ( A1:A3 )", **item)
    assert_equal [ "correct", "accept" ], [ right.verdict, right.matched[:kind] ]
    assert_equal "invalid", grade_text("=", **item).verdict
  end

  def formula_item(accept:, wrong:, formula: "sheet")
    inst = ->(stem, key) { { "display" => { "stem_it" => stem }, "answer" => key, "errors" => [ { "code" => "sign_error", "value" => wrong } ], "accept" => accept,
                             "solution" => { "steps" => [ { "text_it" => "Leggi la cella." } ], "final" => key } } }
    ValidationFixtures.static_item({ "component" => "normalized_text", "formula" => formula, "instances" => [ inst.("Scrivi la formula per la prima cella.", "=INDIRETTO(C2)"), inst.("Scrivi la formula per la seconda cella.", "=INDIRETTO(D2)") ],
                                     "tests" => { "must_accept" => [ "= INDIRETTO ( C2 )" ], "must_reject" => [ "=INDIRETTO(C2);" ], "blank" => "invalid" } })
  end

  test "an item with formula sheet is validated and graded as a formula: the spacings need no accept entry, E-ACCEPT-IS-ERROR compares formulas" do
    quiet = Validation::ItemRunner.new(files: ValidationFixtures.files_for(formula_item(accept: [], wrong: "=INDIRETTO(C3)")), context: ValidationFixtures.context).call
    assert_equal "passed", quiet.status, quiet.findings.map(&:to_h).inspect
    unit = Validation::Units.of(formula_item(accept: [], wrong: "x")).first
    spec = Validation::Units.spec_for(unit, "computer_science", { "answer" => "=INDIRETTO(C2)" })
    assert_equal "sheet", spec.formula
    assert_equal "correct", Grading.grade_spec(spec, "indiretto( c2 )").verdict

    clash = lambda do |formula|
      item = formula_item(accept: [ "=INDIRETTO( C2 )" ], wrong: "=indiretto(c2)", formula: formula)
      Validation::ItemRunner.new(files: ValidationFixtures.files_for(item.compact), context: ValidationFixtures.context).call.findings.map(&:code)
    end
    assert_includes clash.call("sheet"), "E-ACCEPT-IS-ERROR", "the same formula once the spaces and the case are taken out"
    assert_not_includes clash.call(nil), "E-ACCEPT-IS-ERROR", "as plain texts the spaces make them two answers"
  end

  test "formula sheet in a lesson check: graded by Lessons::Checks, the comma twin of an accepted text is not added" do
    check = { "component" => "normalized_text", "prompt_it" => "Scrivi la formula.", "answer" => "=SOMMA(A1;A3)", "formula" => "sheet",
              "accept" => [ "=SOMMA(A1:A3)" ], "errors" => [ { "answer" => "=SOMMA(A1;A2)", "code" => "range", "message_it" => "Manca A3." } ] }
    assert Lessons::Checks.grade(check, "= SOMMA ( A1 ; A3 )", {}, subject: "computer_science").right?
    assert Lessons::Checks.grade(check, "=somma(a1:a3)", {}, subject: "computer_science").right?
    assert Lessons::Checks.grade(check, "=SOMMA(A1;A3);", {}, subject: "computer_science").wrong?
    assert_equal "range", Lessons::Checks.grade(check, "=SOMMA( A1 ; A2 )", {}, subject: "computer_science").code
    comma = check.merge("answer" => "=A1*1,5", "accept" => nil, "errors" => [])
    assert_equal [ "=A1*1,5" ], [ comma["answer"] ]
    assert_nil Lessons::Checks.accept_of(comma)&.first, "no comma twin (a comma in a formula is the decimal mark)"
  end

  test "formula sheet in a lesson check: an error equal to the key or to an accepted formula after the spaces are taken out is refused" do
    check = { "type" => "check", "n" => 1, "component" => "normalized_text", "prompt_it" => "Scrivi la formula.", "answer" => "=INDIRETTO(C2)", "formula" => "sheet",
              "errors" => [ { "answer" => "= indiretto( C2 )", "code" => "x", "message_it" => "No." } ] }
    assert_includes run_check(check), [ "E-LESSON-CHECK", "/cards/1/blocks/0/errors/0/answer" ]
    assert_empty run_check(check.merge("formula" => nil).compact).select { |code, _| code == "E-LESSON-CHECK" }
    accepted = check.merge("errors" => [ { "answer" => "=INDIRETTO(c2)", "code" => "x", "message_it" => "No." } ], "accept" => [ "= INDIRETTO(C2)" ])
    assert_includes run_check(accepted).map(&:first), "E-ACCEPT-IS-ERROR"
  end

  test "formula sheet is a lesson option of normalized_text that the schema reads and the student never gets" do
    md = F.read("base.md")
    assert_includes Lessons::Types.data.fetch("check_options").keys, "formula"
    assert_empty Lessons::Types.held_back_options({ "component" => "normalized_text", "formula" => "sheet" })
    served = Lessons::StudentBody.block({ "type" => "check", "n" => 1, "component" => "normalized_text", "prompt_it" => "Scrivi.", "answer" => "=A1", "formula" => "sheet" }, "computer_science", "s")
    assert_nil served["formula"]
    assert_nil served["answer"]
    assert_includes md, "schema: banco.lesson/2"
  end

  test "an item's formula option is in the item schema, at the root and in a sub item" do
    schema = JSON.parse(Rails.root.join("config/banco/schemas/item.json").read)
    assert_equal [ "sheet" ], schema.dig("properties", "formula", "enum")
    sub = schema.dig("$defs", "sub_item", "properties") || schema["$defs"].values.find { |d| d.is_a?(Hash) && d.dig("properties", "contractions") && d.dig("properties", "id") }["properties"]
    assert_equal [ "sheet" ], sub.dig("formula", "enum")
    assert_includes Validation::Units::SPEC_KEYS, "formula"
    assert_includes Teacher::GradingVectors::BODY_FIELDS, "formula"
  end

  # ---- 12. amounts in words ---------------------------------------------------------------------------------------

  test "format amount_words: spaces around the slash and a leading or trailing euro are nothing; it is opt-in and the rest is graded as any text" do
    item = { answer: "milletrecentodiciotto/00", format: "amount_words", subject: "business" }
    [ "milletrecentodiciotto / 00", "milletrecentodiciotto/ 00", "euro milletrecentodiciotto/00", "milletrecentodiciotto/00euro", "Milletrecentodiciotto /00 Euro." ].each do |raw|
      assert_equal "correct", grade_text(raw, **item).verdict, raw
    end
    assert_equal "wrong", grade_text("milletrecentodiciotto/50", **item).verdict
    assert_equal "wrong", grade_text("mille euro trecentodiciotto/00", **item).verdict
    assert_equal "wrong", grade_text("milletrecentodiciotto / 00", answer: "milletrecentodiciotto/00", subject: "business").verdict, "off unless asked"
    assert_nil Grading::Spec.from_hash("component" => "normalized_text", "answer" => "x", "format" => "other").format
    assert_nil Grading::Spec.from_hash("component" => "number", "answer" => "1", "format" => "amount_words").format
    assert Grading::Closed::Text.same_answer?("a / 00 euro", "a/00", format: "amount_words")
    assert_not Grading::Closed::Text.same_answer?("a / 00 euro", "a/00")
  end

  test "format amount_words in a lesson check and an item: graded, validated as the grader reads it, in the schemas, never served" do
    check = { "component" => "normalized_text", "prompt_it" => "Scrivi l'importo in lettere.", "answer" => "duecento/00", "format" => "amount_words",
              "errors" => [ { "answer" => "duecento / 50", "code" => "cents", "message_it" => "Sono 00 centesimi." } ] }
    assert Lessons::Checks.grade(check, "euro duecento / 00", {}, subject: "business").right?
    assert_equal "cents", Lessons::Checks.grade(check, "duecento/50 euro", {}, subject: "business").code
    clash = check.merge("accept" => [ "duecento /50 euro" ])
    assert_includes run_check(clash, subject: "business").map(&:first), "E-ACCEPT-IS-ERROR"
    assert_not_includes run_check(clash.merge("format" => nil).compact, subject: "business").map(&:first), "E-ACCEPT-IS-ERROR"
    assert_empty Lessons::Types.held_back_options(check)
    assert_nil Lessons::StudentBody.block(check.merge("type" => "check", "n" => 1), "business", "s")["format"]
    assert_equal [ "amount_words" ], JSON.parse(Rails.root.join("config/banco/schemas/item.json").read).dig("properties", "format", "enum")
    assert_includes Validation::Units::SPEC_KEYS, "format"
    assert_includes Teacher::GradingVectors::BODY_FIELDS, "format"
  end

  # ---- 2. accept on span_select and select checks ----------------------------------------------------------------

  SPAN = { "component" => "span_select", "prompt_it" => "Tocca la frase temporale.", "text_it" => "Ti scrivo quando il film finisce",
           "spans" => [ { "id" => "s1", "text_it" => "Ti scrivo" }, { "id" => "s2", "text_it" => "quando" }, { "id" => "s3", "text_it" => "il film finisce" } ],
           "answer" => %w[s2 s3], "accept" => [ %w[s1 s2 s3] ],
           "errors" => [ { "answer" => %w[s1], "code" => "it_subject_for_predicate", "message_it" => "Quella è la principale." } ] }.freeze

  test "span_select with accept: the key set and every accepted set are right, in any order; a subset is not; an error still fires" do
    map = Lessons::Checks.id_map(SPAN, "x")
    assert Lessons::Checks.grade(SPAN, %w[s3 s2], map).right?
    assert Lessons::Checks.grade(SPAN, %w[s3 s1 s2], map).right?, "the whole clause is right too"
    assert Lessons::Checks.grade(SPAN, %w[s2], map).wrong?
    assert Lessons::Checks.grade(SPAN, %w[s1 s2], map).wrong?
    assert_equal "it_subject_for_predicate", Lessons::Checks.grade(SPAN, %w[s1], map).code
    plain = SPAN.except("accept")
    assert Lessons::Checks.grade(plain, %w[s3 s1 s2], map).wrong?, "without accept the whole clause was wrong"
  end

  test "span_select accept is validated: ids that exist, no repeat of the answer, no error among them, served never" do
    assert_empty run_check(SPAN, subject: "italian")
    assert_includes run_check(SPAN.merge("accept" => [ %w[s1 s9] ]), subject: "italian"), [ "E-LESSON-CHECK", "/cards/1/blocks/0/accept/0" ]
    assert_includes run_check(SPAN.merge("accept" => [ %w[s3 s2] ]), subject: "italian"), [ "E-LESSON-CHECK", "/cards/1/blocks/0/accept/0" ]
    assert_includes run_check(SPAN.merge("accept" => [ %w[s1 s2 s3], %w[s3 s2 s1] ]), subject: "italian"), [ "E-LESSON-CHECK", "/cards/1/blocks/0/accept/1" ]
    assert_includes run_check(SPAN.merge("accept" => [ %w[s1] ]), subject: "italian"), [ "E-ACCEPT-IS-ERROR", "/cards/1/blocks/0/accept/0" ]
    served = Lessons::StudentBody.block(SPAN.merge("type" => "check", "n" => 1), "italian", "s")
    assert_nil served["accept"]
  end

  test "span_select and select take accept in the lesson schema, at most six sets" do
    schema = JSON.parse(Rails.root.join("config/banco/schemas/lesson.json").read).fetch("$defs")
    %w[check_span_select check_select].each do |name|
      accept = schema.dig(name, "properties", "accept")
      assert_equal [ "array", 6 ], [ accept["type"], accept["maxItems"] ], name
      assert_equal "array", accept.dig("items", "type"), name
    end
  end

  test "select with accept: a part and the whole it belongs to are both right" do
    with_fake do
      check = select_check(answer: %w[n2]).merge("accept" => [ %w[n2 n3] ])
      map = Lessons::Checks.id_map(check, "x")
      assert Lessons::Checks.grade(check, %w[t2], map).right?
      assert Lessons::Checks.grade(check, %w[t3 t2], map).right?
      assert Lessons::Checks.grade(check, %w[t3], map).wrong?
      assert_empty run_check(check, subject: "biology")
      assert_includes run_check(check.merge("accept" => [ %w[n2 n9] ]), subject: "biology"), [ "E-LESSON-CHECK", "/cards/1/blocks/0/accept/0" ]
      assert_includes run_check(check.merge("accept" => [ %w[n1] ]), subject: "biology").map(&:first), "E-ACCEPT-IS-ERROR"
    end
  end

  def with_fake(&) = Lessons::Diagrams.stub(:module_for, ->(type) { type == "network" ? FakeFigure : nil }, &)

  # ---- 4. word counts ----------------------------------------------------------------------------------------------

  def base_body = F.check(F.read("base.md")).parsed.body

  test "the word report is always there: the core and extra totals with their caps, every card and every counted block" do
    body = base_body
    report = Lessons::WordReport.call(body)
    assert_equal body.dig("words", "core"), report.dig("core", "words")
    assert_equal body.dig("words", "extra"), report.dig("extra", "words")
    assert_equal [ 500, 1000 ], [ report.dig("core", "max"), report.dig("extra", "max") ]
    assert_equal body["cards"].size, report["cards"].size
    assert_equal report.dig("core", "words"), report["cards"].reject { |c| c["level"] == "extra" }.sum { |c| c["words"] }
    card = report["cards"].first
    assert_equal [ 90, Lessons::Blocks.prose_words(body["cards"].first) ], [ card["max"], card["words"] ]
    assert_equal card["words"], card["blocks"].sum { |b| b["words"] } + card["title_words"]
    assert_includes report["counted"], "cases text_it"
    assert_includes report["counted"], "Never counted"
  end

  test "a cases block's text_it counts, and the why_it of a Prova tu exercise does not" do
    body = Marshal.load(Marshal.dump(base_body))
    idea = body["cards"].find { |c| c["role"] == "idea" }
    before = Lessons::WordReport.call(body)["cards"].find { |c| c["n"] == idea["n"] }["words"]
    idea["blocks"] << { "n" => 99, "type" => "cases", "cases" => [ { "label_it" => "A", "text_it" => "uno due tre quattro cinque" }, { "label_it" => "B", "text_it" => "sei sette" } ] }
    row = Lessons::WordReport.call(body)["cards"].find { |c| c["n"] == idea["n"] }
    assert_equal before + 7, row["words"]
    assert_equal({ "n" => idea["blocks"].size, "type" => "cases", "words" => 7 }, row["blocks"].last)
    try_card = body["cards"].find { |c| c["role"] == "try" }
    total = Lessons::WordReport.call(body).dig("core", "words")
    try_card["blocks"].first["exercises"].first["why_it"] = (%w[parola] * 30).join(" ")
    assert_equal total, Lessons::WordReport.call(body).dig("core", "words"), "the Prova tu texts are outside the count"
  end

  test "a bilingual lesson's report counts the target language, as the validator does" do
    body = { "schema" => "banco.lesson/2", "subject" => "english", "bilingual" => true,
             "cards" => [ { "n" => 1, "id" => "c1", "role" => "idea", "level" => "core", "title_it" => "Titolo", "title_en" => "Title",
                            "blocks" => [ { "type" => "text", "text_it" => "uno due tre", "text_en" => "one two", "tr" => {} } ] } ] }
    assert_equal 2 + 1, Lessons::WordReport.call(body).dig("core", "words")
  end

  # ---- 5. acronyms ---------------------------------------------------------------------------------------------

  def caps_words(text)
    found = Validation::Findings.new
    Validation::Readability.lint(text, field: "/x", role: :text, findings: found)
    found.select { |f| f.detail[:rule] == "all_caps" }.map { |f| f.detail[:word] }
  end

  test "the standard acronyms of the subjects are not shouting; an unknown word in capitals still is" do
    %w[IUPAC DNA RNA ATP PIL UE BCE ONU IVA CPU RAM HTML IRPEF SQL URSS].each do |word|
      assert_empty caps_words("La sigla #{word} indica una cosa."), word
    end
    assert_equal [ "ATTENZIONE" ], caps_words("Leggi con ATTENZIONE la sigla IUPAC.")
  end

  test "the allowlist has no repeat and only capitals" do
    list = Validation::Rules.list(:readability, :caps_allowlist)
    assert_equal list.uniq, list
    assert_empty list.reject { |w| w == w.upcase && w.match?(/\A\p{Lu}+\z/) }
  end

  # ---- 6. the step label ---------------------------------------------------------------------------------------

  test "the chemistry step classify has a label that fits every sorting step" do
    steps = Lessons::Palette.step_tags("chemistry")
    assert_equal "Classifica", steps.fetch("classify")["label_it"]
    assert_no_match(/composto/, steps.fetch("classify")["label_it"])
    assert_includes File.read(Rails.root.join("briefs/lesson-chemistry.md")), "`classify` (Classifica"
  end

  # ---- 7. one-based places -------------------------------------------------------------------------------------

  test "a finding says its place with the numbers of the grade commands, and keeps the pointer in its field" do
    finding = Validation::Finding.new(code: "E-CARD-WORDS", field: "/cards/6/blocks/1", message: "a callout has 45 words (at most 40)", detail: {})
    assert_equal "card 7, block 2", finding.place
    assert_equal "card 7, block 2: a callout has 45 words (at most 40)", finding.text
    assert_equal [ "/cards/6/blocks/1", "card 7, block 2", "card 7, block 2: a callout has 45 words (at most 40)" ], finding.to_h.values_at(:field, :place, :message)
    assert_equal "a callout has 45 words (at most 40)", finding.message
    item = Validation::Finding.new(code: "E-ANSWER-NOT-IN-OPTIONS", field: "/instances/6/display/options/0", message: "x", detail: {})
    assert_equal "instance 7, option 1", item.place
    plain = Validation::Finding.new(code: "E-LESSON-PARSE", field: "/lesson.md", message: "x", detail: {})
    assert_nil plain.place
    assert_equal "x", plain.text
    assert_not plain.to_h.key?(:place)
  end

  # ---- 8. the mistakes card ----------------------------------------------------------------------------------------

  def card_findings(role, count)
    findings = Validation::Findings.new
    parsed = F.check(F.read("base.md")).parsed
    body = Marshal.load(Marshal.dump(parsed.body))
    card = body["cards"].find { |c| c["role"] == role }
    template = role == "mistakes" ? card["blocks"].first : { "type" => "callout", "n" => 1, "text_it" => "Un avviso breve.", "kind" => "tip", "line" => 1 }
    card["blocks"] = Array.new(count) { |i| template.merge("n" => i + 1) }
    parsed.body = body
    Validation::Lesson2Checks::Run.new(parsed, "math", F.context("math"), findings).call
    findings.select { |f| f.code == "E-CARD-BLOCKS" }
  end

  test "the mistakes card holds up to 8 mistake blocks, as the lesson brief says; no other card holds more than 6" do
    assert_empty card_findings("mistakes", 8)
    assert_empty card_findings("mistakes", 6)
    over = card_findings("mistakes", 9)
    assert_equal 1, over.size
    assert_match(/9 blocks \(1 to 8\)/, over.first.message)
    assert_empty card_findings("idea", 6)
    assert_match(/7 blocks \(1 to 6\)/, card_findings("idea", 7).first.message)
  end

  test "a mistakes card of eight blocks passes the schema of lesson/2" do
    md = F.read("base.md")
    mistake = md[/^::: mistake\n.*?^:::\n/m]
    eight = md.sub(/(## Errori da evitare \{mistakes\}\n\n).*?(\n## Prova tu)/m) { "#{$1}#{(Array.new(8) { mistake }).join("\n")}#{$2}" }
    found = F.check(eight).findings
    assert_empty found.select { |f| %w[E-CARD-BLOCKS E-SCHEMA].include?(f.code) }.map(&:to_h)
  end
end
