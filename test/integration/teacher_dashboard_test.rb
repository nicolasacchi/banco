require "test_helper"
require_relative "../support/multi_user"
require_relative "../support/decision_world"
require_relative "../support/topic_world"
require_relative "../support/arbiter_rows"
require_relative "../support/practice_rows"
require_relative "../support/exam_world"

# D-242: the teacher's home is a dashboard. "Da fare adesso", one row per subject, links that open in a new tab,
# a cheap digest of the ledger and the two small endpoints the open page polls.
class TeacherDashboardTest < ActionDispatch::IntegrationTest
  include MultiUser
  include DecisionWorld
  include TopicWorld
  include ArbiterRows
  include PracticeRows

  setup do
    build_decision_world
  end

  def page(path, headers: TEACHER) = on(:web, path, headers: headers, remote_addr: EDGE)

  def blocker_finding
    revision = @world[:revisions]["normalized_text"]
    ReviewFinding.create!(item_revision: revision, source: "blind_solve", blind_solve: BlindSolve.create!(item_revision: revision, agent_session: @session, answers_json: "[]", results_json: "[]"),
                          severity: "blocker", code: "E-BLIND-SOLVE-MISMATCH", instance: 1, field: "instances/1", quote: "x", problem_it: "Non torna.", fix_it: "Controlla.")
  end

  def decide_row!(kind, payload)
    Decision.create!(kind: kind, subject: @subject, payload_json: payload.to_json, request_id: SecureRandom.uuid, teacher_login: "owner", groups: "banco-teacher", remote_addr: EDGE)
  end

  test "the cached digest is shared for a few seconds and fresh=1 reads the current value" do
    silence = Teacher::DashboardDigest
    silence.reset_cache!
    first = silence.cached
    assert_equal first, silence.current
    assert_match(/\A\h{16}\z/, first)
    page("/teacher/dashboard/state?fresh=1")
    assert_response :success
    assert_equal silence.current, JSON.parse(response.body)["digest"]
  end

  test "the digest is stable and changes for a decision, a finding, an assessment, a topic and an attempt, not for the heartbeat" do
    digest = Teacher::DashboardDigest.current
    assert_equal digest, Teacher::DashboardDigest.current
    Teacher::Minutes.record("home", now: 5.minutes.ago)
    AppEvent.create!(kind: Teacher::Minutes::KIND, payload_json: { unit: "home" }.to_json)
    assert_equal digest, Teacher::DashboardDigest.current, "the heartbeat of the teacher's minutes is not a change"

    changes = [
      -> { decide_row!("approve_skill_graph", revision_id: @graph.id) },
      -> { @finding = blocker_finding },
      -> { assess!(@finding, "finding_right") },
      -> { build_topic_world },
      -> { Attempt.create!(student: @student, context: "diagnosis", client_attempt_id: "c-2", item_instance: @short.instances.first, raw: "x", source: "text", answered_at: Time.current) },
      -> { AppEvent.create!(kind: "warmup_completed", student: @student) }
    ]
    changes.each_with_index do |change, i|
      change.call
      now = Teacher::DashboardDigest.current
      assert_not_equal digest, now, "change #{i} did not change the digest"
      digest = now
    end
  end

  test "D-400: a contest of a lesson check counts in the strip and changes the digest; it is no «commento nuovo»" do
    build_topic_world
    dashboard = -> { Teacher::Dashboard.new(student: @student).counts }
    assert_equal [ 0, 0 ], dashboard.call.to_h.values_at(:contests, :comments)
    digest = Teacher::DashboardDigest.current
    LessonEvent.create!(student: @student, topic_revision: @topic, lesson_revision: @lesson_revision, kind: "check_contested", card: 1, block: 1,
                        payload_json: JSON.generate(of: 1, try: 1, words: "nome"), client_event_id: "contest-#{SecureRandom.hex(6)}", at: Time.current, created_at: Time.current)
    assert_equal [ 1, 0 ], dashboard.call.to_h.values_at(:contests, :comments)
    assert_not_equal digest, Teacher::DashboardDigest.current
    page("/teacher/dashboard/fragment")
    assert_select "li[data-count=contests] b", "1"
    assert_select "li[data-count=contests] span", "Contestazioni"
    assert_select "li[data-count=comments] b", "0"
  end

  test "D-400, D-433: a practice contest the teacher has not settled counts however old, one she resolved does not" do
    build_topic_world
    item = @topic_items.first
    attempts = Array.new(3) do |i|
      serve = make_serve(@student, @topic, item.instances.order(:id).offset(i).first, skill_key: "math.number")
      make_try(serve, raw: "x", verdict: "wrong")
    end
    attempts.each_with_index do |attempt, i|
      PracticeContest.create!(student: @student, practice_serve: attempt.practice_serve, practice_attempt: attempt, created_at: i == 2 ? 10.days.ago : Time.current)
    end
    assert_equal 3, Teacher::Dashboard.new(student: @student).contests
    Decision.create!(kind: "resolve_attempt", subject: @subject, student: @student, request_id: SecureRandom.uuid, teacher_login: "owner", groups: "banco-teacher", remote_addr: EDGE,
                     payload_json: JSON.generate(attempt_id: attempts[0].id, attempt_kind: "practice", practice_serve_id: attempts[0].practice_serve_id, try_number: 1,
                                                 verdict: "correct", reason_it: "Era giusta."))
    assert_equal 2, Teacher::Dashboard.new(student: @student).contests
  end

  test "D-438: an exam paper that only waits for her is in the list, in the strip and in the digest; one in review, with a blocker or approved is not" do
    extend ExamWorld
    paper = ->(n, **changes) { store_exam!(exam_body("math.prova-1").merge("key" => "math.prova-#{n}", **changes)) }
    digest = -> { Teacher::DashboardDigest.current }
    before = digest.call
    first = paper.call(1)
    after = digest.call
    assert_not_equal before, after
    review_exam!(first)
    assert_not_equal after, digest.call
    paper.call(2)
    review_exam!(paper.call(3), findings: [ exam_finding("blocker") ])
    review_exam!(paper.call(4))
    page("/teacher/dashboard/fragment")
    assert_select "li[data-todo=exams]", 1
    assert_select "li[data-todo=exams] a[href='/teacher/exams#exams-math']", /2 prove d'esame da approvare/
    assert_select "li[data-count=exams] b", "2"
    assert_select "li[data-count=exams] span", "Prove d'esame"

    approve_exam!(first)
    page("/teacher/dashboard/fragment")
    assert_select "li[data-todo=exams] a", /Una prova d'esame da approvare/
    review_exam!(paper.call(1, "title_it" => "Prova 1, seconda versione"))
    page("/teacher/dashboard/fragment")
    assert_select "li[data-count=exams] b", "2", "a newer revision of an approved paper waits too"
    page("/teacher/exams")
    assert_select "#exams-math"
  end

  test "state and fragment answer the teacher and the guest, refuse the student, and are never cached" do
    ENV["BANCO_GUEST_USERS"] = "guest-a@example.test"
    [ TEACHER, GUEST ].each do |headers|
      page("/teacher/dashboard/state", headers: headers)
      assert_response :success
      assert_equal "no-store", response.headers["Cache-Control"]
      assert_match(/\A[0-9a-f]{16}\z/, response.parsed_body["digest"])
      assert response.parsed_body["at"].present?
      page("/teacher/dashboard/fragment", headers: headers)
      assert_response :success
      assert_equal "no-store", response.headers["Cache-Control"]
      assert_select "#todo"
      assert_select "li.subject", Subject.count
      assert_no_match(/<html|<body/i, response.body, "the fragment is the body, not a page")
    end
    [ OFFICIAL, TRIAL ].each do |headers|
      page("/teacher/dashboard/state", headers: headers)
      assert_response :forbidden
      page("/teacher/dashboard/fragment", headers: headers)
      assert_response :forbidden
    end
    on(:web, "/teacher/dashboard/state", remote_addr: "127.0.0.1")
    assert_response :forbidden
    on(:api, "/teacher/dashboard/state")
    assert_response :not_found
  end

  test "the page carries the digest of the moment and the polling values" do
    page("/teacher")
    digest = Teacher::DashboardDigest.current
    assert_select "#dashboard[data-controller=dashboard][data-dashboard-digest-value=?]", digest
    assert_select "#dashboard[data-dashboard-state-url-value='/teacher/dashboard/state']"
    assert_select "#dashboard-newtab[checked]"
    assert_select "#dashboard-live[aria-live=polite]"
  end

  test "Da fare adesso: the release line when all is approved, then Niente da fare adesso" do
    approve_graph_row!
    make_blueprint_approvable!
    decide_row!("approve_blueprint", revision_id: @blueprint.id)
    decide_row!("confirm_grade", attempt_id: @attempt.id, grade_proposal_id: @proposal.id, passed: true)
    page("/teacher/dashboard/fragment")
    assert_select "#todo-list li", 1
    assert_select "li[data-todo=release]", "Puoi aprire la diagnosi. Manca ancora: il consenso."
    assert_select "li[data-todo=release] a[href='#release-state']:not([target])"
    assert_select "#todo-empty", 0
    decide_row!("record_consent", {})
    page("/teacher/dashboard/fragment")
    assert_select "li[data-todo=release]", "Puoi aprire la diagnosi."
    assert_select "#release-state", /Prova dei comandi: non fatta \(facoltativa\)/
    AppEvent.create!(kind: "warmup_completed", student: @student)
    page("/teacher/dashboard/fragment")
    assert_select "#release-state", /Prova dei comandi: fatta \(facoltativa\)/
    decide_row!("release_diagnosis", {})
    page("/teacher/dashboard/fragment")
    assert_select "#todo-list", 0
    assert_select "#todo-empty", "Niente da fare adesso."
  end

  test "Da fare adesso: failed jobs and a late backup are lines of the installation, and nothing else when all is well (D-369)" do
    page("/teacher/dashboard/fragment")
    assert_select "li[data-todo=jobs]", 0
    assert_select "li[data-todo=backup]", 0

    jobs = { status: "failed", failed_24h: { total: 3, by_class: { "SpeakLessonRevisionJob" => 2, "SearchEmbedJob" => 1 } }, speech: { ready: 0, scheduled: 0, oldest_ready_minutes: nil } }
    late = { status: "stale", age_hours: 40.3, max_age_hours: 36, newest: "2026-11-17/production.sqlite3.gz", newest_mb: 60.1 }
    Health.stub(:jobs, jobs) do
      Health.stub(:backup, late) do
        page("/teacher/dashboard/fragment")
        assert_select "li[data-todo=jobs]", "3 lavori in background sono falliti nelle ultime 24 ore: SpeakLessonRevisionJob (2) e SearchEmbedJob (1)."
        assert_select "li[data-todo=backup]", "L'ultima copia di sicurezza ha 40 ore."
        assert_select "#todo-empty", 0
      end
      Health.stub(:backup, { status: "missing", dir_present: false }) do
        page("/teacher/dashboard/fragment")
        assert_select "li[data-todo=backup]", "Non trovo nessuna copia di sicurezza."
      end
    end
    Health.stub(:backup, { status: "ok", age_hours: 3.0, max_age_hours: 36 }) do
      page("/teacher/dashboard/fragment")
      assert_select "li[data-todo=backup]", 0
    end
  end

  test "the list is ordered: findings, then graph and test, then topics, then corrections; each line has the subject, the count and one link" do
    approve_graph_row!
    make_blueprint_approvable!
    build_topic_world
    record_viewed!
    page("/teacher/dashboard/fragment")
    kinds = css_select("#todo-list li").map { |li| li["data-todo"] }
    assert_equal %w[test_ready topics corrections], kinds
    assert_select "li[data-todo=topics]", /#{Regexp.escape(@subject.name_it)}: Un argomento del corso da approvare\./
    assert_select "li[data-todo=corrections] a[href='/teacher/corrections']", /correzion/

    finding = blocker_finding
    assess_with_old_second!(finding, "finding_right")
    page("/teacher/dashboard/fragment")
    assert_equal %w[findings topics corrections], css_select("#todo-list li").map { |li| li["data-todo"] }, "the finding comes first and blocks the test, which has no line of its own"
    assert_select "li[data-todo=findings]", /#{Regexp.escape(@subject.name_it)}: Un rilievo da decidere\./
    assert_select "li[data-todo=findings]", /Di cui 1 con un parere chiaro\./
    assert_select "li[data-todo=findings] a[href=?][target=_blank][rel=noopener]", "/teacher/subjects/#{@subject.key}/test#open-findings", "Un rilievo da decidere."
    assert_select "li[data-todo=findings] a[href=?]", "/teacher/subjects/#{@subject.key}/test#follow-opinions-form", "Segui il parere"
  end

  test "a test that only waits for the teacher but cannot be approved says one short reason in Italian" do
    approve_graph_row!
    @blueprint.pinned_item_revision_ids.each { |id| work_item!(ItemRevision.find(id), session: @session) }
    page("/teacher/dashboard/fragment")
    assert_select "li[data-todo=graph]", 0
    assert_select "li[data-todo=test_blocked]", /Il test non si può ancora approvare\. Apri la schermata dell'abilità/
    assert_select "li[data-todo=test_ready]", 0
    assert_select "li.subject[data-subject=#{@subject.key}] [data-blocked]", /Apri la schermata/
  end

  test "every link from the dashboard to a detail page opens in a new tab, anchors in the page do not" do
    approve_graph_row!
    page("/teacher")
    links = css_select("#dashboard-body a").reject { |a| a["href"].start_with?("#") }
    assert_operator links.size, :>, 5
    links.each do |a|
      assert_equal "_blank", a["target"], a["href"]
      assert_equal "noopener", a["rel"], a["href"]
    end
  end

  test "the subject row shows graph, test, course and the students with the official student's diagnosis" do
    build_topic_world
    page("/teacher")
    assert_select "li.subject[data-subject=#{@subject.key}] [data-cell=graph]", /Grafo/
    assert_select "li.subject[data-subject=#{@subject.key}] [data-cell=test]", /Test/
    assert_select "li.subject[data-subject=#{@subject.key}] [data-cell=course]", /Da approvare: \d+\. Approvati: 0\. Da scrivere: \d+\./
    assert_select "li.subject[data-subject=#{@subject.key}] [data-student-cell=student]", /Ultima attività:/
    assert_select "li.subject[data-subject=#{@subject.key}] [data-student-cell=student] a[target=_blank]"
  end

  test "the dashboard leads to the course path: the topics line and the cell open the ready topics, the graph line links to the graph page" do
    build_topic_world
    record_viewed!
    page("/teacher")
    ready = "/teacher/subjects/#{@subject.key}/course?only=ready"
    assert_select "li[data-todo=topics] a[href=?]", ready
    assert_select "li.subject[data-subject=#{@subject.key}] [data-cell=course] a[href=?]", ready, "Rivedi e approva"
    assert_select "li.subject[data-subject=#{@subject.key}] [data-cell=test] li[data-waiting=graph_to_approve] a[href=?]", "/teacher/subjects/#{@subject.key}/graph"
  end

  test "Home builds one Teacher::TestReview per subject for the whole page" do
    make_blueprint_approvable!
    built = 0
    original = Teacher::TestReview.method(:new)
    Teacher::TestReview.define_singleton_method(:new) { |*a, **k, &b| built += 1; original.call(*a, **k, &b) }
    begin
      Teacher::Home.new.rows
    ensure
      Teacher::TestReview.singleton_class.remove_method(:new)
    end
    assert_equal Subject.joins(:blueprint_revisions).distinct.count, built
  end

  test "trial students have a cell with their last activity and the skills they practised" do
    trial = Student.create!(key: "prova-1", kind: "student")
    page("/teacher")
    assert_select "[data-student-cell=prova-1]", /Nessuna attività/
    assert_equal trial.key, css_select("[data-student-cell=prova-1]").first["data-student-cell"]
  end

  test "a guest sees the same dashboard with no form and no button that decides" do
    ENV["BANCO_GUEST_USERS"] = "guest-a@example.test"
    approve_graph_row!
    page("/teacher", headers: GUEST)
    assert_response :success
    assert_select "#todo"
    assert_select "li.subject", Subject.count
    assert_select "form", 0
    assert_select "#read-only-notice"
  end

  test "every teacher page has the broadcast controller, notifying only after a success flash" do
    page("/teacher/subjects/#{@subject.key}/graph")
    assert_select "body[data-controller~=broadcast][data-broadcast-notify-value=false]"
  end

  test "the page after a decision carries notify true; after a refusal it does not" do
    on(:web, "/teacher/skill-graph-revisions/#{@graph.id}/approve", method: :post, headers: TEACHER, params: { authenticity_token: csrf_token, back: "/teacher" }, remote_addr: EDGE)
    page("/teacher")
    assert_select ".flash", /Grafo approvato/
    assert_select "body[data-broadcast-notify-value=true]"
    on(:web, "/teacher/blueprint-revisions/#{@blueprint.id}/approve", method: :post, headers: TEACHER, params: { authenticity_token: csrf_token, back: "/teacher" }, remote_addr: EDGE)
    page("/teacher")
    assert_select ".flash.alert"
    assert_select "body[data-broadcast-notify-value=false]"
  end
end
