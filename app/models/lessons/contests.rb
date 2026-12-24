# frozen_string_literal: true

module Lessons
  # The reader of the lesson ledger's `check_contested` events (D-396, D-400): «Per me va bene così» on a check of a lesson/2, which writes no comment.
  # The teacher's pages, the dashboard's count and its digest read them here, so that no model outside the lessons names the ledger (D-254).
  # Read-only.
  #
  #   Lessons::Contests.rows(student: student, since: Time.utc(2026, 11, 1), subject: "english")   # the rows Teacher::LessonContests lists
  #   Lessons::Contests.questions(student, [ 12, 15 ])   # => {id => Question}: what was asked and the right answer (D-433)
  module Contests
    KIND = "check_contested"
    PLACE_KEYS = %w[step ex part].freeze

    # The check behind a contest, for the teacher: its component, tasks (the exercise's text, the prompt, the sentence), choices, the key and the accepted answers in words,
    # the explanation, and the message of the typical error his answer matches. Each text in both languages when the lesson has two.
    Question = Data.define(:component, :tasks, :choices, :key, :accepted, :explain, :message)

    module_function

    # The student's contests, oldest first: since: a Time, the first moment a contest may have; subject: a subject key; nil for none.
    def rows(student:, since: nil, subject: nil)
      scope = LessonEvent.where(student_id: student.id, kind: KIND).order(:id)
      scope = scope.where("lesson_events.at >= ?", since) if since
      events = scope.to_a
      topics = TopicRevision.joins(lesson: :subject).where(id: events.map(&:topic_revision_id).uniq).pluck(:id, "lessons.key", "subjects.key").to_h { |id, *keys| [ id, keys ] }
      found = events.map { |event| row(event, *topics.fetch(event.topic_revision_id)) }
      subject ? found.select { |r| r[:subject] == subject } : found
    end

    # {id of a contest => Question} for these contests of the student; a contest whose check is not in its revision has none.
    def questions(student, ids)
      events = LessonEvent.where(student_id: student.id, kind: KIND, id: ids).to_a
      answers = LessonEvent.where(student_id: student.id, id: events.filter_map { |e| e.payload["of"] }).index_by(&:id)
      revisions = LessonRevision.where(id: events.map(&:lesson_revision_id).uniq).to_h { |r| [ r.id, [ r.body, CheckAnswer.new(r, student_key: student.key) ] ] }
      events.filter_map do |event|
        body, reader = revisions.fetch(event.lesson_revision_id)
        located = reader.located({ card: event.card, block: event.block, **event.payload.slice(*PLACE_KEYS).symbolize_keys }) or next
        [ event.id, question(body, event, located, answers[event.payload["of"]]) ]
      end.to_h
    end

    # One watermark row for Teacher::DashboardDigest: the largest id of a contest.
    def sql_watermark = "SELECT 'lesson_contests', MAX(id) FROM lesson_events WHERE kind = '#{KIND}'"

    def row(event, topic, subject)
      payload = event.payload
      { kind: "lesson_check", ref: "lesson_check-#{event.id}", id: event.id, at: event.at.utc.iso8601, subject: subject, topic: topic, lesson_revision_id: event.lesson_revision_id,
        card: event.card, block: event.block, place: payload.slice(*PLACE_KEYS), answer: payload["words"], comment_ids: Array(payload["comment_id"]) }
    end

    def question(body, event, located, answer)
      check = located.check
      block = body["cards"].find { |c| c["n"] == event.card }["blocks"].find { |b| b["n"] == event.block }
      exercise = block["exercises"].to_a.find { |e| e["n"] == event.payload["ex"] }
      both = ->(holder, base) { holder && Items::Text.both_of(holder, base).presence }
      box = [ both.(check, "input_before"), both.(check, "input_after") ]
      tasks = [ both.(located.example, "problem"), both.(exercise, "text"), both.(check, "prompt") || both.(block, "prompt"), both.(check, "sentence"),
                (both.(check, "text") if check["component"] == "span_select"), (box.compact.any? ? box.join(" ___ ").strip : nil) ].compact.uniq
      Question.new(component: check["component"], tasks: tasks, choices: %w[options left right items tiles].flat_map { |list| check[list].to_a.filter_map { |entry| both.(entry, "text") } },
                   key: CheckWords.call(check, check["answer"]), accepted: check["accept"].to_a.filter_map { |given| CheckWords.call(check, given) },
                   explain: both.(check, "explain"), message: message(body, located, answer))
    end

    # What the declared error of his answer says; nil when his answer is none of the declared ones.
    def message(body, located, answer)
      return nil unless answer

      check = located.check
      graded = Checks.grade(check, answer.payload["response"], Checks.id_map(check, located.seed), subject: body["subject"])
      entry = graded.wrong? && graded.error_index && check["errors"][graded.error_index]
      entry ? Items::Text.both_of(entry, "message") : nil
    end
  end
end
