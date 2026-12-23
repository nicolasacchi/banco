class SkillGraphRevision < ApplicationRecord
  include Searchable

  belongs_to :subject
  belongs_to :author_session, class_name: "AgentSession", optional: true

  # The newest revision of each subject.
  scope :newest, -> { where("skill_graph_revisions.seq = (SELECT MAX(newer.seq) FROM skill_graph_revisions newer WHERE newer.subject_id = skill_graph_revisions.subject_id)") }
end
