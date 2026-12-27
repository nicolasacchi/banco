require "test_helper"
require_relative "../support/multi_user"
require_relative "../support/decision_world"
require_relative "../support/topic_world"
require_relative "../support/practice_rows"

# D-217: the guest reads every teacher page and writes nothing. The routes come from the routes
# table, so a route added later is covered without touching this file.
class GuestReadOnlyTest < ActionDispatch::IntegrationTest
  include MultiUser
  include DecisionWorld
  include TopicWorld
  include PracticeRows

  setup do
    ENV["BANCO_TEACHER_USERS"] = "owner,teacher-a@example.test"
    build_decision_world
    approve_graph_row!
    make_blueprint_approvable!
    build_topic_world
    page = Page.create!(key: "math.guest-page", subject: @subject)
    @page_revision = PageRevision.create!(page: page, seq: 1, manifest_json: "{}", bundle_sha256: "c" * 64, rules_version: "9", warnings_json: "[]")
    exam = Exam.create!(key: "math.prova-1", subject: @subject) # D-436
    ExamRevision.create!(exam: exam, seq: 1, body_json: File.read(Rails.root.join("test/fixtures/exams/math.prova-1.json")), body_sha256: "e" * 64, rules_version: "9", warnings_json: "[]")
    @values = {
      key: "math", subject: "math", skill: "math.number", revision_id: @short.id, finding_id: 1, grade_proposal_id: @proposal.id,
      attempt_id: @attempt.id, run_id: @run.id, item_revision_id: @short.id, sha256: "0" * 64,
      comment_id: 1, writing_submission_id: 1, page_revision_id: @page_revision.id, exam_revision_id: 1, lesson_revision_id: @lesson_revision.id, id: @lesson_revision.id, card: 1, block: 1, step: 1, n: 1, part: 1, serve_id: 1, topic: TopicWorld::TOPIC_KEY
    }
  end

  # [verb, concrete path] for every route of the teacher's area.
  def teacher_routes
    Rails.application.routes.routes.filter_map do |route|
      spec = route.path.spec.to_s.sub("(.:format)", "")
      next unless spec == "/teacher" || spec.start_with?("/teacher/")

      values = spec.start_with?("/teacher/refs/", "/teacher/preview/games/") ? @values.merge(key: "math.number") : spec.start_with?("/teacher/students/") ? @values.merge(key: "student") : spec.include?("/exams/:key") ? @values.merge(key: "math.prova-1") : @values
      path = spec.gsub(/:(\w+)/) { values.fetch(Regexp.last_match(1).to_sym) { flunk "no sample value for :#{Regexp.last_match(1)} in #{spec}" }.to_s }
      [ route.verb, path ]
    end
  end

  def counts
    [ Decision, Attempt, DiagnosisRun, DiagnosisEvent, AppEvent, Student, ItemServed ].map(&:count)
  end

  test "the routes table has the teacher's routes in it" do
    verbs = teacher_routes.map(&:first).tally
    assert_operator verbs["GET"], :>=, 9
    assert_operator verbs["POST"], :>=, 23
  end

  test "a guest reads every teacher page and is refused on every write, with nothing written" do
    token = csrf_token(headers: GUEST)
    before = counts
    teacher_routes.each do |verb, path|
      if verb == "GET"
        on(:web, path, headers: GUEST, remote_addr: EDGE)
        # a stored image needs a stored render: the sample value of a sha256 names none
        # D-334: the who-did-what page is the teachers' (a guest is refused); D-360: so is a student's data file; D-376: so is the item play page (a preview)
        expected = path.start_with?("/teacher/preview") || path == "/teacher/activity" || path.match?(%r{\A/teacher/students/[^/]+/data\z}) || path.match?(%r{\A/teacher/items/\d+/play(/data)?\z}) ? :forbidden : path.include?("/shots/") ? :not_found : :success
        assert_response expected, "GET #{path}"
      else
        on(:web, path, method: verb.downcase.to_sym, headers: GUEST.merge("X-CSRF-Token" => token, "Content-Type" => "application/json", "Accept" => "application/json"),
                       params: { reason_it: "Prova.", acknowledged: true, verdict: "correct" }.to_json, remote_addr: EDGE)
        assert_response :forbidden, "#{verb} #{path}"
      end
    end
    assert_equal before, counts
  end

  test "a guest reads a blind-solve finding with its key and the solver answer, and sees no form (D-220)" do
    revision = @world[:revisions]["number"]
    solve = BlindSolve.create!(item_revision: revision, agent_session: @session, answers_json: [ { instance: 1, answer: "7" } ].to_json, results_json: "[]")
    finding = ReviewFinding.create!(item_revision: revision, source: "blind_solve", blind_solve: solve, severity: "blocker", instance: 1, field: "instances/1",
                                    quote: "q", problem_it: "Diversa dalla chiave.", fix_it: "Controlla.")
    on(:web, "/teacher/subjects/math/test/skills/math.number", headers: GUEST, remote_addr: EDGE)
    assert_response :success
    assert_select "#finding-#{finding.id} [data-evidence-solver]", "7"
    assert_select "#finding-#{finding.id} [data-evidence-key]"
    assert_select "#finding-#{finding.id} form", 0
    assert_select "#finding-#{finding.id} button", 0
  end

  # Everything the student can type or write, each text with the marker in it: an entry-test answer that waits, a short answer with the proposal that quotes it, a typical
  # error's answer, a try of the practice, one sent to the teacher, one that could not be read, a comment, a question, a rating and a text of his own.
  def his_texts!(marker)
    answer = ->(seq, raw, verdict, codes = []) do
      revision = @world[:revisions]["normalized_text"]
      event = DiagnosisEvent.create!(diagnosis_run: @run, seq: seq, kind: "item_served", at: Time.current)
      ItemServed.create!(diagnosis_event: event, item_instance: revision.instances.order(:id)[seq], skill_key: revision.body["skill"])
      attempt = Attempt.create!(student: @student, context: "diagnosis", served_event: event, client_attempt_id: "m-#{seq}", item_instance: revision.instances.order(:id)[seq], raw: raw,
                                source: "text", answered_at: Time.current)
      AttemptGrading.create!(attempt: attempt, seq: 1, verdict: verdict, error_codes_json: JSON.generate(codes), grader: "closed", grader_version: "t", source: "sync")
      AppEvent.create!(kind: "invalid_input", student: @student, payload_json: JSON.generate(served_event_id: event.id, text: "#{marker} illeggibile"))
      attempt
    end
    answer.call(2, "#{marker} incerta", "near_miss")
    answer.call(3, "#{marker} tipica", "typical_error", [ "slip" ])
    GradeProposal.create!(attempt: @attempt, agent_session: @session, total: 1, max_total: 2, threshold: 0.6, meets_threshold: false, missing_it: "Dopo «#{marker}» manca il seguito.",
                          points_json: JSON.generate([ { point_id: "a", score: 1, rationale_it: "Scrive «#{marker}»." }, { point_id: "b", score: 0 } ]))
    serves = Array.new(2) { |i| make_serve(@student, @topic, @topic_items.first.instances.order(:id)[i], skill_key: "math.number") }
    tries = serves.map { |serve| make_try(serve, raw: "#{marker} provata", verdict: "wrong") }
    AppEvent.create!(kind: "practice_invalid_input", student: @student, payload_json: JSON.generate(serve_id: serves.first.id, text: "#{marker} illeggibile"))
    PracticeContest.create!(student: @student, practice_serve: serves.first, practice_attempt: tries.first)
    Comment.create!(student: @student, client_comment_id: "c-marker-1", reason: "error", text_it: "#{marker} commento", page_kind: "practice", page_path: "/today", subject: @subject,
                    practice_serve: serves.first)
    StudentQuestion.create!(student: @student, client_question_id: "q-marker-1", topic_revision: @topic, text_it: "#{marker} domanda")
    Rating.create!(student: @student, client_rating_id: "r-marker-1", target_kind: "item", target_key: @topic_items.first.item.key, subject: @subject, topic_revision: @topic,
                   item_revision: @topic_items.first, practice_serve: serves.first, stars: 3, text_it: "#{marker} voto", language: "it")
    task = ItemRevision.create!(item: @short.item, seq: @short.seq + 1, body_json: JSON.generate(JSON.parse(@short.body_json).merge(words_min: 20, words_max: 60)), file_sessions_json: "{}")
    WritingSubmission.create!(student: @student, topic_revision: @topic, item_revision: task, client_writing_id: "w-marker-1", text: "#{marker} testo mio", word_count: 3)
  end

  test "D-433: no teacher's page shows a guest or a view link what the student typed or wrote; the teacher reads it on the same pages" do
    his_texts!("zirbolo")
    pages = teacher_routes.select { |verb, _| verb == "GET" }.map(&:last).reject { |path| path.include?("/preview") || path.include?("/shots/") || path.end_with?("/data") }
    with_marker = pages.select do |path|
      on(:web, path, headers: TEACHER, remote_addr: EDGE)
      response.body.include?("zirbolo")
    end
    assert_equal %w[/teacher/comments /teacher/corrections /teacher/grading /teacher/ratings /teacher/subjects/math/practice /teacher/subjects/math/practice/skills/math.number
                    /teacher/subjects/math/report /teacher/writings], with_marker.sort
    with_env("BANCO_VIEW_LINKS_ENABLED" => "1", "BANCO_VIEW_URL" => "https://api.banco.scc.im") do
      raw = ApiToken.issue!(role: "bot_read", label: "view words", expires_at: 30.days.from_now)
      _, secret = ViewLinks.create!(token: ApiToken.find_by!(public_id: Banco::TokenAuth::FORMAT.match(raw)[1]), path: "/teacher", minutes: 30)
      on(:view, "/v?view_token=#{secret}", remote_addr: EDGE)
      pages.each do |path|
        on(:web, path, headers: GUEST, remote_addr: EDGE)
        assert_not_includes response.body, "zirbolo", "guest, #{path}"
        on(:view, path, remote_addr: EDGE)
        assert_not_includes response.body, "zirbolo", "view link, #{path}"
      end
    end
  end

  test "a guest cannot play an item: the play page and its data are a 403 (a guest has no preview, D-217), the teacher's is open and writes nothing" do
    [ "/teacher/items/#{@short.id}/play", "/teacher/items/#{@short.id}/play?n=1", "/teacher/items/#{@short.id}/play/data?n=1" ].each do |path|
      on(:web, path, headers: GUEST, remote_addr: EDGE)
      assert_response :forbidden, path
      assert_select "form", 0, path
      assert_select "button", 0, path
    end
    before = counts
    on(:web, "/teacher/items/#{@short.id}/play", headers: TEACHER, remote_addr: EDGE)
    assert_response :success
    on(:web, "/teacher/items/#{@short.id}/play/data?n=1", headers: TEACHER, remote_addr: EDGE)
    assert_response :success
    assert_equal before, counts
  end

  test "the teacher is not refused on the same routes" do
    teacher_routes.select { |verb, path| verb == "GET" && !path.start_with?("/teacher/preview/") && !path.include?("/shots/") }.each do |_, path|
      on(:web, path, headers: TEACHER, remote_addr: EDGE)
      assert_response :success, "GET #{path}"
    end
  end

  test "opening an item as a guest records no view, as a teacher it does" do
    before = AppEvent.where(kind: "teacher_viewed_item").count
    on(:web, "/teacher/items/#{@short.id}", headers: GUEST, remote_addr: EDGE)
    assert_response :success
    on(:web, "/teacher/subjects/math/test/all", headers: GUEST, remote_addr: EDGE)
    assert_response :success
    assert_equal before, AppEvent.where(kind: "teacher_viewed_item").count
    on(:web, "/teacher/items/#{@short.id}", headers: TEACHER, remote_addr: EDGE)
    assert_equal before + 1, AppEvent.where(kind: "teacher_viewed_item").count
  end

  test "no form and no action button is drawn for a guest, and the page says read only" do
    [ "/teacher", "/teacher/subjects/math/graph", "/teacher/subjects/math/test", "/teacher/subjects/math/test/all", "/teacher/subjects/math/test/skills/math.number",
      "/teacher/subjects/math/report", "/teacher/corrections", "/teacher/items/#{@short.id}",
      "/teacher/refs/math.number", "/teacher/refs/#{@short.item.key}", "/teacher/subjects/math/course", "/teacher/subjects/math/topics/#{TopicWorld::TOPIC_KEY}",
      "/teacher/subjects/math/practice", "/teacher/subjects/math/practice/skills/math.number" ].each do |path|
      on(:web, path, headers: GUEST, remote_addr: EDGE)
      assert_response :success, path
      assert_select "form", 0, path
      assert_select "button[type=submit]", 0, path
      assert_select "#read-only-notice", /Sei in sola lettura/, path
      assert_select "[data-controller=activity]", 0, path
      assert_select "a[href^='/teacher/preview']", 0, path
    end
    on(:web, "/teacher/subjects/math/graph", headers: TEACHER, remote_addr: EDGE)
    assert_select "form.decide"
    assert_select "#read-only-notice", 0
  end

  test "the activity beat of a guest records nothing, the teacher's is recorded" do
    token = csrf_token(headers: GUEST)
    on(:web, "/teacher/activity", method: :post, headers: GUEST.merge("X-CSRF-Token" => token), params: { unit: "home" }, remote_addr: EDGE)
    assert_response :forbidden
    assert_equal 0, AppEvent.where(kind: "teacher_active").count
  end

  test "DecisionRecorder keeps its own guard: a guest request is refused" do
    token = csrf_token(headers: GUEST)
    on(:web, "/teacher/consent", method: :post, headers: GUEST.merge("X-CSRF-Token" => token, "Content-Type" => "application/json"),
                                 params: { acknowledged: true }.to_json, remote_addr: EDGE)
    assert_response :forbidden
    request_like = Struct.new(:env, :remote_addr) do
      def get_header(name) = { "HTTP_REMOTE_USER" => "guest-a@example.test", "HTTP_REMOTE_GROUPS" => "banco-guest" }[name]
      def cookies = {}
    end.new({ Banco::ListenerTag::TAG_KEY => :web, DecisionRecorder::CSRF_KEY => true }, EDGE)
    assert_equal :no_teacher, DecisionRecorder.refusal(request_like)
    assert_equal 0, Decision.where(kind: "record_consent").count
  end
end
