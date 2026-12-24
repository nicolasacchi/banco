# D-433: a «Non ho capito» is a comment the teacher answers. The questions asked before had no answer and nobody counted them: each gets the comment that
# Comments::FromQuestion writes today, dated as the question. Both tables are append-only and stay so: rows are added, none is changed. Idempotent by
# `client_comment_id` («question-N»). The SQL is the rule of Comments::FromQuestion as it is today: a migration does not follow the code.
class AddCommentsOfQuestions < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL.squish
      INSERT INTO comments (client_comment_id, student_id, trial, reason, text_it, subject_id, topic_revision_id, created_at, page_kind, page_path,
                            practice_serve_id, item_instance_id, item_revision_id, lesson_revision_id, card, anchor)
      SELECT 'question-' || q.id, q.student_id, s.key <> 'student', 'not_understood', q.text_it, l.subject_id, q.topic_revision_id, q.created_at, q.page_kind,
             '/topics/' || l.key || CASE q.page_kind WHEN 'practice' THEN '/practice/' || ps.skill_key WHEN 'lesson' THEN '/lesson' ELSE '' END,
             ps.id, ps.item_instance_id, i.item_revision_id,
             CASE q.page_kind WHEN 'lesson' THEN q.lesson_revision_id END, CASE q.page_kind WHEN 'lesson' THEN q.card END,
             CASE q.page_kind WHEN 'lesson' THEN NULLIF(trim(coalesce('card:' || q.card, '') || coalesce('/try_exercise:' || q.exercise, ''), '/'), '') END
      FROM (SELECT *, CASE WHEN practice_serve_id IS NOT NULL THEN 'practice'
                           WHEN lesson_revision_id IS NOT NULL AND section <> 'practice' THEN 'lesson' ELSE 'topic' END AS page_kind
            FROM student_questions) q
      JOIN students s ON s.id = q.student_id AND s.kind = 'student'
      JOIN topic_revisions t ON t.id = q.topic_revision_id
      JOIN lessons l ON l.id = t.lesson_id
      LEFT JOIN practice_serves ps ON ps.id = q.practice_serve_id
      LEFT JOIN item_instances i ON i.id = ps.item_instance_id
      WHERE NOT EXISTS (SELECT 1 FROM comments c WHERE c.client_comment_id = 'question-' || q.id)
      ORDER BY q.id
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "comments is append-only: a comment is never deleted"
  end
end
