# Draws a stored exam revision in the server's Chrome (D-437), until this version of the host has heard it (ExamRender.heard?): what the paper says aloud, for the clips, and the pictures for
# the reviewer and the teacher. Asked at the submit (the same file sent again takes up a drawing or clips that were interrupted) and by the speech backfill; behind the validations and the lesson renders, which gate something.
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
    Validation::ExamRenderCheck.new(revision, attempt: executions).call unless ExamRender.heard?(revision)
    SpeakExamRevisionJob.later(revision.id) if ExamRender.segments_of(revision)
  end
end
