# Draws a stored exam revision in the server's Chrome (D-437), once for each version of the host: what the paper says aloud, for the clips, and the pictures for
# the reviewer and the teacher. Asked at the submit and by the speech backfill; behind the validations and the lesson renders, which gate something.
class RenderExamRevisionJob < ApplicationJob
  queue_as :chrome
  queue_with_priority 20

  RETRYABLE = RenderLessonRevisionJob::RETRYABLE
  ATTEMPTS = 3

  retry_on(*RETRYABLE, wait: ->(executions) { (executions * 30).seconds }, attempts: ATTEMPTS) do |job, error|
    revision = ExamRevision.find_by(id: job.arguments.first)
    Validation::ExamRenderCheck.new(revision, attempt: ATTEMPTS).record_error(error) if revision
  end

  def perform(revision_id)
    revision = ExamRevision.find_by(id: revision_id) or return
    row = ExamRender.verdict_for(revision)
    row = Validation::ExamRenderCheck.new(revision, attempt: executions).call unless row&.harness_version == Validation::Harness.exam_version
    SpeakExamRevisionJob.later(revision.id) if row.segments
  end
end
