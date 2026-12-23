class ItemRevision < ApplicationRecord
  include Searchable

  belongs_to :item
  belongs_to :author_session, class_name: "AgentSession", optional: true
  has_many :validations, class_name: "ItemValidation"
  has_many :instances, class_name: "ItemInstance"
  has_many :findings, class_name: "ReviewFinding"
  has_many :reviews, class_name: "ItemReview"
  has_many :blind_solves, class_name: "BlindSolve"

  # The reviews and the blind solves that count (D-316): the session ran on another TRUE model than every author the revision
  # is judged against (D-391): the authors of the revisions after the last approved, independently worked base, else every author of the item.
  def counting_reviews = Providers.counting(with_sessions(:reviews), item, revision: self)
  def counting_blind_solves = Providers.counting(with_sessions(:blind_solves), item, revision: self)

  # item.json, parsed once and frozen: the row never changes and every reader of the request shares it.
  def body = @body ||= JSON.parse(body_json, freeze: true)

  # item.json is body_json; the other files (generator.mjs, verify.mjs, assets/*)
  # are files_json {name => text}.
  def other_files = files_json.present? ? JSON.parse(files_json) : {}

  # Every file of the revision: {"item.json" => text, "generator.mjs" => text, ...}.
  def files = { "item.json" => body_json }.merge(other_files)

  # {file name => agent session id}: who wrote each file as it stands (A-04).
  def file_sessions = file_sessions_json.present? ? JSON.parse(file_sessions_json) : {}

  # Revisions still waiting for a verdict: neither passed nor failed, and any error still
  # has retries left. The Chrome lane takes them in order (D-160, D-162).
  scope :unsettled, -> {
    where(<<~SQL.squish, ValidateItemRevisionJob::ATTEMPTS)
      NOT EXISTS (SELECT 1 FROM item_validations v WHERE v.item_revision_id = item_revisions.id
                  AND (v.status IN ('passed', 'failed') OR v.attempt >= ?))
    SQL
  }

  # The newest revision of each item.
  scope :newest, -> { where("item_revisions.seq = (SELECT MAX(newer.seq) FROM item_revisions newer WHERE newer.item_id = item_revisions.item_id)") }

  # What lists ask of many revisions, each table read once for all of them and kept for the request (Course::Reads, D-428); no text of a revision
  # and no finding of a verdict is loaded.
  #
  #   verdicts(ids)   # => {revision id => its latest ItemValidation (status, codes, rules version)}, without the ids that have none
  #   statuses(ids)   # => {revision id => passed | failed | error | validating}
  #   item_ids(ids)   # => {revision id => item id}, without the ids that do not exist
  def self.verdicts(ids)
    held(:verdicts, ids) do |missing|
      ItemValidation.where(item_revision_id: missing).order(:seq).select(:id, :item_revision_id, :seq, :status, :codes_json, :rules_version).index_by(&:item_revision_id)
    end
  end

  def self.statuses(ids)
    verdicts = verdicts(ids)
    ids.uniq.to_h { |id| [ id, verdicts[id]&.status || "validating" ] }
  end

  def self.item_ids(ids) = held(:item_ids, ids) { |missing| where(id: missing).pluck(:id, :item_id).to_h }

  # The values of the ids, those not read yet asked of the block; nil values are left out.
  def self.held(name, ids)
    known = Course::Reads.fetch(:item_revisions, name) { {} }
    missing = ids.uniq.reject { |id| known.key?(id) }
    known.merge!(missing.index_with(nil), yield(missing)) if missing.any?
    known.slice(*ids).compact
  end
  private_class_method :held

  def latest_validation = validations.max_by(&:seq)

  # passed, failed, error, or validating while no verdict row exists.
  def status = latest_validation&.status || "validating"

  private

  # The rows of an association with their sessions: the ones the caller has loaded already, else read here.
  def with_sessions(name)
    association(name).loaded? ? public_send(name) : public_send(name).includes(agent_session: :corrections)
  end
end
