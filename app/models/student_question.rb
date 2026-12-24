# "Non ho capito": where the student pressed it, and a short line. No model answers the student: the teacher does, on its comment (Comments::FromQuestion).
class StudentQuestion < ApplicationRecord
  SECTIONS = %w[why idea example mistakes try solutions book summary practice].freeze

  belongs_to :student
  belongs_to :topic_revision, optional: true
  belongs_to :lesson_revision, optional: true
  belongs_to :practice_serve, optional: true
end
