module Teacher
  # What the student sent to the teacher with «Per me va bene così» (D-339, D-396), for the place where she decides (D-433): the tries of the practice and the
  # checks of the lessons, the open ones with all she needs (the question as he saw it, his answer, the right one, why the grader said no, his comments), then
  # the settled ones. An open contest stays open until she settles it, however old it is and whatever happened to the exercise since: a try on a revision that
  # a newer one replaced is still his question. Read-only and derived; nothing is recorded by reading.
  #
  #   practice      settled by the latest `resolve_attempt` on the try (Practice::Resolutions)
  #   lesson check  no decision is about it: settled when, after it, she sent the lesson back (`send_back_lesson`) or answered or closed a comment of his on
  #                 that check
  #
  #   contests = Teacher::Contests.new(student: student, subject: "english")
  #   contests.open_count     # for the Cruscotto: a few short queries, no text of an exercise
  #   contests.open           # [Row] oldest first
  #   contests.settled        # [Row] the latest SETTLED_SHOWN, newest first, without the question
  class Contests
    SETTLED_SHOWN = 20
    # kind: :resolved, :lesson_sent_back or :answered. by: the teacher's login; verdict: a `resolve_attempt`'s; comment_id: an :answered one's.
    Settled = Data.define(:kind, :at, :by, :verdict, :reason_it, :comment_id)
    # question: what he was asked: {item:} (the presentation the page draws) or {tasks:, choices:}. grader: the outcome the grader gave (nil for a lesson check,
    # which is only wrong); why: the sentence behind it, when there is one. verdict, error_code: what «the grader is right» records. place: a lesson check's
    # row of Lessons::Contests. drawn: whether his answer is written with formulas (AnswerWords.drawn?). rows: a matching row by row (Attempts::Shown#rows), where one long line for him and one for the key cannot be compared. comments: his comments on the exercise or the check.
    Row = Data.define(:kind, :ref, :id, :at, :subject, :topic, :item, :replaced, :place, :question, :answer, :drawn, :rows, :key, :accepted, :explain, :grader, :why, :verdict, :error_code,
                      :comments, :settled) do
      def practice? = kind == "practice"
    end
    BLOCK = /\Ablock:(\d+)\z/

    def initialize(student:, subject: nil)
      @student = student
      @subject = subject
    end

    def open_count = open_practice.size + open_lessons.size

    def open = @open ||= (practice_rows(open_practice, full: true) + lesson_rows(open_lessons, full: true)).sort_by { |r| [ r.at, r.ref ] }

    def settled_count = sent.size - open_count

    def settled
      @settled ||= begin
        practice = sent_tries.select { |id, _| resolutions.key?(id) }.max_by(SETTLED_SHOWN) { |id, _| resolutions[id].at }
        lessons = lesson_contests.select { |c| lesson_settled[c[:id]] }.max_by(SETTLED_SHOWN) { |c| lesson_settled[c[:id]].at }
        (practice_rows(practice, full: false) + lesson_rows(lessons, full: false)).max_by(SETTLED_SHOWN) { |r| r.settled.at }
      end
    end

    # The open ones as the API lists them (GET /api/v1/grading/review): the ref that `banco attempts show` and `resolve_attempt` take. answers: with his words.
    def api_rows(answers:)
      open.map do |r|
        row = { kind: r.kind, ref: r.ref, id: r.id, at: r.at, subject: r.subject, topic: r.topic, item: r.item, replaced: r.replaced }
        row.merge!(r.place.slice(:card, :block, :place)) if r.place
        row.merge!(outcome: r.grader, comment_ids: r.comments.map(&:id))
        row[:answer] = r.answer if answers
        row.compact
      end
    end

    private

    def sent = sent_tries.keys + lesson_contests

    # ---- the tries of the practice

    # {attempt id => when he sent it}, oldest first.
    def sent_tries
      @sent_tries ||= begin
        scope = PracticeContest.where(student_id: @student.id)
        scope = scope.joins(practice_serve: { item_instance: { item_revision: { item: :subject } } }).where(subjects: { key: @subject }) if @subject
        scope.order(:id).pluck(:practice_attempt_id, :created_at).to_h
      end
    end

    def open_practice = sent_tries.reject { |id, _| resolutions.key?(id) }

    def resolutions = @resolutions ||= Practice::Resolutions.for_student(@student.id)

    def practice_rows(sent_at, full:)
      attempts = PracticeAttempt.where(id: sent_at.to_h.keys).preload(:gradings, practice_serve: { item_instance: { item_revision: { item: :subject } } }).to_a
      serves = attempts.map(&:practice_serve)
      topics = TopicRevision.joins(:lesson).where(id: serves.map(&:topic_revision_id).uniq).pluck(:id, "lessons.key").to_h
      newest = ItemRevision.where(item_id: serves.map { |s| s.item_instance.item_revision.item_id }.uniq).group(:item_id).maximum(:id)
      logins = full ? {} : Decision.where(id: attempts.map { |a| resolutions.fetch(a.id).decision_id }).pluck(:id, :teacher_login).to_h
      comments = full ? comments_of(Comment.where(practice_serve_id: serves.map(&:id)).or(Comment.where(item_instance_id: serves.map(&:item_instance_id)))) : []
      at = sent_at.to_h
      attempts.map { |attempt| practice_row(attempt, at.fetch(attempt.id), topics, newest, logins, comments, full: full) }
    end

    def practice_row(attempt, at, topics, newest, logins, comments, full:)
      serve = attempt.practice_serve
      revision = serve.item_instance.item_revision
      grade = Practice::Instances.grade(attempt, Grading::Spec.from_instance(serve.item_instance), contested_ids: [])
      shown = Attempts::Shown.new(serve) if full
      Row.new(kind: "practice", ref: "practice-#{attempt.id}", id: attempt.id, at: at.utc.iso8601, subject: revision.item.subject.key, topic: topics[serve.topic_revision_id], item: revision.item.key,
              replaced: revision.id != newest[revision.item_id], place: nil, question: shown && { item: shown.item }, answer: AnswerWords.of(attempt, serve), drawn: AnswerWords.drawn?(revision.body["component"]), rows: shown&.rows(attempt.raw), key: shown&.key_words,
              accepted: shown&.accepted_words, explain: nil, grader: grade.outcome.to_s, why: full ? why(shown.body, grade) : nil, verdict: verdict_of(attempt, grade),
              error_code: grade.codes.first,
              comments: comments.select { |c| c.practice_serve_id ? c.practice_serve_id == serve.id : c.item_instance_id == serve.item_instance_id },
              settled: full ? nil : resolved(resolutions.fetch(attempt.id), logins))
    end

    # The verdict that gives the try the outcome it had. A near miss that the engine reads in a `wrong` text (Grading::NearText) is no `wrong`: that would count
    # against him.
    def verdict_of(attempt, grade) = grade.outcome == :near_miss ? "near_miss" : attempt.latest_grading.verdict

    def resolved(resolution, logins)
      Settled.new(kind: :resolved, at: resolution.at, by: logins[resolution.decision_id], verdict: resolution.verdict, reason_it: resolution.reason_it, comment_id: nil)
    end

    # The sentence that goes with the grader's outcome, in the words the student had: the typical error's own message (in both languages), the form, the near miss.
    def why(body, grade)
      case grade.outcome
      when :typical_error
        entry = ItemCard.catalogue_of(body).find { |e| e["code"] == grade.codes.first }
        entry && Items::Text.both_of(entry, "message")
      when :form then Practice::Messages.form(grade.violations)
      when :near_miss then Practice::Messages.near_miss(grade.near)
      end
    end

    # ---- the checks of the lessons

    def lesson_contests = @lesson_contests ||= LessonContests.call(student: @student, subject: @subject)

    def open_lessons = lesson_contests.reject { |c| lesson_settled[c[:id]] }

    # {contest id => Settled} of the lesson checks she has acted on.
    def lesson_settled
      @lesson_settled ||= begin
        sent_back = lesson_contests.any? ? Course::Reads.decisions("send_back_lesson").group_by { |d| d.payload["lesson"] } : {}
        found = lesson_contests.filter_map do |contest|
          since = Time.iso8601(contest[:at])
          acts = sent_back.fetch(contest[:topic], []).select { |d| d.created_at >= since }.first(1) + lesson_comments_of(contest).flat_map(&:events).select { |e| %w[reply resolved].include?(e.kind) && e.created_at >= since }
          first = acts.min_by(&:created_at)
          [ contest[:id], first ] if first
        end
        logins = Decision.where(id: found.filter_map { |_, act| act.id unless act.is_a?(CommentEvent) }).pluck(:id, :teacher_login).to_h
        found.to_h { |id, act| [ id, lesson_act(act, logins) ] }
      end
    end

    def lesson_act(act, logins)
      if act.is_a?(CommentEvent)
        Settled.new(kind: :answered, at: act.created_at, by: act.actor, verdict: nil, reason_it: nil, comment_id: act.comment_id)
      else
        Settled.new(kind: :lesson_sent_back, at: act.created_at, by: logins[act.id], verdict: nil, reason_it: act.payload["comment_it"], comment_id: nil)
      end
    end

    # His comments on the check of a contest: the one written with it (before D-400), and any on the same card that names no other block.
    def lesson_comments_of(contest)
      @lesson_comments ||= lesson_contests.any? ? comments_of(Comment.where(lesson_revision_id: lesson_contests.map { |c| c[:lesson_revision_id] }.uniq).or(Comment.where(id: lesson_contests.flat_map { |c| c[:comment_ids] }))) : []
      @lesson_comments.select do |comment|
        next true if contest[:comment_ids].include?(comment.id)
        next false unless comment.lesson_revision_id == contest[:lesson_revision_id] && comment.card == contest[:card]

        block = comment.anchor.to_s.split("/").filter_map { |s| s[BLOCK, 1] }.first
        block.nil? || block.to_i == contest[:block]
      end
    end

    def lesson_rows(contests, full:)
      questions = full ? Lessons::Contests.questions(@student, contests.map { |c| c[:id] }) : {}
      contests.map do |c|
        q = questions[c[:id]]
        Row.new(kind: c[:kind], ref: c[:ref], id: c[:id], at: c[:at], subject: c[:subject], topic: c[:topic], item: nil, replaced: nil, place: c,
                question: q && { tasks: q.tasks, choices: q.choices }, answer: c[:answer], drawn: AnswerWords.drawn?(q&.component), rows: nil, key: q&.key, accepted: q&.accepted, explain: q&.explain, grader: nil, why: q&.message,
                verdict: nil, error_code: nil, comments: full ? lesson_comments_of(c) : [], settled: lesson_settled[c[:id]])
      end
    end

    # The student's comments of a scope that say something about an answer: not a «mi piace», not one he withdrew.
    def comments_of(scope) = scope.where(student_id: @student.id).where.not(reason: "like").includes(:events).order(:id).to_a.reject(&:withdrawn?)
  end
end
