module Practice
  # Reads the practice rows of one student in one subject into what the pure engine takes (A8, C1).
  # Read-only. The tries of voided item revisions (void_revision_attempts decisions, which name the
  # official student) are dropped from the tries; their serves stay (the fingerprints stay seen).
  #
  #   input = Practice::Loader.for(student, subject: subject)
  #   Practice::Fold.call(seeds: input.seeds, tries: input.tries, serves: input.serves)
  class Loader
    V6 = Rules::V6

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
      @serves ||= serves_scope.includes(:events, :topic_revision, item_instance: { item_revision: :item }, attempts: :gradings).order(:id).to_a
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
        instance = serve.item_instance
        spec = Grading::Spec.from_instance(instance)
        low = Instances.low_guess?(instance)
        previous = serve.created_at
        serve.attempts.sort_by(&:try_number).filter_map do |attempt|
          started = previous
          previous = attempt.answered_at
          grade = Instances.grade(attempt, spec, contested_ids: contested_ids(serve), resolution: resolutions(serve)[attempt.id]) or next

          Try.new(skill: serve.skill_key, at: attempt.answered_at, day: attempt.answered_at.in_time_zone(V6::ZONE).to_date, serve_id: serve.id,
                  fingerprint: instance.fingerprint, item_id: instance.item_revision.item_id, item_revision_id: instance.item_revision_id,
                  low_guess: low, try_number: attempt.try_number, aided: attempt.aided || serve.reason == "reseen", reseen: serve.reason == "reseen",
                  evidence: Outcome.evidence(grade.outcome), outcome: grade.outcome, error_codes: grade.codes, contested: grade.contested,
                  seconds: (attempt.answered_at - started).to_i.clamp(0, V6::TIME_CAP_SECONDS))
        end.then { |list| ServeState.counted(list) } # a try after the one that closed the serve (a resolved earlier try) no longer counts (D-352)
      end
    end

    def status_for(serve)
      ServeState.call(serve: serve, tries: serve_tries(serve).map { |t| ServeTry.new(t.try_number, t.outcome, t.contested) },
                      events: serve.events.sort_by(&:id).map { |e| serve_event(e) }, hints_total: Instances.hints(serve.item_instance).size, now: @now,
                      superseded: superseded?(serve), replaced: replaced?(serve))
    end

    # D-377: the serve came from a topic revision that is no longer the one the student is shown for that lesson, or its item revision is not
    # pinned by the revision he is shown. A lesson he is not shown at all (a withdrawn release) leaves the serve as it is.
    def replaced?(serve)
      return false unless @shown

      current = @shown[serve.topic_revision.lesson_id] or return false
      current.id != serve.topic_revision_id || !pinned?(current, serve)
    end

    def pinned?(revision, serve)
      @pins ||= {}
      @pins[revision.id] ||= revision.body["practice"].flat_map { |p| p["items"].map { |pin| [ p["skill"], pin["revision"] ] } }.to_set
      @pins[revision.id].include?([ serve.skill_key, serve.item_instance.item_revision_id ])
    end

    # A newer serve of the same student on the same item (any revision) exists. The loader of a student reads
    # the newest serve of every item at once; one serve alone asks the database.
    def superseded?(serve)
      item_id = serve.item_instance.item_revision.item_id
      newest = @student ? latest_by_item[item_id] : newest_serve_id(serve.student_id, [ item_id ])[item_id]
      newest.to_i > serve.id
    end

    def latest_by_item
      @latest_by_item ||= newest_serve_id(@student.id, serves.map { |s| s.item_instance.item_revision.item_id }.uniq)
    end

    def newest_serve_id(student_id, item_ids)
      PracticeServe.where(student_id: student_id).joins(item_instance: :item_revision)
                   .where(item_revisions: { item_id: item_ids }).group("item_revisions.item_id").maximum(:id)
    end

    def serve_row(serve)
      instance = serve.item_instance
      events = serve.events.sort_by(&:id).map { |e| serve_event(e) }
      status = status_for(serve)
      ServeRow.new(id: serve.id, student_id: serve.student_id, skill: serve.skill_key, topic_revision_id: serve.topic_revision_id,
                   item_instance_id: instance.id, item_revision_id: instance.item_revision_id, item_id: instance.item_revision.item_id,
                   fingerprint: instance.fingerprint, reason: serve.reason, parent_serve_id: serve.parent_serve_id, error_code: serve.error_code,
                   at: serve.created_at, hints_shown: status.hints_shown, solution_requested: events.any? { |e| e.reason == "requested" }, status: status)
    end

    def serve_event(event)
      payload = JSON.parse(event.payload_json || "{}")
      ServeEvent.new(kind: event.kind, n: payload["n"], reason: payload["reason"], auto: payload["auto"] == true, at: event.at)
    end
  end
end
