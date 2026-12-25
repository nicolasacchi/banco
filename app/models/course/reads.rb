module Course
  # What one request (or job, or test) has already read of the course and of the teacher's decisions (LedgerReads, D-428): the
  # pages ask the same few questions for every topic and every exercise («which revision is approved?», «was it sent back?»),
  # so the rows are read once, as a set.
  #
  #   Course::Reads.decisions("approve_topic")                        # => [Row] oldest first, the payloads parsed once
  #   Course::Reads.fetch(:something, subject.id) { a slow read }     # the block runs once while the ledger stands still
  class Reads < LedgerReads
    self.watermarks = %w[decisions subjects lessons lesson_revisions lesson_reviews topic_revisions course_revisions skill_graph_revisions blueprint_revisions
                         items item_revisions item_validations item_reviews blind_solves review_findings agent_sessions agent_session_corrections
                         page_revisions page_validations exams exam_revisions]

    # One decision as its readers need it; the payload is parsed and frozen (the rows are shared).
    Row = Data.define(:id, :subject_id, :student_id, :created_at, :payload)

    class << self
      # The Subject of a key or of an id, or nil.
      def subject(key) = fetch(:subjects) { Subject.all.index_by(&:key) }[key]
      def subject_by_id(id) = fetch(:subjects_by_id) { Subject.all.index_by(&:id) }[id]

      # What a list asks of many rows by their ids, read once for all of them and kept: the block gets the ids not asked yet and answers {id => value}.
      # Returns {id => value}, without the ids that have none.
      def set(name, ids)
        known = fetch(:sets, name) { {} }
        missing = ids.uniq.reject { |id| known.key?(id) }
        known.merge!(missing.index_with(nil), yield(missing)) if missing.any?
        known.slice(*ids).compact
      end

      # The decisions of one kind, oldest first.
      def decisions(kind)
        fetch(:decisions, kind) do
          Decision.where(kind: kind).order(:id).pluck(:id, :subject_id, :student_id, :created_at, :payload_json)
                  .map { |id, subject_id, student_id, at, json| Row.new(id, subject_id, student_id, at, JSON.parse(json, freeze: true)) }.freeze
        end
      end
    end
  end
end
