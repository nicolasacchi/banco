# The words the pages of the exam papers share (D-436).
module TeacherExamsHelper
  EXAM_STATE_TONES = { "draft" => :muted, "to_revise" => :error, "ready" => :nearly, "newer" => :nearly, "approved" => :success }.freeze

  def exam_state_pill(paper)
    tag.span(ui_pill(t("teacher.exams.state.#{paper.state}"), EXAM_STATE_TONES.fetch(paper.state), icon: ("circle-check" if paper.state == "approved")), data: { exam_state: paper.state })
  end

  # What the state means for the teacher, in one line; nil when the pill says it all.
  def exam_state_note(paper)
    return t("teacher.exams.state_note.approved_working", latest: paper.revision.seq, seq: paper.approved.seq) if paper.working?
    return nil if paper.state == "approved"

    t("teacher.exams.state_note.#{paper.state}", seq: paper.approved&.seq)
  end

  # "Rilievi della revisione: 1 grave, 2 lievi", of the latest review of the latest revision.
  def exam_findings_line(paper)
    counts = paper.severities.map { |severity, n| t("teacher.exams.findings.#{severity}", count: n) }
    "#{t('teacher.exams.findings.label')} #{paper.review ? (counts.presence || [ t('teacher.exams.findings.none') ]).join(', ') : t('teacher.exams.findings.not_reviewed')}."
  end

  # "Ufficiale: cominciata il ..., finita il ...", or nil before the official student's first login.
  def exam_student_line(paper)
    return nil unless paper.progress

    t("teacher.exams.student.#{paper.progress}", who: student_label(viewed_student), started: paper.started_at && teacher_time(paper.started_at),
                                                 finished: paper.finished_at && teacher_time(paper.finished_at))
  end

  # The page of one revision of a paper, the chosen student kept; no number for the latest.
  def with_revision(exam, revision, entry)
    teacher_exam_path(**{ key: exam.key, revision: (revision.seq unless revision.id == entry.revision.id) }.compact, **student_param)
  end
end
