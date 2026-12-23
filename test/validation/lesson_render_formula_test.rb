require "test_helper"
require_relative "../support/validation_servers"
require_relative "../support/chrome_helper"
require_relative "../support/lesson_render_world"

# A formula with an «=» that stands alone (a step of a worked example, a side of a mistakes card) is drawn as two coloured member tiles. A fraction
# in a tile hung out of it (the tile was only as tall as the line), and a formula wider than its box was cut at the card's edge; the render check
# said nothing about either (lessons 2818 and 2829). The tile now holds what it colours, a wide formula scrolls in its own box, and the check
# reports a formula that a box cuts, so that an author shortens it.
class LessonRenderFormulaTest < ActiveSupport::TestCase
  include ChromeHelper
  include LessonRenderWorld

  PHONE = "390x844-cream".freeze
  WIDE = "m = \\frac{y_2 - y_1 + 100 + 200 + 300 + 400}{x_2 - x_1 + 100 + 200 + 300 + 400} = \\frac{(-3) - 5 + 1000000 + 2000000}{(-1) - 4 + 1000000 + 2000000}".freeze

  setup do
    require_chrome!
    @shots_dir = Dir.mktmpdir("lesson-shots")
    ENV["BANCO_LESSON_SHOTS_DIR"] = @shots_dir
  end

  teardown do
    ENV.delete("BANCO_LESSON_SHOTS_DIR")
    FileUtils.rm_rf(@shots_dir)
  end

  def render(mistakes, steps)
    mistake_blocks = mistakes.map { |wrong, right| { "type" => "mistake", "group_it" => "Pendenza", "wrong_it" => "$#{wrong}$", "right_it" => "$#{right}$", "why_it" => "Controlla i segni." } }
    example = { "type" => "example", "problem_it" => "Calcola.", "steps" => steps.map { |tex| { "tag" => "develop", "do_it" => "$#{tex}$", "why_it" => "Sostituisci." } } }
    body = with_card(with_card(served("equations"), mistake_blocks), [ example ])
    revision = store_lesson2!(body)
    Validation::LessonRenderCheck.new(revision).call
    LessonRender.where(lesson_revision_id: revision.id).order(:id).last
  end

  def dump(row)
    row.result["errors"].map { |e| "#{e['code']} card #{e['card']} #{e['viewport']}: #{e['message']} (#{e['where']})" }.join("\n")
  end

  test "a lone equation with role colours and fractions fits at 390 px, in a mistakes card and in an example's steps" do
    row = render([ [ "m = \\frac{y_2 - y_1}{x_2 - x_1} = \\frac{-3 - 5}{4 - (-1)}", "m = \\frac{(-3) - 5}{(-1) - 4} = \\frac{-8}{-5}" ],
                   [ "\\frac{-6}{-2} = 3", "x = \\frac{-6}{-2} = \\frac{3}{1}" ] ],
                 [ "m = \\frac{y_2 - y_1}{x_2 - x_1} = \\frac{(-3) - 5}{(-1) - 4}", "\\frac{-6}{-2} = 3", "x = \\frac{-6}{-2}" ])
    assert_equal "passed", row.status, dump(row)
    assert_includes row.result["viewports"], PHONE
  end

  test "a lone equation wider than its box is E-LESSON-OVERFLOW at the phone, in a mistakes card and in a step" do
    row = render([ [ WIDE, WIDE ] ], [ WIDE ])
    assert_equal "failed", row.status, dump(row)
    errors = row.result["errors"].select { |e| e["code"] == "E-LESSON-OVERFLOW" && e["viewport"] == PHONE }
    assert_equal [ 14, 15 ], errors.map { |e| e["card"] }.uniq.sort, dump(row)
    assert errors.all? { |e| e["where"].to_s.start_with?("m=") }, dump(row)
  end
end
