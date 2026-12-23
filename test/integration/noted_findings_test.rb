require "test_helper"
require_relative "../support/course_rows"

# D-411, the stance `noted` («Annotato per la prossima revisione»): the author keeps a MINOR finding for the next revision. The finding stays open (`findings list --open`
# still lists it), and `review open` and `lesson-review open` hand the reviewer the noted findings with their severity as filed, so that the same problem is not rated higher.
class NotedFindingsTest < ActionDispatch::IntegrationTest
  include CourseRows

  KEY = "ripasso.math.demo".freeze

  setup do
    @token = ApiToken.issue!(role: "agent_claude", label: "noted findings test")
    build_course
    @author = session!(:author, "claude-opus-5-5")
    @reviewer = session!(:reviewer, "gpt-5.2")
  end

  def session!(role, model) = AgentSession.create!(label: "t", role: role.to_s, agent: "test", model: model)

  def api(path, method: :get, body: nil, as: nil)
    headers = { "Authorization" => "Bearer #{@token}" }
    headers["X-Banco-Session"] = as.id.to_s if as
    on(:api, path, method: method, headers: headers, params: body, as: body ? :json : nil)
  end

  def json = response.parsed_body

  def note(id, as: @author) = api("/api/v1/findings/#{id}/responses", method: :post, body: { response: { stance: "noted", note_it: "Lo sistemo alla prossima revisione." } }, as: as)

  # ---- an item ---------------------------------------------------------------------------------------------------------------------------

  def item_world
    @rev = make_revision("noted-1", "math.number")
    review = ItemReview.create!(item_revision: @rev, agent_session: @reviewer, checklist_json: "[]")
    @minor = ReviewFinding.create!(item_revision: @rev, source: "review", item_review: review, severity: "minor", field: "stem", quote: "x", problem_it: "Lieve.", fix_it: "Ritocca.")
    @major = ReviewFinding.create!(item_revision: @rev, source: "review", item_review: review, severity: "major", field: "stem", quote: "x", problem_it: "Ambiguo.", fix_it: "Chiarisci.")
  end

  test "a noted minor finding is stored and still listed by findings list --open; a major one cannot be noted" do
    item_world
    api("/api/v1/subjects/math/findings?all=1&open=1")
    assert_equal [ @minor.id, @major.id ].sort, json["rows"].map { |r| r["finding_id"] }.sort
    note(@minor.id)
    assert_response :created, json.inspect
    assert_equal "noted", FindingResponse.where(review_finding_id: @minor.id).sole.stance
    api("/api/v1/subjects/math/findings?all=1&open=1")
    row = json["rows"].find { |r| r["finding_id"] == @minor.id }
    assert row, "a noted finding is still open"
    assert_equal "noted", row["response"]["stance"]
    note(@major.id)
    assert_response :unprocessable_entity
    assert_match(/noted is for a minor finding/, json.inspect)
    assert_nil FindingResponse.find_by(review_finding_id: @major.id)
    api("/api/v1/findings/#{@minor.id}/responses", method: :post, body: { response: { stance: "item_right", note_it: "La chiave è giusta." } }, as: @author)
    assert_response :created, json.inspect
    api("/api/v1/subjects/math/findings?all=1&open=1")
    assert_not_includes json["rows"].map { |r| r["finding_id"] }, @minor.id, "a later answer of another stance closes it again"
  end

  test "review open carries the noted findings with the severity as filed, the note and the date; none, no member" do
    item_world
    other = session!(:reviewer, "kimi-k3")
    api("/api/v1/revisions/#{@rev.id}/review", as: other)
    assert_response :ok, json.inspect
    assert_not json.key?("noted_findings")
    assert_not json.key?("noted_findings_guide")
    note(@minor.id)
    api("/api/v1/revisions/#{@rev.id}/review", as: other)
    assert_response :ok, json.inspect
    assert_equal [ @minor.id ], json["noted_findings"].map { |r| r["finding_id"] }
    row = json["noted_findings"].first
    assert_equal [ "minor", @rev.id, 1, "Lieve.", "Ritocca.", "Lo sistemo alla prossima revisione." ], row.values_at("severity", "revision_id", "seq", "problem_it", "fix_it", "note_it")
    assert_match(/\A\d{4}-\d\d-\d\dT/, row["noted_at"])
    assert_equal Review::NotedFindings::GUIDE, json["noted_findings_guide"]
  end

  # ---- a lesson ---------------------------------------------------------------------------------------------------------------------------

  def lesson_world
    @lesson_rev = make_lesson(KEY)
    @lesson_rev = LessonRevision.create!(lesson: @lesson_rev.lesson, seq: 2, source_md: @lesson_rev.source_md, source_sha256: @lesson_rev.source_sha256,
                                         body_json: JSON.generate(JSON.parse(@lesson_rev.body_json).merge("refs" => [])), rules_version: @lesson_rev.rules_version, warnings_json: "[]")
    findings = [ { "severity" => "minor", "quote" => "bilancia", "problem_it" => "Lieve.", "fix_it" => "Ritocca.", "card" => 0 },
                 { "severity" => "major", "quote" => "bilancia", "problem_it" => "Grave.", "fix_it" => "Correggi.", "card" => 2 } ]
    @lesson_review = LessonReview.create!(lesson_revision: @lesson_rev, agent_session: @reviewer, checklist_json: "[]", recomputed_json: "[]", findings_json: JSON.generate(findings))
    @lesson_minor = "L#{@lesson_review.id}-1"
    @lesson_major = "L#{@lesson_review.id}-2"
  end

  test "a noted lesson finding stays open in findings list --lesson --open; a major one cannot be noted" do
    lesson_world
    note(@lesson_minor)
    assert_response :created, json.inspect
    assert_equal "noted", LessonFindingResponse.order(:id).last.stance
    api("/api/v1/subjects/math/findings?kind=lesson&all=1&open=1")
    row = json["rows"].find { |r| r["finding_id"] == @lesson_minor }
    assert row, "a noted lesson finding is still open"
    assert_equal "noted", row["response"]["stance"]
    note(@lesson_major)
    assert_response :unprocessable_entity
    assert_match(/noted is for a minor finding/, json.inspect)
  end

  test "lesson-review open carries the noted findings of the lesson's reviews up to this revision" do
    lesson_world
    other = session!(:reviewer, "kimi-k3")
    api("/api/v1/lesson-revisions/#{@lesson_rev.id}/review", as: other)
    assert_response :ok, json.inspect
    assert_not json.key?("noted_findings")
    note(@lesson_minor)
    api("/api/v1/lesson-revisions/#{@lesson_rev.id}/review", as: other)
    assert_response :ok, json.inspect
    assert_equal [ @lesson_minor ], json["noted_findings"].map { |r| r["finding_id"] }
    row = json["noted_findings"].first
    assert_equal [ "minor", @lesson_rev.id, "Lieve.", "Ritocca.", "Lo sistemo alla prossima revisione.", 0 ], row.values_at("severity", "revision_id", "problem_it", "fix_it", "note_it", "card")
    assert_equal Review::NotedFindings::GUIDE, json["noted_findings_guide"]
  end
end
