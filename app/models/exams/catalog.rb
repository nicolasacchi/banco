module Exams
  # The papers a student sees (D-436): of the subjects he sees (Course::StudentView#subjects), in the order of the keys. The official student and the
  # official view of the teacher's preview read the approved revision of each paper (a paper with none is not there); a trial student and the preview's
  # drafts view read the latest one, `approved` false while the teacher has not approved that very revision.
  #
  #   Exams::Catalog.keys(student, view: nil)           # => ["math.prova-1", ...] of every subject; no text of a paper is read
  #   Exams::Catalog.for(student, subject, view: nil)   # => [Entry] of one subject; the revisions are light: `facts` for a list, `body` when it is asked
  #   Exams::Catalog.all(student, view: nil)            # => [Entry] of every subject, in one read
  #   Exams::Catalog.find(student, key, view: nil)      # => Entry, or nil for a paper he may not see
  #
  # `course:` is his Course::StudentView when the caller has one (it says which subjects he sees).
  #
  # A paper is 20 KB: which revision is shown is read once per request for all of them (Course::Reads, D-428), the texts of the wanted ones alone (D-430).
  module Catalog
    Entry = Data.define(:exam, :revision, :approved) do
      def key = exam.key
    end
    # The revision shown of a paper, by its id.
    Shown = Data.define(:exam, :revision_id, :approved)

    module_function

    def keys(student, view: nil, course: nil) = visible(student, view, course).map { |shown| shown.exam.key }

    def for(student, subject, view: nil, course: nil) = entries(visible(student, view, course).select { |s| s.exam.subject_id == subject.id })

    def all(student, view: nil, course: nil) = entries(visible(student, view, course))

    def entries(shown)
      return [] if shown.empty?

      revisions = ExamRevision.light.where(id: shown.map(&:revision_id)).index_by(&:id)
      shown.map { |s| entry(s, revisions.fetch(s.revision_id)) }
    end

    def find(student, key, view: nil)
      shown = visible(student, view, nil).find { |s| s.exam.key == key.to_s }
      entry(shown, ExamRevision.find(shown.revision_id)) if shown
    end

    def entry(shown, revision)
      revision.association(:exam).target = shown.exam
      Entry.new(exam: shown.exam, revision: revision, approved: shown.approved)
    end

    # The papers of the subjects he sees.
    def visible(student, view, course)
      subject_ids = (course || Course::StudentView.new(student, view: view)).subjects.map { |sv| sv.subject.id }
      return [] if subject_ids.empty?

      all_shown(student.kind == "preview" ? view != :drafts : student.official?).select { |s| subject_ids.include?(s.exam.subject_id) }
    end

    def all_shown(official)
      Course::Reads.fetch(:exams_shown, official) do
        approved = Approvals.ids
        exams = Exam.includes(:subject).order(:key).to_a
        latest = official ? {} : ExamRevision.group(:exam_id).maximum(:id)
        exams.filter_map do |exam|
          id = official ? approved[exam.key] : latest[exam.id]
          Shown.new(exam: exam, revision_id: id, approved: approved[exam.key] == id) if id
        end.freeze
      end
    end

    private_class_method :entries, :entry, :visible, :all_shown
  end
end
