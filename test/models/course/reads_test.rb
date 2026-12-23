require "test_helper"
require_relative "../../support/course_rows"

# What a request has read of the course and of the decisions is read once, and is dropped the moment a row it depends on is added (D-428).
class CourseReadsTest < ActiveSupport::TestCase
  include CourseRows

  setup { build_course }

  def send_back!(revision) = Decision.create!(kind: "send_back_item", subject: @subject, payload_json: JSON.generate(item_revision_id: revision.id, reason_code: "other", comment_it: "Da rivedere."),
                                              request_id: SecureRandom.hex(4), teacher_login: "teacher", remote_addr: "127.0.0.1")

  test "a decision is seen by the next question after it" do
    revision = make_practice_item("reads-item", "math.integer-operations", instances: 1)
    assert_not Teacher::SendBacks.sent_back?(revision)
    send_back!(revision)
    assert Teacher::SendBacks.sent_back?(revision)
  end

  # SQLite gives the id of a row that was rolled back to the next one, so the largest id looks the same (a dry run, then the real decision).
  test "what was read before a rollback is forgotten" do
    first, second = Array.new(2) { |i| make_practice_item("reads-item-#{i}", "math.integer-operations", instances: 1) }
    rolled_back = nil
    Decision.transaction(requires_new: true) do
      rolled_back = send_back!(first).id
      assert Teacher::SendBacks.sent_back?(first)
      raise ActiveRecord::Rollback
    end
    assert_equal rolled_back, send_back!(second).id, "the id is used again"
    assert_not Teacher::SendBacks.sent_back?(first)
    assert Teacher::SendBacks.sent_back?(second)
  end

  test "a memo read in a savepoint that is kept goes with the transaction around it" do
    first, second = Array.new(2) { |i| make_practice_item("reads-item-#{i}", "math.integer-operations", instances: 1) }
    Decision.transaction(requires_new: true) do
      send_back!(first)
      Decision.transaction(requires_new: true) { assert Teacher::SendBacks.sent_back?(first) }
      raise ActiveRecord::Rollback
    end
    send_back!(second)
    assert_equal [ false, true ], [ first, second ].map { |revision| Teacher::SendBacks.sent_back?(revision) }
  end

  test "the payloads are shared, so nobody can change them" do
    send_back!(make_practice_item("reads-item", "math.integer-operations", instances: 1))
    assert_raises(FrozenError) { Course::Reads.decisions("send_back_item").sole.payload["comment_it"] = "x" }
  end

  test "a verdict that comes later changes the status of a revision whose status was read before" do
    revision = make_practice_item("reads-item", "math.integer-operations", instances: 1, status: nil)
    missing = revision.id + 1
    assert_equal({ revision.id => "validating", missing => "validating" }, ItemRevision.statuses([ revision.id, missing ]))
    assert_empty ItemRevision.item_ids([ missing ])
    ItemValidation.create!(item_revision: revision, seq: 1, status: "failed", codes_json: "[]")
    ItemValidation.create!(item_revision: revision, seq: 2, status: "passed", codes_json: "[]")
    assert_equal "passed", ItemRevision.statuses([ revision.id ])[revision.id]
  end

  # The base of a delta (D-391) is judged by who wrote what: a file that kept its writer is told apart by its text, and one item alone and many read together
  # must agree.
  test "the authors of a delta are the same for one item and for a set, whether a file changed under the same session or not" do
    author, other, reader = [ "model-a", "model-b", "model-c" ].map { |model| AgentSession.create!(label: "t", role: "author", agent: "test", model: model) }
    items = [ "changed", "kept" ].map do |key|
      item = Item.create!(subject: @subject, key: "reads-#{key}", kind: "practice_item")
      base = revise!(item, author, other, body: "one", generator: "a")
      ItemReview.create!(item_revision: base, agent_session: reader, checklist_json: "[]")
      BlindSolve.create!(item_revision: base, agent_session: reader, answers_json: "[]", results_json: "[]")
      Decision.create!(kind: "approve_topic", subject: @subject, payload_json: JSON.generate(topic: "ripasso.math.x", topic_revision_id: 1, item_revision_ids: [ base.id ]),
                       request_id: SecureRandom.hex(4), teacher_login: "teacher", remote_addr: "127.0.0.1")
      revise!(item, author, other, body: "two", generator: key == "changed" ? "b" : "a")
      item
    end
    alone = items.map { |item| ItemSessions.new(item).model_authors(item.revisions.order(:seq).last) }
    together = ItemSessions.books(items.map(&:id)).values.zip(items).map { |book, item| book.model_authors(item.revisions.order(:seq).last) }
    assert_equal [ [ author, other ], [ author ] ], alone
    assert_equal alone, together
  end

  private

  # +author+ writes item.json, +generator_author+ generator.mjs, in every revision.
  def revise!(item, author, generator_author, body:, generator:)
    seq = item.revisions.count + 1
    ItemRevision.create!(item: item, seq: seq, body_json: JSON.generate(note: body), files_json: JSON.generate("generator.mjs" => generator), author_session: author,
                         file_sessions_json: JSON.generate("item.json" => author.id, "generator.mjs" => generator_author.id))
  end
end
