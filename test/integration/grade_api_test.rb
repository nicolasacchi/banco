require "test_helper"
require_relative "../support/public_api_tokens"
require_relative "../support/contract_examples"

# The read-only grade commands of the reviewer and the solver (D-402 round 8): `banco item grade` and `banco lesson grade`. The answer goes through the
# student's own grader and comes back with the verdict, what it matched, the error code and the message; nothing is stored.
class GradeApiTest < ActionDispatch::IntegrationTest
  include PublicApiTokens

  setup do
    @english = Subject.create!(key: "english", name_it: "Inglese", position: 1)
    @spanish = Subject.create!(key: "spanish", name_it: "Spagnolo", position: 2)
    @agent = issue_token("agent_claude")
    @en_item = item_revision(@english, "grade-en-1", "english.be-have", [
      { stem: "My friend ___ of deep water.", answer: "is scared", errors: [ { code: "wrong_tense", value: "was scared" } ] },
      { stem: "She ___ a cold.", answer: "has got", errors: [ { code: "wrong_aux", value: "is got" } ] }
    ], catalogue: [ { code: "wrong_tense", message_en: "Use the present: it is now.", message_it: "Usa il presente: è adesso." }, { code: "wrong_aux", message_en: "Not «is got».", message_it: "Non «is got»." } ])
    @es_item = item_revision(@spanish, "grade-es-1", "spanish.ser-estar", [ { stem: "Mi hermana ___ cansada.", answer: "está", errors: [ { code: "es_ser", value: "es" } ] } ], catalogue: [])
    @en_lesson = lesson_revision(@english, "ripasso.english.grade", "english", [ { "n" => 1, "type" => "check", "component" => "normalized_text", "prompt_it" => "My friend ___ of deep water.", "answer" => "is scared",
                                                                                        "errors" => [ { "answer" => "was scared", "code" => "wrong_tense", "message_it" => "Usa il presente." } ] },
                                                                                   { "n" => 2, "type" => "try", "exercises" => [ { "n" => 1, "check" => { "component" => "normalized_text", "prompt_it" => "She ___ a cold.", "answer" => "has got", "errors" => [ { "answer" => "is got", "code" => "wrong_aux", "message_it" => "No." } ] } } ] } ])
    @es_lesson = lesson_revision(@spanish, "ripasso.spanish.grade", "spanish", [ { "n" => 1, "type" => "check", "component" => "normalized_text", "prompt_it" => "Mi hermana ___ cansada.", "answer" => "está" } ])
  end

  def item_revision(subject, key, skill, instances, catalogue:)
    item = Item.create!(subject: subject, key: key, kind: "practice_item")
    body = { schema: "banco.item/1", schema_version: 1, kind: "practice_item", subject: subject.key, skill: skill, component: "normalized_text", level: 1, expected_seconds: 60,
             bilingual: true, prompt: { stem_en: "Complete.", stem_it: "Completa." }, error_catalogue: catalogue }
    revision = ItemRevision.create!(item: item, seq: 1, body_json: JSON.generate(body), file_sessions_json: "{}")
    ItemValidation.create!(item_revision: revision, seq: 1, status: "passed", codes_json: "[]")
    instances.each_with_index do |inst, i|
      ItemInstance.create!(item_revision: revision, seed: i + 1, display_json: JSON.generate(stem_en: inst[:stem], stem_it: "Completa."), answer_json: JSON.generate(inst[:answer]),
                           errors_json: JSON.generate(inst[:errors]), fingerprint: Digest::SHA256.hexdigest("#{key}-#{i}"))
    end
    revision
  end

  def lesson_revision(subject, key, subject_key, blocks)
    lesson = Lesson.create!(subject: subject, key: key, kind: "ripasso")
    body = { schema: "banco.lesson/2", key: key, subject: subject_key, cards: [ { n: 1, blocks: blocks } ] }
    LessonRevision.create!(lesson: lesson, seq: 1, source_md: "---\n", source_sha256: "1" * 64, body_json: JSON.generate(body), rules_version: Validation::Rules.version.to_s, warnings_json: "[]")
  end

  def grade_items(revision, answers, token: @agent) = api_as(token, "/api/v1/item-revisions/#{revision.id}/grade", method: :post, body: { answers: answers })

  def grade_lesson(revision, answers, token: @agent) = api_as(token, "/api/v1/lesson-revisions/#{revision.id}/grade", method: :post, body: { answers: answers })

  def ledger_counts = [ PracticeAttempt.count, PracticeServe.count, LessonEvent.count, AppEvent.count, Attempt.count ]

  # ---- items ----

  test "item grade: 's scared is right for «is scared» and says it matched the key; the whole sentence and the error value are told apart" do
    before = ledger_counts
    grade_items(@en_item, [ { instance: 1, answer: "'s scared" }, { instance: 1, answer: "is scared" }, { instance: 1, answer: "was scared" }, { instance: 1, answer: "is afraid" } ])
    assert_response :ok, json.inspect
    record_example "item grade", "contraction"
    one, two, err, wrong = json["results"]
    assert_equal [ "correct", "key", "is scared" ], [ one["verdict"], one["matched"]["kind"], one["matched"]["value"] ]
    assert_equal "correct", two["verdict"]
    assert_equal "correct", one["outcome"]
    assert_equal [ "typical_error", "wrong_tense", "error", "was scared" ], [ err["verdict"], err["error_code"], err["matched"]["kind"], err["matched"]["value"] ]
    assert_equal "Use the present: it is now.", err["message_en"]
    assert_equal "Usa il presente: è adesso.", err["message_it"]
    assert_equal "wrong", wrong["verdict"]
    assert_nil wrong["matched"]
    assert_equal true, json["read_only"]
    assert_equal before, ledger_counts, "nothing is stored"
  end

  test "item grade: 's got is right for the key «has got» though «is got» is a declared error, and the error written out is still the error" do
    grade_items(@en_item, [ { instance: 2, answer: "'s got" }, { instance: 2, answer: "She's got a cold." }, { instance: 2, answer: "is got" } ])
    assert_response :ok, json.inspect
    one, full, err = json["results"]
    assert_equal [ "correct", "has got" ], [ one["verdict"], one["matched"]["value"] ]
    assert_equal [ "correct", "full_sentence" ], [ full["verdict"], full["observation"] ]
    assert_equal [ "typical_error", "wrong_aux" ], [ err["verdict"], err["error_code"] ]
  end

  test "item grade: a Spanish answer without its accent is a slip of the key, with its code and the entry it is a slip of" do
    grade_items(@es_item, [ { instance: 1, answer: "esta" }, { instance: 1, answer: "está" }, { instance: 1, answer: "estás" } ])
    assert_response :ok, json.inspect
    record_example "item grade", "accent"
    slip, right, wrong = json["results"]
    assert_equal [ "typical_error", "es_accents", "slip", "está" ], [ slip["verdict"], slip["error_code"], slip["matched"]["kind"], slip["matched"]["value"] ]
    assert_equal [ "correct", "key" ], [ right["verdict"], right["matched"]["kind"] ]
    assert_equal "wrong", wrong["verdict"]
  end

  test "item grade: an answer that cannot be read says why and is not a try; an error value is told with its code" do
    grade_items(@es_item, [ { instance: 1, answer: "   " }, { instance: 1, answer: "es" } ])
    assert_response :ok, json.inspect
    blank, err = json["results"]
    assert_equal [ "invalid", "empty" ], [ blank["verdict"], blank["invalid_code"] ]
    assert_predicate blank["message_it"], :present?
    assert_equal [ "typical_error", "es_ser", "es" ], [ err["verdict"], err["error_code"], err["matched"]["value"] ]
  end

  test "item grade: an unknown instance or revision is a 404 with a code; a badly shaped body is E-FILES" do
    grade_items(@en_item, [ { instance: 1, answer: "is scared" }, { instance: 9, answer: "x" } ])
    assert_response :not_found
    assert_equal [ "E-NOT-FOUND", "answers/1/instance" ], [ json["code"], json["field"] ]
    record_example "item grade", "unknown-instance"
    api_as(@agent, "/api/v1/item-revisions/999999/grade", method: :post, body: { answers: [ { instance: 1, answer: "x" } ] })
    assert_response :not_found
    assert_equal "E-NOT-FOUND", json["code"]
    grade_items(@en_item, [])
    assert_response :unprocessable_entity
    assert_equal "E-FILES", json["code"]
    api_as(@agent, "/api/v1/item-revisions/#{@en_item.id}/grade", method: :post, body: { answers: [ { instance: "1", answer: "x" } ] })
    assert_response :unprocessable_entity
  end

  test "item grade: every token role may ask, a missing token is 401, and nothing is stored" do
    before = ledger_counts
    [ @agent, issue_token("bot_read"), issue_token("teacher"), issue_token("agent_omp"), issue_token("ci") ].each do |token|
      grade_items(@en_item, [ { instance: 1, answer: "'s scared" } ], token: token)
      assert_response :ok, json.inspect
      assert_equal "correct", json["results"].first["verdict"]
    end
    grade_items(@en_item, [ { instance: 1, answer: "is scared" } ], token: nil)
    assert_response :unauthorized
    assert_equal before, ledger_counts
  end

  test "item grade: an ordering shows its key and an accepted alternative order as the entry that matched" do
    item = Item.create!(subject: @english, key: "grade-order-1", kind: "practice_item")
    body = { schema: "banco.item/1", schema_version: 1, kind: "practice_item", subject: "english", skill: "english.word-order", component: "ordering", level: 1, expected_seconds: 60 }
    revision = ItemRevision.create!(item: item, seq: 1, body_json: JSON.generate(body), file_sessions_json: "{}")
    elements = [ "In 1973", "Picasso", "died" ].each_with_index.map { |t, i| { id: "e#{i + 1}", text: t } }
    ItemInstance.create!(item_revision: revision, seed: 1, display_json: JSON.generate(stem_it: "Order the tiles.", elements: elements), answer_json: JSON.generate(%w[e1 e2 e3]),
                         errors_json: JSON.generate([ { code: "en_order", value: %w[e3 e2 e1] } ]), accept_json: JSON.generate([ %w[e2 e3 e1] ]), fingerprint: Digest::SHA256.hexdigest("order"))
    grade_items(revision, [ { instance: 1, answer: %w[e1 e2 e3] }, { instance: 1, answer: %w[e2 e3 e1] }, { instance: 1, answer: %w[e3 e2 e1] }, { instance: 1, answer: %w[e1 e3 e2] } ])
    assert_response :ok, json.inspect
    key, alt, err, wrong = json["results"]
    assert_equal [ "correct", "key" ], [ key["verdict"], key["matched"]["kind"] ]
    assert_equal [ "correct", "accept", %w[e2 e3 e1] ], [ alt["verdict"], alt["matched"]["kind"], alt["matched"]["value"] ]
    assert_equal [ "typical_error", "en_order" ], [ err["verdict"], err["error_code"] ]
    assert_equal "wrong", wrong["verdict"]
  end

  test "item grade: an english number item with thousands reads 1,704 as 1704, and 1,5 as a decimal" do
    item = Item.create!(subject: @english, key: "grade-number-1", kind: "practice_item")
    body = { schema: "banco.item/1", schema_version: 1, kind: "practice_item", subject: "english", skill: "english.numbers", component: "number", level: 1, expected_seconds: 60, thousands: true }
    revision = ItemRevision.create!(item: item, seq: 1, body_json: JSON.generate(body), file_sessions_json: "{}")
    ItemInstance.create!(item_revision: revision, seed: 1, display_json: JSON.generate(stem_it: "How many grams are there?"), answer_json: JSON.generate("1704"), fingerprint: Digest::SHA256.hexdigest("n1"))
    ItemInstance.create!(item_revision: revision, seed: 2, display_json: JSON.generate(stem_it: "How many litres?"), answer_json: JSON.generate("1.5"), fingerprint: Digest::SHA256.hexdigest("n2"))
    grade_items(revision, [ { instance: 1, answer: "1,704" }, { instance: 1, answer: "1.704" }, { instance: 1, answer: "1,5" }, { instance: 2, answer: "1,5" } ])
    assert_response :ok, json.inspect
    english, italian, short, decimal = json["results"]
    assert_equal [ "correct", "key" ], [ english["verdict"], english["matched"]["kind"] ]
    assert_equal "1704", english["normalized"]
    assert_equal "correct", italian["verdict"]
    assert_equal "wrong", short["verdict"]
    assert_equal "correct", decimal["verdict"]
  end

  # ---- lessons ----

  test "lesson grade: 's scared is right for «is scared»; the error answer is told with its code and its message; a Prova tu check has its own id" do
    before = ledger_counts
    grade_lesson(@en_lesson, [ { check: "1.1", answer: "'s scared" }, { check: "1.1", answer: "was scared" }, { check: "1.2.ex1", answer: "'s got" }, { check: "1.2.ex1", answer: "is got" } ])
    assert_response :ok, json.inspect
    record_example "lesson grade", "contraction"
    one, err, ex, ex_err = json["results"]
    assert_equal [ "right", "key", "is scared" ], [ one["verdict"], one["matched"]["kind"], one["matched"]["value"] ]
    assert_equal [ "wrong", "wrong_tense", "error", "was scared" ], [ err["verdict"], err["error_code"], err["matched"]["kind"], err["matched"]["value"] ]
    assert_equal "Usa il presente.", err["message"]["message_it"]
    assert_equal [ "right", "has got" ], [ ex["verdict"], ex["matched"]["value"] ], "key has got, error is got: 's got is right"
    assert_equal "wrong_aux", ex_err["error_code"]
    assert_equal before, ledger_counts, "no lesson_events row"
  end

  test "lesson grade: a Spanish answer without its accent is a slip, and the accept entry that matched is named" do
    grade_lesson(@es_lesson, [ { check: "1.1", answer: "esta" }, { check: "1.1", answer: "está" } ])
    assert_response :ok, json.inspect
    slip, right = json["results"]
    assert_equal [ "wrong", "es_accents", "slip" ], [ slip["verdict"], slip["error_code"], slip["matched"]["kind"] ]
    assert_equal "right", right["verdict"]
    with_accept = lesson_revision(@spanish, "ripasso.spanish.accept", "spanish", [ { "n" => 1, "type" => "check", "component" => "normalized_text", "prompt_it" => "Mi hermana ___ cansada.", "answer" => "está", "accept" => [ "esta cansada" ] } ])
    grade_lesson(with_accept, [ { check: "1.1", answer: "esta cansada" } ])
    assert_equal [ "right", "accept", "esta cansada" ], [ json["results"][0]["verdict"], json["results"][0]["matched"]["kind"], json["results"][0]["matched"]["value"] ]
  end

  test "lesson grade: an unknown check is a 404 with a code that lists the checks; a lesson/1 or unknown revision is a 404; every role may ask" do
    grade_lesson(@en_lesson, [ { check: "7.7", answer: "x" } ])
    assert_response :not_found
    assert_equal [ "E-NOT-FOUND", "answers/0/check", [ "1.1", "1.2.ex1" ] ], [ json["code"], json["field"], json["checks"] ]
    record_example "lesson grade", "unknown-check"
    old = LessonRevision.create!(lesson: @en_lesson.lesson, seq: 2, source_md: "---\n", source_sha256: "2" * 64, body_json: JSON.generate(schema: "banco.lesson/1"), rules_version: Validation::Rules.version.to_s, warnings_json: "[]")
    grade_lesson(old, [ { check: "1.1", answer: "x" } ])
    assert_response :not_found
    api_as(@agent, "/api/v1/lesson-revisions/999999/grade", method: :post, body: { answers: [ { check: "1.1", answer: "x" } ] })
    assert_response :not_found
    grade_lesson(@en_lesson, [ { check: "1.1", answer: "is scared" } ], token: issue_token("teacher"))
    assert_response :ok
    grade_lesson(@en_lesson, [ { check: "1.1", answer: "is scared" } ], token: issue_token("bot_read"))
    assert_response :ok
    grade_lesson(@en_lesson, [])
    assert_response :unprocessable_entity
    assert_equal "E-FILES", json["code"]
  end

  test "lesson grade: a tiles check is graded from the shown ids, the tile ids as a list, as JSON text, as «a,b,c» or «a b c»; a wrong order, a coded error and an unknown id" do
    tiles = [ "If", "it", "rains", "I", "will", "stay", "rained" ].each_with_index.map { |t, i| { "id" => "t#{i + 1}", "text_en" => t } }
    check = { "n" => 1, "type" => "check", "component" => "tiles", "prompt_it" => "Build the sentence.", "tiles" => tiles, "answer" => %w[t1 t2 t3 t4 t5 t6],
              "errors" => [ { "answer" => %w[t1 t2 t7 t4 t5 t6], "code" => "en_past_in_if", "message_it" => "After if, the present." } ] }
    lesson = lesson_revision(@english, "ripasso.english.tiles", "english", [ check ])
    before = ledger_counts
    grade_lesson(lesson, [ { check: "1.1", answer: %w[t1 t2 t3 t4 t5 t6] } ])
    assert_response :ok, json.inspect
    order = json["results"].first["shown_order"]["elements"]
    assert_equal tiles.map { |t| t["id"] }.sort, order.sort, "the preview shows every tile once, shuffled"
    shown = ->(stored) { stored.map { |id| "e#{order.index(id) + 1}" } }

    right = %w[t1 t2 t3 t4 t5 t6]
    answers = [ shown.(right), right, right.join(","), right.join(" "), right.join(", "), JSON.generate(right), JSON.generate(shown.(right)), shown.(right).join(",") ]
    grade_lesson(lesson, answers.map { |a| { check: "1.1", answer: a } })
    assert_response :ok, json.inspect
    json["results"].each_with_index do |r, i|
      assert_equal [ "right", "key", JSON.generate(right) ], [ r["verdict"], r["matched"]["kind"], r["normalized"] ], "answer #{i}: #{answers[i].inspect}"
    end
    assert_equal answers.first, json["results"].first["answer"], "the answer is echoed as it was sent"

    grade_lesson(lesson, [ { check: "1.1", answer: "t1,t3,t2,t4,t5,t6" }, { check: "1.1", answer: %w[t1 t2 t7 t4 t5 t6] }, { check: "1.1", answer: "t1,t2,t3" },
                           { check: "1.1", answer: "t1,zz" }, { check: "1.1", answer: "If it rains I will stay" } ])
    assert_response :ok, json.inspect
    plain, err, partial, unknown, sentence = json["results"]
    assert_equal [ "wrong", nil ], [ plain["verdict"], plain["error_code"] ]
    assert_equal [ "wrong", "en_past_in_if", "error" ], [ err["verdict"], err["error_code"], err["matched"]["kind"] ]
    assert_equal "After if, the present.", err["message"]["message_it"]
    assert_equal "wrong", partial["verdict"], "a sentence that is not finished is wrong, not unreadable"
    assert_equal [ "invalid", "unparseable" ], [ unknown["verdict"], unknown["invalid_code"] ]
    assert_equal "invalid", sentence["verdict"]
    assert_equal before, ledger_counts
  end

  def matching_check(left, right, answer)
    { "n" => 1, "type" => "check", "component" => "matching", "prompt_it" => "Abbina.",
      "left" => left.each_with_index.map { |id, i| { "id" => id, "text_it" => "riga #{i + 1}" } }, "right" => right.each_with_index.map { |id, i| { "id" => id, "text_it" => "scelta #{i + 1}" } },
      "answer" => answer, "errors" => [ { "answer" => answer.merge(answer.keys[0] => answer.values[1], answer.keys[1] => answer.values[0]), "code" => "swapped", "message_it" => "Le prime due sono scambiate." } ] }
  end

  test "lesson grade: a matching right but for one pair is right with the line that names the pair, as note_it too (D-418)" do
    key = { "a1" => "b1", "a2" => "b2", "a3" => "b3", "a4" => "b4" }
    lesson = lesson_revision(@english, "ripasso.english.matching-pair-note", "english", [ matching_check(%w[a1 a2 a3 a4], %w[b1 b2 b3 b4], key) ])
    grade_lesson(lesson, [ { check: "1.1", answer: key.merge("a4" => "b1") }, { check: "1.1", answer: key } ])
    assert_response :ok, json.inspect
    record_example "lesson grade", "pair-note"
    nearly, exact = json["results"]
    line = "Giusto, tranne una coppia: «riga 4» va con «scelta 4», non con «scelta 1»."
    assert_equal "right", nearly["verdict"]
    assert_equal [ line, line, line ], [ nearly["note_it"], nearly["pair_note_it"], nearly["message"]["message_it"] ]
    assert_equal "right", exact["verdict"]
    assert_not exact.key?("note_it"), exact.inspect
  end

  test "lesson grade: a matching is graded from the lesson's own ids, as an object or JSON text, as from the shown ids; the shown ids win on a clash and `ids` says which" do
    check = matching_check(%w[a1 a2 a3], %w[b1 b2 b3], { "a1" => "b2", "a2" => "b3", "a3" => "b1" })
    lesson = lesson_revision(@english, "ripasso.english.matching-own", "english", [ check ])
    before = ledger_counts
    grade_lesson(lesson, [ { check: "1.1", answer: { "a1" => "b2", "a2" => "b3", "a3" => "b1" } } ])
    assert_response :ok, json.inspect
    order = json["results"].first["shown_order"]
    shown = ->(pairs) { pairs.to_h { |l, r| [ "l#{order['left'].index(l) + 1}", "r#{order['right'].index(r) + 1}" ] } }
    key = { "a1" => "b2", "a2" => "b3", "a3" => "b1" }
    answers = [ key, JSON.generate(key), shown.(key), JSON.generate(shown.(key)) ]
    grade_lesson(lesson, answers.map { |a| { check: "1.1", answer: a } })
    json["results"].each_with_index do |r, i|
      assert_equal [ "right", "key" ], [ r["verdict"], r["matched"]["kind"] ], "answer #{i}: #{answers[i].inspect}"
    end
    assert_equal answers.first, json["results"].first["answer"], "the answer is echoed as it was sent"

    swapped = key.merge("a1" => "b3", "a2" => "b2")
    grade_lesson(lesson, [ { check: "1.1", answer: swapped }, { check: "1.1", answer: { "a1" => "b1", "a2" => "b2", "a3" => "b3" } }, { check: "1.1", answer: { "a1" => "zz", "a2" => "b3", "a3" => "b1" } },
                           { check: "1.1", answer: { "a1" => "b2", "a2" => "b3" } }, { check: "1.1", answer: key.merge("a1" => "") } ])
    wrong, off, unknown, short, blank = json["results"]
    assert_equal [ "wrong", "swapped", "error" ], [ wrong["verdict"], wrong["error_code"], wrong["matched"]["kind"] ]
    assert_equal "Le prime due sono scambiate.", wrong["message"]["message_it"]
    assert_equal "wrong", off["verdict"]
    assert_equal [ "invalid", "invalid" ], [ unknown["verdict"], short["verdict"] ], "an id that is neither shown nor the lesson's stays as sent and is not read"
    assert_equal [ "invalid", "incomplete_rows" ], [ blank["verdict"], blank["invalid_code"] ]

    # lesson ids that are the shown names (l1..l3, r1..r3, as in «{"l1":"r3",…}»): the shown ids win unless `ids` says lesson
    clash = matching_check(%w[l1 l2 l3], %w[r1 r2 r3], { "l1" => "r3", "l2" => "r1", "l3" => "r2" })
    lesson = lesson_revision(@english, "ripasso.english.matching-clash", "english", [ clash ])
    grade_lesson(lesson, [ { check: "1.1", answer: { "l1" => "r3", "l2" => "r1", "l3" => "r2" }, ids: "lesson" } ])
    assert_response :ok, json.inspect
    assert_equal [ "right", "key" ], [ json["results"][0]["verdict"], json["results"][0]["matched"]["kind"] ]
    order = json["results"][0]["shown_order"]
    shown = ->(pairs) { pairs.to_h { |l, r| [ "l#{order['left'].index(l) + 1}", "r#{order['right'].index(r) + 1}" ] } }
    grade_lesson(lesson, [ { check: "1.1", answer: shown.({ "l1" => "r3", "l2" => "r1", "l3" => "r2" }) }, { check: "1.1", answer: shown.({ "l1" => "r3", "l2" => "r1", "l3" => "r2" }), ids: "shown" },
                           { check: "1.1", answer: { "l1" => "r3", "l2" => "r1", "l3" => "r2" }, ids: "shown" }, { check: "1.1", answer: { "l1" => "r3", "l2" => "r1", "l3" => "r2" } },
                           { check: "1.1", answer: { "l1" => "r3", "l2" => "r1", "l3" => "r2" }, ids: "lesson" } ])
    assert_response :ok, json.inspect
    assert_equal %w[right right], json["results"].first(2).map { |r| r["verdict"] }, "the shown ids win on a clash"
    assert_equal "right", json["results"].last["verdict"]
    assert_equal json["results"][2]["verdict"], json["results"][3]["verdict"], "no `ids` reads the clash as shown ids"
    grade_lesson(lesson, [ { check: "1.1", answer: "x", ids: "both" } ])
    assert_response :unprocessable_entity
    assert_equal "E-FILES", json["code"]
    assert_equal before, ledger_counts
  end

  test "lesson grade: the message of a wrong answer is named by language: message_es or message_en for the target text and message_it for the Italian; a legacy lesson keeps message_it" do
    errors = [ { "answer" => "porqué", "code" => "es_causal_porque_spelling", "message_es" => "«Porqué» es un sustantivo.", "message_it" => "«Porqué» è un nome." } ]
    check = { "n" => 1, "type" => "check", "component" => "normalized_text", "prompt_es" => "Estudio ___ tengo examen.", "prompt_it" => "Studio ___ ho un esame.", "answer" => "porque", "errors" => errors }
    body = { schema: "banco.lesson/2", key: "ripasso.spanish.bilingual", subject: "spanish", bilingual: true, cards: [ { n: 1, blocks: [ check ] } ] }
    lesson = Lesson.create!(subject: @spanish, key: "ripasso.spanish.bilingual", kind: "ripasso")
    revision = LessonRevision.create!(lesson: lesson, seq: 1, source_md: "---\n", source_sha256: "3" * 64, body_json: JSON.generate(body), rules_version: Validation::Rules.version.to_s, warnings_json: "[]")
    grade_lesson(revision, [ { check: "1.1", answer: "porqué" }, { check: "1.1", answer: "por que" }, { check: "1.1", answer: " " }, { check: "1.1", answer: "porque" } ])
    assert_response :ok, json.inspect
    declared, plain, blank, right = json["results"]
    assert_equal({ "message_es" => "«Porqué» es un sustantivo.", "message_it" => "«Porqué» è un nome." }, declared["message"])
    assert_equal "es_causal_porque_spelling", declared["error_code"]
    assert_nil plain["message"]&.[]("message_es"), "a wrong answer with no message of its own has no target-language message"
    assert_equal "invalid", blank["verdict"]
    assert_equal [ "message_it" ], blank["message"].keys, "an unreadable answer is told in Italian only"
    assert_equal "right", right["verdict"]
    assert_nil right["message"]
    assert_not_includes declared["message"].keys, "tr"

    grade_lesson(@en_lesson, [ { check: "1.1", answer: "was scared" } ])
    assert_equal({ "message_it" => "Usa il presente." }, json["results"].first["message"], "a lesson with Italian messages only keeps message_it")
  end
end
