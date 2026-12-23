module Review
  # The mechanical half of the teacher's approval (A-05): whether an item revision
  # may be approved. approvable? is true when
  #
  #   - its validation passed,
  #   - an expert review and a blind solve exist on this exact revision, and
  #   - every blocker and major finding of the revision has a disposition of the
  #     teacher (decision kind dispose_finding), none of them a fix request, and
  #   - the teacher has not sent the revision back (send_back_item, "Rimanda").
  #
  # There is no agent verdict and no waiver: the agents report and the teacher
  # decides (firm rule 2). A fix request means the revision is to be replaced, so it
  # keeps the gate shut.
  #
  # A review or a blind solve counts only when its session ran on another TRUE model than the authors of the revision (D-316,
  # Providers.independent?, read each time with AgentSession#model, which a correction can change; D-391: the authors of the
  # revisions after the last approved, independently worked base, else every author of the item).
  module Gate
    Result = Struct.new(:approvable, :reasons, :open_findings, keyword_init: true) do
      def to_h = { approvable: approvable, reasons: reasons, open_findings: open_findings }
    end

    module_function

    def approvable?(revision) = check(revision).approvable

    def check(revision) = check_all([ revision ]).fetch(revision.id)

    # {revision id => Result} for many revisions (their id, item_id and seq are all it reads of them), each table read once for the whole set (D-428).
    def check_all(revisions)
      ids = revisions.map(&:id)
      statuses = ItemRevision.statuses(ids)
      books = ItemSessions.books(revisions.map(&:item_id))
      must = ReviewFinding.must_be_disposed.where(item_revision_id: ids).order(:id).pluck(:item_revision_id, :id).group_by(&:first).transform_values { |rows| rows.map(&:last) }
      dispositions = ReviewFinding.dispositions
      revisions.to_h do |revision|
        [ revision.id, result(revision, statuses[revision.id], books.fetch(revision.item_id), must.fetch(revision.id, []), dispositions) ]
      end
    end

    def result(revision, status, book, must, dispositions)
      reasons = []
      reasons << "validation has not passed" unless status == "passed"
      reasons << review_reason(book, ItemReview, revision, "expert review")
      reasons << review_reason(book, BlindSolve, revision, "blind solve")
      reasons.compact!
      open = must.reject { |id| dispositions.key?(id) }
      fixes = must.select { |id| dispositions[id] == "fix_requested" }
      reasons << "the teacher sent this revision back: a new revision is needed" if Teacher::SendBacks.sent_back?(revision)
      reasons << "#{open.size} blocker or major finding(s) without the teacher's disposition" if open.any?
      reasons << "#{fixes.size} finding(s) the teacher asked to fix: a new revision is needed" if fixes.any?
      Result.new(approvable: reasons.empty?, reasons: reasons, open_findings: open)
    end

    # The agent's side is done for a revision: a review and a blind solve exist that count (D-316: independent
    # by the true model of the session).
    def worked?(revision) = worked_ids([ revision.id ]).any?

    # The ids of the revisions, among these, on which the agent's side is done; an id that does not exist is not.
    def worked_ids(ids)
      item_ids = ItemRevision.item_ids(ids)
      books = ItemSessions.books(item_ids.values)
      item_ids.select { |id, item_id| (book = books.fetch(item_id)).worked?(book.revision(id)) }.keys.to_set
    end

    # nil when a row counts. The words matter: Teacher::Wording turns them into Italian.
    def review_reason(book, klass, revision, what)
      return nil if book.counting?(klass, revision)
      return "no #{what} on this revision" unless book.filed?(klass, revision)

      "no independent #{what} on this revision: the session that filed it runs on the same model as an author of the item"
    end
  end
end
