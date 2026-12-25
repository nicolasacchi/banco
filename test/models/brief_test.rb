require "test_helper"

# C-03: the authoring briefs are versioned files in git.
class BriefTest < ActiveSupport::TestCase
  SUBJECT_BRIEFS = %w[biology business chemistry computer_science english geography history law_economics math physical_education spanish].freeze
  NAMES = (%w[arbiter blueprint course diagnosis-item exam exam-review grade lesson lesson-review lesson-v1 page page-review practice-item review skill-graph solve topic] +
           SUBJECT_BRIEFS.map { |s| "lesson-#{s.tr('_', '-')}" }).sort.freeze
  VERSION_2 = %w[arbiter diagnosis-item lesson-biology lesson-business lesson-chemistry lesson-computer-science lesson-english lesson-geography lesson-history lesson-law-economics lesson-spanish].freeze # D-227: practice items, review points 12-13; D-245: lesson/2 and its review; D-316: the arbiter without a second opinion; lesson is 5 (D-402 round 7: the untagged procedure step, `W-MIRROR-ORDER`, the render retry; round 6: the final cap, the quoted target words, the wording rules, the persons rule; round 4: card caps, flow node cap, the one-page print, the course-map title), lesson-english and lesson-spanish are 3 and diagnosis-item 3 and practice-item 2 (the same round), the subject briefs with a piece table are 2 (D-402 round 4: `tiles`, `select`, `bar_model`, `climograph`, `seats` are `available`); lesson-review is 3 (shots are drawn with every closed part open), solve is 3 and review 4 (D-320: the figures; D-336: the pictures of the instances) lesson-biology is 2 (D-415: the lysosomes, the cytoskeleton and the rough and the smooth reticulum).

  test "the briefs exist (version 1, or 2 for the Phase 1b and rich-lesson deltas) with a body" do
    assert_equal NAMES, Brief.names
    NAMES.each do |name|
      brief = Brief.find(name)
      assert_equal({ "review" => 9, "solve" => 5, "lesson" => 18, "page" => 2, "page-review" => 3, "lesson-review" => 8, "lesson-v1" => 2, "arbiter" => 3, "lesson-english" => 7, "lesson-spanish" => 7, "diagnosis-item" => 5, "practice-item" => 12, "topic" => 2, "course" => 2, "lesson-chemistry" => 4, "lesson-history" => 3, "lesson-business" => 3 }.fetch(name) { VERSION_2.include?(name) ? 2 : 1 }, brief.version, name)
      assert_equal name, brief.name
      assert_operator brief.body.size, :>, 800, name
    end
  end

  test "every brief says to work through banco, never ask for a decision, and keeps the repository public-safe" do
    NAMES.each do |name|
      body = Brief.find(name).body
      assert_match(/banco status/, body, name)
      assert_match(/decision/i, body, name)
      assert_match(/## Public repository/, body, name)
      assert_match(/the student/, body, name)
    end
  end

  test "the item brief carries the writing rules of C-03" do
    body = Brief.find("diagnosis-item").body.squish
    [ "at most 25 words", "never 2", "Exactly one option is defensible", "exact substring",
      "Never invent a page number", "Prova A", "Transcription doubts go to the teacher",
      "metalanguage", "over-absolute", "exam-gaming", "choice_only_reason_it" ].each do |needle|
      assert_includes body, needle
    end
    assert_equal 14, Brief.find("diagnosis-item").body.scan(/^\d+\. \*\*/).size
  end

  test "the solve brief carries a complete example that the schema accepts" do
    body = Brief.find("solve").body
    json = body[/```json\n(.*?)```/m, 1]
    assert json, "the solve brief has a json example"
    doc = JSON.parse(json)
    %w[schema schema_version revision answers].each { |k| assert doc.key?(k), "example lacks #{k}" }
    assert_empty Banco::Schemas.validate("solve", doc)
  end

  test "the solve brief states the testlet and short_answer answer shapes" do
    body = Brief.find("solve").body
    assert_match(/testlet.*object from each sub item id/m, body)
    assert_match(/short_answer.*plain string/m, body)
    assert_match(/never produces a mismatch.*sample answer/m, body)
  end

  test "the review and solve briefs tell the agent to look at the pictures of the instances first (D-336)" do
    %w[review solve].each do |name|
      body = Brief.find(name).body.squish
      assert_match(/banco item shots REV --dir DIR --wait/, body, name)
      assert_match(/instance-NN_390x844\.webp/, body, name)
      assert_match(/shown_order/, body, name)
    end
    assert_match(/Look at the pictures of the instances first/, Brief.find("review").body)
    assert_match(/Look at the picture of an instance before you answer it/, Brief.find("solve").body.squish)
  end

  test "the solve brief says one submit per session and what --dry-run is for" do
    body = Brief.find("solve").body
    assert_match(/only one submit.*solve submit REV --file answers.json --dry-run/m, body)
    assert_match(/mismatch count; do not change an\s+answer/, body)
  end

  test "briefs mention only formats that exist" do
    NAMES.each do |name|
      Brief.find(name).body.scan(%r{banco\.(\w+)/1}).flatten.each do |format|
        assert_includes Banco::Schemas::NAMES, format, "#{name} mentions banco.#{format}/1"
      end
    end
  end

  test "unknown or unsafe names give nil" do
    [ nil, "", "nope", "../x", "diagnosis-item.md", "Diagnosis-item" ].each { |n| assert_nil Brief.find(n), n.inspect }
  end

  test "a brief without front matter or with a wrong name is refused" do
    assert_raises(ArgumentError) { Brief.new("x", "no front matter") }
    assert_raises(ArgumentError) { Brief.new("x", "---\nname: y\nversion: 1\n---\nbody") }
  end

  test "the sha256 is the hash of the file" do
    assert_equal Digest::SHA256.file(Rails.root.join("briefs/review.md")).hexdigest, Brief.find("review").sha256
  end

  test "session examples in briefs name no concrete agent" do
    Brief.names.each do |n|
      body = Brief.find(n).body
      assert_no_match(/--agent omp\b/, body, n)
    end
  end

  test "the review brief states the evidence minimum and the stock phrase check" do
    body = Brief.find("review").body.squish
    assert_match(/at least #{Review::Checklist::MIN_WORDS} words/, body)
    assert_match(/stock phrase/, body)
    assert_match(/E-REVIEW-EMPTY/, body)
  end

  test "the review brief gives an example for absence points" do
    body = Brief.find("review").body.squish
    assert_match(/points about an absence/, body)
    assert_match(/name the fields you read/, body)
  end

  test "the review brief allocates a unique scratch directory" do
    body = Brief.find("review").body
    assert_includes body, 'mktemp -d "$TMPDIR/rv-SUBJECT-XXXXXX"'
    assert_no_match(/for example `\$TMPDIR\/rv-SUBJECT-1`/, body)
  end

  def json_example(name)
    json = Brief.find(name).body[/```json\n(.*?)```/m, 1]
    assert json, "the #{name} brief has a json example"
    JSON.parse(json)
  end

  test "the course, topic and lesson-review briefs carry examples their schemas accept" do
    assert_empty Banco::Schemas.validate("course", json_example("course"))
    assert_empty Banco::Schemas.validate("topic", json_example("topic"))
    review = json_example("lesson-review")
    review["checklist"] = (1..11).map { |i| { "id" => i, "result" => "pass", "evidence" => "Ho letto l'intera lezione con attenzione." } }
    assert_empty Banco::Schemas.validate("lesson_review", review)
  end

  test "the lesson-v1 brief names the eight sections, the book line and the limits of the rules file" do
    brief = Brief.find("lesson-v1")
    assert_equal "banco.lesson/1", brief.body[/banco\.lesson\/1/]
    body = brief.body
    [ "## Perché ti serve", "## L'idea in breve", "## Esempio svolto", "## Errori da evitare", "## Prova tu",
      "## Soluzioni", "## Sul libro", "## In sintesi" ].each { |h| assert_includes body, h }
    assert_includes body, Validation::Rules.get(:lesson, :book_line)
    squished = body.squish
    assert_includes squished, "At most #{Validation::Rules.get(:lesson, :max_words)} words"
    assert_includes squished, "at most #{(Validation::Rules.get(:lesson, :max_bold_ratio) * 100).to_i}% of the words"
  end

  # D-413 (round 12a): what the briefs tell an author about the options and counts that changed.
  test "the briefs say the spreadsheet formula option, accept on a select, the word counts, --ids, the mistakes card, the places and the shots names" do
    lesson = Brief.find("lesson").body.squish
    assert_includes lesson, "`formula: sheet`"
    assert_includes lesson, "a trailing `;` or `.` is wrong"
    assert_includes lesson, "`accept: [[s1, s2, s3]]`"
    assert_includes lesson, "`select` takes `accept`"
    assert_includes lesson, "The dry run prints the counts, always"
    assert_includes lesson, "Exactly these fields count"
    assert_includes lesson, "the `text_it`, `condition_it` and `example_it` of each case of a `cases` block"
    assert_includes lesson, "everything in «Prova tu» (the exercise text, its `why_it`, hints and solution: shortening it changes no count)"
    assert_includes lesson, "the WORD `lesson` or `shown`, never a list"
    assert_includes lesson, "--ids lesson --answer '{\"l1\":\"r1\",\"l2\":\"r2\"}'"
    assert_includes lesson, "the `mistakes` card takes up to 8 blocks"
    assert_includes lesson, "its `field` is the JSON pointer, which counts from 0"
    assert_includes lesson, "`revREV-card-NN_...`"
    assert_equal Validation::Rules.list(:lesson2, :mistakes).last, 8
    practice = Brief.find("practice-item").body.squish
    assert_includes practice, "`\"formula\": \"sheet\"`"
    assert_includes practice, "A string literal (between `\"` quotation marks) is exact"
    assert_includes practice, "Nothing is dropped at the end"
    assert_includes lesson, "`format: amount_words`"
    assert_includes practice, "`\"format\": \"amount_words\"`"
    assert_includes Brief.find("review").body, "`pair_note_it`"
    assert_includes Brief.find("lesson-review").body, "revREV-card-NN-ex2_390x844-cream.webp"
  end

  test "the lesson brief (version 2) states the numbers of the lesson2 block of the rules file" do
    body = Brief.find("lesson").body.squish
    r = ->(key) { Validation::Rules.get(:lesson2, key) }
    l = ->(key) { Validation::Rules.list(:lesson2, key) }
    assert_includes body, "at most #{r.call(:max_bytes) / 1024} KB"
    assert_includes body, "At most #{r.call(:max_words)} words of core prose"
    assert_includes body, "at most #{r.call(:max_card_words)} words per core card and #{r.call(:callout_words)} per callout"
    assert_includes body, "#{l.call(:blocks_per_card).join(' to ')} blocks per card"
    assert_includes body, "Core cards: #{l.call(:core_cards).join(' to ')}"
    assert_includes body, "#{l.call(:checks_core).join(' to ')} checks outside the `try` card"
    assert_includes body, "At most #{r.call(:visuals_core_max)} diagrams, schemas and procedures in core"
    assert_includes body, "at most #{r.call(:states_max)} states"
    assert_includes body, "Depth (`more` blocks and extra cards) at most #{r.call(:extra_words)} words, one `more` at most #{r.call(:more_words)}"
    assert_includes body, "At most 3 roles whose carrier is an icon"
    assert_equal 3, r.call(:icon_roles_per_card)
    assert_includes body, "banco brief show lesson-v1"
  end

  # The lesson brief is the brief of release 1 (math and italian) and of what is available: the roles, icons and step verbs of the
  # other subjects are in their own addenda (`banco brief show lesson-SUBJECT`), which the tests below check.
  test "the lesson brief names every role, icon, step verb and available diagram type of release 1, and no ui icon" do
    body = Brief.find("lesson").body
    palette = YAML.safe_load_file(Rails.root.join("config/banco/lesson_palette.yml"))
    icons = YAML.safe_load_file(Rails.root.join("config/banco/icons.yml"))
    release1 = %w[math italian]
    (palette["common"].keys + release1.flat_map { |s| palette[s]["roles"].keys }).uniq.each { |role| assert_includes body, "`#{role}`", role }
    release1.each { |s| palette["step_tags"][s].each_key { |tag| assert_includes body, "`#{tag}`", tag } }
    (icons["structural"].keys + release1.flat_map { |s| icons["subjects"][s].keys }).uniq.each { |icon| assert_includes body, "`#{icon}`", icon }
    # `check` is also a block name of the brief, so it cannot tell a ui icon from the block
    icons["ui"].keys.reject { |k| icons["structural"].key?(k) || icons["subjects"].values.any? { |l| l.key?(k) } || k == "check" }.each do |name|
      assert_not_includes body, "`#{name}`", "#{name} is a ui icon: an agent does not name it"
    end
    Lessons::Types.names(:diagram, status: "available").each { |type| assert_includes body, "`#{type}`", type }
    icon_names = icons["structural"].keys + icons["subjects"].values.flat_map(&:keys) # `map` and `scale` are also icons
    Lessons::Types.names(:diagram).reject { |t| Lessons::Types.available?(:diagram, t) || icon_names.include?(t) }.each { |type| assert_not_includes body, "`#{type}`", "#{type} is not available: the brief does not teach it yet" }
  end

  test "each subject addendum lists the roles, step verbs, icons and diagram types of its subject, with their status" do
    palette = YAML.safe_load_file(Rails.root.join("config/banco/lesson_palette.yml"))
    icons = YAML.safe_load_file(Rails.root.join("config/banco/icons.yml"))
    SUBJECT_BRIEFS.each do |subject|
      body = Brief.find("lesson-#{subject.tr('_', '-')}").body
      palette[subject]["roles"].each_key { |role| assert_includes body, "`#{role}`", "#{subject}: #{role}" }
      palette["step_tags"][subject].each_key { |tag| assert_includes body, "`#{tag}`", "#{subject}: #{tag}" }
      icons["subjects"][subject].each_key { |icon| assert_includes body, "`#{icon}`", "#{subject}: #{icon}" }
      assert_includes body, "banco brief show lesson", subject
    end
  end

  # D-414: the lesson-math brief teaches `geometry` and the `functions` of `cartesian` with worked examples: each one must be accepted by the parser and the checks,
  # and the brief must name every geometry key the schema has, so that the brief and the schema cannot drift apart.
  test "the lesson-math brief's worked examples are clean diagrams and it names every field of geometry and of a function" do
    body = Brief.find("lesson-math").body
    blocks = body.scan(/^```\n(::: diagram .*?\n:::)\n```/m).flatten
    assert_equal %w[geometry geometry cartesian], blocks.map { |b| b[/\A::: diagram (\w+)/, 1] }
    blocks.each do |block|
      lines = block.lines.map(&:chomp)
      head = Lessons::Directives.opening(lines.first.delete_prefix(":::").strip, 1)
      data = Lessons::Directives.build(head, lines[1..-2], 2).first.fetch("diagram")
      assert_empty Banco::Schemas.validate("diagram", data).map(&:to_h), head[:arg]
      assert_empty Lessons::Diagrams.check(data, subject: "math").map { |f| "#{f.path} #{f.message}" }, head[:arg]
    end
    schema = Lessons::Diagrams.schema_def("geometry")
    shape = schema.dig("properties", "shapes", "items", "properties").keys
    mark = schema.dig("properties", "marks", "items", "properties").keys
    (schema["properties"].keys - %w[type alt_it caption_it size states] + shape + mark + Lessons::Diagrams.schema_def("cartesian").dig("properties", "functions", "items", "properties").keys).uniq.each do |key|
      assert(body.include?("`#{key}`") || body.include?("#{key}:"), "the lesson-math brief does not name #{key}")
    end
  end

  # D-420: the english and spanish briefs teach `floor_plan` with a worked example each: it must be accepted by the parser, the bilingual schema of its subject and the checks, and the
  # lesson brief must name every field of the figure, so that the briefs and the schema cannot drift apart.
  test "the floor_plan examples of the english and spanish briefs are clean figures, and the lesson brief names every field of the plan" do
    { "english" => "en", "spanish" => "es" }.each do |subject, lang|
      body = Brief.find("lesson-#{subject}").body
      blocks = body.scan(/^```\n(::: diagram floor_plan\n.*?\n:::)\n```/m).flatten
      assert_equal 1, blocks.size, subject
      lines = blocks.first.lines.map(&:chomp)
      head = Lessons::Directives.opening(lines.first.delete_prefix(":::").strip, 1)
      data = Lessons::Directives.build(head, lines[1..-2], 2).first.fetch("diagram")
      assert_empty Banco::Schemas.for_subject("diagram", subject).validate(data).map(&:to_h), subject
      folded = Lessons::Bilingual.fold(data, lang).except("lang", "tr")
      assert_empty Lessons::Diagrams.check(folded, subject: subject).map { |f| "#{f.path} #{f.message}" }, subject
      assert_includes body, "`floor_plan`"
      folded.fetch("items").filter_map { |item| item["icon"] }.each { |icon| assert Lessons::Icons.allowed?(subject, icon), icon }
    end
    schema = Lessons::Diagrams.schema_def("floor_plan")
    room = schema.dig("properties", "rooms", "items", "properties").keys
    door = schema.dig("properties", "doors", "items", "properties").keys
    item = schema.dig("properties", "items", "items", "properties").keys
    body = Brief.find("lesson").body
    (schema["properties"].keys - %w[type alt_it caption_it size states] + room + door + item).uniq.each do |key|
      assert(body.include?("`#{key}`") || body.include?("#{key}:") || body.include?("#{key}?"), "the lesson brief does not name #{key}")
    end
  end

  test "the lesson brief names the error codes of the lesson/2 checks it teaches" do
    body = Brief.find("lesson").body
    codes = body.scan(/\b[EW]-[A-Z]+(?:-[A-Z]+)*\b/).uniq
    Validation::Findings # Validation::Codes lives in findings.rb
    assert_empty codes - Validation::Codes.all.keys - %w[E-STALE-BASE], "codes the registry does not know" # E-STALE-BASE is an API code
    %w[E-LESSON-CARD E-LESSON-CARDS E-CARD-NO-VISUAL E-CARD-WORDS E-CARD-BLOCKS E-CARD-ROLES E-LESSON-BLOCK E-LESSON-CHECKS
       E-LESSON-VISUALS E-LESSON-DIAGRAM E-LESSON-ALT E-LESSON-ROLE E-LESSON-ICON E-LESSON-LINK E-LESSON-MARKUP E-LESSON-MAP W-MATH-LAST-NOTE E-ACCEPT-IS-ERROR].each do |code|
      assert_includes codes, code
    end
  end

  test "the lesson-review brief (version 2) has the 11 points and the 8 of lesson/1, and says to look at the screenshots" do
    body = Brief.find("lesson-review").body
    assert_includes body, "exactly **11 points**"
    assert_includes body, "exactly **8 points**"
    assert_includes body, "look at every card's screenshot at 390 pixels"
    assert_includes body, "11. Free pages"
  end

  test "the solve and review briefs send the agent to the figure files and never to dont_know for a missing figure (D-320)" do
    solve = Brief.find("solve").body.squish
    assert_includes solve, "Look at every figure file before you answer"
    assert_includes solve, "Never answer `dont_know` because a figure is missing"
    assert_includes solve, "banco-figures/REV/"
    assert_includes Brief.find("review").body.squish, "Look at every figure file"
  end

  test "the item briefs that teach solutions warn that options, rows and steps are shuffled (W-SOLUTION-STORED-ORDER, D-335)" do
    %w[practice-item diagnosis-item].each do |name|
      body = Brief.find(name).body
      assert_includes body, "W-SOLUTION-STORED-ORDER", name
      assert_includes body.squish, "shuffled for every student", name
    end
    Validation::Findings # Validation::Codes lives in findings.rb
    assert Validation::Codes.known?("W-SOLUTION-STORED-ORDER")
  end

  test "the practice-item brief states the pool and hint rules of the rules file" do
    body = Brief.find("practice-item").body.squish
    assert_includes body, "at least #{Validation::Rules.get(:practice, :min_static_instances)} instances"
    assert_includes body, "fewer than #{Validation::Rules.get(:practice, :min_instances_per_code)} instances"
    assert_match(/write 3/i, body)
    assert_includes Brief.find("review").body, "12. Hints"
    assert_includes Brief.find("review").body, "13. Messages and solution"
  end
end
