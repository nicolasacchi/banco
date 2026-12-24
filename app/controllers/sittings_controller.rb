# One diagnosis run on the web: the page (a single app page, Turbo off), the JSON
# step that serves the next item, the pause and visibility events, the end-of-subject
# screen and the flag "Penso che la mia risposta fosse giusta". The same code
# serves the teacher's preview, with a preview student and its own context.
class SittingsController < ApplicationController
  include ActingStudent

  before_action :load_run, except: :create
  before_action :require_open_diagnosis!, except: :create

  # Starts or resumes the student's run in a subject and goes to its page.
  def create
    subject = Subject.find_by(key: params[:key]) or return head(:not_found)

    unless preview?
      return head(:forbidden) unless diagnosis_open?

      row = Diagnosis::Availability.for(acting_student).find { |r| r.subject == subject }
      return head(:forbidden) unless row&.startable
    end
    run = preview? ? Diagnosis::Conductor.fresh_run(acting_student, subject) : Diagnosis::Conductor.run_for(acting_student, subject)
    return head(:not_found) unless run

    redirect_to "#{base_path}/runs/#{run.id}", status: :see_other
  end

  def show
    return redirect_to("#{base_path}/runs/#{@run.id}/results") if @conductor.closed? || @conductor.holding?

    @subject = @run.subject
    @minutes = Diagnosis::Rules::V1.sitting_budget_minutes(@subject.key)
    declared = JSON.parse(@run.blueprint_revision.body_json)
    @calculator = (declared["calculator"] || Diagnosis::Rules::V1.calculator(@subject.key).to_s) == "yes"
    @intro_note = declared["intro_note_it"].to_s.strip.presence
    @formula_sheet = Diagnosis::FormulaSheet.available_for_run?(@run)
    @second_part = @run.events.exists?(kind: "sitting_closed")
    @resuming = @conductor.resuming?
  end

  def step
    result = @conductor.step!
    case result.type
    when :item then render json: { type: "item" }.merge(@conductor.presentation(result.event, student: acting_student))
    when :sitting_over then render json: { type: "sitting_over" }
    when :wait then render json: { type: "wait" }
    when :final then render json: { type: "final", results_url: "#{base_path}/runs/#{@run.id}/results" }
    end
  end

  # "Chiudi l'anteprima": preview only, the student's runs are never touched (404 there).
  def close
    return head(:not_found) unless preview?

    @conductor.close_preview!
    redirect_to "/teacher/subjects/#{@run.subject.key}/test", status: :see_other, notice: I18n.t("teacher.preview.closed")
  end

  def events
    kind = params[:kind].to_s
    return head(:unprocessable_entity) unless kind == "keepalive" || Diagnosis::Conductor::PAUSE_EVENTS.include?(kind)

    @conductor.record(kind) unless kind == "keepalive"
    render json: { ok: true }
  end

  # The interface events of the supports: "Come si risponde" opened, "Formulario" opened (D-216).
  # App events: they change nothing of the run or of the evidence.
  def support
    result = Diagnosis::SupportEvents.record(run: @run, student: acting_student, kind: params[:kind].to_s,
                                             served_event_id: params[:served_event_id], component: params[:component])
    case result
    when :ok then render json: { ok: true }
    when :unavailable then head(:forbidden)
    else head(:not_found)
    end
  end

  def results
    # A finished run still open (D-298): the close row is written now, as the page of the run would
    @conductor.step! if @conductor.finished?
    @pause = !preview? && Diagnosis::Pause.suggested?(acting_student)
    @summary = Diagnosis::Summary.new(@run)
    redirect_to("#{base_path}/runs/#{@run.id}") unless @summary.final? || @conductor.holding?
    @subject = @run.subject
  end

  # "Penso che la mia risposta fosse giusta": one app_event per attempt, read by
  # the teacher.
  def flag
    attempt = Attempt.where(student: acting_student, served_event_id: @run.events.select(:id)).find_by(id: params[:attempt_id])
    return head(:not_found) unless attempt

    unless AppEvent.where(kind: "answer_flagged", student: acting_student).any? { |e| JSON.parse(e.payload_json)["attempt_id"] == attempt.id }
      AppEvent.create!(kind: "answer_flagged", student: acting_student, payload_json: { attempt_id: attempt.id }.to_json)
    end
    render json: { ok: true }
  end

  private

  def load_run
    @run = DiagnosisRun.find_by(id: params[:run_id], student: acting_student) or return page_not_found

    @conductor = Diagnosis::Conductor.new(@run)
  end

  # The student reaches a run only after the release; dependencies and the
  # day's closed sitting are checked when a sitting is about to start.
  def require_open_diagnosis!
    return if preview?
    return head(:forbidden) unless diagnosis_open?
    # A run with nothing left to ask (closed, held for a pending answer, or about to close, D-432) is not waiting for another day: step! answers with the results.
    return unless action_name == "step" && !@conductor.completed?

    row = Diagnosis::Availability.for(acting_student).find { |r| r.subject == @run.subject }
    return if row&.startable || row&.status == "in_progress"

    # Not now (a dependency, a sitting that closed today): the
    # page shows "Per oggi basta così", it is not an error.
    render json: { type: "wait" }
  end
end
