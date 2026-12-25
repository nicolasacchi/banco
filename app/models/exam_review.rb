# The review of an exam revision by an independent session (banco.exam_review/1, D-436): the reviewer's own answers to the paper, the points of the
# checklist, the findings.
class ExamReview < ApplicationRecord
  include ReadTimeIndependence

  belongs_to :exam_revision, inverse_of: :reviews
  belongs_to :agent_session

  # What a list says of a review, without the reviewer's answers and checklist.
  scope :light, -> { select(:id, :exam_revision_id, :agent_session_id, :findings_json) }

  def reviewed_thing = exam_revision.exam

  def answers = JSON.parse(answers_json)
  def checklist = JSON.parse(checklist_json)
  def findings = JSON.parse(findings_json)
end
