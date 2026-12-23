require "test_helper"
require_relative "../support/validation_fixtures"

# D-422: E-ITEM-SPAN, a span an exercise's page prints with its brackets.
class ItemSpansTest < ActiveSupport::TestCase
  F = ValidationFixtures

  def spans(node)
    found = Validation::Findings.new
    Validation::ItemSpans.call(node, found)
    found.map(&:field)
  end

  test "an exercise draws [[it:..]] and [[code:..]], every other span is refused where the student reads it" do
    assert_empty spans("hints_it" => [ "Leggi [[it:parlare]] e la riga [[code:x = x + 1]]." ])
    assert_equal [ "/hints_it/0" ], spans("hints_it" => [ "La forma [[es:hablo]] è del presente." ])
    assert_equal [ "/prompt/stem_it" ], spans("prompt" => { "stem_it" => "Che cos'è il [[g:soggetto]]?" })
    assert_equal [ "/instances/0/solution/steps/0/text_it" ], spans("instances" => [ { "solution" => { "steps" => [ { "text_it" => "Il [[od|it:complemento]] segue." } ] } } ])
    assert_equal [ "/instances/0/display/options/1/text" ], spans("instances" => [ { "display" => { "options" => [ { "text" => "uno" }, { "text" => "[[la:rosa]]" } ] } } ])
  end

  test "an [[it:..]] or [[code:..]] the page cannot close, a blank one and a code line over 40 characters are refused" do
    assert_equal [ "/a" ], spans("a" => "Scrivi [[it:parlare senza chiusura.")
    assert_equal [ "/a" ], spans("a" => "Vuoto: [[it: ]].")
    assert_equal [ "/a" ], spans("a" => "Riga: [[code:#{'x' * 41}]].")
    assert_empty spans("a" => "Riga: [[code:#{'x' * 40}]].")
  end

  test "a catalogue message and a matching's right-hand label draw no span at all" do
    entry = { "code" => "sign_error", "message_it" => "La forma giusta usa [[it:parlare]].", "message_es" => "Usa [[code:x]].", "description_it" => "Dice [[es:hablo]]." }
    assert_equal [ "/error_catalogue/0/message_it", "/error_catalogue/0/message_es" ], spans("error_catalogue" => [ entry ])
    display = { "left" => [ { "id" => "l1", "text" => "Il verbo [[it:essere]]" } ], "right" => [ { "id" => "r1", "text" => "[[it:soggetto]]" } ] }
    assert_equal [ "/instances/0/display/right/0/text" ], spans("instances" => [ { "display" => display } ])
  end

  test "keys, error values, accepted answers, tests, sources and the teacher's notes are not read" do
    item = { "answer" => "[[es:x]]", "errors" => [ { "code" => "c", "value" => "[[es:y]]" } ], "accept" => [ "[[es:z]]" ],
             "tests" => { "must_accept" => [ "[[es:w]]" ] }, "sources" => [ { "fragment" => "[[g:v]]" } ], "teacher_notes_it" => "[[es:u]]" }
    assert_empty spans(item)
  end

  test "the validation of an item fails on a raw span, at its field" do
    result = Validation::ItemRunner.new(files: F.files_for(item = F.practice_item), context: F.context).call
    assert_not_includes result.findings.map(&:code), "E-ITEM-SPAN", item.inspect
    bad = F.practice_item({ "hints_it" => [ F::HINTS[0], "Togli il termine noto, come in [[es:quitar]].", F::HINTS[2] ] })
    result = Validation::ItemRunner.new(files: F.files_for(bad), context: F.context).call
    assert_equal "failed", result.status
    assert_equal [ "/hints_it/1" ], result.findings.select { |f| f.code == "E-ITEM-SPAN" }.map(&:field)
  end

  test "a generated instance is read too, with its seed" do
    unit = Validation::Units.of(F.generated_item).first
    inst = { "display" => { "stem_it" => "Risolvi $x+2=9$ come in [[en:solve]]." }, "answer" => "7",
             "errors" => [ { "code" => "sign_error", "value" => "11" } ], "solution" => { "steps" => [ { "text_it" => "Togli 2." } ], "final" => "x = 7" } }
    found = Validation::InstanceChecks.new(unit, context: F.context).call(inst, label: "generated", seed: 3, generated: true)
    span = found.find { |f| f.code == "E-ITEM-SPAN" }
    assert_equal "generated/display/stem_it", span.field
    assert_equal [ 3 ], span.detail[:seeds]
  end
end
