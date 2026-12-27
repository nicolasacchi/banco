# The only writer of decisions (firm rule 2, D-08). A decision row is created here
# and nowhere else, and only for a request that arrives alive on the web listener
# from the edge proxy with
#
#   - BANCO_DECISIONS_ENABLED=1 (set by the operator, in .env, after the proofs),
#   - a Remote-User on the teacher list (BANCO_TEACHER_USERS) with the group banco-teacher,
#   - a valid CSRF token (the controller verifies it and marks the request), and
#   - no banco_device cookie (the student's computer is read-only for /teacher).
#
# The two other origins are DecisionRecorder::Console, the operator's host console (bin/rails banco:decide,
# D-260), and DecisionRecorder::Api, a request on the API listener with a teacher token (POST /api/v1/decisions,
# D-327, the public API's change of firm rule 2). Both replace the listener, proxy, CSRF and device checks (the
# console by host-shell access, the API by the token and its expiry); both need the flag and a teacher of
# BANCO_TEACHER_USERS, and every business guard of the kind runs.
#
# The row keeps who, from where, with what and when: decision kind, subject and
# student, teacher login, groups, request id, remote address, user agent, path,
# time and the payload. Rows are never updated (ledger triggers); the latest
# decision of a kind on a target counts.
#
#   DecisionRecorder.call(request: request, kind: "dispose_finding", params: {finding_id: 3, ...})
#
# Raises Refused (403: not allowed to decide), Missing (404: no such target) or
# Invalid (422: the decision is not possible now, with the reasons in Italian-free
# plain text for the page to word).
class DecisionRecorder
  KINDS = %w[approve_skill_graph approve_blueprint confirm_test_reviewed dispose_finding confirm_grade reject_grade resolve_attempt
             void_diagnosis_run void_revision_attempts extend_diagnosis_run close_diagnosis_run release_diagnosis
             record_consent kind_override send_back_item set_formula_sheet approve_topic send_back_lesson release_course set_focus_subject
             correct_writing approve_exam].freeze
  CSRF_KEY = "banco.csrf_valid".freeze
  DEVICE_COOKIE = "banco_device".freeze
  RESOLVE_VERDICTS = (Grading::VERDICTS - %w[invalid short_answer]).freeze
  OVERRIDE_KINDS = %w[recover learn].freeze

  class Refused < StandardError
    attr_reader :reason

    def initialize(reason)
      @reason = reason
      super("decision refused: #{reason}")
    end
  end

  class Missing < StandardError; end

  class Invalid < StandardError
    attr_reader :reasons

    def initialize(*reasons)
      @reasons = reasons.flatten
      super(@reasons.join("; "))
    end
  end

  # The same choice pressed twice: the decision that is there already is the answer.
  class Already < StandardError
    attr_reader :decision

    def initialize(decision)
      @decision = decision
      super("already decided")
    end
  end

  Context = Struct.new(:login, :groups, keyword_init: true)

  # The origin of a decision recorded from the host console (bin/rails banco:decide, D-260), in place of
  # a web request: no listener, no edge proxy, no CSRF, no device cookie. The operator names a teacher
  # of BANCO_TEACHER_USERS; BANCO_DECISIONS_ENABLED must be on; every business guard of the kind runs.
  class Console
    ADDR = "console".freeze
    GROUP = "console".freeze
    PATH = "rake banco:decide".freeze

    attr_reader :login, :os_user, :request_id

    # The account the process runs as (never ENV["USER"], which is unset or spoofable).
    def self.default_os_user = Etc.getpwuid(Process.euid)&.name.to_s

    def initialize(login:, os_user: self.class.default_os_user)
      @login = login.to_s.strip
      @os_user = os_user.to_s.gsub(/[^A-Za-z0-9_.-]/, "").first(40)
      @request_id = SecureRandom.uuid
    end

    def remote_addr = ADDR
    def user_agent = "banco:decide #{os_user}".strip
    def path = PATH
    def groups = [ GROUP ]
    def get_header(name) = name == "HTTP_REMOTE_USER" ? login : nil
  end

  # The origin of a decision recorded over the API with a teacher token (D-327): the login is the token's teacher, who
  # must be in BANCO_TEACHER_USERS and BANCO_DECISIONS_ENABLED must be on, exactly as for the console. The row says
  # who (the login), from where (the client address the edge proxy saw), with what (the token's public id) and through
  # what (groups "api"); the payload says via: "api" and the token.
  class Api
    GROUP = "api".freeze

    # The kinds a teacher token may record (D-327). Not record_consent (it is not the teacher's own act) and not
    # release_diagnosis (it opens the entry test to the student): those stay with the browser and the console. Not correct_writing (D-407) either:
    # the correction of a student's text is a person's own words (firm rule 1); a bot only reads the texts and the corrections.
    KINDS = %w[approve_skill_graph approve_blueprint confirm_test_reviewed dispose_finding confirm_grade reject_grade resolve_attempt
               void_diagnosis_run void_revision_attempts extend_diagnosis_run close_diagnosis_run kind_override send_back_item
               set_formula_sheet approve_topic send_back_lesson release_course set_focus_subject approve_exam].freeze

    attr_reader :login, :token_id, :remote_addr, :path, :request_id, :user_agent

    # request_id and user_agent are the request's own (so a row matches the Rails and the edge logs); without them a fresh
    # uuid and a label that names the token.
    def initialize(login:, token_id:, remote_addr:, path:, request_id: nil, user_agent: nil)
      @login = login.to_s.strip
      @token_id = token_id.to_s
      @remote_addr = remote_addr.to_s.first(60)
      @path = path.to_s
      @request_id = request_id.presence || SecureRandom.uuid
      @user_agent = user_agent.presence || "banco api token #{@token_id}"
    end
    def groups = [ GROUP ]
    def get_header(name) = name == "HTTP_REMOTE_USER" ? login : nil
  end

  class << self
    # request_id: a decision of its own inside a request that records several (the id of the request
    # is unique per decision row); the default is the request's id.
    def call(request:, kind:, params: {}, request_id: nil)
      new(request, kind.to_s, params.to_h.with_indifferent_access, request_id).call
    end

    # nil when the request may decide, otherwise the reason (a symbol).
    def refusal(request)
      return origin_refusal(request) if synthetic?(request)
      return :disabled unless ENV["BANCO_DECISIONS_ENABLED"] == "1"
      return :wrong_listener unless request.env[Banco::ListenerTag::TAG_KEY] == :web
      return :untrusted_peer unless Banco::EdgeProxy.include?(request.remote_addr)

      login = request.get_header("HTTP_REMOTE_USER").to_s.strip
      groups = groups_of(request)
      return :no_teacher unless !login.empty? && !login.include?(",") && groups.include?(EdgeTrust::TEACHER_GROUP) && Banco::EdgeProxy.teacher_users.include?(login)
      return :student_device if request.cookies[DEVICE_COOKIE].present?
      return :csrf unless request.env[CSRF_KEY] == true

      nil
    end

    def origin_refusal(origin)
      return :disabled unless ENV["BANCO_DECISIONS_ENABLED"] == "1"
      return :no_teacher unless !origin.login.empty? && !origin.login.include?(",") && Banco::EdgeProxy.teacher_users.include?(origin.login)

      nil
    end

    # The origins that stand in for a web request: the host console and the API.
    def synthetic?(request) = request.is_a?(Console) || request.is_a?(Api)

    def groups_of(request) = synthetic?(request) ? request.groups : request.get_header("HTTP_REMOTE_GROUPS").to_s.split(",").map(&:strip).reject(&:empty?)
  end

  def initialize(request, kind, params, request_id = nil)
    @request = request
    @kind = kind
    @params = params
    @request_id = request_id
  end

  def call
    raise Invalid, "unknown decision kind #{@kind.inspect}" unless KINDS.include?(@kind)
    raise Refused, :kind_not_allowed if @request.is_a?(Api) && !Api::KINDS.include?(@kind)

    reason = self.class.refusal(@request)
    raise Refused, reason if reason

    Decision.transaction do
      subject, student, payload = send(@kind)
      payload = origin_payload(payload) if self.class.synthetic?(@request)
      Decision.create!(
        kind: @kind, subject: subject, student: student, payload_json: JSON.generate(payload),
        request_id: @request_id.presence || @request.request_id.presence || SecureRandom.uuid,
        teacher_login: @request.get_header("HTTP_REMOTE_USER").to_s.strip,
        groups: self.class.groups_of(@request).join(","), remote_addr: @request.remote_addr,
        user_agent: @request.user_agent.to_s.first(300), request_path: @request.path.to_s.first(300)
      )
    end
  rescue Already => e
    e.decision
  end

  private

  # A console or API decision says so in its payload (the API one also names the token); a kind that takes no reason
  # keeps the operator's words as console_reason (the API: api_reason).
  def origin_payload(payload)
    api = @request.is_a?(Api)
    payload = payload.merge(via: api ? "api" : "console")
    payload[:token] = @request.token_id if api
    note = @params[:reason_it].to_s.strip
    payload[api ? :api_reason : :console_reason] = note.first(1000) if note.present? && !payload.key?(:reason_it)
    payload
  end

  # Each handler returns [subject, student, payload] or raises Invalid / Missing.

  def approve_skill_graph
    revision = find(SkillGraphRevision, :revision_id)
    latest = SkillGraphRevision.where(subject: revision.subject).maximum(:seq)
    raise Invalid, "revision #{revision.id} is not the latest graph of #{revision.subject.key}: approve the latest" unless revision.seq == latest

    [ revision.subject, nil, { revision_id: revision.id, seq: revision.seq } ]
  end

  def approve_blueprint
    revision = find(BlueprintRevision, :revision_id)
    latest = BlueprintRevision.where(subject: revision.subject).maximum(:seq)
    raise Invalid, "revision #{revision.id} is not the latest entry test of #{revision.subject.key}: approve the latest" unless revision.seq == latest

    attested = attestation
    gate = Approval::BlueprintGate.check(revision, waive_preview: !attested.nil?)
    raise Invalid, gate.reasons unless gate.approvable

    payload = { revision_id: revision.id, seq: revision.seq, graph_revision_id: revision.skill_graph_revision_id }
    payload.merge!(attested: true, attest_it: attested, waived: Approval::BlueprintGate::WAIVED) if attested
    [ revision.subject, nil, payload ]
  end

  # "Ho visto tutte le domande di questa prova": the teacher read every question of this very
  # revision on the page of all questions (the pinned items were opened there). It stands in the
  # approval gate for playing the whole test as the preview student (D-215).
  def confirm_test_reviewed
    revision = find(BlueprintRevision, :revision_id)
    latest = BlueprintRevision.where(subject: revision.subject).maximum(:seq)
    raise Invalid, "revision #{revision.id} is not the latest entry test of #{revision.subject.key}: confirm the latest" unless revision.seq == latest

    unseen = revision.pinned_item_revision_ids - Approval::BlueprintGate.viewed_ids.to_a
    raise Invalid, unseen.map { |id| "item revision #{id} was not opened in the preview" } if unseen.any?

    [ revision.subject, nil, { revision_id: revision.id, seq: revision.seq } ]
  end

  # "Rimanda": the item goes back to the content agent with a reason code and a comment.
  def send_back_item
    revision = find(ItemRevision, :item_revision_id)
    code = @params[:reason_code].to_s
    raise Invalid, "reason_code is one of #{Teacher::SendBacks::CODES.join(', ')}" unless Teacher::SendBacks::CODES.include?(code)

    comment = @params[:comment_it].to_s.strip
    raise Invalid, "a comment is required" if comment.length < 3

    [ revision.item.subject, nil, { item_revision_id: revision.id, item: revision.item.key, seq: revision.seq, reason_code: code, comment_it: comment.first(1000) } ]
  end

  def dispose_finding
    finding = find(ReviewFinding, :finding_id)
    disposition = @params[:disposition].to_s
    raise Invalid, "disposition is one of #{ReviewFinding::DISPOSITIONS.join(', ')}" unless ReviewFinding::DISPOSITIONS.include?(disposition)

    [ finding.item_revision.item.subject, nil, { finding_id: finding.id, disposition: disposition, reason_it: reason! } ]
  end

  def confirm_grade
    proposal = find(GradeProposal, :grade_proposal_id)
    raise Invalid, "proposal #{proposal.id} was already confirmed" if proposal.confirmed?

    run = student_run_of!(proposal.attempt)
    payload = { grade_proposal_id: proposal.id, attempt_id: proposal.attempt_id, edited: false }
    scores = @params[:scores]
    if scores.present?
      # The teacher's edit is the new grade: the scores replace the proposal's.
      weights = JSON.parse(proposal.attempt.item_instance.item_revision.body_json).dig("rubric", "points").to_h { |p| [ p["id"], p["weight"] ] }
      given = scores.to_h.transform_keys(&:to_s).transform_values { |v| Integer(v, exception: false) }
      raise Invalid, "give a score for each of #{weights.keys.join(', ')}" unless given.keys.sort == weights.keys.sort
      raise Invalid, "a score is a whole number from 0 to the weight of its point" unless given.all? { |id, v| v && v.between?(0, weights[id]) }

      total = given.values.sum
      payload.merge!(edited: true, scores: given, total: total, max_total: proposal.max_total, reason_it: reason!)
      payload[:passed] = total.to_f / proposal.max_total >= proposal.threshold
    else
      payload[:passed] = proposal.meets_threshold
    end
    [ run.subject, run.student, payload ]
  end

  def reject_grade
    proposal = find(GradeProposal, :grade_proposal_id)
    raise Invalid, "proposal #{proposal.id} was already confirmed" if proposal.confirmed?

    run = student_run_of!(proposal.attempt)
    [ run.subject, run.student, { grade_proposal_id: proposal.id, attempt_id: proposal.attempt_id, reason_it: reason! } ]
  end

  # A form says which decision on the answer it was drawn with (seen_decision_id, empty for none): when there is a newer one the teacher is told instead of
  # reversing it without knowing (a tab left open, D-433). Whoever does not say (the console, the API) decides again on purpose: the latest counts.
  def refuse_stale!(attempt_id, practice:)
    return unless @params.key?(:seen_decision_id)

    latest = Course::Reads.decisions("resolve_attempt").reverse_each.find { |d| d.payload["attempt_id"].to_i == attempt_id && Practice::Resolutions.practice?(d.payload) == practice }
    return if latest.nil? || latest.id == @params[:seen_decision_id].to_i

    same = %w[verdict error_code reason_it].all? { |key| latest.payload[key].to_s == (key == "reason_it" ? reason! : @params[key].to_s) }
    raise Already, Decision.find(latest.id) if same # a double click: the choice was recorded

    raise Invalid, "the answer was already decided as #{latest.payload["verdict"]}"
  end

  # The teacher settles one answer: an uncertain answer of a diagnosis run, or (D-352) a practice try, which then counts as the verdict
  # says (Practice::Resolutions). attempt_id is a number, or a ref «practice-12» / «diagnosis-5» (the attempts API's refs); attempt_kind
  # "practice" or "diagnosis" says which table a bare number is in.
  def resolve_attempt
    kind, id = attempt_target
    return resolve_practice_attempt(id) if kind == :practice

    attempt = Attempt.find_by(id: id) or raise Missing, "no Attempt #{id}"
    refuse_stale!(id, practice: false)
    run = student_run_of!(attempt)
    verdict = resolve_verdict!
    payload = { attempt_id: attempt.id, verdict: verdict, reason_it: reason! }
    payload[:error_code] = @params[:error_code].to_s if @params[:error_code].present?
    [ run.subject, run.student, payload ]
  end

  ATTEMPT_REF = /\A(practice|diagnosis)-([1-9]\d{0,14})\z/

  # [:practice | :diagnosis, id]. A bare number is a diagnosis attempt, as it always was, unless only a practice try has that id; when both
  # have it, a form that does not say means the diagnosis attempt («Correzioni»; «Contestazioni» says practice, D-433) and the console and the API must say which.
  def attempt_target
    raw = @params[:attempt_id].to_s.strip
    if (ref = ATTEMPT_REF.match(raw))
      return [ ref[1].to_sym, ref[2].to_i ]
    end

    id = Integer(raw, exception: false)
    raise Missing, "no Attempt #{raw.first(20).inspect}" unless id

    kind = @params[:attempt_kind].to_s
    raise Invalid, "attempt_kind is practice or diagnosis" unless kind.empty? || %w[practice diagnosis].include?(kind)
    return [ kind.to_sym, id ] unless kind.empty?

    diagnosis = Attempt.exists?(id: id)
    practice = PracticeAttempt.exists?(id: id)
    return [ :practice, id ] if practice && !diagnosis
    raise Invalid, "attempt #{id} is both a diagnosis answer and a practice try: write attempt_id as \"practice-#{id}\" or \"diagnosis-#{id}\"" if practice && self.class.synthetic?(@request)

    [ :diagnosis, id ]
  end

  def resolve_verdict!
    verdict = @params[:verdict].to_s
    raise Invalid, "verdict is one of #{RESOLVE_VERDICTS.join(', ')}" unless RESOLVE_VERDICTS.include?(verdict)

    verdict
  end

  # A practice try of the student (a trial student's too, never the preview's): subject and student are the serve's. The payload says
  # attempt_kind practice, so no reader of diagnosis resolutions takes it for an attempt of a run. The verdict must be one a practice
  # try can have (correct, typical_error, wrong, wrong_form, near_miss, nearly_correct, undetermined), and the try must be a try.
  def resolve_practice_attempt(id)
    attempt = PracticeAttempt.find_by(id: id) or raise Missing, "no PracticeAttempt #{id}"
    student = attempt.student
    raise Invalid, "practice try #{id} is not a student's" unless student.kind == "student"

    refuse_stale!(id, practice: true)

    serve = attempt.practice_serve
    spec = Grading::Spec.from_instance(serve.item_instance)
    raise Invalid, "practice try #{id} is not a graded try (no grading, or an answer that was refused or «Non lo so»)" unless Practice::Instances.grade(attempt, spec)

    verdict = resolve_verdict!
    code = @params[:error_code].to_s.presence unless verdict == "correct" # one form posts either answer: a right one has no error
    key = Grading::Evidence.key(verdict: verdict, spec: spec, error_codes: Array(code), method: nil)
    raise Invalid, "a practice try cannot be resolved as #{verdict}" unless Practice::Outcome.try?(key)

    payload = { attempt_id: attempt.id, attempt_kind: Practice::Resolutions::KIND, practice_serve_id: serve.id, try_number: attempt.try_number,
                verdict: verdict, reason_it: reason! }
    payload[:error_code] = code if code
    [ serve.item_instance.item_revision.item.subject, student, payload ]
  end

  def void_diagnosis_run
    run = student_run!
    raise Invalid, "run #{run.id} is already voided" if Diagnosis::EventLoader.voided?(run)

    [ run.subject, run.student, { run_id: run.id, reason_it: reason! } ]
  end

  def extend_diagnosis_run
    run = student_run!
    raise Invalid, "run #{run.id} is voided" if Diagnosis::EventLoader.voided?(run)

    [ run.subject, run.student, { run_id: run.id, reason_it: reason! } ]
  end

  def close_diagnosis_run
    run = student_run!
    raise Invalid, "run #{run.id} is voided" if Diagnosis::EventLoader.voided?(run)

    [ run.subject, run.student, { run_id: run.id, reason_it: reason! } ]
  end

  def void_revision_attempts
    revision = find(ItemRevision, :item_revision_id)
    student = Student.find_by(key: "student") or raise Missing, "no student"
    [ revision.item.subject, student, { item_revision_id: revision.id, reason_it: reason! } ]
  end

  # All the subjects that have an entry test together (operator Q1): none may be left out (physical_education has none, D-344).
  def release_diagnosis
    raise Invalid, "the diagnosis is already open" if Diagnosis::Release.open?

    reasons = []
    reasons << "the consent is not recorded" unless Decision.exists?(kind: "record_consent")
    student = Student.find_by(key: "student")
    subjects = Subject.with_entry_test.order(:position).to_a
    reasons << "there is no subject" if subjects.empty?
    subjects.each do |s|
      reasons << "#{s.key}: graph and entry test are not both approved" unless SubjectStage.approved_graph(s) && SubjectStage.approved_blueprint(s)
    end
    raise Invalid, reasons if reasons.any?

    [ nil, student, { subjects: subjects.map(&:key) } ]
  end

  def record_consent
    raise Invalid, "the consent is already recorded" if Decision.exists?(kind: "record_consent")
    raise Invalid, "the consent must be confirmed" unless ActiveModel::Type::Boolean.new.cast(@params[:acknowledged]) == true

    [ nil, nil, { acknowledged: true, statement_it: @params[:statement_it].to_s.first(500) } ]
  end

  def kind_override
    subject = Subject.find_by(key: @params[:subject].to_s) or raise Missing, "no subject #{@params[:subject].to_s.first(30).inspect}"
    skill = @params[:skill].to_s
    graph = SkillGraphRevision.where(subject: subject).order(:seq).last
    known = graph ? JSON.parse(graph.body_json)["skills"].map { |s| s["key"] } : []
    raise Invalid, "#{skill.inspect} is not a skill of the graph of #{subject.key}" unless known.include?(skill)

    kind = @params[:override_kind].to_s
    raise Invalid, "kind is one of #{OVERRIDE_KINDS.join(', ')}" unless OVERRIDE_KINDS.include?(kind)

    [ subject, nil, { skill: skill, kind: kind, reason_it: reason! } ]
  end

  # The formula sheet of a subject's entry test, on or off (D-216). Default off. It can be switched
  # on only when the approved entry test (else the latest draft) has a sheet. The latest decision counts;
  # the report marks every skill outcome that used attempts with the sheet available.
  def set_formula_sheet
    subject = Subject.find_by(key: @params[:subject].to_s) or raise Missing, "no subject #{@params[:subject].to_s.first(30).inspect}"
    enabled = case @params[:enabled].to_s
    when "true", "1" then true
    when "false", "0" then false
    else raise Invalid, "enabled is true or false"
    end
    blueprint = Diagnosis::FormulaSheet.target_blueprint(subject)
    raise Invalid, "the entry test of #{subject.key} has no formula sheet" if enabled && Diagnosis::FormulaSheet.text(blueprint).nil?

    [ subject, nil, { subject: subject.key, enabled: enabled, blueprint_revision_id: blueprint&.id } ]
  end

  # The teacher approves a topic revision (A6.1): the lesson and the pinned items as she read them, with
  # the samples of every item. The gate says what is still missing; a review with blocker or major findings
  # needs her reason. An approval stays valid until a newer one (A6.3).
  def approve_topic
    revision = find(TopicRevision, :revision_id)
    lesson = revision.lesson
    latest = TopicRevision.where(lesson: lesson).maximum(:seq)
    raise Invalid, "topic revision #{revision.id} is not the latest of #{lesson.key}: approve the latest" unless revision.seq == latest

    attested = attestation
    confirmed = pages_confirmed
    gate = Approval::TopicGate.check(revision, confirm_seen: truthy?(@params[:confirm_seen]),
                                               lesson_findings_reason_it: @params[:lesson_findings_reason_it],
                                               waive_page_opened: !attested.nil?, pages_confirmed: confirmed)
    raise Invalid, gate.reasons unless gate.approvable

    payload = { topic_revision_id: revision.id, topic: lesson.key, seq: revision.seq, course_revision_id: revision.course_revision_id,
                lesson_revision_id: revision.lesson_revision_id, item_revision_ids: Approval::TopicGate.item_revision_ids(revision) }
    payload[:lesson_findings_reason_it] = @params[:lesson_findings_reason_it].to_s.strip if Approval::TopicGate.findings_need_reason?(revision)
    # D-290: the revision ids of the free pages the teacher tried, one explicit act per page; the approval covers what a page shows and
    # teaches, not its code.
    payload[:pages_confirmed] = confirmed.map(&:to_i).sort if Approval::TopicGate.page_revisions(revision).any?
    payload.merge!(attested: true, attest_it: attested, waived: [ Approval::TopicGate::WAIVED ]) if attested
    [ lesson.subject, nil, payload ]
  end

  # The teacher approves a revision of an exam paper (D-436), with its solutions: it stays the student's until a newer one is approved. The gate says what is
  # still missing; a major finding of the review needs her reason.
  def approve_exam
    revision = find(ExamRevision, :revision_id)
    current = Exams::Approvals.decision(revision.exam)
    # A double click: the approval that is there is the answer (an older revision, approved or not, is refused by the gate).
    raise Already, Decision.find(current.id) if current && current.payload["exam_revision_id"] == revision.id && revision.exam.latest_revision.id == revision.id

    attested = attestation
    gate = Exams::Gate.check(revision, reason_it: @params[:reason_it], confirm_seen: truthy?(@params[:confirm_seen]), waive_page_opened: !attested.nil?)
    raise Invalid, gate.reasons unless gate.approvable

    payload = { exam_revision_id: revision.id, exam: revision.exam.key, seq: revision.seq }
    payload[:reason_it] = @params[:reason_it].to_s.strip if @params[:reason_it].present?
    payload.merge!(attested: true, attest_it: attested, waived: [ Exams::Gate::WAIVED ]) if attested
    [ revision.exam.subject, nil, payload ]
  end

  # The page revision ids ticked on the form ("Ho provato ..."): integers, strings or one comma-separated string from the console.
  def pages_confirmed
    raw = @params[:pages_confirmed]
    list = raw.is_a?(String) ? raw.split(",") : Array(raw)
    list.map { |v| v.to_s.strip }.reject(&:empty?).map { |v| v.match?(/\A\d+\z/) ? v.to_i : raise(Invalid, "pages_confirmed holds page revision ids") }
  end

  # The words of a console or API approval that waives the preview requirements (D-260, D-327); nil without
  # them. Only those two origins and only approve_topic, approve_blueprint and approve_exam: anywhere else the parameter is a refusal, never ignored
  # silently into a normal approval (the web form cannot send it: the controller does not permit it).
  def attestation
    return nil unless @params.key?(:attest_it)
    raise Invalid, "attest_it is accepted only from the console or the API" unless self.class.synthetic?(@request)

    words = @params[:attest_it].to_s.strip
    raise Invalid, "attest_it must hold the operator's own words (1..1000 characters)" unless (1..1000).cover?(words.length)

    words
  end

  # "Rimanda" for a lesson: back to the content agent with a code and a comment; it blocks the next approval.
  def send_back_lesson
    revision = find(LessonRevision, :lesson_revision_id)
    code = @params[:reason_code].to_s
    raise Invalid, "reason_code is one of #{Teacher::SendBacks::CODES.join(', ')}" unless Teacher::SendBacks::CODES.include?(code)

    comment = @params[:comment_it].to_s.strip
    raise Invalid, "a comment is required" if comment.length < 3

    [ revision.lesson.subject, nil, { lesson_revision_id: revision.id, lesson: revision.lesson.key, seq: revision.seq, reason_code: code, comment_it: comment.first(1000) } ]
  end

  # Opens or closes the course to the official student (A6.1, A6.2). Opening carries the map of the latest
  # course revision, which must stand on the approved graph and hold at least one approved topic.
  def release_course
    subject = Subject.find_by(key: @params[:subject].to_s) or raise Missing, "no subject #{@params[:subject].to_s.first(30).inspect}"
    open = case @params[:open].to_s
    when "1", "true" then true
    when "0", "false" then false
    else raise Invalid, "open is 1 or 0"
    end
    current = Course::State.released_revision_id(subject)
    if open
      course = Course::State.latest(subject)
      reasons = Course::Decisions.release_reasons(subject, course)
      raise Invalid, reasons if reasons.any?

      [ subject, Student.official, { subject: subject.key, open: true, course_revision_id: course.id } ]
    else
      raise Invalid, "the course of #{subject.key} is not open" unless current

      [ subject, Student.official, { subject: subject.key, open: false } ]
    end
  end

  # The subject the teacher recommends the student start from (D-399): {subject: KEY}, or {subject: ""} to clear it. Oggi puts that subject's
  # suggestion first (Course::Focus, the latest decision wins). The subject's course must be open to the official student, and a decision
  # that changes nothing is refused (the ledger keeps what changed). It takes no reason.
  def set_focus_subject
    raise Invalid, "subject is a subject key, or an empty string to clear the recommendation" unless @params.key?(:subject)

    student = Student.official or raise Missing, "no student"
    key = @params[:subject].to_s.strip
    current = Course::Focus.subject_key
    if key.empty?
      raise Invalid, "no subject is recommended now" unless current

      return [ nil, student, { subject: "" } ]
    end

    subject = Subject.find_by(key: key) or raise Missing, "no subject #{key.first(30).inspect}"
    raise Invalid, "#{subject.key} is already the recommended subject" if current == subject.key
    raise Invalid, "the course of #{subject.key} is not open to the student" unless Course::State.released_revision_id(subject)

    [ subject, student, { subject: subject.key } ]
  end

  # The teacher's correction of a text the student wrote himself (D-407): her own words (text_it), a person's, never a bot's (not in Api::KINDS). The text must
  # be a real student's (the preview student's texts are not corrected) and the correction 1 to WritingSubmission::CORRECTION_MAX characters. The latest
  # correction of a text counts, so a slip is mended by a new one; the student sees it under his text.
  def correct_writing
    submission = find(WritingSubmission, :writing_submission_id)
    raise Invalid, "writing submission #{submission.id} is not a student's text: the preview's texts are not corrected" unless submission.student.kind == "student"

    text = WritingSubmission.clean(@params[:text_it], program: submission.program?)
    raise Invalid, "a correction is required" if text.empty?
    raise Invalid, "the correction is at most #{WritingSubmission::CORRECTION_MAX} characters" if text.length > WritingSubmission::CORRECTION_MAX

    [ submission.subject, submission.student, { writing_submission_id: submission.id, topic: submission.topic_key, item: submission.item_key, text_it: text } ]
  end

  def truthy?(value) = ActiveModel::Type::Boolean.new.cast(value) == true

  # ---- helpers

  def find(model, key)
    id = Integer(@params[key].to_s, exception: false)
    (id && model.find_by(id: id)) or raise Missing, "no #{model.name} #{@params[key].to_s.first(20).inspect}"
  end

  # The reason is required, in the teacher's words.
  def reason!
    text = @params[:reason_it].to_s.strip
    raise Invalid, "a reason is required" if text.length < 3

    text.first(1000)
  end

  def student_run!
    run = find(DiagnosisRun, :run_id)
    raise Invalid, "run #{run.id} is a preview run" unless run.student.kind == "student"

    run
  end

  def student_run_of!(attempt)
    run = attempt.served_event&.diagnosis_run
    raise Invalid, "attempt #{attempt.id} is not an answer of a diagnosis run" unless run && attempt.context == "diagnosis" && run.student.kind == "student"

    run
  end
end
