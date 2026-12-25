require "test_helper"
require_relative "../support/decision_world"
require_relative "../support/multi_user"
require_relative "../support/exam_world"
require_relative "../support/public_api_tokens"

# The teacher's approval of a paper (D-436): the gate, the console with ATTEST_IT, the API, and what a comment on a paper keeps.
class ExamDecisionTest < ActionDispatch::IntegrationTest
  include DecisionWorld
  include MultiUser
  include ExamWorld
  include PublicApiTokens

  WORDS = "Ho letto la prova e le soluzioni su carta.".freeze

  setup do
    build_exam_world(approve: false)
    @paper = @papers["math.prova-1"]
  end

  def json = response.parsed_body
  def gate(revision = @paper, **options) = Exams::Gate.check(revision, confirm_seen: true, **options).reasons
  def console(revision = @paper, **options) = DecisionConsole.call(kind: "approve_exam", teacher: "owner", os_user: "operator", revision: revision.id, confirm: true, **options)

  test "the gate asks for the latest revision, a review that counts, no blocker, the page opened and the confirmation" do
    draft = @papers["math.prova-2"]
    assert_equal [ Exams::Gate::NO_REVIEW, format(Exams::Gate::NOT_OPENED, draft.id) ], gate(draft)
    review_exam!(draft, session: AgentSession.create!(label: "same", role: "reviewer", agent: "x", model: exam_author.model))
    assert_includes gate(draft), Exams::Gate::NO_REVIEW, "a review on the author's own model does not count"

    assert_equal [ format(Exams::Gate::NOT_OPENED, @paper.id) ], Exams::Gate.mechanical(@paper).reasons
    view_exam!(@paper)
    assert_empty gate
    assert_equal [ Exams::Gate::CONFIRM ], gate(confirm_seen: false)

    second = revise_exam!("math.prova-1") { |body| body["minutes"] = 100 }
    assert_equal [ format(Exams::Gate::NOT_LATEST, @paper.id, "math.prova-1") ], gate(ExamRevision.find(@paper.id))
    view_exam!(second)
    review_exam!(second, findings: [ exam_finding("blocker") ])
    assert_equal [ Exams::Gate::BLOCKER ], gate(second)
  end

  test "a later review that does not count does not hide the blocker of one that does, in the gate and on the teacher's page" do
    view_exam!(@paper)
    review_exam!(@paper, findings: [ exam_finding("blocker") ], session: AgentSession.create!(label: "second", role: "reviewer", agent: "omp", model: "gemini-3"))
    review_exam!(@paper, session: AgentSession.create!(label: "third", role: "reviewer", agent: "x", model: exam_author.model)) # its true model, known later
    paper = ExamRevision.find(@paper.id)
    assert_not paper.latest_review.independent?
    assert_equal [ Exams::Gate::BLOCKER ], gate(paper)
    assert_equal "changes_needed", Exams::Stage.of(paper)
    review = Teacher::ExamReview.new(paper.exam, student: @official)
    assert_equal [ "to_revise", { "blocker" => 1 } ], [ review.entry.state, review.entry.severities ]
    assert_equal [ "blocker" ], review.findings.map(&:severity)
    assert_not review.approvable?
  end

  test "a revision is approved once: a double click answers with the decision that is there, the console and the API refuse" do
    first = console(attest_it: WORDS).decision
    assert_no_difference "Decision.count" do
      decide("/teacher/exam-revisions/#{@paper.id}/approve", { confirm_seen: "1" })
      assert_response :ok, response.body
      assert_equal first.id, json["decision_id"]
      assert_equal [ "revision #{@paper.id} of math.prova-1 is already approved" ], console(attest_it: WORDS).errors
      api_as(issue_token("teacher"), "/api/v1/decisions", method: :post, body: { kind: "approve_exam", params: { revision_id: @paper.id }, attest_it: WORDS, confirm: true })
      assert_response :unprocessable_entity
    end
  end

  test "a major of the latest review needs the teacher's reason, which the decision keeps" do
    view_exam!(@paper)
    review_exam!(@paper, findings: [ exam_finding("major") ], session: AgentSession.create!(label: "second", role: "reviewer", agent: "omp", model: "gemini-3"))
    paper = ExamRevision.find(@paper.id)
    assert_equal [ Exams::Gate::REASON_NEEDED ], gate(paper)
    result = console(params: { confirm_seen: "1" })
    assert_equal [ Exams::Gate::REASON_NEEDED ], result.errors
    result = console(params: { confirm_seen: "1" }, reason: "Il testo è chiaro anche così.")
    assert result.ok, result.errors.inspect
    assert_equal({ "exam_revision_id" => paper.id, "exam" => "math.prova-1", "seq" => 1, "reason_it" => "Il testo è chiaro anche così.", "via" => "console" }, result.payload)
    assert_equal @subject.id, result.decision.subject_id
  end

  test "the operator's words waive the opened page at the console, never the review" do
    assert_includes console.errors, format(Exams::Gate::NOT_OPENED, @paper.id)
    assert_equal [ Exams::Gate::NO_REVIEW ], console(@papers["math.prova-2"], attest_it: WORDS).errors
    result = console(attest_it: WORDS)
    assert result.ok, result.errors.inspect
    assert_equal [ true, WORDS, [ Exams::Gate::WAIVED ] ], result.payload.values_at("attested", "attest_it", "waived")
    assert_equal @paper, Exams::Approvals.current(@paper.exam)
    assert_equal "Approvata una prova d'esame: math.prova-1 (#{@subject.name_it})", Activity.recent(limit: 1).first["summary_it"]
  end

  test "a teacher token approves over the API, a dry run first; a content agent cannot" do
    body = { kind: "approve_exam", params: { revision_id: @paper.id }, attest_it: WORDS }
    teacher = issue_token("teacher")
    assert_no_difference("Decision.count") { api_as(teacher, "/api/v1/decisions", method: :post, body: body) }
    assert_response :ok, json.inspect
    assert_equal false, json["recorded"]
    assert_difference("Decision.where(kind: 'approve_exam').count", 1) { api_as(teacher, "/api/v1/decisions", method: :post, body: body.merge(confirm: true)) }
    assert_response :created, json.inspect
    api_as(ApiToken.issue!(role: "agent_claude", label: "t"), "/api/v1/decisions", method: :post, body: body.merge(confirm: true))
    assert_response :forbidden
  end

  test "a comment on a paper keeps its subject and leads the teacher to it; a paper he cannot see takes none" do
    approve_exam!(@paper)
    comment = ->(student, path) { Comments::Intake.call(student: student, course_view: Course::StudentView.new(student), params: { client_comment_id: SecureRandom.hex(8), reason: "error", text_it: "Non capisco la b2.", page_path: path }.with_indifferent_access) }
    saved = comment.(@official, "/exams/math.prova-1")
    assert_equal :recorded, saved.status, saved.error
    assert_equal [ "exam", @subject ], [ saved.comment.page_kind, saved.comment.subject ]
    assert_equal [ "math.prova-1", "/teacher/exams/math.prova-1" ], Comments::Place.new(saved.comment).then { |place| [ place.exam_key, place.link ] }
    assert_equal :invalid, comment.(@official, "/exams/math.prova-2").status
    assert_equal :recorded, comment.(@trial, "/exams/math.prova-2").status
  end
end
