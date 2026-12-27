require "test_helper"
require_relative "../support/lesson2_fixtures"
require_relative "../support/validation_servers"
require_relative "../support/chrome_helper"
require_relative "../support/validation_fixtures"
require_relative "lesson_checks_test"
require_relative "course_codes_test"

# Every E- code of the registry that M5 owns has a fixture that produces it (A-06),
# and so does every W- code. The good fixture passes with 24 instances. The codes of
# the independence and review stages (E-VERIFY-AUTHOR, E-SESSION-NOT-INDEPENDENT,
# E-QUOTE-NOT-FOUND, E-REVIEW-EMPTY, E-BLIND-SOLVE-MISMATCH, E-PROVIDER-NOT-ALLOWED,
# E-GRADE-POINT, E-GRADE-QUOTE) belong to M6 and later.
class CodeFixturesTest < ActiveSupport::TestCase
  include ChromeHelper
  F = ValidationFixtures

  OWNED_STAGES = %w[schema ruby chrome roundtrip verify blueprint].freeze
  # Phase 1b codes: registered by S0 (formats); S1b gave each a bad fixture in lesson_checks_test.rb or
  # course_codes_test.rb (checked by the test below). They are not item codes, so CASES here does not list them.
  PHASE_1B = %w[
    E-LESSON-PARSE E-LESSON-SECTIONS E-LESSON-MARKUP E-LESSON-WORDS E-LESSON-BOLD E-LESSON-EXERCISES E-LESSON-FINALS
    E-LESSON-BOOK E-LESSON-PAGE E-LESSON-SUMMARY E-LESSON-REFS W-LESSON-WHY W-LESSON-MISTAKES W-LESSON-FINAL-MISSING
    W-LESSON-FINAL-IN-TRY E-COURSE-SKILL-DUPLICATE E-COURSE-TOPIC E-COURSE-EXTRA-SKILL W-COURSE-ORDER W-COURSE-GRAPH-STALE E-TOPIC-UNKNOWN
    E-TOPIC-PIN E-TOPIC-SKILLS E-TOPIC-ITEM-KIND E-TOPIC-POOL W-TOPIC-INSTANCE-IN-LESSON W-PRACTICE-DIAGNOSIS-OVERLAP
    E-TOPIC-WRITING
  ].freeze
  # The banco.lesson/2 codes (D-245): their bad fixtures are test/fixtures/lesson2/bad (one code each, manifest.json),
  # run by the lesson/2 checks (R1) and the render check (R4). Until then they are registered and have a fixture file.
  # The codes of the free pages and of the exam papers (D-436) have their bad cases in their own tests (page_*_test.rb, exam_checks_test.rb).
  # (and the wave 2 codes whose fixture is only described under `pending` until their track writes it, rules version 9)
  LESSON2 = (Lesson2Fixtures::MANIFEST["bad"].map { |b| b["code"] } + Lesson2Fixtures::MANIFEST.dig("pending", "entries").map { |e| e["code"] } +
             %w[E-LESSON-RENDER E-LESSON-OVERFLOW E-DIAGRAM-LAYOUT E-DIAGRAM-SMALL-TEXT E-ITEM-RENDER E-ITEM-OVERFLOW] + Validation::Codes.all.keys.grep(/PAGE|FREEPAGE|-EXAM-/)).uniq.freeze
  LATER = (%w[E-VERIFY-AUTHOR E-SESSION-NOT-INDEPENDENT] + PHASE_1B + LESSON2).freeze

  test "every Phase 1b code of this list has a bad fixture in the lesson or the course tests" do
    assert_empty PHASE_1B - LessonChecksTest::CASES.keys - CourseCodesTest::CASES.keys
  end

  def self.owned_codes
    Validation::Findings # Validation::Codes lives in findings.rb: load it first
    Validation::Codes.all.select { |code, meta| OWNED_STAGES.include?(meta["stage"]) && !LATER.include?(code) }.keys
  end

  # ---- the helpers every case uses ---------------------------------------------------------------

  def item(overrides = {}) = F.static_item(overrides)

  def static_codes(doc, context: F.context, files: nil)
    Validation::ItemRunner.new(files: files || F.files_for(doc), context: context).call.findings.map(&:code).uniq
  end

  # The codes of a golden bilingual item (test/fixtures/lang/item_choice.json, or item_blank.json) after +change+ broke a copy of it.
  def lang_codes(fixture = "item_choice.json")
    item = JSON.parse(Rails.root.join("test/fixtures/lang/#{fixture}").read)
    yield item
    skills = { item["skill"] => { "key" => item["skill"], "errors" => [] } }
    context = Validation::Context.new(subject: "english", skill: ->(key) { skills[key] }, graph_present: true, source_line: ->(*) { nil }, reference_body: ->(_) { nil })
    static_codes(item, context: context)
  end

  def chrome_codes(files, **opts)
    require_chrome!
    token = stage_token(files)
    Validation::ItemRunner.new(files: files, context: F.context, harness_token: token, **opts).call.findings.map(&:code).uniq
  end

  def gen(source, verify: F::VERIFY) = F.generated_files(generator: source, verify: verify)

  def graph_codes(&edit)
    doc = JSON.parse(JSON.generate(F::GRAPH))
    edit&.call(doc)
    context = Validation::Context.new(subject: "math", source_line: ->(s, n) { F::LINES.dig(s, n) })
    Validation::Rules.with(coverage: { prima_source: "prima-test" }) do
      Validation::GraphChecks.call(doc, subject: "math", context: context).map(&:code).uniq
    end
  end

  def skill(doc, key) = doc["skills"].find { |s| s["key"] == key }

  BP_SKILLS = %w[math.linear-equation-integer math.percentages math.factoring math.decimal-operations].freeze
  # Pinned revision ids of the fixture blueprint and the skill each one measures.
  BP_ITEMS = (BP_SKILLS + %w[math.integer-operations]).each_with_index.flat_map { |s, i| [ [ "r#{i}a", s ], [ "r#{i}b", s ] ] }.to_h.freeze

  def bp_info(id, passed: true)
    Validation::BlueprintChecks::ItemInfo.new(id: id, skills: [ BP_ITEMS.fetch(id) ], passed: passed,
                                              instances: (1..4).map { |i| { fingerprint: "#{id}-#{i}", low_guess: true } })
  end

  def blueprint_codes(items: nil, context: F.context, &edit)
    lookup = items || ->(id) { BP_ITEMS.key?(id) ? bp_info(id) : nil }
    doc = {
      "schema" => "banco.blueprint/1", "schema_version" => 1, "subject" => "math", "graph_revision_id" => "1",
      "entries" => BP_SKILLS.each_with_index.map { |s, i| { "skill" => s, "items" => [ "r#{i}a", "r#{i}b" ] } },
      "descent" => [ { "skill" => "math.integer-operations", "items" => [ "r4a", "r4b" ] },
                     { "skill" => "math.fractions-operations", "not_assessed_reason_it" => "Non misurabile." } ],
      "budget" => { "sitting_minutes" => 30, "sittings" => 2 }, "depends_on_subjects" => [], "calculator" => "no",
      "intro_note_it" => "Il test dura mezz'ora.", "not_measured_it" => "Non misura la geometria."
    }
    edit&.call(doc)
    Validation::BlueprintChecks.call(doc, graph: F::GRAPH, subject: "math", context: context, items: lookup).map(&:code).uniq
  end

  def choice_with(**) = F.choice_item(**)

  def long_sentence = "Risolvi l'equazione #{([ 'molto' ] * 30).join(' ')}."

  # ---- the table ----------------------------------------------------------------------------------------

  def good_instance_with(&edit)
    inst = F.number_instance(2, 9)
    edit.call(inst)
    item("instances" => [ inst, F.number_instance(4, 13) ], "tests" => { "must_accept" => [], "must_reject" => [], "blank" => "invalid" })
  end

  def matching_item(left, right, right_text: nil)
    answer = left.first(right.size - 1).to_h { |i| [ "l#{i}", "r#{i}" ] }
    inst = { "display" => { "stem_it" => "Abbina.", "left" => left.map { |i| { "id" => "l#{i}", "text" => "sinistra #{i}" } }, "right" => right.map { |i| { "id" => "r#{i}", "text" => (right_text && i == right.first ? right_text : "destra #{i}") } } },
             "answer" => answer, "errors" => [ { "code" => "swap", "value" => answer.to_a.reverse.to_h } ],
             "solution" => { "steps" => [ { "text_it" => "Abbina." } ], "final" => "fatto" } }
    item("component" => "matching", "instances" => [ inst, inst.merge("display" => inst["display"].merge("stem_it" => "Abbina ancora.")) ],
         "error_catalogue" => [ { "code" => "swap", "description_it" => "Scambio.", "message_it" => "Controlla.", "implicates" => [] } ],
         "tests" => { "must_accept" => [], "must_reject" => [], "blank" => "invalid" })
  end

  # A practice matching of +rows+ rows in ten instances (D-370).
  def practice_rows_item(rows)
    instances = (1..10).map do |n|
      answer = (1..rows).to_h { |i| [ "l#{i}", "r#{i}" ] }
      { "display" => { "stem_it" => "Abbina la serie #{n}.", "left" => (1..rows).map { |i| { "id" => "l#{i}", "text" => "cosa #{i} della serie #{n}" } },
                       "right" => (1..rows + 1).map { |i| { "id" => "r#{i}", "text" => "nome #{i} della serie #{n}" } } },
        "answer" => answer, "errors" => [ { "code" => "swap", "value" => answer.merge("l1" => "r2", "l2" => "r1") } ],
        "solution" => { "steps" => [ { "text_it" => "Abbina." } ], "final" => "fatto" } }
    end
    F.practice_item({ "component" => "matching", "instances" => instances,
                      "error_catalogue" => [ { "code" => "swap", "description_it" => "Scambio.", "message_it" => "Controlla.", "implicates" => [] } ],
                      "tests" => { "must_accept" => [], "must_reject" => [], "blank" => "invalid" } })
  end

  # A judge matching (D-093, D-314): six rows, two right options, the key's labels in row order.
  def judge_item(labels)
    display = { "stem_it" => "Giudica.", "reuse_right" => true, "left" => (1..6).map { |i| { "id" => "l#{i}", "text" => "frase #{i}" } },
                "right" => [ { "id" => "r1", "text" => "giusta" }, { "id" => "r2", "text" => "sbagliata" } ] }
    answer = labels.each_with_index.to_h { |r, i| [ "l#{i + 1}", r ] }
    inst = { "display" => display, "answer" => answer, "errors" => [ { "code" => "swap", "value" => answer.transform_values { |r| r == "r1" ? "r2" : "r1" } } ],
             "solution" => { "steps" => [ { "text_it" => "Giudica." } ], "final" => "fatto" } }
    item("component" => "matching", "instances" => [ inst, inst.merge("display" => display.merge("stem_it" => "Giudica ancora.")) ],
         "error_catalogue" => [ { "code" => "swap", "description_it" => "Scambio.", "message_it" => "Controlla.", "implicates" => [] } ],
         "tests" => { "must_accept" => [], "must_reject" => [], "blank" => "invalid" })
  end

  def expression_item(answers, error)
    insts = answers.each_with_index.map do |a, i|
      { "display" => { "stem_it" => "Semplifica l'espressione numero #{i}." }, "answer" => a, "errors" => [ { "code" => "slip", "value" => error } ],
        "solution" => { "steps" => [ { "text_it" => "Semplifica." } ], "final" => a } }
    end
    item("component" => "expression", "instances" => insts, "tests" => { "must_accept" => [], "must_reject" => [], "blank" => "invalid" },
         "error_catalogue" => [ { "code" => "slip", "description_it" => "Errore.", "message_it" => "Controlla.", "implicates" => [] } ])
  end

  CASES = {
    "E-SCHEMA" => -> { static_codes(item.except("sources")) },
    "E-GRAPH-CYCLE" => -> { graph_codes { |d| skill(d, "math.integer-operations")["prerequisites"] = [ "math.percentages" ] } },
    "E-SOURCE" => -> { graph_codes { |d| skill(d, "math.percentages")["refs"][0]["fragment"] = "una frase inventata" } },
    "E-SCOPE" => -> { graph_codes { |d| skill(d, "math.percentages").merge!("scope" => "middle_school", "scope_reason_it" => "Dalle medie.") } },
    "E-NEEDED-BY" => -> { graph_codes { |d| d["skills"] << F.skill_row("math.orphan", "Orfana", needed: false) } },
    "E-GRAPH-EDGE-UNAPPROVED" => -> { graph_codes { |d| skill(d, "math.percentages")["prerequisites"] << "italian.reading" } },
    "E-SKILL-UNKNOWN" => -> { static_codes(item("skill" => "math.nonexistent")) },
    "E-ASSET" => -> { static_codes(item, files: F.files_for(item, "assets/a.svg" => "<svg><script>1</script></svg>")) },
    "E-COMPOSITE" => lambda {
      catalogue = [ { "code" => "sign_error", "description_it" => "Segno.", "message_it" => "Controlla.", "implicates" => [ F::PREREQ, "math.factoring" ] } ]
      static_codes(item("error_catalogue" => catalogue))
    },
    "E-CODE-GLOBAL" => -> { static_codes(item, files: F.files_for(item, "generator.mjs" => "export function generate() { return Math.random(); }")) },
    "E-COMPONENT-NUMERIC" => -> { static_codes(expression_item([ "12", "15" ], "11")) },
    "E-EXPONENT-MULTIDIGIT" => -> { static_codes(expression_item([ "x^{12}+1", "x^{10}+2" ], "x^2")) },
    "E-DISPLAY-KEY" => -> { static_codes(good_instance_with { |i| i["display"]["correct"] = "7" }) },
    "E-SOLUTION-IN-DISPLAY" => lambda {
      static_codes(item("instances" => [ F.number_instance(25, 150).tap { |i| i["display"]["table"] = { "header" => [ "V" ], "rows" => [ [ "125" ] ] } }, F.number_instance(4, 13) ],
                        "tests" => { "must_accept" => [], "must_reject" => [], "blank" => "invalid" }))
    },
    "E-CHOICE-OPTIONS" => -> { static_codes(F.choice_item("instances" => [ F.choice_instance("sette", %w[tredici]), F.choice_instance("otto", %w[quattro]) ])) },
    "E-DISTRACTOR-UNCODED" => lambda {
      uncoded = F.choice_instance("sette", %w[tredici nove undici]).tap { |i| i["errors"].pop }
      static_codes(F.choice_item("instances" => [ uncoded, F.choice_instance("otto", %w[quattro sei dieci]) ]))
    },
    "E-OPTION-DUPLICATE" => -> { static_codes(F.choice_item("instances" => [ F.choice_instance("sette", %w[sette nove undici]), F.choice_instance("otto", %w[quattro sei dieci]) ])) },
    "E-ACCENT-DIRECTION" => -> { static_codes(F.choice_item("instances" => [ F.choice_instance("perché", %w[perchè nove undici]), F.choice_instance("otto", %w[quattro sei dieci]) ])) },
    "E-ACCEPT-IS-ERROR" => lambda {
      inst = ->(key, wrong, accept) { { "display" => { "stem_it" => "Scrivi #{key}." }, "errors" => [ { "code" => "sign_error", "value" => wrong } ], "answer" => key, "accept" => accept, "solution" => { "steps" => [ { "text_it" => "Isola l'incognita." } ], "final" => "fatto" } } }
      static_codes(item("component" => "normalized_text", "instances" => [ inst.("zero", "mai", [ "Mai" ]), inst.("uno", "no", [ "primo" ]) ],
                        "tests" => { "must_accept" => [ "zero" ], "must_reject" => [ "nessuno" ], "blank" => "invalid" }))
    },
    "W-SENTENCE-COMMA-VARIANTS" => lambda {
      inst = ->(key, wrong) { { "display" => { "stem_it" => "Scrivi la frase." }, "errors" => [ { "code" => "sign_error", "value" => wrong } ], "answer" => key, "solution" => { "steps" => [ { "text_it" => "Isola l'incognita." } ], "final" => "fatto" } } }
      static_codes(item("component" => "normalized_text", "instances" => [ inst.("No salimos, ya que llovía.", "No salimos ya"), inst.("Sí, es verdad.", "No es") ],
                        "tests" => { "must_accept" => [ "No salimos, ya que llovía." ], "must_reject" => [ "mai" ], "blank" => "invalid" }))
    },
    "W-MATH-SPACE-PUNCT" => -> { static_codes(item("instances" => [ F.number_instance(2, 9, stem: "Risolvi $x+2=9\\;$."), F.number_instance(4, 13) ])) },
    "W-MATH-DECIMAL-COMMA" => -> { static_codes(item("instances" => [ F.number_instance(2, 9, stem: "Risolvi $x+2,5=9$."), F.number_instance(4, 13) ])) },
    "E-POSITION-IN-SHUFFLED" => lambda {
      bad = F.choice_instance("sette", %w[tredici nove undici]).tap { |i| i["solution"]["steps"] = [ { "text_it" => "Prendi la seconda opzione, che è giusta." } ] }
      static_codes(F.choice_item("instances" => [ bad, F.choice_instance("otto", %w[quattro sei dieci]) ]))
    },
    "W-TABLE-WIDTH" => lambda {
      findings = Validation::Findings.new
      ctx = Lessons::Blocks::Context.new(subject: "math", findings: findings)
      table = { "type" => "table", "header" => %w[Weihnachtsmarkt Kindergarten Handschuhgeschäft], "rows" => [ %w[sì no sì] ] }
      ctx.at("/cards/2/blocks/1", 7) { Lessons::Blocks::Simple.check(table, ctx) }
      findings.map(&:code)
    },
    "W-INSTANCES-ALIKE" => -> { static_codes(matching_item([ 1, 2, 3, 4 ], [ 1, 2, 3, 4, 5 ])) },
    "E-MATCHING-SIZE" => -> { static_codes(matching_item([ 1, 2, 3 ], [ 1, 2, 3, 4 ])) },
    "W-MATCHING-JUDGE-ROWS" => -> { static_codes(judge_item(%w[r1 r1 r1 r1 r1 r2])) },
    "W-MATCHING-ROWS" => -> { static_codes(practice_rows_item(5)) },
    "E-MATCHING-ROWS" => -> { static_codes(practice_rows_item(7)) },
    "E-MATCHING-RIGHT-MARKUP" => -> { static_codes(matching_item([ 1, 2, 3, 4 ], [ 1, 2, 3, 4, 5 ], right_text: "$x \\leq 2$")) },
    "W-ERROR-NOT-IN-GRAPH" => -> { static_codes(item("error_catalogue" => [ item["error_catalogue"].first.merge("code" => "brand_new_code") ])) },
    "W-FORM-SKILL-CLOSURE" => -> { static_codes(item("form_skill" => "math.fractions-operations", "form" => [ "reduced" ])) },
    "W-ACCEPT-ITEM-LEVEL" => lambda {
      inst = ->(key, wrong) { { "display" => { "stem_it" => "Scrivi #{wrong}." }, "errors" => [ { "code" => "sign_error", "value" => wrong } ], "answer" => key, "solution" => { "steps" => [ { "text_it" => "Isola l'incognita." } ], "final" => "fatto" } } }
      static_codes(item("component" => "normalized_text", "accept" => [ "un po'" ], "instances" => [ inst.("po'", "mai"), inst.("ha", "no") ],
                        "tests" => { "must_accept" => [ "po'" ], "must_reject" => [ "mai" ], "blank" => "invalid" }))
    },
    "E-ACCENT-POLICY" => -> { static_codes(item("accent_policy" => "strict")) },
    "E-PROVA-A-PARAMS" => -> { static_codes(item("sources" => [ { "kind" => "prova_a_structure", "ref" => "struttura", "fragment" => "esercizio" } ])) },
    "E-READ" => -> { static_codes(item("prompt" => { "stem_it" => long_sentence })) },
    "E-MATH-PARSE" => -> { static_codes(item("prompt" => { "stem_it" => "Scrivi $\\ce{CH2#CH}$." })) },
    "E-ITEM-SPAN" => -> { static_codes(item("prompt" => { "stem_it" => "Coniuga [[es:hablar]] al presente." })) },
    "W-STEM-REPEATED" => -> { static_codes(item("prompt" => { "stem_it" => "Quanto vale x?" }, "instances" => [ F.number_instance(1, 3, stem: " Quanto  vale x? "), F.number_instance(2, 5, stem: "Quanto vale x?") ])) },
    "E-PHRASE" => -> { static_codes(item("prompt" => { "stem_it" => "Scrivi la risposta che cercano." })) },
    "E-MESSAGE" => -> { static_codes(item("error_catalogue" => [ item["error_catalogue"].first.merge("message_it" => "Uno. Due. Tre.") ])) },
    "E-QUOTE-REF" => -> { static_codes(item("prompt" => { "stem_it" => "Leggi.", "quote" => { "ref" => "nessuno", "text" => "x" } })) },
    "E-ROUNDTRIP" => lambda {
      same = F.number_instance(2, 9).tap { |i| i["errors"] = [ { "code" => "sign_error", "value" => "7" } ] }
      static_codes(item("instances" => [ same, F.number_instance(4, 13) ]))
    },
    "E-ERROR-NEVER-GENERATED" => lambda {
      static_codes(item("error_catalogue" => item["error_catalogue"] + [ { "code" => "never_seen", "description_it" => "Mai.", "message_it" => "Controlla.", "implicates" => [] } ]))
    },
    "E-ACCEPTS-RANDOM" => lambda {
      permissive = Grading::Result.new(verdict: "correct", grader: "closed")
      Grading.stub(:grade_spec, ->(_s, _r, **) { permissive }) { static_codes(item) }
    },
    "E-STEP-INCONSISTENT" => -> { static_codes(good_instance_with { |i| i["solution"]["final"] = "x = 9" }) },
    "E-GEN-NONDETERMINISTIC" => lambda {
      chrome_codes(gen(F::GENERATOR.sub('"Risolvi $x+" + a', '"Risolvi (" + self.performance.mark("m").startTime + ") $x+" + a')))
    },
    "E-GEN-THROW" => -> { chrome_codes(gen("export function generate(seed, rng) { throw new Error('boom'); }")) },
    "E-GEN-TIMEOUT" => lambda {
      slow = F::GENERATOR.sub("const a = rng.int(2, 40);", "let s = 0; for (let i = 0; i < 4e8; i++) s += i; const a = rng.int(2, 40);")
      Validation::Rules.with(generator: { generate_timeout_ms: 5 }) { chrome_codes(gen(slow)) }
    },
    "E-GEN-SCHEMA" => -> { chrome_codes(gen("export function generate(seed, rng) { return { display: { stem_it: 'x' + seed }, answer: String(seed) }; }")) },
    "E-GEN-POOL" => lambda {
      few = F::GENERATOR.sub("const a = rng.int(2, 40);", "const a = 2 + (seed % 3);").sub("const c = a + rng.int(2, 60);", "const c = a + 7;")
      chrome_codes(gen(few))
    },
    "E-VERIFY-MISSING" => -> { chrome_codes(F.generated_files(verify: nil)) },
    "E-VERIFY-REJECTS" => -> { chrome_codes(gen(F::GENERATOR, verify: "export function verify(instance) { return { ok: false }; }")) },
    "E-VERIFY-STALE" => lambda {
      chrome_codes(gen(F::GENERATOR, verify: "export function verify(instance) { return { ok: false }; }"), verify_inherited: true)
    },
    "E-VERIFY-VACUOUS" => -> { chrome_codes(gen(F::GENERATOR, verify: "export function verify(instance) { return { ok: true }; }")) },
    "E-POOL-REDO" => lambda {
      blueprint_codes { |d| d["entries"][0]["items"] = [ "r0a" ] }
    },
    "E-BLUEPRINT-ENTRIES" => -> { blueprint_codes { |d| d["entries"] = d["entries"].first(3) } },
    "E-ITEM-NOT-PASSED" => -> { blueprint_codes(items: ->(id) { BP_ITEMS.key?(id) ? bp_info(id, passed: id != "r1a") : nil }) },
    "E-BLUEPRINT-UNPINNED-DESCENT" => -> { blueprint_codes { |d| d["descent"].pop } },
    # Warnings.
    "W-SHORT-SKILL-CLOSED" => lambda {
      blueprint_codes(items: ->(id) { BP_ITEMS.key?(id) ? bp_info(id).tap { |i| i.kind = "short_answer" if id == "r0a" } : nil })
    },
    "W-STALE-PIN" => lambda {
      blueprint_codes(items: ->(id) { BP_ITEMS.key?(id) ? bp_info(id).tap { |i| i.latest_passed_id = "r0z" if id == "r0a" } : nil })
    },
    "W-RULES-OUTDATED" => lambda {
      blueprint_codes(items: ->(id) { BP_ITEMS.key?(id) ? bp_info(id).tap { |i| i.rules_version = "1" if id == "r0a" } : nil })
    },
    "W-TESTLET-MULTI-SKILL" => lambda {
      blueprint_codes(items: ->(id) { BP_ITEMS.key?(id) ? bp_info(id).tap { |i| i.testlet_skills = [ BP_ITEMS[id], "math.other" ] if id == "r0a" } : nil })
    },
    "W-GUEST-UNAPPROVED" => lambda {
      draft = Validation::Context.new(subject: "math", draft_skill: ->(k) { k == "italian.reading" ? { "key" => k } : nil })
      blueprint_codes(context: draft) { |d| d["entries"][0].merge!("skill" => "italian.reading", "guest_of_subject" => "italian") }
    },
    "W-IMPLICATE-PENDING" => lambda {
      base = F.context
      draft = Validation::Context.new(subject: "math", skill: base.method(:skill).to_proc, graph_present: true, source_line: ->(s, n) { base.source_line(s, n) },
                                      draft_skill: ->(k) { k == "chemistry.draft-skill" ? { "key" => k } : nil })
      static_codes(item("error_catalogue" => [ item["error_catalogue"][0].merge("implicates" => [ "chemistry.draft-skill" ]) ]), context: draft)
    },
    "W-ANSWER-IN-STEM" => -> { static_codes(item("instances" => [ F.number_instance(25, 150, stem: "Risolvi $x+25=150$ sapendo che il risultato e 125."), F.number_instance(4, 13) ], "tests" => { "must_accept" => [], "must_reject" => [], "blank" => "invalid" })) },
    "W-LONGEST-CORRECT" => -> { static_codes(F.choice_item("instances" => (1..4).map { |i| F.choice_instance("una risposta molto lunga numero #{i}", %w[uno due tre]) })) },
    "W-ERROR-UNREACHABLE" => lambda {
      display = { "stem_it" => "Abbina.", "left" => (1..4).map { |i| { "id" => "l#{i}", "text" => "sinistra #{i}" } },
                  "right" => (1..5).map { |i| { "id" => "r#{i}", "text" => "destra #{i}" } } }
      inst = { "display" => display, "answer" => { "l1" => "r1", "l2" => "r2", "l3" => "r3", "l4" => "r4" },
               "errors" => [ { "code" => "sign_error", "value" => { "l1" => "r2", "l2" => "r2", "l3" => "r3", "l4" => "r4" } } ],
               "solution" => { "steps" => [ { "text_it" => "Abbina." } ], "final" => "fatto" } }
      static_codes(item("component" => "matching", "instances" => [ inst, inst.merge("display" => display.merge("stem_it" => "Abbina ancora.")) ],
                        "tests" => { "must_accept" => [], "must_reject" => [], "blank" => "invalid" }))
    },
    "W-GULPEASE" => -> { static_codes(item("prompt" => { "stem_it" => ([ "Paradigmaticamente incontrovertibilmente costituzionalizzabile" ] * 9).join(" ") + "." })) },
    "W-PASSAGE-READABILITY" => lambda {
      passage = ([ "Paradigmaticamente incontrovertibilmente costituzionalizzabile" ] * 9).join(" ") + "."
      subs = (1..5).map { |i| item.slice("skill", "component", "prompt", "error_catalogue", "instances", "tests").merge("id" => "q#{i}") }
      static_codes({ "schema" => "banco.item/1", "schema_version" => 1, "kind" => "testlet", "subject" => "math", "skill" => F::SKILL, "passage_it" => passage,
                     "expected_seconds" => 300, "sub_items" => subs, "sources" => item["sources"] })
    },
    "E-TESTLET-SKILLS" => lambda {
      subs = (1..5).map { |i| item.slice("skill", "component", "prompt", "error_catalogue", "instances", "tests").merge("id" => "q#{i}") }
      subs[1] = subs[1].merge("skill" => F::PREREQ)
      static_codes({ "schema" => "banco.item/1", "schema_version" => 1, "kind" => "testlet", "subject" => "math", "skill" => F::SKILL, "passage_it" => "Un testo breve e chiaro.",
                     "expected_seconds" => 300, "sub_items" => subs, "sources" => item["sources"] })
    },
    "W-ABSOLUTE" => -> { static_codes(item("prompt" => { "stem_it" => "Il risultato e sempre positivo." })) },
    "W-NEGATIVE-STEM" => -> { static_codes(item("prompt" => { "stem_it" => "Quale frase non e corretta?" })) },
    "W-DECIMAL-POINT" => -> { static_codes(item("prompt" => { "stem_it" => "Il prezzo e 3.5 euro." })) },
    "W-SELF-CERT" => -> { static_codes(item("prompt" => { "stem_it" => "Ho verificato il calcolo." })) },
    "W-SCOPE-MARKER" => lambda {
      doc = JSON.parse(JSON.generate(F::GRAPH))
      context = Validation::Context.new(subject: "math", source_line: ->(s, n) { (l = F::LINES.dig(s, n)) && s == "prima-test" ? l.merge(block_marker: "★") : l })
      Validation::Rules.with(coverage: { prima_source: "prima-test" }) { Validation::GraphChecks.call(doc, subject: "math", context: context).map(&:code).uniq }
    },
    "W-REF-OTHER-SUBJECT" => lambda {
      doc = JSON.parse(JSON.generate(F::GRAPH))
      lines = { 1 => "Italiano", 2 => "Italiano", 3 => "Storia" }
      %w[math.integer-operations math.fractions-operations math.linear-equation-integer].each_with_index do |key, i|
        doc["skills"].find { |s| s["key"] == key }["refs"][0].merge!("line" => i + 1, "fragment" => F::LINES.dig("seconda-test", 1)[:text])
      end
      context = Validation::Context.new(subject: "math", source_line: ->(_s, _n) { { text: F::LINES.dig("seconda-test", 1)[:text], origin: "pdf" } },
                                        source_section: ->(_s, n) { lines[n] })
      Validation::GraphChecks.call(doc, subject: "math", context: context).map(&:code).uniq
    },
    "W-GRAPH-READABILITY" => lambda {
      doc = JSON.parse(JSON.generate(F::GRAPH))
      doc["skills"][0]["errors"] = [ { "code" => "long_one", "description_it" => ("parola " * 30).strip + ".", "implicates" => [] } ]
      Validation::GraphChecks.call(doc, subject: "math", context: F.context).map(&:code).uniq
    },
    "W-GRAPH-DEFERRED-APPROVED" => lambda {
      doc = JSON.parse(JSON.generate(F::GRAPH))
      doc["skills"][0]["deferred_prerequisites"] = [ { "skill" => "italian.reading", "reason_it" => "Serve la lettura." } ]
      context = Validation::Context.new(subject: "math", source_line: ->(src, n) { F::LINES.dig(src, n) }, approved_skill: ->(k) { k == "italian.reading" ? { "key" => k } : nil })
      Validation::GraphChecks.call(doc, subject: "math", context: context).map(&:code).uniq
    },
    "W-TESTLET-LEAK" => lambda {
      long = "il contratto e annullabile per incapacita"
      subs = (1..5).map do |n|
        key = n == 1 ? long : "chiave numero #{n} del tutto diversa"
        ds = n == 2 ? [ long, "nove", "undici" ] : %w[tredici nove undici]
        F.choice_item.slice("skill", "component", "prompt", "error_catalogue", "tests", "choice_only_reason_it").merge(
          "id" => "q#{n}", "instances" => Array.new(3) { F.choice_instance(key, ds) }
        )
      end
      static_codes({ "schema" => "banco.item/1", "schema_version" => 1, "kind" => "testlet", "subject" => "math", "skill" => F::SKILL,
                     "passage_it" => "Un breve testo di prova.", "expected_seconds" => 300, "sub_items" => subs,
                     "sources" => [ { "kind" => "inferred", "ref" => "prova", "fragment" => "x" } ] })
    },
    "W-MESSAGE-GIVES-KEY" => lambda {
      leaky = F.choice_item
      leaky["instances"][0] = F.choice_instance("sette unita di massa", %w[tredici nove undici])
      leaky["error_catalogue"][0]["message_it"] = "Quindi la risposta e sette unita di massa."
      static_codes(leaky)
    },
    "E-SUPPORT-LEAK" => lambda {
      static_codes(item("instances" => [ F.number_instance(25, 150), F.number_instance(4, 13) ], "steps_it" => [ "Leggi.", "Il risultato e 125." ],
                        "tests" => { "must_accept" => [], "must_reject" => [], "blank" => "invalid" }))
    },
    "W-STEPS-METHOD" => -> { static_codes(item("steps_it" => [ "Leggi la consegna.", "Scomponi i termini." ])) },
    "E-HINTS" => -> { static_codes(F.practice_item.tap { |i| i.delete("hints_it") }) },
    "E-HINT-KEY" => lambda {
      # the key of the first instance is 11 and its display shows 2 and 13
      static_codes(F.practice_item({ "hints_it" => [ "Guarda il termine noto.", "Il risultato e 11." ] }))
    },
    "W-HINT-OPTION" => -> { static_codes(F.choice_item.merge("kind" => "practice_item", "level" => 1, "hints_it" => [ "Pensa alla regola.", "La risposta giusta e sette." ])) },
    "W-SOLUTION-STORED-ORDER" => lambda {
      bad = F.choice_instance("sette", %w[tredici nove undici]).tap { |i| i["solution"]["steps"] = [ { "text_it" => "Dall'alto, quella non va bene." } ] }
      static_codes(F.choice_item("instances" => [ bad, F.choice_instance("otto", %w[quattro sei dieci]) ]))
    },
    "E-PRACTICE-POOL" => -> { static_codes(F.practice_item({}, count: 9)) },
    "W-PRACTICE-CODE-SPARSE" => lambda {
      item = F.practice_item
      item["error_catalogue"] << { "code" => "rare", "description_it" => "Raro.", "message_it" => "Controlla.", "implicates" => [] }
      item["instances"][0]["errors"] << { "code" => "rare", "value" => "99" }
      static_codes(item)
    },
    "E-BLUEPRINT-PRACTICE-ITEM" => lambda {
      practice = ->(id) { Validation::BlueprintChecks::ItemInfo.new(id: id, skills: [ BP_ITEMS.fetch(id) ], passed: true, kind: "practice_item", instances: (1..4).map { |i| { fingerprint: "#{id}-#{i}", low_guess: true } }) }
      blueprint_codes(items: ->(id) { BP_ITEMS.key?(id) ? (id == "r1a" ? practice.call(id) : bp_info(id)) : nil })
    },
    # a blueprint pins a writing task (D-407)
    "E-BLUEPRINT-WRITING-ITEM" => lambda {
      writing = ->(id) { Validation::BlueprintChecks::ItemInfo.new(id: id, skills: [ BP_ITEMS.fetch(id) ], passed: true, kind: "short_answer", writing: true, instances: (1..4).map { |i| { fingerprint: "#{id}-#{i}", low_guess: true } }) }
      blueprint_codes(items: ->(id) { BP_ITEMS.key?(id) ? (id == "r1a" ? writing.call(id) : bp_info(id)) : nil })
    },
    # a writing task whose word range runs backwards (D-407)
    "E-WRITING-RANGE" => lambda {
      found = Validation::Findings.new
      Validation::ItemChecks.writing_range({ "kind" => "short_answer", "words_min" => 90, "words_max" => 60 }, found)
      found.map(&:code).uniq
    },
    "W-MATH-LAST-NOTE" => lambda {
      findings = Validation::Findings.new
      ctx = Lessons::Blocks::Context.new(subject: "math", findings: findings)
      math = { "n" => 2, "type" => "math", "lines" => [ { "tex" => "a = b" }, { "tex" => "a + c = b + c", "note_it" => "aggiungi c" }, { "tex" => "x = y", "note_it" => "perché le due parti restano uguali" } ] }
      ctx.at("/cards/2/blocks/1", 7) { Lessons::Blocks::Simple.check(math, ctx) }
      findings.map(&:code).uniq
    },
    "W-BLANK-STEP-DATUM" => lambda {
      found = []
      out = Struct.new(:found) { def at(*, **) = yield; def add(code, *) = found << code; def path = "/cards/0/blocks/1" }.new(found)
      blank = { "component" => "number", "prompt_it" => "Che numero compare in C3?", "answer" => "5", "errors" => [], "explain_it" => "40 diviso 8 fa 5." }
      steps = [ { "do_it" => "Leggi il codice in C3.", "why_it" => "Dice che c'è una divisione per zero." },
                { "do_it" => "Scrivi 8 in B3.", "why_it" => "Ora il divisore non è zero.", "blank" => blank } ]
      example = { "type" => "example", "n" => 2, "problem_it" => "In C3 compare un errore.", "steps" => steps, "result_it" => "Fatto." }
      Lessons::Blocks::Example.blank_data({ "n" => 1, "title_it" => "Esempio", "blocks" => [ example ] }, "/cards/0", out)
      found.uniq
    },
    "W-CALCULATOR" => lambda {
      business = item("subject" => "business", "skill" => "business.invoice")
      static_codes(business, context: F.context(subject: "business", extra_skills: { "business.invoice" => { "key" => "business.invoice" } }))
    },
    # D-402: the bilingual courses; the golden item of slice 0 (english, two instances) is the good copy, each case breaks it once.
    "E-LANG-BILINGUAL-REQUIRED" => lambda {
      lang_codes { |i| i.delete("bilingual") }
    },
    "E-LANG-BILINGUAL-FLAG" => -> { lang_codes { |i| i.delete("bilingual") } },
    "E-LANG-PAIR-MISSING" => -> { lang_codes { |i| i.delete("answer_format_it") } },
    "E-LANG-PAIR-ORPHAN" => -> { lang_codes { |i| i["prompt"].delete("stem_en") } },
    "E-LANG-PAIR-SHAPE" => -> { lang_codes { |i| i["answer_format_it"] = "Prima riga.\n\nSeconda riga." } },
    "E-LANG-PAIR-CONFLICT" => lambda {
      found = Validation::Findings.new
      Validation::Bilingual.check(found, { "text_en" => "The book is on the table", "text_it" => "Il libro è sul tavolo", "again" => { "text_en" => "The book is on the table", "text_it" => "Il quaderno è sul tavolo" } }, lang: "en")
      found.map(&:code).uniq
    },
    "W-LANG-PAIR-CONFLICT" => lambda {
      found = Validation::Findings.new
      Validation::Bilingual.check(found, { "text_en" => "The book", "text_it" => "Il libro", "again" => { "text_en" => "The book", "text_it" => "Il quaderno" } }, lang: "en")
      found.map(&:code).uniq
    },
    "E-LANG-TRANSLATION-LANG" => -> { lang_codes { |i| i["prompt"]["stem_it"] = "Choose the two words that fill the gaps, in the order." } },
    "E-LANG-TRANSLATION-COPY" => -> { lang_codes { |i| i["prompt"]["stem_it"] = i["prompt"]["stem_en"] } },
    # a tiles check whose time phrase could stand elsewhere, the order neither accepted nor declared (D-402, round 8)
    "W-TILE-ORDER" => lambda {
      found = Validation::Findings.new
      ctx = Lessons::Blocks::Context.new(subject: "spanish", findings: found)
      tiles = %w[Mi hermana se ducha por la mañana duchan].each_with_index.map { |t, i| { "id" => (97 + i).chr, "text_es" => t } }
      Lessons::Blocks::TileOrder.check({ "component" => "tiles", "tiles" => tiles, "answer" => %w[a b c d e f g] }, ctx)
      found.map(&:code).uniq
    },
    # an accepted order that moves the capital tile away from the start (D-408, round 10)
    "E-TILE-ACCEPT-FORM" => lambda {
      found = Validation::Findings.new
      ctx = Lessons::Blocks::Context.new(subject: "english", findings: found)
      tiles = [ { "id" => "a", "text_en" => "When the bus arrived," }, { "id" => "b", "text_en" => "we were waiting" }, { "id" => "c", "text_en" => "in the rain." } ]
      Lessons::Blocks::TileOrder.check({ "component" => "tiles", "tiles" => tiles, "answer" => %w[a b c], "accept" => [ %w[c a b] ] }, ctx)
      found.map(&:code).uniq
    },
    "W-TOPIC-LANG-MIXED" => lambda {
      found = Validation::Findings.new
      subject = Struct.new(:key).new("english")
      lesson = Struct.new(:body).new({ "bilingual" => true })
      Validation::TopicChecks.mixed({ "key" => "topic.english.x" }, { "title_it" => "Titolo" }, subject, lesson, [ { skill: "s", pins: [ { key: "i", bilingual: false } ] } ], found)
      found.map(&:code).uniq
    },
    # a second line with ___ that the frame does not read as the instruction (D-402, §4.3)
    "W-LANG-FRAME-BLANK" => lambda {
      lang_codes("item_blank.json") do |i|
        i["instances"][0]["display"].merge!("stem_en" => "Fill ___ with one word.\nShe ___ to school by bus.", "stem_it" => "Riempi ___ con una parola.\nLei ___ a scuola in autobus.")
      end
    },
    # the prompt of a check in an exercise with two checks starts with «a)»: the page draws the label itself (D-402, round 6)
    "W-CHECK-LABEL-DOUBLED" => lambda {
      checks = [ "a) Which word fits?", "Which one is right?" ].map do |prompt|
        "      - component: choice\n        prompt_en: \"#{prompt}\"\n        prompt_it: \"Quale parola va bene?\"\n        options:\n          - {id: a, text_en: \"drinks\"}\n          - {id: b, text_en: \"drink\"}\n        answer: b\n"
      end
      md = Rails.root.join("test/fixtures/lang/lesson_en_more.md").read.sub(/^    check:\n(?:      .*\n)+?(?=    solution_en)/, "    checks:\n#{checks.join}")
      Validation::LessonChecks.call(md, subject: "english", context: Lesson2Fixtures.context("english")).findings.map(&:code).uniq
    },
    # a check whose key, four words or more, is printed in the same card before it (D-416)
    "W-CHECK-ANSWER-IN-CARD" => lambda {
      found = Validation::Findings.new
      key = "il fiume più lungo d'Italia"
      card = { "title_it" => "Il Po", "blocks" => [ { "type" => "text", "text_it" => "Il Po è #{key}." },
                                                   { "type" => "check", "component" => "normalized_text", "prompt_it" => "Scrivi.", "answer" => key } ] }
      Lessons::Blocks::CardCopy.card(card, "/cards/0", Lessons::Blocks::Context.new(subject: "geography", findings: found))
      found.map(&:code).uniq
    },
    # a [[en:..]] span in an English text of the golden lesson (slice 3's lesson checks)
    "W-LANG-SPAN-REDUNDANT" => lambda {
      md = Rails.root.join("test/fixtures/lang/lesson_en.md").read.sub("no -s, no to.", "no [[en:fish]] now.")
      Validation::LessonChecks.call(md, subject: "english", context: Lesson2Fixtures.context("english")).findings.map(&:code).uniq
    }
  }.freeze

  test "every code M5 owns has a fixture in the table" do
    expected = self.class.owned_codes + Validation::Codes.all.keys.grep(/\AW-/) - PHASE_1B - LESSON2
    assert_empty expected - CASES.keys, "codes without a fixture"
    assert_empty CASES.keys - Validation::Codes.all.keys, "fixtures for codes that are not in the registry"
  end

  CASES.each do |code, run|
    test "fixture for #{code} produces it" do
      assert_includes instance_exec(&run), code
    end
  end

  test "the good fixture passes with 24 instances" do
    require_chrome!
    files = F.generated_files
    result = Validation::ItemRunner.new(files: files, context: F.context, harness_token: stage_token(files)).call
    assert_equal "passed", result.status, result.findings.map(&:to_h).inspect
    assert_equal 24, result.instances.size
    assert_empty result.findings.errors
  end
end
