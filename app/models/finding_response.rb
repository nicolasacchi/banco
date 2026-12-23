# The author's answer to a finding (D-220), append-only. It never disposes of the finding:
# the teacher decides (dispose_finding). The latest response of a finding counts.
# Stances: item_right (the item is right, with a proof), fixed (a later revision fixes it) and noted (D-411: «Annotato per la prossima revisione»: the author
# takes the finding with the next revision of the item, and until then it stays open; only a minor finding may be noted).
class FindingResponse < ApplicationRecord
  NOTED = "noted".freeze
  STANCES = [ "item_right", "fixed", NOTED ].freeze
  MAX_NOTE = 700

  # The finding is still open for the next revision: its latest answer is a note, not a proof or a fix.
  def noted? = stance == NOTED

  belongs_to :review_finding
  belongs_to :agent_session
  belongs_to :item_revision, optional: true

  # {finding id => its latest response}.
  def self.latest_for(finding_ids)
    where(review_finding_id: finding_ids).order(:id).includes(:item_revision, :agent_session).index_by(&:review_finding_id)
  end

  def to_h
    { id: id, finding_id: review_finding_id, stance: stance, revision_id: item_revision_id, seq: item_revision&.seq, note_it: note_it }.compact
  end
end
