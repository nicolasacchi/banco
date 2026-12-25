require "test_helper"
require_relative "../support/multi_user"
require_relative "../support/decision_world"
require_relative "../support/exam_world"

# D-436, the teacher's side of the exam papers: the list, one paper with its correction, the approval in the browser and who may only read.
class TeacherExamsTest < ActionDispatch::IntegrationTest
  include DecisionWorld
  include MultiUser
  include ExamWorld

  EDGE = ListenerHelpers::EDGE_IP
  TEACHER = MultiUser::TEACHER
  KEY = "math.prova-1".freeze
  PAGE = "/teacher/exams/#{KEY}".freeze
  LIST = "/teacher/exams".freeze
  STUDENT_COMPUTER = { "Cookie" => "#{DecisionRecorder::DEVICE_COOKIE}=student" }.freeze

  setup do
    build_exam_world(approve: false)
    @paper = @papers.fetch(KEY)
  end

  def page(path, headers: TEACHER)
    on(:web, path, headers: headers, remote_addr: EDGE)
    assert_response :success, path
  end

  def approve(revision = @paper, params = { confirm_seen: "1" }, **options) = decide("/teacher/exam-revisions/#{revision.id}/approve", params, **options)

  def approvals = Decision.where(kind: "approve_exam")

  def second_reviewer = @second_reviewer ||= AgentSession.create!(label: "second", role: "reviewer", agent: "omp", model: "gemini-3-pro")

  def views = AppEvent.where(kind: "teacher_viewed_exam")

  def state_of(key) = css_select("[data-exam='#{key}']").first&.[]("data-state")

  # ---- the list

  test "the list says of each paper its state, the findings of the latest review and what is still missing" do
    broken = review_exam!(@papers.fetch(DRAFT_KEY), findings: [ exam_finding("blocker"), exam_finding("minor"), exam_finding("minor") ])
    page(LIST)
    assert_equal %w[math english], css_select("[data-exams-subject]").map { |s| s["data-exams-subject"] }
    assert_equal [ "ready", "to_revise", "ready" ], [ KEY, DRAFT_KEY, "english.prova-1" ].map { |key| state_of(key) }
    assert_select "[data-exam='#{DRAFT_KEY}'] [data-exam-findings]", "Rilievi della revisione: 1 bloccante, 2 lievi."
    assert_select "[data-exam='#{KEY}']", /90 minuti/
    assert_select "[data-exam='#{KEY}'] [data-exam-findings]", "Rilievi della revisione: nessuno."
    assert_select "#menu-exams[aria-current=page][href='#{LIST}']", "Prove d'esame"
    assert_equal 1, broken.exam_revision.reviews.count

    fixed = revise_exam!(DRAFT_KEY) { |body| body["minutes"] = 60 }
    approve_exam!(@paper)
    page(LIST)
    assert_equal [ "approved", "draft" ], [ state_of(KEY), state_of(DRAFT_KEY) ]
    assert_select "[data-exam='#{DRAFT_KEY}']", /non ancora riletta/

    # A review on the author's own model does not count (D-316).
    review_exam!(fixed, session: AgentSession.create!(label: "same-model", role: "reviewer", agent: "claude-code", model: exam_author.model))
    newer = revise_exam!(KEY) { |body| body["minutes"] = 100 }
    page(LIST)
    assert_equal [ "approved", "draft" ], [ state_of(KEY), state_of(DRAFT_KEY) ]
    assert_select "[data-exam='#{KEY}'] [data-exam-note]", /Gli agenti lavorano alla revisione 2. Lo studente vede la 1/
    review_exam!(newer)
    page(LIST)
    assert_equal "newer", state_of(KEY)
    assert_select "[data-exam='#{KEY}'] [data-exam-state]", "Nuova revisione da approvare"
  end

  test "the list and the page say when the chosen student began and finished" do
    approve_exam!(@paper)
    entry = Exams::Catalog.find(@official, KEY)
    travel_to(Time.utc(2027, 3, 1, 14, 5)) { Exams::Progress.new(@official).start!(entry) }
    page(LIST)
    assert_select "[data-exam='#{KEY}'] [data-exam-student=started]", "Ufficiale: cominciata il 01/03/2027 15:05, non ancora finita."
    travel_to(Time.utc(2027, 3, 1, 15, 30)) { Exams::Progress.new(@official).finish!(entry) }
    page(PAGE)
    assert_select "#exam-student", "Ufficiale: cominciata il 01/03/2027 15:05, finita il 01/03/2027 16:30."
    page("#{LIST}?student=prova-1")
    assert_select "[data-exam='#{KEY}'] [data-exam-student=todo]", "Prova: trial-x: non l'ha ancora cominciata."
    assert_select "[data-exam='#{KEY}'] h3 a[href='#{PAGE}?student=prova-1']"
  end

  test "the list asks no more when there are more papers" do
    page(LIST)
    before = queries { page(LIST) }
    %w[math.prova-3 math.prova-4 math.prova-5 math.prova-6].each do |key|
      paper = store_exam!(exam_body(KEY).merge("key" => key))
      review_exam!(paper)
      approve_exam!(paper)
    end
    page(LIST)
    assert_equal before, queries { page(LIST) }
  end

  def queries(&block)
    count = 0
    ActiveSupport::Notifications.subscribed(->(*, payload) { count += 1 unless payload[:cached] || %w[SCHEMA TRANSACTION].include?(payload[:name]) }, "sql.active_record", &block)
    count
  end

  # ---- one paper

  test "the page has the sheet with the correction under each question, the teacher's notes and the review; opening it is recorded once" do
    review_exam!(@paper, session: second_reviewer, findings: [ exam_finding("minor", question: "a2", problem_it: "Una virgola di troppo."), exam_finding("major") ])
    assert_difference("views.count", 1) { 2.times { page(PAGE) } }
    assert_select ".exam-sheet .exam-question", 6
    assert_select ".exam-sheet .exam-solution", 6
    EXAM_SECRETS.fetch("math").each { |text| assert_includes response.body, text }
    assert_select ".exam-sheet .tr", 0, "an Italian paper has no translation"
    assert_select "#exam-notes", /#{EXAM_NOTES}/
    assert_select ".exam-solution a[href='/teacher/subjects/math/topics/#{TOPIC}']", text: TOPIC_TITLE, minimum: 6
    assert_equal %w[major minor], css_select("#exam-findings .finding").map { |f| f["data-severity"] }
    assert_select "#exam-findings .finding a", "Parte B, domanda 1"
    css_select("#exam-findings .finding a").each { |link| assert_select link["href"], 1 }
    assert_select "button#print-sheet", "Stampa il foglio"
    assert_select "button#print-correction", "Stampa la correzione"
  end

  test "the page has the pictures and the count of the voices once the server has drawn the paper (D-437)" do
    revision = @papers["math.prova-1"]
    page(PAGE)
    assert_no_match(/id="exam-render"/, response.body)
    Dir.mktmpdir do |dir|
      ENV["BANCO_LESSON_SHOTS_DIR"] = dir
      kept = LessonShots.put("RIFF kept")
      shots = [ kept, "0" * 64 ].each_with_index.map { |sha, i| { viewport: "390x844-cream", piece: i + 1, width: 390, height: 10, sha256: sha } }
      ExamRender.create!(exam_revision: revision, status: "passed", rules_version: "16", harness_version: "h", result_json: "{}", shots_json: JSON.generate(shots), segments_json: JSON.generate([ { lang: "it", text: "Ciao.", voice: 1 } ]))
      page(PAGE)
      assert_includes response.body, "«Ascolta»: 0 frase pronta su 1."
      assert_includes response.body, "Immagine rimossa."
      path = "/teacher/exam-revisions/#{revision.id}/shots/#{kept}"
      assert_includes response.body, path
      page(path)
      assert_equal [ "RIFF kept", "image/webp" ], [ response.body, response.media_type ]
    ensure
      ENV.delete("BANCO_LESSON_SHOTS_DIR")
    end
  end

  test "«Prova come lo studente» opens the paper in the preview, the draft before the approval and the approved one after" do
    preview = lambda do
      page(PAGE)
      form = css_select("form:has(#exam-preview)").first
      fields = form.css("input[type=hidden]").to_h { |input| [ input["name"], input["value"] ] }
      on(:web, form["action"], method: :post, headers: TEACHER, remote_addr: EDGE, params: fields)
      assert_redirected_to "/teacher/preview/exams/#{KEY}"
      assert_no_difference("AppEvent.count") { page("/teacher/preview/exams/#{KEY}") }
      assert_select "#preview-view-name", /#{fields["view"] == "drafts" ? "Con le bozze" : "Come lo studente"}/
      fields["view"]
    end
    assert_equal "drafts", preview.call
    approve
    assert_equal "official", preview.call
    release_course!(@course, open: false) # a closed course has no page in the student's own view
    assert_equal "drafts", preview.call
  end

  test "the Italian of a paper in another language is on the page" do
    page("/teacher/exams/english.prova-1")
    assert_select "html[data-translation=always]"
    assert_select ".exam-sheet .tr", text: /Emma va a scuola in macchina/
    assert_select ".exam-sheet", /Emma goes to school by car/
  end

  test "an unknown paper, revision or student is not found" do
    [ "/teacher/exams/math.prova-9", "#{PAGE}?revision=7", "#{PAGE}?student=nobody" ].each do |path|
      on(:web, path, headers: TEACHER, remote_addr: EDGE)
      assert_response :not_found, path
    end
  end

  # ---- the approval

  test "approve from the browser: the page must have been opened, the confirmation given; then the student has the paper" do
    token = csrf_token
    form = ->(params) { on(:web, "/teacher/exam-revisions/#{@paper.id}/approve", method: :post, headers: TEACHER, remote_addr: EDGE, params: params.merge(back: PAGE, authenticity_token: token)) }
    form.call({ confirm_seen: "1" })
    assert_redirected_to PAGE
    assert_equal "Apri la pagina della prova e leggila.", flash[:alert]
    page(PAGE)
    assert_select "#exam-approve[data-approvable=true][data-approved=false]"
    assert_select "#exam-approve-form #exam-confirm-seen[required]:not([disabled])"
    assert_select "#exam-approve-form #exam-reason", 0
    assert_select "#exam-approve-button:not([disabled])", "Approva questa prova"
    form.call({})
    assert_equal "Conferma di aver letto il foglio e le soluzioni.", flash[:alert]
    assert_equal 0, approvals.count
    assert_nil Exams::Catalog.find(@official, KEY)

    assert_difference("approvals.count", 1) { form.call({ confirm_seen: "1" }) }
    assert_redirected_to PAGE
    assert_equal "Prova approvata: lo studente la trova nella pagina della materia.", flash[:notice]
    assert_equal @paper, Exams::Catalog.find(@official, KEY).revision
    page(PAGE)
    assert_select "#exam-approve[data-approved=true]", /Hai approvato questa revisione/
    assert_select "#exam-approve-form", 0
  end

  test "a major asks for the reason, which stays in the decision" do
    review_exam!(@paper, session: second_reviewer, findings: [ exam_finding("major") ])
    page(PAGE)
    assert_select "#exam-approve-form #exam-reason[required]:not([disabled])"
    approve
    assert_response :unprocessable_entity
    assert_equal [ Exams::Gate::REASON_NEEDED ], json["reasons"]
    assert_equal "La revisione ha rilievi gravi: scrivi perché approvi lo stesso.", Teacher::Wording.italian(json["reasons"].first)
    approve(@paper, { confirm_seen: "1", reason_it: "Il testo è chiaro così." })
    assert_response :success
    assert_equal "Il testo è chiaro così.", JSON.parse(approvals.last.payload_json)["reason_it"]
  end

  test "what is missing is said in Italian and the button is off: no review, a blocker" do
    page("/teacher/exams/#{DRAFT_KEY}")
    assert_select "#exam-approve[data-approvable=false] #exam-approve-button[disabled]"
    assert_select "#exam-approve-why li", "La prova non ha ancora la revisione di un altro agente."
    review_exam!(@papers.fetch(DRAFT_KEY), findings: [ exam_finding("blocker") ])
    page("/teacher/exams/#{DRAFT_KEY}")
    assert_select "#exam-approve-button[disabled]"
    assert_select "#exam-approve-why li", "La revisione ha trovato un errore bloccante: serve una revisione nuova della prova."
    approve(@papers.fetch(DRAFT_KEY))
    assert_response :unprocessable_entity
    assert_equal 0, approvals.count
  end

  test "no gate reason reaches the teacher in English" do
    texts = Exams::Gate.constants.map { |name| Exams::Gate.const_get(name) }.grep(String) - [ Exams::Gate::VIEW_KIND, Exams::Gate::WAIVED ]
    assert_operator texts.size, :>=, 6
    texts.each do |text|
      reason = text.sub("%d", "3").sub("%s", KEY)
      assert_not_equal reason, Teacher::Wording.italian(reason)
    end
  end

  test "a newer revision waits for its own approval, and the revision the student did stays readable for the correction" do
    page(PAGE)
    approve
    assert_response :success
    Exams::Progress.new(@official).start!(Exams::Catalog.find(@official, KEY))
    newer = revise_exam!(KEY) { |body| body["parts"][0]["questions"][0]["text_it"] = "Quanto vale $4 - 9$?" }
    review_exam!(newer)
    page(PAGE)
    assert_select "[data-exam-state=newer]"
    assert_select "#exam-note", "Lo studente vede ancora la revisione 1, che hai già approvato."
    assert_select "#exam-approve-form[action='/teacher/exam-revisions/#{newer.id}/approve']"
    assert_select ".exam-sheet", /4 - 9/
    assert_select "#exam-revisions a", 1
    assert_select "#exam-revisions a[href=?]", "#{PAGE}?revision=1", text: /quella che ha fatto lo studente/

    assert_no_difference("views.count") { page("#{PAGE}?revision=1") }
    assert_select "#exam-older"
    assert_select ".exam-sheet", /3 - 5/
    assert_select "#exam-approve", 0
    assert_select "#exam-revisions a[href='#{PAGE}']", "Apri l'ultima revisione (la 2)"

    approve(@paper)
    assert_response :unprocessable_entity
    assert_equal "Questa non è l'ultima revisione della prova: approva l'ultima.", Teacher::Wording.italian(json["reasons"].first)
    approve(newer)
    assert_response :success
    assert_equal newer, Exams::Catalog.find(@official, KEY).revision
  end

  # ---- who may only read

  test "a guest and a view link read the papers: no form, no view recorded, no approval, no preview link" do
    token = csrf_token(headers: GUEST)
    with_env("BANCO_VIEW_LINKS_ENABLED" => "1", "BANCO_VIEW_URL" => "https://api.banco.scc.im") do
      raw = ApiToken.issue!(role: "bot_read", label: "exam papers", expires_at: 30.days.from_now)
      _, secret = ViewLinks.create!(token: ApiToken.find_by!(public_id: Banco::TokenAuth::FORMAT.match(raw)[1]), path: PAGE, minutes: 30)
      on(:view, "/v?view_token=#{secret}", remote_addr: EDGE)
      readers = [ ->(path) { page(path, headers: GUEST) }, ->(path) { on(:view, path, remote_addr: EDGE).tap { assert_response :success, path } } ]
      readers.product([ LIST, PAGE, "/teacher/subjects/math/course" ]).each do |read, path|
        assert_no_difference("AppEvent.count") { read.call(path) }
        assert_select "form", 0, path
        assert_select "button[type=submit]", 0, path
        assert_select "a[href^='/teacher/preview'], #exam-preview", 0, path
      end
      readers.each do |read|
        read.call(PAGE)
        assert_select ".exam-solution", 6
        assert_select "#exam-notes", /#{EXAM_NOTES}/
      end
    end
    view_exam!(@paper)
    approve(@paper, headers: GUEST, token: token)
    assert_response :forbidden
    assert_equal 0, approvals.count
  end

  test "the student is refused, and on his computer the teacher only reads" do
    [ LIST, PAGE ].each do |path|
      on(:web, path, headers: OFFICIAL, remote_addr: EDGE)
      assert_response :forbidden, path
    end
    cookies.delete(DecisionRecorder::DEVICE_COOKIE)
    assert_no_difference("views.count") { page(PAGE, headers: TEACHER.merge(STUDENT_COMPUTER)) }
    assert_select "#exam-approve-button[disabled]"
    token = csrf_token
    view_exam!(@paper)
    approve(@paper, headers: TEACHER.merge(STUDENT_COMPUTER), token: token)
    assert_response :forbidden
    assert_equal 0, approvals.count
  end

  # ---- the course page

  test "the course page of a subject lists its papers, and a subject with none has no section" do
    page("/teacher/subjects/math/course")
    assert_select "#course-exams [data-exam]", 2
    assert_select "#course-exams a[href='#{PAGE}']"
    assert_select "#course-exams a[href='#{LIST}']", "Tutte le prove"
    other = Subject.create!(key: "chemistry", name_it: "Chimica", position: 90)
    page("/teacher/subjects/chemistry/course")
    assert_select "#course-exams", 0
    page(LIST)
    assert_select "#exams-missing", "Ancora senza prove: #{other.name_it}."
  end
end
