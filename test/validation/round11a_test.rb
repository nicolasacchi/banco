require "test_helper"
require_relative "../support/validation_fixtures"

# Round 11a (D-411): the validator and grader points, one test each.
class Round11aTest < ActiveSupport::TestCase
  F = ValidationFixtures

  def codes(result) = result.findings.map(&:code)

  def lint(text, role: :text, stem_max: nil)
    found = Validation::Findings.new
    Validation::Readability.lint(text, field: "/x", role: role, findings: found, stem_max: stem_max)
    found
  end

  test "an all-caps acronym inside a quotation passes, outside it still fails" do
    assert_empty lint("La sigla «ESO» indica la scuola.").select { |f| f.detail[:rule] == "all_caps" }
    assert_empty lint("Il testo dice «la ESO es obligatoria».").select { |f| f.detail[:rule] == "all_caps" }
    assert_equal [ "all_caps" ], lint("La sigla ESO indica la scuola.").map { |f| f.detail[:rule] }
  end

  test "the task text of a writing task may have 80 words, an instruction 60" do
    text = (%w[parola] * 70).join(" ") + "."
    assert_includes lint(text, role: :stem).map { |f| f.detail[:rule] }, "stem_length"
    assert_empty lint(text, role: :stem, stem_max: 80).select { |f| f.detail[:rule] == "stem_length" }
  end

  test "the numbers of a translation agree when a quotation's digits are the quote's own" do
    target = "Lee: «Tiene 14 años». Dice su edad."
    italian = "Leggi: «Tiene 14 años». Ha 14 anni."
    assert_empty Validation::Bilingual.shape_problems(target, italian).grep(/numbers/)
    assert_not_empty Validation::Bilingual.shape_problems("Tiene 14 años.", "Ha 15 anni.").grep(/numbers/)
  end

  test "a formula KaTeX cannot parse is E-MATH-PARSE, one it can draw is not" do
    found = Validation::Findings.new
    item = { "kind" => "practice_item", "prompt" => { "stem_it" => "Scrivi $\\ce{CH2#CH}$ e $\\ce{HC#CH}$ e $x^2$." } }
    Validation::MathCheck.call(item, [], found)
    assert_equal [ "E-MATH-PARSE" ], found.map(&:code)
    assert_match(/CH2#CH/, found.first.message)
  end

  test "an escaped dollar is text for E-MATH-PARSE, as the page reads it" do
    math = lambda do |stem|
      found = Validation::Findings.new
      Validation::MathCheck.call({ "kind" => "practice_item", "prompt" => { "stem_it" => stem } }, [], found)
      found
    end
    assert_empty math.call("Nel foglio usa \\$B\\$2>50 per la regola.").map(&:code)
    assert_equal [ "E-MATH-PARSE" ], math.call("Scrivi $\\frac{1}{2$.").map(&:code)
    assert_equal [ "x^2" ], Validation::MathCheck.formulas("Costa \\$5 e vale $x^2$.")
    assert_equal [ "\\frac{1}{2" ], Validation::MathCheck.formulas("Costa \\$5 e vale $\\frac{1}{2$.")
    assert_equal [ "a$b" ], Validation::MathCheck.formulas("Vale $a\\$b$.")
    assert_equal [], Validation::MathCheck.formulas("Due $$ soli e \\$ uno.")
    assert_equal [ "x" ], Validation::MathCheck.formulas("Poi \\$3 e $x$ e \\$4.")
  end

  test "a formula-only match of a bare chemical formula is not an instance in the lesson" do
    checks = Object.new.extend(Validation::TopicChecks)
    assert_not checks.send(:same_line?, "Scrivi $\\ce{OH}$.", "Che cos'è $\\ce{OH}$ in acqua?")
    assert checks.send(:same_line?, "Risolvi $2x+3=7$.", "Ora risolvi $2x + 3 = 7$ qui")
    assert_not checks.send(:name?, "\\ce{2h2+o2->2h2o}")
    assert checks.send(:name?, "\\ce{na+}")
  end

  test "an Italian function word key is an everyday word, a longer content word is not" do
    assert Validation::KeyWords.everyday?("che", "it")
    assert_not Validation::KeyWords.everyday?("personaggio", "it")
  end

  test "contractions: off reads a typed english answer as typed" do
    assert_equal "en", Grading::Closed::Contractions.option("english")
    assert_nil Grading::Closed::Contractions.option("english", "off")
    spec = Grading::Spec.from_hash("component" => "normalized_text", "subject" => "english", "answer" => "Yes, there is.", "contractions" => "off")
    assert_nil spec.contractions
    assert_equal "en", Grading::Spec.from_hash("component" => "normalized_text", "subject" => "english", "answer" => "x").contractions
  end

  test "a matching has n+1 right entries or n, never fewer or more" do
    item = lambda do |left, right|
      answer = left.to_h { |i| [ "l#{i}", "r#{i}" ] }
      inst = { "display" => { "stem_it" => "Abbina.", "left" => left.map { |i| { "id" => "l#{i}", "text" => "sinistra #{i}" } }, "right" => right.map { |i| { "id" => "r#{i}", "text" => "destra #{i}" } } },
               "answer" => answer, "errors" => [ { "code" => "swap", "value" => answer.to_a.reverse.to_h } ],
               "solution" => { "steps" => [ { "text_it" => "Abbina." } ], "final" => "fatto" } }
      F.static_item("component" => "matching", "instances" => [ inst, inst.merge("display" => inst["display"].merge("stem_it" => "Abbina ancora.")) ],
                    "error_catalogue" => [ { "code" => "swap", "description_it" => "Scambio.", "message_it" => "Controlla.", "implicates" => [] } ], "tests" => { "must_accept" => [], "must_reject" => [], "blank" => "invalid" })
    end
    run = ->(l, r) { Validation::ItemRunner.new(files: F.files_for(item.call(l, r)), context: F.context).call }
    assert_not_includes codes(run.call([ 1, 2, 3, 4 ], [ 1, 2, 3, 4 ])), "E-MATCHING-SIZE"
    assert_not_includes codes(run.call([ 1, 2, 3, 4 ], [ 1, 2, 3, 4, 5 ])), "E-MATCHING-SIZE"
    assert_includes codes(run.call([ 1, 2, 3, 4 ], [ 1, 2, 3, 4, 5, 6 ])), "E-MATCHING-SIZE"
    assert_includes codes(run.call([ 1, 2, 3, 4, 5 ], [ 1, 2, 3, 4 ])), "E-MATCHING-SIZE"
  end

  test "the course schema takes 20 notes" do
    doc = { "schema" => "banco.course/1", "schema_version" => 1, "subject" => "math", "notes_it" => Array.new(20) { "Nota." }, "skills" => [], "topics" => [] }
    assert_empty Banco::Schemas.validate("course", doc).select { |e| e.to_s.include?("notes_it") }
  end

  test "an instance stem that repeats the prompt stem is served once, a different one stays" do
    part = Items::Part.new(subject: Struct.new(:key).new("law")).method(:call)
    body = { "prompt" => { "stem_it" => "Abbina ogni ente alla sua funzione." }, "component" => "matching" }
    repeated = part.call(body, "matching", { "stem_it" => "  Abbina ogni ente  alla sua funzione. " })
    assert_nil repeated[:instance_stem_it]
    assert_equal "Abbina ogni ente alla sua funzione.", repeated[:stem_it]
    own = part.call(body, "matching", { "stem_it" => "Caso 2: abbina." })
    assert_equal "Caso 2: abbina.", own[:instance_stem_it]
  end

  test "W-STEM-REPEATED warns on a new item that repeats its prompt stem" do
    doc = F.static_item("prompt" => { "stem_it" => "Quanto vale x?" }, "instances" => [ F.number_instance(1, 3, stem: " Quanto  vale x? "), F.number_instance(2, 5, stem: "Quanto vale x?") ])
    assert_includes Validation::ItemRunner.new(files: F.files_for(doc), context: F.context).call.findings.map(&:code), "W-STEM-REPEATED"
  end

  # E-SOLUTION-IN-DISPLAY with a table (D-411 point 10): the solution's final alone is not looked for in a table cell (in a table-reading item the key is a cell by
  # design); the key itself still is, and the final still is anywhere else the student reads.
  def leak_findings(display, answer, final, prompt: nil)
    unit = Validation::Units::Unit.new(path: "", skill: F::SKILL, component: "number", body: { "kind" => "diagnosis_item", "prompt" => prompt }.compact, generator: false, instances: [])
    inst = { "display" => display, "answer" => answer, "errors" => [], "solution" => { "steps" => [ { "text_it" => "Leggi la riga." } ], "final" => final } }
    Validation::InstanceChecks.new(unit, context: F.context).call(inst, label: "/instances/0").select { |f| f.code == "E-SOLUTION-IN-DISPLAY" }
  end

  TABLE = { "header" => [ "Voce", "Costo" ], "rows" => [ [ "Libro", "12 euro" ], [ "Penna", "2 euro" ] ] }.freeze

  test "the final alone in a table cell of the display or of the prompt is no leak, the same text in the stem is" do
    assert_empty leak_findings({ "stem_it" => "Quanto costa il libro?", "table" => TABLE }, "12", "12 euro")
    assert_empty leak_findings({ "stem_it" => "Quanto costa il libro?" }, "12", "12 euro", prompt: { "stem_it" => "Leggi.", "table" => TABLE })
    got = leak_findings({ "stem_it" => "Quanto costa il libro?", "context_it" => "Il libro costa 12 euro.", "table" => TABLE }, "12", "12 euro")
    assert_equal [ "/instances/0/display/context_it" ], got.map(&:field)
  end

  test "the key itself in a table cell is still a leak" do
    got = leak_findings({ "stem_it" => "Quanto costa il libro?", "table" => { "header" => [ "Voce", "Costo" ], "rows" => [ [ "Libro", "125" ], [ "Penna", "2" ] ] } }, "125", "125 euro")
    assert_equal 1, got.size
    assert_match(%r{/display/table/}, got.first.field)
  end
end
