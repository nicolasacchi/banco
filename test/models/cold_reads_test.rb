require "test_helper"
require_relative "../support/course_rows"
require_relative "../support/grading_review_world"

# D-430: what the lists, the states and the plans ask of an exercise, of an instance and of a topic comes from an index and never from the row. The indexes
# hold SQL expressions, so these tests say that the code still asks for exactly what they hold, and that the short way and the whole text agree.
class ColdReadsTest < ActiveSupport::TestCase
  include CourseRows

  setup { build_course }

  def plan_of(scope) = ApplicationRecord.connection.select_rows("EXPLAIN QUERY PLAN #{scope.to_sql}").map(&:last)

  test "the facts are read from their indexes, no row is opened" do
    plans = { "item_revisions" => ItemRevision.by_facts.where(id: [ 1, 2 ]).select(:id, :item_id, ItemRevision::FACTS_SQL),
              "item_instances" => ItemInstance.by_facts.where(id: [ 1, 2 ]).select(:id, :item_revision_id, :fingerprint, *ItemInstance::FACTS_SQL),
              "topic_revisions" => TopicRevision.light.where(id: [ 1, 2 ]) }
    plans.each { |table, scope| assert_equal [ "SEARCH #{table} USING COVERING INDEX index_#{table}_on_facts (id=?)" ], plan_of(scope) }
  end

  test "the decisions of a kind, the verdicts and who worked on an item or a lesson come from an index too" do
    [ Decision.where(kind: "approve_topic").order(:id).select(:id, :subject_id, :student_id, :created_at, :payload_json),
      ItemValidation.where(item_revision_id: [ 1, 2 ]).order(:seq).select(:id, :item_revision_id, :seq, :status, :codes_json, :rules_version),
      ItemRevision.where(item_id: [ 1, 2 ]).order(:item_id, :seq).select(*ItemWork::LIGHT),
      LessonRevision.where(lesson_id: [ 1, 2 ]).order(:lesson_id, :seq).select(*LessonWork::LIGHT) ].each do |scope|
      assert_match(/USING COVERING INDEX/, plan_of(scope).first, scope.to_sql)
    end
  end

  test "the facts of a revision are the fields of its item.json" do
    full = make_revision("facts-full", "math.integer-operations", component: "ordering", instances: 1)
    body = full.body.merge("accent_policy" => "flag", "form" => [ "lowest_terms" ], "form_skill" => "math.fractions")
    named = ItemRevision.create!(item: full.item, seq: 2, body_json: JSON.generate(body), file_sessions_json: "{}")
    facts = ItemRevision.facts([ full.id, named.id, named.id + 1 ])
    assert_equal [ full.id, named.id ], facts.keys
    [ full, named ].each do |revision|
      assert_equal revision.item_id, facts[revision.id].item_id
      assert_equal ItemRevision::FACTS.index_with { |name| revision.body[name] }, facts[revision.id].body
    end
  end

  test "the facts of an instance are what its display and its hints say" do
    revision = make_revision("facts-item", "math.integer-operations", instances: 0)
    rows = { "ordering" => [ { elements: [ 1, 2, 3 ] }, [ "a", "b" ], [ 3, 0, 2 ] ], "matching" => [ { left: [ 1, 2 ], right: [ 1, 2, 3 ] }, { hints_en: [ "a" ], hints_it: [ "a", "b" ] }, [ 0, 2, 1 ] ],
             "number" => [ { stem_it: "2+2" }, { hints_it: [ "a", "b", "c" ] }, [ 0, 0, 3 ] ], "choice" => [ { options: [] }, nil, [ 0, 0, 0 ] ], "fraction" => [ { stem_it: "1/2" }, [], [ 0, 0, 0 ] ] }
    made = rows.map do |component, (display, hints, expected)|
      instance = ItemInstance.create!(item_revision: revision, display_json: JSON.generate(display), answer_json: "1", hints_json: hints && JSON.generate(hints), fingerprint: "print-#{component}")
      [ instance, expected ]
    end
    facts = ItemInstance.facts(made.map { |instance, _| instance.id })
    made.each do |instance, expected|
      fact = facts.fetch(instance.id)
      assert_equal [ revision.id, instance.fingerprint ], [ fact.item_revision_id, fact.fingerprint ]
      assert_equal expected, [ fact.elements, fact.left, fact.own_hints ]
      assert_equal Practice::Instances.hints(instance).size, fact.own_hints
    end
    assert_equal({ revision.id => made.map { |instance, _| instance.id } }, ItemInstance.facts_of([ revision.id ]).transform_values { |list| list.map(&:id) })
  end

  test "a light topic revision knows its skills, and its text when asked" do
    most = JSON.parse(Rails.root.join("config/banco/schemas/topic.json").read).dig("properties", "practice", "maxItems")
    assert_equal most + 1, TopicRevision::FACTS_SQL.scan("].skill").size, "the index holds as many skills as a topic may have, and one place to see that there are more"
    skills = Array.new(most) { |i| "math.skill-#{i}" }
    revision = make_topic(make_lesson, skills.reverse.index_with { |skill| [ make_practice_item(skill.tr(".", "-"), skill, instances: 1) ] })
    light = TopicRevision.light.find(revision.id)
    assert_equal [ skills.reverse, skills.reverse ], [ light.skills, revision.skills ]
    assert_not light.has_attribute?(:body_json)
    assert_equal revision.body, light.body
    again = TopicRevision.light.find(revision.id)
    TopicRevision.read_bodies([ again, revision ])
    assert_equal revision.pinned_item_revision_ids, again.pinned_item_revision_ids
  end

  test "a topic with more skills than the index holds loses none: its text is read" do
    skills = Array.new(7) { |i| "math.skill-#{i}" }
    revision = make_topic(make_lesson, skills.index_with { |skill| [ make_practice_item(skill.tr(".", "-"), skill, instances: 1) ] })
    assert_equal skills, TopicRevision.light.find(revision.id).skills
  end

  test "the newest revision of each subject opens no other row" do
    [ CourseRevision, SkillGraphRevision, BlueprintRevision ].each do |model|
      plan = plan_of(model.newest).join(" | ")
      assert_match(/SEARCH #{model.table_name} USING INTEGER PRIMARY KEY/, plan)
      assert_no_match(/SCAN #{model.table_name}(?! USING COVERING INDEX)/, plan)
    end
    3.times { |i| SkillGraphRevision.create!(subject: @subject, seq: i + 2, body_json: "{\"skills\":[]}") }
    assert_equal [ 4 ], SkillGraphRevision.newest.where(subject: @subject).pluck(:seq)
  end
end

# The fold reads the tries of a student from the short fields; the page of one serve reads its whole rows. Both must say the same of every serve.
class ColdPracticeTest < ActiveSupport::TestCase
  include GradingReviewWorld

  test "a serve read among all the others is the serve read alone, with its rows" do
    build_grading_review_world
    rows = Practice::Loader.for(@official, subject: @subject, now: @clock.now, seeds: false).serves
    assert_operator rows.size, :>=, 10
    rows.each do |row|
      serve = PracticeServe.find(row.id)
      assert_equal Practice::Loader.status_of(serve, now: @clock.now), row.status, "serve #{row.id}"
      assert_equal [ serve.item_instance.fingerprint, serve.item_instance.item_revision.item_id ], [ row.fingerprint, row.item_id ]
    end
  end
end
