# Who worked on a set of lessons, read once for the whole set (D-428), as ItemWork for the items: the revisions without their
# texts, the sessions that filed a review on each, the sessions' true models. LessonSessions asks the questions.
class LessonWork
  LIGHT = %i[id lesson_id seq author_session_id].freeze

  def initialize(lessons)
    @lesson_ids = lessons.map(&:id)
  end

  # The revisions of a lesson in order, as LessonRevision rows that hold only the LIGHT columns.
  def revisions(lesson_id) = by_lesson.fetch(lesson_id, [])

  # The AgentSession rows of these ids, by id, each with its corrections. The first question reads the authors of every revision of the set.
  def sessions(ids)
    missing = ids.reject { |id| known.key?(id) }
    if missing.any?
      authors = by_lesson.values.flatten.filter_map(&:author_session_id)
      AgentSession.where(id: (missing + authors).uniq - known.keys).includes(:corrections).each { |s| known[s.id] = s }
    end
    known.values_at(*ids.sort).compact
  end

  # The sessions that filed a review of a revision, in the order of the rows.
  def reviewers(revision_id)
    @reviewers ||= begin
      pairs = LessonReview.where(lesson_revision_id: LessonRevision.where(lesson_id: @lesson_ids).select(:id)).order(:id).pluck(:lesson_revision_id, :agent_session_id)
      sessions(pairs.map(&:last).uniq)
      pairs.group_by(&:first).transform_values { |list| list.map { |_, session_id| known.fetch(session_id) } }
    end
    @reviewers.fetch(revision_id, [])
  end

  private

  def by_lesson
    @by_lesson ||= LessonRevision.where(lesson_id: @lesson_ids).order(:lesson_id, :seq).select(*LIGHT).group_by(&:lesson_id)
  end

  def known = @known ||= {}
end
