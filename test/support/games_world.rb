require_relative "pages_lesson_world"

# «Giochi» (D-429): StudentCourseWorld with lessons that pin free pages. Every topic is invented; the lesson is the served fixture of
# Lesson2PageWorld with one more extra card holding the `page` block (what the page of the game reads of a lesson is the pin alone).
module GamesWorld
  include PagesLessonWorld

  GAME_CARD = 40
  OTHER_TOPIC = "lezione.math.altro".freeze
  OTHER_SKILL = "math.altro".freeze
  CAPTION = "Tocca il pulsante e **accendi** le lampade.".freeze

  # A stored page with a passed validation; +poster+ is the picture (any bytes).
  def lamps_page!(kit: "1.1", key: "math.pages-lamps", title: nil, poster: "poster", passed: true)
    files = page_files("math.pages-lamps") do |f|
      f["page.json"] = JSON.generate(JSON.parse(f["page.json"]).merge({ "key" => key, "title_it" => title }.compact))
    end
    revision = store_page!(files, key: key)
    shots = poster ? [ { kind: "ready", seed_index: 0, width: 1280, sha256: PageShots.put(poster) } ] : []
    pass_page!(revision, kit: kit, shots: shots) if passed
    revision
  end

  # The course of StudentCourseWorld whose one lesson pins +pages+, and, with +other+, a second topic of the same subject whose lesson pins those.
  def build_games_world(pages, other: nil, approve: true, release: true)
    @lesson2_name = "equations"
    @pinned = pages
    build_student_world(approve: approve, release: release && other.nil?)
    return unless other

    entry = ->(key, kind, title, skill) { { key: key, kind: kind, title_it: title, skills: [ skill ], minutes: 20, term: 1, after: [] } }
    course = build_course_map(skills: [], topics: [ entry.(TOPIC, "ripasso", TOPIC_TITLE, SKILL), entry.(OTHER_TOPIC, "lezione", "Frazioni", OTHER_SKILL) ])
    lesson = Lesson.create!(subject: @subject, key: OTHER_TOPIC, kind: "lezione")
    @pinned = other
    revision = LessonRevision.create!(lesson: lesson, seq: 1, source_md: "---\n", source_sha256: "1" * 64, rules_version: Validation::Rules.version.to_s, warnings_json: "[]",
                                      body_json: JSON.generate(lesson_body.merge("key" => OTHER_TOPIC, "skills" => [ OTHER_SKILL ])))
    items = Array.new(2) { |i| make_practice_item("altro-#{i + 1}", OTHER_SKILL, instances: 12) }
    @other_revision = TopicRevision.create!(lesson: lesson, seq: 1, course_revision: course, lesson_revision: revision,
                                            body_json: JSON.generate(schema: "banco.topic/1", key: OTHER_TOPIC, practice: [ { skill: OTHER_SKILL, items: items.map { |r| { item: r.item.key, revision: r.id } } } ]))
    approve_topic!(@other_revision) if approve
    release_course!(course) if release
  end

  # The same course with two skills in the topic of the game, OTHER_SKILL first; its block names the one it trains (+trains+, or none).
  def build_two_skills_world(page, trains:)
    @trains = trains
    build_games_world([ page ], approve: false, release: false)
    course = build_course_map(skills: [], topics: [ { key: TOPIC, kind: "ripasso", title_it: TOPIC_TITLE, skills: [ OTHER_SKILL, SKILL ], minutes: 30, term: 1, after: [] } ])
    others = Array.new(2) { |i| make_practice_item("altro-#{i + 1}", OTHER_SKILL, instances: 12) }
    practice = { OTHER_SKILL => others, SKILL => @revisions }.map { |skill, items| { skill: skill, items: items.map { |r| { item: r.item.key, revision: r.id } } } }
    @topic_revision = TopicRevision.create!(lesson: @lesson, seq: 2, course_revision: course, lesson_revision: @lesson_revision,
                                            body_json: JSON.generate(schema: "banco.topic/1", key: TOPIC, practice: practice))
    approve_topic!(@topic_revision)
    release_course!(course)
  end

  def lesson_body
    body = super
    return body unless @pinned

    cards = @pinned.each_with_index.map do |page, i|
      { "n" => GAME_CARD + i, "id" => "gioco-#{i + 1}", "level" => "extra", "role" => "idea", "title_it" => "Prova", "blocks" => [ { "n" => 1, "type" => "text", "text_it" => "Prova qui." }, { "n" => 2, "type" => "page", "page" => page.page.key, "revision" => page.id, "caption_it" => CAPTION, "skill" => @trains }.compact ] }
    end
    body.merge("cards" => body["cards"] + cards)
  end

  # The folders and the switch of a test with pages; pass the origin's start for a browser test.
  def with_pages_store!
    @pages_env = ENV.to_h.slice("BANCO_PAGES_DIR", "BANCO_PAGE_SHOTS_DIR", "BANCO_PAGES_ENABLED")
    @pages_dirs = %w[BANCO_PAGES_DIR BANCO_PAGE_SHOTS_DIR].map { |name| ENV[name] = Dir.mktmpdir }
    ENV["BANCO_PAGES_ENABLED"] = "1"
  end

  def drop_pages_store!
    %w[BANCO_PAGES_DIR BANCO_PAGE_SHOTS_DIR BANCO_PAGES_ENABLED].each { |k| @pages_env.key?(k) ? ENV[k] = @pages_env[k] : ENV.delete(k) }
    FileUtils.rm_rf(@pages_dirs)
  end
end
