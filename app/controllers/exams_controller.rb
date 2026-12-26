# «Prove d'esame» (D-436): one paper of a subject, the page around the sheet he works on by hand. Before «Comincia» it says what he needs; once started it
# holds the questions and nothing else of the paper (Exams::StudentBody.paper); after «Ho finito» the same sheet with the solutions. The sheet is the revision he
# started with (Exams::Progress), and in the teacher's preview the state lives in the session: nothing is written.
class ExamsController < ApplicationController
  include StudentCourse

  # A paper lasts longer than the login. A form sent after it expired goes to the portal, which comes back with a GET of the same address: the two GETs
  # below answer it, and the browser may follow a form of these pages to the portal. A form whose token is no longer good is asked again on a fresh page.
  rescue_from(ActionController::InvalidAuthenticityToken) { redirect_to "#{request.path}?again=1", status: :see_other }

  before_action :allow_portal_after_form
  before_action :load_exam, except: :index

  # «Prove d'esame» (D-440): all his papers, a closed row for each subject; `?subject=` is the row he comes back to, open.
  def index
    @shelf = helpers.course_exams
  end

  def show
    @state = progress.state(@exam)
    @revision = progress.revision(@exam) || @entry.revision
    @paper = Exams::StudentBody.paper(@revision)
    @solutions = Exams::StudentBody.solutions(@revision) if @state == :finished
    @started_at = progress.started_at(@exam)
    @finished_at = progress.finished_at(@exam)
  end

  def start
    progress.start!(@entry)
    back_to_paper
  end

  def show_start = back_to_paper

  # «Ho finito» is a link to this page, which holds the form: a link passes through the login and comes back.
  def confirm_finish
    return back_to_paper unless progress.state(@exam) == :started

    @paper = Exams::StudentBody.paper(progress.revision(@exam))
  end

  # A paper he did not start stays as it is: no solution opens without «Comincia».
  def finish
    progress.finish!(@entry)
    back_to_paper
  end

  private

  def load_exam
    @entry = Exams::Catalog.find(acting_student, params[:key], view: preview_view) or return page_not_found
    @exam = @entry.exam
    @subject_view = course_view.subject(@exam.subject.key)
  end

  def progress = @progress ||= Exams::Progress.new(acting_student, session: session)

  def back_to_paper = redirect_to("#{student_root}/exams/#{@exam.key}#{"?again=1" if params[:again]}", status: :see_other)

  def allow_portal_after_form
    portal = Privacy::Portal.origin
    policy = request.content_security_policy
    return unless portal && policy

    request.content_security_policy = policy.clone.tap { |p| p.form_action :self, portal }
  end
end
