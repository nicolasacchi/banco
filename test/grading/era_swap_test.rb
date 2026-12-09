require "test_helper"

# D-421: the right number of a year with the wrong era is a chronology mistake, never a typo. Vectors: test/fixtures/grading/vectors.json (text-r15-era-*).
class EraSwapTest < ActiveSupport::TestCase
  def spec(answer, accept: [], subject: "history", **item)
    Grading::Spec.new(component: "normalized_text", subject: subject, answer: answer, accept: accept, spelling_policy: "near", **item)
  end

  LIVE_ACCEPT = [ "nel 1492", "il 1492", "l'anno 1492", "anno 1492", "1492 d.C." ].freeze

  test "era_swap? is true for the number of the key or of an accepted year with the other era" do
    live = spec("1492", accept: LIVE_ACCEPT)
    assert Grading::Closed::Text.era_swap?(live, "1492 a.C.")
    assert Grading::Closed::Text.era_swap?(live, "nel 1492 aC")
    assert Grading::Closed::Text.era_swap?(live, "circa 1492 A.C.")
    refute Grading::Closed::Text.era_swap?(live, "1492 d.C.")
    refute Grading::Closed::Text.era_swap?(live, "1492")
    refute Grading::Closed::Text.era_swap?(live, "1493 a.C."), "another number is another mistake"
    refute Grading::Closed::Text.era_swap?(live, "Colombo")
    assert Grading::Closed::Text.era_swap?(spec("44 a.C."), "44 d.C.")
    assert Grading::Closed::Text.era_swap?(spec("44 a.C."), "nel 44"), "a missing era is d.C."
    refute Grading::Closed::Text.era_swap?(spec("44 a.C."), "44 a.C.")
  end

  test "a missing era is a.C. on the key side when the item speaks of a.C., never on the answer side" do
    stem = spec("44", prompt_stem: "In che anno a.C. muore Cesare?")
    assert Grading::Closed::Text.era_swap?(stem, "44 d.C.")
    assert Grading::Closed::Text.era_swap?(stem, "il 44")
    refute Grading::Closed::Text.era_swap?(stem, "44 a.C.")
    refute Grading::Closed::Text.era_swap?(spec("44"), "44 d.C."), "no a.C. anywhere: the key is d.C."
    refute Grading::Closed::Text.era_swap?(spec("44"), "44")
  end

  test "a language course never reads a year" do
    refute Grading::Closed::Text.era_swap?(spec("1492", subject: "english"), "1492 a.C.")
  end

  test "the grading is wrong, never a near miss, and says era_swap; a declared error value and a real typo keep their reading" do
    live = spec("1492", accept: LIVE_ACCEPT)
    graded = Grading::Closed.grade(live, "1492 a.C.")
    assert_equal "wrong", graded.verdict
    assert_equal "era_swap", graded.observation
    assert_equal "wrong", Grading::Closed.grade(live, "nel 1492 a.C.").verdict
    assert_equal "correct", Grading::Closed.grade(live, "nel 1492 d.C.").verdict
    swapped = spec("1492", accept: LIVE_ACCEPT, errors: [ { "code" => "end_date_swap", "value" => "1492 a.C." } ])
    assert_equal [ "end_date_swap" ], Grading::Closed.grade(swapped, "1492 a.C.").error_codes
    assert_equal "near_miss", Grading::Closed.grade(live, "1429 d.C.").verdict
    assert_equal "near_miss", Grading::Closed.grade(spec("1492", accept: LIVE_ACCEPT, subject: "english"), "1492 a.C.").verdict
  end

  test "near_kind is :era for the swap, before any typo or one-word reading" do
    live = spec("1492", accept: LIVE_ACCEPT)
    assert_equal :era, Practice::Instances.near_kind(live, "wrong", "1492 a.C.")
    assert_equal :era, Practice::Instances.near_kind(live, "wrong", "1492 a.c")
    assert_equal :typo, Practice::Instances.near_kind(live, "wrong", "1942"), "a real typo is still a typo"
    assert_nil Practice::Instances.near_kind(live, "correct", "1492 a.C.")
    assert_equal :one_word, Practice::Instances.near_kind(spec("1492", subject: "english"), "wrong", "1492 a.C."), "a language course reads no year"
  end

  test "the era keeps a wrong try wrong (W) and has its own line" do
    assert_equal :unrecognised, Practice::Outcome.call(evidence_key: "wrong", aided: false, near: :era)
    assert_equal :unrecognised, Practice::Outcome.call(evidence_key: "wrong", aided: true, near: :era)
    assert_equal :W, Practice::Outcome.evidence(:unrecognised)
    line = Practice::Messages.feedback(:unrecognised, near: :era)
    assert_equal I18n.t("practice.era_swap"), line
    assert_includes line, "a.C."
    refute_equal I18n.t("practice.unrecognised"), line
    assert_equal I18n.t("practice.second_wrong"), Practice::Messages.feedback(:unrecognised, near: :era, closing: true)
    assert_equal({ message_it: line }, Practice::Messages.feedback_keys(:unrecognised, nil, near: :era))
    I18n.with_locale(:en) { assert_includes Practice::Messages.feedback(:unrecognised, near: :era), "before Christ" }
  end
end
