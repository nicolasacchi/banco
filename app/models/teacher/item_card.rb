module Teacher
  # One pinned item revision as the teacher reads it (C-04, D-220): the sample instances, the error
  # catalogue, the gate, the review, the blind solve and the findings with their dispositions. Shared by the
  # entry test's skill screens (TestReview) and the topic review (TopicReview). Read-only.
  module ItemCard
    SAMPLES = 4

    Card = Data.define(:revision, :item, :body, :samples, :catalogue, :sources, :gate, :review, :blind, :findings, :send_backs, :superseded, :review_by, :blind_by, :rows)
    # The rows of a matching's instances (D-370): the fewest and the most left rows over all its instances, or nil for any other item.
    Rows = Data.define(:min, :max) do
      def label = min == max ? max.to_s : "#{min}\u2013#{max}"
    end
    # Who filed the latest review or blind solve, on which TRUE model (D-316), and whether it counts.
    Provenance = Data.define(:session, :independent)
    # opinion: the third reviewer's FindingOpinion (D-222). closure: for a minor finding without a decision,
    # what the third reviewer's agreeing opinions make of it, :closed or :to_fix, else nil (a derived state, no decision row).
    Finding = Data.define(:finding, :disposition, :new_revision_expected, :evidence, :response, :opinion, :closure)
    # What the teacher needs to judge a blind-solve finding (D-220): the key of the instance as the
    # student would type it, the other answers accepted, and what the solver wrote.
    Evidence = Data.define(:key, :accepted, :solver_answer, :dont_know)

    module_function

    # {revision id => Card} for the revisions of a page: what the cards read is loaded for all of them, one read per table (D-428).
    def cards(ids)
      revisions = ItemRevision.where(id: ids).includes({ item: :subject }, :instances, { findings: :blind_solve }, { reviews: { agent_session: :corrections } },
                                                       { blind_solves: { agent_session: :corrections } }).to_a
      finding_ids = revisions.flat_map { |rev| rev.findings.map(&:id) }.sort
      read = { gates: Review::Gate.check_all(revisions), books: ItemSessions.books(revisions.map(&:item_id)), dispositions: ReviewFinding.dispositions, back: SendBacks.by_revision,
               responses: FindingResponse.latest_for(finding_ids), opinions: FindingAssessment.opinions_for(finding_ids) }
      revisions.to_h { |rev| [ rev.id, build(rev, **read) ] }
    end

    def build(rev, gates:, books:, dispositions:, back:, responses:, opinions:)
      item_body = rev.body
      samples = rev.instances.sort_by(&:id).first(SAMPLES).each_with_index.map { |inst, i| InstanceView.new(inst, item_body, i + 1) }
      review = rev.reviews.max_by(&:id)
      blind = rev.blind_solves.max_by(&:id)
      later = books.fetch(rev.item_id).revisions.last.seq > rev.seq
      findings = rev.findings.sort_by(&:id).map do |f|
        disposition = dispositions[f.id]
        closure = f.severity == "minor" && disposition.nil? ? opinions[f.id].minor_outcome : nil
        Finding.new(f, disposition, disposition == "fix_requested" && !later, evidence_of(f, rev, item_body), responses[f.id], opinions[f.id], closure)
      end
      Card.new(rev, rev.item, item_body, samples, catalogue_of(item_body), Array(item_body["sources"]), gates.fetch(rev.id),
               review && JSON.parse(review.checklist_json), blind && JSON.parse(blind.results_json), findings, back[rev.id] || [], later,
               review && provenance(review, rev), blind && provenance(blind, rev), rows_of(rev, item_body))
    end

    def provenance(row, rev) = Provenance.new(row.agent_session, Providers.counting([ row ], rev.item, revision: rev).any?)

    # D-370: how many rows the student reads in a matching, from every instance stored for the revision.
    def rows_of(rev, item_body)
      return nil unless item_body["component"] == "matching"

      sizes = rev.instances.map { |inst| Array(JSON.parse(inst.display_json)["left"]).size }
      sizes.empty? ? nil : Rows.new(sizes.min, sizes.max)
    end

    # Only a blind-solve finding about an instance has evidence; a review finding quotes the item itself.
    def evidence_of(finding, rev, item_body)
      return nil unless finding.source == "blind_solve" && finding.instance

      row = rev.instances.sort_by(&:id)[finding.instance - 1] or return nil
      view = InstanceView.new(row, item_body, finding.instance)
      accepted = Array(item_body["accept"]) + (row.accept_json.present? ? Array(JSON.parse(row.accept_json)) : [])
      answers = finding.blind_solve ? JSON.parse(finding.blind_solve.answers_json) : []
      given = Array(answers).find { |a| a.is_a?(Hash) && a["instance"] == finding.instance }
      Evidence.new(view.key, accepted.map(&:to_s).uniq, given && raw_answer(given["answer"]), given.nil? || given["dont_know"] == true)
    end

    # The solver's answer as it was written: text as is, anything structured as JSON.
    def raw_answer(value)
      value.is_a?(String) ? value : JSON.generate(value)
    end

    def catalogue_of(body)
      return Array(body["error_catalogue"]) unless body["kind"] == "testlet"

      Array(body["sub_items"]).flat_map { |s| Array(s["error_catalogue"]).map { |e| e.merge("sub_item" => s["id"]) } }
    end
  end
end
