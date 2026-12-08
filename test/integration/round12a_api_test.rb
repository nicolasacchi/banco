require "test_helper"
require_relative "../support/public_api_tokens"

# Round 12a (D-413), the API side.
class Round12aApiTest < ActionDispatch::IntegrationTest
  include PublicApiTokens

  setup do
    @subject = Subject.create!(key: "history", name_it: "Storia", position: 1)
    @agent = issue_token("agent_claude")
  end

  def matching_item(key)
    item = Item.create!(subject: @subject, key: key, kind: "practice_item")
    body = { schema: "banco.item/1", schema_version: 1, kind: "practice_item", subject: "history", skill: "history.dates", component: "matching", level: 1, expected_seconds: 60,
             prompt: { stem_it: "Abbina." }, error_catalogue: [] }
    revision = ItemRevision.create!(item: item, seq: 1, body_json: JSON.generate(body), file_sessions_json: "{}")
    ItemValidation.create!(item_revision: revision, seq: 1, status: "passed", codes_json: "[]")
    display = { left: [ { id: "l1", text: "Cesare" }, { id: "l2", text: "Augusto" }, { id: "l3", text: "Nerone" }, { id: "l4", text: "Traiano" } ],
                right: [ { id: "r1", text: "dittatore" }, { id: "r2", text: "primo imperatore" }, { id: "r3", text: "incendio" }, { id: "r4", text: "Dacia" } ] }
    ItemInstance.create!(item_revision: revision, seed: 1, display_json: JSON.generate(display), answer_json: JSON.generate("l1" => "r1", "l2" => "r2", "l3" => "r3", "l4" => "r4"),
                         errors_json: "[]", fingerprint: Digest::SHA256.hexdigest(key))
    revision
  end

  test "item grade names the off pair of a matching that is right but for one, as lesson grade and the page do" do
    revision = matching_item("pair-note-1")
    api_as(@agent, "/api/v1/item-revisions/#{revision.id}/grade", method: :post,
                  body: { answers: [ { instance: 1, answer: { "l1" => "r1", "l2" => "r2", "l3" => "r3", "l4" => "r1" } } ] })
    assert_response :ok, json.inspect
    record_example "item grade", "pair-note"
    result = json["results"].first
    pair = "Giusto, tranne una coppia: «Traiano» va con «Dacia», non con «dittatore»."
    assert_equal [ "nearly_correct", "Corretto. #{pair}" ], result.values_at("verdict", "message_it"), "the message ends with the line (D-418): a reviewer who prints it alone sees the pair"
    assert_equal pair, result["pair_note_it"]
    assert_equal pair, result["note_it"], "the page's own note, the same line"

    api_as(@agent, "/api/v1/item-revisions/#{revision.id}/grade", method: :post,
                  body: { answers: [ { instance: 1, answer: { "l1" => "r1", "l2" => "r2", "l3" => "r3", "l4" => "r4" } }, { instance: 1, answer: { "l1" => "r2", "l2" => "r1", "l3" => "r3", "l4" => "r4" } } ] })
    json["results"].each { |r| assert_not r.key?("pair_note_it"), "only a nearly correct answer has the line: #{r.inspect}" }
  end
end
