require "test_helper"

# geometry (D-414, round 12b): the Ruby side of test/fixtures/diagrams/types/geometry.json. The browser twin runs the same file
# (app/javascript/lesson/test/geometry.test.mjs): the semantic column (the first finding), the printed strings and the layout. The `function` element of
# cartesian has its cases in test/fixtures/diagrams/vectors.json (test/content/diagram_vectors_test.rb runs them); its polynomial reader is tested here.
class GeometryTypeTest < ActiveSupport::TestCase
  DOC = JSON.parse(Rails.root.join("test/fixtures/diagrams/types/geometry.json").read)
  VECTORS = DOC.fetch("vectors")

  def vector(name) = VECTORS.find { |v| v["name"] == name }.fetch("data")

  def geometry = Lessons::Diagrams::Geometry

  def findings(data) = Lessons::Diagrams.check(data, subject: "math")

  test "geometry is available from its look gate, in the family math, drawn in the palette of math; no column is pending" do
    assert Lessons::Types.available?(:diagram, "geometry")
    assert_equal "math", Lessons::Types.entry(:diagram, "geometry")["family"]
    assert_equal "math", Lessons::Types.home_palette("geometry")
    assert_equal "available", DOC["status"]
    assert(VECTORS.none? { |v| v["semantic"] == "pending" || v["layout"] == "pending" })
    assert_operator VECTORS.size, :>=, 40
    assert_nil Lessons::Diagrams.schema_def("geometry")["x-banco-draft"]
    assert geometry.singleton_class.include?(Lessons::Diagrams::Contract)
  end

  test "the schema column: Ruby's schema refuses what the file says it refuses" do
    VECTORS.each do |v|
      errors = Banco::Schemas.validate("diagram", v["data"])
      v["schema"] == "valid" ? assert_empty(errors.map(&:to_h), v["name"]) : assert_not_empty(errors, v["name"])
    end
  end

  test "the semantic column: the first finding of Diagrams.check is the one the file names, and a sound figure has none" do
    VECTORS.select { |v| v["schema"] == "valid" }.each do |v|
      found = findings(v["data"])
      if v["semantic"] == "ok"
        assert_empty found.map(&:to_h), "#{v['name']} should be clean"
      else
        assert found.first, "#{v['name']} should have a finding"
        assert_equal [ v["semantic"]["code"], v["semantic"]["path"] ], [ found.first.code, found.first.path ], "#{v['name']}: #{found.first.message}"
      end
    end
  end

  test "printed: the points a state draws, the labels and the step line, the same set as the browser's, for the first and the last state" do
    VECTORS.select { |v| v["schema"] == "valid" && v["semantic"] == "ok" }.each do |v|
      assert_equal v["printed"], geometry.printed(v["data"], 0).sort, v["name"]
      n = Array(v["data"]["states"]).size
      assert_equal v["printed_last"], geometry.printed(v["data"], n - 1).sort, "#{v['name']} (last)" if n > 1
    end
    pit = vector("geometry-pythagoras-by-equivalence")
    assert_includes geometry.printed(pit, 0), "$c^2$"
    assert_not_includes geometry.printed(pit, 0), "$a^2$", "a label of the second state is not printed in the first"
    assert_includes geometry.printed(pit, 1), "Gli stessi triangoli e i quadrati sui cateti"
    assert_not_includes geometry.printed(pit, 0), "P", "a silent point prints nothing"
    assert_includes geometry.printed(vector("geometry-circle-chord"), 0), "O"
  end

  test "a point is drawn when a shape or a mark of the state names it, unless it is silent" do
    data = { "type" => "geometry", "alt_it" => "x", "points" => [ [ "A", 0, 0 ], [ "B", 4, 0 ], [ "C", 0, 3 ], [ "Z", 9, 9 ] ], "silent" => [ "C" ], "shapes" => [ { "polygon" => "ABC" } ] }
    assert_equal %w[A B], geometry.printed(data, 0).sort, "Z is named by nothing, C is silent"
  end

  test "a label that prints a check's key is W-CHECK-ANSWER-IN-DIAGRAM, as for the other figure types (L4)" do
    body = { "cards" => [ { "blocks" => [
      { "type" => "diagram", "line" => 1, "diagram" => vector("geometry-right-isosceles-ticks") },
      { "type" => "check", "line" => 2, "component" => "number", "n" => 1, "prompt_it" => "Quanto misura il cateto?", "answer" => "4" }
    ] } ] }
    messages = Validation::Findings.new
    ctx = Lessons::Blocks::Context.new(subject: "math", findings: messages)
    Lessons::Blocks::Truth.card(body["cards"][0], "/cards/0", ctx)
    assert_includes messages.map(&:code), "W-CHECK-ANSWER-IN-DIAGRAM"
    clean = body["cards"][0].merge("blocks" => [ body["cards"][0]["blocks"][0], body["cards"][0]["blocks"][1].merge("answer" => "9") ])
    quiet = Validation::Findings.new
    Lessons::Blocks::Truth.card(clean, "/cards/0", Lessons::Blocks::Context.new(subject: "math", findings: quiet))
    assert_empty quiet.map(&:code)
  end

  test "the drawing cannot lie: equal ticks need equal sides, a right angle 90 degrees, parallels must be parallel, a height needs its foot" do
    base = { "type" => "geometry", "alt_it" => "una figura di prova con molte parole in questo testo", "points" => [ [ "A", 0, 0 ], [ "B", 4, 0 ], [ "C", 4, 3 ] ], "shapes" => [ { "polygon" => "ABC" } ] }
    assert_match(/not equal \(4 and 3\)/, findings(base.merge("marks" => [ { "side" => "AB", "ticks" => 1 }, { "side" => "BC", "ticks" => 1 } ])).first.message)
    assert_empty findings(base.merge("marks" => [ { "side" => "AB", "ticks" => 1 }, { "side" => "BC", "ticks" => 2 } ])), "different ticks claim nothing"
    assert_empty findings(base.merge("marks" => [ { "side" => "AB", "label_it" => "a" }, { "side" => "BC", "label_it" => "b" } ])), "no ticks: no claim"
    assert_match(/measures 36.87 degrees/, findings(base.merge("marks" => [ { "angle" => "BAC", "right" => true } ])).first.message)
    assert_empty findings(base.merge("marks" => [ { "angle" => "ABC", "right" => true } ]))
    assert_empty findings(base.merge("marks" => [ { "angle" => "BAC", "arcs" => 1 }, { "angle" => "ACB", "arcs" => 2 } ])), "an angle with an arc claims nothing about the others"
  end

  test "an angle needs both its sides drawn, on a shape or on one drawn line, even when the point is not an end of it" do
    data = vector("geometry-parallels-and-transversal")
    assert_empty findings(data)
    broken = data.merge("shapes" => data["shapes"].reject { |s| s["line"] == "TU" })
    assert_equal "/marks/1/angle", findings(broken).first.path, "P is on r and on t: without t its second side is not drawn"
  end

  test "a state reports by its effective states, like cartesian: a mistake that a state's own points make is found at that state" do
    path = findings(vector("geometry-mistake-in-a-state-point")).first.path
    assert_equal "/states/1/shapes/0/polygon", path
  end

  test "polar points are placed exactly at a distance and an angle, a coordinate may be an integer or exact text, and a figure stays within the point cap" do
    assert_empty findings(vector("geometry-regular-hexagon-polar"))
    assert_empty findings(vector("geometry-exact-coordinates"))
    letters = ("A".."Y").to_a
    many = { "type" => "geometry", "alt_it" => "una figura con troppi punti di prova nel testo", "points" => letters.first(13).each_with_index.map { |n, k| [ n, k, k * 2 ] },
             "polar" => letters.last(12).each_with_index.map { |n, k| [ n, "A", k + 1, 10 * (k + 1) ] } }
    assert_match(/at most 24 points/, findings(many).first.message)
  end

  test "the caps are in the rules file and the figure is served whole, states merged, as every type without a hook of its own" do
    assert_equal({ "points" => 24, "shapes" => 16, "marks" => 24, "label_words" => 6 }, Validation::Rules.get(:lesson2, :types, :geometry))
    data = vector("geometry-pythagoras-by-equivalence")
    served = Lessons::StudentBody.diagram(data)
    assert_equal data["points"], served["points"]
    assert_equal data["states"].size, served["states"].size
    assert_equal %w[highlight marks op_it points shapes silent], served["states"][0].keys.sort
    assert_empty Banco::Schemas.validate("diagram", served).map(&:to_h)
  end

  test "the gallery lesson parses with nothing held back and every figure of it is clean" do
    findings = Validation::Findings.new
    body = Lessons::Parser2.call(Rails.root.join("test/fixtures/lesson2/gallery/math.md").read, findings).body
    assert_empty findings.map { |f| "#{f.code} #{f.field}: #{f.message}" }
    list = []
    walk = ->(n) { n.is_a?(Hash) ? ((list << n) if n["type"] && n["alt_it"]; n.each_value(&walk)) : (n.each(&walk) if n.is_a?(Array)) }
    walk.call(body)
    assert_equal({ "geometry" => 7, "cartesian" => 2 }, list.map { |d| d["type"] }.tally)
    list.each { |d| assert_empty Lessons::Diagrams.check(d, subject: "math").map(&:message), d["alt_it"] }
  end

  # ---- the function element of cartesian ----------------------------------------------------------------------------------------------------

  test "cartesian reads a polynomial of degree 2 at most, with exact coefficients, and refuses the rest" do
    c = Lessons::Diagrams::Cartesian
    assert_equal({ a: 1r, b: -4r, c: 3r }, c.poly("y = x^2 - 4x + 3"))
    assert_equal({ a: -1r / 2, b: 0r, c: 2r }, c.poly("-1/2x^2 + 2"))
    assert_equal({ a: 0r, b: 2r, c: -1r }, c.poly("y=2x-1"))
    assert_equal({ a: 1r, b: 0r, c: 0r }, c.poly("x\u00b2"))
    assert_equal({ a: 3r / 2, b: 0r, c: 0r }, c.poly("y = 1,5x^2"))
    assert_equal({ a: 0r, b: 0r, c: 5r }, c.poly("5"))
    [ "y = x^3", "z = x^2", "y = ", "y = x^2 = 3", "x^2 +", "y = 2xx", "y = x^2.5", "y = (x - 1)^2" ].each { |bad| assert_nil c.poly(bad), bad }
  end

  test "a point on a function has its y computed and must be inside the window and the bounds" do
    data = { "type" => "cartesian", "alt_it" => "Piano cartesiano con una parabola e un punto sulla curva, con il testo.", "x" => [ "-1", "6" ], "y" => [ "-2", "6" ],
             "functions" => [ { "id" => "f", "eq" => "y = x^2 - 4x + 3", "points" => [ { "x" => "2", "label_it" => "V" } ] } ] }
    assert_empty findings(data)
    low = data.merge("y" => [ "0", "6" ])
    assert_equal "/functions/0/points/0", findings(low).first.path, "the vertex (2, -1) is under the window"
  end
end
