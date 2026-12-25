# An exam paper (D-436): a sheet like the real one that the student does by hand on paper, key SUBJECT.prova-N. Append-only; its text is in the revisions.
class Exam < ApplicationRecord
  KEY = /\A([a-z_]+)\.prova-[1-9]\z/
  # The same for a route segment (Rails anchors it).
  SEGMENT = /[a-z_]+\.prova-[1-9]/

  belongs_to :subject
  has_many :revisions, class_name: "ExamRevision", inverse_of: :exam

  def latest_revision = revisions.max_by(&:seq)
end
