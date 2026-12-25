module Validation
  # Draws a stored exam revision in the server's Chrome and appends what it found as an exam_renders row (D-437): the segments it says aloud, the findings,
  # the pictures. Outside any transaction while Chrome works; one insert after. Infrastructure trouble is raised, and the job records it as an `error` row.
  class ExamRenderCheck
    def initialize(revision, attempt: 1)
      @revision = revision
      @attempt = attempt
    end

    def call
      result = ChromeRunner.session(wait: [ Rules.get(:exam, :render, :budget_seconds) * 10, ItemRenderCheck::LOCK_WAIT_SECONDS ].max) do |session|
        ExamRenderRunner.new(session, token: Harness.issue("erev", @revision.id)).call
      end
      append(status: result.passed? ? "passed" : "failed", chrome_version: result.chrome_version, shots: result.shots, segments: result.segments,
             result: { "errors" => result.errors, "elapsed_seconds" => result.elapsed })
    end

    def record_error(error)
      append(status: "error", chrome_version: nil, shots: [], segments: nil, result: { "errors" => [], "message" => "#{error.class}: #{error.message}".first(300) })
    end

    private

    def append(status:, chrome_version:, shots:, segments:, result:)
      ExamRender.create!(exam_revision: @revision, status: status, rules_version: Rules.version.to_s, harness_version: Harness.exam_version, chrome_version: chrome_version,
                         attempt: @attempt, result_json: JSON.generate(result), shots_json: JSON.generate(shots), segments_json: segments && JSON.generate(segments))
    end
  end
end
