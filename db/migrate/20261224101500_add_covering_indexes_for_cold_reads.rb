# D-430: the pages open from a cold disk. The rows of the ledger lie where they were written, one page of the file here and one there, and the long texts
# (an exercise's files, a lesson) fill most of it: a list that needs two short fields of a row paid a seek for the row and the whole text on the way. These
# indexes hold what the lists ask, side by side, so SQLite never opens the row. Nothing is derived by the app and nothing can go stale: they are indexes.
#
# The three `facts` indexes hold expressions on a JSON column. Their SQL is the FACTS_SQL of ItemRevision, ItemInstance and TopicRevision as it is today, written
# out here because a migration does not follow the code; test/models/cold_reads_test.rb fails when the two no longer agree.
class AddCoveringIndexesForColdReads < ActiveRecord::Migration[8.1]
  def change
    add_index :decisions, %i[kind id subject_id student_id created_at payload_json], name: "index_decisions_on_kind_with_payload"
    add_index :item_revisions, "id, item_id, json_extract(body_json, '$.kind', '$.component', '$.skill', '$.accent_policy', '$.form', '$.form_skill', '$.expected_seconds')",
              name: "index_item_revisions_on_facts"
    add_index :item_revisions, %i[item_id seq author_session_id file_sessions_json], name: "index_item_revisions_on_item_with_sessions"
    add_index :item_instances, "id, item_revision_id, fingerprint, json_array_length(display_json, '$.elements'), json_array_length(display_json, '$.left'), json_array_length(hints_json, '$.hints_en'), json_array_length(hints_json, '$.hints_es'), json_array_length(hints_json, '$.hints_it'), json_array_length(hints_json)",
              name: "index_item_instances_on_facts"
    add_index :item_validations, %i[item_revision_id seq status codes_json rules_version], name: "index_item_validations_on_verdict"
    add_index :topic_revisions, "id, lesson_id, seq, course_revision_id, lesson_revision_id, json_extract(body_json, '$.practice[0].skill', '$.practice[1].skill', '$.practice[2].skill', '$.practice[3].skill', '$.practice[4].skill')",
              name: "index_topic_revisions_on_facts"
    add_index :lesson_revisions, %i[lesson_id seq author_session_id], name: "index_lesson_revisions_on_lesson_with_session"
    add_index :item_reviews, %i[item_revision_id agent_session_id]
    add_index :blind_solves, %i[item_revision_id agent_session_id]
    add_index :review_findings, %i[item_revision_id severity], name: "index_review_findings_on_item_revision_id_and_severity"
    add_index :app_events, :kind
  end
end
