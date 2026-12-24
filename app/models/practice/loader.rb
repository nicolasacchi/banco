module Practice
  # Reads the practice rows of one student in one subject into what the pure engine takes (A8, C1).
  # Read-only. The tries of voided item revisions (void_revision_attempts decisions, which name the
  # official student) are dropped from the tries; their serves stay (the fingerprints stay seen).
  #
  #   input = Practice::Loader.for(student, subject: subject)
  #   Practice::Fold.call(seeds: input.seeds, tries: input.tries, serves: input.serves)
  class Loader
    V7 = Rules::V7

    Input = Data.define(:seeds, :tries, :serves, :voided_item_revision_ids)

    # skill: only the serves of that skill; seeds: false skips the diagnosis seeds (the serving path does
    # not need them and they are the costly part). shown: {lesson id => the TopicRevision the student is shown} (Course::StudentView#shown_revisions,
    # D-377); an open serve made on another revision of a shown lesson is `replaced`. nil: nothing is known of what he is shown and no serve is.
    def self.for(student, subject:, now: Time.current, skill: nil, seeds: true, shown: nil) = new(student, subject, now, skill, seeds, shown).input

    # {subject id => Input} for several subjects, as `for` gives each of them: the rows are read once for all (D-428).
    def self.for_subjects(student, subjects:, now: Time.current, shown: nil)
      return {} if subjects.empty?

      loader = new(student, nil, now, nil, true, shown)
      Diagnosis::PlanLoader.preload(student)
      subjects.to_h { |subject| [ subject.id, loader.input(subject) ] }
    end

    # The ServeState::Status of one serve now, from its rows (a serve is replaced when the topic revision it came from is no longer the one
    # the student is shown, abandoned when older than OPEN_SERVE_HOURS or superseded by a newer serve of the same student on the same item).
    def self.status_of(serve, now: Time.current, shown: nil) = new(nil, nil, now, nil, true, shown).send(:status_for, serve)

    def initialize(student, subject, now, skill = nil, seeds = true, shown = nil)
      @student = student
      @subject = subject
      @now = now
      @skill = skill
      @seeds = seeds
      @shown = shown
    end

    # subject: the one of the loader, or one of the subjects of `for_subjects` (the loader then holds the serves of them all).
    def input(subject = @subject)
      voided = voided_revisions
      tries = []
      rows = serves_of(subject).map do |serve|
        serve_tries = serve_tries(serve)
        tries.concat(serve_tries.reject { |t| voided.include?(t.item_revision_id) })
        serve_row(serve)
      end
      Input.new(seeds: @seeds ? Seeder.call(@student, subject) : {}, tries: tries, serves: rows, voided_item_revision_ids: voided)
    end

    private

    # The serves of one subject, by the prefix of the skill key; those of the loader's own subject or skill were read as such.
    def serves_of(subject)
      return serves if @subject

      @serves_by_prefix ||= serves.group_by { |serve| serve.skill_key.split(".").first }
      @serves_by_prefix.fetch(subject.key, [])
    end

    def serves
      @serves ||= serves_scope.includes(:events, attempts: :gradings).order(:id).to_a
    end

    # What the loader asks of the exercise a serve showed. spec: enough for the outcomes of its tries; hints: how many the student can ask for.
    Exercise = Data.define(:item_id, :item_revision_id, :fingerprint, :low_guess, :spec, :hints)

    # The exercises of all the serves are read once and from two indexes (ItemInstance::Facts, ItemRevision::Facts, D-430); the texts only of those a try
    # is compared with (Instances.compared?) or whose hints are the item's own. A lone serve (status_of) comes with its rows.
    def exercise(serve)
      return whole_exercise(serve.item_instance) unless @student

      @exercises ||= begin
        instances = ItemInstance.facts(serves.map(&:item_instance_id))
        revisions = ItemRevision.facts(instances.values.map(&:item_revision_id))
        texts = ItemInstance.whole(serves.select { |s| text?(s, instances.fetch(s.item_instance_id), revisions) }.map(&:item_instance_id).uniq)
        instances.to_h { |id, instance| [ id, texts.key?(id) ? whole_exercise(texts[id]) : light_exercise(instance, revisions.fetch(instance.item_revision_id)) ] }
      end
      @exercises.fetch(serve.item_instance_id)
    end

    def text?(serve, instance, revisions)
      serve.attempts.any? { |a| Instances.compared?(a, revisions.fetch(instance.item_revision_id).body["component"]) } ||
        (instance.own_hints.zero? && serve.events.any? { |e| e.kind == "hint_shown" })
    end

    def whole_exercise(instance)
      Exercise.new(instance.item_revision.item_id, instance.item_revision_id, instance.fingerprint, Instances.low_guess?(instance), Grading::Spec.from_instance(instance), Instances.hints(instance).size)
    end

    # hints: the instance's own; 0 when it has none, and then no hint of this serve was ever shown (text?), so the count changes nothing.
    def light_exercise(instance, revision)
      component = revision.body["component"].to_s
      Exercise.new(revision.item_id, revision.id, instance.fingerprint, Diagnosis::Rules::V1.low_guess?(component, size: instance.size(component)), Grading::Spec.of_facts(revision.body), instance.own_hints)
    end

    def serves_scope
      scope = PracticeServe.where(student: @student)
      return scope if @subject.nil?

      # ESCAPE: SQLite's LIKE has no default escape character, so without it "law\_economics.%" matched nothing and a subject
      # with an underscore in its key (law_economics, computer_science) never folded its skills.
      @skill ? scope.where(skill_key: @skill) : scope.where("skill_key LIKE ? ESCAPE '\\'", "#{PracticeServe.sanitize_sql_like(@subject.key)}.%")
    end

    # The attempts that the student sent to the teacher (PracticeContest, practice/3): for a student's loader those of all
    # its serves, read once; a lone serve (status_of) asks for its own.
    def contested_ids(serve)
      return Set.new unless defined?(PracticeContest)
      return PracticeContest.where(practice_serve_id: serve.id).pluck(:practice_attempt_id).to_set unless @student

      @contested_ids ||= PracticeContest.where(practice_serve_id: serves.map(&:id)).pluck(:practice_attempt_id).to_set
    end

    # The teacher's resolutions of the student's practice tries (D-352, Practice::Resolutions): {attempt id => Resolution}, read once per student.
    def resolutions(serve)
      @resolutions ||= {}
      @resolutions[serve.student_id] ||= Resolutions.for_student(serve.student_id)
    end

    def voided_revisions
      @voided_revisions ||= Course::Reads.decisions("void_revision_attempts").select { |d| d.student_id == @student.id }
                                         .filter_map { |d| d.payload["item_revision_id"] }.to_set
    end

    # The tries of a serve in order, built from attempts whose latest grading is a practice try.
    def serve_tries(serve)
      @tries_by_serve ||= {}
      @tries_by_serve[serve.id] ||= begin
        exercise = exercise(serve)
        previous = serve.created_at
        serve.attempts.sort_by(&:try_number).filter_map do |attempt|
          started = previous
          previous = attempt.answered_at
          grade = Instances.grade(attempt, exercise.spec, contested_ids: contested_ids(serve), resolution: resolutions(serve)[attempt.id], details: false) or next

          Try.new(skill: serve.skill_key, at: attempt.answered_at, day: attempt.answered_at.in_time_zone(V7::ZONE).to_date, serve_id: serve.id,
                  fingerprint: exercise.fingerprint, item_id: exercise.item_id, item_revision_id: exercise.item_revision_id,
                  low_guess: exercise.low_guess, try_number: attempt.try_number, aided: attempt.aided || serve.reason == "reseen", reseen: serve.reason == "reseen",
                  evidence: Outcome.evidence(grade.outcome), outcome: grade.outcome, error_codes: grade.codes, contested: grade.contested, sent: contested_ids(serve).include?(attempt.id),
                  seconds: (attempt.answered_at - started).to_i.clamp(0, V7::TIME_CAP_SECONDS))
        end.then { |list| ServeState.counted(list) } # a try after the one that closed the serve (a resolved earlier try) no longer counts (D-352)
      end
    end

    # Whether a newer serve or a newer version of the topic took its place is asked only of a serve that is not closed: a closed one stays closed.
    def status_for(serve)
      facts = { serve: serve, tries: serve_tries(serve).map { |t| ServeTry.new(t.try_number, t.outcome, t.contested, t.sent) },
                events: serve.events.sort_by(&:id).map { |e| serve_event(e) }, hints_total: exercise(serve).hints, now: @now }
      status = ServeState.call(**facts)
      status.state == :closed ? status : ServeState.call(**facts, superseded: superseded?(serve), replaced: replaced?(serve))
    end

    # D-377: the serve came from a topic revision that is no longer the one the student is shown for that lesson, or its item revision is not
    # pinned by the revision he is shown. A lesson he is not shown at all (a withdrawn release) leaves the serve as it is.
    def replaced?(serve)
      return false unless @shown

      current = @shown[lesson_id_of(serve)] or return false
      current.id != serve.topic_revision_id || !pinned?(current, serve)
    end

    # The topic revisions the serves of the loader came from.
    def served_revisions = @served_revisions ||= serves.to_set(&:topic_revision_id)

    # The lesson of the topic revision of a serve. For a student's serves: the revisions of the lessons he is shown, from the index of their numbers.
    def lesson_id_of(serve)
      return serve.topic_revision.lesson_id unless @student

      @lesson_ids ||= TopicRevision.where(lesson_id: @shown.keys).pluck(:id, :lesson_id).to_h
      @lesson_ids[serve.topic_revision_id]
    end

    def pinned?(revision, serve)
      TopicRevision.read_bodies(@shown.values.select { |shown| served_revisions.include?(shown.id) }) if @student
      @pins ||= {}
      @pins[revision.id] ||= revision.body["practice"].flat_map { |p| p["items"].map { |pin| [ p["skill"], pin["revision"] ] } }.to_set
      @pins[revision.id].include?([ serve.skill_key, exercise(serve).item_revision_id ])
    end

    # A newer serve of the same student on the same item (any revision) exists.
    def superseded?(serve)
      @latest_by_item ||= newest_serve_ids(serve.student_id)
      @latest_by_item[exercise(serve).item_id].to_i > serve.id
    end

    # {item id => the newest serve of the student on it}, whatever the subject.
    def newest_serve_ids(student_id)
      shown = PracticeServe.where(student_id: student_id).order(:id).pluck(:id, :item_instance_id)
      instances = ItemInstance.facts(shown.map(&:last))
      items = ItemRevision.item_ids(instances.values.map(&:item_revision_id))
      shown.to_h { |id, instance_id| [ items.fetch(instances.fetch(instance_id).item_revision_id), id ] }
    end

    def serve_row(serve)
      exercise = exercise(serve)
      events = serve.events.sort_by(&:id).map { |e| serve_event(e) }
      status = status_for(serve)
      ServeRow.new(id: serve.id, student_id: serve.student_id, skill: serve.skill_key, topic_revision_id: serve.topic_revision_id,
                   item_instance_id: serve.item_instance_id, item_revision_id: exercise.item_revision_id, item_id: exercise.item_id,
                   fingerprint: exercise.fingerprint, reason: serve.reason, parent_serve_id: serve.parent_serve_id, error_code: serve.error_code,
                   at: serve.created_at, hints_shown: status.hints_shown, solution_requested: events.any? { |e| e.reason == "requested" }, status: status)
    end

    def serve_event(event)
      payload = JSON.parse(event.payload_json || "{}")
      ServeEvent.new(kind: event.kind, n: payload["n"], reason: payload["reason"], auto: payload["auto"] == true, at: event.at)
    end
  end
end
