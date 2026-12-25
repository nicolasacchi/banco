require "test_helper"
require_relative "../../support/exam_world"

# Which papers a student sees and where he is with each (D-436).
class ExamCatalogTest < ActiveSupport::TestCase
  include ExamWorld

  def entries(student, view: nil) = Subject.order(:position).flat_map { |subject| Exams::Catalog.for(student, subject, view: view) }
  def keys(student, view: nil) = entries(student, view: view).map { |entry| [ entry.key, entry.revision.seq, entry.approved ] }

  test "the official student sees approved papers; a trial student and the drafts view the latest ones, flagged" do
    build_exam_world
    preview = Student.current_preview
    assert_equal [ [ "math.prova-1", 1, true ], [ "english.prova-1", 1, true ] ].sort, keys(@official).sort
    assert_equal [ [ "math.prova-1", 1, true ], [ "math.prova-2", 1, false ], [ "english.prova-1", 1, true ] ].sort, keys(@trial).sort
    assert_equal keys(@official), keys(preview, view: :official)
    assert_equal keys(@trial), keys(preview, view: :drafts)
    assert_equal %w[math.prova-1 math.prova-2], Exams::Catalog.for(@trial, @subject).map(&:key)
    assert_equal %w[english.prova-1 math.prova-1 math.prova-2], Exams::Catalog.keys(@trial)
  end

  test "a newer revision does not reach the official student until it is approved" do
    build_exam_world
    second = revise_exam!("math.prova-1") { |body| body["title_it"] = "Prova 1, riscritta" }
    assert_equal [ 1, true ], Exams::Catalog.find(@official, "math.prova-1").then { |e| [ e.revision.seq, e.approved ] }
    assert_equal [ 2, false ], Exams::Catalog.find(@trial, "math.prova-1").then { |e| [ e.revision.seq, e.approved ] }
    approve_exam!(second)
    assert_equal second, Exams::Catalog.find(@official, "math.prova-1").revision
    assert_equal second, Exams::Approvals.current(second.exam)
    assert_equal [ second ], Exams::Approvals.of_subject(@subject)
  end

  test "no paper of a subject he does not see, and none for a guest preview without a view" do
    build_exam_world(release: false)
    assert_empty keys(@official) + Exams::Catalog.keys(@official)
    assert_nil Exams::Catalog.find(@official, "math.prova-1")
    assert_equal 3, keys(@trial).size
    assert_nil Exams::Catalog.find(@trial, "math.prova-9")
    assert_empty keys(Student.current_preview)
  end

  test "the revision of a list has the facts of its paper without the text, and the text when it is asked" do
    build_exam_world
    revision = Exams::Catalog.for(@official, @subject).sole.revision
    body = exam_body("math.prova-1")
    assert_not revision.has_attribute?(:body_json)
    assert_equal body.slice(*ExamRevision::FACTS), revision.facts
    assert_equal revision.facts, ExamRevision.find(revision.id).facts
    assert_equal body, revision.body
  end

  test "comincia and ho finito are two events, written once, and the sheet stays the one he started with" do
    build_exam_world
    entry = Exams::Catalog.find(@official, "math.prova-1")
    progress = Exams::Progress.new(@official)
    assert_equal :todo, progress.state(entry.exam)
    assert_equal false, progress.finish!(entry)
    assert_equal :todo, progress.state(entry.exam)
    2.times { progress.start!(entry) }
    Exams::Progress.new(@official).start!(entry)
    assert_equal :started, progress.state(entry.exam)

    second = revise_exam!("math.prova-1") { |body| body["title_it"] = "Prova 1, riscritta" }
    approve_exam!(second)
    newer = Exams::Catalog.find(@official, "math.prova-1")
    assert_equal second, newer.revision
    2.times { assert progress.finish!(newer) }
    assert_equal :finished, Exams::Progress.new(@official).state(entry.exam)
    assert_equal entry.revision, Exams::Progress.new(@official).revision(entry.exam)
    events = AppEvent.where(kind: %w[exam_started exam_finished]).order(:id)
    assert_equal [ [ "exam_started", @official.id ], [ "exam_finished", @official.id ] ], events.map { |e| [ e.kind, e.student_id ] }
    assert_equal [ { "exam" => "math.prova-1", "exam_revision_id" => entry.revision.id } ], events.map { |e| JSON.parse(e.payload_json) }.uniq
    assert_equal :todo, Exams::Progress.new(@trial).state(entry.exam)
  end

  test "a «Comincia» of another request at the same moment is seen past the query cache: one event" do
    build_exam_world
    entry = Exams::Catalog.find(@official, "math.prova-1")
    AppEvent.cache do
      progress = Exams::Progress.new(@official)
      assert_equal :todo, progress.state(entry.exam)
      payload = JSON.generate(exam: "math.prova-1", exam_revision_id: entry.revision.id)
      AppEvent.connection.raw_connection.execute("INSERT INTO app_events (kind, student_id, payload_json, created_at) VALUES ('exam_started', #{@official.id}, '#{payload}', '2026-12-25 10:00:00')")
      progress.start!(entry)
      assert_equal 10, progress.started_at(entry.exam).utc.hour
    end
    assert_equal 1, AppEvent.where(kind: "exam_started").count
  end

  test "the preview keeps the state in its session and writes nothing" do
    build_exam_world
    preview = Student.current_preview
    entry = Exams::Catalog.find(preview, "math.prova-1", view: :official)
    session = {}
    assert_raises(ArgumentError) { Exams::Progress.new(preview) }
    assert_no_difference -> { AppEvent.count } do
      Exams::Progress.new(preview, session: session).start!(entry)
      session = JSON.parse(JSON.generate(session)) # what a cookie gives back
      assert_equal :started, Exams::Progress.new(preview, session: session).state(entry.exam)
      Exams::Progress.new(preview, session: session).finish!(entry)
    end
    session = JSON.parse(JSON.generate(session))
    progress = Exams::Progress.new(preview, session: session)
    assert_equal [ :finished, entry.revision ], [ progress.state(entry.exam), progress.revision(entry.exam) ]
    assert_operator progress.started_at(entry.exam), :<=, progress.finished_at(entry.exam)
  end
end
