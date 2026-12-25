# One drawing of an exam revision in the server's Chrome (D-437): append-only, made by RenderExamRevisionJob through Validation::ExamRenderCheck. `passed` and
# `failed` are verdicts (failed: findings such as a formula that does not draw, an aid and never a gate), `error` is Chrome that could not be reached.
class ExamRender < ApplicationRecord
  VERDICTS = %w[passed failed].freeze

  belongs_to :exam_revision

  def result = JSON.parse(result_json)
  def errors_list = Array(result["errors"])
  def shots = JSON.parse(shots_json)
  # What the sheet says aloud, [{"lang", "text", "voice"}], or nil when the drawing never got there.
  def segments = segments_json && JSON.parse(segments_json)

  def self.latest_for(revision) = where(exam_revision_id: revision.id).order(:id).last
  def self.verdict_for(revision) = where(exam_revision_id: revision.id, status: VERDICTS).order(:id).last

  # The latest segments: a finding about the layout does not silence the paper.
  def self.segments_of(revision) = where(exam_revision_id: revision.id).where.not(segments_json: nil).order(:id).last&.segments

  # Whether this version of the host has heard the paper: a drawing without segments (a time limit, a server too busy) is no answer and is made again.
  def self.heard?(revision) = where(exam_revision_id: revision.id, harness_version: Validation::Harness.exam_version).where.not(segments_json: nil).exists?

  # { status: pending|passed|failed|error, ... } for `banco exam status`.
  def self.summary(revision)
    row = latest_for(revision) or return { status: "pending" }

    { status: row.status, errors: row.errors_list, shots: row.shots.size, message: row.result["message"], clips: Speech::Plan.coverage(revision) }.compact
  end
end
