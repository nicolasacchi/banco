module Exams
  # Where a paper is on its way to the student (D-436), derived: the author sees whose turn it is.
  #
  #   superseded        a newer revision exists
  #   approved          the teacher approved this very revision
  #   in_review         no review that counts yet
  #   changes_needed    the review has a blocker: the author submits a new revision
  #   awaiting_teacher  nothing is open on the agents' side
  module Stage
    module_function

    def of(revision)
      return "superseded" unless revision.exam.latest_revision.id == revision.id
      return "approved" if Approvals.ids[revision.exam.key] == revision.id

      reasons = Gate.mechanical(revision).reasons
      if reasons.include?(Gate::NO_REVIEW) then "in_review"
      elsif reasons.include?(Gate::BLOCKER) then "changes_needed"
      else "awaiting_teacher"
      end
    end
  end
end
