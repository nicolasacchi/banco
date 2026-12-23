require "test_helper"
require_relative "../support/multi_user"
require_relative "../support/lesson_events_world"

# The events of a free page in the lesson's own ledger (D-290, SPEC B4, B5): page_opened, page_event, page_failed. Append-only, never
# an outcome, never a skill state; refused when malformed.
class PageEventsTest < ActionDispatch::IntegrationTest
  include MultiUser
  include LessonEventsWorld

  JSON_HEADERS = { "Content-Type" => "application/json", "Accept" => "application/json" }.freeze

  setup { build_student_world(approve: true, release: true) }

  def post_events(events)
    on(:web, "/today", headers: OFFICIAL, remote_addr: EDGE)
    token = css_select("meta[name=csrf-token]").first&.[]("content")
    on(:web, "/topics/#{TOPIC}/lesson/events", method: :post, headers: OFFICIAL.merge(JSON_HEADERS, "X-CSRF-Token" => token.to_s), params: { events: events }.to_json, remote_addr: EDGE)
  end

  def cid = "e-" + SecureRandom.hex(8)

  # Errors answered with the status alone, without the page for developers (which reads the parameters itself, and fails on a body it cannot read).
  def as_in_production
    config = Rails.application.env_config
    detailed = config["action_dispatch.show_detailed_exceptions"]
    config["action_dispatch.show_detailed_exceptions"] = false
    yield
  ensure
    config["action_dispatch.show_detailed_exceptions"] = detailed
  end

  test "page_opened is stored once per card per ten minutes with its block" do
    post_events([ { kind: "page_opened", card: 2, block: 1, client_event_id: cid } ])
    assert_response :success
    post_events([ { kind: "page_opened", card: 2, block: 1, client_event_id: cid } ])
    assert_response :success
    events = LessonEvent.where(kind: "page_opened")
    assert_equal 1, events.count
    assert_equal({ "block" => 1 }, events.first.payload)
  end

  test "page_event keeps the kind the page named and its small data; every one is kept" do
    post_events([ { kind: "page_event", card: 2, block: 1, page_event: "interacted", data: { slope: 1.5 }, client_event_id: cid },
                  { kind: "page_event", card: 2, block: 1, page_event: "done", data: {}, client_event_id: cid } ])
    assert_response :success
    assert_equal [ { "block" => 1, "kind" => "interacted", "data" => { "slope" => 1.5 } }, { "block" => 1, "kind" => "done", "data" => {} } ], LessonEvent.where(kind: "page_event").order(:id).map(&:payload)
  end

  test "page_failed records the limit that tripped" do
    post_events([ { kind: "page_failed", card: 2, block: 1, limit: "ready", client_event_id: cid } ])
    assert_response :success
    assert_equal({ "block" => 1, "limit" => "ready" }, LessonEvent.find_by(kind: "page_failed").payload)
  end

  test "a malformed page event is refused as a whole and stores nothing" do
    bad = [
      { kind: "page_event", card: 2, block: 1, page_event: "won", client_event_id: cid },
      { kind: "page_event", card: 2, block: 1, page_event: "done", data: { text: "x" * 1100 }, client_event_id: cid },
      { kind: "page_event", card: 2, page_event: "done", client_event_id: cid },
      { kind: "page_event", card: 2, block: 99, page_event: "done", client_event_id: cid },
      { kind: "page_failed", card: 2, block: 1, limit: "whenever", client_event_id: cid },
      { kind: "page_opened", card: 999, block: 1, client_event_id: cid },
      { kind: "page_solved", card: 2, block: 1, client_event_id: cid }
    ]
    bad.each do |event|
      post_events([ event ])
      assert_response :unprocessable_entity, event.inspect
    end
    assert_equal 0, LessonEvent.where(kind: %w[page_opened page_event page_failed]).count
  end

  # The page's queue (lesson/events.js) sends a refused batch again one event at a time: what the server answers decides which events are lost.
  test "one bad event refuses its batch with an answer that is final, and the good one beside it is taken when it comes alone" do
    opened = { kind: "page_opened", card: 2, block: 1, client_event_id: cid }
    done = ->(data) { { kind: "page_event", card: 2, block: 1, page_event: "done", data: data, client_event_id: cid } }
    post_events([ opened, done.({ text: "è" * 600 }) ])
    assert_response :unprocessable_entity, "600 letters are over 1 KB in bytes"
    post_events([ opened, done.({ text: "è" * 500 }) ])
    assert_response :success
    # a body the server cannot read (the guard of the page keeps it away, sent here all the same): 400 as in production, never a 5xx, which would be sent for ever
    deep = 120.times.reduce("1") { |inner, _| %({"a":#{inner}}) }
    [ deep, '{"text":"a\\ud83d"}' ].each do |data|
      raw = %({"events":[#{opened.merge(client_event_id: cid).to_json},{"kind":"page_event","card":2,"block":1,"page_event":"done","data":#{data},"client_event_id":"#{cid}"}]})
      as_in_production { on(:web, "/topics/#{TOPIC}/lesson/events", method: :post, headers: OFFICIAL.merge(JSON_HEADERS), params: raw, remote_addr: EDGE) }
      assert_response :bad_request, data.first(40)
    end
    assert_equal %w[page_opened page_event], LessonEvent.order(:id).pluck(:kind)
  end

  test "no read model of the skill states names these kinds" do
    sources = Dir[Rails.root.join("app/models/{practice,diagnosis,course}/**/*.rb").to_s, Rails.root.join("lib/{practice,diagnosis}/**/*.rb").to_s]
    assert_empty sources.select { |f| File.read(f).match?(/page_opened|page_event|page_failed/) }
  end
end
