# The operator's console path to a teacher decision (D-260): bin/rails banco:decide, never over HTTP. The API's
# POST /api/v1/decisions (D-327) goes through the same code with origin: a DecisionRecorder::Api.
# It builds a DecisionRecorder::Console origin (or takes the one given) and hands the kind and its parameters to DecisionRecorder,
# the only writer, so every business guard of the kind holds exactly as on the web. A dry run (the default)
# runs the whole recorder inside a savepoint that is rolled back, so it shows the payload and the gate
# result without writing; confirm: true keeps the row.
#
# ATTEST_IT (approve_topic, approve_blueprint and approve_exam only) waives the requirements about having opened the review in the
# app (the topic page; the page of the exam paper; or the items in the preview and the played-or-confirmed test), on the operator's own words,
# which the payload records; every other requirement of the gate holds.
#
#   DecisionConsole.call(kind: "approve_skill_graph", teacher: "owner", subject: "history", reason: "...", confirm: true)
class DecisionConsole
  # failure: nil when ok, else :refused (reason says why: :disabled, :no_teacher, ...), :missing, :invalid or :duplicate;
  # the API maps it to a status.
  Result = Struct.new(:ok, :recorded, :decision, :payload, :errors, :failure, :reason, keyword_init: true)

  APPROVALS = { "approve_skill_graph" => [ SkillGraphRevision, :approved_graph ],
                "approve_blueprint" => [ BlueprintRevision, :approved_blueprint ] }.freeze
  ATTESTABLE = %w[approve_topic approve_blueprint approve_exam].freeze
  SUBJECT_KINDS = %w[kind_override set_formula_sheet release_course].freeze

  def self.call(**args) = new(**args).call

  # params: any other parameter of the kind (finding_id, disposition, ...), as the web form would send it.
  # origin: the DecisionRecorder::Api of an API request; without it the console origin of teacher is built.
  def initialize(kind:, teacher: nil, subject: nil, revision: nil, reason: nil, params: {}, attest_it: nil, confirm: false, os_user: DecisionRecorder::Console.default_os_user, origin: nil)
    @kind = kind.to_s
    @teacher = teacher
    @subject_key = subject.presence
    @revision = revision.presence
    @reason = reason.presence
    @params = params.to_h.with_indifferent_access
    @attest_it = attest_it
    @confirm = confirm
    @os_user = os_user
    @origin = origin
  end

  def call
    origin = @origin || DecisionRecorder::Console.new(login: @teacher, os_user: @os_user)
    refusal = DecisionRecorder.refusal(origin)
    raise DecisionRecorder::Refused, refusal if refusal
    field = @origin ? "attest_it" : "ATTEST_IT" # the console's variable, the API's member
    raise DecisionRecorder::Invalid, "#{field} is accepted only for #{ATTESTABLE.to_sentence(locale: :en, last_word_connector: " and ")}" if !@attest_it.nil? && !ATTESTABLE.include?(@kind)
    raise DecisionRecorder::Invalid, "#{field} must hold the operator's own words (1..1000 characters)" if !@attest_it.nil? && !(1..1000).cover?(@attest_it.to_s.strip.length)

    params = build_params
    already_approved!(params)
    decision = nil
    Decision.transaction(requires_new: true) do
      decision = DecisionRecorder.call(request: origin, kind: @kind, params: params)
      raise ActiveRecord::Rollback unless @confirm
    end
    Result.new(ok: true, recorded: @confirm, decision: decision, payload: JSON.parse(decision.payload_json), errors: [])
  rescue DecisionRecorder::Refused => e
    fail_with("refused: #{e.reason}", failure: :refused, reason: e.reason)
  rescue DecisionRecorder::Missing => e
    fail_with(e.message, failure: :missing)
  rescue DecisionRecorder::Invalid => e
    fail_with(*e.reasons, failure: :invalid)
  rescue ActiveRecord::RecordNotUnique
    fail_with("this request was already recorded", failure: :duplicate)
  end

  private

  def fail_with(*errors, failure:, reason: nil) = Result.new(ok: false, recorded: false, errors: errors, failure: failure, reason: reason)

  def build_params
    params = @params.dup
    params[:reason_it] = @reason if @reason
    params.delete(:attest_it)
    params[:attest_it] = @attest_it.to_s.strip unless @attest_it.nil?
    revision_kind = APPROVALS.key?(@kind) || @kind == "confirm_test_reviewed"
    if @origin.is_a?(DecisionRecorder::Api)
      # Over the API the bot approves the revision it read, never "the latest at the time of the POST" (D-327): a newer
      # revision submitted in between would be approved unseen.
      raise DecisionRecorder::Invalid, "revision_id is required over the API: name the revision you read (params {\"revision_id\": N})" if revision_kind && params[:revision_id].blank? && @revision.blank?
      params[:subject] ||= @subject_key if @subject_key
    elsif @subject_key
      params[:subject] ||= @subject_key
      params[:revision_id] ||= latest_revision_id if revision_kind
    end
    params[:revision_id] = @revision if @revision
    params
  end

  # The latest revision of the subject for the kinds that approve one.
  def latest_revision_id
    subject = Subject.find_by(key: @subject_key) or raise DecisionRecorder::Missing, "no subject #{@subject_key.to_s.first(30).inspect}"
    model = @kind == "approve_skill_graph" ? SkillGraphRevision : BlueprintRevision
    model.where(subject: subject).order(:seq).last&.id or raise DecisionRecorder::Missing, "#{subject.key} has no #{model.name.underscore.humanize.downcase}"
  end

  def already_approved!(params)
    return exam_already_approved!(params) if @kind == Exams::Approvals::KIND

    model, reader = APPROVALS[@kind]
    return unless model

    revision = model.find_by(id: Integer(params[:revision_id].to_s, exception: false))
    return unless revision

    approved = SubjectStage.public_send(reader, revision.subject)
    raise DecisionRecorder::Invalid, "revision #{revision.id} of #{revision.subject.key} is already approved" if approved&.id == revision.id
  end

  def exam_already_approved!(params)
    revision = ExamRevision.find_by(id: Integer(params[:revision_id].to_s, exception: false)) or return
    raise DecisionRecorder::Invalid, "revision #{revision.id} of #{revision.exam.key} is already approved" if Exams::Approvals.ids[revision.exam.key] == revision.id
  end
end
