require "test_helper"
require_relative "../support/validation_servers"
require_relative "../support/chrome_helper"
require_relative "../support/lesson_render_world"

# Round 13b (D-417), in the server's Chrome: a ring of stages whose words are wider than the text area of their node (test/fixtures/lesson2/gallery/round13b.md) is drawn at
# every viewport of the render check with no finding at all: the box holds its longest word, and the hidden measuring probe is not judged as page content.
# Needs Chrome (BROWSER_PATH); skips without.
class Round13bTest < ActiveSupport::TestCase
  include ChromeHelper
  include LessonRenderWorld

  GALLERY = Rails.root.join("test/fixtures/lesson2/gallery/round13b.md")

  setup { require_chrome! }

  test "a ring with a word wider than its text area passes the render check at every viewport" do
    findings = Validation::Findings.new
    parsed = Lessons::Parser2.call(GALLERY.read, findings)
    assert parsed&.body, findings.map(&:message).first(3).join("; ")
    revision = store_lesson2!(parsed.body, key: "ripasso.business.gallery-round13b")
    Validation::LessonRenderCheck.new(revision).call
    row = LessonRender.where(lesson_revision_id: revision.id).order(:id).last
    assert_equal "passed", row.status, row.result["errors"].map { |e| "#{e['code']} card #{e['card']} #{e['viewport']}: #{e['message']} (#{e['where']})" }.join("\n")
  end
end
