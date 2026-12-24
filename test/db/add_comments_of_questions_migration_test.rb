require "test_helper"
require_relative "../support/student_course_world"
require Rails.root.join("db/migrate/20261224130000_add_comments_of_questions")

# D-433: each «Non ho capito» of before gets the comment Comments::FromQuestion writes today, once, and a question of the preview gets none.
class AddCommentsOfQuestionsMigrationTest < ActiveSupport::TestCase
  include StudentCourseWorld

  setup { build_student_world }

  def ask(student: @official, **row)
    StudentQuestion.create!(student: student, client_question_id: "q-#{SecureRandom.hex(6)}", topic_revision: @topic_revision, created_at: Time.utc(2026, 11, 25, 9), **row)
  end

  def migrate = ActiveRecord::Migration.suppress_messages { AddCommentsOfQuestions.new.exec_migration(ActiveRecord::Base.connection, :up) }

  # The rows of these comments but the id, and their count.
  def rows = Comment.order(:client_comment_id).map { |c| c.attributes.except("id") }

  test "the comments equal those written with a question, and a second run adds none" do
    serve = make_serve(@official, @topic_revision, @revisions.first.instances.first, skill_key: SKILL)
    questions = [ ask(section: "try", exercise: 2, lesson_revision: @lesson_revision), ask(section: "idea", card: 3, lesson_revision: @lesson_revision, text_it: "Che cosa vuol dire?"),
                  ask(section: "practice", practice_serve: serve, lesson_revision: @lesson_revision), ask(section: "practice", lesson_revision: @lesson_revision), ask(lesson_revision: @lesson_revision),
                  ask(student: @trial, section: "example", card: 2, exercise: 1, lesson_revision: @lesson_revision) ]
    ask(student: practice_student("preview", kind: "preview"))
    written = nil
    Comment.transaction(requires_new: true) do
      questions.each { |q| Comments::FromQuestion.call(q) }
      written = rows
      raise ActiveRecord::Rollback
    end
    2.times { migrate }
    assert_equal 6, Comment.count
    assert_equal written, rows
    assert_equal 6, Comment.all.count(&:waiting_for_teacher?)
  end
end
