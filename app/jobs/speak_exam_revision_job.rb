# The clips of an exam paper, sheet and solutions, after its drawing has heard it (D-437). Behind the lessons: a paper has hundreds, and a lesson he is
# studying does not wait for them.
class SpeakExamRevisionJob < SpeakRevisionJob
  WHAT = "exam revision".freeze
  queue_with_priority 10

  private

  def source(id) = ExamRevision.find_by(id: id)
end
