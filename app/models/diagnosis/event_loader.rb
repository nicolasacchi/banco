module Diagnosis
  # Turns the rows of one run into the list of events the pure fold reads: the
  # run's own events, each attempt with its gradings, and the teacher decisions
  # that touch the run. Read-only. Order: time, then source (events, attempts,
  # gradings, decisions), then row id.
  #
  # Payloads of decisions (see docs/rules/diagnosis-1.md, section 13):
  #   resolve_attempt {attempt_id, verdict, error_code?}, confirm_grade {attempt_id,
  #   passed}, extend_diagnosis_run {run_id}, close_diagnosis_run {run_id},
  #   void_revision_attempts {item_revision_id}.
  class EventLoader
    RANK = { event: 0, attempt: 1, grading: 2, decision: 3 }.freeze

    # Read once while the ledger stands still (Reads); the list is shared, never changed by a caller.
    def self.for_run(run) = Reads.fetch(:events, run.id) { new(run).events.freeze }

    # Reads the rows of several runs of a student together and keeps their lists for `for_run` (D-428).
    def self.preload(runs)
      rows = Rows.new(runs)
      runs.each do |run|
        Reads.fetch(:events, run.id) { new(run, rows).events.freeze }
        Reads.fetch(:last_event_at, run.id) { rows.events(run).map(&:at).max }
      end
    end

    # When the last event of the run was, or nil.
    def self.last_event_at(run) = Reads.fetch(:last_event_at, run.id) { run.events.maximum(:at) }

    def self.voided?(run) = voided_run_ids(run.student_id).include?(run.id)

    # The ids of the student's runs the teacher voided.
    def self.voided_run_ids(student_id)
      Reads.fetch(:voided_runs, student_id) do
        Course::Reads.decisions("void_diagnosis_run").select { |d| d.student_id == student_id }.filter_map { |d| d.payload["run_id"] }.to_set
      end
    end

    # The rows of some runs, one read per table: the runs' events, what each served, the attempts with their gradings.
    class Rows
      def initialize(runs)
        @run_ids = runs.map(&:id)
      end

      def events(run) = by_run.fetch(run.id, [])

      def served(event_id) = (@served ||= ItemServed.where(diagnosis_event_id: event_ids).index_by(&:diagnosis_event_id)).fetch(event_id)

      # The short fields of the exercise an attempt answered (ItemRevision::Facts): the events hold no text of it.
      def exercise(attempt) = exercises.fetch(@instances.fetch(attempt.item_instance_id).item_revision_id)

      # The attempts of a run, one per served event at most.
      def attempts(run) = events(run).filter_map { |event| by_event[event.id] }

      private

      def by_run = @by_run ||= DiagnosisEvent.where(diagnosis_run_id: @run_ids).order(:seq).group_by(&:diagnosis_run_id)

      def exercises
        @exercises ||= begin
          @instances = ItemInstance.facts(by_event.values.map(&:item_instance_id))
          ItemRevision.facts(@instances.values.map(&:item_revision_id))
        end
      end

      def event_ids = @event_ids ||= by_run.values.flatten.map(&:id)

      def by_event
        @by_event ||= Attempt.where(served_event_id: event_ids, context: %w[diagnosis teacher_preview]).includes(:gradings).index_by(&:served_event_id)
      end
    end

    def initialize(run, rows = Rows.new([ run ]))
      @run = run
      @rows = rows
    end

    def events
      rows = run_events + attempt_events + decision_events
      rows.sort_by { |at, rank, id, _| [ at, rank, id ] }.map(&:last)
    end

    private

    def run_events
      @rows.events(@run).map do |row|
        payload = row.payload_json ? JSON.parse(row.payload_json) : {}
        ev = payload.symbolize_keys.merge(kind: row.kind, at: row.at, seq: row.seq)
        if row.kind == "item_served"
          detail = @rows.served(row.id)
          ev[:instance] = detail.item_instance_id
          ev[:skill] = detail.skill_key
        end
        [ row.at, RANK[:event], row.id, ev ]
      end
    end

    def seq_by_event_id = @seq_by_event_id ||= @rows.events(@run).to_h { |row| [ row.id, row.seq ] }

    def voided_revisions
      @voided_revisions ||= Course::Reads.decisions("void_revision_attempts").select { |d| d.student_id == @run.student_id }.filter_map { |d| d.payload["item_revision_id"] }
    end

    def attempts = @attempts ||= @rows.attempts(@run).reject { |a| voided_revisions.include?(@rows.exercise(a).id) }

    def attempt_events
      attempts.flat_map do |attempt|
        serve = seq_by_event_id.fetch(attempt.served_event_id)
        body = @rows.exercise(attempt).body
        skill = body["skill"]
        gradings = attempt.gradings.to_a
        first = gradings.first
        answered = first ? grading_fields(first, body, skill) : { verdict: "ungraded", retry_state: retry_state(attempt) }
        out = [ [ attempt.answered_at, RANK[:attempt], attempt.id, { kind: "answered", at: attempt.answered_at, serve: serve }.merge(answered) ] ]
        gradings.drop(1).each do |g|
          out << [ g.created_at, RANK[:grading], g.id, { kind: "grading", at: g.created_at, serve: serve }.merge(grading_fields(g, body, skill)) ]
        end
        out
      end
    end

    # The grader's verdict plus what the item says about forms and spelling.
    def grading_fields(grading, body, skill)
      codes = grading.error_codes_json ? JSON.parse(grading.error_codes_json) : []
      code = codes.first
      fields = { verdict: grading.verdict, error_code: code }
      # The credit rule of Grading::Evidence#orthography_slip?: the item says accent_policy
      # flag (a missing policy is strict) and every code is an accent or apostrophe code.
      if grading.verdict == "typical_error" && body["accent_policy"] == "flag" && codes.any? && (codes - Rules::V1::ORTHOGRAPHY_ALLOWLIST).empty?
        fields[:orthography_slip] = true
        # The slip is an observation on the orthography skill the code belongs to (D-096).
        fields[:orthography_skill] = codes.filter_map { |c| Rules::V1::ORTHOGRAPHY_SKILLS[c] }.first
      end
      # A result that touched floating point is uncertain whatever it says (D-029).
      fields[:method] = "float" if grading.method == "float"
      if grading.verdict == "wrong_form"
        form_skill = body["form_skill"]
        fields[:form] = if form_skill && form_skill != skill then "declared"
        elsif body["form"].present? then "skill" # the form is the skill itself
        end
        fields[:form_skill] = form_skill if form_skill
        # A form that is the item's own skill carries its first violation as the code, so a
        # graph error with that code (implicates []) keeps the descent in the node; an
        # undeclared code still counts as unclassified (D-076).
        if fields[:form] == "skill" && code.nil?
          violations = grading.form_violations_json ? JSON.parse(grading.form_violations_json) : []
          fields[:error_code] = violations.first
        end
      end
      fields.compact
    end

    def retry_state(attempt) = exhausted_attempt_ids.include?(attempt.id) ? "exhausted" : "running"

    def exhausted_attempt_ids
      Reads.fetch(:exhausted_attempts) { AppEvent.where(kind: "grade_retries_exhausted").pluck(:payload_json).filter_map { |json| JSON.parse(json || "{}")["attempt_id"] }.to_set }
    end

    def decision_events
      attempt_serve = attempts.to_h { |a| [ a.id, seq_by_event_id.fetch(a.served_event_id) ] }
      rows = %w[resolve_attempt confirm_grade extend_diagnosis_run close_diagnosis_run].flat_map { |kind| Course::Reads.decisions(kind).map { |d| [ kind, d ] } }
      rows.filter_map do |kind, d|
        next unless d.student_id == @run.student_id && d.subject_id == @run.subject_id

        payload = d.payload
        next if kind == "resolve_attempt" && Practice::Resolutions.practice?(payload) # a practice try (D-352), not an answer of a run
        ev = { kind: kind, at: d.created_at }
        case kind
        when "resolve_attempt", "confirm_grade"
          serve = attempt_serve[payload["attempt_id"]]
          next unless serve

          ev[:serve] = serve
          ev.merge!(verdict: payload["verdict"], error_code: payload["error_code"]) if kind == "resolve_attempt"
          ev[:passed] = payload["passed"] if kind == "confirm_grade"
        else
          next unless payload["run_id"] == @run.id
        end
        [ d.created_at, RANK[:decision], d.id, ev.compact ]
      end
    end
  end
end
