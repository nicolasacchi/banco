require "test_helper"
require_relative "../support/validation_servers"
require_relative "../support/chrome_helper"
require_relative "../support/lesson2_fixtures"

# The gallery of the `floor_plan` figure (test/fixtures/lesson2/gallery/floor-plan.md: a bilingual english lesson, D-420) drawn by the render check in the server's
# Chrome (WAVE2 V6): every card at every viewport with no finding, no «translation missing», one WebP per core card and viewport. BANCO_SHOT_DIR=/some/dir keeps the
# shots as files for the look gate. The Ruby checks run without Chrome; the render check needs it (BROWSER_PATH) and skips without.
class FloorPlanGalleryTest < ActiveSupport::TestCase
  include ChromeHelper

  GALLERY = Rails.root.join("test/fixtures/lesson2/gallery/floor-plan.md")

  def body
    @body ||= Lessons::Parser2.call(GALLERY.read, Validation::Findings.new).body
  end

  def figures
    list = []
    walk = ->(n) { n.is_a?(Hash) ? ((list << n) if n["type"] == "floor_plan"; n.each_value(&walk)) : (n.each(&walk) if n.is_a?(Array)) }
    walk.call(body)
    list
  end

  test "the gallery parses with nothing held back, and every plan is clean for the Ruby checks, in the language of the lesson as the Italian layer" do
    findings = Validation::Findings.new
    Lessons::Parser2.call(GALLERY.read, findings)
    assert_empty findings.map { |f| "#{f.code} #{f.field}: #{f.message}" }
    assert_equal 6, figures.size, "a flat, a select over rooms, two over objects, a house and a classroom"
    assert_equal 5, body["cards"].size
    figures.each { |d| assert_empty Lessons::Diagrams.check(Lessons::Bilingual.fold(d, "en").except("lang", "tr"), subject: "english").map(&:message), d["alt_it"] }
    full = Validation::LessonChecks.call(GALLERY.read, subject: "english", context: Lesson2Fixtures.context("english")).findings
    assert_empty full.select { |f| f.code.start_with?("E-DIAGRAM", "E-LANG", "E-SELECT", "E-CHECK") || f.field.to_s.match?(%r{/diagram}) }.map { |f| "#{f.code} #{f.field}: #{f.message}" }
  end

  test "the gallery passes the render check at every viewport, with no translation missing, and its shots can be kept for the eye" do
    require_chrome!
    shots_dir = Dir.mktmpdir("lesson-shots")
    ENV["BANCO_LESSON_SHOTS_DIR"] = shots_dir
    subject = Subject.find_by(key: "english") || Subject.create!(key: "english", name_it: "Inglese", position: 2)
    lesson = Lesson.create!(subject: subject, key: body["key"], kind: "ripasso")
    md = GALLERY.read
    revision = LessonRevision.create!(lesson: lesson, seq: 1, source_md: md, source_sha256: Digest::SHA256.hexdigest(md), body_json: JSON.generate(body),
                                      rules_version: Validation::Rules.version.to_s, warnings_json: "[]")
    Validation::LessonRenderCheck.new(revision).call
    row = LessonRender.where(lesson_revision_id: revision.id).order(:id).last
    dump = row.result["errors"].map { |e| "#{e['code']} card #{e['card']} #{e['state'] || '-'} #{e['viewport']} #{e['where']}: #{e['message']}" }.join("\n")
    assert_empty row.result["errors"].select { |e| e["message"].to_s.start_with?("translation") }, dump
    assert_equal "passed", row.status, dump
    if ENV["BANCO_SHOT_DIR"]
      FileUtils.mkdir_p(ENV["BANCO_SHOT_DIR"])
      row.shots.each { |s| File.binwrite(File.join(ENV["BANCO_SHOT_DIR"], "floor-plan-#{s['viewport']}-card#{s['card']}#{"-#{s['state']}" if s['state']}.webp"), LessonShots.read(s["sha256"])) }
    end
    assert_operator row.shots.size, :>=, 5 * 3
  ensure
    ENV.delete("BANCO_LESSON_SHOTS_DIR")
    FileUtils.rm_rf(shots_dir) if shots_dir
  end
end
