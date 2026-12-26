require "test_helper"
require_relative "../../support/games_world"
require_relative "../../support/exam_world"

# D-440, «Vai a» in the search: which words of his find which paper and which game.
class SearchPlacesTest < ActiveSupport::TestCase
  include GamesWorld
  include ExamWorld

  setup do
    with_pages_store!
    @lesson2_name = "equations"
    @pinned = [ lamps_page!(title: "Il globo") ]
    build_exam_world(subjects: %w[math english italian])
    view = Course::StudentView.new(@official)
    @places = Search::Places.new(exams: Exams::Shelf.new(view, Exams::Progress.new(@official)), games: Course::Games.new(view))
  end

  teardown { drop_pages_store! }

  def found(query, **) = @places.call(query, **).map { |place| [ place.kind, place.key || place.subject&.subject&.key ].compact.join(" ") }

  test "the words of the kind alone find the page of all of them" do
    [ "prova", "prove", "Prove d'esame", "esame", "ESAMI", "le prove d’esame", "tutte le prove", "exam papers" ].each { |query| assert_equal [ "exams" ], found(query), query }
    [ "gioco", "giochi", "Giocare", "games" ].each { |query| assert_equal [ "games" ], found(query), query }
    assert_equal %w[exams games], found("prove e giochi")
  end

  test "a subject with «esame» or «prova» finds its papers, with «gioco» its games; the subject alone nothing" do
    [ "esame matematica", "prova di matematica", "matematica esame", "prove d'esame di mate" ].each { |query| assert_equal [ "subject_exams math", "exam math.prova-1" ], found(query), query }
    assert_equal [ "game math.pages-lamps" ], found("giochi di matematica")
    assert_empty found("matematica")
    assert_not_empty found("exam mathematics")
    I18n.with_locale(:en) { assert_equal [ "subject_exams italian", "exam italian.prova-1" ], found("esame italiano") }
    assert_empty found("esame di filosofia")
  end

  test "a title, or words of it, finds the paper or the game; a number needs the word" do
    assert_equal [ "exam math.prova-1" ], found("equazioni e numeri")
    assert_equal [ "exam math.prova-1" ], found("equazione")
    assert_equal [ "exam math.prova-1" ], found("matematica equazioni")
    assert_includes found("prova 1"), "exam math.prova-1"
    assert_empty found("1")
    assert_equal [ "game math.pages-lamps" ], found("globo")
    assert_equal [ "game math.pages-lamps" ], found("il gioco del globo")
    assert_empty found("equazioni e fiori")
    assert_empty found("e di il")
  end

  test "a misspelled word finds only when it is asked to forgive" do
    [ "equazzioni", "globbo", "prove d'esamme" ].each do |query|
      assert_empty found(query) - [ "exams" ], query
      assert_not_empty found(query, typos: true), query
    end
  end

  test "«prova» or «gioco» in the question says what he wants, so the other words may be misspelled" do
    assert_equal [ "exams" ], found("prova desame", typos: true)
    assert_equal [ "subject_exams math", "exam math.prova-1" ], found("esame matemtica", typos: true)
    [ "prova desame", "esame matemtica", "GIOCO globbo" ].each { |query| assert @places.named?(query), query }
    [ "prosa", "matemtica", "desame", "" ].each { |query| assert_not @places.named?(query), query }
  end
end
