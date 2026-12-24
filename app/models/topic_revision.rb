# Pins one lesson revision and, per skill, the practice item revisions (ids only). The
# teacher approves topic revisions. The topic is its lesson.
class TopicRevision < ApplicationRecord
  include Searchable

  belongs_to :lesson
  belongs_to :course_revision
  belongs_to :lesson_revision
  belongs_to :author_session, class_name: "AgentSession", optional: true

  # The newest revision of each lesson.
  scope :newest, -> { where("topic_revisions.seq = (SELECT MAX(newer.seq) FROM topic_revisions newer WHERE newer.lesson_id = topic_revisions.lesson_id)") }

  # A list of topics asks which skills a revision practises, never its pins: `light` reads the row from an index (D-430), without body_json. The schema
  # allows four skills in a topic (config/banco/schemas/topic.json); the index holds a fifth place only to see that there are more, and then the text
  # is read. `body` of a light row reads the text when it is asked; a page that asks it of many rows calls `read_bodies` first.
  FACTS_SQL = "json_extract(body_json, '$.practice[0].skill', '$.practice[1].skill', '$.practice[2].skill', '$.practice[3].skill', '$.practice[4].skill')".freeze
  LIGHT = [ :id, :lesson_id, :seq, :course_revision_id, :lesson_revision_id, "#{FACTS_SQL} AS skills_json".freeze ].freeze
  scope :light, -> { from("topic_revisions INDEXED BY index_topic_revisions_on_facts").select(*LIGHT) }

  # The lesson of the topic revision each row of +table+ names, for a query that groups by lesson or subject: from the same index.
  def self.joined_to(table)
    "INNER JOIN topic_revisions INDEXED BY index_topic_revisions_on_facts ON topic_revisions.id = #{table}.topic_revision_id INNER JOIN lessons ON lessons.id = topic_revisions.lesson_id"
  end

  def self.read_bodies(revisions)
    missing = revisions.reject(&:body?)
    texts = where(id: missing.map(&:id)).pluck(:id, :body_json).to_h if missing.any?
    missing.each { |revision| revision.hold(texts.fetch(revision.id)) }
  end

  def body? = !@body.nil? || has_attribute?(:body_json)
  def hold(json) = @body = JSON.parse(json, freeze: true)

  # Parsed once and frozen: the row never changes and every reader of the request shares it.
  def body = @body || hold(has_attribute?(:body_json) ? body_json : self.class.where(id: id).pick(:body_json))

  # The skills it practises, in its own order.
  def skills
    short = JSON.parse(skills_json) if has_attribute?(:skills_json)
    short && short.last.nil? ? short.compact : body["practice"].map { |p| p["skill"] }
  end

  # The writing tasks of the topic (D-407): [{"item" => key, "revision" => item revision id}], none for most topics. Never part of the practice.
  def writing_pins = Array(body["writing"])

  # Every item revision the topic pins: the exercises' and the writing tasks'. What the approval gate, the stale-pin check and the reviews read.
  def pinned_item_revision_ids = body["practice"].flat_map { |p| p["items"].map { |i| i["revision"] } } + writing_pins.map { |i| i["revision"] }
end
