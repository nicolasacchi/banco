# The clips of an exam paper, sheet and solutions, after its drawing has heard it (D-437).
class SpeakExamRevisionJob < SpeakRevisionJob
  WHAT = "exam revision".freeze

  private

  def source(id) = ExamRevision.find_by(id: id)
end
