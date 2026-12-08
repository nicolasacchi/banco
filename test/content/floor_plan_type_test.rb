require "test_helper"

# floor_plan (D-420, round 14c): the Ruby side of test/fixtures/diagrams/types/floor_plan.json. The browser twin runs the same file
# (app/javascript/lesson/test/floor_plan.test.mjs): the semantic column (the first finding), the printed strings, the select targets and the layout.
class FloorPlanTypeTest < ActiveSupport::TestCase
  DOC = JSON.parse(Rails.root.join("test/fixtures/diagrams/types/floor_plan.json").read)
  VECTORS = DOC.fetch("vectors")
  SERVED = Rails.root.join("test/fixtures/lesson2/floor_plan_select.json")

  def vector(name) = VECTORS.find { |v| v["name"] == name }.fetch("data")

  def plan = Lessons::Diagrams::FloorPlan

  # The findings of one check block, as [code, field] (the way test/validation/lesson_checks_wave2_test.rb runs one).
  def run_check(check, subject: "english", path: "/cards/1/blocks/0")
    findings = Validation::Findings.new
    ctx = Lessons::Blocks::Context.new(subject: subject, findings: findings)
    ctx.at(path, 7) { Lessons::Blocks::Check.check(check, ctx) }
    findings.map { |f| [ f.code, f.field ] }
  end

  def select_check(data, set, answer, extra = {})
    { "type" => "check", "n" => 1, "component" => "select", "prompt_it" => "Click the room.", "diagram" => data, "targets" => set, "pick" => "one", "answer" => answer,
      "errors" => [] }.merge(extra)
  end

  # Every string of a served figure (keys and values), the way the page source has them.
  def strings_of(x) = x.is_a?(Hash) ? x.flat_map { |k, v| [ k.to_s ] + strings_of(v) } : x.is_a?(Array) ? x.flat_map { |v| strings_of(v) } : x.is_a?(String) ? [ x ] : []

  test "floor_plan is available from its look gate, in the family maps, with no column pending" do
    assert Lessons::Types.available?(:diagram, "floor_plan")
    assert_equal "maps", Lessons::Types.entry(:diagram, "floor_plan")["family"]
    assert_nil Lessons::Types.home_palette("floor_plan"), "it draws in its lesson's palette"
    assert_equal "available", DOC["status"]
    assert(VECTORS.none? { |v| v["semantic"] == "pending" || v["layout"] == "pending" })
    assert_operator VECTORS.size, :>=, 40
    assert_nil Lessons::Diagrams.schema_def("floor_plan")["x-banco-draft"]
    assert_equal %w[rooms items], Lessons::Diagrams.schema_def("floor_plan")["x-banco-targets"]
    assert_equal({ "rooms" => 12, "items" => 16, "doors" => 16, "label_words" => 6 }, Validation::Rules.get(:lesson2, :types, :floor_plan))
    assert plan.singleton_class.include?(Lessons::Diagrams::Contract)
  end

  test "the schema column: Ruby's schema refuses what the file says it refuses" do
    VECTORS.each do |v|
      errors = Banco::Schemas.validate("diagram", v["data"])
      v["schema"] == "valid" ? assert_empty(errors.map(&:to_h), v["name"]) : assert_not_empty(errors, v["name"])
    end
  end

  test "the semantic column: the first finding of Diagrams.check is the one the file names, and a sound plan has none" do
    VECTORS.select { |v| v["schema"] == "valid" }.each do |v|
      found = Lessons::Diagrams.check(v["data"], subject: v["subject"])
      if v["semantic"] == "ok"
        assert_empty found.map(&:to_h), "#{v['name']} should be clean"
      else
        assert found.first, "#{v['name']} should have a finding"
        assert_equal [ v["semantic"]["code"], v["semantic"]["path"] ], [ found.first.code, found.first.path ], "#{v['name']}: #{found.first.message}"
      end
    end
  end

  test "printed: the names of the rooms and objects and the line of the state, the same set as the browser's" do
    VECTORS.select { |v| v["schema"] == "valid" && v["semantic"] == "ok" }.each do |v|
      assert_equal v["printed"], plan.printed(v["data"], 0).sort, v["name"]
      n = Array(v["data"]["states"]).size
      assert_equal v["printed_last"], plan.printed(v["data"], n - 1).sort, "#{v['name']} (last)" if n > 1
    end
    flat = vector("floor-plan-flat")
    assert_includes plan.printed(flat, 1), "The bed"
    assert_includes plan.printed(flat, 0), "living room"
    assert_empty plan.reachable(flat)
  end

  test "targets: the stored ids in reading order (the height of the slot, then its column), the same as the browser's; the given ones are not candidates" do
    VECTORS.select { |v| v["targets"] }.each do |v|
      v["targets"].each { |set, ids| assert_equal ids, plan.targets(v["data"], set), "#{v['name']} #{set}" }
    end
    assert_equal %w[kitchen living bedroom bathroom], plan.targets(vector("floor-plan-flat"), "rooms")
    assert_equal %w[fridge sofa tv bed lamp bath], plan.targets(vector("floor-plan-flat"), "items")
    assert_equal %w[board shelf window desk chair], plan.targets(vector("floor-plan-classroom-pairs"), "items"), "by the height of the slot in quarter cells, then by its column"
    assert_equal %w[living bedroom bathroom], plan.targets(vector("floor-plan-given-room"), "rooms")
    assert_equal %w[sofa tv bed lamp bath], plan.targets(vector("floor-plan-given-items"), "items")
    assert_equal({ "bed" => "bed", "lamp" => "lamp" }, plan.target_names(vector("floor-plan-flat"), "items").slice("bed", "lamp"))
  end

  test "the select projection names only the given ones, lights and colours nothing, has a neutral alt and positional ids, and every candidate is drawn alike (L3)" do
    data = vector("floor-plan-given-room").merge("highlight" => [ "bed" ])
    data["rooms"][1]["role"] = "highlight"
    out = plan.served(data, mode: :select)
    %w[highlight states caption_it].each { |k| assert_not out.key?(k), k }
    assert_equal Lessons::Diagrams::FloorPlan::NEUTRAL_ALT, out["alt_it"]
    assert_equal %w[r1 r2 r3 r4], out["rooms"].map { |r| r["id"] }
    assert_equal [ "kitchen", "·", "·", "·" ], out["rooms"].map { |r| r["label_it"] }
    assert(out["rooms"].none? { |r| r.key?("role") })
    assert_equal [ "r1" ], out["given"]
    assert_equal %w[i1 i2 i3 i4 i5 i6], out["items"].map { |x| x["id"] }
    assert_equal %w[r1 r2 r2 r3 r3 r4], out["items"].map { |x| x["in"] }, "objects follow their rooms under the new ids"
    assert_equal [ %w[r1 r2], %w[r2 r3], %w[r2 outside], %w[r2 r4] ], out["doors"].map { |d| d["between"] }, "the doors too, outside stays outside"
    assert_empty Banco::Schemas.validate("diagram", out).map(&:to_h), "the served figure is a valid floor_plan"
    signatures = plan.select_signatures(data, "rooms")
    assert_equal plan.targets(data, "rooms"), signatures.keys
    assert_equal 1, signatures.values.uniq.size
    assert_equal data.slice("cols", "rows"), plan.served(data).slice("cols", "rows"), "the student's projection keeps the figure"
    assert_equal data["states"] || [], Array(plan.served(data)["states"]), "…with its states"
  end

  test "the page source of a select figure carries no stored id and no name that is not given (L3)" do
    VECTORS.select { |v| v["targets"] && v["data"]["given"] }.each do |v|
      v["targets"].each_key do |set|
        served = Lessons::StudentBody.select_figure({ "diagram" => v["data"], "targets" => set })
        strings = strings_of(served.deep_dup.tap { |f| f["items"]&.each { |x| x.delete("icon") } }).map { |s| s.strip.downcase } # the picture is the exercise: an icon's file name is not a name given away
        names = (v["data"]["rooms"] + v["data"]["items"]).reject { |x| v["data"]["given"].include?(x["id"]) }
        assert_empty strings & names.map { |x| x["id"] }, "#{v['name']}: a stored id"
        assert_empty strings & names.map { |x| x["label_it"].downcase }, "#{v['name']}: a name that is not given"
      end
    end
  end

  test "the served select figures of the fixture the browser draws are this projection" do
    served = %w[floor-plan-given-room floor-plan-given-items].to_h do |name|
      set = name.end_with?("room") ? "rooms" : "items"
      [ name, Lessons::StudentBody.select_figure({ "diagram" => vector(name), "targets" => set }) ]
    end
    assert_equal JSON.parse(SERVED.read), JSON.parse(served.to_json), "regenerate test/fixtures/lesson2/floor_plan_select.json"
  end

  test "a select check over a plan grades ids, and refuses an alt text that names the answer or an unknown id" do
    data = vector("floor-plan-given-room")
    check = select_check(data, "rooms", [ "bedroom" ], "prompt_it" => "Click the room next to the kitchen? Tocca la stanza vicina.")
    assert_equal({ "t1" => "living", "t2" => "bedroom", "t3" => "bathroom" }, Lessons::SelectTargets.id_map(check))
    assert_empty run_check(check), "a clean select check over a plan"
    leaky = check.merge("diagram" => data.merge("alt_it" => "La pianta di un appartamento con la cucina in alto e la bedroom sotto, vicino al bagno."))
    assert_includes run_check(leaky).map(&:first), "E-CHECK-ANSWER-IN-ALT"
    assert_includes run_check(check.merge("answer" => [ "kitchen" ])), [ "E-LESSON-CHECK", "/cards/1/blocks/0/answer" ], "the room that is given is not a candidate"
    assert_equal({}, Lessons::SelectTargets.id_map(check.merge("targets" => "doors")))
  end

  test "a bilingual select figure keeps in its tr table only the Italian of the texts it draws (D-420)" do
    data = vector("floor-plan-given-room")
    figure = { "type" => "floor_plan", "alt_it" => data["alt_it"], "cols" => 3, "rows" => 2,
               "rooms" => [ { "id" => "kitchen", "label_en" => "kitchen", "label_it" => "cucina", "x" => 0, "y" => 0, "w" => 1, "h" => 1 },
                            { "id" => "living", "label_en" => "living room", "label_it" => "soggiorno", "x" => 1, "y" => 0, "w" => 2, "h" => 1 } ],
               "given" => [ "kitchen" ] }
    out = Lessons::StudentBody.select_figure({ "diagram" => figure, "targets" => "rooms" })
    assert_equal({ "kitchen" => "cucina" }, out["tr"], "the Italian of the given name only")
    assert_equal [ "kitchen", "·" ], out["rooms"].map { |r| r["label_it"] }
    assert_not_includes out.to_json, "soggiorno"
    assert_not_includes out.to_json, "living"
  end

  test "the icons of the plan are in the lists of english and spanish, and the figure refuses one that the subject does not have" do
    %w[bed sofa armchair lamp tv refrigerator bath toilet cooking-pot blinds library washing-machine].each do |icon|
      assert Lessons::Icons.allowed?("english", icon), icon
      assert Lessons::Icons.allowed?("spanish", icon), icon
      assert Rails.root.join("public/vendor/lucide@1.54.0/icons/#{icon}.svg").file?, icon
    end
    assert_not Lessons::Icons.allowed?("history", "bed")
    assert_operator Lessons::Icons.data.dig("subjects", "english").size, :<=, 30
    assert_operator Lessons::Icons.data.dig("subjects", "spanish").size, :<=, 30
  end
end
