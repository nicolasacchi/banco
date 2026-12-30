require "test_helper"
require_relative "../support/course_rows"
require_relative "../support/topic_world"

# D-446, D-447: the operator's exception to «another model than the author». A reviewer or blind-solver session opened in a window of
# `same_model_windows` may read a lesson or an exercise of its own model and counts for the gates; nothing else moves.
class SameModelWindowTest < ActionDispatch::IntegrationTest
  include CourseRows
  include TopicWorld

  OPUS = "claude-opus-5-6".freeze
  INSIDE = Time.utc(2026, 12, 28, 15)
  AFTER = Time.utc(2026, 12, 30, 0, 0, 1)
  LESSON = "lezione.math.window".freeze

  setup do
    @token = ApiToken.issue!(role: "agent_claude", label: "same model window")
    build_course
    @author = session!(:author, OPUS)
    @item = Item.create!(subject: @subject, key: "window-item-1", kind: "practice_item")
    @item_revision = ItemRevision.create!(item: @item, seq: 1, body_json: JSON.generate(schema: "banco.item/1", kind: "practice_item", subject: "math", component: "number"),
                                          file_sessions_json: JSON.generate("item.json" => @author.id), author_session: @author)
    @lesson = Lesson.create!(subject: @subject, key: LESSON, kind: "lezione")
    md = "---\nkey: #{LESSON}\n---\n1"
    @lesson_revision = LessonRevision.create!(lesson: @lesson, seq: 1, source_md: md, source_sha256: Digest::SHA256.hexdigest(md), author_session: @author,
                                              body_json: JSON.generate(LESSON_BODY.merge(key: LESSON, skills: [ "math.number" ])), rules_version: Validation::Rules.version.to_s,
                                              warnings_json: "[]")
  end

  def session!(role, model, at: Time.utc(2026, 12, 27))
    AgentSession.create!(label: "t", role: role.to_s, agent: "test", model: model, created_at: at)
  end

  def refusal(session, thing, revision) = Providers.refusal(session, item: thing, revision: revision)

  test "a session opened in the window reads what its model wrote and counts, also once the window has closed" do
    reviewer = session!(:reviewer, OPUS, at: INSIDE)
    solver = session!(:solver, OPUS, at: INSIDE)
    assert_nil refusal(reviewer, @lesson, @lesson_revision)
    assert_nil refusal(reviewer, @item, @item_revision)
    assert_nil refusal(solver, @item, @item_revision)

    lesson_review = review_lesson!(@lesson_revision, session: reviewer)
    ItemReview.create!(item_revision: @item_revision, agent_session: reviewer, checklist_json: "[]")
    BlindSolve.create!(item_revision: @item_revision, agent_session: solver, answers_json: "[]", results_json: "[]")
    travel_to(AFTER + 30.days) do
      assert_equal [ lesson_review ], @lesson_revision.counting_reviews
      assert LessonSessions.new(@lesson).reviewed?(@lesson_revision)
      assert_equal 1, @item_revision.counting_reviews.size
      assert_equal 1, @item_revision.counting_blind_solves.size
      assert ItemSessions.for(@item).worked?(@item_revision)
    end
  end

  test "before and after the window, and for any other model or role, the usual rule holds" do
    [ session!(:reviewer, OPUS), session!(:reviewer, OPUS, at: AFTER) ].each do |late|
      assert_match(/different model/, refusal(late, @lesson, @lesson_revision))
      assert_match(/different model/, refusal(late, @item, @item_revision))
      assert_not Providers.counting([ review_lesson!(@lesson_revision, session: late) ], @lesson).any?
    end
    assert Providers.counts?(session!(:reviewer, OPUS, at: Time.utc(2026, 12, 30, 12)), [ @author ]), "the second window (D-447)"
    assert_not Providers.counts?(session!(:reviewer, OPUS, at: Time.utc(2027, 1, 1)), [ @author ]), "and its end"
    other = session!(:author, "claude-opus-5-5")
    assert_not Providers.counts?(session!(:reviewer, "claude-opus-5-5", at: INSIDE), [ other ])
    assert_not Providers.same_model_allowed?(session!(:author, OPUS, at: INSIDE))
  end

  test "the exception never makes the reading independent, and never a base" do
    reviewer = session!(:reviewer, OPUS, at: INSIDE)
    assert_not Providers.independent?(reviewer, [ @author ])
    review_lesson!(@lesson_revision, session: reviewer)
    course = CourseRevision.where(subject: @subject).order(:seq).last || build_course_map(subject: @subject)
    topic = TopicRevision.create!(lesson: @lesson, seq: 1, course_revision: course, lesson_revision: @lesson_revision, body_json: JSON.generate(schema: "banco.topic/1", key: LESSON, practice: []))
    Decision.create!(kind: "approve_topic", subject: @subject, request_id: SecureRandom.hex(4), teacher_login: "teacher", remote_addr: "127.0.0.1",
                     payload_json: JSON.generate(topic_revision_id: topic.id, topic: LESSON, seq: 1, lesson_revision_id: @lesson_revision.id))
    md = "---\nkey: #{LESSON}\n---\n2"
    later = LessonRevision.create!(lesson: @lesson, seq: 2, source_md: md, source_sha256: Digest::SHA256.hexdigest(md), author_session: session!(:author, "claude-sonnet-5-6"),
                                   body_json: @lesson_revision.body_json, rules_version: Validation::Rules.version.to_s, warnings_json: "[]")
    assert_nil LessonSessions.new(@lesson).base_of(later)
  end

  test "exam papers and free pages keep the rule" do
    reviewer = session!(:reviewer, OPUS, at: INSIDE)
    [ Exam, Page ].each do |klass|
      thing = klass.new
      stub = Struct.new(:rows) { def sessions(_role) = rows }.new([ @author ])
      ItemSessions.stub(:for, stub) { assert_match(/different model/, Providers.refusal(reviewer, item: thing)) }
    end
  end

  test "the door lets it in, and the teacher reads that the model is the author's" do
    reviewer = session!(:reviewer, OPUS, at: INSIDE)
    on(:api, "/api/v1/lesson-revisions/#{@lesson_revision.id}/review", headers: { "Authorization" => "Bearer #{@token}", "X-Banco-Session" => reviewer.id.to_s })
    assert_response :ok, response.body

    helper = ApplicationController.helpers
    I18n.with_locale(:it) do
      assert_includes helper.session_model_text(reviewer), "lo stesso modello di chi scrive"
      assert_equal OPUS, helper.session_model_text(@author)
    end
  end
end
