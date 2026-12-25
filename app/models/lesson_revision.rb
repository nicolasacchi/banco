class LessonRevision < ApplicationRecord
  include Searchable

  belongs_to :lesson
  belongs_to :base_revision, class_name: "LessonRevision", optional: true
  belongs_to :author_session, class_name: "AgentSession", optional: true
  has_many :reviews, class_name: "LessonReview"

  # The reviews that count (D-316): the session ran on another TRUE model than every author of the lesson.
  def counting_reviews = Providers.counting(reviews.includes(agent_session: :corrections), lesson, revision: self)

  # The reviews whose findings the gate reads (Providers.weighed).
  def weighed_reviews = Providers.weighed(reviews, counting_reviews)

  # The newest revision of each lesson.
  scope :newest, -> { where("lesson_revisions.seq = (SELECT MAX(newer.seq) FROM lesson_revisions newer WHERE newer.lesson_id = lesson_revisions.lesson_id)") }

  def body = JSON.parse(body_json)
  def warnings = JSON.parse(warnings_json)

  def lesson2? = body["schema"] == "banco.lesson/2"

  # The exercise n of Prova tu, in either format (banco.lesson/1: body.exercises; banco.lesson/2: the exercises of the try block).
  def exercise(n)
    list = lesson2? ? body["cards"].flat_map { |c| c["blocks"] }.select { |b| b["type"] == "try" }.flat_map { |b| b["exercises"] } : Array(body["exercises"])
    list.find { |e| e["n"] == n }
  end
end
