require "test_helper"
require_relative "../../support/lesson2_fixtures"

# W-CHECK-ANSWER-IN-CARD (D-416): a check whose key, a phrase of four words or more, is printed in the same card before it.
class CardCopyTest < ActiveSupport::TestCase
  KEY = "il fiume più lungo d'Italia"

  Collector = Struct.new(:found) do
    def at(pointer, _line, base: "") = (@at = [ pointer, base ]; yield)
    def add(code, sub, message, **) = found << [ code, @at.first, sub, message ]
  end

  def card(*blocks, title: "Il Po e i fiumi") = { "n" => 1, "title_it" => title, "blocks" => blocks.each_with_index.map { |b, i| b.merge("n" => i + 1) } }
  def text(t) = { "type" => "text", "text_it" => t }
  def typed(answer, over = {}) = { "type" => "check", "component" => "normalized_text", "prompt_it" => "Scrivi.", "answer" => answer }.merge(over)

  def choice(right, wrong = "il Tevere e i suoi affluenti")
    { "type" => "check", "component" => "choice", "prompt_it" => "Quale?", "answer" => "b", "options" => [ { "id" => "a", "text_it" => wrong }, { "id" => "b", "text_it" => right } ] }
  end

  def found(card)
    out = Collector.new([])
    Lessons::Blocks::CardCopy.card(card, "/cards/0", out)
    out.found
  end

  test "a typed key written in a sentence of the card before it is a warning, whatever the case, the accents and the punctuation" do
    hits = found(card(text("Il Po è #{KEY.upcase.sub('PIÙ', 'piu')}, lo sai?"), typed(KEY)))
    assert_equal [ "W-CHECK-ANSWER-IN-CARD" ], hits.map(&:first)
    assert_equal "/cards/0/blocks/1", hits.first[1]
    assert_equal "answer", hits.first[2]
  end

  test "the right option of a choice is the key, the others are not" do
    assert_equal 1, found(card(text("Ricorda: #{KEY}."), choice(KEY))).size
    assert_empty found(card(text("Ricorda: il Tevere e i suoi affluenti."), choice(KEY)))
  end

  test "tiles are read as the sentence they build, in order" do
    tiles = { "type" => "check", "component" => "tiles", "prompt_it" => "Costruisci.", "answer" => %w[t1 t2 t3 t4], "tiles" => (1..5).map { |i| { "id" => "t#{i}", "text_it" => %w[Il Po è lungo lento][i - 1] } } }
    assert_equal 1, found(card(text("Il Po è lungo."), tiles)).size
    assert_empty found(card(text("Lungo è il Po."), tiles))
  end

  test "a table cell, a figure's node and the card's title are read like a text, each one on its own" do
    table = { "type" => "table", "header" => [ "Fiume", "Nota" ], "rows" => [ [ "Po", KEY ] ] }
    assert_equal 1, found(card(table, typed(KEY))).size
    assert_equal 1, found(card(text("Niente."), typed(KEY), title: KEY)).size
    assert_empty found(card(table.merge("rows" => [ [ "Po", "il fiume più" ], [ "lungo", "d'Italia" ] ]), typed(KEY))), "two cells are two texts"
    Lessons::Blocks::Truth.stub(:printed_strings, [ "Foce", KEY ]) do
      assert_equal 1, found(card({ "type" => "diagram", "diagram" => { "type" => "flow" } }, typed(KEY))).size
    end
  end

  test "only a phrase is flagged: a short key, a number and a single name are words the card may say" do
    assert_empty found(card(text("Milano è una città. Il Po passa lì. 12 è un numero."), typed("Milano"), typed("il Po"), typed("12", "component" => "number")))
    assert_empty found(card(text("Il Po è il fiume più lungo d'Italia."), typed("il fiume più")))
    assert_equal 1, found(card(text("Il Po è il fiume più lungo d'Italia."), typed("il fiume più lungo d'Italia"))).size
  end

  test "what comes after the check, or is its own prompt or another word of the same run, is not read" do
    assert_empty found(card(typed(KEY), text("Il Po è #{KEY}.")))
    assert_empty found(card(typed(KEY, "prompt_it" => "Scrivi #{KEY}.")))
    assert_empty found(card(text("Il fiume più grande d'Italia è il Po."), typed(KEY)))
  end

  test "a more block's inner texts count, and an accepted value is a key too" do
    inner = { "type" => "more", "title_it" => "Di più", "blocks" => [ text("Si dice anche #{KEY}.") ] }
    assert_equal 1, found(card(inner, typed("altra risposta qui", "accept" => [ KEY ]))).size
  end

  test "the scan reads the body of a lesson and names the card and block the author counts" do
    body = { "cards" => [ card(text("x")), card(text("Il Po è #{KEY}."), typed(KEY)) ] }
    assert_equal [ { card: 2, block: 2, place: "card 2, block 2", key: KEY, where: "a text of the card", component: "normalized_text", title: "Il Po e i fiumi" } ], Lessons::Blocks::CardCopy.scan(body)
  end

  test "the whole lesson check carries the warning and it is not blocking" do
    list = Marshal.load(Marshal.dump(F.check(F.read("base.md")).parsed))
    target = list.body["cards"].find { |c| c["blocks"].any? { |b| b["type"] == "check" && b["component"] == "number" } }
    answer = "una frase molto lunga che si copia"
    target["blocks"].unshift({ "n" => 9, "type" => "text", "line" => 1, "text_it" => "Vedi: #{answer}." })
    target["blocks"].push({ "n" => 10, "type" => "check", "line" => 1, "component" => "normalized_text", "prompt_it" => "Scrivi.", "answer" => answer })
    target["blocks"].each_with_index { |b, i| b["n"] = i + 1 }
    findings = Validation::Findings.new
    Validation::Lesson2Checks::Run.new(list, "math", F.context("math"), findings).call
    hit = findings.select { |f| f.code == "W-CHECK-ANSWER-IN-CARD" }
    assert_equal 1, hit.size
    assert_equal "warning", hit.first.severity
  end

  F = Lesson2Fixtures
end
