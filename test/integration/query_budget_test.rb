require "test_helper"
require_relative "../support/multi_user"
require_relative "../support/public_api_tokens"
require_relative "../support/student_course_world"

# D-428: the pages read the ledger in sets. The ledger only grows (every correction is a new revision with a new approval), so a page whose number of
# queries follows the number of topic revisions, approvals or exercises becomes slower every week. Here the same page is opened in a small course and
# in the same course after it has grown, and it must not ask more. Counts only, no time.
class QueryBudgetTest < ActionDispatch::IntegrationTest
  include StudentCourseWorld
  include MultiUser
  include PublicApiTokens

  STUDENT_PAGES = { "Oggi" => "/today", "Materie" => "/subjects", "a subject" => "/subjects/math", "a topic" => "/topics/#{TOPIC}", "a lesson" => "/topics/#{TOPIC}/lesson",
                    "the practice" => "/topics/#{TOPIC}/practice/#{SKILL}", "Novità" => "/novita", "the schemas" => "/schemas", "the settings" => "/settings",
                    "the diagnosis" => "/diagnosis" }.freeze
  TEACHER_PAGES = { "the Cruscotto" => "/teacher", "the course" => "/teacher/subjects/math/course", "a topic" => "/teacher/subjects/math/topics/#{TOPIC}",
                    "Novità" => "/teacher/changelog", "the comments" => "/teacher/comments", "the contests" => "/teacher/grading" }.freeze
  API_READS = { "teacher home" => "/api/v1/teacher/home", "progress" => "/api/v1/students/student/progress", "next" => "/api/v1/students/student/next",
                "digest" => "/api/v1/digest", "changelog" => "/api/v1/changelog", "status" => "/api/v1/status" }.freeze

  setup do
    ENV["BANCO_TEACHER_USERS"] = "owner"
    build_student_world(approve: false, release: false)
    @topics = []
    @author = agent_session(:author, "model-a")
    grow!(topics: 2, revisions: 2)
    grow!(topics: 0, revisions: 1) # after the release, so that «Novità» has something to say from the start
    @token = issue_token("bot_read")
  end

  test "a student's page asks no more when the course has more revisions, approvals and exercises" do
    assert_same_budget(STUDENT_PAGES) { |path| get_as(OFFICIAL, path) }
  end

  test "nor does a trial student's" do
    assert_same_budget(STUDENT_PAGES) { |path| get_as(TRIAL, path) }
  end

  test "a page of the teacher asks no more either" do
    assert_same_budget(TEACHER_PAGES) { |path| get_as(TEACHER, path) }
  end

  test "nor does a read of the API" do
    assert_same_budget(API_READS) { |path| api_as(@token, path) }
  end

  test "the poll of the open Cruscotto is one query" do
    get_as(TEACHER, "/teacher/dashboard/state")
    assert_equal 1, queries { get_as(TEACHER, "/teacher/dashboard/state") }.size
  end

  private

  def assert_same_budget(pages, &open)
    small = counts(pages, &open)
    grow!(topics: 4, revisions: 5)
    large = counts(pages, &open)
    more = pages.keys.select { |name| large[name].size > small[name].size }
    assert_empty more, more.map { |name| "#{name}: #{small[name].size} queries before, #{large[name].size} after; the most repeated: #{repeated(large[name])}" }.join("\n")
  end

  # {page => its queries}. All the pages are opened once before any counts: the first time they may write (a visit, a lesson opened, the read of a topic),
  # and what one writes another shows (Oggi's «Riprendi» after the lesson).
  def counts(pages)
    pages.each_value { |path| yield path }
    pages.transform_values { |path| queries { yield path }.tap { assert_response :ok, path } }
  end

  # The query cache of the test's one connection outlives a request: it is emptied, so that every question is counted.
  def queries
    ApplicationRecord.connection.clear_query_cache
    found = []
    listener = ->(*, payload) { found << payload[:sql] unless payload[:cached] || %w[SCHEMA TRANSACTION].include?(payload[:name]) }
    ActiveSupport::Notifications.subscribed(listener, "sql.active_record") { yield }
    found
  end

  # The three most asked questions, without their values: where to look.
  def repeated(sql) = sql.map { |s| s.gsub(/\d+/, "N").squish.first(160) }.tally.max_by(3, &:last)

  # ---- a course that grows

  # Every topic there is gets +revisions+ more revisions (new exercises' revisions and a new lesson revision, each reviewed, solved and approved), then
  # +topics+ new topics join the map, which is released again. The last revision of each is approved too, as after a normal week.
  def grow!(topics:, revisions:)
    topics.times { @topics << new_topic!(@topics.size) }
    revisions.times { @topics.each { |topic| revise!(topic) } }
    map = build_course_map(skills: [], topics: @topics.map { |t| { key: t[:key], kind: t[:kind], title_it: t[:title], skills: [ t[:skill] ], minutes: 20, term: 1, after: [] } })
    release_course!(map)
  end

  # The first topic is the one of the world (its pages are opened); the others are like it.
  def new_topic!(n)
    return { key: TOPIC, kind: "ripasso", title: TOPIC_TITLE, skill: SKILL, lesson: @lesson, items: @revisions.map(&:item) } if n.zero?

    key = "lezione.math.crescita-#{n}"
    skill = "math.crescita-#{n}"
    lesson = Lesson.create!(subject: @subject, key: key, kind: "lezione")
    items = Array.new(2) { |i| make_practice_item("crescita-#{n}-#{i + 1}", skill, instances: 2).item }
    { key: key, kind: "lezione", title: "Argomento #{n}", skill: skill, lesson: lesson, items: items }
  end

  def revise!(topic)
    lesson_revision = revise_lesson!(topic)
    items = topic[:items].map { |item| revise_item!(item) }
    revision = TopicRevision.create!(lesson: topic[:lesson], seq: next_seq(TopicRevision.where(lesson: topic[:lesson])), course_revision: @course, lesson_revision: lesson_revision,
                                     body_json: JSON.generate(schema: "banco.topic/1", key: topic[:key], practice: [ { skill: topic[:skill], items: items.map { |r| { item: r.item.key, revision: r.id } } } ]))
    decide!("approve_topic", { topic_revision_id: revision.id, topic: topic[:key], seq: revision.seq, course_revision_id: @course.id, lesson_revision_id: lesson_revision.id,
                               item_revision_ids: items.map(&:id) })
  end

  def revise_lesson!(topic)
    body = lesson_body.merge(key: topic[:key], kind: topic[:kind], title_it: topic[:title], skills: [ topic[:skill] ])
    seq = next_seq(topic[:lesson].revisions)
    revision = LessonRevision.create!(lesson: topic[:lesson], seq: seq, source_md: "---\n", source_sha256: Digest::SHA256.hexdigest("#{topic[:key]} #{seq}"),
                                      rules_version: Validation::Rules.version.to_s, warnings_json: "[]", body_json: JSON.generate(body), author_session: @author)
    finding = { severity: "minor", section: "idea_it", quote: "bilancia", problem_it: "Poco chiaro.", fix_it: "Spiega meglio." }
    LessonReview.create!(lesson_revision: revision, agent_session: agent_session(:reviewer, "model-b"), checklist_json: "[]", recomputed_json: "[]", findings_json: JSON.generate([ finding ]))
    revision
  end

  def revise_item!(item)
    last = item.revisions.order(:seq).last
    body = JSON.parse(last.body_json).merge("note" => "revision #{last.seq + 1}")
    revision = ItemRevision.create!(item: item, seq: last.seq + 1, base_revision_id: last.id, body_json: JSON.generate(body), author_session: @author,
                                    file_sessions_json: JSON.generate("item.json" => @author.id))
    ItemValidation.create!(item_revision: revision, seq: 1, status: "passed", codes_json: "[]", rules_version: Validation::Rules.version.to_s)
    last.instances.first(2).each { |i| ItemInstance.create!(i.attributes.except("id", "item_revision_id").merge(item_revision: revision, fingerprint: Digest::SHA256.hexdigest("#{revision.id} #{i.seed}"))) }
    review = ItemReview.create!(item_revision: revision, agent_session: agent_session(:reviewer, "model-b"), checklist_json: "[]")
    BlindSolve.create!(item_revision: revision, agent_session: agent_session(:solver, "model-b"), answers_json: "[]", results_json: "[]")
    finding = ReviewFinding.create!(item_revision: revision, item_review: review, source: "review", severity: "minor", field: "stem_it", quote: "x", problem_it: "Poco chiaro.", fix_it: "Spiega.")
    FindingAssessment.create!(review_finding: finding, agent_session: agent_session(:arbiter, "claude-opus-5-5"), verdict: "author_right", note_it: "Va bene così.")
    revision
  end

  def next_seq(scope) = (scope.maximum(:seq) || 0) + 1

  def agent_session(role, model) = AgentSession.create!(label: "budget", role: role.to_s, agent: "test", model: model)
end
