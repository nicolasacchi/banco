module Exams
  # What approving a paper asks (D-436), like Approval::TopicGate:
  #
  #   1. the revision is the latest of its exam,
  #   2. it has a review that counts (another session, on another model than every author: D-316, D-434),
  #   3. no blocker in the latest review that counts nor in the latest of all (Providers.weighed),
  #   4. a major in one of them: the teacher gives a reason (3 to 1000 characters),
  #   5. the teacher opened the page of this very revision (the app event teacher_viewed_exam),
  #   6. the teacher confirmed having read the paper with its solutions (confirm_seen).
  #
  # The words of the operator at the console or over the API (attest_it) waive 5 and 6 and nothing else. `mechanical` is 1, 2, 3 and 5: what the page
  # shows before the form is filled. Nothing here decides.
  module Gate
    Result = Approval::TopicGate::Result
    REASON_RANGE = Approval::TopicGate::REASON_RANGE
    VIEW_KIND = "teacher_viewed_exam".freeze
    WAIVED = "exam_page_not_opened".freeze
    NOT_LATEST = "exam revision %d is not the latest of %s: approve the latest".freeze
    NO_REVIEW = "the exam revision has no review by an independent session".freeze
    BLOCKER = "the review of the exam revision has a blocker".freeze
    NOT_OPENED = "the page of exam revision %d was not opened".freeze
    CONFIRM = "the teacher did not confirm reading the paper and its solutions".freeze
    REASON_NEEDED = "a reason is required to approve despite the major findings of the review".freeze

    module_function

    def check(revision, reason_it: nil, confirm_seen: false, waive_page_opened: false)
      reasons = mechanical_reasons(revision, waive_page_opened: waive_page_opened)
      reasons << CONFIRM unless confirm_seen || waive_page_opened
      reasons << REASON_NEEDED if needs_reason?(revision) && !REASON_RANGE.cover?(reason_it.to_s.strip.length)
      Result.new(approvable: reasons.empty?, reasons: reasons)
    end

    def mechanical(revision)
      reasons = mechanical_reasons(revision)
      Result.new(approvable: reasons.empty?, reasons: reasons)
    end

    def needs_reason?(revision) = severity?(revision, "major")

    def viewed?(revision)
      AppEvent.where(kind: VIEW_KIND).where("json_extract(payload_json, '$.exam_revision_id') = ?", revision.id).exists?
    end

    # The teacher opened the page of this revision (Teacher::ExamsController; never a guest).
    def record_view!(revision) = AppEvent.create!(kind: VIEW_KIND, payload_json: { exam_revision_id: revision.id }.to_json)

    def mechanical_reasons(revision, waive_page_opened: false)
      reasons = []
      reasons << format(NOT_LATEST, revision.id, revision.exam.key) unless revision.exam.latest_revision.id == revision.id
      reasons << NO_REVIEW unless revision.counting_reviews.any?
      reasons << BLOCKER if severity?(revision, "blocker")
      reasons << format(NOT_OPENED, revision.id) unless waive_page_opened || viewed?(revision)
      reasons
    end

    def severity?(revision, severity) = revision.weighed_reviews.flat_map(&:findings).any? { |f| f["severity"] == severity }

    private_class_method :mechanical_reasons, :severity?
  end
end
