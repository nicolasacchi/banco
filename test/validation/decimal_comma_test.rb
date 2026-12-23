require "test_helper"
require_relative "../support/lesson2_fixtures"
require_relative "../support/validation_fixtures"

# W-MATH-DECIMAL-COMMA (D-411): `$1,5$` is drawn «1, 5» by KaTeX; a decimal is written `1{,}5`. The pages rewrite the bare comma (items/decimal_comma.js), so this
# only keeps a NEW text clean: a lesson text or math block, and the display, solution and hints of an item instance.
class DecimalCommaTest < ActiveSupport::TestCase
  F = ValidationFixtures
  L = Lesson2Fixtures
  CODE = "W-MATH-DECIMAL-COMMA".freeze

  def bare(text) = Validation::DecimalComma.bare(text)

  test "a comma between two digits inside a formula is found, a list, a written {,} and a chemistry group are not" do
    assert_equal [ "1,5" ], bare("Vale $1,5$.")
    assert_equal [ "6 \\cdot 2,5 = 15" ], bare("Fa $6 \\cdot 2,5 = 15$ in tutto.")
    assert_equal [ "\\frac{3,25}{4}", "0,75" ], bare("$\\frac{3,25}{4}$ e $0,75$")
    assert_empty bare("Vale $1{,}5$.")
    assert_empty bare("Il punto $(2; 4)$ e la coppia $1, 2$ e $a,b$.")
    assert_empty bare("Costa 1,5 euro fuori dalla formula $x$.")
    assert_empty bare("Reagisce $\\ce{Na2O, 1,5 mol}$ e $\\pu{1,5 mol}$.")
    assert_equal [ "\\ce{H2O} = 1,5" ], bare("Vale $\\ce{H2O} = 1,5$.")
    assert_empty bare("Nessuna formula, 1,5.")
  end

  test "the code is a warning" do
    assert_equal "warning", Validation::Codes.all.fetch(CODE)["severity"]
  end

  def lesson_findings
    parsed = L.check(L.read("base.md")).parsed
    parsed.body = Marshal.load(Marshal.dump(parsed.body))
    yield parsed.body["cards"]
    found = Validation::Findings.new
    Validation::Lesson2Checks::Run.new(parsed, "math", L.context("math"), found).call
    found.select { |f| f.code == CODE }
  end

  test "a lesson text and a math block with a bare decimal comma warn once, naming the line; the clean form is quiet" do
    got = lesson_findings { |cards| cards[1]["blocks"] = [ { "n" => 1, "type" => "text", "line" => 41, "text_it" => "Pesa $1,5$ kg." } ] + cards[1]["blocks"].reject { |b| b["type"] == "text" } }
    assert_equal [ "/cards/1/blocks/0/text_it" ], got.map(&:field)
    assert_match(/\Aline 41: /, got.first.message)
    assert_empty(lesson_findings { |cards| cards[1]["blocks"] = [ { "n" => 1, "type" => "text", "line" => 41, "text_it" => "Pesa $1{,}5$ kg e $(2; 4)$." } ] + cards[1]["blocks"].reject { |b| b["type"] == "text" } })
    math = lesson_findings do |cards|
      cards[1]["blocks"] = [ { "n" => 1, "type" => "math", "line" => 50, "lines" => [ { "tex" => "6 \\cdot 2,5 = 15" }, { "tex" => "x = 2{,}5" } ] } ] + cards[1]["blocks"].reject { |b| b["type"] == "math" }
    end
    assert_equal [ "/cards/1/blocks/0/lines/0/tex" ], math.map(&:field)
  end

  def unit(component = "number")
    Validation::Units::Unit.new(path: "", skill: F::SKILL, component: component, body: { "kind" => "diagnosis_item" }, generator: false, instances: [])
  end

  def item_findings(inst)
    Validation::InstanceChecks.new(unit, context: F.context).call(inst, label: "/instances/3").select { |f| f.code == CODE }
  end

  def number(stem, final: "Fatto.", steps: "Ragiona.")
    { "display" => { "stem_it" => stem }, "answer" => "7", "errors" => [], "solution" => { "steps" => [ { "text_it" => steps } ], "final" => final } }
  end

  test "an item's stem, step and final with a bare decimal comma warn at their own path, the clean texts do not" do
    got = item_findings(number("Quanto fa $6 \\cdot 2,5$?", final: "Vale $15,5$.", steps: "Calcola $0,5 + 7$, poi."))
    assert_equal %w[/instances/3/display/stem_it /instances/3/solution/final /instances/3/solution/steps/0/text_it], got.map(&:field).sort
    assert_empty item_findings(number("Quanto fa $6 \\cdot 2{,}5$? E $(2; 4)$?", final: "Vale $15{,}5$.", steps: "Calcola $0{,}5 + 7$, poi."))
  end
end
