require "test_helper"

# D-416: the grader's message for a number never carries a fixed example (it could be the item's key); the thousands one shows the student's own
# number without the separators. Also the leading «€» of a declared € unit and the degree sign of a declared °C (vectors have the verdicts).
class NumberMessagesTest < ActiveSupport::TestCase
  def number(value, answer:, **opts)
    Grading::Closed::Numbers.grade(Grading::Spec.new(component: "number", answer: answer, **opts), value)
  end

  test "a dot that groups thousands is answered with the student's own number, never the key" do
    r = number("5.100,00", answer: "5300,00")
    assert_equal "thousands_separator", r.invalid_code
    assert_equal "Scrivi 5100,00, senza punti né spazi tra le cifre.", r.message_it
    refute_includes r.message_it, "5300"
  end

  test "spaced thousands, a sign and a wrapper are rewritten as typed" do
    assert_equal "Scrivi -12500, senza punti né spazi tra le cifre.", number("-12 500", answer: 7).message_it
    assert_equal "Scrivi 5300, senza punti né spazi tra le cifre.", number("n = 5.300", answer: 7).message_it
  end

  test "the English twin has the same shape" do
    I18n.with_locale(:en) { assert_equal "Write 5100,00, without dots or spaces between the digits.", number("5.100,00", answer: "5300,00").message_it }
  end

  test "a thousands refusal with no number to show (the expression checker) names no number" do
    assert_equal "Scrivi il numero senza punti né spazi tra le cifre.", Grading::Result.message("thousands_separator")
  end

  test "no number message of either language holds a digit" do
    %w[unreadable_number unreadable_fraction use_comma thousands_separator].each do |code|
      %i[it en].each do |locale|
        I18n.with_locale(locale) { refute_match(/\d/, Grading::Result.message(code), "#{locale} #{code}") }
      end
    end
  end

  test "a leading € is read like a trailing one, only for a declared € unit" do
    assert_equal "correct", number("€ 273,00", answer: 273, unit: "€").verdict
    assert_equal "273", number("€273", answer: 273, unit: "€").normalized
    assert_equal "unreadable_number", number("€ 273", answer: 273).invalid_code
  end
end
