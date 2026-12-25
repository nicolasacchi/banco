module Teacher
  # «Prove d'esame» (D-436): the papers of every subject, and one paper as the student sees it with its correction under each question, the latest
  # review and the approval (a decision posted to Teacher::DecisionsController). Opening the page of the latest revision is what the gate calls
  # "read the page" (teacher_viewed_exam); a guest, a view link and the student's computer only read.
  class ExamsController < Teacher::BaseController
    def index
      @board = Teacher::ExamBoard.new(student: viewed_student)
    end

    def show
      exam = Exam.find_by(key: params[:key].to_s) or return head(:not_found)
      @subject = exam.subject
      @paper = Teacher::ExamReview.new(exam, student: viewed_student, seq: seq_param)
      return head(:not_found) unless @paper.present?

      record_view(@paper.revision) if @paper.latest?
    end

    private

    # ?revision=N, an older revision to correct the sheet of a student who did it.
    def seq_param = params[:revision].to_s[/\A[1-9]\d{0,5}\z/]&.to_i

    def record_view(revision)
      return if request.cookies[DecisionRecorder::DEVICE_COOKIE].present? || !current_identity&.teacher?
      return if Exams::Gate.viewed?(revision)

      Exams::Gate.record_view!(revision)
    end
  end
end
