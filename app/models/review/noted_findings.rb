module Review
  # The findings that an author annotated «for the next revision» (stance `noted`, D-411), as `review open` and `lesson-review open` show them to a reviewer.
  # A finding whose latest answer is a note stays open, and a fresh reviewer who sees a minor problem that was already filed and annotated used to take it for
  # a new one and rate it higher round after round. Each row says what was found, how it was rated, who answered and when, so that the same text is rated the same
  # way again: severity as filed, the author's note, `noted_at`. Nothing is stored here; it only reads the append-only answers.
  module NotedFindings
    GUIDE = "annotated by the author for a next revision: if the same problem is still in the text, file it again with the severity shown here, never a higher one; " \
            "file it higher only when the text got worse since".freeze

    module_function

    # The noted findings of the item up to the revision (earlier revisions, and this one), oldest first: [row].
    def for_item(item, revision)
      findings = ReviewFinding.joins(:item_revision).where(item_revisions: { item_id: item.id }).where("item_revisions.seq <= ?", revision.seq).order(:id).includes(:item_revision).to_a
      responses = FindingResponse.latest_for(findings.map(&:id))
      findings.filter_map do |f|
        response = responses[f.id]
        next unless response&.noted?

        row(f.id, f.severity, f.item_revision, f.problem_it, f.fix_it, response).merge(quote: f.quote, field: f.field, instance: f.instance).compact
      end
    end

    # The same for the lesson reviews of the lesson's revisions up to this one.
    def for_lesson(lesson, revision)
      revisions = lesson.revisions.where("seq <= ?", revision.seq).index_by(&:id)
      entries = LessonFindings.entries(LessonReview.where(lesson_revision_id: revisions.keys))
      entries.filter_map do |e|
        next unless e.response&.noted?

        row(e.id, e.severity, revisions.fetch(e.review.lesson_revision_id), e.finding["problem_it"], e.finding["fix_it"], e.response).merge(quote: e.finding["quote"], card: e.card, block: e.block, section: e.section, exercise: e.exercise).compact
      end
    end

    # The member shared by the two kinds; the finding's id as the author answers it (`banco findings respond`).
    def row(id, severity, revision, problem_it, fix_it, response)
      { finding_id: id, severity: severity, revision_id: revision.id, seq: revision.seq, problem_it: problem_it, fix_it: fix_it, note_it: response.note_it,
        noted_at: response.created_at.utc.iso8601 }
    end
  end
end
