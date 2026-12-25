# Who touched an item, by role (A-04). Reads the file_sessions of every revision,
# the reviews, the blind solves and the assessments of findings. The rule is that the sessions of the five roles
# are disjoint on one item (E-SESSION-NOT-INDEPENDENT); it guards against mistakes.
#
# Two questions, kept apart, as on a lesson (LessonSessions, D-374). WHO may review or solve (a session identity: ids/conflicts) is
# every author of the item. WHICH MODELS a review or a solve must differ from (model_authors, D-391) is narrower: the authors
# of the revisions after the last approved base that was itself reviewed and solved independently. Providers.refusal (the
# write-time refusal) and Providers.counting (the read-time counting) both ask model_authors, so the two cannot disagree.
class ItemSessions
  AUTHORED = %w[item.json generator.mjs].freeze

  # The session book of an item or of a lesson (Phase 1b). An item's and a lesson's are kept for the request while the ledger
  # stands still (Course::Reads): a page asks the same authors for every review, blind solve and gate it shows.
  def self.for(thing)
    return LessonSessions.for(thing) if thing.is_a?(Lesson)
    return PageSessions.new(thing) if thing.is_a?(Page)
    return ExamSessions.new(thing) if thing.is_a?(Exam)

    shelf[thing.id] ||= new(thing)
  end

  # {item id => its book} for many items, whose rows are read together (D-428); `for` hands out the same books after it. A page that asks the
  # independence of every pinned exercise calls it first; without it the answers are the same, one item at a time.
  def self.books(item_ids)
    books = shelf
    missing = item_ids.uniq.reject { |id| books.key?(id) }
    if missing.any?
      items = Item.where(id: missing).to_a
      rows = ItemWork.new(items)
      items.each { |item| books[item.id] = new(item, rows) }
    end
    books.slice(*item_ids)
  end

  def self.shelf = Course::Reads.fetch(:item_sessions) { {} }
  private_class_method :shelf

  # rows: the ItemWork that holds the item's rows, shared by the items read together.
  def initialize(item, rows = ItemWork.new([ item ]))
    @item = item
    @rows = rows
    @authors = {}
    @bases = {}
  end

  # AgentSession rows that hold +role+ on the item: author, verifier, reviewer, solver, arbiter.
  def sessions(role)
    AgentSession.where(id: ids(role.to_s)).order(:id).to_a
  end

  def ids(role)
    case role
    when "author" then from_files { |name| author_file?(name) }
    when "verifier" then from_files { |name| name == "verify.mjs" }
    when "reviewer" then ItemReview.where(item_revision_id: revision_ids).distinct.pluck(:agent_session_id)
    when "solver" then BlindSolve.where(item_revision_id: revision_ids).distinct.pluck(:agent_session_id)
    when "arbiter" then FindingAssessment.joins(:review_finding).where(review_findings: { item_revision_id: revision_ids }).distinct.pluck(:agent_session_id)
    else []
    end
  end

  # The ids of the revisions of the item on which +session_id+ filed a review or a blind solve (D-416: a refusal names them, so a session told that it
  # «already worked» on an item can see where).
  def worked_revisions(session_id, role)
    klass = { "reviewer" => ItemReview, "solver" => BlindSolve }[role.to_s] or return []

    klass.where(item_revision_id: revision_ids, agent_session_id: session_id).distinct.order(:item_revision_id).pluck(:item_revision_id)
  end

  # The roles other than +role+ that the session already holds on the item.
  def conflicts(session_id, role)
    (%w[author verifier reviewer solver arbiter] - [ role.to_s ]).select { |r| ids(r).include?(session_id) }
  end

  # The AgentSession rows whose models a reviewer or a blind solver of +revision+ must differ from (D-391).
  #
  # The base of +revision+ is the newest revision of the item before it that the teacher approved (an approve_topic decision
  # pins it, or an approve_blueprint one) and that has, on record, a review and a blind solve both independent of what its own
  # authors were then. With a base, only the authors of the revisions after it, up to +revision+, count: the base was judged by
  # an independent reviewer and an independent solver, so whoever reads the change cannot share a model with the author of
  # the change. Without a base: every author of the item, as before.
  def model_authors(revision)
    @authors[revision.id] ||= begin
      base = base_of(revision)
      base ? authors_between(base.seq, revision.seq) : author_sessions
    end
  end

  # The revisions of the item in order, without their texts; the one of an id.
  def revisions = @rows.revisions(@item.id)
  def revision(id) = revisions.find { |r| r.id == id }

  # The newest revision whose latest validation passed, or nil. statuses: those of the item's revisions, when the caller has read them for a whole set.
  def newest_passed(statuses = ItemRevision.statuses(revision_ids))
    revisions.reverse_each.find { |r| statuses[r.id] == "passed" }
  end

  # Whether +revision+ has, on record, a review and a blind solve that count (D-316, Review::Gate.worked?).
  def worked?(revision) = [ ItemReview, BlindSolve ].all? { |klass| counting?(klass, revision) }

  # Whether a row of +klass+ (ItemReview, BlindSolve) on +revision+ counts: the rule of Providers.counting, from the rows read together.
  def counting?(klass, revision) = @rows.filed(klass, revision.id).any? { |session| Providers.independent?(session, model_authors(revision)) }

  # Whether anybody filed a row of +klass+ on +revision+, counting or not.
  def filed?(klass, revision) = @rows.filed(klass, revision.id).any?

  # The newest approved revision of the item before +revision+, when it has a review and a blind solve on record that were
  # independent of the authors they faced (the delta since its own base, else every author up to it); nil otherwise (no
  # fallback to an older approval: the last approved revision is the one that was read). Review::Gate asks both a review and
  # a blind solve of every item revision, so a base needs both.
  def base_of(revision)
    @bases.fetch(revision.seq) do
      approved = approved_revisions.select { |r| r.seq < revision.seq }.max_by(&:seq)
      @bases[revision.seq] = (approved if approved && independently_worked?(approved))
    end
  end

  private

  def author_file?(name) = ItemWork.author_file?(name)

  def independently_worked?(revision)
    base = base_of(revision)
    authors = authors_between(base ? base.seq : 0, revision.seq)
    [ ItemReview, BlindSolve ].all? { |klass| @rows.filed(klass, revision.id).any? { |session| Providers.independent?(session, authors) } }
  end

  # Every author of the item.
  def author_sessions = @author_sessions ||= @rows.sessions(ids("author"))

  # The AgentSession rows that wrote something in the revisions with seq in (after_seq, upto_seq]: the author sessions of the
  # files each revision changed against the one before it (file_sessions also carries over the writers of unchanged files).
  #
  # Another session's name on a file says that the file changed; a file that kept its session is compared as a text, and only
  # when that session is not an author of the range already.
  def authors_between(after_seq, upto_seq)
    wrote = Set.new
    kept = []
    [ nil, *revisions ].each_cons(2) do |prev, rev|
      next unless rev.seq > after_seq && rev.seq <= upto_seq

      before = prev&.file_sessions
      rev.file_sessions.each do |name, id|
        next unless author_file?(name)

        prev.nil? || before[name] != id ? wrote << id.to_i : kept << [ id.to_i, prev, rev, name ]
      end
      next unless rev.author_session_id

      prev.nil? || prev.author_session_id != rev.author_session_id ? wrote << rev.author_session_id : kept << [ rev.author_session_id, prev, rev, "item.json" ]
    end
    kept.each { |id, prev, rev, name| wrote << id if !wrote.include?(id) && @rows.changed?(prev, rev, name) }
    @rows.sessions(wrote.to_a)
  end

  # The revisions of the item that an approve_topic or an approve_blueprint decision pinned, whenever it was recorded.
  def approved_revisions
    @approved_revisions ||= @rows.approved(@item)
  end

  def revision_ids = revisions.map(&:id)

  def from_files
    revisions.flat_map do |rev|
      map = rev.file_sessions
      ids = map.select { |name, _| yield(name) }.values
      ids << rev.author_session_id if rev.author_session_id && yield("item.json")
      ids
    end.compact.map(&:to_i).uniq
  end
end
