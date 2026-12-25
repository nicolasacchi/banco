# D-437: one drawing of an exam paper in the server's Chrome: what the paper says aloud (segments_json, the clips of «Ascolta» are made from it), the findings
# and the pictures (files by content, as the lesson shots). Append-only; an aid for the reviewer and the teacher, no gate reads it.
class CreateExamRenders < ActiveRecord::Migration[8.1]
  def change
    create_table :exam_renders do |t|
      t.references :exam_revision, null: false, foreign_key: true
      t.string :status, null: false
      t.string :rules_version, null: false
      t.string :harness_version, null: false
      t.string :chrome_version
      t.integer :attempt
      t.text :result_json, null: false
      t.text :shots_json, null: false
      t.text :segments_json
      t.datetime :created_at, null: false
      t.check_constraint "status IN ('passed','failed','error')", name: "exam_renders_status"
    end

    reversible { |dir| dir.up { Banco::AppendOnly.install(connection, :exam_renders) } }
  end
end
