module Review
  # Checks a banco.exam_review/1 document against the exam revision it reviews (D-436): the schema, an answer of the reviewer's own to every question, the
  # evidence of the eight points, and every finding quoting its question exactly. Returns Validation::Findings; nothing is stored.
  module ExamIntake
    module_function

    def call(doc, revision)
      findings = Validation::Findings.new
      return findings unless Validation::SchemaCheck.call("exam_review", doc, findings)

      questions = questions_of(revision)
      answers(doc["answers"], questions, findings)
      checklist(doc, findings)
      doc["findings"].each_with_index { |finding, i| quote(finding, i, questions, revision, findings) }
      findings
    end

    # The ids of the closed questions where the reviewer's own answer is not the key: a difference to look at, not a refusal.
    def differences(answers, revision)
      questions_of(revision).values.select { |q| q.key?("answer") && answers[q["id"]].to_s.strip.downcase != q["answer"].to_s }.map { |q| q["id"] }
    end

    def questions_of(revision) = revision.body["parts"].flat_map { |part| part["questions"] }.index_by { |q| q["id"] }

    def answers(given, questions, findings)
      missing = questions.keys.reject { |id| given.key?(id) && given[id].to_s.strip.present? }
      findings.add("E-REVIEW-EMPTY", "/answers", "answer every question yourself, on the paper without solutions: #{missing.join(', ')} missing", rule: "answers", questions: missing) if missing.any?
      unknown = given.keys - questions.keys
      findings.add("E-REVIEW-EMPTY", "/answers", "#{unknown.join(', ')}: no such question", rule: "unknown", questions: unknown) if unknown.any?
    end

    def checklist(doc, findings)
      weak, repeated = Checklist.empty_evidence(doc["checklist"])
      findings.add("E-REVIEW-EMPTY", "/checklist", "points #{weak.join(', ')} have no real evidence: say what you checked, in at least #{Checklist::MIN_WORDS} words and not a stock phrase", rule: "weak", points: weak) if weak.any?
      findings.add("E-REVIEW-EMPTY", "/checklist", "the same evidence is used for more than one point: each point needs its own", rule: "repeated") if repeated.any?
      failed = doc["checklist"].select { |c| c["result"] == "fail" }.map { |c| c["id"] }
      findings.add("E-REVIEW-EMPTY", "/findings", "points #{failed.join(', ')} are marked fail but there is no finding: add a finding with a quote", rule: "failed", points: failed) if failed.any? && doc["findings"].empty?
    end

    def quote(finding, index, questions, revision, findings)
      id = finding["question"]
      place = id ? questions[id] : revision.body
      if place.nil?
        findings.add("E-QUOTE-NOT-FOUND", "/findings/#{index}/question", "#{id} is not a question of the paper", rule: "question-#{index}", index: index)
      elsif strings(place).none? { |text| text.include?(finding["quote"]) }
        findings.add("E-QUOTE-NOT-FOUND", "/findings/#{index}/quote", "the quote is not an exact substring of a text of #{id || 'the paper'}: copy it from banco exam-review open", rule: "quote-#{index}", index: index)
      end
    end

    def strings(node)
      case node
      when Hash then node.values.flat_map { |value| strings(value) }
      when Array then node.flat_map { |value| strings(value) }
      when String then [ node ]
      else []
      end
    end

    private_class_method :questions_of, :answers, :checklist, :quote, :strings
  end
end
