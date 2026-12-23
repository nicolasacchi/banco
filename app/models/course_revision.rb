# One revision of a subject's course map (banco.course/1): seconda skills and ordered topics.
class CourseRevision < ApplicationRecord
  include Searchable

  belongs_to :subject
  belongs_to :skill_graph_revision
  belongs_to :author_session, class_name: "AgentSession", optional: true
  has_many :topic_revisions

  # The newest revision of each subject.
  scope :newest, -> { where("course_revisions.seq = (SELECT MAX(newer.seq) FROM course_revisions newer WHERE newer.subject_id = course_revisions.subject_id)") }

  # Parsed once and frozen: the row never changes and every reader of the request shares it.
  def body = @body ||= JSON.parse(body_json, freeze: true)
  def warnings = JSON.parse(warnings_json)
end
