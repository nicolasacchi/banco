# One thing the student did in a lesson/2 (A11): a card seen, a check answered. Append-only (firm rule 4), apart from
# practice_events. Nothing here counts for a skill state: no practice, diagnosis or skill-state read model reads
# this table (a test pins it).
class LessonEvent < ApplicationRecord
  # Release 1 writes the first two; the others have their writer in 1.1 or 2 and are in the CHECK from the start. check_contested (D-396) is «Per me va bene così»
  # on a check: written by Lessons::CheckContest, with his answer in words (D-400: no comment).
  KINDS = %w[card_seen check_answered more_opened steps_shown lesson_printed page_opened page_event page_failed check_contested].freeze
  # card_seen (release 1) and the free page events (release 2, D-290): the page's own doings, never an outcome.
  PAGE_KINDS = %w[page_opened page_event page_failed].freeze
  PAGE_EVENT_KINDS = %w[interacted answered hint solution done].freeze
  # Where a free page was open when it is not its lesson (D-429): «Giochi». In the payload of its events as `from`; without it, the lesson.
  PAGE_FROM = %w[games].freeze
  PAGE_LIMITS = %w[load ready navigated rejected].freeze
  WRITTEN_BY_BATCH = (%w[card_seen] + PAGE_KINDS).freeze
  ID_FORMAT = /\A[A-Za-z0-9_-]{8,64}\z/
  # One card_seen per card per window (A11).
  SEEN_WINDOW = 10.minutes

  belongs_to :student
  belongs_to :topic_revision
  belongs_to :lesson_revision

  def payload = JSON.parse(payload_json)
end
