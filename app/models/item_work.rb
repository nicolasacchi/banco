# Who worked on a set of items, read once for the whole set (D-428): the revisions of the items (never their texts), the
# sessions that filed a review or a blind solve on each, the sessions' true models. ItemSessions asks the questions; this only
# holds the rows, so a page that lists two hundred exercises reads as often as a page that shows one.
class ItemWork
  LIGHT = %i[id item_id seq author_session_id file_sessions_json].freeze

  # The files whose writer is an author of the item (the verifier writes verify.mjs).
  def self.author_file?(name) = name == "item.json" || name == "generator.mjs" || name.start_with?("assets/")

  def initialize(items)
    @item_ids = items.map(&:id)
  end

  # The revisions of an item in order, as ItemRevision rows that hold only the LIGHT columns.
  def revisions(item_id) = by_item.fetch(item_id, [])

  # The revisions of an item that an approval pinned, whenever it was recorded (Course::Decisions.approved_item_revision_ids).
  def approved(item)
    pinned = (@pinned ||= {})[item.subject_id] ||= Course::Decisions.approved_item_revision_ids(item)
    revisions(item.id).select { |r| pinned.include?(r.id) }
  end

  # The AgentSession rows of these ids, by id, each with its corrections. The first question reads the writers of every revision of the set.
  def sessions(ids)
    missing = ids.reject { |id| known.key?(id) }
    if missing.any?
      writers = by_item.values.flatten.flat_map { |rev| [ rev.author_session_id, *rev.file_sessions.values.map(&:to_i) ] }.compact
      AgentSession.where(id: (missing + writers).uniq - known.keys).includes(:corrections).each { |s| known[s.id] = s }
    end
    known.values_at(*ids.sort).compact
  end

  # The sessions that filed a row of +klass+ (ItemReview or BlindSolve) on a revision, in the order of the rows.
  def filed(klass, revision_id)
    @filed ||= {}
    rows = @filed[klass] ||= begin
      pairs = klass.where(item_revision_id: ItemRevision.where(item_id: @item_ids).select(:id)).order(:id).pluck(:item_revision_id, :agent_session_id)
      sessions(pairs.map(&:last).uniq)
      pairs.group_by(&:first).transform_values { |list| list.map { |_, session_id| known.fetch(session_id) } }
    end
    rows.fetch(revision_id, [])
  end

  # Whether the text of a file differs between a revision and the one before it.
  def changed?(prev, rev, name)
    return changed_bodies.include?(rev.id) if name == "item.json"

    texts.fetch(prev.id, {})[name] != texts.fetch(rev.id, {})[name]
  end

  private

  def by_item
    @by_item ||= ItemRevision.where(item_id: @item_ids).order(:item_id, :seq).select(*LIGHT).group_by(&:item_id)
  end

  def known = @known ||= {}

  # The revisions of the set that kept the session of a file of the author's from one revision to the next: the only ones a text can tell apart.
  def kept
    @kept ||= by_item.values.flat_map { |list| list.each_cons(2).select { |prev, rev| kept?(prev, rev) } }
  end

  def kept?(prev, rev)
    before = prev.file_sessions
    prev.author_session_id == rev.author_session_id || rev.file_sessions.any? { |name, id| self.class.author_file?(name) && before[name] == id }
  end

  # Of those, the ones whose item.json is not the one of the revision before: compared inside the database, the length first, so no text is loaded.
  def changed_bodies
    @changed_bodies ||= ItemRevision.where(id: kept.map { |_, rev| rev.id })
                                    .joins("JOIN item_revisions AS earlier ON earlier.item_id = item_revisions.item_id AND earlier.seq = " \
                                           "(SELECT MAX(seq) FROM item_revisions AS e WHERE e.item_id = item_revisions.item_id AND e.seq < item_revisions.seq)")
                                    .where("octet_length(earlier.body_json) <> octet_length(item_revisions.body_json) OR earlier.body_json <> item_revisions.body_json")
                                    .pluck(:id).to_set
  end

  # {revision id => its files but item.json}, of the revisions whose files are compared.
  def texts
    @texts ||= ItemRevision.where(id: kept.flat_map { |pair| pair.map(&:id) }.uniq).where.not(files_json: nil).pluck(:id, :files_json)
                           .to_h { |id, json| [ id, json.present? ? JSON.parse(json) : {} ] }
  end
end
