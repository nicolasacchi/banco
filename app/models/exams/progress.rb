module Exams
  # Where a student is with a paper (D-436): to do, started, finished. Two app events, `exam_started` and `exam_finished` ({exam:, exam_revision_id:}); a
  # finished paper stays finished whatever is approved later, and `revision` is the sheet he started with, so a new approval never changes the sheet
  # under him. It counts nowhere else.
  #
  # The teacher's preview writes no event: its state lives in the browser session, which the page hands over.
  #
  #   progress = Exams::Progress.new(acting_student, session: session)   # the session is read for the preview student only
  #   progress.state(exam)      # => :todo | :started | :finished
  #   progress.unfinished       # => [[key, started at, exam revision id]], the last one first
  #   progress.start!(entry)    # both idempotent; finish! of a paper he did not start does nothing and answers false
  #   progress.finish!(entry)
  class Progress
    STARTED = "exam_started".freeze
    FINISHED = "exam_finished".freeze
    SESSION_KEY = "exams".freeze

    def initialize(student, session: nil)
      raise ArgumentError, "the preview keeps the state of the papers in the session: pass session:" if student.kind == "preview" && session.nil?

      @student = student
      @session = session if student.kind == "preview"
    end

    def state(exam)
      if finished_at(exam) then :finished
      elsif started_at(exam) then :started
      else :todo
      end
    end

    def started_at(exam) = marks.dig(exam.key, STARTED)&.first
    def finished_at(exam) = marks.dig(exam.key, FINISHED)&.first

    # The revision he started with (its id, the ExamRevision), nil for a paper to do.
    def revision_id(exam) = marks.dig(exam.key, STARTED)&.last
    def revision(exam) = (id = revision_id(exam)) && ExamRevision.find_by(id: id)

    # [[key, started at, exam revision id]] of the papers he started and did not finish, the last one first.
    def unfinished = marks.filter_map { |key, kinds| [ key, *kinds[STARTED] ] if kinds[STARTED] && !kinds[FINISHED] }.sort_by { |_, at, _| at }.reverse

    def start!(entry)
      record(STARTED, entry.exam, entry.revision.id)
      true
    end

    def finish!(entry)
      return false unless started_at(entry.exam)

      record(FINISHED, entry.exam, revision_id(entry.exam))
      true
    end

    private

    # {exam key => {kind => [Time, exam revision id]}}, the first row of each kind.
    def marks = @marks ||= @session ? session_marks : event_marks

    def event_marks
      AppEvent.where(student: @student, kind: [ STARTED, FINISHED ]).order(:id).pluck(:kind, :payload_json, :created_at).each_with_object({}) do |(kind, json, at), all|
        payload = JSON.parse(json)
        (all[payload["exam"]] ||= {})[kind] ||= [ at, payload["exam_revision_id"] ]
      end
    end

    # The session is a cookie: three numbers for each paper (started, finished, revision).
    def session_marks
      (@session[SESSION_KEY] || {}).transform_values do |started, finished, revision_id|
        { STARTED => [ Time.zone.at(started), revision_id ], FINISHED => (finished && [ Time.zone.at(finished), revision_id ]) }.compact
      end
    end

    def record(kind, exam, revision_id)
      return if marks.dig(exam.key, kind)

      @session ? to_session(kind, exam, revision_id) : to_ledger(kind, exam, revision_id)
    end

    def to_session(kind, exam, revision_id)
      now = Time.current.to_i
      started, = @session.dig(SESSION_KEY, exam.key)
      @session[SESSION_KEY] = (@session[SESSION_KEY] || {}).merge(exam.key => kind == STARTED ? [ now, nil, revision_id ] : [ started, now, revision_id ])
      @marks = nil
    end

    # Read again inside the write transaction, past the request's query cache: two taps make one row.
    def to_ledger(kind, exam, revision_id)
      AppEvent.transaction do
        @marks = AppEvent.uncached { event_marks }
        next if marks.dig(exam.key, kind)

        AppEvent.create!(kind: kind, student: @student, payload_json: { exam: exam.key, exam_revision_id: revision_id }.to_json)
        @marks = nil
      end
    end
  end
end
