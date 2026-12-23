# Where a subject stands in the content cycle, for `banco status` (B-07, E-05):
#
#   drafting          no graph or no entry test yet, or an item that failed validation
#   validating        an item revision is waiting for, or retrying, its validation
#   in_review         graph and entry test are in, every pinned item passed; the
#                     review and the blind solve have not finished
#   awaiting_teacher  everything the agent does is done: only the teacher is left
#   approved          the teacher approved a graph and an entry test
#
# No command goes past awaiting_teacher: approval is a decision of the teacher in
# the browser (firm rule 2). awaiting_teacher means every pinned revision has an
# expert review and a blind solve; what they found is the teacher's to dispose of.
class SubjectStage
  STAGES = %w[drafting validating in_review awaiting_teacher approved].freeze

  class << self
    # The graph revision the teacher approved last, or nil.
    def approved_graph(subject) = approved(subject, "approve_skill_graph", SkillGraphRevision)

    def approved_blueprint(subject) = approved(subject, "approve_blueprint", BlueprintRevision)

    # "console" or "api" when the decision that approved this kind last was recorded outside the browser (D-260, D-327), else nil.
    def approval_origin(subject, kind)
      last = Decision.where(subject: subject, kind: kind).order(:id).last
      return "console" if last&.console?

      "api" if last&.api?
    end

    # The operator's words when the latest approve_blueprint of the subject was a console approval that waived the
    # preview requirements (D-260), else nil.
    def blueprint_attestation(subject)
      payload = Course::Reads.decisions("approve_blueprint").reverse_each.find { |d| d.subject_id == subject.id }&.payload || {}
      payload["attested"] ? payload["attest_it"].presence : nil
    end

    def for(subject)
      graph = Course::State.latest_graph(subject)
      blueprint = Course::State.latest_blueprint(subject)
      approved_g = approved_graph(subject)
      approved_b = approved_blueprint(subject)
      latest = latest_items(subject)
      items = item_states(latest)
      {
        key: subject.key,
        name_it: subject.name_it,
        stage: stage(subject, graph, blueprint, approved_g, approved_b, items),
        graph: revision_row(graph, approved_g),
        blueprint: revision_row(blueprint, approved_b),
        graph_approved: !approved_g.nil?,
        blueprint_approved: !approved_b.nil?,
        pending_revision: pending?(graph, approved_g) || pending?(blueprint, approved_b),
        items: items.values.tally.then { |t| { total: items.size, passed: t["passed"].to_i, failed: t["failed"].to_i, awaiting_verifier: t["awaiting_verifier"].to_i, validating: t["validating"].to_i, error: t["error"].to_i, older_rules: older_rules(latest), sent_back: sent_back(latest), reserve: reserve(latest, blueprint) } }
      }
    end

    private

    def approved(subject, kind, model)
      approved = Course::Reads.fetch(:approved_revisions, kind) do
        last = Course::Reads.decisions(kind).to_h { |d| [ d.subject_id, d.payload["revision_id"] ] }
        revisions = model.where(id: last.values).index_by(&:id)
        last.transform_values { |id| revisions[id] }
      end
      approved[subject.id]
    end

    def revision_row(latest, approved)
      return nil unless latest

      row = { revision_id: latest.id, seq: latest.seq, approved_revision_id: approved&.id }
      if latest.is_a?(BlueprintRevision)
        row[:stale_pins] = Approval::BlueprintGate.stale_pins(latest)
        row[:multi_skill_testlets] = Approval::BlueprintGate.multi_skill_testlets(latest)
        row[:older_rules_pins] = Approval::BlueprintGate.older_rules_pins(latest)
      end
      row
    end

    def pending?(latest, approved) = !latest.nil? && !approved.nil? && latest.id != approved.id

    # The items of the entry test of the subject, each an Item::Latest (its latest revision) with that revision's latest verdict or nil. Read once
    # for every subject (D-428).
    def latest_items(subject)
      items = Item.latest_diagnosis
      verdicts = ItemRevision.verdicts(items.values.flatten.filter_map(&:revision_id))
      items.fetch(subject.id, []).map { |item| [ item, verdicts[item.revision_id] ] }
    end

    # Items whose latest revision the teacher sent back and nobody has replaced yet.
    def sent_back(items)
      back = Teacher::SendBacks.by_revision
      items.count { |item, _| back.key?(item.revision_id) }
    end

    # Items whose latest revision passed under an older rules version than the current
    # one (D-147): the rules may have tightened since, so a dry run is worth it.
    def older_rules(items)
      current = Validation::Rules.version.to_s
      items.count { |_, verdict| verdict && verdict.status == "passed" && verdict.rules_version.to_s != current }
    end

    # How many items the latest entry test does not pin (Item.reserve); none without a test.
    def reserve(items, blueprint)
      return 0 unless blueprint

      pinned = ItemRevision.item_ids(blueprint.pinned_item_revision_ids).values.to_set
      items.count { |item, _| !pinned.include?(item.item_id) }
    end

    # {item key => passed|failed|awaiting_verifier|validating|error} for the latest revision of each item.
    def item_states(items) = items.to_h { |item, verdict| [ item.key, verdict&.display_status || "validating" ] }

    # A subject with no entry test (D-344) needs no blueprint: its graph is the whole of its cycle (approved with the graph, and
    # only the teacher is left once the graph is in).
    def stage(subject, graph, blueprint, approved_g, approved_b, items)
      tested = subject.entry_test?
      return "approved" if approved_g && (approved_b || !tested)
      return "validating" if items.values.any? { |s| %w[validating error].include?(s) }
      return "drafting" unless graph && (blueprint || !tested)
      return "awaiting_teacher" unless blueprint
      return "drafting" if pinned_not_passed?(blueprint)

      review_done?(subject, blueprint) ? "awaiting_teacher" : "in_review"
    end

    def pinned_not_passed?(blueprint) = ItemRevision.statuses(blueprint.pinned_item_revision_ids).values.any? { |status| status != "passed" }

    # The agents' side of the review is done when every pinned revision has an expert
    # review and a blind solve (Review::Gate.worked?). The findings are the teacher's.
    def review_done?(_subject, blueprint)
      ids = blueprint.pinned_item_revision_ids
      Review::Gate.worked_ids(ids).size == ids.size
    end
  end
end
