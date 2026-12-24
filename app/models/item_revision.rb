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

  # The short fields of item.json that lists, states and the engines ask of hundreds of revisions, read from an index (D-430): item.json is 20 KB, and
  # with generator.mjs behind it a row crosses ten pages of the file. `body` holds them under the names of item.json, nil where the item has none.
  FACTS = %w[kind component skill accent_policy form form_skill expected_seconds].freeze
  FACTS_SQL = "json_extract(body_json, #{FACTS.map { |name| "'$.#{name}'" }.join(', ')})".freeze
  Facts = Data.define(:id, :item_id, :body)
  # SQLite takes the row by its id unless it is told that the index holds all that is asked.
  scope :by_facts, -> { from("item_revisions INDEXED BY index_item_revisions_on_facts") }
  # All but the files behind item.json: whoever reads the text of an exercise and not its generator.
  scope :without_files, -> { select(column_names - %w[files_json]) }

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
  #   facts(ids)      # => {revision id => Facts}, the same
  def self.verdicts(ids)
    Course::Reads.set(:verdicts, ids) do |missing|
      ItemValidation.where(item_revision_id: missing).order(:seq).select(:id, :item_revision_id, :seq, :status, :codes_json, :rules_version).index_by(&:item_revision_id)
    end
  end

  def self.statuses(ids)
    verdicts = verdicts(ids)
    ids.uniq.to_h { |id| [ id, verdicts[id]&.status || "validating" ] }
  end

  def self.item_ids(ids) = Course::Reads.set(:item_ids, ids) { |missing| by_facts.where(id: missing).pluck(:id, :item_id).to_h }

  def self.facts(ids)
    Course::Reads.set(:facts, ids) do |missing|
      by_facts.where(id: missing).pluck(:id, :item_id, Arel.sql(FACTS_SQL)).to_h { |id, item_id, json| [ id, Facts.new(id, item_id, FACTS.zip(JSON.parse(json, freeze: true)).to_h.freeze) ] }
    end
  end

  def latest_validation = validations.max_by(&:seq)

  # passed, failed, error, or validating while no verdict row exists.
  def status = latest_validation&.status || "validating"

  private

  # The rows of an association with their sessions: the ones the caller has loaded already, else read here.
  def with_sessions(name)
    association(name).loaded? ? public_send(name) : public_send(name).includes(agent_session: :corrections)
  end
end
