require "test_helper"
require_relative "../../support/lesson_render_world"
require_relative "../../support/speech_world"

# D-359 (round 17): a segment with nothing to say (marks alone) is no clip. The renders already stored hold some and are never rewritten, so the plan
# leaves them out, and the teacher's «N di M frasi pronte» reads as complete once the real ones are made.
class SpeechPlanTest < ActiveSupport::TestCase
  include SpeechWorld

  VECTORS = JSON.parse(Rails.root.join("test/fixtures/speech/nothing_to_say.json").read)

  test "the shared vectors say what has something to say, the same as lesson/speech.js" do
    assert_operator VECTORS["spoken"].size, :>, 10
    VECTORS["spoken"].each { |t| assert Speech::Plan.speakable?(t), t.inspect }
    VECTORS["silent"].each { |t| assert_not Speech::Plan.speakable?(t), t.inspect }
  end

  test "entries leaves out the segments of marks alone that a stored render holds, and keeps every other text and key as it is" do
    marks = VECTORS["silent"].reject(&:empty?).map { |t| seg("es", t) } + [ seg("it", "»"), seg("en", "?", 2) ]
    words = [ seg("it", "Ciao a tutti."), seg("es", "¿Cómo estás?", 2), seg("en", "5 €"), seg("es", "—¿Qué?") ]
    revision = revision_with_segments!(marks.first(10) + [ words[0] ] + marks.drop(10) + words.drop(1))
    entries = Speech::Plan.entries(revision)
    assert_equal words.map { |w| w["text"] }, entries.map(&:text)
    assert_equal words.map { |w| Speech::Key.for(Speech::Voices.voice_for(w["lang"], w["voice"]), w["text"]) }, entries.map(&:key)
  end

  test "coverage reads as complete when the clips of the real segments exist, whatever marks the stored segments hold" do
    revision = revision_with_segments!([ seg("es", "«"), seg("it", "Ciao."), seg("es", "» «"), seg("en", "Hello."), seg("es", "¿"), seg("es", "»?") ])
    assert_equal({ ready: 0, total: 2 }, Speech::Plan.coverage(revision))
    Speech::Plan.entries(revision).each { |e| SpeechClip.create!(key: e.key, engine: Speech::Voices.engine, voice: e.voice, lang: e.lang, bytes: 10) }
    assert_equal({ ready: 2, total: 2 }, Speech::Plan.coverage(revision))
  end
end
