require "test_helper"

# D-421: hyphen look-alikes, a name with its symbol in parentheses, Italian lead-ins and articles, and a blank glued to an elided word.
# The cases of the production answers are also in test/fixtures/grading/vectors.json (text-r15-*, frame-elision-*).
class Round15bTest < ActiveSupport::TestCase
  def grade(answer, given, subject: "biology", **item)
    Grading::Closed.grade(Grading::Spec.new(component: "normalized_text", subject: subject, answer: answer, **item), given)
  end

  test "the answer that is right as typed is returned as it is, with the matched entry of the key" do
    graded = grade("carbonio", "carbonio")
    assert_equal({ kind: "key", value: "carbonio" }, graded.matched)
  end

  test "a name with its symbol is graded again as the name; a wrong name is still wrong and its error value counts" do
    assert_equal "correct", grade("carbonio", "Carbonio (C)").verdict
    assert_equal "correct", grade("carbonio", "C (carbonio)").verdict
    assert_equal "wrong", grade("carbonio", "azoto (N)").verdict
    graded = grade("carbonio", "azoto (N)", errors: [ { "code" => "confuses_elements", "value" => "azoto" } ])
    assert_equal [ "confuses_elements" ], graded.error_codes
    assert_equal "wrong", grade("carbonio", "carbonio (elemento chimico)").verdict
    # the other part being a declared error value is no pass: the typical error is the grading
    assert_equal [ "confuses_elements" ], grade("C", "azoto (C)", errors: [ { "code" => "confuses_elements", "value" => "azoto" } ]).error_codes
    assert_equal "correct", grade("C", "azoto (C)").verdict
  end

  test "a lead-in and an article are dropped outside the language courses only, and never a negation" do
    assert_equal "correct", grade("saccarosio", "è il saccarosio").verdict
    assert_equal "correct", grade("maltasi", "l'enzima si chiama maltasi").verdict
    assert_equal "wrong", grade("saccarosio", "non è il saccarosio").verdict
    assert_equal "wrong", grade("saccarosio", "è il saccarosio", subject: "italian").verdict
    assert_equal "wrong", grade("è il saccarosio", "saccarosio").verdict
  end

  test "a blank glued to an elided word is filled without a space and the sentence is read at the apostrophe" do
    frame = Grading::Frame.from_stem("Pago l'___ subito.")
    assert_equal "Pago l'ordine subito.", frame.fill("ordine")
    assert_equal %w[pago l], frame.prefix
    assert_equal "ordine", frame.part("Pago l’ordine subito.")
    assert_equal "Pago l'ordine", Grading::Frame.from_stem("Pago l'___").fill("ordine")
  end

  test "an English contraction or a filler that opens with an apostrophe behaves as before" do
    frame = Grading::Frame.from_stem("My aunt ___ a red car.")
    assert_equal "My aunt's got a red car.", frame.fill("'s got")
    assert_equal "My aunt has got a red car.", frame.fill("has got")
    frame = Grading::Frame.from_stem("They ___ know it.")
    assert_equal "don't", frame.part("They don't know it.")
    assert_equal %w[they], frame.prefix
  end
end
