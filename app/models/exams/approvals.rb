module Exams
  # Which revision of a paper the teacher approved (D-436): the latest approve_exam decision of the exam. A newer revision does not undo it: the student
  # keeps the approved one until the new one is approved.
  module Approvals
    KIND = "approve_exam".freeze

    module_function

    # The decision in force on the exam (a Course::Reads::Row), or nil.
    def decision(exam) = Course::Reads.decisions(KIND).reverse_each.find { |d| d.payload["exam"] == exam.key }

    # {exam key => id of its approved revision}, for every approved paper.
    def ids = Course::Reads.decisions(KIND).to_h { |d| [ d.payload["exam"], d.payload["exam_revision_id"] ] }

    # The latest approved revision of the exam, or nil.
    def current(exam) = (id = decision(exam)&.payload&.fetch("exam_revision_id")) && ExamRevision.find_by(id: id)

    # The approved revisions of a subject, in the order of the keys.
    def of_subject(subject)
      ExamRevision.where(id: ids.values).joins(:exam).where(exams: { subject_id: subject.id }).includes(:exam).order("exams.key").to_a
    end
  end
end
