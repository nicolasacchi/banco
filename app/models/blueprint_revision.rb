class BlueprintRevision < ApplicationRecord
  include Searchable

  belongs_to :subject
  belongs_to :skill_graph_revision
  belongs_to :author_session, class_name: "AgentSession", optional: true

  # The newest revision of each subject. SQLite gives `id` of the row that has the MAX, and the index of the numbers answers it: no other row is opened.
  scope :newest, -> { where("blueprint_revisions.id IN (SELECT id FROM (SELECT id, MAX(seq) FROM blueprint_revisions GROUP BY subject_id))") }

  # True when it pins at least one item and every pinned item's latest validation passed.
  def pinned_validated?
    ids = pinned_item_revision_ids
    ids.any? && ItemRevision.statuses(ids).values.all?("passed")
  end

  # Ids of every item revision the blueprint pins: the entries and the descent pool.
  def pinned_item_revision_ids
    body = JSON.parse(body_json)
    (Array(body["entries"]).flat_map { |e| Array(e["items"]) } + Array(body["descent"]).flat_map { |d| Array(d["items"]) }).map(&:to_i).uniq
  end
end
