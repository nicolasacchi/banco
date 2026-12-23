module Course
  # The `course` block of `banco status` for one subject (A4).
  module Status
    module_function

    def for(subject)
      revision = State.latest(subject)
      rows = TopicStage.rows(subject)
      released = State.released_revision_id(subject)
      {
        revision: revision && { revision_id: revision.id, seq: revision.seq, skill_graph_revision_id: revision.skill_graph_revision_id,
                                graph_stale: State.graph_stale?(revision), warnings: State.warnings(revision) },
        released: !released.nil?, released_revision_id: released,
        topics: topic_counts(rows),
        lessons: lessons(subject),
        practice_items: practice_items(subject)
      }.tap { |h| h[:line_it] = line_it(h) }
    end

    # The line `banco status` shows for the subject (A4): "corso: 1 approvato, 2 dal docente, 8 da scrivere (11 nella mappa) · chiuso allo studente".
    def line_it(course)
      return "corso: nessuna mappa" unless course[:revision]

      t = course[:topics]
      parts = []
      parts << "#{t[:approved]} #{t[:approved] == 1 ? 'approvato' : 'approvati'}" if t[:approved].positive?
      parts << "#{t[:approved_newer_pending]} con una versione nuova" if t[:approved_newer_pending].positive?
      parts << "#{t[:awaiting_teacher]} dal docente" if t[:awaiting_teacher].positive?
      parts << "#{t[:in_review]} in revisione" if t[:in_review].positive?
      parts << "#{t[:missing]} da scrivere" if t[:missing].positive?
      "corso: #{parts.join(', ')} (#{t[:in_map]} nella mappa) · #{course[:released] ? 'aperto' : 'chiuso'} allo studente"
    end

    def topic_counts(rows)
      counts = (rows || {}).values.map(&:stage).tally
      { in_map: (rows || {}).size, missing: counts["missing"].to_i, in_review: counts["in_review"].to_i, awaiting_teacher: counts["awaiting_teacher"].to_i,
        approved: counts["approved"].to_i, approved_newer_pending: counts["approved_newer_pending"].to_i }
    end

    def lessons(subject)
      lessons = Lesson.where(subject: subject).to_a
      books = LessonSessions.books(lessons)
      latest = lessons.filter_map { |lesson| (revision = books.fetch(lesson.id).revisions.last) && [ books.fetch(lesson.id), revision ] }
      { total: latest.size, unreviewed: latest.count { |book, revision| !book.reviewed?(revision) }, sent_back: latest.count { |_, revision| Decisions.lesson_sent_back?(revision) } }
    end

    def practice_items(subject)
      ids = ItemRevision.newest.joins(:item).merge(Item.practice.where(subject: subject)).pluck(:id)
      verdicts = ItemRevision.verdicts(ids)
      states = ids.map { |id| verdicts[id]&.display_status || "validating" }.tally
      current = Validation::Rules.version.to_s
      { total: ids.size, passed: states["passed"].to_i, failed: states["failed"].to_i, awaiting_verifier: states["awaiting_verifier"].to_i,
        validating: states["validating"].to_i, error: states["error"].to_i,
        older_rules: verdicts.values.count { |v| v.status == "passed" && v.rules_version.to_s != current },
        sent_back: Teacher::SendBacks.by_revision(ids).size }
    end
  end
end
