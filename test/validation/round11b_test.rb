require "test_helper"
require_relative "../support/lesson2_fixtures"

# Round 11b (D-412), the Ruby side: W-TABLE-WIDTH (the dry run's estimate of a table's width at 390 px), [[g:term|words]], the def_it cap, the new fields of the map and
# cartesian figures, the organic molecules as figures, and the callout's title.
class Round11bTest < ActiveSupport::TestCase
  W = Validation::TableWidth

  # ---- W-TABLE-WIDTH --------------------------------------------------------------------------------------------------------------------

  test "the estimate agrees with what Chrome measured: «hablasteis» is 85 px at the lesson's 19 px and 103 px at the item's 23 px" do
    assert_in_delta 85.2, W.word_em("hablasteis") * W::EM_SCALE * 19, 0.5
    assert_in_delta 103.2, W.word_em("hablasteis") * W::EM_SCALE * 23, 0.5
  end

  test "an item's table with a long word in each of three columns is estimated wider than its 288 px box" do
    header = [ "Parola", "Significato", "Esempio" ]
    wide = [ [ "Weihnachtsmarkt", "mercato", "Ich gehe hin" ] ]
    assert_operator W.min_px(header, wide, W::SPACES[:item]), :>, 288
    assert_match(/at least \d+ px wide/, W.message(header, wide, :item))
    assert_nil W.message(%w[N. Parola Senso], [ %w[1 casa home ], %w[2 gatto cat] ], :item), "short words fit"
  end

  test "a lesson's table is judged only when it stays a grid: a wide table stacks and cannot overflow" do
    long = [ "Weihnachtsmarkt", "Kindergarten", "Handschuh" ]
    stacked = [ long, long, long, long, long, long ].map { |r| r.map { |w| "#{w} #{w} #{w}" } }
    assert_not W.keeps_grid?(long, stacked)
    assert_nil W.message(long, stacked, :lesson), "stacked: no warning"
    # compact: every cell after the first column at most 3 characters, so the grid is kept, and its header words and first column decide the width
    header = [ "Weihnachtsmarkt", "Kindergarten", "Handschuhgeschäft" ]
    compact = [ [ "sì", "no", "sì" ], [ "no", "no", "sì" ] ]
    assert W.keeps_grid?(header, compact)
    assert_match(/scroll sideways/, W.message(header, compact, :lesson))
    assert_nil W.message(%w[Ora Sì No], [ %w[uno sì no] ], :lesson)
  end

  test "the Ruby keeps_grid? is the twin of keepsGrid in blocks/table.js on the cases the page tests" do
    narrow = [ %w[Città Turno Numero], [ %w[Roma mattina 12], %w[Milano sera 7] ] ]
    assert W.keeps_grid?(*narrow)
    assert_not W.keeps_grid?(%w[a b c d e f], [ %w[uno due tre quattro cinque sei] ]), "more than 5 columns, not compact"
    assert W.keeps_grid?(%w[x a b c d e f], [ %w[uno 1 2 3 4 5 6] ]), "a compact table keeps its grid up to 7 columns"
    assert_not W.keeps_grid?(%w[x a b c d e f g], [ %w[uno 1 2 3 4 5 6 7] ]), "8 columns never"
  end

  test "a lesson table block and a table figure raise it at their own place; a table that fits raises nothing" do
    header = [ "Weihnachtsmarkt", "Kindergarten", "Handschuhgeschäft" ]
    block = { "type" => "table", "header" => header, "rows" => [ [ "sì", "no", "sì" ] ] }
    findings = Validation::Findings.new
    ctx = Lessons::Blocks::Context.new(subject: "english", findings: findings)
    ctx.at("/cards/1/blocks/0", 12) { Lessons::Blocks::Simple.check(block, ctx) }
    assert_equal [ [ "W-TABLE-WIDTH", "/cards/1/blocks/0/header" ] ], findings.map { |f| [ f.code, f.field ] }
    findings = Validation::Findings.new
    ctx = Lessons::Blocks::Context.new(subject: "english", findings: findings)
    ctx.at("/cards/1/blocks/0", 12) { Lessons::Blocks::Simple.check(block.merge("header" => %w[Ora Sì No]), ctx) }
    assert_empty findings.to_a

    figure = Validation::Findings.new
    collector = Lessons::Diagrams::Collector.new("english")
    Lessons::Diagrams::Table.state({ "header" => header, "rows" => [ [ "sì", "no", "sì" ] ] }, collector, "")
    assert_equal [ "W-TABLE-WIDTH" ], collector.findings.map(&:code)
    assert_empty figure.to_a
  end

  test "an item's prompt table, and a testlet sub item's, raise it from ItemChecks" do
    table = { "header" => [ "Parola", "Significato", "Esempio" ], "rows" => [ [ "Weihnachtsmarkt", "mercato", "Ich gehe hin" ] ] }
    findings = Validation::Findings.new
    Validation::ItemChecks.table_width({ "kind" => "diagnosis_item", "prompt" => { "stem_it" => "Leggi.", "table" => table } }, findings)
    assert_equal [ [ "W-TABLE-WIDTH", "/prompt/table" ] ], findings.map { |f| [ f.code, f.field ] }
    findings = Validation::Findings.new
    Validation::ItemChecks.table_width({ "kind" => "testlet", "prompt" => { "stem_it" => "Leggi." }, "sub_items" => [ { "prompt" => { "stem_it" => "A", "table" => table } } ] }, findings)
    assert_equal [ [ "W-TABLE-WIDTH", "/sub_items/0/prompt/table" ] ], findings.map { |f| [ f.code, f.field ] }
  end

  # ---- [[g:term|words]] -----------------------------------------------------------------------------------------------------------------

  test "[[g:term|words]] is a gloss node with its own words, and [[g:term]] is unchanged" do
    nodes = []
    Lessons::Markup.each_node("Si sono [[g:sposarsi|sposati]] ieri e [[g:sposarsi]] oggi.", inline: true) { |n, _| nodes << n if n["t"] == "gloss" }
    assert_equal [ { "t" => "gloss", "term" => "sposarsi", "text" => "sposati" }, { "t" => "gloss", "term" => "sposarsi" } ], nodes
    assert_raises(Lessons::Markup::Refused) { Lessons::Markup.each_node("Un [[g:sposarsi|]] vuoto.", inline: true) { |_n, _| } }
    assert_raises(Lessons::Markup::Refused) { Lessons::Markup.each_node("Un [[g:sposarsi|x*y]] strano.", inline: true) { |_n, _| } }
  end

  test "the readers of a text see the words of a [[g:term|words]], not its term: search, the language split, the word count" do
    assert_equal "Si sono sposati ieri.", Search::Text.plain("Si sono [[g:sposarsi|sposati]] ieri.")
    plain, foreign = Lessons::Lang.split("Si sono [[g:sposarsi|sposati]] ieri.")
    assert_equal "Si sono sposati ieri.", plain
    assert_empty foreign
    assert_equal Validation::Readability.count_words("Si sono sposati ieri."), Validation::Readability.count_words("Si sono [[g:sposarsi|sposati]] ieri.")
    assert_equal "si sono sposati ieri.", Validation::Bilingual.plain("Si sono [[g:sposarsi|sposati]] ieri.")
  end

  test "the lesson check reads the term of a [[g:term|words]] as it reads [[g:term]]: a term the glossary has passes, one it has not is refused" do
    md = Lesson2Fixtures.read("bad/apparatus-glossary.md")
    base = Lesson2Fixtures.check(md, "math").findings.select { |f| f.detail[:rule].to_s.start_with?("gloss-") }
    assert_equal base.map { |f| f.detail[:rule] }, Lesson2Fixtures.check(md.sub("[[g:alfa]]", "[[g:alfa|alfe]]"), "math").findings.select { |f| f.detail[:rule].to_s.start_with?("gloss-") }.map { |f| f.detail[:rule] }, "a known term with its own words: no new finding"
    unknown = Lesson2Fixtures.check(md.sub("[[g:alfa]]", "[[g:nonesiste|forma]]"), "math").findings.select { |f| f.detail[:rule].to_s.start_with?("gloss-") }
    assert_equal [ "gloss-nonesiste-/cards/0/blocks/0/text_it" ], unknown.map { |f| f.detail[:rule] } - base.map { |f| f.detail[:rule] }
  end

  test "def_it of a glossary entry may be 240 characters, not more" do
    schema = JSON.parse(Rails.root.join("config/banco/schemas/lesson.json").read)
    sizes = JSON.generate(schema).scan(/"def_it":\{"type":"string","minLength":1,"maxLength":(\d+)\}/).flatten.uniq
    assert_equal [ "240" ], sizes
  end

  # ---- the figures ----------------------------------------------------------------------------------------------------------------------

  test "the map takes a role on a place and on a point, sides, and twenty highlighted regions; two lines for one role are refused" do
    regions = %w[piemonte lombardia veneto emilia-romagna liguria toscana lazio campania puglia calabria sicilia sardegna abruzzo molise basilicata marche umbria trentino-alto-adige friuli-venezia-giulia valle-d-aosta]
    data = { "type" => "map", "alt_it" => "L'Italia con tutte le sue venti regioni, divise in due parti, il Nord e il resto, e con alcune città segnate. Il disegno ha parole semplici.", "base" => "italy",
             "highlight" => regions.each_with_index.map { |id, i| { "id" => id, "role" => i < 8 ? "place" : "temperate" } },
             "sides" => [ { "role" => "place", "label_it" => "Nord" }, { "role" => "temperate", "label_it" => "Resto" } ],
             "places" => [ { "id" => "milan", "role" => "place" }, { "id" => "naples", "role" => "temperate" } ] }
    assert_empty Lessons::Diagrams.check(data, subject: "geography").map(&:to_h)
    twice = data.merge("sides" => data["sides"] + [ { "role" => "place", "label_it" => "Ancora" } ])
    assert_equal [ [ "E-LESSON-DIAGRAM", "/sides" ] ], Lessons::Diagrams.check(twice, subject: "geography").map { |f| [ f.code, f.path ] }
    assert_includes Lessons::Diagrams::Map.describe(data), "Nord: Piemonte"
    assert_includes Lessons::Diagrams::Map.describe(data), "Milano"
  end

  test "the regional capitals are places of the italy base, with their Italian names, and no other base has them" do
    base = Maps::Base.read("italy")
    ids = Maps::Tables::ITALY_CITIES.keys + %w[rome]
    ids.each do |id|
      assert Maps::Base.place(base, id), "#{id} is a place of italy"
      assert Maps::Base.name_of(base, "places", id), "#{id} has a name"
    end
    assert_equal "Milano", Maps::Base.name_of(base, "places", "milan")
    assert_equal "L'Aquila", Maps::Base.name_of(base, "places", "l-aquila")
    assert_nil Maps::Base.place(Maps::Base.read("europe"), "milan")
  end

  test "a cartesian plane takes the names of its axes, and a state takes op_it" do
    data = { "type" => "cartesian", "alt_it" => "Piano cartesiano della domanda e dell'offerta: due rette che si incontrano nel punto di coordinate 4 e 6.", "x" => %w[0 10], "y" => %w[0 10],
             "x_label_it" => "Quantità", "y_label_it" => "Prezzo", "lines" => [ { "id" => "d", "eq" => "y = 10 - x" } ],
             "states" => [ { "op_it" => "Prima la domanda." }, { "op_it" => "Poi l'offerta." } ] }
    assert_empty Lessons::Diagrams.check(data, subject: "law_economics").map(&:to_h)
    long = data.merge("x_label_it" => "Una quantità che ha troppe parole per un asse")
    assert_equal [ "/x_label_it" ], Lessons::Diagrams.check(long, subject: "law_economics").map(&:path)
  end

  test "the organic molecules are figures of the library, and a formula that is an isomer's is not taken for it" do
    %w[C2H6 C2H4 C2H2 C3H8 C2H5OH CH3COOH CH3NH2].each do |formula|
      data = { "type" => "molecule", "alt_it" => "Una molecola della chimica organica disegnata con tutti i suoi atomi e i suoi legami, #{formula}.", "items" => [ { "formula" => formula } ] }
      assert_empty Lessons::Diagrams.check(data, subject: "chemistry").map(&:to_h), formula
    end
    assert_equal "etanolo", Lessons::Diagrams::ScienceSupport.row_of_formula("C2H5OH")["name_it"]
    assert_nil Lessons::Diagrams::ScienceSupport.row_of_formula("C2H6O"), "C2H6O is ethanol and dimethyl ether: the key is the condensed formula"
  end

  # ---- the error registry ---------------------------------------------------------------------------------------------------------------

  test "the registry holds W-TABLE-WIDTH, a ruby-stage warning, from version 51 (W-CHECK-ANSWER-IN-CARD, D-416; missing_tilde, D-418)" do
    registry = YAML.load_file(Rails.root.join("config/banco/error_codes.yml"))
    assert_equal({ "stage" => "ruby", "severity" => "warning" }, registry["validation"]["W-TABLE-WIDTH"].slice("stage", "severity"))
    assert_operator registry["version"], :>=, 51
  end
end
