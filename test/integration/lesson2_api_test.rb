require "test_helper"
require_relative "../support/validation_fixtures"
require_relative "../support/course_rows"
require_relative "../support/lesson_md"
require_relative "../support/lesson2_fixtures"
require_relative "../support/reserved_piece"
require_relative "../support/contract_examples"
require_relative "../support/page_world"

# banco.lesson/2 over the agent API (rich lessons R1): submit dispatches on the schema, open --schema 2 converts,
# the switch lesson.accept_schema1. Invented content only.
class Lesson2ApiTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include CourseRows
  include ReservedPiece
  include PageWorld
  SKILL = "math.linear-equation-integer".freeze
  KEY = "ripasso.math.demo-equations".freeze

  setup do
    @token = ApiToken.issue!(role: "agent_claude", label: "lesson2 test")
    build_course
    prima = SyllabusSource.create!(key: "prima-2025-26", line_count: 2, sha256: "2" * 64)
    SyllabusLine.create!(syllabus_source: prima, number: 1, text: "equazioni di primo grado", origin: "pdf")
    SyllabusLine.create!(syllabus_source: prima, number: 2, text: "PAGINA 2", origin: "transcript")
    seconda = SyllabusSource.create!(key: "seconda-2025-26", line_count: 2, sha256: "3" * 64)
    SyllabusLine.create!(syllabus_source: seconda, number: 1, text: "sistemi lineari: metodo di sostituzione", origin: "pdf")
    SyllabusLine.create!(syllabus_source: seconda, number: 2, text: "equazioni di primo grado numeriche intere", origin: "pdf")
    @author = AgentSession.create!(label: "t", role: "author", agent: "test", model: "claude-opus-5-5")
  end

  def api(path, method: :get, body: nil, as: nil, dry: false, reserved: false)
    headers = { "Authorization" => "Bearer #{@token}" }
    headers["X-Banco-Session"] = as.id.to_s if as
    headers["X-Banco-Dry-Run"] = "1" if dry
    headers["X-Banco-Allow-Reserved"] = "1" if reserved
    on(:api, path, method: method, headers: headers, params: body, as: body ? :json : nil)
  end

  def json = response.parsed_body

  # base.md of the lesson2 fixtures, placed in this test's invented course.
  def md2
    text = Lesson2Fixtures.read("base.md")
    text = text.sub("skills: [math.demo-equation]", "skills: [#{SKILL}]").sub("uses: [math.demo-signed-numbers]", "uses: [math.integer-operations]")
    text = text.sub("line: 12,", "line: 2,").sub("line: 7,", "line: 1,")
    block_given? ? yield(text) : text
  end

  def submit(md, base: nil, dry: false, reserved: false) = api("/api/v1/lessons/submit", method: :post, body: { lesson: KEY, base: base, files: { "lesson.md" => md } }, as: @author, dry: dry, reserved: reserved)

  NETWORK = "::: diagram network\nalt_it: Due nodi, A e B, uniti da una freccia che va da A a B.\nlayout: pair\nnodes:\n  - {id: a, label_it: A}\n  - {id: b, label_it: B}\n:::\n\n".freeze

  def md2_with_network = md2 { |t| t.sub("::: diagram balance\n", "#{NETWORK}::: diagram balance\n") }

  test "the reserved dry run needs the dry run header and the allow-reserved header; a reserved piece is never stored" do
    with_reserved(:diagram, "network") { reserved_dry_run }
  end

  def reserved_dry_run
    md = md2_with_network
    assert_includes md, "::: diagram network"
    submit(md, dry: true)
    assert_response :unprocessable_entity, json.inspect
    assert_equal "E-LESSON-BLOCK", json["code"]
    submit(md, reserved: true)
    assert_response :unprocessable_entity, "the allow-reserved header alone does nothing: #{json.inspect}"
    assert_equal "E-LESSON-BLOCK", json["code"]
    assert_equal 0, LessonRevision.count
    submit(md, dry: true, reserved: true)
    assert_response :ok, json.inspect
    assert_equal true, json["dry_run"]
    assert_includes json["warnings"].map { |w| w["code"] }, "W-TYPE-RESERVED"
    assert_equal 0, LessonRevision.count
  end

  test "the reserved dry run reports W-TYPE-DRAFT for a draft piece" do
    md = md2 { |t| t.sub("::: diagram balance\n", "::: diagram scale\nalt_it: Due oggetti su una scala a potenze di dieci, disegnati per provare.\nobjects:\n  - {id: hair, label_it: capello, size: '70', unit: um}\n  - {id: bact, label_it: batterio, size: '2', unit: um}\n:::\n\n::: diagram balance\n") }
    submit(md, dry: true, reserved: true)
    assert_response :ok, json.inspect
    assert_includes json["warnings"].map { |w| w["code"] }, "W-TYPE-DRAFT"
  end

  test "a lesson/2 file is checked by the lesson/2 checks and stored as a banco.lesson/2 body" do
    submit(md2, dry: true)
    assert_response :ok, json.inspect
    assert_equal 0, LessonRevision.count
    submit(md2)
    assert_response :created, json.inspect
    revision = LessonRevision.find(json["revision_id"])
    assert_equal "banco.lesson/2", revision.body["schema"]
    assert_equal 7, revision.body["cards"].size
    assert_empty Banco::Schemas.validate("lesson", revision.body)
    assert_equal Validation::Rules.version.to_s, revision.rules_version
    submit(md2, base: revision.id)
    assert_response :ok
    assert_equal true, json["replayed"]
  end

  test "the same file is a replay until its page, pinned as latest, has a newer revision" do
    Dir.mktmpdir do |dir|
      with_env("BANCO_PAGES_DIR" => dir) do
        first = store_page!.tap { |page| pass_page!(page) }
        md = "#{md2.rstrip}\n\n#{Lesson2Fixtures.read("good/page-extra-card.md")[/^## Prova con il cursore.*\z/m]}"
        submit(md)
        assert_response :created, json.inspect
        stored = LessonRevision.find(json["revision_id"])
        assert_equal [ first.id ], Pages::Embeds.revision_ids(stored.body)
        # the partial index knows it by the exact text `"type":"page"` in what the submit stored: without it «Giochi» would never show the page
        assert_equal [ stored.id ], LessonRevision.connection.select_values(Pages::Embeds::WITH_PAGES)
        assert_equal [ first.id ], Pages::Embeds.of_revisions([ stored.id ]).fetch(stored.id).map { |pin| pin[:revision] }
        submit(md, base: stored.id)
        assert_equal true, json["replayed"], json.inspect
        second = store_page!(page_files { |files| files["maths.mjs"] += "\n// a second revision\n" }).tap { |page| pass_page!(page) }
        submit(md, base: stored.id)
        assert_response :created, json.inspect
        newer = LessonRevision.find(json["revision_id"])
        assert_equal [ [ second.id ], stored.id ], [ Pages::Embeds.revision_ids(newer.body), newer.base_revision_id ]
        submit(md, base: newer.id)
        assert_equal true, json["replayed"]
      end
    end
  end

  test "a stored lesson/2 revision is queued for the render check (not a dry run, not a replay), and says so" do
    assert_no_enqueued_jobs { submit(md2, dry: true) }
    assert_enqueued_jobs 1, only: RenderLessonRevisionJob do
      submit(md2)
    end
    assert_response :created
    assert_match(/render check runs now/, json["next"])
    revision = LessonRevision.find(json["revision_id"])
    assert_enqueued_with(job: RenderLessonRevisionJob, args: [ revision.id ])
    assert_no_enqueued_jobs(only: RenderLessonRevisionJob) { clear_enqueued_jobs; submit(md2, base: revision.id) }
  end

  test "a lesson/2 fault answers with its code and the line" do
    submit(md2 { |t| t.sub("## Errori da evitare {mistakes}", "## Errori da evitare") })
    assert_response :unprocessable_entity
    assert_equal "E-LESSON-CARD", json["code"]
    assert_equal 99, json["findings"].first.dig("detail", "line")
    submit(md2 { |t| t.sub("answer: b\n", "answer: z\n") })
    assert_equal "E-LESSON-CHECK", json["code"]
    assert_equal 0, LessonRevision.count
  end

  test "a lesson/2 file over 96 KB is E-LESSON-SIZE, not a bare 413" do
    submit(md2 { |t| t.sub(/\n---\n\n## /, "\n#{"# x\n" * 40_000}---\n\n## ") })
    assert_response :unprocessable_entity
    assert_equal "E-LESSON-SIZE", json["code"]
  end

  test "lesson open --schema 2 converts the latest lesson/1 revision and leaves a lesson/2 as it is" do
    submit(LessonMd.build(front: { "skills" => [ SKILL ], "uses" => [ "math.integer-operations" ] }))
    assert_response :created, json.inspect
    first = json["revision_id"]
    api("/api/v1/lessons/#{KEY}?schema=2")
    assert_response :ok, json.inspect
    assert_equal true, json["converted_from_schema1"]
    assert_equal first, json.dig("latest", "revision_id")
    draft = json.dig("files", "lesson.md")
    assert Lessons::Parser2.schema2?(draft)
    assert_includes draft, "## In sintesi {summary}"
    api("/api/v1/lessons/#{KEY}")
    assert_includes json.dig("files", "lesson.md"), "banco.lesson/1"
    api("/api/v1/lessons/#{KEY}?schema=3")
    assert_response :unprocessable_entity
    submit(md2, base: first)
    assert_response :created, json.inspect
    api("/api/v1/lessons/#{KEY}?schema=2")
    assert_equal false, json["converted_from_schema1"]
    assert_includes json.dig("files", "lesson.md"), "banco.lesson/2"
  end

  test "with lesson.accept_schema1 false a lesson/1 submit is E-LESSON-SCHEMA and a lesson/2 still passes" do
    Validation::Rules.with(lesson: { accept_schema1: false }) do
      submit(LessonMd.build(front: { "skills" => [ SKILL ], "uses" => [ "math.integer-operations" ] }))
      assert_response :unprocessable_entity
      assert_equal "E-LESSON-SCHEMA", json["code"]
      submit(md2, dry: true)
      assert_response :ok, json.inspect
    end
  end

  test "status and the lessons list read a lesson/2 revision" do
    submit(md2)
    assert_response :created
    id = json["revision_id"]
    api("/api/v1/lesson-revisions/#{id}")
    assert_response :ok, json.inspect
    api("/api/v1/subjects/math/lessons")
    assert_response :ok, json.inspect
    assert_equal KEY, json["rows"].first["lesson"]
  end

  # ---- the review of a lesson/2 revision (A13) -------------------------------------------------

  def stored_revision
    submit(md2)
    assert_response :created, json.inspect
    LessonRevision.find(json["revision_id"])
  end

  def review2(revision, points: 11, findings: [], recomputed: nil)
    recomputed ||= (1..8).map { |i| { "where" => "try", "n" => (i % 4) + 1, "expression" => "#{i} + #{i}", "value" => (i * 2).to_s } }
    { "schema" => "banco.lesson_review/1", "schema_version" => 1, "revision" => revision.id.to_s, "recomputed" => recomputed, "findings" => findings,
      "checklist" => (1..points).map { |i| { "id" => i, "result" => "pass", "evidence" => "Riletto il punto numero #{i} con i conti esatti, nessun difetto." } } }
  end

  def file_review(doc, dry: true)
    reviewer = AgentSession.create!(label: "r", role: "reviewer", agent: "test", model: "gpt-5.2")
    api("/api/v1/lesson-revisions/#{doc['revision']}/review", method: :post, body: { review: doc }, as: reviewer, dry: dry)
  end

  test "the review of a lesson/2 revision opens with eleven points and wants eleven" do
    revision = stored_revision
    reviewer = AgentSession.create!(label: "r", role: "reviewer", agent: "test", model: "gpt-5.2")
    api("/api/v1/lesson-revisions/#{revision.id}/review", as: reviewer)
    assert_response :ok, json.inspect
    assert_equal 11, json["checklist"].size
    file_review(review2(revision))
    assert_response :ok, json.inspect
    file_review(review2(revision, points: 8))
    assert_response :unprocessable_entity
    assert_equal "E-REVIEW-CHECKLIST", json["code"]
  end

  test "a lesson/2 finding names a card and a block that exist, with a quote of lesson.md" do
    revision = stored_revision
    quote = "I due membri sono i due piatti."
    good = { "severity" => "minor", "card" => 1, "block" => 1, "quote" => quote, "problem_it" => "Troppo breve per capire.", "fix_it" => "Aggiungi un esempio." }
    file_review(review2(revision, findings: [ good ]))
    assert_response :ok, json.inspect
    file_review(review2(revision, findings: [ good.merge("card" => 99) ]))
    assert_equal "E-SCHEMA", json["code"]
    file_review(review2(revision, findings: [ good.merge("block" => 9) ]))
    assert_equal "E-SCHEMA", json["code"]
    file_review(review2(revision, findings: [ good.merge("quote" => "non c'è") ]))
    assert_equal "E-QUOTE-NOT-FOUND", json["code"]
  end

  test "a math lesson/2 review needs a recomputed entry for every try exercise with a check or a final" do
    revision = stored_revision
    only_two = (1..8).map { |i| { "where" => "check", "n" => 1, "expression" => "#{i} + 1", "value" => (i + 1).to_s } }
    file_review(review2(revision, recomputed: only_two))
    assert_equal "E-LESSON-REVIEW-RECOMPUTED", json["code"]
  end

  # D-413: the word counts are always printed, with the card and block breakdown; a refusal says its place from 1 and keeps the pointer.
  test "a lesson/2 dry run prints the word counts with every card, and a refused one the card said from 1" do
    submit(md2, dry: true)
    assert_response :ok, json.inspect
    record_example "lesson submit", "dry-run-words"
    words = json["words"]
    assert_equal [ 500, 1000 ], [ words.dig("core", "max"), words.dig("extra", "max") ]
    assert_equal words.dig("core", "words"), words["cards"].sum { |c| c["words"] }
    assert_equal [ 90 ], words["cards"].map { |c| c["max"] }.uniq
    assert words["cards"].first["blocks"].all? { |b| b["words"].positive? && b["type"].present? }
    assert_includes words["counted"], "cases text_it"

    long = md2 { |t| t.sub("I due membri sono i due piatti.", "I due membri sono i due piatti. #{(%w[parola] * 100).join(' ')}.") }
    submit(long, dry: true)
    assert_response :unprocessable_entity
    record_example "lesson submit", "words-refused"
    assert_equal "E-CARD-WORDS", json["code"]
    assert_equal "/cards/0", json["field"], "the pointer stays 0-based"
    assert_equal "card 1", json["place"]
    assert_match(/\Acard 1: the card has \d+ words of prose \(at most 90\)/, json["message"])
    assert_equal "card 1", json["findings"].find { |f| f["code"] == "E-CARD-WORDS" }["place"]
    assert_operator json.dig("words", "cards", 0, "words"), :>, 90
    assert_operator json.dig("words", "core", "words"), :>, words.dig("core", "words")
  end
end
