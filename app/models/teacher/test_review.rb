module Teacher
  # The entry test of a subject as the teacher approves it (C-04, A-05): one screen per
  # skill with every pinned item side by side. This is the read model behind
  # /teacher/subjects/:key/test; it writes nothing (opening an item is recorded by the
  # controller, as the gate asks).
  class TestReview
    TRACE_SCRIPTS = %w[all-correct all-wrong].freeze
    CHECKLIST_PASS = %w[pass na].freeze

    SkillRow = Data.define(:skill, :label_it, :role, :item_ids, :not_assessed_reason_it, :redo_reserve, :choice_only_reason_it, :worked, :open_findings)
    Card = ItemCard::Card
    Finding = ItemCard::Finding
    Evidence = ItemCard::Evidence
    # A blocker or major finding nobody has decided yet, on a pinned revision, with where to find it.
    OpenFinding = Data.define(:finding, :skill, :label_it, :item_key, :opinion)

    attr_reader :subject, :blueprint, :approved

    def initialize(subject)
      @subject = subject
      @blueprint = Course::State.latest_blueprint(subject)
      @approved = SubjectStage.approved_blueprint(subject)
    end

    def present? = !@blueprint.nil?
    def body = @body ||= JSON.parse(blueprint.body_json)
    def graph = blueprint.skill_graph_revision
    def approved_latest? = !approved.nil? && approved.id == blueprint&.id
    def gate = @gate ||= Approval::BlueprintGate.check(blueprint)

    def labels
      @labels ||= JSON.parse(graph.body_json)["skills"].to_h { |s| [ s["key"], s["label_it"] ] }
    end

    # The rows of the test's file: a starting skill (:entry) or one of the descent pool, with its label and the item revisions it pins.
    Pinned = Data.define(:entry, :role, :label_it, :item_ids) do
      def skill = entry["skill"]
    end

    def pinned_rows
      @pinned_rows ||= (Array(body["entries"]).map { |e| [ e, :entry ] } + Array(body["descent"]).map { |d| [ d, :descent ] })
                       .map { |e, role| Pinned.new(e, role, labels[e["skill"]] || e["skill"], Array(e["items"]).map(&:to_i)) }
    end

    def skill_rows
      @skill_rows ||= begin
        ids = blueprint.pinned_item_revision_ids
        worked = Review::Gate.worked_ids(ids)
        dispositions = ReviewFinding.dispositions
        open = ReviewFinding.must_be_disposed.where(item_revision_id: ids).pluck(:id, :item_revision_id).reject { |id, _| dispositions.key?(id) }.map(&:last).tally
        pinned_rows.map do |row|
          e = row.entry
          SkillRow.new(row.skill, row.label_it, row.role, row.item_ids, e["not_assessed_reason_it"], e["redo_reserve"], e["choice_only_reason_it"],
                       row.item_ids.all? { |id| worked.include?(id) }, row.item_ids.uniq.sum { |id| open[id].to_i })
        end
      end
    end

    # What the author declared about the whole test, for the teacher to read (D-101).
    def settings
      { not_measured_it: body["not_measured_it"], intro_note_it: body["intro_note_it"], calculator: body["calculator"],
        budget: body["budget"], depends_on_subjects: Array(body["depends_on_subjects"]), kind_overrides: Array(body["kind_overrides"]) }
    end

    # The formula sheet as a declared support (D-216): its text in the latest draft, whether the
    # approved (else latest) test can offer it, and whether the teacher switched it on for the subject.
    def formula_sheet
      target = Diagnosis::FormulaSheet.target_blueprint(subject)
      { text: Diagnosis::FormulaSheet.text(blueprint), offerable: !Diagnosis::FormulaSheet.text(target).nil?,
        enabled: Diagnosis::FormulaSheet.enabled?(subject) }
    end

    def skill_row(skill) = skill_rows.find { |r| r.skill == skill }

    # The cards of one skill: every pinned item revision, side by side.
    def cards(skill)
      row = skill_row(skill) or return []
      cards = ItemCard.cards(row.item_ids)
      row.item_ids.filter_map { |id| cards[id] }
    end

    # Dry runs of the engine on the draft with two scripted students: what the test does
    # when everything is right and when everything is wrong.
    def traces
      @traces ||= TRACE_SCRIPTS.map do |name|
        plan = Diagnosis::PlanLoader.for_blueprint_revision(blueprint)
        # The teacher confirms the short answer and any pending one as the script's student
        # would be graded, so a discursive subject's trace reaches its close (D-121).
        out = Diagnosis::Simulator.run(plan, Diagnosis::ScriptedStudent.new(name), resolve_pending: name == "all-correct" ? "correct" : "wrong")
        result = out[:result]
        { script: name, end_reason: result[:end_reason], served: result[:served], minutes: (result[:counted_seconds] / 60.0).round,
          sittings: result[:sittings].size, states: result[:skills].map { |r| r[:state] }.tally }
      rescue StandardError => e
        { script: name, error: "#{e.class}: #{e.message.to_s.first(160)}" }
      end
    end

    def pinned_count = blueprint.pinned_item_revision_ids.size

    # Blocker and major findings without a decision on the pinned revisions, by skill row (D-220).
    def open_finding_list
      @open_finding_list ||= begin
        dispositions = ReviewFinding.dispositions
        by_revision = pinned_rows.each_with_object({}) { |row, h| row.item_ids.each { |id| (h[id] ||= []) << row } }
        found = ReviewFinding.must_be_disposed.where(item_revision_id: by_revision.keys).order(:id)
                             .reject { |f| dispositions.key?(f.id) }
        opinions = FindingAssessment.opinions_for(found.map(&:id))
        item_ids = ItemRevision.item_ids(found.map(&:item_revision_id))
        keys = Item.where(id: item_ids.values).pluck(:id, :key).to_h
        pinned_rows.flat_map do |row|
          found.select { |f| row.item_ids.include?(f.item_revision_id) }
               .map { |f| OpenFinding.new(f, row.skill, row.label_it, keys[item_ids[f.item_revision_id]], opinions[f.id]) }
        end
      end
    end

    # The open findings whose opinion takes a side (author_right or finding_right): the
    # teacher may follow them in one click. Waiting, split and unclear opinions stay out (D-222).
    def clear_open_list = open_finding_list.select { |o| o.opinion.clear? }
  end
end
