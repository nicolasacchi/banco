require "test_helper"
require_relative "../../support/exam_world"

# What the browser is told of a paper before «Ho finito» (D-436): a whitelist. Every text of the paper that is not on the sheet is marked, on every kind of
# question, and none of the marks may come out.
class ExamStudentBodyTest < ActiveSupport::TestCase
  include ExamWorld

  SHEET = %w[id kind points lines words items options table figure label choose passage verse source_it title_it title_en instructions_it instructions_en text_it text_en
             caption_it header_it rows_it questions parts key subject origin minutes tools_it lang scope_it].freeze
  # What goes into a paper beside the sheet: a new field of the schema must be put in one of the two lists.
  WITHHELD = %w[answer solution_it solution_table solution_figure model_it model_en model_es rubric topics teacher_notes_it schema explain ask_it recall_it do_it work_it why_it result_it check_it mistake_it steps].freeze

  def revision(body) = ExamRevision.new(exam: Exam.new(key: body["key"]), body_json: JSON.generate(body))

  def keys_of(node)
    case node
    when Hash then node.flat_map { |key, value| key == "figure" ? [ key ] : [ key, *keys_of(value) ] }.uniq
    when Array then node.flat_map { |value| keys_of(value) }.uniq
    else []
    end
  end

  # A question of every kind with everything the schema lets it have, the withheld texts marked.
  def full_question(id, kind, lang)
    figure = { "type" => "number_line", "alt_it" => "Una retta con un punto sul numero due.", "min" => "0", "max" => "5", "step" => "1", "labels" => "all", "marks" => [ { "at" => "2", "label_it" => "qui" } ] }
    figure = figure.merge("alt_en" => "A line with a dot on the number two.", "alt_it" => "SECRET figure", "marks" => [ { "at" => "2", "label_en" => "here", "label_it" => "SECRET label" } ]) if lang
    pair = ->(text) { lang ? { "text_en" => text, "text_it" => "SECRET italian" } : { "text_it" => text } }
    { "id" => id, "kind" => kind, "points" => 25, "lines" => 4, "words" => [ 20, 40 ], **pair.("Domanda #{id}"), "figure" => figure,
      "items" => [ { "label" => "a", **pair.("Primo") }, { "label" => "b", **pair.("Secondo") } ], "options" => [ { "id" => "a", **pair.("Uno") }, { "id" => "b", **pair.("Due") } ],
      "table" => { "caption_it" => "Dati", "header_it" => [ "x" ], "rows_it" => [ [ "1" ] ] }, "answer" => "SECRET answer", "solution_it" => "SECRET solution",
      "solution_table" => { "header_it" => [ "SECRET header" ], "rows_it" => [ [ "SECRET cell" ] ] }, "solution_figure" => figure.merge("caption_it" => "SECRET drawing"),
      "model_it" => "SECRET model", "model_en" => "SECRET model en", "rubric" => [ { "points" => 25, "text_it" => "SECRET rubric" } ], "topics" => [ "ripasso.math.SECRET" ],
      "explain" => { "ask_it" => "SECRET ask", "recall_it" => [ "SECRET rule" ], "parts" => [ { "label" => "a", "steps" => [ { "do_it" => "SECRET do", "work_it" => "SECRET work", "why_it" => "SECRET why" } ], "result_it" => "SECRET result" } ],
                     "check_it" => "SECRET check", "mistake_it" => "SECRET mistake" } }
  end

  def full_paper(lang)
    pair = ->(base, text) { lang ? { "#{base}_en" => text, "#{base}_it" => "SECRET #{base}" } : { "#{base}_it" => text } }
    questions = %w[open choice true_false text].each_with_index.map { |kind, i| full_question("a#{i + 1}", kind, lang) }
    { "schema" => "banco.exam/1", "key" => "math.prova-1", "subject" => lang ? "english" : "math", "title_it" => "Prova 1", "origin" => "written", "scope_it" => "Numeri", "minutes" => 60, "tools_it" => [ "Penna" ],
      **(lang ? { "lang" => lang } : {}), "teacher_notes_it" => "SECRET notes",
      "parts" => [ { "id" => "a", **pair.("title", "Parte A"), **pair.("instructions", "Rispondi."), "points" => 100, "choose" => 2,
                     "passage" => { **pair.("title", "Un testo"), **pair.("text", "C'era una volta."), "source_it" => "Testo scritto per banco", "verse" => true }, "questions" => questions } ] }
  end

  test "no answer, solution, model, rubric, topic, note or translation is in the sheet, for every kind of question" do
    [ nil, "en" ].each do |lang|
      paper = Exams::StudentBody.paper(revision(full_paper(lang)))
      assert_no_match(/SECRET/, JSON.generate(paper), lang.inspect)
      assert_empty keys_of(paper) - SHEET, lang.inspect
      questions = paper["parts"][0]["questions"]
      assert_equal %w[open choice true_false text], questions.map { |q| q["kind"] }
      questions.each { |q| assert_equal %w[figure id items kind lines options points table text words], q.keys.map { |k| k.delete_suffix("_it").delete_suffix("_en") }.sort }
    end
  end

  test "every field of the schema is on the sheet or withheld" do
    schema = JSON.parse(File.read(Rails.root.join("config/banco/schemas/exam.json")))
    fields = [ schema, *schema["$defs"].values ].flat_map { |d| d["properties"].keys + d["properties"].values.flat_map { |v| [ v["properties"], v.dig("items", "properties") ].compact.flat_map(&:keys) } }.uniq
    assert_empty fields.map { |f| f.sub(/_es\z/, "_en") }.uniq - SHEET - WITHHELD
  end

  test "the sheet of a language has its texts and no Italian beside them; a text only in Italian stays" do
    paper = Exams::StudentBody.paper(revision(exam_body("english.prova-1")))
    question = paper["parts"][0]["questions"][0]
    assert_equal "Tom ___ to school by bus.", question["text_en"]
    assert_not question.key?("text_it")
    assert_equal "Prova 1: vita di tutti i giorni", paper["title_it"]
    assert_nil paper["parts"][0]["questions"][1]["figure"]["tr"]
    body = exam_body("english.prova-1")
    body["parts"][0].delete("title_en")
    assert_equal "Grammatica", Exams::StudentBody.paper(revision(body))["parts"][0]["title_it"]
  end

  test "the Italian cells of a table figure come with the solutions, not with the sheet" do
    body = exam_body("english.prova-1")
    body["parts"][0]["questions"][1]["figure"] = { "type" => "table", "alt_en" => "Two forms.", "alt_it" => "Due forme.", "header" => [ "Verb" ], "header_it" => [ "SECRET" ], "rows" => [ [ "___" ] ], "rows_it" => [ [ "SECRET andato" ] ] }
    assert_no_match(/SECRET|Due forme/, JSON.generate(Exams::StudentBody.paper(revision(body))))
    assert_equal [ [ "SECRET andato" ] ], Exams::StudentBody.solutions(revision(body))["parts"][0]["questions"][1]["figure"]["rows_it"]
  end

  test "the solutions are the whole paper, both languages, but the teacher's notes" do
    %w[math.prova-1 italian.prova-1 english.prova-1].each do |key|
      body = exam_body(key)
      solutions = Exams::StudentBody.solutions(revision(body))
      assert_not solutions.key?("teacher_notes_it")
      strip = ->(doc) { doc["parts"].map { |part| part["questions"].map { |q| q.except("figure", "solution_figure") } } }
      assert_equal strip.(body), strip.(solutions)
    end
    figure = Exams::StudentBody.solutions(revision(exam_body("english.prova-1")))["parts"][0]["questions"][1]["figure"]
    assert_equal "adesso", figure["tr"]["now"]
    body = exam_body("math.prova-1")
    body["parts"][1]["questions"][0]["solution_figure"] = [ body["parts"][1]["questions"][0]["solution_figure"] ] * 2
    assert_equal 2, Exams::StudentBody.solutions(revision(body))["parts"][1]["questions"][0]["solution_figure"].size
  end
end
