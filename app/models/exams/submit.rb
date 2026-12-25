module Exams
  # Stores a revision of a paper that passed Validation::ExamChecks (D-436). Returns [revision, replayed]: the same document as the latest revision is
  # that revision again, not a new one; nil when another revision was stored at the same time.
  module Submit
    module_function

    def sha256(body) = Digest::SHA256.hexdigest(JSON.generate(body))

    # The latest revision when it holds this very document.
    def replay_of(exam, body) = exam&.latest_revision.then { |latest| latest if latest&.body_sha256 == sha256(body) }

    def store(body:, subject:, base:, warnings: [], author: nil)
      ExamRevision.transaction do
        exam = Exam.find_or_create_by!(key: body["key"]) { |e| e.subject = subject }
        latest = exam.latest_revision
        next [ latest, true ] if latest && latest.body_sha256 == sha256(body)
        next nil unless latest&.id == base&.id

        [ ExamRevision.create!(exam: exam, seq: (latest&.seq || 0) + 1, base_revision: latest, body_json: JSON.generate(body), body_sha256: sha256(body),
                               rules_version: Validation::Rules.version.to_s, warnings_json: JSON.generate(warnings), author_session: author, brief_sha256: Brief.find("exam")&.sha256), false ]
      end
    rescue ActiveRecord::RecordNotUnique
      nil
    end
  end
end
