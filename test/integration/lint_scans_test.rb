require "test_helper"
require "rake"
require_relative "../support/decision_world"
require_relative "../support/topic_world"
require_relative "../support/validation_fixtures"
require_relative "../support/lesson2_fixtures"

# D-416: the read-only scans of the approved content (banco:lint:copyable, banco:lint:shuffled_positions) and the line on the teacher's topic page for
# W-CHECK-ANSWER-IN-CARD. They write nothing: the ledger has the same rows after a scan.
class LintScansTest < ActionDispatch::IntegrationTest
  include DecisionWorld
  include TopicWorld
  include ValidationFixtures

  KEY = "il fiume più lungo d'Italia"

  setup do
    build_decision_world
    build_topic_world
  end

  def lesson2_body(card_text)
    { schema: "banco.lesson/2", schema_version: 2, kind: "ripasso", subject: "math", title_it: "Lezione di prova", skills: [ "math.number" ], uses: [], refs: [], scope: "studied", minutes: 30, calculator: false,
      cards: [ { n: 1, title_it: "Il Po", role: "idea", blocks: [ { n: 1, type: "text", text_it: card_text },
                                                              { n: 2, type: "check", component: "normalized_text", prompt_it: "Scrivi.", answer: KEY } ] } ] }
  end

  def approve!(topic)
    Decision.create!(kind: "approve_topic", subject: @subject, request_id: SecureRandom.uuid, teacher_login: "owner", remote_addr: DecisionWorld::EDGE,
                     payload_json: { topic_revision_id: topic.id, topic: topic.lesson.key, seq: topic.seq }.to_json)
  end

  def lesson_revision!(body:, source: "x", warnings: [])
    lesson = @lesson_revision.lesson
    LessonRevision.create!(lesson: lesson, seq: lesson.revisions.maximum(:seq) + 1, source_md: source, source_sha256: Digest::SHA256.hexdigest(source + body.to_json),
                           body_json: JSON.generate(body), rules_version: Validation::Rules.version.to_s, warnings_json: JSON.generate(warnings))
  end

  test "copyable lists the checks of the approved lesson that would carry the warning, and writes nothing" do
    revision = lesson_revision!(body: lesson2_body("Il Po è #{KEY}."))
    approve!(make_topic(revision, { "math.number" => @topic_items }))
    rows = [ Decision, LessonRevision, TopicRevision, ItemRevision, ItemValidation ].map(&:count)
    hits = Lint::Scan.copyable
    assert_equal 1, hits.size
    assert_equal [ TOPIC_KEY, "lesson", "card 1, block 2", "normalized_text" ], hits.first.values_at(:topic, :kind, :place, :component)
    assert_equal [], Lint::Scan.copyable(subject: "other")
    assert_equal rows, [ Decision, LessonRevision, TopicRevision, ItemRevision, ItemValidation ].map(&:count)
  end

  test "a topic that was never approved, or whose lesson is a lesson/1, has nothing to say" do
    make_topic(lesson_revision!(body: lesson2_body("Il Po è #{KEY}.")), { "math.number" => @topic_items })
    assert_empty Lint::Scan.copyable
    approve!(@topic)
    assert_empty Lint::Scan.copyable
  end

  test "the topic page lists the checks that carry the warning in the current lesson revision" do
    warning = { code: "W-CHECK-ANSWER-IN-CARD", severity: "warning", field: "/cards/2/blocks/1/answer", detail: { key: KEY } }
    revision = lesson_revision!(body: lesson2_body("Niente."), warnings: [ warning, { code: "W-OTHER", field: "/cards/0" } ])
    make_topic(revision, { "math.number" => @topic_items })
    open_topic_page!(headers: DecisionWorld::TEACHER)
    assert_response :success
    assert_select "#copyable-checks[data-copyable='1']", /Domande che si risolvono copiando dalla scheda: scheda 3, blocco 2\./
  end

  test "the topic page says nothing when the revision has no such warning" do
    open_topic_page!(headers: DecisionWorld::TEACHER)
    assert_select "#copyable-checks", 0
  end

  test "shuffled_positions finds a position word in an approved item's stored instances and in its catalogue, and writes nothing" do
    item = choice_item
    item["instances"].first["solution"]["steps"] = [ { "text_it" => "Prendi la seconda opzione, che è giusta." } ]
    item["error_catalogue"].first["message_it"] = "Hai scelto la prima opzione: rifai il conto."
    item["kind"] = "practice_item"
    record = Item.create!(subject: @subject, key: "pos-item-1", kind: "practice_item")
    revision = ItemRevision.create!(item: record, seq: 1, body_json: JSON.generate(item.except("instances")), file_sessions_json: "{}")
    item["instances"].each_with_index do |inst, i|
      ItemInstance.create!(item_revision: revision, seed: i + 1, display_json: JSON.generate(inst["display"]), answer_json: JSON.generate(inst["answer"]), errors_json: JSON.generate(inst["errors"]),
                           solution_json: JSON.generate(inst["solution"]), fingerprint: Digest::SHA256.hexdigest("pos-#{i}"))
    end
    approve!(make_topic(@lesson_revision, { "math.number" => [ revision ] }))
    before = [ Decision, ItemRevision, ItemInstance, ItemValidation, LessonRevision ].map(&:count)
    hits = Lint::Scan.shuffled_positions.select { |h| h[:kind] == "item" }
    assert_equal [ "/error_catalogue/0/message_it", "/instances/0/solution/steps/0/text_it" ], hits.map { |h| h[:field] }.sort
    assert(hits.all? { |h| h[:ref] == "pos-item-1 r1" && h[:topic] == TOPIC_KEY })
    assert_equal before, [ Decision, ItemRevision, ItemInstance, ItemValidation, LessonRevision ].map(&:count)
  end

  test "shuffled_positions checks the approved lesson again from its source" do
    source = Lesson2Fixtures.read("base.md").sub("explain_it: 'Con $x = 2$: $2 \\cdot 2 + 3 = 7$. I piatti sono uguali.'", "explain_it: 'La seconda opzione è giusta.'")
    refute_equal Lesson2Fixtures.read("base.md"), source
    approve!(make_topic(lesson_revision!(body: lesson2_body("x"), source: source), { "math.number" => @topic_items }))
    hits = Lint::Scan.shuffled_positions.select { |h| h[:kind] == "lesson" }
    assert_equal 1, hits.size
    assert_equal "card 1, block 3", hits.first[:place]
    assert_match(/explain_it/, hits.first[:field])
  end

  test "shuffled_positions reports each subject before it reads it, and the task prints that on stderr (D-418)" do
    approve!(make_topic(@lesson_revision, { "math.number" => @topic_items }))
    seen = []
    Lint::Scan.shuffled_positions(progress: ->(subject, topics) { seen << [ subject, topics ] })
    assert_equal [ [ "math", 1 ] ], seen
    Rails.application.load_tasks unless Rake::Task.task_defined?("banco:lint:shuffled_positions")
    _, err = capture_io { Rake::Task["banco:lint:shuffled_positions"].reenable; Rake::Task["banco:lint:shuffled_positions"].invoke }
    assert_match(/^shuffled_positions: math \(1 approved topic\(s\)\)$/, err)
  end

  test "the rake tasks print the hits and take SUBJECT" do
    Rails.application.load_tasks unless Rake::Task.task_defined?("banco:lint:copyable")
    approve!(make_topic(lesson_revision!(body: lesson2_body("Il Po è #{KEY}.")), { "math.number" => @topic_items }))
    out, err = capture_io { Rake::Task["banco:lint:copyable"].reenable; Rake::Task["banco:lint:copyable"].invoke }
    assert_includes out, "#{TOPIC_KEY}\n  lesson #{@lesson_revision.lesson.key} r"
    assert_match(/1 check\(s\) answerable by copying from the card in 1 approved topic/, err)
    assert_match(/printed in a text of the card «Il Po»/, out)
    assert_no_match(/of the card of the card/, out)
    with_env("SUBJECT" => "geography") do
      out, = capture_io { Rake::Task["banco:lint:copyable"].reenable; Rake::Task["banco:lint:copyable"].invoke }
      assert_empty out
    end
  end
end
