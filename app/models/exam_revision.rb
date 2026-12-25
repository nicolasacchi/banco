# One revision of an exam paper (D-436): the whole banco.exam/1 document, solutions and teacher's notes included. The student's page reads it only
# through Exams::StudentBody.
class ExamRevision < ApplicationRecord
  belongs_to :exam, inverse_of: :revisions
  belongs_to :base_revision, class_name: "ExamRevision", optional: true
  belongs_to :author_session, class_name: "AgentSession", optional: true
  has_many :reviews, class_name: "ExamReview", inverse_of: :exam_revision

  # The newest revision of each exam.
  scope :newest, -> { where(id: unscoped.group(:exam_id).select("MAX(id)")) }

  # What a list says of a paper, without its text (D-430): `light` takes these fields out in SQLite; `body` of a light row reads the text when it is asked.
  FACTS = %w[title_it scope_it minutes origin].freeze
  FACTS_SQL = "json_extract(body_json, '$.title_it', '$.scope_it', '$.minutes', '$.origin') AS facts_json".freeze # the fields of FACTS, in its order
  scope :light, -> { select(:id, :exam_id, :seq, FACTS_SQL) }

  def facts = @facts ||= has_attribute?(:facts_json) ? FACTS.zip(JSON.parse(facts_json)).to_h : body.slice(*FACTS)
  def body = @body ||= JSON.parse(has_attribute?(:body_json) ? body_json : self.class.where(id: id).pick(:body_json))
  def warnings = JSON.parse(warnings_json)
  def latest_review = reviews.max_by(&:id)

  # The reviews that count (D-316): the session ran on another TRUE model than every author of the paper.
  def counting_reviews = Providers.counting(reviews.includes(agent_session: :corrections), exam)

  # The reviews whose findings the gate and the teacher's page read (Providers.weighed).
  def weighed_reviews(counting = counting_reviews) = Providers.weighed(reviews, counting)
end
