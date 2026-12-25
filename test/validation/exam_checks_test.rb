require "test_helper"
require_relative "../support/exam_world"

# The checks of an exam paper (D-436): the invented papers of test/fixtures/exams pass, and each rule that the schema cannot say refuses a paper that
# breaks it, at the field.
class ExamChecksTest < ActiveSupport::TestCase
  include ExamWorld

  setup do
    build_course
    @subjects = { "math" => @subject }
    build_course_map(skills: [], topics: [ topic("math") ])
    %w[italian english].each_with_index do |key, i|
      @subjects[key] = Subject.create!(key: key, name_it: key, position: 10 + i)
      SkillGraphRevision.create!(subject: @subjects[key], seq: 1, body_json: "{}")
      build_course_map(subject: @subjects[key], skills: [], topics: [ topic(key) ])
    end
  end

  def topic(subject) = { key: "ripasso.#{subject}.demo", kind: "ripasso", title_it: "Ripasso", skills: [], minutes: 30, term: 1, after: [] }

  # The findings of the paper after the block changed it.
  def check(key = "math.prova-1")
    body = exam_body(key)
    yield body if block_given?
    Validation::ExamChecks.call(body, subject: @subjects.fetch(key.split(".").first))
  end

  def assert_refused(code, field, key = "math.prova-1", &change)
    findings = check(key, &change)
    assert(findings.errors.any? { |f| f.code == code && f.field == field }, "#{code} at #{field}, got #{findings.errors.map { |f| [ f.code, f.field, f.message ] }}")
  end

  def question(body, id) = body["parts"].flat_map { |part| part["questions"] }.find { |q| q["id"] == id }

  test "the papers of the fixtures pass with no warning" do
    %w[math.prova-1 italian.prova-1 english.prova-1].each { |key| assert_empty check(key).map(&:to_h), key }
  end

  test "a paper outside the schema is E-SCHEMA alone" do
    assert_equal [ "E-SCHEMA" ], check { |b| b["parts"][0]["questions"][0].delete("rubric") }.codes
  end

  test "the points add up: the parts, the questions of a part, the rubric" do
    assert_refused("E-EXAM-POINTS", "/parts") { |b| b["parts"][0]["points"] = 30 }
    assert_refused("E-EXAM-POINTS", "/parts/1/points") { |b| question(b, "b1")["points"] = 25 }
    assert_refused("E-EXAM-POINTS", "/parts/1/questions/0/rubric") { |b| question(b, "b1")["rubric"][0]["points"] = 5 }
  end

  test "in a part with a choice the questions have the same points, fewer are answered than there are, and they make the part" do
    assert_refused("E-EXAM-POINTS", "/parts/2/choose") { |b| b["parts"][2]["choose"] = 2 }
    assert_refused("E-EXAM-POINTS", "/parts/2/choose") do |b|
      question(b, "c2")["points"] = 20
      question(b, "c2")["rubric"] = [ { "points" => 20, "text_it" => "Tutto." } ]
    end
  end

  test "the ids: the subject of the key, a repeated question, a question in another part, a repeated label" do
    assert_refused("E-EXAM-ID", "/key") { |b| b["key"] = "italian.prova-1" }
    assert_refused("E-EXAM-ID", "/parts") { |b| question(b, "a2")["id"] = "a1" }
    assert_refused("E-EXAM-ID", "/parts/0/questions/1/id") { |b| question(b, "a2")["id"] = "b7" }
    assert_refused("E-EXAM-ID", "/parts/1/questions/1/items") { |b| question(b, "b2")["items"][1]["label"] = "a" }
  end

  test "the answers: an option that is not there, no true or false, an answer to an open question, no solution, a text without its range" do
    assert_refused("E-EXAM-ANSWER", "/parts/0/questions/0/answer") { |b| question(b, "a1")["answer"] = "e" }
    assert_refused("E-EXAM-ANSWER", "/parts/0/questions/1/answer") { |b| question(b, "a2")["answer"] = "vero" }
    assert_refused("E-EXAM-ANSWER", "/parts/1/questions/0/answer") { |b| question(b, "b1")["answer"] = "a" }
    assert_refused("E-EXAM-ANSWER", "/parts/1/questions/0/solution_it") { |b| question(b, "b1").delete("solution_it") }
    assert_refused("E-EXAM-ANSWER", "/parts/1/questions/0/words", "italian.prova-1") { |b| question(b, "b1")["words"] = [ 250, 150 ] }
    assert_refused("E-EXAM-ANSWER", "/parts/1/questions/0/model_it", "italian.prova-1") { |b| question(b, "b1").delete("model_it") }
  end

  test "a paper of a language has its language and every text in pairs; a title in Italian only is a warning" do
    assert_refused("E-EXAM-LANG", "/lang", "english.prova-1") { |b| b.delete("lang") }
    assert_refused("E-EXAM-LANG", "/lang", "english.prova-1") { |b| b["lang"] = "es" }
    assert_refused("E-EXAM-LANG", "/lang") { |b| b["lang"] = "en" }
    assert_refused("E-EXAM-LANG", "/parts/0/questions/0/text_it", "english.prova-1") { |b| question(b, "a1").delete("text_en") }
    assert_refused("E-EXAM-LANG", "/parts/0/instructions_en", "english.prova-1") { |b| b["parts"][0].delete("instructions_it") }
    assert_refused("E-EXAM-LANG", "/parts/0/questions/0/text_en") { |b| question(b, "a1")["text_en"] = "How much?" }
    findings = check("english.prova-1") { |b| b["parts"][0].delete("title_en") }
    assert_empty findings.errors
    assert_equal [ [ "W-EXAM-LANG", "/parts/0/title_it" ] ], findings.map { |f| [ f.code, f.field ] }
  end

  test "a topic that is not in the latest course map, a row that does not fit its header" do
    assert_refused("E-EXAM-TOPIC", "/parts/0/questions/0/topics/0") { |b| question(b, "a1")["topics"] = [ "ripasso.math.altro" ] }
    assert_refused("E-EXAM-TABLE", "/parts/1/questions/1/table/rows_it/0") { |b| question(b, "b2")["table"]["rows_it"][0] = [ "Penna" ] }
  end

  test "the markup: code and language spans and blanks are allowed; roles, links, glossary terms and headings are not" do
    [ "Completa: ___ [[code:    print(x)]]", "Traduci [[en:good morning]] e [[la:rosa]].", "- uno\n- due\n\n**Poi** $1{,}5$." ].each do |text|
      assert_empty check { |b| question(b, "b1")["text_it"] = text }.map(&:to_h), text
    end
    [ "[[known:tre]]", "$\\role{known}{3}$", "[lezione](argomento:ripasso.math.demo)", "[[g:monomio]]", "# Titolo", "$3 + 2" ].each do |text|
      assert_refused("E-EXAM-MARKUP", "/parts/1/questions/0/text_it") { |b| question(b, "b1")["text_it"] = text }
    end
    assert_refused("E-EXAM-MARKUP", "/parts/1/questions/0/rubric/0/text_it") { |b| question(b, "b1")["rubric"][0]["text_it"] = "[[known:tre]]" }
    assert_refused("E-EXAM-MARKUP", "/parts/1/questions/1/table/rows_it/0/0") { |b| question(b, "b2")["table"]["rows_it"][0][0] = "[[g:penna]]" }
  end

  test "one line where one is drawn; dots, a dash and «14.» are text there, and a line of a poem may start with a dash" do
    assert_refused("E-EXAM-MARKUP", "/parts/0/questions/0/options/0/text_it") { |b| question(b, "a1")["options"][0]["text_it"] = "uno\ndue" }
    assert_empty check { |b| question(b, "b2")["table"]["rows_it"] = [ [ "........", "14." ], [ "", "- 3" ] ] }.map(&:to_h)
    assert_empty check("italian.prova-1") { |b| b["parts"][0]["passage"]["text_it"] = "- Vieni? -\ndisse la voce.\n\n1. aprile" }.map(&:to_h)
    assert_refused("E-EXAM-MARKUP", "/parts/0/passage/text_it", "italian.prova-1") { |b| b["parts"][0]["passage"]["text_it"] = "Nel campo\n[[g:gora]]" }
  end

  test "a figure is one that authors may use, without states, and right; the drawing of the solution may be a list" do
    figure = "/parts/1/questions/1/figure"
    assert_refused("E-EXAM-FIGURE", figure) { |b| question(b, "b2")["figure"]["type"] = "scale" }
    assert_refused("E-EXAM-FIGURE", "#{figure}/states") { |b| question(b, "b2")["figure"]["states"] = [ { "op_it" => "Uno" }, { "op_it" => "Due" } ] }
    assert_refused("E-LESSON-ALT", "#{figure}/alt_it") { |b| question(b, "b2")["figure"]["alt_it"] = "Retta" }
    assert_refused("E-LESSON-ROLE", "/parts/0/questions/1/figure/marks/0/role", "english.prova-1") { |b| question(b, "a2")["figure"]["marks"][0]["role"] = "known" }
    two = ->(b) { question(b, "b1")["solution_figure"] = [ question(b, "b1")["solution_figure"] ] * 2 }
    assert_empty check(&two).map(&:to_h)
    assert_refused("E-LESSON-ALT", "/parts/1/questions/0/solution_figure/1/alt_it") do |b|
      question(b, "b1")["solution_figure"] = [ question(b, "b1")["solution_figure"], question(b, "b1")["solution_figure"].merge("alt_it" => "Retta") ]
    end
  end

  test "the texts of a figure of a language go in pairs, in the marks and in the cells" do
    figure = "/parts/0/questions/1/figure"
    assert_refused("E-EXAM-LANG", "#{figure}/alt_en", "english.prova-1") { |b| question(b, "a2")["figure"].delete("alt_en") }
    assert_refused("E-EXAM-LANG", "#{figure}/marks/0/label_en", "english.prova-1") { |b| question(b, "a2")["figure"]["marks"][0].delete("label_it") }
    table = { "type" => "table", "alt_en" => "A table with two forms of the verb go.", "alt_it" => "Una tabella con due forme del verbo andare.", "header" => [ "Verb", "Past" ], "rows" => [ [ "go", "___" ] ] }
    assert_refused("E-EXAM-LANG", "#{figure}/header_it", "english.prova-1") { |b| question(b, "a2")["figure"] = table }
    paired = table.merge("header_it" => [ "Verbo", "Passato" ], "rows_it" => [ [ "andare", "___" ] ])
    assert_empty check("english.prova-1") { |b| question(b, "a2")["figure"] = paired }.map(&:to_h)
  end

  test "the explanation has a part for each item, sentences of 18 words, and no word that says it is easy" do
    explain = "/parts/1/questions/1/explain"
    assert_refused("E-EXAM-EXPLAIN", "#{explain}/parts") { |b| question(b, "b2")["explain"]["parts"].reverse! }
    assert_refused("E-EXAM-EXPLAIN", "#{explain}/parts") { |b| question(b, "b2")["explain"]["parts"].each { |part| part.delete("label") } }
    assert_refused("E-EXAM-EXPLAIN", "#{explain}/parts") { |b| question(b, "b2")["explain"]["parts"].pop }
    plan = { "steps" => [ { "do_it" => "Leggo le due domande." } ], "result_it" => "So che cosa cercare." }
    again = plan.merge("label" => "b", "title_it" => "Il resto")
    assert_refused("E-EXAM-EXPLAIN", "#{explain}/parts/0") { |b| question(b, "b2")["explain"]["parts"].unshift(plan) }
    assert_refused("E-EXAM-EXPLAIN", "#{explain}/parts/2") { |b| question(b, "b2")["explain"]["parts"].push(again.except("title_it")) }
    assert_empty check { |b| question(b, "b2")["explain"]["parts"].unshift(plan.merge("title_it" => "Il piano")).push(again) }.map(&:to_h)
    assert_refused("E-EXAM-MARKUP", "#{explain}/parts/0/title_it") { |b| question(b, "b2")["explain"]["parts"][0]["title_it"] = "La retta\n\ne i numeri" }
    assert_empty check { |b| question(b, "b2")["explain"]["parts"][0].merge!("title_it" => "Segno di $x$", "result_it" => "Un quaderno non basta.") }.map(&:to_h)
    long = "Prendo il numero che sta a sinistra e poi lo porto a destra insieme al suo segno che però cambia."
    assert_refused("E-EXAM-EXPLAIN", "#{explain}/ask_it") { |b| question(b, "b2")["explain"]["ask_it"] = long }
    assert_refused("E-EXAM-EXPLAIN", "#{explain}/recall_it/1") { |b| question(b, "b2")["explain"]["recall_it"][1] = "Basta dividere." }
    assert_refused("E-EXAM-MARKUP", "#{explain}/parts/0/steps/0/work_it") { |b| question(b, "b2")["explain"]["parts"][0]["steps"][0]["work_it"] = "$x = 2$\n\n[[known:tre]]" }
    fine = "Prendo il numero a sinistra: $3 + 4 + 5 + 6$. Lo porto a destra; il segno cambia, da + a −. Uso [[code:x = x + 1]] solo se serve."
    assert_empty check { |b| question(b, "b2")["explain"].merge!("ask_it" => fine, "check_it" => "- Abbastanza corto.\n- Anche questo.") }.map(&:to_h)
    assert_empty check { |b| question(b, "b2")["explain"]["parts"][0]["steps"][0]["work_it"] = "#{long}\n\n- basta\n- qui" }.map(&:to_h)
    joined = check { |b| question(b, "b2")["explain"]["parts"][0]["steps"][0]["work_it"] = "$2x = 4$\n$x = 2$" }
    assert_equal [ [ "W-EXAM-EXPLAIN", "#{explain}/parts/0/steps/0/work_it" ] ], joined.map { |f| [ f.code, f.field ] }
  end

  test "a private term is refused without saying which" do
    Tempfile.create("terms") do |file|
      file.write("# elenco\ncartoleria\n")
      file.flush
      with_env("BANCO_HYGIENE_TERMS_FILE" => file.path) do
        finding = check.errors.sole
        assert_equal "E-EXAM-HYGIENE", finding.code
        assert_no_match(/cartoleria/i, finding.message)
      end
    end
  end
end
