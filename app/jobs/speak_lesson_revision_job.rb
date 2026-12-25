# The clips of a lesson/2 revision, after its render check has passed (D-359).
class SpeakLessonRevisionJob < SpeakRevisionJob
  WHAT = "lesson revision".freeze

  private

  def source(id) = LessonRevision.find_by(id: id).then { |revision| revision if revision&.lesson2? }
end
