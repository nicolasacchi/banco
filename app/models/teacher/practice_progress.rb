module Teacher
  # One student's practice trail in one subject, for the teacher (A10, D-217): per topic its status, per skill the
  # derived state with its why, counts, typical errors and time, when the student ran out of unseen exercises (D-348), the skills to recover that no topic holds, the
  # questions the student asked, and the trail of every try of a skill. Read-only. Official and trial students
  # are alike; a trial student's rows never touch the official one's.
  class PracticeProgress
    TopicRow = Data.define(:topic, :stage, :status, :skills)
    SkillRow = Data.define(:skill, :label_it, :state, :why_it, :seed, :counts, :typical, :last_at, :minutes, :pool_exhausted_at)
    Typical = Data.define(:code, :description_it, :count)
    Question = Data.define(:at, :topic, :section, :exercise, :text_it, :card, :card_label)
    Step = Data.define(:at, :stem, :answer, :drawn, :outcome, :codes, :aided, :hints, :solution_shown, :reason, :to_correct, :refused)

    attr_reader :subject, :student

    def initialize(subject, student)
      @subject = subject
      @student = student
    end

    def present? = !student.nil?
    def input = @input ||= Practice::Loader.for(student, subject: subject)

    def rows = @rows ||= Course::TopicStage.rows(subject) || {}

    def skill_keys = rows.values.flat_map { |r| r.topic["skills"] }.uniq

    def states
      @states ||= Practice::Fold.call(seeds: input.seeds, tries: input.tries, serves: input.serves, skills: skill_keys)
    end

    def topics
      @topics ||= begin
        serves = PracticeServe.where(student: student, skill_key: skill_keys).to_a.group_by(&:skill_key)
        rows.map do |key, row|
          TopicRow.new(key, row.stage, row.latest ? Course::ProgressView.topic_status(row, student, serves) : "todo",
                       row.topic["skills"].map { |s| skill_row(s) })
        end
      end
    end

    # {skill => the first time the student ran out of unseen exercises on it} (D-348, practice_pool_exhaustions); a skill never exhausted has none.
    def exhausted = @exhausted ||= PracticePoolExhaustion.first_by_skill(student, skill_keys)

    def skill_row(key)
      state = states[key]
      tries = input.tries.select { |t| t.skill == key }
      SkillRow.new(key, labels[key] || key, state.state, Practice::Messages.why_it(state.why), state.seed, state.counts, typical_of(state.counts[:typical]),
                   tries.map(&:at).max || input.serves.select { |s| s.skill == key }.map(&:at).max, (state.counts[:seconds].to_f / 60).round,
                   exhausted[key])
    end

    # «Traduzione aperta in N esercizi su M» (D-402) for the student's serves of one skill, or of the whole subject; nil when it was opened in none.
    # Informational: it is not an aid and no state reads it.
    def translation_line(skill = nil)
      ids = skill ? serve_ids_by_skill.fetch(skill, []) : serve_ids_by_skill.values.flatten
      Practice::TranslationUse.line(ids, openings)
    end

    # Skills the diagnosis found to recover or learn that no topic of the map practices.
    def without_topic
      @without_topic ||= input.seeds.values.select { |s| %w[to_recover to_learn].include?(s.state) && !skill_keys.include?(s.skill) }
                              .map { |s| [ s.skill, labels[s.skill] || s.skill, s.state ] }
    end

    # The "Non ho capito" lines of the student in this subject, newest first. text_it is for the teacher only.
    def questions
      @questions ||= StudentQuestion.where(student: student).includes(topic_revision: :lesson, lesson_revision: :lesson, practice_serve: :topic_revision).order(id: :desc).filter_map do |q|
        lesson = q.topic_revision&.lesson || q.lesson_revision&.lesson || q.practice_serve&.topic_revision&.lesson
        next unless lesson && lesson.subject_id == subject.id

        Question.new(q.created_at, lesson.key, q.section, q.exercise, q.text_it, q.card, card_label(q))
      end
    end

    # "Scheda 4 «Togli lo stesso peso»" or "Approfondimento 1 «...»" for a question asked on a card of a lesson/2 (A10),
    # read from the revision body the student saw; nil without a card.
    def card_label(question)
      return nil unless question.card && question.lesson_revision&.lesson2?

      cards = question.lesson_revision.body["cards"]
      card = cards.find { |c| c["n"] == question.card } or return nil
      same = cards.select { |c| c["level"] == card["level"] }
      I18n.t(card["level"] == "extra" ? "teacher.practice.card_extra" : "teacher.practice.card_core", n: same.index(card) + 1, title: card["title_it"])
    end

    def labels
      @labels ||= begin
        course = Course::State.latest(subject)
        graph = course && Course::State.graph_skills(course)
        (Array(graph) + Array(course&.body&.dig("skills"))).to_h { |s| [ s["key"], s["label_it"] ] }
      end
    end

    # Every try of one skill in time order, with the instance as served, the answer in words and the outcome.
    def trail(skill)
      serves = PracticeServe.where(student: student, skill_key: skill).includes(:events, item_instance: { item_revision: :item }, attempts: :gradings).order(:id).to_a
      serves.flat_map { |serve| steps_of(serve) }.sort_by(&:at)
    end

    private

    def serve_ids_by_skill
      @serve_ids_by_skill ||= PracticeServe.where(student: student, skill_key: skill_keys).pluck(:skill_key, :id).group_by(&:first).transform_values { |pairs| pairs.map(&:last) }
    end

    def openings = @openings ||= Practice::TranslationUse.by_serve(serve_ids_by_skill.values.flatten)

    def resolutions = @resolutions ||= Practice::Resolutions.for_student(student.id)

    def steps_of(serve)
      instance = serve.item_instance
      spec = Grading::Spec.from_instance(instance)
      view = InstanceView.new(instance, JSON.parse(instance.item_revision.body_json), 1)
      hints = serve.events.select { |e| e.kind == "hint_shown" }
      solved = serve.events.find { |e| e.kind == "solution_shown" }
      refused = RefusedTries.practice(student, [ serve.id ])[serve.id].to_a
      attempts = serve.attempts.sort_by(&:try_number)
      attempts.each_with_index.map do |attempt, i|
        # the refused texts typed before this try and after the one before it; the last try also takes any left over (D-298)
        before = i.zero? ? nil : attempts[i - 1].answered_at
        mine = refused.select { |_, at| (before.nil? || at > before) && (at <= attempt.answered_at || i == attempts.size - 1) }
        grade = Practice::Instances.grade(attempt, spec, resolution: resolutions[attempt.id]) # the teacher's resolution of a try wins (D-352)
        outcome = grade&.outcome || (attempt.latest_grading ? :not_a_try : :ungraded)
        Step.new(attempt.answered_at, view.stem, AnswerWords.of(attempt, serve), AnswerWords.drawn?(spec.component), outcome, grade&.codes || [], attempt.aided, hints.count { |e| e.at <= attempt.answered_at },
                 solved && solved.at <= attempt.answered_at ? JSON.parse(solved.payload_json || "{}")["reason"] : nil, serve.reason,
                 outcome == :undetermined || outcome == :ungraded, RefusedTries.collapse(mine.map(&:first)))
      end
    end

    def typical_of(counts)
      catalogue = descriptions
      counts.sort_by { |code, n| [ -n, code ] }.map { |code, n| Typical.new(code, catalogue[code], n) }
    end

    # code => the Italian description, from the pinned items' catalogues and the course map's skill errors.
    def descriptions
      @descriptions ||= begin
        out = {}
        Array(Course::State.latest(subject)&.body&.dig("skills")).each { |s| Array(s["errors"]).each { |e| out[e["code"]] ||= e["description_it"] } }
        latest = rows.values.filter_map(&:latest)
        TopicRevision.read_bodies(latest)
        ids = latest.flat_map { |r| r.body["practice"].flat_map { |p| p["items"].map { |i| i["revision"] } } }
        ItemRevision.where(id: ids).select(:id, :body_json).each { |r| ItemCard.catalogue_of(r.body).each { |e| out[e["code"]] ||= e["description_it"] } }
        out
      end
    end
  end
end
