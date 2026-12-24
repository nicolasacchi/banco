# frozen_string_literal: true

module Lessons
  # «Per me va bene così» on a check of a lesson/2 (D-396, as D-389 has it in practice): the student sends the answer he gave last to an inline check, a
  # faded example's blank or an exercise of «Prova tu», which the grader called wrong, to the teacher. One short transaction writes the lesson event
  # `check_contested` that says which answer it was and holds his answer in the texts he read (`words`, D-387's wording). It writes no comment (D-400): the
  # teacher reads the contest in «Contestazioni» (Teacher::GradingReview#lesson_contests). A second press of the same answer writes nothing and answers the same. The grading, the check_answered rows and every skill are not touched: the check is practice for his
  # head, and a contest is the one thing that reaches the teacher. The check then shows what a finished one shows (the explanation, the rest of a faded
  # example). The teacher's preview has no route, so it never gets here.
  #
  #   Lessons::CheckContest.new(revision, student:, topic_revision:).call(locator)   # locator as Lessons::CheckAnswer's
  #   # => Lessons::CheckAnswer::Reply: 200 {status: "contested", explain_it?, model_it?, steps?...} | 409 {status: "not_contestable"} | 404 {status: "not_found"}
  class CheckContest
    Reply = CheckAnswer::Reply
    WORDS_MAX = 2000
    CUT = "…".freeze

    # All of his answer that the event can hold (WORDS_MAX). If it is longer it is cut at the last «; » (a whole pair of a matching, a whole item) and ends
    # with «…»; an answer with no «; » is cut at the limit.
    def self.fit(words)
      return words if words.length <= WORDS_MAX

      head = words.first(WORDS_MAX - CUT.length)
      cut = head.rindex("; ")
      "#{cut ? head.first(cut) : head}#{CUT}"
    end

    def initialize(revision, student:, topic_revision:)
      @revision = revision
      @student = student
      @topic_revision = topic_revision
      @answer = CheckAnswer.new(revision, student_key: student.key, student: student, topic_revision: topic_revision)
    end

    def call(locator)
      located = @answer.located(locator) or return Reply.new(404, { status: "not_found" })
      last = @answer.answers(locator).last
      # before the first try there is nothing to send, and a right answer needs no teacher
      return Reply.new(409, { status: "not_contestable" }) unless last && last.payload["verdict"] == "wrong"

      tries = 0
      begin
        tries += 1
        contest(locator, located, last)
      rescue ActiveRecord::RecordNotUnique
        # the same press arrived twice at once: the other one won, look again (it answers the same)
        tries < 2 ? retry : raise
      end
      Reply.new(200, { status: "contested" }.merge(@answer.revealed(locator)))
    end

    private

    def contest(locator, located, last)
      return if LessonEvent.exists?(student: @student, client_event_id: "contest-#{last.id}")

      now = Time.current
      key = locator.slice(:step, :ex, :part).compact.transform_keys(&:to_s)
      words = answer_words(located, last.payload["response"])
      LessonEvent.create!(student: @student, topic_revision: @topic_revision, lesson_revision: @revision, kind: "check_contested", card: locator[:card], block: locator[:block],
                          payload_json: JSON.generate({ of: last.id, try: last.payload["try"], words: words }.compact.merge(key)),
                          client_event_id: "contest-#{last.id}", at: now, created_at: now)
    end

    def answer_words(located, response)
      check = located.check
      words = CheckWords.call(check, stored(Checks.structured(check, response), Checks.id_map(check, located.seed), check["component"])).to_s.gsub(/[[:space:]]+/, " ").strip
      words.empty? ? nil : self.class.fit(words)
    end

    # The response with the shown ids of his shuffle turned back into the check's own.
    def stored(response, id_map, component)
      own = ->(id) { id_map.fetch(id.to_s, id) }
      case response
      when Array then response.map(&own)
      when Hash then component == "matching" ? response.to_h { |l, r| [ own.call(l), own.call(r) ] } : response
      else component == "choice" ? own.call(response) : response
      end
    end
  end
end
