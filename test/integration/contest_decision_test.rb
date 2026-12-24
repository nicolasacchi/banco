require "test_helper"
require_relative "../support/multi_user"
require_relative "../support/grading_review_world"
require_relative "../support/decision_world"

# D-433: the teacher decides a «Per me va bene così» where she reads it. The page shows the question, his answer, the right one and why the grader said no, and
# posts `resolve_attempt` under the guards of every decision; the contest is open, and counted, until she settles it: not after some days, not because she opened the
# page, not because the exercise has a newer revision. A lesson check has no decision: it is settled when she sends the lesson back or answers his comment on it.
class ContestDecisionTest < ActionDispatch::IntegrationTest
  include MultiUser
  include DecisionWorld
  include GradingReviewWorld

  setup { build_grading_review_world }

  def page(path = "/teacher/grading", headers: TEACHER) = on(:web, path, headers: headers, remote_addr: EDGE)

  def open_refs = css_select("#open-contests .contest").map { |card| card["data-ref"] }
  def ref(attempt) = "practice-#{attempt.id}"
  def lesson_ref = "lesson_check-#{@lesson_contest.id}"
  def count = Teacher::Dashboard.new(student: @official).counts.contests

  # What the form of a card posts for one of its two buttons, as a browser sends it.
  def press(attempt, button, headers: TEACHER, listener: :web)
    page
    form = css_select("#contest-#{ref(attempt)} form.decide").first
    fields = form.css("input[name]").to_h { |i| [ i["name"], i["value"] ] }.merge("verdict" => form.css("button[name=verdict]")[button]["value"])
    on(listener, form["action"], method: :post, headers: headers, params: fields, remote_addr: EDGE)
  end

  # The skill as the practice engine sees it: how many exercises right without help, how many typical errors.
  def counts_of_skill
    input = Practice::Loader.for(@official, subject: @subject, seeds: false)
    Practice::Fold.call(seeds: input.seeds, tries: input.tries, serves: input.serves, skills: [ SKILL ]).fetch(SKILL).counts
  end

  test "an open contest has what she needs to decide: the question as he saw it, his answer, the right one, why the grader said no, his comment and the form" do
    page
    assert_response :success
    assert_equal [ ref(@contested_try), lesson_ref ].sort, open_refs.sort
    assert_select "#contest-#{ref(@contested_try)}" do
      shown = JSON.parse(css_select("#contest-#{ref(@contested_try)} [data-presentation]").first["data-presentation"])
      assert_equal [ "normalized_text", SENTENCE_STEM ], shown.values_at("component", "stem_it").then { |c, stem| [ c, stem || shown["instance_stem_it"] ] }
      assert_not_includes shown.to_json, "don't eat", "the drawing of the question is what he saw"
      assert_select "q[data-student-text]", "play"
      assert_select "[data-contest-key]", /don't eat/
      assert_select "[data-contest-why]", /Sbagliata\.\s+Non è uguale alla risposta giusta/
      assert_select "[data-contest-comment='#{@contest_comment.id}'] a[href='/teacher/comments#comment-#{@contest_comment.id}']"
      assert_select "form[action='/teacher/attempts/#{@contested_try.id}/resolve'] button[name=verdict]", 2
    end
    assert_select "#contest-#{lesson_ref}" do
      assert_select "[data-contest-task]", /Costruisci la frase/
      assert_select "q[data-student-text]", "legge Marco un libro"
      assert_select "[data-contest-key]", "Marco legge un libro"
      assert_select "[data-contest-why]", /Il soggetto va prima del verbo/
      assert_select "form", 0
      assert_select "[data-contest-lesson-help] a[href='/teacher/subjects/math/topics/#{TOPIC}#lesson-send-back']"
    end
  end

  test "«È giusta» counts for him at once, leaves the open ones and the count, and the row says who decided what" do
    assert_equal 2, count
    before = counts_of_skill[:correct_unaided]
    press(@contested_try, 0)
    assert_response :see_other
    assert_equal "/teacher/grading", URI(response.location).path
    payload = JSON.parse(Decision.where(kind: "resolve_attempt").order(:id).last.payload_json)
    assert_equal [ @contested_try.id, "practice", "correct", "Deciso dal docente in «Contestazioni»." ], payload.values_at("attempt_id", "attempt_kind", "verdict", "reason_it")
    assert_equal before + 1, counts_of_skill[:correct_unaided]
    page
    assert_equal [ lesson_ref ], open_refs
    assert_select "#settled-#{ref(@contested_try)}[data-settled=resolved]", /Giusta.*owner.*Deciso dal docente/m
    assert_equal 1, count
  end

  test "«Ha ragione il correttore» gives the grader's own verdict back, with the error he made; a right one has no error" do
    slip = make_try(text_serve(@sentence, 4, at: @text_t), raw: "doesn't eat", verdict: "typical_error", error_codes: [ "does_eat" ], at: @text_t + 60)
    PracticeContest.create!(student: @official, practice_serve: slip.practice_serve, practice_attempt: slip)
    page
    assert_select "#contest-#{ref(slip)} [data-contest-why]", /Errore tipico\.\s+#{SLIP_MESSAGE}/
    press(slip, 1)
    assert_equal [ "typical_error", "does_eat" ], JSON.parse(Decision.order(:id).last.payload_json).values_at("verdict", "error_code")
    assert_equal({ "does_eat" => 1 }, counts_of_skill[:typical])
    decide("/teacher/attempts/#{slip.id}/resolve", { attempt_kind: "practice", verdict: "correct", error_code: "does_eat", reason_it: "Ci ripenso." })
    assert_response :success
    payload = JSON.parse(Decision.order(:id).last.payload_json)
    assert_equal "correct", payload["verdict"]
    assert_not payload.key?("error_code")
  end

  def serve_status(serve) = Practice::Loader.status_of(PracticeServe.find(serve.id), now: @clock.now)

  test "«Ha ragione il correttore» does not open again the exercise whose solution he has seen, and he cannot send the same try twice" do
    assert_equal [ :closed, :contested ], serve_status(@contested_serve).then { |s| [ s.state, s.closed_by ] }
    press(@contested_try, 1)
    assert_equal [ :closed, :solution, %i[after_solution back] ], serve_status(@contested_serve).then { |s| [ s.state, s.closed_by, s.actions ] }
    view = Course::StudentView.new(@official)
    assert_no_difference "PracticeContest.count" do
      assert_equal 409, Practice::Contest.new(student: @official, course_view: view, clock: @clock).call(serve_id: @contested_serve.id).http
    end
    twice = text_serve(@sentence, 5, at: @clock.now) # the solution came with the last try, not with the contest
    %w[play sleep].each_with_index { |raw, i| make_try(twice, try_number: i + 1, raw: raw, verdict: "wrong", at: @clock.now) }
    make_practice_event(@official, "solution_shown", serve: twice, payload: { reason: "after_last_try" }, at: @clock.now)
    assert_equal 200, Practice::Contest.new(student: @official, course_view: view, clock: @clock).call(serve_id: twice.id).http
    press(twice.attempts.reload.max_by(&:try_number), 1)
    assert_equal [ :closed, :wrong ], serve_status(twice).then { |s| [ s.state, s.closed_by ] }
    assert_equal 409, Practice::Contest.new(student: @official, course_view: view, clock: @clock).call(serve_id: twice.id).http
  end

  test "«Ha ragione il correttore» leaves a near miss a near miss: it counts neither way" do
    PracticeContest.create!(student: @official, practice_serve: @near_try.practice_serve, practice_attempt: @near_try)
    page
    assert_select "#contest-#{ref(@near_try)} [data-contest-why]", /Quasi giusta/
    before = counts_of_skill
    press(@near_try, 1)
    assert_equal "near_miss", JSON.parse(Decision.order(:id).last.payload_json)["verdict"]
    assert_equal [ before[:wrong], before[:unrecognised], before[:near_miss] + 1 ], counts_of_skill.values_at(:wrong, :unrecognised, :near_miss)
  end

  test "a page left open does not reverse a decision taken since: it is refused with a sentence; the console decides again on purpose" do
    page
    fields = css_select("#contest-#{ref(@contested_try)} form.decide").first.css("input[name]").to_h { |i| [ i["name"], i["value"] ] }
    path = "/teacher/attempts/#{@contested_try.id}/resolve"
    send_form = ->(verdict) { on(:web, path, method: :post, headers: TEACHER, params: fields.merge("verdict" => verdict), remote_addr: EDGE) }
    send_form.call("correct")
    assert_equal "Risposta risolta.", flash[:notice]
    assert_no_difference "Decision.count" do
      send_form.call("correct") # the button pressed twice
      assert_equal [ "Risposta risolta.", nil ], [ flash[:notice], flash[:alert] ]
      send_form.call("wrong")
      assert_response :see_other
      assert_equal "Questa risposta era già decisa: giusta. La tua scelta di adesso non è stata registrata: la pagina era vecchia.", flash[:alert]
    end
    assert_difference "Decision.count", 1 do
      assert DecisionConsole.call(kind: "resolve_attempt", teacher: "owner", os_user: "operator", reason: "Ripensato.", confirm: true, params: { attempt_id: ref(@contested_try), verdict: "wrong" }).ok
    end

    diagnosis = { "attempt_kind" => "diagnosis", "seen_decision_id" => "", "verdict" => "wrong", "reason_it" => "No.", "back" => "/teacher/corrections" }
    assert_no_difference "Decision.count" do
      on(:web, "/teacher/attempts/#{@diag_resolved.id}/resolve", method: :post, headers: TEACHER, params: fields.slice("authenticity_token").merge(diagnosis), remote_addr: EDGE)
      assert_match(/era già decisa/, flash[:alert])
    end
  end

  test "a dollar he typed is a dollar: only the answer of the maths field and the exercise's own texts are drawn" do
    typed = make_try(text_serve(@word, 4, at: @text_t), raw: "It costs $5, not $7", verdict: "wrong", at: @text_t + 60)
    revision = make_revision("expr-1", SKILL, component: "expression", instances: 1)
    formula = make_try(make_serve(@official, @topic_revision, revision.instances.first, skill_key: SKILL, at: @text_t), raw: "x^2", verdict: "wrong", at: @text_t + 60)
    [ typed, formula ].each { |try| PracticeContest.create!(student: @official, practice_serve: try.practice_serve, practice_attempt: try) }
    make_comment(practice_serve: typed.practice_serve, page_kind: "practice", text_it: "Da $5 a $7.")
    page
    assert_select "#contest-#{ref(typed)} q[data-student-text]:not([data-markup])", "It costs $5, not $7"
    assert_select "#contest-#{ref(typed)} [data-contest-comment] span:not([data-markup])", "Da $5 a $7."
    assert_select "#contest-#{ref(formula)} q[data-student-text][data-markup=inline]", "$x^2$"
    trail = Teacher::PracticeProgress.new(@subject, @official).trail(SKILL)
    assert_equal [ false, true ], [ "It costs $5, not $7", "$x^2$" ].map { |words| trail.find { |step| step.answer == words }.drawn }
  end

  test "a guest, a view link, the student and his computer cannot decide, and nobody without the token, the flag or the web listener" do
    page
    token = css_select("meta[name=csrf-token]").first["content"]
    path = "/teacher/attempts/#{@contested_try.id}/resolve"
    params = { attempt_kind: "practice", verdict: "correct", reason_it: "Va bene." }
    assert_no_difference "Decision.count" do
      page(headers: GUEST)
      assert_equal 2, open_refs.size
      assert_select "form.decide", 0
      assert_select "[data-contest-key]", /don't eat/
      assert_select "#contest-#{ref(@contested_try)} [data-hidden-text]", 2 # the answer and the comment
      assert_not_includes response.body, "legge Marco un libro"
      [ GUEST, OFFICIAL, UNMAPPED, {} ].each do |headers|
        decide(path, params, headers: headers, token: token)
        assert_response :forbidden, headers.inspect
      end
      decide(path, params, headers: TEACHER.merge("Cookie" => "#{DecisionRecorder::DEVICE_COOKIE}=x"), token: token)
      assert_response :forbidden
      decide(path, params, csrf: false)
      assert_response :forbidden
      on(:view, path, method: :post, params: params, remote_addr: EDGE)
      assert_includes [ 403, 404 ], response.status
      decide(path, params, listener: :api, token: token)
      assert_response :not_found
      with_env("BANCO_DECISIONS_ENABLED" => "0") do
        decide(path, params, token: token)
        assert_response :forbidden
        page
        assert_select "#contest-#{ref(@contested_try)} button[name=verdict][disabled]", 2
      end
    end
  end

  test "a contest stays open and counted after weeks, after she opened the page and after a new revision of the exercise; the day of the filter does not hide it" do
    PracticeContest.create!(student: @official, practice_serve: @superseded_try.practice_serve, practice_attempt: @superseded_try, created_at: 1.hour.ago)
    assert_equal 3, count
    travel 40.days do
      page
      page
      assert_equal 3, count
      page("/teacher/grading?since=#{Date.current}")
      assert_equal 3, open_refs.size
      assert_select "#contest-#{ref(@superseded_try)}", /l'esercizio è stato cambiato/
      page("/teacher")
      assert_select "li[data-count=contests] b", "3"
      assert_select "li[data-todo=contests] a[href='/teacher/grading#open-contests']", "3 risposte contestate da decidere."
    end
    Subject.create!(key: "english", name_it: "Inglese", position: 2)
    page("/teacher/grading?subject=english")
    assert_select "#open-contests-empty"
    page("/teacher/grading?student=prova-1")
    assert_select "#open-contests-empty"
  end

  test "a lesson check is settled by the lesson sent back or by an answer to his comment on that check, not by an answer to another one" do
    send_back = ->(revision, at) do
      Decision.create!(kind: "send_back_lesson", subject: @subject, teacher_login: "owner", request_id: SecureRandom.hex(4), remote_addr: "127.0.0.1", created_at: at,
                       payload_json: JSON.generate(lesson_revision_id: revision.id, lesson: TOPIC, reason_code: "wrong_key", comment_it: "Va accettato anche l'altro ordine."))
    end
    send_back.call(@lesson_revision, @lesson_contest.at - 1.day)
    comment = ->(block) { make_comment(page_kind: "lesson", page_path: "/topics/#{TOPIC}/lesson", lesson_revision: @check_revision, card: @check_place[:card], anchor: "card:#{@check_place[:card]}/block:#{block}") }
    other, mine = comment.call(@check_place[:block] + 1), comment.call(@check_place[:block])
    reply = ->(c, kind) { CommentEvent.create!(comment: c, kind: kind, origin: "web", actor: "owner", text_it: ("Ecco." if kind == "reply"), request_id: SecureRandom.hex(4)) }
    reply.call(other, "reply")
    reply.call(mine, "read")
    page
    assert_includes open_refs, lesson_ref, "sent back before, another check's comment answered, his own only read"
    reply.call(mine, "reply")
    page
    assert_not_includes open_refs, lesson_ref
    assert_select "#settled-#{lesson_ref}[data-settled=answered]", /Risposta al commento #{mine.id}.*owner/m

    second = LessonEvent.create!(@lesson_contest.attributes.except("id", "client_event_id").merge("client_event_id" => "e-second-1", "at" => 1.minute.from_now))
    assert_equal 2, count, "sent after the answer: a new one"
    send_back.call(@check_revision, 2.minutes.from_now)
    assert_equal 1, count
    page
    assert_select "#settled-lesson_check-#{second.id}[data-settled=lesson_sent_back]", /Lezione rimandata.*Va accettato anche/m
  end

  test "the home names the comments that wait and the open contests, and the API says the same; with nothing left it says so" do
    page("/teacher")
    waiting = Comment.all.count(&:waiting_for_teacher?)
    assert_operator waiting, :>, 1
    assert_select "li[data-count=comments] b", waiting.to_s
    assert_select "li[data-todo=comments] a[href='/teacher/comments#comment-due']", "#{waiting} commenti senza risposta."
    assert_select "li[data-todo=contests]", 1
    home = Teacher::ApiView.home(Teacher::Dashboard.new(student: @official))
    assert_equal({ "comments" => waiting, "contests" => 2 }, home[:counts].stringify_keys.slice("comments", "contests"))
    assert_equal [ [ "2 risposte contestate da decidere.", 2 ], [ "#{waiting} commenti senza risposta.", waiting ] ],
                 home[:todos].select { |t| %i[contests comments].include?(t[:kind]) }.map { |t| t.values_at(:text_it, :count) }

    digest = Teacher::DashboardDigest.current
    first, *others = Comment.all.to_a
    CommentEvent.create!(comment: first, kind: "read", origin: "web", actor: "owner", request_id: SecureRandom.hex(4))
    assert_not_equal digest, Teacher::DashboardDigest.current
    assert_equal waiting, Teacher::Dashboard.new(student: @official).counts.comments, "one she only read still waits"
    [ first, *others ].each { |c| CommentEvent.create!(comment: c, kind: "resolved", origin: "web", actor: "owner", request_id: SecureRandom.hex(4)) }
    page("/teacher")
    assert_select "li[data-todo=comments]", 0
  end

  test "«Non ho capito» is a comment that waits and that she answers; the student finds the answer among his" do
    headers = { "Content-Type" => "application/json", "Accept" => "application/json" }
    on(:web, "/settings", headers: OFFICIAL, remote_addr: EDGE)
    token = css_select("meta[name=csrf-token]").first["content"]
    before = Teacher::Dashboard.new(student: @official).counts.comments
    2.times do # the same press sent twice
      on(:web, "/questions", method: :post, headers: OFFICIAL.merge(headers, "X-CSRF-Token" => token), remote_addr: EDGE,
                             params: { client_question_id: "q-press-0001", topic: TOPIC, lesson_revision_id: @lesson_revision.id, section: "try", exercise: 1, text_it: nil }.to_json)
      assert_response :success
    end
    question = StudentQuestion.sole
    comment = Comment.find_by!(client_comment_id: "question-#{question.id}")
    assert_equal [ "not_understood", nil, "lesson", "/topics/#{TOPIC}/lesson", "try_exercise:1", @subject.id ], comment.attributes.values_at("reason", "text_it", "page_kind", "page_path", "anchor", "subject_id")
    assert_equal before + 1, Teacher::Dashboard.new(student: @official).counts.comments
    cookies.delete("banco_device") # the student's computer decides nothing: she has her own
    page("/teacher/comments")
    assert_select "#comment-#{comment.id} form.comment-reply-form"
    page
    decide_token = css_select("meta[name=csrf-token]").first["content"]
    on(:web, "/teacher/comments/#{comment.id}/reply", method: :post, headers: TEACHER.merge("X-CSRF-Token" => decide_token), params: { text_it: "Guarda la scheda 2." }, remote_addr: EDGE)
    assert_response :see_other
    assert_equal before, Teacher::Dashboard.new(student: @official).counts.comments
    on(:web, "/comments/#{comment.id}", headers: OFFICIAL, remote_addr: EDGE)
    assert_select "#comment-messages", /Guarda la scheda 2/
  end
end
