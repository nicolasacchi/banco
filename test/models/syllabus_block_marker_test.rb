require "test_helper"

class SyllabusBlockMarkerTest < ActiveSupport::TestCase
  Row = Struct.new(:number, :text, :origin, :marker)

  def rows(*specs)
    specs.each_with_index.map do |(text, marker, origin), i|
      Row.new(i + 1, text, origin || "pdf", marker)
    end
  end

  test "the body under a starred header inherits the star; the next header ends the block" do
    result = Syllabus::BlockMarker.call(rows(
      [ "★ La biblioteca e i cataloghi:", "★" ],
      [ "Sale di lettura. Scaffali. Elenco dei primi 12 volumi." ],
      [ "Giardino:" ],
      [ "Disegno di un giardino. Piante grasse." ]
    ))
    assert_equal({ 2 => { marker: "★", from: 1 } }, result)
  end

  test "short bullets inside a starred block keep the star; a colon line, a marked line or a blank ends it" do
    result = Syllabus::BlockMarker.call(rows(
      [ "★ Cucina avanzata", "★" ],
      [ "Zuppa calda di ceci" ],
      [ "Pane con le olive nere" ],
      [ "Altro titolo:" ],
      [ "Dentro il nuovo titolo." ],
      [ "☆ Altro blocco", "☆" ],
      [ "Voce breve" ],
      [ "", nil, "transcript" ],
      [ "Fuori" ]
    ))
    assert_equal({ 2 => { marker: "★", from: 1 }, 3 => { marker: "★", from: 1 }, 7 => { marker: "☆", from: 6 } }, result)
  end

  test "a short heading after a finished sentence closes the block (D-142)" do
    result = Syllabus::BlockMarker.call(rows(
      [ "★ Biblioteca", "★" ],
      [ "Sale di lettura e cataloghi." ],
      [ "Giardino" ],
      [ "Disegno di un giardino" ]
    ))
    assert_equal({ 2 => { marker: "★", from: 1 } }, result)
  end

  test "a marked content line opens no block; a blank line closes one" do
    result = Syllabus::BlockMarker.call(rows(
      [ "★ Treni, stazioni e biglietti: il treno e la puntualità del treno; il biglietto.", "★" ],
      [ "Binari e scambi, con un testo lungo che finisce con un punto." ],
      [ "☆ Un titolo breve", "☆" ],
      [ "", nil, "transcript" ],
      [ "Testo dopo la riga vuota." ]
    ))
    assert_equal({}, result)
  end

  test "scopes_for follows the legend" do
    assert_equal %w[integration_studied], Syllabus::BlockMarker.scopes_for("★")
    assert_equal %w[in_progress], Syllabus::BlockMarker.scopes_for("★☆")
    assert_equal %w[studied], Syllabus::BlockMarker.scopes_for(nil)
  end
end

class SyllabusSectionsTest < ActiveSupport::TestCase
  Row = Struct.new(:number, :text)

  test "each line gets the nearest preceding ## heading; ### and # do not open a section" do
    rows = [ "# Programma", "intro", "## Italiano", "- grammatica", "### Strategie", "- esercizi", "## Storia", "- Roma" ].each_with_index.map { |t, i| Row.new(i + 1, t) }
    assert_equal({ 3 => "Italiano", 4 => "Italiano", 5 => "Italiano", 6 => "Italiano", 7 => "Storia", 8 => "Storia" }, Syllabus::Sections.call(rows))
  end
end
