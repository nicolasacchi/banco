require "test_helper"

# D-415: the visible label of a number field says how to write the number before the student types: «Scrivi il numero con le cifre». A number word
# («tre», «nove») gets «Scrivi solo il numero», which is right by design, so the label has to tell him first. The label is drawn by items/number.js above
# the box (a practice item, the entry test, the lessons' checks and «Prova tu» all use it); the three variants are the plain number, the whole number
# and the scientific notation.
class NumberFieldLabelTest < ActiveSupport::TestCase
  KEYS = %w[number_label number_integer_label number_scientific_label].freeze

  test "every number field label says to write the number with the digits, in Italian and in English" do
    KEYS.each do |key|
      assert_match(/\AScrivi il numero(?: intero)? con le cifre/, I18n.t("items.#{key}", locale: :it), "it #{key}")
      assert_match(/\AWrite the (?:whole )?number in digits/, I18n.t("items.#{key}", locale: :en), "en #{key}")
    end
  end

  test "the English labels have no Italian word and the plain label still tells how to write a decimal" do
    KEYS.each { |key| assert_no_match(/\b(?:scrivi|numero|cifre|virgola)\b/i, I18n.t("items.#{key}", locale: :en), key) }
    assert_includes I18n.t("items.number_label", locale: :it), "Per i decimali usa la virgola."
    assert_not_includes I18n.t("items.number_integer_label", locale: :it), "decimali", "a whole-number check says nothing of decimals (D-335)"
  end

  test "the help of a number field starts with the same instruction" do
    assert_equal "Scrivi solo il numero, con le cifre.", I18n.t("sitting.help.number", locale: :it).first
    assert_equal "Write only the number, in digits.", I18n.t("sitting.help.number", locale: :en).first
  end

  test "items/number.js draws the label above the box and in its aria-label, whichever key it takes" do
    source = Rails.root.join("app/javascript/items/number.js").read
    assert_includes source, "number_scientific_label"
    assert_includes source, "number_integer_label"
    assert_includes source, %(el("label", { for: id, class: "hint", text: labelOf(part, ctx.t) }))
  end
end
