require "test_helper"
require_relative "../support/validation_servers"
require_relative "../support/chrome_helper"
require_relative "../support/exam_world"

# An exam paper drawn in the server's Chrome (D-437): what it says aloud, the pictures, the findings, and the clips made from it. The drawing needs Chrome
# (BROWSER_PATH); it skips without.
class ExamRenderRunnerTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include ChromeHelper
  include ExamWorld

  setup do
    @shots_dir = Dir.mktmpdir("exam-shots")
    @clips_dir = Dir.mktmpdir("exam-clips")
    ENV["BANCO_LESSON_SHOTS_DIR"] = @shots_dir
    ENV["BANCO_SPEECH_CLIPS_DIR"] = @clips_dir
  end

  teardown do
    %w[BANCO_LESSON_SHOTS_DIR BANCO_SPEECH_CLIPS_DIR].each { |name| ENV.delete(name) }
    FileUtils.rm_rf([ @shots_dir, @clips_dir ])
  end

  def said(row, lang = "it") = row.segments.select { |s| s["lang"] == lang }.map { |s| s["text"] }.join("\n")

  test "a picture ends where a box begins, and a box taller than a picture is cut" do
    assert_equal [ [ 0, 900 ] ], Validation::ExamRenderRunner.pieces(900, [ 100, 500 ], 1000)
    assert_equal [ [ 0, 800 ], [ 800, 1000 ], [ 1800, 700 ] ], Validation::ExamRenderRunner.pieces(2500, [ 300, 800 ], 1000)
  end

  test "every paper is drawn, heard in both states and pictured at both widths, with no finding; its clips are made from that" do
    require_chrome!
    build_exam_world(subjects: %w[math italian english])
    stub = Speech::Client::Stub.new
    @papers.slice("math.prova-1", "italian.prova-1", "english.prova-1").each do |key, revision|
      assert_enqueued_with(job: SpeakExamRevisionJob, args: [ revision.id ]) { Speech::Client.using(stub) { RenderExamRevisionJob.perform_now(revision.id) } }
      row = ExamRender.latest_for(revision)
      assert_equal "passed", row.status, "#{key}: #{row.result}"
      assert_equal [ 390, 1280 ], row.shots.map { |s| s["width"] }.uniq
      row.shots.each { |s| assert_equal "RIFF", LessonShots.read(s["sha256"])[0, 4] }
      keep(key, row)
      assert_no_difference("ExamRender.count") { Speech::Client.using(nil) { RenderExamRevisionJob.perform_now(revision.id) } }
    end

    math = said(ExamRender.latest_for(@papers["math.prova-1"]))
    [ "Risolvi e verifica", "Cartoleria".downcase, "Passa dall'altra parte, quindi cambia segno", "Si porta il", "Faccio il conto contrario" ].each { |words| assert_includes math, words }
    assert_no_match(/Nota per il docente|\$|\[\[/, math)
    assert_includes said(ExamRender.latest_for(@papers["italian.prova-1"])), "resta un aratro senza buoi"
    english = ExamRender.latest_for(@papers["english.prova-1"])
    assert_includes said(english, "en"), "Emma lives in Bath"
    assert_includes said(english), "Chi cammina non va in macchina"
    assert_not_includes said(english), "Emma vive a Bath", "the translation is not read"

    paper = @papers["math.prova-1"]
    Speech::Client.using(stub) { SpeakExamRevisionJob.perform_now(paper.id) }
    coverage = Speech::Plan.coverage(paper)
    assert_operator coverage[:total], :>, 30
    assert_equal coverage[:total], coverage[:ready]
  end

  test "Chrome that cannot be reached is an error row at the last attempt, never a verdict; without a voice service nothing is asked of it" do
    build_exam_world(subjects: %w[math])
    paper = @papers["math.prova-1"]
    refused = ->(*, **) { raise Validation::ChromeRunner::Unavailable, "gone" }
    Validation::ChromeRunner.stub(:session, refused) { perform_enqueued_jobs { RenderExamRevisionJob.perform_later(paper.id) } }
    assert_equal [ "error" ], ExamRender.where(exam_revision: paper).map(&:status)
    assert_nil ExamRender.verdict_for(paper)
    ExamRender.create!(exam_revision: paper, status: "passed", rules_version: "16", harness_version: Validation::Harness.exam_version, result_json: "{}", shots_json: "[]", segments_json: "[]")
    assert_no_enqueued_jobs { Speech::Client.using(nil) { RenderExamRevisionJob.perform_now(paper.id) } }
    assert_nothing_raised { Speech::Client.using(nil) { SpeakExamRevisionJob.perform_now(paper.id) } }
  end

  test "a drawing that heard nothing is made again when it is asked for, and then no more" do
    build_exam_world(subjects: %w[math])
    paper = @papers["math.prova-1"]
    answers = [ nil, [] ]
    runner = Struct.new(:segments) { def call = Validation::ExamRenderRunner::Result.new(errors: [], shots: [], segments: segments, elapsed: 1, chrome_version: "Test/1") }
    Validation::ChromeRunner.stub(:session, ->(**, &block) { block.call(nil) }) do
      Validation::ExamRenderRunner.stub(:new, ->(*, **) { runner.new(answers.shift) }) do
        Speech::Client.using(Speech::Client::Stub.new) do
          assert_no_enqueued_jobs(only: SpeakExamRevisionJob) { RenderExamRevisionJob.perform_now(paper.id) }
          2.times { assert_enqueued_with(job: SpeakExamRevisionJob, args: [ paper.id ]) { RenderExamRevisionJob.perform_now(paper.id) } }
        end
      end
    end
    assert_equal [ nil, [] ], ExamRender.where(exam_revision: paper).order(:id).map(&:segments)
  end

  test "the purge keeps the pictures of the approved and of the latest revision, whatever their age" do
    build_exam_world(subjects: %w[math])
    approved = @papers["math.prova-1"]
    old, latest = %w[seconda terza].map { |n| revise_exam!("math.prova-1") { |body| body["title_it"] = "Prova 1, #{n}" } }
    sha = [ approved, old, latest ].to_h do |revision|
      stored = LessonShots.put("RIFF #{revision.seq}")
      ExamRender.create!(exam_revision: revision, status: "passed", rules_version: "16", harness_version: "h", result_json: "{}", shots_json: JSON.generate([ { sha256: stored } ]), created_at: 90.days.ago)
      [ revision, stored ]
    end
    assert_equal [ sha[old] ], LessonShots.purge[:deleted]
    assert LessonShots.exist?(sha[approved]) && LessonShots.exist?(sha[latest])
  end

  test "one job makes clips at a time, of a lesson or of a paper" do
    assert_equal SpeakLessonRevisionJob.new(1).concurrency_key, SpeakExamRevisionJob.new(2).concurrency_key
  end

  # BANCO_SHOT_DIR=/some/dir keeps the pictures as files for the eye.
  def keep(key, row)
    dir = ENV["BANCO_SHOT_DIR"] or return
    FileUtils.mkdir_p(dir)
    row.shots.each { |s| File.binwrite(File.join(dir, "#{key}-#{s['width']}-#{s['piece']}.webp"), LessonShots.read(s["sha256"])) }
  end
end
