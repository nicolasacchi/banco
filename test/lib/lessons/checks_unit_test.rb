require "test_helper"

# D-416: a lesson check reads a declared number `unit` as an item does, because both go through Grading::Closed::Numbers. € and euro are one unit: after the
# number, glued or spaced, and (the sign) before it; a lesson check has no stem of its own that says «euro» for the item's unit-word rule to read.
class LessonsChecksUnitTest < ActiveSupport::TestCase
  def check(unit) = { "type" => "check", "component" => "number", "prompt_it" => "Quanto costa in tutto?", "answer" => "216", "unit" => unit }

  def item_verdict(unit, raw)
    spec = Grading::Spec.from_hash("component" => "number", "answer" => 216, "unit" => unit)
    Grading.grade_spec(spec, raw, source: "text").verdict
  end

  def lesson_verdict(unit, raw) = Lessons::Checks.grade(check(unit), raw).verdict

  [ "€", "euro" ].each do |unit|
    [ "216 €", "216 euro", "216€", "216euro", "€ 216", "€216", "216", "216,00 €", "216,00 euro", "€ 216,00", "216 Euro" ].each do |raw|
      test "a lesson check with unit #{unit} reads #{raw.inspect} as right, as an item does" do
        assert_equal "right", lesson_verdict(unit, raw)
        assert_equal "correct", item_verdict(unit, raw)
      end
    end

    test "a lesson check with unit #{unit} keeps a wrong number wrong and another word invalid, as an item does" do
      assert_equal "wrong", lesson_verdict(unit, "217 €")
      assert_equal "wrong", lesson_verdict(unit, "€ 217")
      assert_equal "invalid", lesson_verdict(unit, "216 metri")
      assert_equal "invalid", item_verdict(unit, "216 metri")
    end
  end

  test "euro and the sign are not read for another unit, nor for a check with none" do
    assert_equal "invalid", lesson_verdict("cm", "216 euro")
    assert_equal "invalid", lesson_verdict(nil, "216 €")
    assert_equal "invalid", lesson_verdict(nil, "€ 216")
  end
end
