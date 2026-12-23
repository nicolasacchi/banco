require "test_helper"
require "rake"
require_relative "../support/search_world"

# Keeping the index fresh: SearchIndexJob rebuilds named groups, and the rows that change what is searchable enqueue it.
class SearchIndexJobTest < ActiveJob::TestCase
  include SearchWorld

  def with_index_on_write(value = true)
    saved = Rails.configuration.x.search.index_on_write
    Rails.configuration.x.search.index_on_write = value
    yield
  ensure
    Rails.configuration.x.search.index_on_write = saved
  end

  test "the job rebuilds the groups it is given, or all of them" do
    build_search_world
    SearchIndexJob.perform_now([ "references" ])
    assert_equal 1, Search::Document.where(kind: "reference_article").count
    assert_equal 0, Search::Document.where(kind: "topic").count
    SearchIndexJob.perform_now([ "all" ])
    assert_operator Search::Document.where(kind: "topic").count, :>, 0
    SearchIndexJob.perform_now(nil)
    SearchIndexJob.perform_now([ "nonsense" ])
  end

  test "the job builds the lexical index alone and leaves the vectors to SearchEmbedJob (D-315)" do
    build_search_world
    with_index_on_write do
      assert_no_enqueued_jobs(only: SearchEmbedJob) { SearchIndexJob.perform_now([ "all" ]) }
      assert_equal 0, Search::Vectors.status[:with_vectors], "no embedder is configured in the test environment"
      embedder_calls = 0
      spy = Search::Embedder::Stub.new
      spy.define_singleton_method(:embed_documents) { |texts| (embedder_calls += 1) && super(texts) }
      Search::Embedder.using(spy) do
        assert_enqueued_with(job: SearchEmbedJob) { SearchIndexJob.perform_now([ "all" ]) }
        assert_equal 0, embedder_calls, "the index job never asks the embedding service"
        assert_equal 0, Search::Vectors.status[:with_vectors]
        perform_enqueued_jobs(only: SearchEmbedJob)
        status = Search::Vectors.status
        assert_operator status[:eligible], :>, 0
        assert_equal status[:eligible], status[:with_vectors]
        clear_enqueued_jobs
        assert_no_enqueued_jobs(only: SearchEmbedJob) { SearchIndexJob.perform_now([ "all" ]) }
      end
    end
  end

  test "a burst of writes is one rebuild: a job whose groups were read after it was enqueued skips them" do
    with_index_on_write do
      build_course
      clear_enqueued_jobs
      make_lesson("ripasso.math.uno")
      make_lesson("ripasso.math.due")
      assert_enqueued_jobs 2, only: SearchIndexJob
      reads = Hash.new(0)
      counting = lambda do |group|
        reads[group] += 1
        Search::Builders.const_get(group.camelize).call
      end
      Search::Builders.stub(:docs, counting) { perform_enqueued_jobs(only: SearchIndexJob) }
      assert_equal({ "lessons" => 1, "topics" => 1 }, reads, "the second job found both groups read after its write")
      first_read = Search::Indexer.read_at("lessons")
      make_lesson("ripasso.math.tre")
      Search::Builders.stub(:docs, counting) { perform_enqueued_jobs(only: SearchIndexJob) }
      assert_equal({ "lessons" => 2, "topics" => 2 }, reads, "a write after the last read is rebuilt")
      assert_operator Search::Indexer.read_at("lessons"), :>, first_read
      Search::Builders.stub(:docs, counting) { SearchIndexJob.perform_now(%w[lessons]) }
      assert_equal 3, reads["lessons"], "a job run by hand always rebuilds"
    end
  end

  test "a read time in the future (clock stepped back) is ignored, so the job rebuilds" do
    build_search_world
    Search::Index.set_meta("read_lessons", 1.day.from_now.utc.iso8601(6))
    assert_nil Search::Indexer.read_at("lessons")
    reads = 0
    counting = lambda do |group|
      reads += 1
      Search::Builders.const_get(group.camelize).call
    end
    Search::Builders.stub(:docs, counting) { SearchIndexJob.perform_now(%w[lessons]) }
    assert_equal 1, reads
  end

  test "the rebuild task builds the lexical index first and says how many documents have vectors" do
    build_search_world
    Rails.application.load_tasks unless Rake::Task.task_defined?("banco:search:rebuild")
    out, = Search::Embedder.using(Search::Embedder::Stub.new) do
      capture_io { Rake::Task["banco:search:rebuild"].tap(&:reenable).invoke }
    end
    assert_match(/vectors: \d+ embedded/, out)
    out, = Search::Embedder.using(Search::Embedder::Stub.new) do
      capture_io { Rake::Task["banco:search:status"].tap(&:reenable).invoke }
    end
    assert_match(/vectors: (\d+) of \1 documents have a current vector \(0 missing\); model stub-hash/, out)
    out, = Search::Embedder.using(nil) do
      capture_io { Rake::Task["banco:search:rebuild"].tap(&:reenable).invoke }
    end
    assert_match(/no embedder configured/, out)
  end

  test "the tests do not enqueue on write, production does" do
    build_course
    assert_no_enqueued_jobs { make_lesson("ripasso.math.demo") }
    with_index_on_write do
      assert_enqueued_with(job: SearchIndexJob) { make_lesson("ripasso.math.other") }
    end
  end

  test "each model enqueues the groups it touches" do
    with_index_on_write do
      build_course
      clear_enqueued_jobs
      revision = nil
      assert_enqueued_with(job: SearchIndexJob, args: [ %w[lessons topics] ]) { revision = make_lesson("ripasso.math.demo") }
      assert_enqueued_with(job: SearchIndexJob, args: [ %w[items skills findings answers] ]) { make_practice_item("x-1", "math.linear-equation-integer", instances: 1) }
      assert_enqueued_with(job: SearchIndexJob, args: [ %w[references] ]) do
        ReferenceText.create!(key: "r-1", title: "t", source_url: "https://example.org", sha256: "4" * 64, body: "b")
      end
      assert_enqueued_with(job: SearchIndexJob, args: [ %w[lessons topics items skills] ]) do
        Decision.create!(kind: "approve_topic", subject: @subject, payload_json: JSON.generate(topic_revision_id: 1), request_id: "r-a", teacher_login: "t", remote_addr: "127.0.0.1")
      end
      assert_not_nil revision
    end
  end

  test "an event or a decision that changes nothing searchable enqueues nothing" do
    with_index_on_write do
      build_course
      student = practice_student
      clear_enqueued_jobs
      assert_no_enqueued_jobs do
        AppEvent.create!(kind: "warmup_completed", student: student)
        Decision.create!(kind: "consent", subject: @subject, payload_json: "{}", request_id: "r-b", teacher_login: "t", remote_addr: "127.0.0.1")
      end
      assert_enqueued_jobs 1 do
        AppEvent.create!(kind: "invalid_input", student: student, payload_json: JSON.generate(served_event_id: 1, text: "x"))
      end
    end
  end

  test "a failing queue never fails the write" do
    with_index_on_write do
      build_course
      SearchIndexJob.stub(:set, ->(*) { raise "queue down" }) do
        assert_nothing_raised { make_lesson("ripasso.math.demo") }
      end
    end
  end

  test "index builds run one at a time, whatever their groups, and a job that waits is held, never dropped" do
    nightly = SearchIndexJob.new([ "all" ])
    burst = SearchIndexJob.new(%w[lessons topics])
    assert_equal 1, SearchIndexJob.concurrency_limit
    assert_predicate nightly.concurrency_key, :present?
    assert_equal nightly.concurrency_key, burst.concurrency_key, "one slot for every build"
    assert_equal :block, SearchIndexJob.concurrency_on_conflict, "the waiting job is blocked, not discarded"
    assert_operator SearchIndexJob.concurrency_duration, :>=, 10.minutes, "a build takes the slot for longer than Solid Queue's default 3 minutes"
  end

  test "a job that waited for the slot skips the groups the build before it has read, and still builds the ones it has not" do
    with_index_on_write do
      build_course
      clear_enqueued_jobs
      make_lesson("ripasso.math.uno")
      first = enqueued_jobs.last
      first_job = SearchIndexJob.deserialize(first)
      clear_enqueued_jobs
      SearchIndexJob.perform_now(%w[lessons]) # the build that ran first, from a job that was enqueued after the write
      reads = Hash.new(0)
      counting = lambda do |group|
        reads[group] += 1
        Search::Builders.const_get(group.camelize).call
      end
      Search::Builders.stub(:docs, counting) { first_job.perform_now }
      assert_equal({ "topics" => 1 }, reads, "lessons were read after the job was enqueued; topics were not")
    end
  end

  test "the nightly run of every group is not skipped when no group was read after it was enqueued" do
    build_search_world
    reads = []
    Search::Builders.stub(:docs, ->(group) { (reads << group) && [] }) { SearchIndexJob.perform_now([ "all" ]) }
    assert_equal Search::Builders::GROUPS.sort, reads.sort
  end

  test "a busy search database or a regexp timeout makes the job run again; the last attempt fails" do
    [ ActiveRecord::StatementTimeout.new("SQLite3::BusyException: database is locked"), Regexp::TimeoutError.new("regexp match timeout") ].each do |error|
      clear_enqueued_jobs
      Search::Indexer.stub(:reindex, ->(*) { raise error }) do
        assert_enqueued_with(job: SearchIndexJob) { SearchIndexJob.perform_now(%w[lessons]) }
        last = SearchIndexJob.new(%w[lessons]).tap { |job| job.exception_executions = { ApplicationJob::TRANSIENT.to_s => ApplicationJob::TRANSIENT_ATTEMPTS - 1 } }
        assert_same error, assert_raises(error.class) { last.perform_now }
      end
    end
  end
end
