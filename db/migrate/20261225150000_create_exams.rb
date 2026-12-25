# D-436: an exam paper («Prove d'esame») is its own content unit with revisions, like a free page: the paper (banco.exam/1) as a whole in one row, the
# reviews of independent sessions beside it. The approval is a decision (approve_exam), what the student did two app events: no other table. All three
# are append-only (triggers).
class CreateExams < ActiveRecord::Migration[8.1]
  def change
    create_table :exams do |t|
      t.string :key, null: false
      t.references :subject, null: false, foreign_key: true
      t.datetime :created_at, null: false
      t.index :key, unique: true
    end

    create_table :exam_revisions do |t|
      t.references :exam, null: false, foreign_key: true, index: false
      t.integer :seq, null: false
      t.references :base_revision, foreign_key: { to_table: :exam_revisions }
      t.text :body_json, null: false
      t.string :body_sha256, null: false
      t.string :rules_version, null: false
      t.text :warnings_json, null: false
      t.references :author_session, foreign_key: { to_table: :agent_sessions }
      t.string :brief_sha256
      t.datetime :created_at, null: false
      t.index %i[exam_id seq], unique: true
      t.check_constraint "length(body_sha256) = 64", name: "exam_revisions_sha256_length"
    end

    create_table :exam_reviews do |t|
      t.references :exam_revision, null: false, foreign_key: true, index: false
      t.references :agent_session, null: false, foreign_key: true
      t.text :answers_json, null: false
      t.text :checklist_json, null: false
      t.text :findings_json, null: false
      t.string :brief_sha256
      t.datetime :created_at, null: false
      t.index %i[exam_revision_id agent_session_id], unique: true
    end

    reversible do |dir|
      dir.up { %i[exams exam_revisions exam_reviews].each { |t| Banco::AppendOnly.install(connection, t) } }
    end
  end
end
