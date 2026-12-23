# A finding of an expert review or of a blind solve. Append-only. Its disposition is
# a decision of the teacher (kind dispose_finding, payload {finding_id, disposition,
# reason_it}); the latest one counts.
class ReviewFinding < ApplicationRecord
  include Searchable

  SEVERITIES = %w[blocker major minor].freeze
  DISPOSITIONS = %w[fix_requested dismissed].freeze

  belongs_to :item_revision
  belongs_to :item_review, optional: true
  belongs_to :blind_solve, optional: true
  has_many :responses, class_name: "FindingResponse"
  has_many :assessments, class_name: "FindingAssessment"

  scope :must_be_disposed, -> { where(severity: %w[blocker major]) }

  def self.dispositions
    Course::Reads.fetch(:dispositions) do
      Course::Reads.decisions("dispose_finding").each_with_object({}) do |d, map|
        map[d.payload["finding_id"].to_i] = d.payload["disposition"] if DISPOSITIONS.include?(d.payload["disposition"])
      end.freeze
    end
  end

  def disposition = self.class.dispositions[id]

  def disposed? = !disposition.nil?

  def latest_response = responses.max_by(&:id)

  def opinion = FindingOpinion.new(assessments.includes(agent_session: :corrections).to_a)

  # True when the opinion is still empty and the arbiter's model is the one that raised this finding: the arbiter
  # on that model is refused (E-PROVIDER-NOT-ALLOWED), so the opinion stays empty (D-222). Read with the true
  # models (D-316).
  def opinion_slot_blocked?(op = opinion)
    return false unless op.first.nil?

    raiser = AgentSession.find_by(id: raised_by_session_id)
    !raiser.nil? && Providers.model_key(raiser.model) == Providers.first_opinion_model
  end

  # {finding id => the AgentSession that raised it}, for many findings.
  def self.raiser_sessions(ids)
    raised_by = left_joins(:item_review, :blind_solve).where(id: ids)
                                                     .pluck(:id, Arel.sql("COALESCE(item_reviews.agent_session_id, blind_solves.agent_session_id)")).to_h.compact
    sessions = AgentSession.where(id: raised_by.values.uniq).includes(:corrections).index_by(&:id)
    raised_by.transform_values { |id| sessions[id] }
  end

  # The agent session that raised the finding: the reviewer or the blind solver.
  def raised_by_session_id = item_review&.agent_session_id || blind_solve&.agent_session_id

  def to_h
    { id: id, source: source, severity: severity, code: code, instance: instance, field: field, quote: quote,
      problem_it: problem_it, fix_it: fix_it, disposition: disposition }.compact
  end
end
