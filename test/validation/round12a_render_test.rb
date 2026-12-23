require "test_helper"
require_relative "../support/validation_servers"
require_relative "../support/chrome_helper"
require_relative "../support/lesson_render_world"

# D-413: the mistakes card may hold eight mistake blocks (3 to 8 is the lesson brief's own range, E-CARD-BLOCKS stopped it at 6). The rule is only worth it
# if the phone still draws the card: eight blocks at 390 px, drawn by the render check, with no error on the card. Needs Chrome (BROWSER_PATH); skips without.
class Round12aRenderTest < ActiveSupport::TestCase
  include ChromeHelper
  include LessonRenderWorld

  setup do
    require_chrome!
    @shots_dir = Dir.mktmpdir("lesson-shots")
    ENV["BANCO_LESSON_SHOTS_DIR"] = @shots_dir
  end

  teardown do
    ENV.delete("BANCO_LESSON_SHOTS_DIR")
    FileUtils.rm_rf(@shots_dir)
  end

  def front
    <<~MD
      ---
      schema: banco.lesson/2
      key: ripasso.math.render-mistakes-#{SecureRandom.hex(2)}
      kind: ripasso
      subject: math
      title_it: "Otto errori da evitare"
      goals_it:
        - "**Riconoscere** otto errori"
        - "**Evitarli** con calma"
      skills: [math.render-mistakes]
      refs:
        - {source: prima-2025-26, line: 21, fragment: "una prova", role: taught_in}
      scope: studied
      minutes: 20
      calculator: false
      why_it: "Ogni errore si legge anche sul telefono. Il contenuto è inventato."
      ---
    MD
  end

  def mistake(i)
    <<~MD
      ::: mistake
      group_it: "Gruppo #{i}"
      wrong_it: "Errore numero #{i} scritto con parole semplici."
      right_it: "Giusto numero #{i} scritto con parole semplici."
      why_it: "Perché sì, al punto #{i}."
      :::
    MD
  end

  test "a mistakes card of eight mistake blocks is drawn at 390 px with no error" do
    md = "#{front}\n## Pensaci {idea icon=lightbulb}\n\nUna frase della scheda.\n\n## Errori da evitare {mistakes}\n\n#{(1..8).map { |i| mistake(i) }.join("\n")}"
    findings = Validation::Findings.new
    parsed = Lessons::Parser2.call(md, findings, allow_reserved: true)
    assert parsed&.body, "the lesson does not parse: #{findings.map(&:message).first(3)}"
    assert_equal 8, parsed.body["cards"].last["blocks"].size
    revision = store_lesson2!(parsed.body)
    Validation::LessonRenderCheck.new(revision).call
    row = LessonRender.where(lesson_revision_id: revision.id).order(:id).last
    mistakes = row.result["errors"].select { |e| e["card"] == 2 }
    assert_empty mistakes, mistakes.map { |e| "#{e['code']} #{e['viewport']} #{e['where']}: #{e['message']}" }.join("\n")
    assert row.result["timings"].any? { |t| t["card"] == 2 && t["viewport"] == "390x844-cream" }, "the card was drawn on the phone"
  end
end
