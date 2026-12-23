module Teacher
  # The teacher's first page (C-04): each subject with its stage, its counts, what waits
  # for the teacher and the minutes spent so far. Read-only.
  class Home
    def initialize(student: Student.official)
      @student = student
    end

    Row = Data.define(:subject, :stage, :items, :waiting, :minutes, :has_graph, :has_blueprint, :course, :clear, :blocked)
    # The course line of a subject (A10): topics approved against the topics of the map, and whether it is open.
    # awaiting: topics the teacher may approve; in_review: topics the agents still work on; missing: topics not written.
    CourseLine = Data.define(:approved, :total, :open, :awaiting, :in_review, :missing)

    def rows
      @rows ||= begin
        subjects = Subject.order(:position).to_a
        read_together(subjects)
        subjects.map { |s| row(s) }
      end
    end

    def corrections = corrections_by_subject.values.sum

    # {Subject => answers that wait for the teacher in it} (the evening screen's list).
    def corrections_by_subject
      @corrections_by_subject ||= Corrections.call(student: @student).then { |c| (c.short_answers.map(&:subject) + c.verdicts.map(&:subject)).tally }
    end

    def minutes = @minutes ||= Minutes.summary

    def consent_recorded? = Course::Reads.decisions("record_consent").any?

    def released? = Diagnosis::Release.open?

    # How many subjects wait for the teacher in some way.
    def waiting_total = rows.count { |r| r.waiting.any? }

    # One Teacher::TestReview per subject for the whole page: the findings list and the clear-opinion list share it.
    def review_for(subject) = (@reviews ||= {})[subject.id] ||= TestReview.new(subject)

    private

    # What the rows ask of the pinned exercises and of the topics, read once for all the subjects (D-428) and kept in Course::Reads.
    def read_together(subjects)
      Course::TopicStage.rows_of(subjects)
      pinned = ItemRevision.item_ids(subjects.filter_map { |s| Course::State.latest_blueprint(s) }.flat_map(&:pinned_item_revision_ids))
      ItemRevision.verdicts(ItemSessions.books(pinned.values).values.flat_map { |book| book.revisions.map(&:id) })
    end

    # waiting: [[code, count-or-nil], ...] in the order the teacher should take them.
    def row(subject)
      info = SubjectStage.for(subject)
      graph = Course::State.latest_graph(subject)
      blueprint = Course::State.latest_blueprint(subject)
      waiting = []
      waiting << [ :graph_to_approve, nil ] if graph && info[:graph][:approved_revision_id] != graph.id
      review = blueprint && review_for(subject)
      findings = review ? review.open_finding_list.size : undisposed_without_blueprint(subject)
      waiting << [ :findings, findings ] if findings.positive?
      sent = info[:items][:sent_back]
      waiting << [ :sent_back, sent ] if sent.positive?
      pending_test = blueprint && info[:blueprint][:approved_revision_id] != blueprint.id
      gate = pending_test ? Approval::BlueprintGate.check(blueprint) : nil
      waiting << [ :test_to_approve, nil ] if gate&.approvable
      Row.new(subject, info[:stage], info[:items], waiting, minutes[:by_subject][subject.key].to_i, !graph.nil?, !blueprint.nil?, course_line(subject),
              review ? review.clear_open_list.size : 0, blocked_reason(info[:stage], gate))
    end

    # One short reason why a test that only waits for the teacher cannot be approved yet, in Italian; nil otherwise.
    # The findings the teacher has not decided are the "findings" line, not a reason of their own.
    def blocked_reason(stage, gate)
      return nil unless stage == "awaiting_teacher" && gate && !gate.approvable

      reasons = gate.reasons.reject { |r| r.include?("without the teacher's disposition") }
      reasons.first && Wording.italian(reasons.first)
    end

    def course_line(subject)
      rows = Course::TopicStage.rows(subject) or return nil
      approved = rows.values.count { |r| %w[approved approved_newer_pending].include?(r.stage) }
      stages = rows.values.map(&:stage).tally
      CourseLine.new(approved, rows.size, !Course::State.released_revision_id(subject).nil?, stages["awaiting_teacher"].to_i, stages["in_review"].to_i, stages["missing"].to_i)
    end

    # Blocker and major findings the teacher has not decided, with no blueprint yet (with one, the
    # list is the test overview's, the pinned revisions): the latest revision of each item that is
    # not a reserve item (D-125), shown without a link.
    def undisposed_without_blueprint(subject)
      latest = Item.latest_diagnosis.fetch(subject.id, []).filter_map(&:revision_id)
      dispositions = ReviewFinding.dispositions
      ReviewFinding.must_be_disposed.where(item_revision_id: latest).pluck(:id).count { |id| !dispositions.key?(id) }
    end
  end
end
