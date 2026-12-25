# Makes the spoken clips of «Ascolta» with the server's voices (D-359, D-437) from what a drawing in Chrome heard the page say: of a lesson revision
# (SpeakLessonRevisionJob, after its render check) or of an exam paper (SpeakExamRevisionJob). Never in a request, never for anything but the stored
# (teacher-approved) text: firm rule 1 is about no model in the student's path, and the student's browser only plays a file that exists. Without BANCO_TTS_URL
# it does nothing and says so in the log.
#
# One clip failing does not stop the others (Speech::Maker.all). A service that is down makes the job try again later (clips already made are
# skipped); a clip the service refuses is logged and left. Queue `speech`, behind the ordinary jobs (config/queue.yml).
#
# A subclass says WHAT it speaks and finds it: `source(id)`, nil for a revision that says nothing.
class SpeakRevisionJob < ApplicationJob
  queue_as :speech

  ATTEMPTS = 6

  # The voice service makes one clip at a time, and a paper with its explanations has 400 to 750: one of these jobs runs at a time, whichever kind it is, so that
  # they never hold all the threads of the ordinary jobs.
  limits_concurrency key: "clips", group: "SpeakRevisionJob", to: 1, duration: 2.hours

  retry_on Speech::Client::Unavailable, wait: ->(executions) { (executions * 5).minutes }, attempts: ATTEMPTS

  # Enqueues the job when there is a service to ask; says so in the log when there is not. Never raises.
  def self.later(revision_id)
    if Speech::Client.configured?
      perform_later(revision_id)
    else
      Rails.logger.info("speech: BANCO_TTS_URL is not set: no clips are made for #{self::WHAT} #{revision_id}")
    end
  rescue StandardError => e
    Rails.logger.warn("speech: could not enqueue the clips of #{self::WHAT} #{revision_id}: #{e.class}")
  end

  def perform(revision_id)
    label = "#{self.class::WHAT} #{revision_id}"
    client = Speech::Client.current
    return Rails.logger.info("speech: BANCO_TTS_URL is not set: no clips are made for #{label}") unless client

    revision = source(revision_id) or return
    entries = Speech::Plan.entries(revision)
    return Rails.logger.info("speech: #{label} has no segments to speak (no drawing with segments, or only Latin)") if entries.empty?

    Speech::Maker.all(entries, client, label: label)
  end
end
