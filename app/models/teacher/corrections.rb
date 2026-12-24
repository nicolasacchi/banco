module Teacher
  # The evening screen (B-06, operator G): what waits for the teacher's word.
  #
  #   short answers   each with the grader's proposal and the student's text, the quotes
  #                   of the proposal marked in it: confirm, edit or reject
  #   verdicts        answers the grader cannot settle (undetermined, floating point,
  #                   a one-letter slip that counts for nothing until you say so, an answer the
  #                   program could not read, D-317): resolve
  #
  # Read-only; the buttons post decisions (confirm_grade, reject_grade, resolve_attempt).
  class Corrections
    ShortAnswer = Data.define(:attempt, :item_key, :subject, :prompt, :segments, :rubric, :proposal, :points, :model_answer_it, :status)
    Verdict = Data.define(:attempt, :item_key, :subject, :skill, :prompt, :given, :drawn, :key, :verdict, :error_codes, :near_miss, :unreadable, :unreadable_note)
    # The code that marks an answer the program could not read (D-317), set by Grading::Recorder.
    UNREADABLE = Grading::Recorder::INVALID_ANSWER_CODE

    def self.call(student: Student.official) = new(student)

    # The student whose answers wait (the official one by default; D-217).
    def initialize(student = Student.official)
      @student = student
    end

    def short_answers
      @short_answers ||= attempts.filter_map { |a| short_answer(a) }
    end

    def verdicts
      @verdicts ||= attempts.filter_map { |a| verdict(a) }
    end

    def count = short_answers.size + verdicts.size

    # Splits the normalized text into [[text, marked?], ...] around the quotes.
    def self.segments(text, quotes)
      text = Review::GradeCheck.normalize(text)
      ranges = quotes.compact.filter_map do |quote|
        q = Review::GradeCheck.normalize(quote)
        at = q.empty? ? nil : text.index(q)
        at && (at...(at + q.length))
      end.sort_by(&:begin)
      merged = ranges.each_with_object([]) do |r, out|
        if out.last && r.begin <= out.last.end then out[-1] = (out.last.begin...[ out.last.end, r.end ].max)
        else out << r
        end
      end
      cursor = 0
      parts = []
      merged.each do |r|
        parts << [ text[cursor...r.begin], false ] if r.begin > cursor
        parts << [ text[r], true ]
        cursor = r.end
      end
      parts << [ text[cursor..], false ] if cursor < text.length
      parts.empty? ? [ [ text, false ] ] : parts
    end

    private

    def attempts
      @attempts ||= begin
        left = Attempt.where(context: "diagnosis", student_id: @student&.id).includes(:gradings).order(:id).reject { |a| settled?(a) }
        instances = ItemInstance.facts(left.map(&:item_instance_id))
        revisions = ItemRevision.facts(instances.values.map(&:item_revision_id))
        waiting = left.select { |a| (revision = revisions.fetch(instances.fetch(a.item_instance_id).item_revision_id)) && !voided_revisions.include?(revision.id) && waits?(a, revision.body) }
        whole = ItemInstance.whole(waiting.map(&:item_instance_id).uniq)
        ActiveRecord::Associations::Preloader.new(records: whole.values.map(&:item_revision), associations: { item: :subject }).call
        waiting.each { |a| a.association(:item_instance).target = whole.fetch(a.item_instance_id) }
      end
    end

    # Whether an answer may wait for the teacher, from its verdict and the short fields of its exercise (D-430): the texts are read only of those that do.
    def waits?(attempt, body)
      grading = latest(attempt) or return false
      return body["kind"] == "short_answer" if grading.verdict == "short_answer"

      Grading::Evidence.for_grading(grading, Grading::Spec.of_facts(body)) == :pending
    end

    def decisions
      @decisions ||= %w[confirm_grade reject_grade resolve_attempt void_revision_attempts].flat_map { |kind| Course::Reads.decisions(kind).map { |d| [ kind, d.payload ] } }
    end

    def resolved_attempts = @resolved_attempts ||= decisions.select { |k, p| k == "resolve_attempt" && !Practice::Resolutions.practice?(p) }.map { |_, p| p["attempt_id"].to_i }.to_set
    def confirmed_proposals = @confirmed_proposals ||= decisions.select { |k, _| k == "confirm_grade" }.map { |_, p| p["grade_proposal_id"].to_i }.to_set
    def rejected_proposals = @rejected_proposals ||= decisions.select { |k, _| k == "reject_grade" }.map { |_, p| p["grade_proposal_id"].to_i }.to_set
    def voided_revisions = @voided_revisions ||= decisions.select { |k, _| k == "void_revision_attempts" }.map { |_, p| p["item_revision_id"].to_i }.to_set

    def proposals_by_attempt = @proposals_by_attempt ||= GradeProposal.order(:id).group_by(&:attempt_id)

    def settled?(attempt)
      resolved_attempts.include?(attempt.id) || proposals_by_attempt.fetch(attempt.id, []).any? { |p| confirmed_proposals.include?(p.id) }
    end

    def latest(attempt) = attempt.gradings.max_by(&:seq)

    def served_of(attempt)
      @served ||= ItemServed.where(diagnosis_event_id: attempts.map(&:served_event_id)).includes(item_instance: :item_revision).index_by(&:diagnosis_event_id)
      @served[attempt.served_event_id]
    end

    def prompt_of(body, instance)
      display = JSON.parse(instance.display_json)
      [ Items::Text.both_of(body["prompt"], "stem"), Items::Text.both_of(display, "stem"), Items::Text.both_of(Items::Text.holder("passage", display, body), "passage") ].compact.join(" ")
    end

    def short_answer(attempt)
      revision = attempt.item_instance.item_revision
      body = JSON.parse(revision.body_json)
      return nil unless body["kind"] == "short_answer" && latest(attempt)&.verdict == "short_answer"

      proposal = proposals_by_attempt.fetch(attempt.id, []).reject { |p| rejected_proposals.include?(p.id) }.last
      points = proposal ? proposal.points : []
      quotes = points.map { |p| p["quote"] }
      ShortAnswer.new(attempt, revision.item.key, revision.item.subject, prompt_of(body, attempt.item_instance), self.class.segments(attempt.raw, quotes),
                      body["rubric"], proposal, points, body.dig("rubric", "model_answer_it"), proposal ? :proposed : :waiting)
    end

    def verdict(attempt)
      grading = latest(attempt) or return nil
      return nil if grading.verdict == "short_answer"

      spec = Grading::Spec.from_instance(attempt.item_instance)
      return nil unless Grading::Evidence.for_grading(grading, spec) == :pending

      revision = attempt.item_instance.item_revision
      served = served_of(attempt)
      body = JSON.parse(revision.body_json)
      given = served ? Diagnosis::AnswerText.call(attempt, served) : attempt.raw
      codes = JSON.parse(grading.error_codes_json || "[]")
      unreadable = codes.include?(UNREADABLE)
      Verdict.new(attempt, revision.item.key, revision.item.subject, spec.skill, prompt_of(body, attempt.item_instance), given, AnswerWords.drawn?(spec.component),
                  InstanceView.new(attempt.item_instance, body, 1).key, grading.verdict, codes, grading.verdict == "near_miss",
                  unreadable, unreadable ? ((code = (codes - [ UNREADABLE ]).first) && Grading::Result.message(code)) : nil)
    end
  end
end
