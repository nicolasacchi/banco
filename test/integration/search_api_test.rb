require "test_helper"
require_relative "../support/search_world"
require_relative "../support/public_api_tokens"

# The agents' search over the API (D-299): content and references, drafts included; never anything a student typed, except for a teacher
# token that asks for kind=student_answer (D-346).
class SearchApiTest < ActionDispatch::IntegrationTest
  include SearchWorld
  include PublicApiTokens

  ROW_KEYS = %w[kind subject key revision_id status title snippet score ref].freeze

  setup do
    build_search_world
    add_draft_revision!
    add_orphan_lesson!
    add_answers!(@official, ANSWER_WORD, refused: REFUSED_WORD)
    add_answers!(@trial_student, TRIAL_ANSWER_WORD)
    add_diagnosis_answer!(@official, DIAGNOSIS_ANSWER_WORD)
    rebuild_search!
    @token = ApiToken.issue!(role: "agent_claude", label: "search test")
  end

  def api(query, extra = {})
    on(:api, "/api/v1/search?#{{ q: query }.merge(extra).to_query}", headers: { "Authorization" => "Bearer #{@token}" })
    response
  end

  def json = response.parsed_body

  test "the answer has the documented shape" do
    api("equazione")
    assert_response :success
    assert_equal %w[indexed query results semantic], json.keys.sort
    assert_equal false, json["semantic"]
    assert_equal "equazione", json["query"]
    assert_predicate json["results"], :any?
    json["results"].each { |row| assert_equal ROW_KEYS.sort, row.keys.sort }
    assert_equal "topic:#{TOPIC}", json["results"].find { |r| r["kind"] == "topic" }["ref"]
    ContractExamples.record(self, "search", "results", request: request, response: response)
  end

  test "drafts, orphans, entry-test items and hints are found" do
    [ DRAFT_WORD, ORPHAN_WORD, DIAGNOSIS_WORD, LEAKS[:hint] ].each do |word|
      api(word)
      assert_predicate json["results"], :any?, word
    end
  end

  test "nothing a student typed is a result, by any word or kind" do
    [ ANSWER_WORD, TRIAL_ANSWER_WORD, REFUSED_WORD, DIAGNOSIS_ANSWER_WORD ].each do |word|
      api(word)
      assert_response :success
      assert_empty json["results"], word
      assert_not_includes response.body, "student_answer"
    end
  end

  test "the kind student_answer does not exist for agents" do
    api(ANSWER_WORD, kind: "student_answer")
    assert_response :not_found
    assert_equal "E-NOT-FOUND", json["code"]
    assert_equal "kind", json["field"]
    api(ANSWER_WORD, kind: "lesson_card,student_answer")
    assert_response :not_found
    api(ANSWER_WORD, student: "student", tab: "answers")
    assert_empty json["results"]
  end

  def search_as(token, query, extra = {})
    api_as(token, "/api/v1/search?#{{ q: query }.merge(extra).to_query}")
    response
  end

  # ---- the teacher bot reads the student's answers (D-346) ----

  test "a teacher token finds the student's answers with kind=student_answer; bot_read and every other token still get E-NOT-FOUND for that kind" do
    [ issue_token("bot_read"), issue_token("ci"), issue_token("agent_omp"), @token ].each do |token|
      search_as(token, ANSWER_WORD, kind: "student_answer")
      assert_response :not_found
      assert_equal [ "E-NOT-FOUND", "kind" ], json.values_at("code", "field")
      search_as(token, ANSWER_WORD, kind: "lesson_card,student_answer")
      assert_response :not_found
      search_as(token, ANSWER_WORD, kind: "student_answer", student: "student")
      assert_response :not_found
      assert_not_includes response.body, ANSWER_WORD
    end
    assert_not_includes Search::Scope::Agent.new.kinds, "student_answer"
    assert_includes Search::Scope::Agent.new(answers_for: "student").kinds, "student_answer"
    assert_not Search::Scope::Agent.new(answers_for: "student").semantic?, "no student text goes to the model"
  end

  test "the teacher's answers are the teacher console's: one student, practice tries, entry-test answers and refused texts, with the attempt to open" do
    teacher = issue_token("teacher")
    search_as(teacher, ANSWER_WORD, kind: "student_answer")
    assert_response :success
    row = json["results"].sole
    assert_equal (ROW_KEYS + %w[student at attempt]).sort, row.keys.sort
    assert_equal [ "student_answer", "student" ], row.values_at("kind", "student")
    assert_equal "practice-#{PracticeAttempt.find_by!(raw: ANSWER_WORD).id}", row["attempt"]
    assert_equal "student_answer:#{row['key']}#p#{PracticeAttempt.find_by!(raw: ANSWER_WORD).id}", row["ref"]
    assert_includes row["snippet"], ANSWER_WORD
    search_as(teacher, DIAGNOSIS_ANSWER_WORD, kind: "student_answer")
    assert_equal "diagnosis-#{Attempt.find_by!(raw: DIAGNOSIS_ANSWER_WORD).id}", json["results"].sole["attempt"]
    search_as(teacher, REFUSED_WORD, kind: "student_answer")
    assert_nil json["results"].sole["attempt"], "a refused text is no attempt"
    search_as(teacher, TRIAL_ANSWER_WORD, kind: "student_answer")
    assert_empty json["results"], "the official student's answers by default"
    search_as(teacher, TRIAL_ANSWER_WORD, kind: "student_answer", student: "prova-1")
    assert_equal "prova-1", json["results"].sole["student"]
    search_as(teacher, ANSWER_WORD, kind: "student_answer", student: "prova-1")
    assert_empty json["results"]
    search_as(teacher, ANSWER_WORD, kind: "student_answer", student: "nobody")
    assert_response :not_found
    assert_equal "student", json["field"]
  end

  test "a teacher token's search without kind=student_answer is the content search: no answer is mixed in" do
    teacher = issue_token("teacher")
    [ ANSWER_WORD, TRIAL_ANSWER_WORD, REFUSED_WORD, DIAGNOSIS_ANSWER_WORD ].each do |word|
      search_as(teacher, word)
      assert_response :success
      assert_empty json["results"], word
    end
    search_as(teacher, "equazione")
    assert_predicate json["results"], :any?
    json["results"].each { |r| assert_equal ROW_KEYS.sort, r.keys.sort }
    search_as(teacher, ANSWER_WORD, kind: "lesson_card,student_answer")
    assert_equal [ "student_answer" ], json["results"].map { |r| r["kind"] }.uniq
    search_as(teacher, "equazione", kind: "bogus")
    assert_response :not_found
    assert_includes json["message"], "student_answer"
  end

  test "no answer key and no solution is a result, and no row carries a body" do
    [ LEAKS[:key], LEAKS[:solution], "27182", "31415" ].each do |word|
      api(word)
      assert_empty json["results"], word
    end
    api("radice quadrata")
    assert_not_includes response.body, LEAKS[:key]
    json["results"].each { |row| assert_not row.key?("body") }
  end

  test "filters and limits, a missing query and an unknown subject" do
    api("equazione", kind: "topic")
    assert_equal [ "topic" ], json["results"].map { |r| r["kind"] }.uniq
    api("equazione", limit: 2)
    assert_operator json["results"].size, :<=, 2
    api("equazione", subject: "math")
    assert_predicate json["results"], :any?
    api("equazione", subject: "nonsense")
    assert_response :not_found
    api("")
    assert_response :unprocessable_entity
    assert_equal "E-FILES", json["code"]
  end

  test "the exact key comes first" do
    api(SKILL)
    assert_equal "skill", json["results"].first["kind"]
    api("leaky-item-1")
    assert_equal "item", json["results"].first["kind"]
  end

  test "reference texts are found by article for citing" do
    ReferenceText.create!(key: "costituzione-test", title: "Costituzione", source_url: "https://example.org/c", sha256: "9" * 64,
                          body: "Art. 1\nL'Italia è una Repubblica democratica, fondata sul lavoro.\n\nArt. 2\nLa Repubblica riconosce e garantisce i diritti inviolabili.\n")
    Search::Indexer.reindex(%w[references])
    api("repubblica democratica", kind: "reference_article")
    assert_equal "reference_article:costituzione-test#art-1", json["results"].first["ref"]
    api("diritti inviolabili", kind: "reference_article")
    assert_equal "reference_article:costituzione-test#art-2", json["results"].first["ref"]
  end

  test "a token is needed and the search is in the contract" do
    on(:api, "/api/v1/search?q=equazione")
    assert_response :unauthorized
    on(:api, "/api/v1/schema", headers: { "Authorization" => "Bearer #{@token}" })
    assert_includes response.parsed_body["commands"].map { |c| c["name"] }, "search"
  end

  test "the web listener has no api search" do
    on(:web, "/api/v1/search?q=equazione", headers: { "Authorization" => "Bearer #{@token}" })
    assert_response :not_found
  end

  # ---- semantic ranking and "Simili" (D-300) ----------------------------------------------------

  def with_stub(&block)
    Search::Embedder.using(Search::Embedder::Stub.new) do
      Search::Indexer.embed!
      block.call
    end
  end

  test "with an embedder the answer says semantic true; the answers of students are in no vector" do
    with_stub do
      api("equazione")
      assert_response :success
      assert_equal true, json["semantic"]
      assert_equal 0, Search::Index.rows("SELECT COUNT(*) FROM search_vectors v JOIN search_documents d ON d.id = v.doc_id WHERE d.kind = 'student_answer' OR d.audience = 'teacher'").dig(0, 0)
      assert_operator Search::Vectors.status[:missing], :==, 0
      [ ANSWER_WORD, TRIAL_ANSWER_WORD, REFUSED_WORD, DIAGNOSIS_ANSWER_WORD ].each do |word|
        api(word)
        assert_empty json["results"], word
        api("risposta #{word}")
        assert_not_includes response.body, "student_answer"
        assert_not_includes json["results"].to_json, word
      end
    end
  end

  test "without an embedder, or with the service down, the same question is answered lexically" do
    with_stub do
      api("equazione")
      assert_equal true, json["semantic"]
    end
    api("equazione")
    assert_equal false, json["semantic"]
    assert_predicate json["results"], :any?
    down = Search::Embedder::Stub.new
    down.define_singleton_method(:embed_query) { |_| raise Search::Embedder::Unavailable, "down" }
    Search::Embedder.using(down) do
      api("equazione")
      assert_response :success
      assert_equal false, json["semantic"]
      assert_predicate json["results"], :any?
    end
  end

  test "like gives the neighbours of an item, without the item, and labels its other documents" do
    with_stub do
      api_like("demo-item-1")
      assert_response :success
      assert_equal %w[indexed like query results semantic], json.keys.sort
      assert_equal true, json["semantic"]
      assert_equal "item:demo-item-1", json["like"]
      assert_predicate json["results"], :any?
      assert_not_includes json["results"].map { |r| r["ref"] }, "item:demo-item-1"
      json["results"].each { |row| assert_equal (ROW_KEYS + %w[same_object]).sort, row.keys.sort }
      assert(json["results"].any? { |r| r["same_object"] }, "the instances of the item itself are shown, and labelled")
      assert(json["results"].any? { |r| r["key"] == "demo-item-2" && !r["same_object"] }, "the other item is a neighbour, not the same object")
      api_like("demo-item-1", limit: 1)
      assert_equal [ "demo-item-2" ], json["results"].map { |r| r["key"] }
      ContractExamples.record(self, "search", "like", request: request, response: response)
    end
  end

  test "like takes a ref, a kind and a subject, and refuses what it cannot answer" do
    with_stub do
      api_like("practice_item:demo-item-1")
      assert_response :success
      api_like("demo-item-1", kind: "item")
      assert_equal [ "item" ], json["results"].map { |r| r["kind"] }.uniq
      api_like("demo-item-1", subject: "nosuchsubject")
      assert_response :not_found
      api_like("demo-item-1", subject: "math")
      assert_predicate json["results"], :any?
      api_like("no-such-key")
      assert_response :not_found
      assert_equal "like", json["field"]
      api_like("demo-item-1", kind: "student_answer")
      assert_response :not_found
      assert_equal "kind", json["field"]
      api_like(ANSWER_WORD)
      assert_response :not_found
    end
    api_like("demo-item-1")
    assert_response :not_found
    assert_equal "E-NOT-FOUND", json["code"]
    assert_equal "like", json["field"]
  end

  test "like says so when the object has no vector yet" do
    Search::Embedder.using(Search::Embedder::Stub.new) do
      api_like("demo-item-1")
      assert_response :success
      assert_equal false, json["semantic"]
      assert_empty json["results"]
      assert_match(/no vectors/, json["note"])
    end
  end

  # D-411 point 13: a lesson submitted a moment ago is stored but not in the index yet; `search --like` says so instead of «no document with the key».
  test "like of a lesson that is stored but not indexed yet says «not indexed yet», a key that is nowhere says «no document»" do
    lesson = Lesson.create!(subject: @subject, key: "lezione.math.appena-inviata", kind: "lezione")
    body = lesson_body.deep_stringify_keys.merge("key" => lesson.key, "sections" => { "idea_it" => "Una lezione appena inviata." })
    LessonRevision.create!(lesson: lesson, seq: 1, source_md: "---\n", source_sha256: "3" * 64, rules_version: Validation::Rules.version.to_s, warnings_json: "[]", body_json: JSON.generate(body))
    with_stub do
      api_like("lezione.math.appena-inviata")
      assert_response :not_found
      assert_equal [ "E-NOT-FOUND", "like", false ], json.values_at("code", "field", "indexed")
      assert_match(/stored but not indexed yet/, json["message"])
      assert_match(/again in a few minutes/, json["next"])
      api_like("lezione.math.mai-esistita")
      assert_response :not_found
      assert_match(/no document with the key/, json["message"])
      assert_nil json["indexed"]
    end
    Search::Indexer.rebuild!
    with_stub do
      api_like("lezione.math.appena-inviata")
      assert_not_equal 404, response.status, "once the index has caught up the lesson is found"
    end
  end

  # ---- lessons as objects of "Simili" (D-315) ------------------------------------------------------

  LESSON = "ripasso.math.equazioni-due".freeze
  COPY = "ripasso.math.equazioni-copia".freeze

  def add_lesson_pair!
    add_lesson2!(LESSON)
    add_lesson2!(COPY)
    Search::Indexer.reindex(%w[lessons])
  end

  test "like takes lesson:KEY for a whole lesson: the cards of other lessons, each with the card it is nearest to" do
    add_lesson_pair!
    with_stub do
      api_like("lesson:#{LESSON}")
      assert_response :success
      assert_equal "lesson:#{LESSON}", json["like"]
      assert_equal true, json["semantic"]
      assert_equal %w[indexed like query results semantic], json.keys.sort, "every card has a vector: no note"
      assert_predicate json["results"], :any?
      assert(json["results"].none? { |r| r["key"] == LESSON }, "the lesson's own cards and terms are left out")
      json["results"].each { |row| assert_equal (ROW_KEYS + %w[same_object near]).sort, row.keys.sort }
      copy = json["results"].select { |r| r["key"] == COPY && r["ref"].include?("#scheda-") }
      assert_predicate copy, :any?
      copy.each { |r| assert_equal r["ref"].sub(COPY, LESSON), r["near"], "a copied card is nearest to its original" }
      api_like("lesson:#{LESSON}", limit: 3)
      ContractExamples.record(self, "search", "like-lesson", request: request, response: response)
    end
  end

  test "a lesson card is lesson_card:KEY#N as well as lesson_card:KEY#scheda-N" do
    add_lesson_pair!
    with_stub do
      %W[lesson_card:#{LESSON}#scheda-2 lesson_card:#{LESSON}#2 lesson:#{LESSON}#2].each do |ref|
        api_like(ref)
        assert_response :success
        assert_equal "lesson_card:#{LESSON}#scheda-2", json["like"], ref
        assert_equal "lesson_card:#{COPY}#scheda-2", json["results"].first["ref"], ref
        assert_in_delta 1.0, json["results"].first["score"], 0.001
      end
      api_like("lesson:no.such.lesson")
      assert_response :not_found
      assert_match(/lesson:KEY/, json["next"])
    end
  end

  test "a lesson not yet embedded says how many documents wait; one partly embedded says how many of its cards" do
    add_lesson_pair!
    Search::Embedder.using(Search::Embedder::Stub.new) do
      api_like("lesson:#{LESSON}")
      assert_response :success
      assert_equal false, json["semantic"]
      assert_empty json["results"]
      assert_operator json["waiting"], :>, 0
      assert_match(/no vectors yet for this object: \d+ documents of the index wait for a vector; a new or changed document gets one within minutes/, json["note"])
      Search::Indexer.embed!
      card = Search::Document.find_by!(key: LESSON, kind: "lesson_card", anchor: "scheda-3")
      Search::Index.write("DELETE FROM search_vectors WHERE doc_id = ?", card.id)
      api_like("lesson:#{LESSON}")
      assert_equal true, json["semantic"]
      assert_equal 1, json["waiting"]
      cards = Search::Document.where(key: LESSON, kind: "lesson_card").count
      assert_match(/\A1 of the #{cards} cards of this lesson have no vector yet/, json["note"])
      assert(json["results"].none? { |r| r["near"] == "lesson_card:#{LESSON}#scheda-3" })
    end
  end

  def api_like(ref, extra = {})
    on(:api, "/api/v1/search?#{{ like: ref }.merge(extra).to_query}", headers: { "Authorization" => "Bearer #{@token}" })
    response
  end

  test "a search that had no answer in its time answers 503 E-BUSY with the seconds to wait, words and Simili alike" do
    slow = Object.new.tap { |o| def o.call(*, **) = raise(Search::Engine::Busy); def o.like(*, **) = raise(Search::Engine::Busy) }
    Search::Engine.stub(:new, slow) do
      [ { q: "equazione" }, { like: "item:x" } ].each do |params|
        on(:api, "/api/v1/search?#{params.to_query}", headers: { "Authorization" => "Bearer #{@token}" })
        assert_response :service_unavailable
        assert_equal [ "E-BUSY", "search", 5 ], json.values_at("code", "field", "retry_after")
        assert_equal "5", response.headers["Retry-After"]
      end
    end
  end
end
