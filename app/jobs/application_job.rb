class ApplicationJob < ActiveJob::Base
  # A database that is busy for a moment (the search database has one writer, the primary one too: Rails raises StatementTimeout when
  # SQLite's busy timeout runs out) and a regular expression that ran out of time (Regexp.timeout counts wall-clock time, so a thread that
  # loses the GVL on a busy server passes it on a short text) are not about the job: every job here is safe to run again (each one starts
  # by looking at what is already done: covered groups, the verdict or the clips that exist, the lease), so they are tried again with a
  # growing wait, TRANSIENT_ATTEMPTS times in all. The last failure is raised as it is: it stays in Solid Queue's failed jobs.
  # The classes with a retry_on of their own for other errors (Chrome unavailable, a grader down) keep it: handlers are told apart by error.
  TRANSIENT = [ ActiveRecord::StatementTimeout, Regexp::TimeoutError ].freeze
  TRANSIENT_ATTEMPTS = 5
  retry_on(*TRANSIENT, wait: :polynomially_longer, attempts: TRANSIENT_ATTEMPTS)

  # Most jobs are safe to ignore if the underlying records are no longer available
  # discard_on ActiveJob::DeserializationError

  private

  # True when +error+, raised by this run, is one retry_on will run the job again for (a job that writes a row for a failure,
  # RenderItemRevisionJob, writes none for it: the retry answers). Active Job counts the runs that ended in these errors under the
  # list's own name, and counts this one after perform has raised it.
  def retried?(error)
    TRANSIENT.any? { |klass| error.is_a?(klass) } && (exception_executions&.dig(TRANSIENT.to_s) || 0) + 1 < TRANSIENT_ATTEMPTS
  end
end
