module Diagnosis
  # The thin ActiveRecord side of the engine: reads the pinned blueprint and graph
  # revisions, the pool of instances and what the student has seen, and hands
  # the pure engine a Plan. It writes nothing.
  class PlanLoader
    # The plan of a run: its pinned blueprint revision and its seed salt, with the
    # results of the student's runs in other subjects (reused, B-03) and every
    # fingerprint seen in the student's other runs (redo never repeats one).
    def self.for_run(run, reuse: true)
      Reads.fetch(:plan, run.id, reuse) do
        new(run.blueprint_revision, student: run.student, seed_salt: run.seed_salt, run: run, reuse: reuse).plan
      end
    end

    # The rows of Derivation.result for a run read alone: its light plan (no other subject reused) and its events.
    # What the student's other runs are reused as (external_states) and what the list calls «checking».
    def self.light_skills(run)
      Reads.fetch(:light_skills, run.id) do
        Derivation.result(for_run(run, reuse: false), EventLoader.for_run(run)).fetch(:skills).freeze
      end
    end

    # The student's runs, oldest first, each with its blueprint revision and that one's graph.
    def self.runs_of(student)
      Reads.fetch(:runs, student.id) do
        DiagnosisRun.where(student: student).includes(:student, :subject, blueprint_revision: %i[subject skill_graph_revision]).order(:created_at, :id).to_a
      end
    end

    # Reads together what the plans and the events of all the student's runs need (D-428). Whoever asks for the full plan of one run needs the
    # others too (reuse), and the pages that list the subjects ask for every run.
    def self.preload(student)
      Reads.fetch(:preloaded, student.id) do
        runs = runs_of(student).reject { |run| EventLoader.voided?(run) }
        EventLoader.preload(runs)
        pool(runs.map(&:blueprint_revision).uniq.flat_map(&:pinned_item_revision_ids))
        true
      end
    end

    # {item revision id => [its body, its instances], or nil when it is not there or its latest validation did not pass}. What a plan asks of an
    # exercise is in two indexes (ItemRevision::Facts, ItemInstance::Facts, D-430); only a testlet, whose skills are in its sub items, is read whole.
    def self.pool(ids)
      known = Reads.fetch(:pool) { {} }
      missing = ids.uniq.reject { |id| known.key?(id) }
      if missing.any?
        passed = ItemRevision.statuses(missing).select { |_, status| status == "passed" }.keys
        bodies = ItemRevision.facts(passed).transform_values(&:body)
        testlets = bodies.select { |_, body| body["kind"] == "testlet" }.keys
        bodies.merge!(ItemRevision.without_files.where(id: testlets).to_h { |revision| [ revision.id, revision.body ] }) if testlets.any?
        stored = ItemInstance.facts_of(passed)
        missing.each { |id| known[id] = bodies[id] && [ bodies[id], stored.fetch(id, []) ] }
      end
      known
    end

    # The plan of a blueprint revision, for `banco diagnosis simulate --subject`
    # (no student: nothing seen, nothing reused).
    def self.for_blueprint_revision(revision, seed_salt: "sim")
      new(revision, student: nil, seed_salt: seed_salt, run: nil).plan
    end

    # The plan of a bare banco.blueprint/1 document, for `banco diagnosis simulate
    # --blueprint FILE`: the graph is the pinned graph revision, and each pinned
    # item is its stored passed revision with its real instances. A pinned id with
    # no passed revision (or none stored) gets synthetic instances, and its id goes
    # in the second element: the dry run is then not faithful for it. Returns nil
    # when the graph revision does not exist (a flat dry run, as before).
    def self.for_document(blueprint, seed_salt: "sim")
      graph_rev = SkillGraphRevision.find_by(id: blueprint["graph_revision_id"])
      return nil unless graph_rev

      loader = new(nil, student: nil, seed_salt: seed_salt, run: nil)
      loader.instance_variable_set(:@document, blueprint)
      loader.instance_variable_set(:@graph_revision, graph_rev)
      loader.plan_with_synthetic
    end

    # The engine's instances of one stored item revision (for `banco items list`).
    def self.instances_of_revision(revision)
      new(nil, student: nil, seed_salt: "sim", run: nil).send(:revision_instances, revision.id, revision.body, ItemInstance.facts_of([ revision.id ]).fetch(revision.id, []))
    end

    def initialize(revision, student:, seed_salt:, run:, reuse: true)
      @reuse = reuse
      @revision = revision
      @student = student
      @seed_salt = seed_salt
      @run = run
    end

    def plan
      plan_with_synthetic.first
    end

    # [plan, ids of pinned items that were replaced by synthetic instances]
    def plan_with_synthetic
      blueprint = with_kind_overrides(@document || JSON.parse(@revision.body_json))
      graph = JSON.parse((@graph_revision || @revision.skill_graph_revision).body_json)
      graph = merge_foreign_skills(blueprint, graph)
      # A stored blueprint revision's instances are the same for its light and its reuse plan, and for every run pinned to it.
      built = @revision ? Reads.fetch(:instances, @revision.id) { instances(blueprint).freeze } : instances(blueprint)
      built, missing = add_synthetic(blueprint, built) if @document
      [ Plan.build(blueprint: blueprint, graph: graph, instances: built,
                   external: @reuse ? external_states : {}, seen: @reuse ? seen_fingerprints : [], seed_salt: @seed_salt),
        missing || [] ]
    end

    private

    def subject = @subject ||= @revision ? @revision.subject : Subject.find_by(key: @document.fetch("subject"))

    # Dry run of a document: pinned ids that did not load get synthetic instances.
    def add_synthetic(blueprint, built)
      have = built.map { |i| i.item.to_s }.uniq
      skill_of = {}
      blueprint["entries"].each { |e| e["items"].each { |i| skill_of[i.to_s] ||= e["skill"] } }
      Array(blueprint["descent"]).each { |d| Array(d["items"]).each { |i| skill_of[i.to_s] ||= d["skill"] } }
      missing = skill_of.keys - have
      extra = missing.flat_map { |id| Plan.instances_of(id, nil, [ skill_of[id] ], default_component: "number") }
      [ built + extra, missing ]
    end

    # The teacher's kind_override decisions (the latest per skill) go on top of the
    # blueprint's own kind_overrides.
    def with_kind_overrides(blueprint)
      latest = Course::Reads.decisions("kind_override").select { |d| d.subject_id == subject&.id }.each_with_object({}) do |d, map|
        payload = d.payload
        map[payload["skill"]] = { "skill" => payload["skill"], "kind" => payload["kind"], "reason_it" => payload["reason_it"] }
      end
      return blueprint if latest.empty?

      kept = Array(blueprint["kind_overrides"]).reject { |o| latest.key?(o["skill"]) }
      blueprint.merge("kind_overrides" => kept + latest.values)
    end

    # Skills of other subjects that the blueprint or the graph points at (guest
    # entries, cross-subject prerequisites) come from the latest graph of each.
    def merge_foreign_skills(blueprint, graph)
      mine = @revision ? @revision.subject.key : @document["subject"]
      wanted = (blueprint["entries"].map { |e| e["skill"] } + graph["skills"].flat_map { |s| s["prerequisites"] || [] })
               .map { |k| k.split(".").first }.uniq - [ mine ]
      extra = wanted.flat_map { |key| foreign_skills(key) }
      graph.merge("skills" => graph["skills"] + extra.reject { |s| graph["skills"].any? { |m| m["key"] == s["key"] } })
    end

    # The skills of the latest graph of another subject; parsed once while the graphs stand still.
    def foreign_skills(key)
      Reads.fetch(:foreign_skills, key) do
        subject = Course::Reads.subject(key)
        rev = subject && Course::State.latest_graph(subject)
        rev ? JSON.parse(rev.body_json)["skills"] : []
      end
    end

    # Only what the blueprint pins is served (D-034): the items of the starting
    # skills and the items of the descent pool. A skill the descent reaches with
    # no pinned item ends not_assessed(no_unseen_items); nothing reaches the
    # student that the teacher did not approve with the blueprint, and an item
    # whose latest validation did not pass is never served (M9a). Loaded in bulk:
    # one read of the revisions with their verdicts, one of the instances.
    def instances(blueprint)
      ids = (blueprint["entries"].flat_map { |e| e["items"] } + Array(blueprint["descent"]).flat_map { |d| Array(d["items"]) }).uniq
      pool = PlanLoader.pool(ids.map(&:to_i))
      found = ids.map(&:to_i).select { |id| pool[id] }
      found.flat_map { |id| revision_instances(id, *pool[id]) }
    end

    # The displays of the instances of a revision, read together the first time one is asked for: only the choice between two instances of an item
    # (Overlap) and a testlet with an ordering or a matching in it (their size) ask.
    class Displays
      def initialize(revision_id)
        @revision_id = revision_id
      end

      def [](id) = JSON.parse((@displays ||= ItemInstance.where(item_revision_id: @revision_id).pluck(:id, :display_json).to_h).fetch(id))
    end

    def revision_instances(revision_id, body, stored)
      displays = Displays.new(revision_id)
      sized = Array(body["sub_items"]).any? { |sub| %w[ordering matching].include?(sub["component"]) }
      kind = body["kind"] || "diagnosis_item"
      component = body["component"] || "number"
      # A testlet's one attempt is attributed to its first skill (D-047), so only that
      # skill is charged the serve (D-098); E-TESTLET-SKILLS keeps all sub items on it.
      skills = kind == "testlet" ? [ Array(body["sub_items"]).first&.dig("skill") ] : [ body["skill"] ]
      stored.map do |inst|
        flags = kind == "testlet" ? Rules::V1.testlet_flags(body, sized ? displays[inst.id] : nil) : nil
        low, choice = if flags
          [ flags.values.any? { |f| f[:low_guess] }, flags.values.all? { |f| f[:choice] } ]
        else
          [ Rules::V1.low_guess?(component, size: inst.size(component)), component == "choice" ]
        end
        Plan::Instance.new(flags: flags, id: inst.id, item: revision_id, skills: skills, component: component,
                           low_guess: low,
                           choice: choice, expected_seconds: body["expected_seconds"] || 60,
                           fingerprint: inst.fingerprint, kind: kind, texts: InstanceTexts::Lazy.new { displays[inst.id] })
      end
    end

    # Results of the student's runs in other subjects: {skill => {state, reason}}.
    # Voided runs are ignored; a later run overrides an earlier one.
    def external_states
      return {} unless @student

      PlanLoader.preload(@student)
      voided = EventLoader.voided_run_ids(@student.id)
      out = {}
      PlanLoader.runs_of(@student).each do |other|
        next if other.subject_id == @revision.subject_id || voided.include?(other.id)

        PlanLoader.light_skills(other).each do |row|
          next unless %w[demonstrated to_recover].include?(row[:state]) && row[:source] == "run"

          out[row[:skill]] = { "state" => row[:state], "reason" => row[:reason] }
        end
      end
      out
    end

    def seen_fingerprints
      return [] unless @student

      served = Reads.fetch(:served_fingerprints, @student.id) do
        rows = ItemServed.joins(diagnosis_event: :diagnosis_run).where(diagnosis_runs: { student_id: @student.id }).pluck("diagnosis_runs.id", :item_instance_id)
        instances = ItemInstance.facts(rows.map(&:last))
        rows.map { |run_id, instance_id| [ run_id, instances.fetch(instance_id).fingerprint ] }
      end
      served.filter_map { |run_id, fingerprint| fingerprint unless run_id == @run&.id }
    end
  end
end
