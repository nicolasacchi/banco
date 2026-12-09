require "test_helper"

# D-421: what the number grader reads besides the number (vectors `number-r15-*` carry the cases; these pin what they cannot say).
class NumberRound15Test < ActiveSupport::TestCase
  def spec(answer: 2, texts: [], **opts) = Grading::Spec.new(component: "number", answer: answer, item_texts: texts, **opts)

  test "the recorder's note names the words the item's own phrase carried, nothing for circa, a stop or a bare number" do
    s = spec(texts: [ "Quanti legami a idrogeno?" ])
    assert_equal "legami a idrogeno", Grading::Closed::Numbers.own_unit_word(s, "2 legami a idrogeno.")
    assert_nil Grading::Closed::Numbers.own_unit_word(s, "circa 2")
    assert_nil Grading::Closed::Numbers.own_unit_word(s, "2.")
  end

  test "a foreign word of a phrase is named when it stands alone after the number" do
    r = Grading::Closed::Numbers.grade(spec(texts: [ "Quanti legami?" ]), "2 gatti")
    assert_equal [ "extra_word", "gatti" ], [ r.invalid_code, r.invalid_detail ]
  end

  test "unit_key: Italian pairs that change a letter are one word, scale words stay apart" do
    key = Grading::Closed::Numbers.method(:unit_key)
    [ %w[dominio domini], %w[orario orari], %w[banco banchi], %w[occhio occhi], %w[luogo luoghi], %w[amica amiche], %w[riga righe], %w[minuto minuti] ].each do |a, b|
      assert_equal key.(a), key.(b), "#{a}/#{b}"
    end
    assert_equal 3, %w[mila milioni miliardi].map { |w| key.(w) }.uniq.size
  end
end
