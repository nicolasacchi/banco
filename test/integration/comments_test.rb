require "test_helper"
require "rake"
require_relative "../support/multi_user"
require_relative "../support/lesson_events_world"

# D-304, comments anywhere (C1): the student's door (what is checked against what the student was shown), "I miei
# commenti", the badge and the Oggi line, the teacher's page and its four actions under the decisions' guards, the
# guest's counts, the console, and the promise that a comment changes nothing else.
class CommentsTest < ActionDispatch::IntegrationTest
  include MultiUser
  include LessonEventsWorld

  JSON_HEADERS = { "Content-Type" => "application/json", "Accept" => "application/json" }.freeze
  MARKER = "parola-segreta-del-commento".freeze

  setup do
    build_student_world(approve: true, release: true)
    ENV["BANCO_DECISIONS_ENABLED"] = "1"
    @saved_forgery = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
  end

  teardown { ActionController::Base.allow_forgery_protection = @saved_forgery }

  def lesson_path = "/topics/#{TOPIC}/lesson"
  def cid = "c-" + SecureRandom.hex(8)

  def token_for(headers, path = "/today")
    on(:web, path, headers: headers, remote_addr: EDGE)
    css_select("meta[name=csrf-token]").first&.[]("content").to_s
  end

  def post_json(headers, path, body = {}, token: nil, listener: :web)
    token ||= token_for(headers)
    on(listener, path, method: :post, headers: headers.merge(JSON_HEADERS, "X-CSRF-Token" => token), params: body.to_json, remote_addr: EDGE)
    response.parsed_body
  end

  def comment_body(**over)
    { client_comment_id: cid, reason: "not_understood", text_it: "Non capisco il passaggio.", page_path: lesson_path, anchor: "card:2/block:1",
      refs: { lesson_revision_id: @lesson_revision.id }, viewport_width: 390, viewport_height: 800, theme: "cream", text_size: "normal" }.merge(over)
  end

  def send_comment(headers = OFFICIAL, **over)
    post_json(headers, "/comments", comment_body(**over))
  end

  def teacher_post(action, comment, params = {}, headers: TEACHER, token: nil, extra: {}, listener: :web)
    token ||= token_for(headers, "/teacher/comments")
    cookies.delete(DecisionRecorder::DEVICE_COOKIE) # the student pages of this test left the student's mark on the jar
    on(listener, "/teacher/comments/#{comment.id}/#{action}", method: :post, headers: headers.merge(JSON_HEADERS, "X-CSRF-Token" => token).merge(extra),
                                                              params: params.to_json, remote_addr: EDGE)
  end

  def other_tables = ActiveRecord::Base.connection.tables - %w[comments comment_events students app_events schema_migrations ar_internal_metadata sqlite_sequence]
  def snapshot = other_tables.to_h { |t| [ t, ActiveRecord::Base.connection.select_value("SELECT COUNT(*) FROM #{t}") ] }

  # ---- the student's door ------------------------------------------------------------------------------

  test "a comment on a lesson card is stored with the places derived by the server" do
    reply = send_comment
    assert_response :success
    assert_equal({ "status" => "recorded" }, reply)
    c = Comment.last
    assert_equal [ "not_understood", "lezione", @official.id, false ], [ c.reason, "lezione", c.student_id, c.trial ]
    assert_equal [ "lesson", lesson_path, "card:2/block:1", 2 ], [ c.page_kind, c.page_path, c.anchor, c.card ]
    assert_equal [ @lesson_revision.id, @topic_revision.id, @subject.id ], [ c.lesson_revision_id, c.topic_revision_id, c.subject_id ]
    assert_equal [ 390, 800, "cream", "normal" ], [ c.viewport_width, c.viewport_height, c.theme, c.text_size ]
    assert_equal "sent", c.state
  end

  test "the same client_comment_id again is recorded once, and a trial student's comment is marked trial" do
    one = cid
    2.times { assert_equal "recorded", send_comment(client_comment_id: one)["status"] }
    assert_equal 1, Comment.where(client_comment_id: one).count
    assert_equal "recorded", send_comment(TRIAL)["status"]
    trial = Comment.order(:id).last
    assert trial.trial
    assert_equal @trial.id, trial.student_id
  end

  test "the same comment sent twice within a minute under two ids is stored once, and the second is answered as recorded (D-388)" do
    assert_equal "recorded", send_comment(client_comment_id: cid)["status"]
    assert_no_difference -> { Comment.count } do
      assert_equal({ "status" => "recorded" }, send_comment(client_comment_id: cid))
      assert_equal "recorded", send_comment(client_comment_id: cid, text_it: "  Non capisco   il passaggio. ")["status"] # spaces do not make it another text
    end
    assert_equal 1, Comment.count
  end

  test "a comment that differs in text, anchor, reason, page or student is another comment" do
    send_comment
    assert_difference -> { Comment.count }, 5 do
      send_comment(text_it: "Un altro testo.")
      send_comment(anchor: "card:2/block:2")
      send_comment(reason: "error")
      send_comment(page_path: "/settings", anchor: nil, refs: {})
      send_comment(TRIAL)
    end
  end

  test "the same comment after two minutes is stored again" do
    send_comment
    travel 3.minutes do
      assert_difference -> { Comment.count }, 1 do
        send_comment
      end
    end
  end

  test "another student's client_comment_id is refused, not overwritten or shown" do
    one = cid
    send_comment(OFFICIAL, client_comment_id: one)
    reply = send_comment(TRIAL, client_comment_id: one)
    assert_equal "invalid", reply["status"]
    assert_equal 1, Comment.count
  end

  test "ids the student was not shown are refused and nothing is written" do
    before = Comment.count
    bad = [
      { refs: { lesson_revision_id: @lesson_revision.id + 1000 } },
      { anchor: "card:99" },
      { anchor: "../etc/passwd" },
      { anchor: "card:2/" + "block:1/" * 9 },
      { reason: "angry" },
      { reason: nil },
      { text_it: "x" * 2001 },
      { page_path: "/teacher/comments" },
      { page_path: "/topics/ripasso.math.nonesiste/lesson", refs: {} },
      { page_path: lesson_path, refs: { served_event_id: 1 } },
      { page_path: lesson_path, refs: { serve_id: 1 } },
      { page_path: "/today", refs: { lesson_revision_id: @lesson_revision.id }, anchor: nil },
      { client_comment_id: "short" },
      { page_path: "/subjects/physics", refs: {}, anchor: nil }
    ]
    bad.each do |over|
      reply = send_comment(OFFICIAL, **over)
      assert_equal "invalid", reply["status"], over.inspect
    end
    assert_equal before, Comment.count
  end

  test "a topic the student cannot see (the course not released) is refused" do
    release_course!(@course, open: false)
    assert_equal "invalid", send_comment["status"]
    assert_equal 0, Comment.count
  end

  test "a comment on a page without a place stores the page only" do
    reply = send_comment(OFFICIAL, page_path: "/settings", anchor: "setting:theme", refs: {})
    assert_equal "recorded", reply["status"]
    c = Comment.last
    assert_equal [ "settings", "setting:theme", nil, nil, nil ], [ c.page_kind, c.anchor, c.lesson_revision_id, c.item_revision_id, c.topic_revision_id ]
  end

  test "a practice comment names a serve of this student; another student's serve is refused" do
    serve = post_json(OFFICIAL, "/practice/serves", { topic: TOPIC, skill: SKILL })
    assert_equal "item", serve["type"]
    path = "/topics/#{TOPIC}/practice/#{SKILL}"
    ok = send_comment(OFFICIAL, page_path: path, anchor: "exercise/item/option:2", refs: { serve_id: serve["serve_id"] })
    assert_equal "recorded", ok["status"]
    c = Comment.last
    row = PracticeServe.find(serve["serve_id"])
    assert_equal [ row.id, row.item_instance_id, row.item_instance.item_revision_id ], [ c.practice_serve_id, c.item_instance_id, c.item_revision_id ]
    assert_equal "invalid", send_comment(TRIAL, page_path: path, refs: { serve_id: serve["serve_id"] })["status"]
    assert_equal "invalid", send_comment(OFFICIAL, page_path: path, refs: { serve_id: 999_999 })["status"]
    assert_equal 1, Comment.count
  end

  test "writing a comment changes no other table: no grade, attempt, serve, event, decision" do
    serve = post_json(OFFICIAL, "/practice/serves", { topic: TOPIC, skill: SKILL })
    token = token_for(OFFICIAL)
    before = snapshot
    post_json(OFFICIAL, "/comments", comment_body, token: token)
    post_json(OFFICIAL, "/comments", comment_body(page_path: "/topics/#{TOPIC}/practice/#{SKILL}", refs: { serve_id: serve["serve_id"] }, anchor: nil), token: token)
    assert_equal 2, Comment.count
    assert_equal before, snapshot
  end

  test "the teacher, a guest, an unmapped login and no login cannot write a comment, and the API listener has no such route" do
    [ TEACHER, GUEST, UNMAPPED, {} ].each do |who|
      token = who.empty? ? "x" : token_for(who, "/teacher")
      on(:web, "/comments", method: :post, headers: who.merge(JSON_HEADERS, "X-CSRF-Token" => token.to_s), params: comment_body.to_json, remote_addr: EDGE)
      assert_includes [ 403, 422 ], response.status, who.inspect # 422: no token to give (the 403 page has none)
    end
    on(:api, "/comments", method: :post, headers: JSON_HEADERS, params: comment_body.to_json)
    assert_response :not_found
    assert_equal 0, Comment.count
  end

  test "without a CSRF token the student's post is refused" do
    on(:web, "/comments", method: :post, headers: OFFICIAL.merge(JSON_HEADERS), params: comment_body.to_json, remote_addr: EDGE)
    assert_not_equal 200, response.status
    assert_equal 0, Comment.count
  end

  test "the teacher's preview writes none: no route, and no comment box in its pages" do
    on(:web, "/teacher/preview/comments", method: :post, headers: TEACHER.merge(JSON_HEADERS), params: comment_body.to_json, remote_addr: EDGE)
    assert_response :not_found
    on(:web, "/teacher/preview", headers: TEACHER, remote_addr: EDGE)
    assert_response :success
    assert_select "#comment-root", 0
    assert_select "[data-comment-open]", 0
    assert_equal 0, Comment.count
  end

  # ---- I miei commenti ---------------------------------------------------------------------------------

  test "the student sees only their own comments, with state; a trial student's are theirs alone" do
    send_comment(OFFICIAL, text_it: "Del ragazzo #{MARKER}")
    send_comment(TRIAL, text_it: "Della prova segreta")
    on(:web, "/comments", headers: OFFICIAL, remote_addr: EDGE)
    assert_response :success
    assert_select "#my-comments li", 1
    assert_includes response.body, MARKER
    assert_not_includes response.body, "Della prova segreta"
    assert_select ".comment-state", "Inviato"
    on(:web, "/comments", headers: TRIAL, remote_addr: EDGE)
    assert_includes response.body, "Della prova segreta"
    assert_not_includes response.body, MARKER
    on(:web, "/comments/#{Comment.where(student: @trial).last.id}", headers: TRIAL, remote_addr: EDGE)
    assert_includes response.body, "Account di prova"
  end

  test "a reply shows as a badge and in Oggi; the list does not mark it seen, opening its conversation does" do
    send_comment(OFFICIAL, text_it: "Non capisco")
    comment = Comment.last
    teacher_post("reply", comment, { text_it: "Guarda la scheda 2." })
    assert_response :redirect
    on(:web, "/today", headers: OFFICIAL, remote_addr: EDGE)
    assert_select "#comment-replies", /Il docente ti ha risposto/
    assert_select "#comments-badge", "1"
    on(:web, "/comments", headers: OFFICIAL, remote_addr: EDGE)
    assert_select "#comment-#{comment.id}[data-unread=true] .cm-dot", 1
    assert_select "#comment-#{comment.id} .cm-preview", /Docente: Guarda la scheda 2\./
    assert_select "#comment-#{comment.id} .comment-state", "Risposto"
    assert_select "#comments-badge", "1", "the list shows the reply, it does not mark it seen"
    assert_equal "reply", comment.events.reload.last.kind
    on(:web, "/comments/#{comment.id}", headers: OFFICIAL, remote_addr: EDGE)
    assert_select ".cm-msg[data-from=teacher] .cm-bubble", /Guarda la scheda 2\./
    assert_select "#comments-badge", 0, "the conversation that shows the reply has marked it seen"
    assert_equal "reply_seen", comment.events.reload.last.kind
    on(:web, "/today", headers: OFFICIAL, remote_addr: EDGE)
    assert_select "#comment-replies", 0
    assert_select "#comments-badge", 0
    on(:web, "/comments", headers: OFFICIAL, remote_addr: EDGE)
    assert_select "#comment-#{comment.id}[data-unread=false] .cm-dot", 0
    # another student never has the badge
    on(:web, "/today", headers: TRIAL, remote_addr: EDGE)
    assert_select "#comments-badge", 0
  end

  test "the comment control is on every student page" do
    %w[/today /subjects /settings /search /comments /diagnosis /diagnosis/warmup].each do |path|
      on(:web, path, headers: OFFICIAL, remote_addr: EDGE)
      assert_select "#comment-root[data-controller=comment]", 1, path
      assert_select "[data-comment-open]", minimum: 1
    end
    [ "/topics/#{TOPIC}", lesson_path, "/topics/#{TOPIC}/practice/#{SKILL}", "/subjects/math" ].each do |path|
      on(:web, path, headers: OFFICIAL, remote_addr: EDGE)
      assert_select "#comment-root", 1, path
    end
    on(:web, lesson_path, headers: OFFICIAL, remote_addr: EDGE)
    assert_select "#lesson-root[data-comment-lesson-revision-id='#{@lesson_revision.id}']"
  end

  test "a comment of 1500 or 2000 characters is recorded and 2001 is refused; the box and the composer say 2000 (D-361)" do
    [ 1500, 2000 ].each { |n| assert_equal "recorded", send_comment(OFFICIAL, text_it: "x" * n)["status"], n.to_s }
    assert_equal [ 1500, 2000 ], Comment.order(:id).map { |c| c.text_it.length }
    answer = send_comment(OFFICIAL, text_it: "x" * 2001)
    assert_equal [ "invalid", "text_it" ], answer.values_at("status", "error")
    assert_equal 2, Comment.count
    on(:web, "/today", headers: OFFICIAL, remote_addr: EDGE)
    assert_select "textarea#comment-text[maxlength='2000']"
  end

  test "a follow-up of 1500 or 2000 characters is recorded and 2001 is refused" do
    comment = answered_comment
    [ 1500, 2000 ].each { |n| student_reply(comment, "y" * n) }
    assert_equal [ 1500, 2000 ], comment.events.reload.select { |e| e.kind == "student_reply" }.map { |e| e.text_it.length }
    student_reply(comment, "y" * 2001)
    assert_equal 2, comment.events.reload.count { |e| e.kind == "student_reply" }
    on(:web, "/comments/#{comment.id}", headers: OFFICIAL, remote_addr: EDGE)
    assert_select "#conversation[data-comment-thread-max-value='2000']"
  end

  # ---- D-361: a comment from every page ----------------------------------------------------------------

  test "the comment control is also on privacy, account, the conversation and the student's own 404, and the box files a 404 under what was asked" do
    answered = answered_comment
    [ "/privacy", "/account", "/comments/#{answered.id}", "/civics" ].each do |path|
      on(:web, path, headers: OFFICIAL, remote_addr: EDGE)
      assert_select "#comment-root[data-controller=comment]", 1, path
      assert_select "[data-comment-open]", { minimum: 1 }, path
    end
    { "/subjects/nonesiste" => "/not-found/subjects/nonesiste", "/topics/ripasso.math.nonesiste" => "/not-found/topics/ripasso.math.nonesiste",
      "/topics/ripasso.math.nonesiste/lesson" => "/not-found/topics/ripasso.math.nonesiste/lesson", "/topics/#{TOPIC}/practice/math.nonesiste" => "/not-found/topics/#{TOPIC}/practice/math.nonesiste",
      "/comments/9999999" => "/not-found/comments/9999999" }.each do |path, filed|
      on(:web, path, headers: OFFICIAL, remote_addr: EDGE)
      assert_response :not_found, path
      assert_select "#error-page[data-status=not_found]", 1, path
      assert_select "#comment-root[data-comment-page-path-value='#{filed}']", 1, path
      assert_select "[data-comment-open]", { minimum: 1 }, path
      assert_select "#student-menu-open", 1
      answer = send_comment(OFFICIAL, page_path: filed, anchor: "page", refs: {}, text_it: "Non si apre.")
      assert_equal "recorded", answer["status"], path
      assert_equal [ "not_found", filed ], Comment.order(:id).last.then { |c| [ c.page_kind, c.page_path ] }
    end
    # a request that is no page (a POST) is still the bare 404
    on(:web, "/topics/ripasso.math.nonesiste/lesson/exercises/1/solution", method: :post, headers: OFFICIAL.merge("X-CSRF-Token" => token_for(OFFICIAL)), remote_addr: EDGE)
    assert_response :not_found
    assert_no_match(/comment-root/, response.body)
  end

  test "a comment on the civics page is filed under civics, and an address with a space or a query is no page" do
    assert_equal "recorded", send_comment(OFFICIAL, page_path: "/civics", anchor: nil, refs: {})["status"]
    assert_equal [ "civics", "/civics" ], Comment.last.then { |c| [ c.page_kind, c.page_path ] }
    [ "/not-found/a b", "/not-found?x=1", "/not-foundx", "/civics/x" ].each do |path|
      assert_equal "invalid", send_comment(OFFICIAL, page_path: path, anchor: nil, refs: {})["status"], path
    end
  end

  # ---- the teacher's page and actions ---------------------------------------------------------------------

  test "the teacher sees the comments and the questions; a guest sees the counts and no text" do
    send_comment(OFFICIAL, text_it: "Testo #{MARKER}")
    StudentQuestion.create!(student: @official, client_question_id: "q-" + SecureRandom.hex(6), text_it: "Domanda vecchia", created_at: Time.current)
    on(:web, "/teacher/comments", headers: TEACHER, remote_addr: EDGE)
    assert_response :success
    assert_includes response.body, MARKER
    assert_includes response.body, "Domanda vecchia"
    assert_select "[data-comment]", 1
    assert_select "#menu-comments"
    on(:web, "/teacher/comments", headers: GUEST, remote_addr: EDGE)
    assert_response :success
    assert_not_includes response.body, MARKER
    assert_not_includes response.body, "Domanda vecchia"
    assert_select "#comment-counts li[data-state=sent]", /Nuovi: 1/
    assert_select "#comment-counts li[data-state=questions]", /1/
    assert_select "#comment-inbox", 0
    [ OFFICIAL, TRIAL ].each do |who|
      on(:web, "/teacher/comments", headers: who, remote_addr: EDGE)
      assert_response :forbidden
    end
  end

  test "the teacher's page filters by state, reason, who and kind of place" do
    send_comment(OFFICIAL, reason: "error", text_it: "Uno")
    send_comment(TRIAL, reason: "like", text_it: "Due", page_path: "/settings", anchor: nil, refs: {})
    on(:web, "/teacher/comments?reason=like", headers: TEACHER, remote_addr: EDGE)
    assert_select "[data-comment]", 1
    assert_select "[data-reason=like]"
    on(:web, "/teacher/comments?who=trial", headers: TEACHER, remote_addr: EDGE)
    assert_select "[data-comment]", 1
    on(:web, "/teacher/comments?kind=lesson", headers: TEACHER, remote_addr: EDGE)
    assert_select "[data-comment]", 1
    assert_select "[data-reason=error]"
    on(:web, "/teacher/comments?state=answered", headers: TEACHER, remote_addr: EDGE)
    assert_select "[data-comment]", 0
    assert_select "#comments-empty"
  end

  test "reply, read, resolve and reopen are rows of the teacher, in order, with the states derived" do
    send_comment
    c = Comment.last
    teacher_post("read", c)
    assert_response :redirect
    assert_equal "read", c.reload.state
    teacher_post("read", c)
    assert_response :redirect
    on(:web, "/teacher/comments", headers: TEACHER, remote_addr: EDGE)
    assert_select ".flash.alert", /già/, "reading twice is refused with the reason, nothing written"
    assert_equal 1, c.events.count
    teacher_post("reply", c, { text_it: "Prova così." })
    assert_equal "answered", c.reload.state
    reply = c.events.last
    assert_equal [ "reply", "web", "owner", "Prova così." ], [ reply.kind, reply.origin, reply.actor, reply.text_it ]
    teacher_post("reopen", c)
    assert_equal 2, c.events.reload.count, "a reopen of an open comment writes nothing"
    teacher_post("resolve", c)
    assert_equal "closed", c.reload.state
    teacher_post("reply", c, { text_it: "Ancora." })
    assert_equal "closed", c.reload.state, "a closed comment takes no reply until reopened"
    teacher_post("reopen", c)
    assert_equal "answered", c.reload.state
    on(:web, "/teacher/comments", headers: TEACHER, remote_addr: EDGE)
    assert_select "[data-event=reply]", /Prova così\./
  end

  test "an empty, too long or missing reply writes nothing and an unknown comment is a 404" do
    send_comment
    c = Comment.last
    teacher_post("reply", c, { text_it: "   " })
    teacher_post("reply", c, { text_it: "x" * 2001 })
    assert_equal 0, c.events.count
    ghost = Comment.new(id: 99_999)
    teacher_post("reply", ghost, { text_it: "Ciao" })
    assert_response :not_found
  end

  test "the actions are refused without the flag, the token, the group, on a student's computer, for a guest, a student and on the other listeners" do
    send_comment
    c = Comment.last
    good = token_for(TEACHER, "/teacher/comments")
    refusals = lambda do |what, **opts|
      teacher_post("reply", c, { text_it: "No" }, **opts)
      assert_response :forbidden, what
      assert_equal 0, c.events.count, what
    end
    ENV["BANCO_DECISIONS_ENABLED"] = "0"
    refusals.call("flag off", token: good)
    ENV["BANCO_DECISIONS_ENABLED"] = "1"
    refusals.call("no token", token: "wrong")
    refusals.call("guest", headers: GUEST, token: token_for(GUEST, "/teacher/comments"))
    refusals.call("student", headers: OFFICIAL, token: token_for(OFFICIAL))
    refusals.call("trial student", headers: TRIAL, token: token_for(TRIAL))
    refusals.call("student's computer", token: good, extra: { "Cookie" => "#{DecisionRecorder::DEVICE_COOKIE}=student" })
    refusals.call("a login outside the list", headers: { "Remote-User" => "intruder", "Remote-Groups" => "banco-teacher" }, token: good)
    %i[api harness].each do |listener|
      teacher_post("reply", c, { text_it: "No" }, token: good, listener: listener)
      assert_response :not_found, listener.to_s
    end
    assert_equal 0, c.events.count
  end

  test "a guest cannot read a reply through any teacher or student route" do
    send_comment
    c = Comment.last
    teacher_post("reply", c, { text_it: "Risposta #{MARKER}" })
    %w[/teacher/comments /teacher /teacher/findings /teacher/corrections /teacher/students].each do |path|
      on(:web, path, headers: GUEST, remote_addr: EDGE)
      assert_not_includes response.body, MARKER, path
    end
    on(:web, "/comments", headers: GUEST, remote_addr: EDGE)
    assert_response :forbidden
  end

  test "a comment's text is shown escaped" do
    send_comment(OFFICIAL, text_it: "<script>alert(1)</script>")
    on(:web, "/teacher/comments", headers: TEACHER, remote_addr: EDGE)
    assert_not_includes response.body, "<script>alert(1)</script>"
    assert_includes response.body, "&lt;script&gt;"
  end

  test "the teacher's actions change nothing outside the comment tables" do
    send_comment
    c = Comment.last
    token = token_for(TEACHER, "/teacher/comments")
    before = snapshot
    %w[read reply resolve reopen].each { |a| teacher_post(a, c, { text_it: "Ok" }, token: token) }
    assert_equal before, snapshot
  end

  # ---- the student answers the teacher's reply (D-342) -------------------------------------------------

  # A comment written straight into the table, with the time given (the late ones of the teacher's inbox need an old row).
  def plain_comment(student: @official, at: Time.current, reason: "like", text: nil)
    Comment.create!(student: student, client_comment_id: cid, reason: reason, text_it: text, page_kind: "today", page_path: "/today", created_at: at)
  end

  def answered_comment(text: "Non capisco", reply: "Guarda la scheda 2.", headers: OFFICIAL)
    send_comment(headers, text_it: text)
    comment = Comment.where(student: headers == TRIAL ? @trial : @official).order(:id).last
    teacher_post("reply", comment, { text_it: reply })
    comment.reload
  end

  def student_reply(comment, text, headers: OFFICIAL, client_reply_id: "r-" + SecureRandom.hex(8), token: nil, listener: :web, path: nil)
    token ||= token_for(headers, "/today")
    on(listener, path || "/comments/#{comment.id}/reply", method: :post, headers: headers.merge("X-CSRF-Token" => token),
                                                         params: { text_it: text, client_reply_id: client_reply_id }, remote_addr: EDGE)
  end

  test "the student answers the teacher's reply: one student_reply event, the comment is new again, a repeat is recorded once" do
    comment = answered_comment
    assert_equal "answered", comment.state
    id = "r-" + SecureRandom.hex(8)
    2.times { student_reply(comment, "Non ho capito l'esempio.", client_reply_id: id) }
    assert_redirected_to "/comments/#{comment.id}"
    event = comment.events.reload.last
    assert_equal [ "student_reply", "student", @official.key, "Non ho capito l'esempio." ], [ event.kind, event.origin, event.actor, event.text_it ]
    assert_equal 1, comment.events.where(kind: "student_reply").count
    assert_equal "sent", comment.reload.state
    on(:web, "/comments/#{comment.id}", headers: OFFICIAL, remote_addr: EDGE) # follow_redirect! would drop the edge headers
    assert_select "#reply-sent", /Inviato: il docente lo vedrà\./
  end

  test "the conversation draws the thread in order as bubbles with the time, and the composer is there only after a teacher reply" do
    comment = answered_comment(text: "Prima #{MARKER}", reply: "Risposta uno")
    student_reply(comment, "Seguito due")
    teacher_post("reply", comment, { text_it: "Risposta tre" })
    on(:web, "/comments/#{comment.id}", headers: OFFICIAL, remote_addr: EDGE)
    assert_response :success
    assert_select ".cm-msg", 4
    msgs = css_select(".cm-msg").map { |n| [ n["data-from"], n.css(".cm-text").text.squish ] }
    assert_equal [ [ "student", "Prima #{MARKER}" ], [ "teacher", "Risposta uno" ], [ "student", "Seguito due" ], [ "teacher", "Risposta tre" ] ], msgs
    assert_select ".cm-msg .cm-time time", 4
    assert_select ".cm-bubble .comment-reason", 1
    assert_select ".cm-msg[data-from=student] .comment-reason", /Non capisco/
    assert_select ".cm-day", 1
    assert_select ".cm-day", /Oggi/
    assert_select "#reply-window, .cm-window", /Di solito il docente risponde entro 24 ore\./
    assert_select "form.cm-composer[action='/comments/#{comment.id}/reply']" do
      assert_select "textarea[maxlength='2000'][name=text_it]"
      assert_select "button", "Invia"
    end
    assert_select "#conversation[data-controller=comment-thread][data-comment-thread-url-value='/comments/#{comment.id}/reply']"
    assert_select "#comment-back[href='/comments']"
    send_comment(OFFICIAL, text_it: "Senza risposta")
    bare = Comment.where(student: @official).order(:id).last
    on(:web, "/comments/#{bare.id}", headers: OFFICIAL, remote_addr: EDGE)
    assert_select "form.cm-composer", 0
    assert_select "#comment-waiting", /In attesa della risposta del docente\./
    assert_select ".cm-msg", 1
  end

  test "the conversation quotes the place and links back to it only when the page is still there" do
    send_comment(OFFICIAL, text_it: "Qui", page_path: lesson_path, anchor: "card:2/block:1")
    comment = Comment.where(student: @official).last
    on(:web, "/comments/#{comment.id}", headers: OFFICIAL, remote_addr: EDGE)
    assert_select "#comment-place-link[href^='#{lesson_path}']"
    send_comment(OFFICIAL, text_it: "Nel test", page_path: "/comments", anchor: "page", refs: {})
    on(:web, "/comments/#{Comment.where(student: @official).order(:id).last.id}", headers: OFFICIAL, remote_addr: EDGE)
    assert_select "#comment-place-link", 0
    assert_select "h1", /I miei commenti/
  end

  test "a follow-up is refused without a teacher reply, empty, too long, or with no id; the page says so and writes nothing" do
    send_comment
    bare = Comment.last
    student_reply(bare, "Posso scrivere?")
    assert_redirected_to "/comments/#{bare.id}"
    assert_equal 0, bare.events.count
    on(:web, "/comments/#{bare.id}", headers: OFFICIAL, remote_addr: EDGE)
    assert_select "#reply-error"
    answered = answered_comment
    [ "   ", "x" * 2001 ].each { |text| student_reply(answered, text) }
    student_reply(answered, "Ok", client_reply_id: "no")
    assert_equal 1, answered.events.reload.count
    assert_equal "answered", answered.reload.state
  end

  test "the script's reply is JSON: recorded once for a repeat, invalid with the error, missing for another student's comment" do
    comment = answered_comment
    id = "r-" + SecureRandom.hex(8)
    token = token_for(OFFICIAL, "/today")
    reply_json = lambda do |target, body, headers = OFFICIAL|
      on(:web, "/comments/#{target.id}/reply", method: :post, headers: headers.merge(JSON_HEADERS, "X-CSRF-Token" => token), params: body.to_json, remote_addr: EDGE)
      response.parsed_body
    end
    2.times do
      answer = reply_json.call(comment, { text_it: "Non ho capito.", client_reply_id: id })
      assert_response :success
      assert_equal "recorded", answer["status"]
    end
    assert_equal 1, comment.events.reload.where(kind: "student_reply").count
    assert_equal "sent", comment.reload.state
    answer = reply_json.call(comment, { text_it: "x" * 2001, client_reply_id: "r-" + SecureRandom.hex(8) })
    assert_equal [ "invalid", "text_it" ], answer.values_at("status", "error")
    answer = reply_json.call(comment, { text_it: "Ok", client_reply_id: "no" })
    assert_equal "invalid", answer["status"]
    bare = plain_comment
    answer = reply_json.call(bare, { text_it: "Posso?", client_reply_id: "r-" + SecureRandom.hex(8) })
    assert_equal [ "invalid", "no_teacher_reply" ], answer.values_at("status", "error")
    other = Comment.where(student: @trial).first || begin
      send_comment(TRIAL, text_it: "Altro")
      Comment.where(student: @trial).last
    end
    answer = reply_json.call(other, { text_it: "Intruso", client_reply_id: "r-" + SecureRandom.hex(8) })
    assert_response :not_found
    assert_equal "missing", answer["status"]
    assert_equal 0, other.events.reload.count
    assert_equal 2, comment.events.reload.count { |e| %w[reply student_reply].include?(e.kind) }
  end

  test "the list is one row per conversation, the newest activity first, with the last message and who wrote it" do
    old = answered_comment(text: "Vecchio", reply: "Risposta al vecchio")
    send_comment(OFFICIAL, text_it: "Nuovo")
    fresh = Comment.where(student: @official).order(:id).last
    on(:web, "/comments", headers: OFFICIAL, remote_addr: EDGE)
    ids = css_select(".cm-row").map { |n| n["data-comment"].to_i }
    assert_equal [ fresh.id, old.id ], ids
    assert_select "#comment-#{fresh.id} .cm-preview", /Tu: Nuovo/
    assert_select "#comment-#{old.id} .cm-preview", /Docente: Risposta al vecchio/
    assert_select "#comment-#{fresh.id} .cm-row-time", /oggi \d\d:\d\d/
    assert_select "#reply-window", /Di solito il docente risponde entro 24 ore\./
    student_reply(old, "Grazie mille")
    on(:web, "/comments", headers: OFFICIAL, remote_addr: EDGE)
    assert_equal [ old.id, fresh.id ], css_select(".cm-row").map { |n| n["data-comment"].to_i }, "a follow-up brings the conversation back to the top"
    assert_select "#comment-#{old.id} .cm-preview", /Tu: Grazie mille/
  end

  test "the tabs count and filter: all, new replies (unseen teacher messages only), waiting for the teacher, closed" do
    seen = answered_comment(text: "Uno", reply: "Risposta uno")
    on(:web, "/comments/#{seen.id}", headers: OFFICIAL, remote_addr: EDGE) # opening it: seen
    unseen = answered_comment(text: "Due", reply: "Risposta due")
    waiting = plain_comment
    closed = answered_comment(text: "Tre", reply: "Risposta tre")
    teacher_post("resolve", closed)
    on(:web, "/comments", headers: OFFICIAL, remote_addr: EDGE)
    counts = css_select("#comment-tabs [data-tab]").to_h { |n| [ n["data-tab"], n.css(".cm-tab-n").text.to_i ] }
    assert_equal({ "all" => 4, "new" => 2, "waiting" => 1, "closed" => 1 }, counts)
    assert_select "#comment-#{seen.id}[data-unread=false]"
    assert_select "#comment-#{unseen.id}[data-unread=true]"
    assert_select "#comment-#{waiting.id}[data-unread=false]", 1
    {
      "new" => [ closed.id, unseen.id ], "waiting" => [ waiting.id ], "closed" => [ closed.id ], "all" => [ closed.id, waiting.id, unseen.id, seen.id ]
    }.each do |tab, expected|
      on(:web, "/comments?tab=#{tab}", headers: OFFICIAL, remote_addr: EDGE)
      assert_equal expected.sort, css_select(".cm-row").map { |n| n["data-comment"].to_i }.sort, tab
      assert_select "#comment-tabs [data-tab=#{tab}][aria-current=page]"
    end
    assert_select "#comments-empty", 0
    # a student who has nothing: the empty state of each tab
    %w[all new waiting closed].each do |tab|
      on(:web, "/comments?tab=#{tab}", headers: TRIAL, remote_addr: EDGE)
      assert_select "#comments-empty[data-tab=#{tab}]", 1
    end
    on(:web, "/comments?tab=nonsense", headers: OFFICIAL, remote_addr: EDGE)
    assert_select "#comment-tabs [data-tab=all][aria-current=page]"
  end

  test "opening the list marks nothing seen; opening a conversation records reply_seen once and only for an unseen reply" do
    comment = answered_comment
    2.times { on(:web, "/comments", headers: OFFICIAL, remote_addr: EDGE) }
    assert_equal %w[reply], comment.events.reload.map(&:kind)
    2.times { on(:web, "/comments/#{comment.id}", headers: OFFICIAL, remote_addr: EDGE) }
    assert_equal %w[reply reply_seen], comment.events.reload.map(&:kind)
    assert_not comment.unread_reply?
    teacher_post("reply", comment, { text_it: "Ancora una cosa." })
    assert comment.reload.unread_reply?
    on(:web, "/comments", headers: OFFICIAL, remote_addr: EDGE)
    assert_select "#comment-#{comment.id}[data-unread=true]", 1
    on(:web, "/comments/#{comment.id}", headers: OFFICIAL, remote_addr: EDGE)
    assert_equal %w[reply reply_seen reply reply_seen], comment.events.reload.map(&:kind)
  end

  test "a conversation of another student, an unknown one, the teacher, a guest, an unmapped login and the preview are refused" do
    comment = answered_comment
    on(:web, "/comments/#{comment.id}", headers: TRIAL, remote_addr: EDGE)
    assert_response :not_found
    on(:web, "/comments/9999999", headers: OFFICIAL, remote_addr: EDGE)
    assert_response :not_found
    [ TEACHER, GUEST, UNMAPPED, {} ].each do |who|
      on(:web, "/comments/#{comment.id}", headers: who, remote_addr: EDGE)
      assert_includes [ 401, 403 ], response.status, who.inspect
      assert_not_includes response.body, "Guarda la scheda 2", who.inspect
    end
    on(:web, "/teacher/preview/comments/#{comment.id}", headers: TEACHER, remote_addr: EDGE)
    assert_response :not_found
    %i[api harness].each do |listener|
      on(listener, "/comments/#{comment.id}")
      assert_response :not_found, listener.to_s
    end
    assert_equal %w[reply], comment.events.reload.map(&:kind), "refused visits mark nothing seen"
  end

  test "the teacher's inbox says how long each comment has waited, marks those over the limit and counts them" do
    fresh = answered_comment(text: "Risposto", reply: "Fatto")
    waiting = plain_comment(at: 3.hours.ago)
    late = plain_comment(at: 30.hours.ago, reason: "error")
    on(:web, "/teacher/comments", headers: TEACHER, remote_addr: EDGE)
    assert_select "#comment-late-count[data-late='1']", /In ritardo: 1/
    assert_select "#comment-late-count", /Si risponde entro un giorno\./
    assert_select "#comment-#{late.id} [data-late=true]", /In ritardo/
    assert_select "#comment-#{late.id} .comment-waited", /In attesa da 30 ore/
    assert_select "#comment-#{waiting.id} .comment-waited", /In attesa da 3 ore/
    assert_select "#comment-#{waiting.id} [data-late=true]", 0
    assert_select "#comment-#{fresh.id} .comment-waited", 0
    teacher_post("reply", late, { text_it: "Scusa il ritardo." })
    on(:web, "/teacher/comments", headers: TEACHER, remote_addr: EDGE)
    assert_select "#comment-late-count[data-late='0']"
    assert_equal 0, Comments::Inbox.counts["late"]
    on(:web, "/teacher/comments", headers: GUEST, remote_addr: EDGE)
    assert_select "#comment-count-list [data-state=late]"
  end

  test "the answer time is in one config file" do
    assert_equal 24, Comments::ReplyWindow.hours
    assert_equal "Di solito il docente risponde entro 24 ore.", Comments::ReplyWindow.line_it
    assert_equal "un'ora", Comments::ReplyWindow.span_it(3600)
    assert_equal "6 ore", Comments::ReplyWindow.span_it(6 * 3600)
    assert_equal "2 giorni", Comments::ReplyWindow.span_it(48 * 3600)
    assert_equal "meno di un'ora", Comments::ReplyWindow.waited_it(10.minutes.ago)
    assert_equal "2 giorni", Comments::ReplyWindow.waited_it(50.hours.ago)
  end

  test "a follow-up on a closed comment reopens it for the teacher, who can read, reply or close it as usual" do
    comment = answered_comment
    teacher_post("resolve", comment)
    assert_equal "closed", comment.reload.state
    student_reply(comment, "Ma ho ancora un dubbio.")
    assert_equal "sent", comment.reload.state
    teacher_post("read", comment)
    assert_equal "read", comment.reload.state
    teacher_post("reply", comment, { text_it: "Dimmi pure." })
    assert_equal "answered", comment.reload.state
    student_reply(comment, "Grazie.")
    teacher_post("resolve", comment)
    assert_equal "closed", comment.reload.state
  end

  test "only the student's own comment takes a follow-up; the teacher, a guest, an unmapped login, the preview and the other listeners are refused" do
    comment = answered_comment
    before = comment.events.count
    student_reply(comment, "Di un altro", headers: TRIAL)
    assert_response :not_found
    [ TEACHER, GUEST, UNMAPPED, {} ].each do |who|
      token = who.empty? ? "x" : token_for(who, "/teacher")
      student_reply(comment, "No", headers: who, token: token)
      assert_includes [ 403, 404, 422 ], response.status, who.inspect
      assert_not_equal 302, response.status, who.inspect
    end
    student_reply(comment, "No", path: "/teacher/preview/comments/#{comment.id}/reply", headers: TEACHER)
    assert_response :not_found
    %i[api harness].each do |listener|
      student_reply(comment, "No", listener: listener)
      assert_response :not_found, listener.to_s
    end
    on(:web, "/comments/#{comment.id}/reply", method: :post, headers: OFFICIAL, params: { text_it: "Senza token", client_reply_id: "r-" + SecureRandom.hex(8) }, remote_addr: EDGE)
    assert_not_equal 303, response.status
    assert_equal before, comment.events.reload.count
    student_reply(comment, "Mio")
    assert_equal before + 1, comment.events.reload.count
  end

  test "the teacher's page shows the thread with the follow-ups, counts the comment as new, filters it so and lists it first" do
    comment = answered_comment(text: "Domanda", reply: "Prima risposta")
    send_comment(OFFICIAL, text_it: "Un commento più recente")
    student_reply(comment, "Seguito #{MARKER}")
    on(:web, "/teacher/comments", headers: TEACHER, remote_addr: EDGE)
    assert_equal comment.id.to_s, css_select("[data-comment]").first["id"].to_s.delete_prefix("comment-"), "a follow-up brings the old comment to the top"
    assert_select "#comment-#{comment.id}[data-state=sent]"
    assert_select "#comment-#{comment.id} [data-event=reply]", /Prima risposta/
    assert_select "#comment-#{comment.id} [data-event=student_reply]", /Lo studente ha risposto.*Seguito/m
    events = css_select("#comment-#{comment.id} [data-event]").map { |n| n["data-event"] }
    assert_equal %w[reply student_reply], events
    assert_select "[data-tab=sent] .comment-tab-n", "2"
    assert_select "[data-tab=answered] .comment-tab-n", "0"
    on(:web, "/teacher/comments?state=sent", headers: TEACHER, remote_addr: EDGE)
    assert_select "[data-comment]", 2
    on(:web, "/teacher/comments?state=answered", headers: TEACHER, remote_addr: EDGE)
    assert_select "[data-comment]", 0
    teacher_post("read", comment)
    on(:web, "/teacher/comments?state=read", headers: TEACHER, remote_addr: EDGE)
    assert_select "[data-comment]", 1
    on(:web, "/teacher/comments", headers: GUEST, remote_addr: EDGE)
    assert_not_includes response.body, MARKER
  end

  test "the API and the console show the follow-up as an event of origin student" do
    comment = answered_comment(reply: "Risposta")
    student_reply(comment, "Seguito #{MARKER}")
    token = ApiToken.issue!(role: "bot_read", label: "thread test", expires_at: 30.days.from_now)
    on(:api, "/api/v1/comments/#{comment.id}", headers: { "Authorization" => "Bearer #{token}" })
    assert_response :success
    api_event = response.parsed_body["comment"]["events"].last
    assert_equal [ "student_reply", "student", @official.key, "Seguito #{MARKER}" ], api_event.values_at("kind", "origin", "actor", "text_it")
    assert api_event["created_at"].present?
    assert_equal "sent", response.parsed_body["comment"]["state"]
    Rake::Task.clear
    Rails.application.load_tasks
    ENV["ID"] = comment.id.to_s
    out, = capture_io { Rake::Task["banco:comments:show"].reenable; Rake::Task["banco:comments:show"].invoke }
    assert_match(/student_reply\s+student\s+#{@official.key}\s+Seguito/, out)
  ensure
    ENV.delete("ID")
  end

  # ---- the console -------------------------------------------------------------------------------------

  def console(action, **args) = Comments::Console.call(action: action, id: Comment.last.id, teacher: "owner", **args)

  test "the console replies as the teacher: a dry run writes nothing, CONFIRM writes a row with origin console" do
    send_comment
    result = console("reply", text_it: "Dalla console.")
    assert result.ok, result.errors.inspect
    assert_not result.recorded
    assert_equal 0, CommentEvent.count
    result = console("reply", text_it: "Dalla console.", confirm: true)
    assert result.recorded
    e = CommentEvent.last
    assert_equal [ "reply", "console", "owner", "console" ], [ e.kind, e.origin, e.actor, e.remote_addr ]
    assert_equal "answered", Comment.last.state
    result = console("resolve", reason: "Detto a voce.", os_user: "nikpc", confirm: true)
    assert result.ok
    # D-334: a console event keeps the host account that ran it (os_user), as a decision keeps it in its user_agent.
    assert_equal({ "reason_it" => "Detto a voce.", "os_user" => "nikpc" }, JSON.parse(CommentEvent.last.payload_json))
    assert_equal "closed", Comment.last.state
    assert_equal "answered", (console("reopen", confirm: true); Comment.last.state)
  end

  test "the console refuses a login outside the teacher list, the flag off, an empty reply and an unknown id" do
    send_comment
    assert_not Comments::Console.call(action: "reply", id: Comment.last.id, teacher: "intruder", text_it: "No", confirm: true).ok
    ENV["BANCO_DECISIONS_ENABLED"] = "0"
    assert_not console("reply", text_it: "No", confirm: true).ok
    ENV["BANCO_DECISIONS_ENABLED"] = "1"
    assert_not console("reply", text_it: " ", confirm: true).ok
    assert_not Comments::Console.call(action: "reply", id: 99_999, teacher: "owner", text_it: "No", confirm: true).ok
    assert_not console("explode").ok
    assert_equal 0, CommentEvent.count
  end

  test "the rake tasks list, show and reply (dry run first)" do
    Rake::Task.clear
    Rails.application.load_tasks
    send_comment(OFFICIAL, text_it: "Per la console #{MARKER}")
    out, = capture_io { Rake::Task["banco:comments:list"].reenable; Rake::Task["banco:comments:list"].invoke }
    assert_includes out, MARKER
    saved = ENV.to_h.slice("ID", "TEACHER", "TEXT_IT", "CONFIRM")
    ENV.update("ID" => Comment.last.id.to_s, "TEACHER" => "owner", "TEXT_IT" => "Risposta.")
    ENV.delete("CONFIRM")
    out, = capture_io { Rake::Task["banco:comments:show"].reenable; Rake::Task["banco:comments:show"].invoke }
    assert_includes out, "not_understood"
    out, = capture_io { Rake::Task["banco:comments:reply"].reenable; Rake::Task["banco:comments:reply"].invoke }
    assert_match(/dry run/, out)
    assert_equal 0, CommentEvent.count
    ENV["CONFIRM"] = "1"
    out, = capture_io { Rake::Task["banco:comments:reply"].reenable; Rake::Task["banco:comments:reply"].invoke }
    assert_match(/recorded reply/, out)
    assert_equal 1, CommentEvent.count
  ensure
    %w[ID TEACHER TEXT_IT CONFIRM].each { |k| saved&.key?(k) ? ENV[k] = saved[k] : ENV.delete(k) }
  end

  # ---- the agents never read a comment; the tokens of D-327 do ---------------------------------------------

  # D-327 supersedes D-304's "no API route reads a comment": the one door is Api::V1::CommentsController, for the tokens that
  # read (bot_read) and the teacher's (replies, read, resolve, reopen). Nothing else in the API names a comment, but D-333's digest
  # controller, which carries the open comments' count and latest rows (through Comments::ApiRows) in its one-call answer, and D-346's
  # attempts controller (teacher token only), which resolves `comment=ID` to the answers behind a comment.
  test "the API names a comment only in the comments controller of D-327, and the contract only in its six commands" do
    api_routes = Rails.application.routes.routes.select { |r| r.path.spec.to_s.start_with?("/api/") }
    assert_not_empty api_routes
    named = api_routes.select { |route| "#{route.path.spec} #{route.defaults[:controller]}##{route.defaults[:action]}".match?(/comment|repl(y|ies)|reply_seen/i) }
    assert_not_empty named
    assert_equal [ "api/v1/comments" ], named.map { |r| r.defaults[:controller] }.uniq
    offenders = Dir[Rails.root.join("app/controllers/api/**/*.rb").to_s].select { |f| File.read(f).match?(/\bComments?\b|CommentEvent|Comments::|comment_events/) }
    assert_equal [ "app/controllers/api/v1/attempts_controller.rb", "app/controllers/api/v1/comments_controller.rb", "app/controllers/api/v1/digest_controller.rb" ],
                 offenders.map { |f| f.delete_prefix("#{Rails.root}/") }.sort
    commands = JSON.parse(Rails.root.join("contract/commands.json").read)["commands"].map { |c| c["name"] }.grep(/comment/)
    assert_equal [ "comments list", "comments read", "comments reopen", "comments reply", "comments resolve", "comments show" ], commands.sort
  end

  test "an agent token reads nothing of a comment from any parameterless API read" do
    send_comment(OFFICIAL, text_it: "Per il docente #{MARKER}")
    teacher_post("reply", Comment.last, { text_it: "Risposta #{MARKER}" })
    token = ApiToken.issue!(role: "agent_claude", label: "comments test")
    paths = Rails.application.routes.routes.filter_map do |route|
      spec = route.path.spec.to_s.sub("(.:format)", "")
      spec if route.verb == "GET" && spec.start_with?("/api/v1/") && spec.exclude?(":")
    end
    assert_includes paths, "/api/v1/status"
    (paths + [ "/api/v1/search?q=docente" ]).each do |path|
      on(:api, path, headers: { "Authorization" => "Bearer #{token}" })
      assert_not_includes response.body, MARKER, path
    end
    on(:api, "/api/v1/comments", headers: { "Authorization" => "Bearer #{token}" })
    assert_response :forbidden
    assert_equal "token_role", response.parsed_body["reason"]
    assert_not_includes response.body, MARKER
    on(:api, "/api/v1/comments", method: :post, headers: { "Authorization" => "Bearer #{token}", "Content-Type" => "application/json" }, params: { text_it: "x" }.to_json)
    assert_response :not_found # no route creates a comment: the student writes them
  end

  test "the student-facing comment code has no model in its path" do
    files = Dir[Rails.root.join("app/{models/comments,controllers/comments_controller.rb,controllers/teacher/comments_controller.rb}/**/*.rb").to_s] +
            [ Rails.root.join("app/controllers/comments_controller.rb").to_s, Rails.root.join("app/controllers/teacher/comments_controller.rb").to_s ]
    files.uniq.each do |f|
      assert_no_match(/anthropic|openai|llm|Providers\.|AgentSession/i, File.read(f), f)
    end
  end

  # ---- D-397: the number of a comment, and deleting his own before any reply ----------------------------------

  def withdraw(comment, headers: OFFICIAL, token: nil, listener: :web, path: nil)
    token ||= token_for(headers, "/today")
    on(listener, path || "/comments/#{comment.id}/withdraw", method: :post, headers: headers.merge("X-CSRF-Token" => token), remote_addr: EDGE)
  end

  def own_comment(text = "Da cancellare")
    send_comment(OFFICIAL, text_it: text)
    Comment.where(student: @official).order(:id).last
  end

  test "the list, the conversation and the teacher's card show the number the teacher quotes, «n. 101» in Italian and «No. 101» in English" do
    comment = own_comment
    on(:web, "/comments", headers: OFFICIAL, remote_addr: EDGE)
    assert_select "#comment-#{comment.id} .cm-n", "n. #{comment.id}"
    on(:web, "/comments/#{comment.id}", headers: OFFICIAL, remote_addr: EDGE)
    assert_select "#comment-number", "n. #{comment.id}"
    on(:web, "/teacher/comments", headers: TEACHER, remote_addr: EDGE)
    assert_select "#comment-#{comment.id} .comment-number", "Commento #{comment.id}"
    assert_equal "No. 101", I18n.t("comments.number", id: 101, locale: :en)
    assert_equal "n. 101", I18n.t("comments.number", id: 101, locale: :it)
  end

  test "he deletes his own comment before any reply: one student_withdrawn row, gone from his list and conversation, a repeat recorded once, the row kept" do
    comment = own_comment("Da cancellare #{MARKER}")
    on(:web, "/comments/#{comment.id}", headers: OFFICIAL, remote_addr: EDGE)
    assert_select "#comment-withdraw summary", "Cancella"
    assert_select "#comment-withdraw-ask", "Vuoi cancellare questo commento? Poi non lo vedrai più."
    assert_select "form[action='/comments/#{comment.id}/withdraw'] button", "Sì, cancella"
    2.times { withdraw(comment) }
    assert_redirected_to "/comments"
    events = comment.events.reload
    assert_equal [ "student_withdrawn" ], events.map(&:kind)
    assert_equal [ "student", @official.key, nil ], [ events.first.origin, events.first.actor, events.first.text_it ]
    assert_equal "withdrawn", comment.state
    on(:web, "/comments", headers: OFFICIAL, remote_addr: EDGE)
    assert_select "#comment-withdrawn", /Commento cancellato\./
    assert_select "#my-comments li", 0
    assert_not_includes response.body, MARKER
    assert_select ".cm-tab-n", text: "0", count: 4
    on(:web, "/comments/#{comment.id}", headers: OFFICIAL, remote_addr: EDGE)
    assert_response :not_found
    assert_not_includes response.body, MARKER
    assert Comment.exists?(comment.id), "the ledger keeps the row"
    assert_equal 1, CommentEvent.where(comment_id: comment.id).count
  end

  test "the same words sent again after he deleted the comment are a new comment he can see (D-388 does not bring it back)" do
    comment = own_comment("Di nuovo #{MARKER}")
    withdraw(comment)
    send_comment(OFFICIAL, text_it: "Di nuovo #{MARKER}")
    again = Comment.where(student: @official).order(:id).last
    assert_not_equal comment.id, again.id
    assert_not again.withdrawn?
    on(:web, "/comments", headers: OFFICIAL, remote_addr: EDGE)
    assert_select "#my-comments li", 1
    assert_select "#comment-#{again.id}"
  end

  test "once the teacher has replied it cannot be deleted: refused, nothing written, no button, and the conversation stays" do
    comment = answered_comment
    withdraw(comment)
    assert_redirected_to "/comments/#{comment.id}"
    assert_equal %w[reply], comment.events.reload.map(&:kind)
    on(:web, "/comments/#{comment.id}", headers: OFFICIAL, remote_addr: EDGE)
    assert_response :success
    assert_select "#reply-error", /il docente ha già risposto/
    assert_select "#comment-withdraw", 0
    assert_select ".cm-msg", 2
    student_reply(comment, "Un seguito.")
    withdraw(comment)
    assert_not_includes comment.events.reload.map(&:kind), "student_withdrawn"
  end

  test "only his own comment: another student's is a 404 and stays, the teacher, a guest, an unmapped login, the preview and the other listeners are refused" do
    comment = own_comment
    withdraw(comment, headers: TRIAL)
    assert_response :not_found
    [ TEACHER, GUEST, UNMAPPED, {} ].each do |who|
      token = who.empty? ? "x" : token_for(who, "/teacher")
      withdraw(comment, headers: who, token: token)
      assert_includes [ 403, 404, 422 ], response.status, who.inspect
    end
    withdraw(comment, path: "/teacher/preview/comments/#{comment.id}/withdraw", headers: TEACHER)
    assert_response :not_found
    %i[api harness].each do |listener|
      withdraw(comment, listener: listener)
      assert_response :not_found, listener.to_s
    end
    on(:web, "/comments/#{comment.id}/withdraw", method: :post, headers: OFFICIAL, remote_addr: EDGE) # no token
    assert_not_equal 303, response.status
    withdraw(comment, path: "/comments/9999999/withdraw")
    assert_response :not_found
    assert_empty comment.events.reload
    assert_not comment.withdrawn?
  end

  test "the teacher's page shows a withdrawn comment as «Ritirato dallo studente»: never due, nothing to answer, still listed and filterable; a guest only counts it" do
    gone = own_comment("Ritirato #{MARKER}")
    waiting = own_comment("Aspetta")
    withdraw(gone)
    on(:web, "/teacher/comments", headers: TEACHER, remote_addr: EDGE)
    assert_response :success
    assert_select "#comment-#{gone.id}[data-state=withdrawn]" do
      assert_select ".comment-state", /Ritirato dallo studente/
      assert_select ".comment-text", /Ritirato #{MARKER}/
      assert_select "form.comment-reply-form", 0
      assert_select ".comment-actions", 0
      assert_select "[data-event=student_withdrawn]", /Lo studente ha ritirato il commento/
    end
    assert_select "#comment-#{waiting.id}[data-state=sent] form.comment-reply-form", 1
    assert_select "#comment-due-list li[data-due-comment='#{gone.id}']", 0
    assert_select "#comment-due-list li[data-due-comment='#{waiting.id}']", 1
    assert_select "#comment-due[data-due-waiting='1']"
    assert_select "#comment-tabs [data-tab=withdrawn]", /Ritirati/
    assert_select "#comment-tabs [data-tab=withdrawn] .comment-tab-n", "1"
    assert_select "#comment-tabs [data-tab=sent] .comment-tab-n", "1"
    assert_select "#comment-tabs [data-tab=all] .comment-tab-n", "2"
    on(:web, "/teacher/comments?state=withdrawn", headers: TEACHER, remote_addr: EDGE)
    assert_select "#comment-inbox [data-comment]", 1
    assert_select "#comment-#{gone.id}"
    on(:web, "/teacher/comments", headers: GUEST, remote_addr: EDGE)
    assert_select "#comment-counts li[data-state=withdrawn]", /Ritirati: 1/
    assert_not_includes response.body, MARKER
  end

  test "the teacher cannot reply to, read, close or reopen a withdrawn comment" do
    gone = own_comment
    withdraw(gone)
    teacher_post("reply", gone, { text_it: "Ciao" })
    teacher_post("read", gone)
    teacher_post("resolve", gone)
    teacher_post("reopen", gone)
    assert_equal %w[student_withdrawn], gone.events.reload.map(&:kind)
    assert_equal "withdrawn", gone.state
    assert_not gone.waiting_for_teacher?
    assert_nil gone.waiting_since
    assert_not gone.late?
    assert_equal 0, Comments::Inbox.counts["late"]
    assert_equal 1, Comments::Inbox.counts["withdrawn"]
    assert_equal 0, Comments::Inbox.counts["sent"]
  end

  test "«Scarica i miei dati» still has the comment and its withdrawal" do
    gone = own_comment("Nel download #{MARKER}")
    withdraw(gone)
    tables = Privacy::StudentExport.new(@official).tables
    assert_equal [ gone.id ], tables["comments"].map { |r| r["id"] }
    assert_equal [ "student_withdrawn" ], tables["comment_events"].map { |r| r["kind"] }
    assert_equal "student", tables["comment_events"].first["origin"]
  end
end
