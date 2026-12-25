require "test_helper"
require_relative "../support/exam_world"
require_relative "../support/public_api_tokens"

# The exam papers over the agent API (D-436): from the submit to awaiting_teacher, the refusals, and the console's approval at the end.
class ExamsApiTest < ActionDispatch::IntegrationTest
  include ExamWorld
  include PublicApiTokens
  include ActiveJob::TestHelper

  KEY = "math.prova-1".freeze

  setup do
    build_student_world
    @token = ApiToken.issue!(role: "agent_claude", label: "exams test")
    @author = exam_author
    @reviewer = exam_reviewer
  end

  def api(path, method: :get, body: nil, as: nil, dry: false)
    headers = {}
    headers["X-Banco-Session"] = as.id.to_s if as
    headers["X-Banco-Dry-Run"] = "1" if dry
    api_as(@token, path, method: method, body: body, headers: headers)
  end

  def submit(body = exam_body(KEY), base: nil, as: @author, dry: false) = api("/api/v1/exams/submit", method: :post, body: { base: base, exam: body }, as: as, dry: dry)

  def review_doc(revision, findings: [], **changes)
    { schema: "banco.exam_review/1", revision: revision, answers: { a1: "b", a2: false, b1: "x = 3", b2: "-2 e 4", c1: "7 e 8", c2: "7" },
      checklist: (1..9).map { |id| { id: id, result: "pass", evidence: "Ho controllato il punto #{id} su ogni domanda." } }, findings: findings }.merge(changes)
  end

  def review(revision, as: @reviewer, dry: false, **options) = api("/api/v1/exam-revisions/#{revision}/review", method: :post, body: { review: review_doc(revision, **options) }, as: as, dry: dry)

  def assert_code(code, status = :unprocessable_entity)
    assert_response status, json.inspect
    assert_equal code, json["code"], json.inspect
  end

  test "a paper goes from the submit to awaiting_teacher, and the console approves it" do
    submit(dry: true)
    assert_response :ok, json.inspect
    assert_equal [ true, "passed", 0 ], [ json["dry_run"], json["status"], Exam.count ]

    submit
    assert_response :created, json.inspect
    revision = json["revision_id"]
    assert_equal [ 1, @author.id ], ExamRevision.find(revision).then { |r| [ r.seq, r.author_session_id ] }
    api("/api/v1/exam-revisions/#{revision}")
    assert_equal "in_review", json["stage"]

    api("/api/v1/exam-revisions/#{revision}/review?blind=1", as: @reviewer)
    assert_response :ok, json.inspect
    assert_equal "Risolvi e verifica: $3x - 7 = 2$.", json["paper"]["parts"][1]["questions"][0]["text_it"]
    assert_nil json["body"]
    (EXAM_SECRETS["math"] + [ EXAM_NOTES, "rubric" ]).each { |secret| assert_not_includes response.body, secret }
    api("/api/v1/exam-revisions/#{revision}/review", as: @reviewer)
    assert_equal [ exam_body(KEY), 9 ], [ json["body"], json["checklist"].size ]

    review(revision, dry: true)
    assert_response :ok, json.inspect
    assert_equal 0, ExamReview.count
    review(revision, findings: [ exam_finding("minor") ])
    assert_response :created, json.inspect
    assert_equal [ { "minor" => 1 }, [], "awaiting_teacher" ], json.values_at("counts", "answers_not_the_key", "stage")
    api("/api/v1/subjects/math/exams")
    row = json["rows"].sole
    assert_equal [ KEY, revision, "awaiting_teacher", nil, 1, { "minor" => 1 } ], row.values_at("exam", "latest_revision_id", "stage", "approved_revision_id", "reviews", "findings")
    assert_nil Exams::Catalog.find(@official, KEY)

    result = DecisionConsole.call(kind: "approve_exam", teacher: "owner", os_user: "operator", revision: revision, attest_it: "Ho letto la prova sul foglio.", confirm: true)
    assert result.ok, result.errors.inspect
    assert_equal revision, Exams::Catalog.find(@official, KEY).revision.id
    api("/api/v1/exam-revisions/#{revision}")
    assert_equal "approved", json["stage"]
  end

  test "the same paper again is the same revision; a changed one needs the latest as its base" do
    submit
    first = json["revision_id"]
    assert_enqueued_with(job: RenderExamRevisionJob, args: [ first ])
    # the same file again takes up a drawing or clips that were interrupted
    assert_enqueued_with(job: RenderExamRevisionJob, args: [ first ]) { submit }
    assert_response :ok
    assert_equal [ first, true, 1 ], [ json["revision_id"], json["replayed"], ExamRevision.count ]
    changed = exam_body(KEY).merge("minutes" => 100)
    submit(changed)
    assert_code "E-STALE-BASE", :conflict
    submit(changed, base: first)
    assert_response :created, json.inspect
    second = ExamRevision.find(json["revision_id"])
    assert_equal [ 2, first ], [ second.seq, second.base_revision_id ]
    submit(exam_body(KEY).merge("minutes" => 110), base: first)
    assert_code "E-STALE-BASE", :conflict
    submit(exam_body(KEY).merge("key" => "math.prova-3"), base: first)
    assert_code "E-NOT-FOUND", :not_found
    api("/api/v1/exam-revisions/#{first}")
    assert_equal "superseded", json["stage"]
    review(first)
    assert_code "E-STALE-BASE", :conflict
  end

  test "a paper with an error is refused with its code and stores nothing; the session is an author's" do
    submit(exam_body(KEY).tap { |b| b["parts"][0]["points"] = 30 })
    assert_code "E-EXAM-POINTS"
    submit(exam_body(KEY).merge("key" => "math.verifica"))
    assert_code "E-FILES"
    submit(exam_body(KEY).merge("key" => "nosuch.prova-1"))
    assert_code "E-NOT-FOUND", :not_found
    submit(as: @reviewer)
    assert_code "E-SESSION-ROLE"
    submit(as: nil)
    assert_code "E-SESSION"
    assert_equal 0, ExamRevision.count
  end

  test "the reviewer is another session on another model, once for each revision" do
    submit
    revision = json["revision_id"]
    same_model = AgentSession.create!(label: "t", role: "reviewer", agent: "claude-code", model: @author.model)
    review(revision, as: same_model)
    assert_code "E-PROVIDER-NOT-ALLOWED"
    api("/api/v1/exam-revisions/#{revision}/review?blind=1", as: same_model)
    assert_code "E-PROVIDER-NOT-ALLOWED"
    review(revision, as: @author)
    assert_code "E-SESSION-ROLE"
    review(revision)
    assert_response :created
    review(revision)
    assert_code "E-SESSION-NOT-INDEPENDENT"
    api("/api/v1/exam-revisions/#{revision}/review", as: @author)
    assert_response :ok, "an author reads what the reviewer reads"
  end

  test "a review answers every question, says what it checked and quotes exactly; an answer that is not the key is named" do
    submit
    revision = json["revision_id"]
    review(revision, answers: { a1: "b" })
    assert_code "E-REVIEW-EMPTY"
    review(revision, checklist: (1..9).map { |id| { id: id, result: "pass", evidence: "tutto a posto" } })
    assert_code "E-REVIEW-EMPTY"
    review(revision, checklist: (1..9).map { |id| { id: id, result: id == 3 ? "fail" : "pass", evidence: "Ho controllato il punto #{id} su ogni domanda." } })
    assert_code "E-REVIEW-EMPTY"
    review(revision, findings: [ exam_finding("major", quote: "Risolvi con calma") ])
    assert_code "E-QUOTE-NOT-FOUND"
    review(revision, findings: [ exam_finding("major", question: "f9") ])
    assert_code "E-QUOTE-NOT-FOUND"
    review(revision, findings: [ exam_finding("major", question: nil, quote: "Domande brevi"), exam_finding("blocker") ], answers: review_doc(revision)[:answers].merge(a1: "c"))
    assert_response :created, json.inspect
    assert_equal [ [ "a1" ], "changes_needed" ], json.values_at("answers_not_the_key", "stage")
    api("/api/v1/exam-revisions/#{revision}")
    assert_equal %w[major blocker], json["reviews"].sole["findings"].map { |f| f["severity"] }
  end

  test "the pictures and the voices of a paper are in its status and in its shots, and a picture is given only by its own revision" do
    submit
    revision = json["revision_id"]
    api("/api/v1/exam-revisions/#{revision}/shots")
    assert_code "E-NOT-FOUND", :not_found
    api("/api/v1/exam-revisions/#{revision}")
    assert_equal "pending", json["render"]["status"]
    Dir.mktmpdir do |dir|
      with_env("BANCO_LESSON_SHOTS_DIR" => dir) do
        sha = LessonShots.put("RIFF picture")
        ExamRender.create!(exam_revision_id: revision, status: "failed", rules_version: "16", harness_version: "h", result_json: JSON.generate(errors: [ { code: "E-EXAM-OVERFLOW", message: "larga" } ]),
                           shots_json: JSON.generate([ { viewport: "390x844-cream", piece: 1, width: 390, height: 10, sha256: sha, bytes: 12 } ]), segments_json: JSON.generate([ { lang: "it", text: "Ciao.", voice: 1 } ]))
        api("/api/v1/exam-revisions/#{revision}")
        assert_equal [ "failed", 1, { "ready" => 0, "total" => 1 } ], json["render"].values_at("status", "shots", "clips")
        assert_equal "in_review", json["stage"], "a drawing gates nothing"
        api("/api/v1/exam-revisions/#{revision}/shots")
        shot = json["shots"].sole
        assert_equal [ 1, true ], shot.values_at("piece", "available")
        api(shot["path"])
        assert_equal "RIFF picture", response.body
        api("/api/v1/exam-revisions/#{revision}/shots/#{"0" * 64}")
        assert_code "E-NOT-FOUND", :not_found
      end
    end
  end

  test "open gives what a new paper starts from, then the latest revision whole" do
    api("/api/v1/exams/#{KEY}")
    assert_equal [ false, "math", [ "ripasso.math.demo" ] ], [ json["exists"], json["body"]["subject"], json["topics"].map { |t| t["key"] } ]
    assert_equal Brief.find("exam").sha256, json["brief"]["sha256"]
    submit
    api("/api/v1/exams/#{KEY}")
    assert_equal [ true, exam_body(KEY), "in_review" ], [ json["exists"], json["body"], json["latest"]["stage"] ]
    api("/api/v1/exams/nosuch.prova-1")
    assert_code "E-NOT-FOUND", :not_found
  end
end
