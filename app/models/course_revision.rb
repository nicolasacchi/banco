# One revision of a subject's course map (banco.course/1): seconda skills and ordered topics.
class CourseRevision < ApplicationRecord
  include Searchable

  belongs_to :subject
  belongs_to :skill_graph_revision
  belongs_to :author_session, class_name: "AgentSession", optional: true
  has_many :topic_revisions

  # The newest revision of each subject. SQLite gives `id` of the row that has the MAX, and the index of the numbers answers it: no other row is opened.
  scope :newest, -> { where("course_revisions.id IN (SELECT id FROM (SELECT id, MAX(seq) FROM course_revisions GROUP BY subject_id))") }

  # Parsed once and frozen: the row never changes and every reader of the request shares it.
  def body = @body ||= JSON.parse(body_json, freeze: true)
  def warnings = JSON.parse(warnings_json)
end
