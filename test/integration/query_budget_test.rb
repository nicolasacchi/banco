require "test_helper"
require_relative "../support/multi_user"
require_relative "../support/public_api_tokens"
require_relative "../support/games_world"
require_relative "../support/exam_world"
require_relative "../support/finished_run"

# D-428: the pages read the ledger in sets. The ledger only grows (every correction is a new revision with a new approval), so a page whose number of
# queries follows the number of topic revisions, approvals, exercises, tries or comments becomes slower every week. Here the same page is opened in a
# small course and in the same course after everything in it has grown (`grow!`), and it must not ask more. Counts only, no time.
class QueryBudgetTest < ActionDispatch::IntegrationTest
  include GamesWorld
  include ExamWorld
  include MultiUser
  include PublicApiTokens
  include FinishedRun

  GAME = "math.pages-lamps".freeze
  STUDENT_PAGES = { "Oggi" => "/today", "Materie" => "/subjects", "a subject" => "/subjects/math", "a topic" => "/topics/#{TOPIC}", "a lesson" => "/topics/#{TOPIC}/lesson",
                    "the practice" => "/topics/#{TOPIC}/practice/#{SKILL}", "Novità" => "/novita", "the schemas" => "/schemas", "the papers" => "/exams", "the games" => "/games", "a game" => "/games/#{GAME}", "the settings" => "/settings",
                    "the diagnosis" => "/diagnosis" }.freeze
  TEACHER_PAGES = { "the Cruscotto" => "/teacher", "the course" => "/teacher/subjects/math/course", "a topic" => "/teacher/subjects/math/topics/#{TOPIC}",
                    "the test" => "/teacher/subjects/math/test", "Novità" => "/teacher/changelog", "the comments" => "/teacher/comments", "the contests" => "/teacher/grading" }.freeze
  API_READS = { "teacher home" => "/api/v1/teacher/home", "progress" => "/api/v1/students/student/progress", "next" => "/api/v1/students/student/next",
                "digest" => "/api/v1/digest", "changelog" => "/api/v1/changelog", "status" => "/api/v1/status" }.freeze

  setup do
    ENV["BANCO_TEACHER_USERS"] = "owner"
    with_pages_store!
    @lesson2_name = "equations"
    @pinned = Array.new(3) { |n| lamps_page!(key: n.zero? ? GAME : "#{GAME}-#{n}") } # every lesson pins them: each lesson more is more pins to read (D-429)
    build_student_world(approve: false, release: false)
    @topics = []
    @author = agent_session(:author, "model-a")
    @test_items = []
    # The subjects are there from the start (a page has a row for each); what grows is how many of their tests he has played.
    @tests = %w[arte musica storia].each_with_index.map { |key, i| build_ui_subject(key: key, name: key.capitalize, components: %w[number choice], position: 20 + i)[:subject] }
    release_diagnosis!
    @at = 5.days.ago
    grow!(topics: 3, revisions: 2)
    grow!(topics: 0, revisions: 1) # after the release, so that «Novità» has something to say from the start
    @token = issue_token("bot_read")
  end

  teardown { drop_pages_store! }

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

  # D-436: a paper is 20 KB of text. The student's pages ask no more when there are more papers, his subject's page takes from the texts of its own papers the
  # few fields of a card, and no other page touches one, though the dot of «Novità» asks everywhere whether he has a paper.
  test "the papers of a subject are read by its page alone, and more papers are not more queries" do
    pages = STUDENT_PAGES.slice("Oggi", "Materie", "a subject", "a topic", "Novità").merge("another subject" => "/subjects/italian", "the papers" => "/exams", "a paper" => "/exams/math.prova-1")
    exam_course!("italian")
    paper = ->(key) { store_exam!(exam_body("#{key.split(".").first}.prova-1").merge("key" => key)).tap { |revision| approve_exam!(revision) } }
    %w[math.prova-1 italian.prova-1].each(&paper)
    small = counts(pages) { |path| get_as(OFFICIAL, path) }
    %w[math.prova-2 math.prova-3 italian.prova-2 italian.prova-3].each(&paper)
    large = counts(pages) { |path| get_as(OFFICIAL, path) }
    assert_equal small.transform_values(&:size), large.transform_values(&:size)

    texts = large.except("a paper").transform_values { |list| list.grep(/exam_revisions"?\.\*|body_json.*exam_revisions/) }
    assert_equal [ "a subject", "another subject", "the papers" ], texts.reject { |_, list| list.empty? }.keys
    texts.values.flatten.each { |sql| assert_match(/\ASELECT "exam_revisions"."id".* json_extract\(body_json, .* WHERE "exam_revisions"."id" IN \([^()]+\)\z/, sql) }
    asked = texts.values_at("a subject", "another subject", "the papers").map { |list| list.sole[/IN \((.+)\)\z/, 1].split(",").size }
    assert_equal [ 3, 3, 6 ], asked
  end

  # D-438: the teacher's list takes from each text the facts of its card, the Cruscotto opens none to count the papers that wait.
  test "the teacher's list of the papers and the Cruscotto load no whole paper, and more papers are not more queries" do
    pages = { "the papers" => "/teacher/exams", "the course" => "/teacher/subjects/math/course", "the Cruscotto" => "/teacher" }
    exam_course!("italian")
    paper = ->(key) { store_exam!(exam_body("#{key.split(".").first}.prova-1").merge("key" => key)).tap { |revision| review_exam!(revision) } }
    %w[math.prova-1 italian.prova-1].each { |key| approve_exam!(paper.call(key)) }
    paper.call("math.prova-4")
    small = counts(pages) { |path| get_as(TEACHER, path) }
    approve_exam!(paper.call("math.prova-2"))
    %w[math.prova-3 italian.prova-2 italian.prova-3].each(&paper)
    large = counts(pages) { |path| get_as(TEACHER, path) }
    assert_equal small.transform_values(&:size), large.transform_values(&:size)
    large.each { |name, list| assert_empty list.grep(/"exam_(revisions|reviews)"\.\*/), name }
    assert_empty large["the Cruscotto"].grep(/body_json.*exam_revisions/)
    plans = large["the Cruscotto"].grep(/exam_revisions/).flat_map { |sql| ApplicationRecord.connection.select_rows("EXPLAIN QUERY PLAN #{sql.gsub("?", "NULL")}").map(&:last) }
    assert_empty plans.grep(/\ASCAN exam_revisions\b(?!.* USING (COVERING )?INDEX)/)
  end

  # D-430: from a cold disk a row costs a seek and a long text ten pages of the file, so a list opens neither: no page scans the rows of a table that grows
  # with every revision, and none loads the whole row of an exercise's revision (its item.json and its generator).
  LEDGER = %w[decisions topic_revisions course_revisions skill_graph_revisions lesson_revisions item_revisions item_instances item_validations item_reviews blind_solves
              review_findings].join("|").freeze

  test "no list scans a table of the ledger nor loads whole exercises" do
    student = STUDENT_PAGES.values_at("Oggi", "Materie", "a subject", "a topic", "the schemas", "the settings", "the diagnosis").to_h { |path| [ path, OFFICIAL ] }
    teacher = TEACHER_PAGES.values_at("the Cruscotto", "the course").to_h { |path| [ path, TEACHER ] }
    found = student.merge(teacher).flat_map do |path, who|
      get_as(who, path)
      queries { get_as(who, path) }.uniq.filter_map do |sql|
        plan = ApplicationRecord.connection.select_rows("EXPLAIN QUERY PLAN #{sql.gsub("?", "NULL")}").map(&:last)
        scan = plan.grep(/\ASCAN (#{LEDGER})\b(?!.* USING (COVERING )?INDEX)/).first
        "#{path}: #{scan || "whole rows"}: #{sql.first(200)}" if scan || sql.include?('SELECT "item_revisions".* ')
      end
    end
    assert_empty found, found.join("\n")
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

  # +topics+ new topics join, half of them never approved, and TOPIC gets one more exercise; then every topic gets +revisions+ more revisions (new exercises'
  # revisions and a new lesson revision, each reviewed and solved, and approved where the topic is), and the map is released again. The entry test of the
  # subject gets more questions and a new revision, the students practise, the official one writes about it and plays the entry test of one more subject.
  def grow!(topics:, revisions:)
    topics.times { @topics << new_topic!(@topics.size) }
    @topics.first[:items] << make_practice_item("altro-#{Item.count}", SKILL, instances: 2).item
    revisions.times { @topics.each { |topic| revise!(topic) } }
    revise_test!
    [ @trial, @official ].each { |student| practise!(student) }
    play_run(@official, @tests.shift)
    map = build_course_map(skills: [], topics: @topics.map { |t| { key: t[:key], kind: t[:kind], title_it: t[:title], skills: [ t[:skill] ], minutes: 20, term: 1, after: [] } })
    release_course!(map)
  end

  # Three more tries of a student on the exercises of TOPIC, two wrong and one right; the official one comments each and sends one to the teacher.
  def practise!(student)
    topic = TopicRevision.where(lesson: @lesson).order(:seq).last
    items = topic.pinned_item_revision_ids.last(3)
    [ [ items[0], "wrong" ], [ items[1], "correct" ], [ items[2], "wrong" ] ].each do |id, verdict|
      serve = make_serve(student, topic, ItemInstance.where(item_revision_id: id).order(:id).first, skill_key: SKILL, at: @at += 600)
      try = make_try(serve, raw: "9", verdict: verdict, at: @at += 60)
      next unless student == @official

      comment!(serve)
      PracticeContest.create!(student: student, practice_serve: serve, practice_attempt: try, created_at: @at += 60) if verdict == "wrong" && id == items[0]
    end
  end

  def comment!(serve)
    Comment.create!(student: serve.student, client_comment_id: "c-#{SecureRandom.hex(6)}", reason: "error", text_it: "Non torna.", page_kind: "practice",
                    page_path: "/topics/#{TOPIC}/practice/#{SKILL}", subject: @subject, practice_serve: serve, item_instance: serve.item_instance,
                    item_revision: serve.item_instance.item_revision, topic_revision: serve.topic_revision, created_at: @at += 60)
  end

  # Two more questions in the entry test, each with a major finding the teacher has not decided, and a new revision of the test, never approved.
  def revise_test!
    2.times { @test_items << make_revision("prova-#{@test_items.size + 1}", SKILL, instances: 2).item }
    pinned = @test_items.map { |item| revise_item!(item, severity: "major") }
    BlueprintRevision.create!(subject: @subject, skill_graph_revision: @graph, seq: next_seq(BlueprintRevision.where(subject: @subject)),
                              body_json: JSON.generate(schema: "banco.blueprint/1", subject: "math", entries: [ { skill: SKILL, items: pinned.map { |r| r.id.to_s } } ],
                                                       budget: { sitting_minutes: 30, sittings: 2 }))
  end

  # The first topic is the one of the world (its pages are opened); the others are like it, every second one a draft.
  def new_topic!(n)
    return { key: TOPIC, kind: "ripasso", title: TOPIC_TITLE, skill: SKILL, lesson: @lesson, items: @revisions.map(&:item) } if n.zero?

    key = "lezione.math.crescita-#{n}"
    skill = "math.crescita-#{n}"
    lesson = Lesson.create!(subject: @subject, key: key, kind: "lezione")
    items = Array.new(2) { |i| make_practice_item("crescita-#{n}-#{i + 1}", skill, instances: 2).item }
    { key: key, kind: "lezione", title: "Argomento #{n}", skill: skill, lesson: lesson, items: items, draft: n.odd? }
  end

  def revise!(topic)
    lesson_revision = revise_lesson!(topic)
    items = topic[:items].map { |item| revise_item!(item) }
    revision = TopicRevision.create!(lesson: topic[:lesson], seq: next_seq(TopicRevision.where(lesson: topic[:lesson])), course_revision: @course, lesson_revision: lesson_revision,
                                     body_json: JSON.generate(schema: "banco.topic/1", key: topic[:key], practice: [ { skill: topic[:skill], items: items.map { |r| { item: r.item.key, revision: r.id } } } ]))
    return if topic[:draft]

    decide!("approve_topic", { topic_revision_id: revision.id, topic: topic[:key], seq: revision.seq, course_revision_id: @course.id, lesson_revision_id: lesson_revision.id,
                               item_revision_ids: items.map(&:id) })
  end

  def revise_lesson!(topic)
    body = lesson_body.merge("key" => topic[:key], "kind" => topic[:kind], "title_it" => topic[:title], "skills" => [ topic[:skill] ])
    seq = next_seq(topic[:lesson].revisions)
    revision = LessonRevision.create!(lesson: topic[:lesson], seq: seq, source_md: "---\n", source_sha256: Digest::SHA256.hexdigest("#{topic[:key]} #{seq}"),
                                      rules_version: Validation::Rules.version.to_s, warnings_json: "[]", body_json: JSON.generate(body), author_session: @author)
    finding = { severity: "minor", section: "idea_it", quote: "bilancia", problem_it: "Poco chiaro.", fix_it: "Spiega meglio." }
    LessonReview.create!(lesson_revision: revision, agent_session: agent_session(:reviewer, "model-b"), checklist_json: "[]", recomputed_json: "[]", findings_json: JSON.generate([ finding ]))
    revision
  end

  def revise_item!(item, severity: "minor")
    last = item.revisions.order(:seq).last
    body = JSON.parse(last.body_json).merge("note" => "revision #{last.seq + 1}")
    revision = ItemRevision.create!(item: item, seq: last.seq + 1, base_revision_id: last.id, body_json: JSON.generate(body), author_session: @author,
                                    file_sessions_json: JSON.generate("item.json" => @author.id))
    ItemValidation.create!(item_revision: revision, seq: 1, status: "passed", codes_json: "[]", rules_version: Validation::Rules.version.to_s)
    last.instances.first(2).each { |i| ItemInstance.create!(i.attributes.except("id", "item_revision_id").merge(item_revision: revision, fingerprint: Digest::SHA256.hexdigest("#{revision.id} #{i.seed}"))) }
    review = ItemReview.create!(item_revision: revision, agent_session: agent_session(:reviewer, "model-b"), checklist_json: "[]")
    BlindSolve.create!(item_revision: revision, agent_session: agent_session(:solver, "model-b"), answers_json: "[]", results_json: "[]")
    finding = ReviewFinding.create!(item_revision: revision, item_review: review, source: "review", severity: severity, field: "stem_it", quote: "x", problem_it: "Poco chiaro.", fix_it: "Spiega.")
    FindingAssessment.create!(review_finding: finding, agent_session: agent_session(:arbiter, "claude-opus-5-5"), verdict: "author_right", note_it: "Va bene così.")
    revision
  end

  def next_seq(scope) = (scope.maximum(:seq) || 0) + 1

  def agent_session(role, model) = AgentSession.create!(label: "budget", role: role.to_s, agent: "test", model: model)
end
