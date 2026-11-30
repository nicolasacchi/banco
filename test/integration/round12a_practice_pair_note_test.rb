require "test_helper"
require_relative "../support/multi_user"
require_relative "../support/student_course_world"

# D-413: the student's practice page tells which pair of a matching was off (D-301), as `lesson grade` and `item grade` do.
class Round12aPracticePairNoteTest < ActionDispatch::IntegrationTest
  include MultiUser
  include StudentCourseWorld

  JSON_HEADERS = { "Content-Type" => "application/json", "Accept" => "application/json" }.freeze
  MATCH = "pair-note-matching".freeze
  LEFT = (1..6).to_h { |n| [ "l#{n}", "r#{n}" ] }.freeze

  setup do
    build_student_world
    item = Item.create!(subject: @subject, key: MATCH, kind: "practice_item")
    body = { schema: "banco.item/1", schema_version: 1, kind: "practice_item", subject: @subject.key, skill: SKILL, component: "matching", level: 1,
             expected_seconds: 60, hints_it: [], error_catalogue: [] }
    revision = ItemRevision.create!(item: item, seq: 1, body_json: JSON.generate(body), file_sessions_json: "{}")
    ItemValidation.create!(item_revision: revision, seq: 1, status: "passed", codes_json: "[]")
    display = { left: (1..6).map { |n| { id: "l#{n}", text: "Sinistra #{n}" } }, right: (1..6).map { |n| { id: "r#{n}", text: "Destra #{n}" } } }
    6.times do |i|
      ItemInstance.create!(item_revision: revision, seed: i + 1, display_json: JSON.generate(display), answer_json: JSON.generate(LEFT), errors_json: "[]", hints_json: "[]",
                           solution_json: JSON.generate(steps: [ { text_it: "Passo." } ], final: "x"), fingerprint: Digest::SHA256.hexdigest("#{MATCH}-#{i}"))
    end
    approve_topic!(make_topic(@lesson_revision, { SKILL => [ revision ] }, course: @course))
  end

  def post_json(path, body = {})
    on(:web, "/today", headers: OFFICIAL, remote_addr: EDGE)
    token = css_select("meta[name=csrf-token]").first&.[]("content")
    on(:web, path, method: :post, headers: OFFICIAL.merge(JSON_HEADERS, "X-CSRF-Token" => token.to_s), params: body.to_json, remote_addr: EDGE)
    response.parsed_body
  end

  def answer_for(serve, chosen)
    map = JSON.parse(PracticeServe.find(serve["serve_id"]).id_map_json.presence || "{}")
    shown = ->(stored) { map.key(stored) || stored }
    raw = chosen.to_h { |l, r| [ shown.(l), shown.(r) ] }
    post_json("/practice/answers", { serve_id: serve["serve_id"], client_attempt_id: SecureRandom.uuid, raw: JSON.generate(raw), source: "button" })
  end

  test "a matching right but for one pair is «Corretto.» and the page's note names the pair" do
    serve = post_json("/practice/serves", { topic: TOPIC, skill: SKILL, item: MATCH })
    reply = answer_for(serve, LEFT.merge("l5" => "r6"))
    assert_equal [ "graded", "correct", "Corretto." ], reply.values_at("status", "outcome", "message_it"), reply.inspect
    assert_equal "Giusto, tranne una coppia: «Sinistra 5» va con «Destra 5», non con «Destra 6».", reply["note_it"]
  end
end
