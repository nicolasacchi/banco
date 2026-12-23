require "test_helper"

# A passing busy database or a regexp that ran out of time is tried again with a growing wait, a bounded number of times; the last
# attempt fails visibly (Solid Queue keeps it as a failed job).
class ApplicationJobTest < ActiveJob::TestCase
  BUSY = ActiveRecord::StatementTimeout.new("SQLite3::BusyException: database is locked")
  SLOW = Regexp::TimeoutError.new("regexp match timeout")

  class Fussy < ApplicationJob
    cattr_accessor :error
    def perform = raise(error)
  end

  # a job whose earlier runs ended in +failures+ busy-database or regexp-timeout errors
  def job_after(failures, job = Fussy.new) = job.tap { |j| j.exception_executions = { ApplicationJob::TRANSIENT.to_s => failures } }

  [ BUSY, SLOW ].each do |error|
    test "#{error.class} is run again, later" do
      Fussy.error = error
      job = job_after(0)
      assert_enqueued_with(job: Fussy) { assert_nothing_raised { job.perform_now } }
      assert_operator enqueued_jobs.last[:at], :>, Time.current.to_f, "the retry waits"
    end

    test "#{error.class} fails for good on the last attempt, with its own error" do
      Fussy.error = error
      job = job_after(ApplicationJob::TRANSIENT_ATTEMPTS - 1)
      raised = assert_raises(error.class) { job.perform_now }
      assert_same error, raised
      assert_no_enqueued_jobs
    end

    test "#{error.class}: the wait grows from one attempt to the next" do
      Fussy.error = error
      waits = [ 0, 1, 2 ].map do |before|
        clear_enqueued_jobs
        job_after(before).perform_now
        enqueued_jobs.last[:at] - Time.current.to_f
      end
      assert_operator waits[1], :>, waits[0]
      assert_operator waits[2], :>, waits[1]
    end
  end

  test "another error is not retried" do
    Fussy.error = ArgumentError.new("no")
    assert_raises(ArgumentError) { job_after(0).perform_now }
    assert_no_enqueued_jobs
  end

  test "a busy database retried by RenderItemRevisionJob is not an error row; the last attempt is" do
    revision = Struct.new(:id).new(0)
    recorded = []
    check = Object.new
    check.define_singleton_method(:call) { raise BUSY }
    check.define_singleton_method(:record_error) { |e| recorded << e }
    ItemRevision.stub(:find_by, revision) do
      Validation::ItemRenderCheck.stub(:new, ->(*, **) { check }) do
        job = job_after(0, RenderItemRevisionJob.new(0, 0))
        assert_enqueued_with(job: RenderItemRevisionJob) { job.perform_now }
        assert_empty recorded, "the retry answers"
        last = job_after(ApplicationJob::TRANSIENT_ATTEMPTS - 1, RenderItemRevisionJob.new(0, 0))
        assert_raises(ActiveRecord::StatementTimeout) { last.perform_now }
        assert_equal [ BUSY ], recorded
      end
    end
  end
end
