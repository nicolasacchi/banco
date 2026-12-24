class SkillGraphRevision < ApplicationRecord
  include Searchable

  belongs_to :subject
  belongs_to :author_session, class_name: "AgentSession", optional: true

  # The newest revision of each subject. SQLite gives `id` of the row that has the MAX, and the index of the numbers answers it: no other row is opened.
  scope :newest, -> { where("skill_graph_revisions.id IN (SELECT id FROM (SELECT id, MAX(seq) FROM skill_graph_revisions GROUP BY subject_id))") }
end
