module Teacher
  # A cheap fingerprint of everything the dashboard shows, from the watermarks of the ledger: the row count and
  # the largest id of each table that can change a number on the page. The ledger is append-only (firm rule 4),
  # so a change anywhere is a new row with a larger id: the largest id alone is enough, and SQLite keeps it for every table in the
  # one page of sqlite_sequence (D-430). The heartbeat of the teacher's own minutes is left out: it would change
  # the digest every minute. One query.
  module DashboardDigest
    TABLES = %w[decisions item_revisions item_validations item_reviews blind_solves review_findings finding_responses
                finding_assessments grade_proposals blueprint_revisions skill_graph_revisions course_revisions topic_revisions
                lesson_revisions lesson_reviews lesson_finding_responses diagnosis_runs diagnosis_events attempts attempt_gradings practice_serves
                practice_attempts practice_gradings practice_events practice_contests student_questions students writing_submissions].freeze
    APP_EVENTS_WHERE = "kind <> '#{Minutes::KIND}'".freeze

    TTL = Rails.env.test? ? 0 : 5 # seconds: several open tabs share one computation
    LOCK = Mutex.new
    @memo = nil

    module_function

    def current
      # the day too: the strip's «Contestazioni» counts the last days (Teacher::Dashboard::CONTEST_DAYS), so it changes at midnight with no new row
      Digest::SHA256.hexdigest((watermarks.map { |name, max| "#{name}:#{max}" } << "day:#{Date.current}").join(";"))[0, 16]
    end

    # For the polling endpoint: the same value, at most TTL seconds old.
    def cached
      LOCK.synchronize do
        now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        @memo = [ now, current ] if @memo.nil? || now - @memo[0] >= TTL
        @memo[1]
      end
    end

    def reset_cache!
      LOCK.synchronize { @memo = nil }
    end

    # [[table, max id]]
    def watermarks
      parts = TABLES.map { |t| "SELECT '#{t}' AS name, (SELECT seq FROM main.sqlite_sequence WHERE name = '#{t}') AS m" }
      parts << "SELECT 'app_events', MAX(id) FROM app_events WHERE #{APP_EVENTS_WHERE}"
      parts << Lessons::Contests.sql_watermark # «Per me va bene così» on a lesson check (D-400); the other lesson events are the student's reading
      ApplicationRecord.connection.select_rows(parts.join(" UNION ALL "))
    end
  end
end
