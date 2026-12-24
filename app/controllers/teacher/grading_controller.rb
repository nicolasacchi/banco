module Teacher
  # «Contestazioni». First what the student sent with «Per me va bene così» and waits for her (D-433, Teacher::Contests): each with the question, his answer,
  # the right one and the form that posts the decision `resolve_attempt`, as «Correzioni» does; then the settled ones. Below, the monitor of D-368: where the
  # grader may be wrong before he says so (Teacher::GradingReview). The page itself writes nothing; the same rows come over the API
  # (Api::V1::GradingReviewController). A guest, and so a view link, reads the questions and the numbers, never what the student typed, and has no form.
  class GradingController < Teacher::BaseController
    def show
      @student = viewed_student
      @filters = filters
      @contests = Teacher::Contests.new(student: @student, subject: @filters[:subject]) if @student # whatever the day: an open one waits until she settles it
      @review = Teacher::GradingReview.new(student: @student, since: since_time, subject: @filters[:subject]) if @student
      @subjects = Subject.order(:position)
      @subject_names = @subjects.to_h { |subject| [ subject.key, subject.name_it ] }
    end

    private

    # The filters of the query that mean something; any other value is left out (a page, not an API: no error for a stale link).
    def filters = { subject: params[:subject].presence_in(Subject.pluck(:key)), since: day(params[:since]) }.compact

    # A date as 2026-11-16, or nil.
    def day(text)
      text.to_s.match?(/\A\d{4}-\d{2}-\d{2}\z/) ? Date.iso8601(text.to_s).iso8601 : nil
    rescue Date::Error
      nil
    end

    def since_time = @filters[:since] ? Date.iso8601(@filters[:since]).in_time_zone("UTC") : nil
  end
end
