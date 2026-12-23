require "test_helper"
require_relative "../support/validation_fixtures"
require_relative "../support/lesson2_fixtures"

# E-POSITION-IN-SHUFFLED (D-411): a solution, final, hint or message that names a row or an option of a list shuffled for the student by its place
# («la seconda opzione», «the last row», «la tercera respuesta»), in an item and in a lesson check. Conservative: prose with an ordinal is quiet.
class ShuffledPositionTest < ActiveSupport::TestCase
  F = ValidationFixtures
  L = Lesson2Fixtures
  CODE = "E-POSITION-IN-SHUFFLED".freeze
  SP = Validation::ShuffledPosition

  test "the code is an error of the ruby stage" do
    assert_equal({ "stage" => "ruby", "severity" => "error" }, Validation::Codes.all.fetch(CODE).slice("stage", "severity"))
  end

  # ---- the reader -----------------------------------------------------------------------------------------------------------------------

  test "an ordinal beside a row or an option noun fires, in Italian, English and Spanish" do
    [ "Guarda la prima opzione.", "Scegli la seconda risposta.", "Vale la terza alternativa.", "La quarta scelta è giusta.", "Metti la quinta voce in fondo.", "L'ultima opzione non va.", "Hai preso la prima opzione: rifai il conto.",
      "Look at the first option.", "The second answer is right.", "Choose the last answer.", "The third choice is wrong.", "Pick the fourth option.",
      "Mira la primera opción.", "La segunda respuesta es correcta.", "Elige la tercera alternativa.", "La última opción no sirve." ].each do |text|
      assert SP.find(text, kind: :choice), text
    end
    [ "La quarta riga è giusta.", "Metti la quinta voce in fondo.", "The third column is wrong.", "Pick the fourth pair.", "Choose the last row.", "Elige la tercera fila.", "La última columna no sirve.", "Mira el primer ficha." ].each do |text|
      assert SP.find(text, kind: :matching), text
      assert SP.find(text, kind: :ordering), text
    end
    # a choice has options, not rows: its «riga» is a line of the text
    [ "La quarta riga è giusta.", "The third column is wrong.", "La última columna no sirve." ].each { |text| assert_nil SP.find(text, kind: :choice), text }
  end

  test "an ordinal with its article as the subject or as the answer fires for a choice and a matching" do
    [ "La prima è sbagliata perché manca il verbo.", "La seconda non è la regola.", "Il primo è corretto.", "È l'ultima.", "La risposta è la terza.",
      "The first one is wrong.", "The last is right.", "Choose the second one.", "The answer is the first.",
      "La primera es correcta.", "El último no sirve.", "Elige la segunda." ].each do |text|
      assert SP.find(text, kind: :choice), text
      assert SP.find(text, kind: :matching), text
    end
  end

  test "an ordering's «il primo» alone is the first of the answer and is left alone, an ordinal beside a row noun is not" do
    [ "Il primo è il passo che apre il discorso.", "L'ultima è la conclusione.", "The first one is the greeting.", "La primera es la fecha." ].each do |text|
      assert_nil SP.find(text, kind: :ordering), text
    end
    assert SP.find("Guarda la seconda riga.", kind: :ordering)
    assert SP.find("Vale la prima opzione.", kind: :ordering)
  end

  test "prose is quiet: a time, a war, a passage, a formula, a word that is not a row" do
    [ "La prima volta che il re parlò fu nel 1900.", "Nella prima guerra mondiale la Francia fu attaccata.", "La seconda guerra mondiale iniziò nel 1939.",
      "Prima di tutto, leggi la domanda.", "La prima frase del testo è un saluto.", "L'ultima riga della poesia rima con la prima.", "L'ultimo giorno di scuola.",
      "It was the first time she saw the sea.", "First, read the question; second, check the verb.", "The last word of the passage is a noun.", "At first it seems wrong.",
      "La seconda cosa da fare è rileggere.", "La prima parola della frase è un verbo.", "The first answer to a question is never a guess.".sub("first answer to", "first reply to") ].each do |text|
      assert_nil SP.find(text, kind: :choice), text
    end
  end

  test "a sentence noun counts only when the list holds sentences" do
    assert SP.find("La prima frase è quella giusta.", kind: :choice, sentences: true)
    assert_nil SP.find("La prima frase è quella giusta.", kind: :choice, sentences: false)
    assert SP.find("The second sentence is right.", kind: :ordering, sentences: true)
    assert_nil SP.find("The second sentence is right.", kind: :ordering, sentences: false)
    assert SP.find("La seconda opzione.", kind: :choice, sentences: false)
    assert SP.sentence_list?([ "She plays tennis on Fridays.", "He likes to read books." ])
    assert_not SP.sentence_list?([ "plays", "played", "playing" ])
  end

  # ---- an item ---------------------------------------------------------------------------------------------------------------------------

  def unit(component, body = {})
    Validation::Units::Unit.new(path: "", skill: F::SKILL, component: component, body: { "kind" => "diagnosis_item" }.merge(body), generator: false, instances: [])
  end

  def findings(component, display, solution: nil, hints: nil, body: {})
    inst = { "display" => display, "answer" => answer_for(component, display), "errors" => [], "solution" => solution || { "steps" => [ { "text_it" => "Ragiona." } ], "final" => "Fatto." } }
    inst["hints_it"] = hints if hints
    Validation::InstanceChecks.new(unit(component, body), context: F.context).call(inst, label: "/instances/0").select { |f| f.code == CODE }
  end

  def answer_for(component, display)
    case component
    when "choice" then display["options"].first["id"]
    when "ordering" then display["elements"].map { |e| e["id"] }
    else display["left"].zip(display["right"]).to_h { |l, r| [ l["id"], r["id"] ] }
    end
  end

  CHOICE = { "stem_it" => "Quale evento viene prima?", "options" => [ { "id" => "o1", "text" => "La prima guerra mondiale" }, { "id" => "o2", "text" => "La Resistenza" }, { "id" => "o3", "text" => "Il Risorgimento" } ] }.freeze
  ORDERING = { "stem_it" => "Ordina.", "elements" => [ { "id" => "e1", "text" => "Linea" }, { "id" => "e2", "text" => "Colonna" }, { "id" => "e3", "text" => "Cella" } ] }.freeze
  MATCHING = { "stem_it" => "Abbina.", "left" => [ { "id" => "l1", "text" => "Roma" }, { "id" => "l2", "text" => "Parigi" } ],
               "right" => [ { "id" => "r1", "text" => "Italia" }, { "id" => "r2", "text" => "Francia" }, { "id" => "r3", "text" => "Spagna" } ] }.freeze

  def final(text) = { "steps" => [ { "text_it" => "Ragiona." } ], "final" => text }
  def step(text) = { "steps" => [ { "text_it" => text } ], "final" => "Fatto." }

  test "an item's final, step and hint that name a place fire as an error, once each, at their own path" do
    assert_equal [ "/instances/0/solution/final" ], findings("choice", CHOICE, solution: final("Scegli la seconda opzione.")).map(&:field)
    assert_equal [ "/instances/0/solution/steps/0/text_it" ], findings("matching", MATCHING, solution: step("The last row is Spain.")).map(&:field)
    got = findings("ordering", ORDERING, hints: [ "Pensa.", "Guarda la tercera fila." ], body: { "kind" => "practice_item" })
    assert_equal [ "/instances/0/hints_it/1" ], got.map(&:field)
    assert_equal "error", got.first.severity
    assert_equal [ "/hints_it/0" ], findings("choice", CHOICE, body: { "kind" => "practice_item", "hints_it" => [ "La seconda è sbagliata." ] }).map(&:field)
  end

  test "an item's prose and a text that names the option by its words are quiet" do
    assert_empty findings("choice", CHOICE, solution: final("La risposta giusta è «La prima guerra mondiale»."))
    assert_empty findings("choice", CHOICE, solution: step("La prima guerra mondiale iniziò nel 1914, la seconda nel 1939."))
    assert_empty findings("choice", CHOICE, solution: final("La prima volta che l'Italia combatté."))
    assert_empty findings("ordering", ORDERING, solution: final("Il primo è la Linea, poi la Colonna e infine la Cella."))
    word_choice = { "stem_it" => "Completa: She ___ tennis.", "options" => [ { "id" => "a", "text" => "play" }, { "id" => "b", "text" => "plays" }, { "id" => "c", "text" => "played" } ] }
    assert_empty findings("choice", word_choice, solution: step("Nella prima frase manca il verbo."))
    assert_equal 1, findings("choice", word_choice, solution: step("Guarda la prima opzione.")).size
  end

  test "other components are not read" do
    inst = { "display" => { "stem_it" => "Quanto?" }, "answer" => "7", "errors" => [], "solution" => final("La seconda opzione, l'ultima riga.") }
    got = Validation::InstanceChecks.new(unit("number"), context: F.context).call(inst, label: "/instances/0")
    assert_not got.include_code?(CODE)
  end

  test "the catalogue's messages of a choice, a matching and an ordering are read, the others are not" do
    item = lambda do |component, message|
      { "kind" => "diagnosis_item", "component" => component, "skill" => F::SKILL, "error_catalogue" => [ { "code" => "x", "description_it" => "Errore.", "message_it" => message, "implicates" => [] } ] }
    end
    run = lambda do |component, message|
      found = Validation::Findings.new
      Validation::ItemChecks.catalogue_positions(item.call(component, message), found)
      found.select { |f| f.code == CODE }
    end
    assert_equal [ "/error_catalogue/0/message_it" ], run.call("choice", "Hai scelto la prima opzione: rileggi.").map(&:field)
    assert_equal 1, run.call("matching", "L'ultima riga non va con quella colonna.").size
    assert_empty run.call("choice", "La prima guerra mondiale non c'entra.")
    assert_empty run.call("number", "Hai scelto la prima opzione.")
  end

  test "the error comes out of a whole item run and fails it" do
    bad = F.choice_instance("sette", %w[tredici nove undici]).tap { |i| i["solution"]["steps"] = [ { "text_it" => "Prendi la seconda opzione, che è giusta." } ] }
    item = F.choice_item("instances" => [ bad, F.choice_instance("otto", %w[quattro sei dieci]) ])
    result = Validation::ItemRunner.new(files: F.files_for(item), context: F.context).call
    finding = result.findings.find { |f| f.code == CODE }
    assert finding
    assert_equal "error", finding.severity
    assert_equal "/instances/0/solution/steps/0/text_it", finding.field
    assert_equal "failed", result.status
  end

  # ---- a lesson check --------------------------------------------------------------------------------------------------------------------

  def lesson_findings
    parsed = L.check(L.read("base.md")).parsed
    parsed.body = Marshal.load(Marshal.dump(parsed.body))
    yield parsed.body["cards"]
    found = Validation::Findings.new
    Validation::Lesson2Checks::Run.new(parsed, "math", L.context("math"), found).call
    found.select { |f| f.code == CODE }
  end

  def choice_check(cards) = cards[0]["blocks"].find { |b| b["type"] == "check" }

  test "a lesson check's message and explanation that name a place fire at their own path" do
    got = lesson_findings do |cards|
      check = choice_check(cards)
      check["errors"][0]["message_it"] = "Hai preso la prima opzione: rifai il conto."
      check["explain_it"] = "L'ultima è sbagliata, la seconda è giusta."
    end
    assert_equal %w[/cards/0/blocks/2/errors/0/message_it /cards/0/blocks/2/explain_it], got.map(&:field).sort_by { |f| f.include?("errors") ? 0 : 1 }
    assert(got.all? { |f| f.severity == "error" })
  end

  test "a lesson check that is quiet in prose, and a check that is not shuffled, are not flagged" do
    assert_empty(lesson_findings { |cards| choice_check(cards)["explain_it"] = "La prima volta che sposti $-7$, cambia segno; la seconda guerra non c'entra." })
    assert_empty(lesson_findings do |cards|
      check = choice_check(cards)
      check["explain_it"] = "Guarda la seconda opzione."
      check.replace("n" => check["n"], "type" => "check", "line" => check["line"], "component" => "number", "prompt_it" => "Quanto vale $x$?", "answer" => "2", "explain_it" => "Guarda la seconda opzione.")
    end)
  end

  test "an exercise of Prova tu with a shuffled check names no place in its solution, steps or final" do
    got = lesson_findings do |cards|
      exercise = cards[5]["blocks"].find { |b| b["type"] == "try" }["exercises"][1]
      exercise["check"] = { "component" => "choice", "prompt_it" => "Quanto vale $x$?", "options" => [ { "id" => "a", "text_it" => "$x = 4$" }, { "id" => "b", "text_it" => "$x = 3$" } ], "answer" => "a" }
      exercise["solution_it"] = "Vale l'ultima opzione: $x = 4$."
    end
    assert_equal [ "/cards/5/blocks/0/exercises/1/solution_it" ], got.map(&:field)
    assert_empty(lesson_findings do |cards|
      exercise = cards[5]["blocks"].find { |b| b["type"] == "try" }["exercises"][1]
      exercise["check"] = { "component" => "choice", "prompt_it" => "Quanto vale $x$?", "options" => [ { "id" => "a", "text_it" => "$x = 4$" }, { "id" => "b", "text_it" => "$x = 3$" } ], "answer" => "a" }
      exercise["solution_it"] = "Vale $x = 4$: sposti $-1$ e dividi."
    end)
  end
end
