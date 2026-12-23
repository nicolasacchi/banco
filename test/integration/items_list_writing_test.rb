require "test_helper"
require_relative "../support/writing_world"
require_relative "../support/public_api_tokens"

# D-411 point 16: `banco items list --kind writing` lists the writing tasks (a short_answer with a word range), and only those; the other kinds keep their meaning.
class ItemsListWritingTest < ActionDispatch::IntegrationTest
  include WritingWorld
  include PublicApiTokens

  setup do
    build_writing_world
    @token = ApiToken.issue!(role: "agent_claude", label: "items list writing")
    # A short answer with no word range is a rubric-graded diagnosis item, not a writing task.
    plain = Item.create!(subject: @subject, key: "math-short-plain", kind: "short_answer")
    body = { schema: "banco.item/1", schema_version: 1, kind: "short_answer", subject: @subject.key, skill: SKILL, component: "short_answer", prompt: { stem_it: "Spiega in una riga." },
             rubric: { points: [ { id: "a", weight: 1, expected_it: "Spiega." } ], threshold: 0.6, model_answer_it: "Una riga." } }
    ItemRevision.create!(item: plain, seq: 1, body_json: JSON.generate(body), file_sessions_json: "{}")
  end

  def rows(query)
    on(:api, "/api/v1/items?#{query}", headers: { "Authorization" => "Bearer #{@token}" })
    assert_response :success
    response.parsed_body["rows"]
  end

  test "kind=writing returns the writing task and not the short answer without a word range" do
    got = rows("subject=math&kind=writing")
    assert_equal [ TASK_KEY ], got.map { |r| r["item"] }.uniq
    assert_equal [ "short_answer", "math" ], got.first.values_at("kind", "subject")
    assert_equal [ true ], got.map { |r| r["current"] }
    assert_equal [ TASK_KEY ], rows("kind=writing&current=1").map { |r| r["item"] }
  end

  test "the writing task is still a diagnosis-kind row, and no practice one" do
    assert_includes rows("subject=math&kind=diagnosis").map { |r| r["item"] }, TASK_KEY
    assert_includes rows("subject=math&kind=diagnosis").map { |r| r["item"] }, "math-short-plain"
    assert_not_includes rows("subject=math&kind=practice").map { |r| r["item"] }, TASK_KEY
  end
end
