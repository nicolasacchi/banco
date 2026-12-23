require "test_helper"
require_relative "../support/validation_servers"
require_relative "../support/chrome_helper"
require_relative "../support/lesson_render_world"

# The gallery of the math family (test/fixtures/lesson2/gallery/math.md: `geometry` and the `functions` of `cartesian`, D-414) drawn by the render check in the
# server's Chrome (WAVE2 V6): every card at every viewport with no finding, one WebP per core card and viewport. BANCO_SHOT_DIR=/some/dir keeps the shots as
# files for the look gate. The Ruby checks run without Chrome; the render check needs it (BROWSER_PATH) and skips without.
class MathGalleryTest < ActiveSupport::TestCase
  include ChromeHelper
  include LessonRenderWorld

  GALLERY = Rails.root.join("test/fixtures/lesson2/gallery/math.md")

  def body
    @body ||= Lessons::Parser2.call(GALLERY.read, Validation::Findings.new).body
  end

  test "the gallery parses with nothing held back (geometry is available), and every figure is clean for the Ruby checks" do
    findings = Validation::Findings.new
    Lessons::Parser2.call(GALLERY.read, findings)
    assert_empty findings.map { |f| "#{f.code} #{f.field}: #{f.message}" }
    list = []
    walk = ->(n) { n.is_a?(Hash) ? ((list << n) if n["type"] && n["alt_it"]; n.each_value(&walk)) : (n.each(&walk) if n.is_a?(Array)) }
    walk.call(body)
    assert_equal %w[cartesian geometry], list.map { |d| d["type"] }.uniq.sort
    list.each { |d| assert_empty Lessons::Diagrams.check(d, subject: "math").map(&:message), d["alt_it"] }
    assert_equal 9, body["cards"].size
  end

  test "the gallery passes the render check at every viewport and its shots can be kept for the eye" do
    require_chrome!
    shots_dir = Dir.mktmpdir("lesson-shots")
    ENV["BANCO_LESSON_SHOTS_DIR"] = shots_dir
    revision = store_lesson2!(body, key: "ripasso.math.gallery-geometry")
    Validation::LessonRenderCheck.new(revision).call
    row = LessonRender.where(lesson_revision_id: revision.id).order(:id).last
    assert_equal "passed", row.status, row.result["errors"].map { |e| "#{e['code']} card #{e['card']} #{e['viewport']}: #{e['message']}" }.join("\n")
    if ENV["BANCO_SHOT_DIR"]
      FileUtils.mkdir_p(ENV["BANCO_SHOT_DIR"])
      row.shots.each { |s| File.binwrite(File.join(ENV["BANCO_SHOT_DIR"], "math-#{s['viewport']}-card#{s['card']}.webp"), LessonShots.read(s["sha256"])) }
    end
    assert_operator row.shots.size, :>=, 9 * 3
  ensure
    ENV.delete("BANCO_LESSON_SHOTS_DIR")
    FileUtils.rm_rf(shots_dir) if shots_dir
  end
end
