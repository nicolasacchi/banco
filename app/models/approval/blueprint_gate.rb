module Approval
  # The mechanical half of approving an entry test (B-07, C-04): approve_blueprint
  # is possible only when
  #
  #   - the graph revision the blueprint references is the approved one,
  #   - every pinned item revision (entries and descent pool) is approvable?
  #     (Review::Gate, M6),
  #   - the teacher opened each pinned item in the preview (app_event
  #     teacher_viewed_item), and
  #   - the teacher played the whole test once as the preview student (a run in the
  #     context teacher_preview pinned to this very revision, closed by the engine, not by
  #     the teacher's "Chiudi l'anteprima"), OR confirmed on the page of all questions that
  #     she saw every question of this very revision (confirm_test_reviewed, D-215).
  #
  # Nothing here decides: it says what is still missing, in the teacher's words.
  #
  # The console attestation (D-260) waives exactly two requirements and nothing else: that each pinned item was
  # opened in the preview, and that the test was played to the end or confirmed as seen in full. The operator's
  # own words are recorded in the decision instead.
  module BlueprintGate
    Result = Struct.new(:approvable, :reasons, keyword_init: true) do
      def to_h = { approvable: approvable, reasons: reasons }
    end

    WAIVED = %w[items_not_opened_in_preview test_not_played_or_confirmed].freeze
    NOT_PLAYED = "the test was not played to the end as the preview student, and not confirmed as seen in full".freeze

    module_function

    def approvable?(revision) = check(revision).approvable

    def check(revision, waive_preview: false)
      reasons = []
      approved_graph = SubjectStage.approved_graph(revision.subject)
      reasons << "the graph revision #{revision.skill_graph_revision_id} of this test is not approved" unless approved_graph&.id == revision.skill_graph_revision_id
      unapproved_guests(revision).each { |skill| reasons << "the guest skill #{skill} is not in an approved graph of its subject" }
      ids = revision.pinned_item_revision_ids
      reasons << "the test pins no item" if ids.empty?
      revisions = ItemRevision.where(id: ids).select(:id, :item_id, :seq).index_by(&:id)
      gates = Review::Gate.check_all(revisions.values)
      viewed = viewed_ids
      ids.each do |id|
        unless revisions.key?(id)
          reasons << "item revision #{id} does not exist"
          next
        end
        gate = gates.fetch(id)
        reasons << "item revision #{id} is not approvable: #{gate.reasons.join('; ')}" unless gate.approvable
        reasons << "item revision #{id} was not opened in the preview" unless waive_preview || viewed.include?(id)
      end
      stale_pins(revision).each { |pin| reasons << "item revision #{pin[:pinned]} is no longer the latest passed revision of its item: #{pin[:latest]} replaced it (W-STALE-PIN)" }
      multi_skill_testlets(revision).each { |m| reasons << "item revision #{m[:revision]} is a testlet whose sub items are on #{m[:skills].join(', ')}: its answers count for #{m[:skills].first} only (W-TESTLET-MULTI-SKILL)" }
      reasons << NOT_PLAYED unless waive_preview || previewed?(revision) || reviewed?(revision)
      Result.new(approvable: reasons.empty?, reasons: reasons)
    end

    # [{pinned:, latest:}] for each pinned revision that passed but is not the newest
    # passed revision of its item (D-136).
    def stale_pins(revision) = stale_pins_for_ids(revision.pinned_item_revision_ids)

    def stale_pins_for_ids(ids)
      item_ids = ItemRevision.item_ids(ids)
      books = ItemSessions.books(item_ids.values)
      statuses = ItemRevision.statuses(books.values.flat_map { |book| book.revisions.map(&:id) })
      item_ids.sort.filter_map do |id, item_id|
        next unless statuses[id] == "passed"

        latest = books.fetch(item_id).newest_passed(statuses)
        { pinned: id, latest: latest.id } if latest && latest.id != id
      end
    end

    # [{revision:, rules_version:}] for each pinned revision whose latest validation passed under
    # another rules version than the current one (D-149). Informative: not a reason to refuse.
    def older_rules_pins(revision)
      ItemRevision.verdicts(revision.pinned_item_revision_ids).sort.filter_map do |id, verdict|
        v = Validation::ItemInfo.outdated_rules_version_of(verdict)
        { revision: id, rules_version: v } if v
      end
    end

    # [{revision:, skills:}] for each pinned testlet whose sub items span several skills: stored
    # before E-TESTLET-SKILLS (D-098) and still "passed", it would charge all answers to its first skill.
    def multi_skill_testlets(revision)
      testlets = ItemRevision.facts(revision.pinned_item_revision_ids).select { |_, facts| facts.body["kind"] == "testlet" }.keys
      return [] if testlets.empty?

      ItemRevision.where(id: testlets).order(:id).select(:id, :body_json).filter_map do |r|
        skills = Array(r.body["sub_items"]).filter_map { |s| s["skill"] }.uniq
        { revision: r.id, skills: skills } if skills.size > 1
      end
    end

    def unapproved_guests(revision)
      Array(JSON.parse(revision.body_json)["entries"]).filter_map do |e|
        next unless e["guest_of_subject"]

        owner = Course::Reads.subject(e["skill"].to_s.split(".").first)
        graph = owner && SubjectStage.approved_graph(owner)
        e["skill"] unless graph && JSON.parse(graph.body_json)["skills"].any? { |s| s["key"] == e["skill"] }
      end
    end

    def viewed_ids
      AppEvent.where(kind: "teacher_viewed_item").pluck(:payload_json).filter_map { |j| JSON.parse(j || "{}")["item_revision_id"]&.to_i }.to_set
    end

    def previewed?(revision)
      DiagnosisRun.where(student: Student.where(kind: "preview"), blueprint_revision: revision).any? { |run| played_to_the_end?(run) }
    end

    # Closed by the engine. A preview closed by the teacher's button (run_closed teacher_close) was not played.
    def played_to_the_end?(run)
      return false unless Diagnosis::Conductor.new(run).closed?

      run.events.where(kind: "run_closed").none? { |e| JSON.parse(e.payload_json || "{}")["reason"] == Diagnosis::Conductor::TEACHER_CLOSE }
    end

    # The teacher's confirmation "I saw all the questions" for this exact revision.
    def reviewed?(revision)
      Course::Reads.decisions("confirm_test_reviewed").any? { |d| d.subject_id == revision.subject_id && d.payload["revision_id"] == revision.id }
    end
  end
end
