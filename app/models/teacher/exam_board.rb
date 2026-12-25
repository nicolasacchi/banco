module Teacher
  # The exam papers as the teacher reads them (D-436): each with its latest revision, one plain state, the findings of the latest review and where the
  # chosen student is with it. Read-only; approving is a decision (approve_exam). The papers are read together: a page asks no more when there are more, and
  # takes from the text of a paper only the facts of its card (ExamRevision.light, D-430). student nil: the papers without where he is; facts false: their
  # states alone, and no text is opened.
  class ExamBoard
    # approved: the approved revision (what the student sees) or nil; review: the latest review of the latest revision or nil; weighed: the reviews of it that
    # the gate reads (Providers.weighed); read: one of its reviews counts (D-316); progress: where the student is (:todo, :started, :finished), nil before the official student's first login.
    Paper = Data.define(:exam, :revision, :approved, :review, :weighed, :read, :progress, :started_at, :finished_at, :his_revision) do
      def key = exam.key
      def subject = exam.subject
      def title_it = revision.facts["title_it"]
      def approved_latest? = approved&.id == revision.id

      # draft: nobody independent has read it; to_revise: one of the weighed reviews has a blocker, a new revision is needed; ready: only the teacher is missing;
      # newer: ready, with an older revision approved; approved: the latest is, or an older one is and the latest is not ready for the teacher.
      def state
        return "approved" if approved_latest?

        stage = !read ? "draft" : severities.key?("blocker") ? "to_revise" : "ready"
        return stage unless approved
        stage == "ready" ? "newer" : "approved"
      end

      # Approved, and the agents are at work on a newer revision.
      def working? = state == "approved" && !approved_latest?

      # Only the teacher is missing.
      def waiting? = %w[ready newer].include?(state)

      # {"blocker" => 1, ...} of the weighed reviews, the gravest first.
      def severities
        counts = weighed.flat_map(&:findings).map { |finding| finding["severity"] }.tally
        ReviewFinding::SEVERITIES.filter_map { |severity| [ severity, counts[severity] ] if counts[severity] }.to_h
      end
    end

    def initialize(student:, exams: Exam.all, facts: true)
      @student = student
      @revisions = facts ? ExamRevision.light : ExamRevision.select(:id, :exam_id, :seq)
      @exams = exams
    end

    # {subject => [Paper]} in the subjects' order, only the subjects that have papers.
    def by_subject = @by_subject ||= papers.group_by(&:subject).sort_by { |subject, _| subject.position.to_i }.to_h

    def subjects_without = Subject.order(:position).to_a - by_subject.keys

    def papers
      @papers ||= begin
        exams = @exams.includes(:subject).order(:key).to_a
        latest = @revisions.newest.where(exam_id: exams.map(&:id)).index_by(&:exam_id)
        reviews = ::ExamReview.light.where(exam_revision_id: latest.values.map(&:id)).includes(agent_session: :corrections).group_by(&:exam_revision_id)
        approved = Exams::Approvals.ids
        his = exams.to_h { |exam| [ exam.key, @student && progress.revision_id(exam) ] }
        others = @revisions.where(id: (approved.values_at(*exams.map(&:key)) + his.values).compact.uniq).index_by(&:id)
        exams.filter_map do |exam|
          revision = latest[exam.id] or next
          read = reviews.fetch(revision.id, [])
          counting = counting(revision, read)
          Paper.new(exam: exam, revision: revision, approved: others[approved[exam.key]], review: read.max_by(&:id), weighed: Providers.weighed(read, counting), read: counting.any?, progress: @student && progress.state(exam),
                    started_at: @student && progress.started_at(exam), finished_at: @student && progress.finished_at(exam), his_revision: others[his[exam.key]])
        end
      end
    end

    private

    def progress = @progress ||= Exams::Progress.new(@student)

    # ExamRevision#counting_reviews, with the authors of every paper read once.
    def counting(revision, reviews)
      authors = authors_of(revision.exam_id)
      reviews.select { |review| Providers.independent?(review.agent_session, authors) }
    end

    def authors_of(exam_id)
      @authors ||= begin
        # two questions that an index answers alone: the author's column comes after the text in the row
        exam_ids = ExamRevision.where(exam_id: @exams.select(:id)).pluck(:id, :exam_id).to_h
        pairs = ExamRevision.where.not(author_session_id: nil).pluck(:id, :author_session_id).filter_map { |id, session_id| [ exam_ids[id], session_id ] if exam_ids[id] }.uniq
        sessions = AgentSession.includes(:corrections).where(id: pairs.map(&:last)).index_by(&:id)
        pairs.group_by(&:first).transform_values { |rows| rows.map { |_, id| sessions.fetch(id) } }
      end
      @authors.fetch(exam_id, [])
    end
  end
end
