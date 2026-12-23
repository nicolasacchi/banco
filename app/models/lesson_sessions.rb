# Who touched a lesson, by role (A5): the authors are the sessions that wrote a revision, the reviewers the
# sessions that filed a review. Same interface as ItemSessions, so Providers and the independence checks
# work on both. A session that authored any revision of the lesson cannot review it.
#
# Two questions, kept apart. WHO may review (a session identity: ids/conflicts) is every author of the lesson. WHICH
# MODELS a review must differ from (model_authors, D-374) is narrower: the authors of the revisions after the last
# approved base that was itself reviewed independently. Providers.refusal (the write-time refusal) and Providers.counting
# (the read-time counting) both ask model_authors, so the two cannot disagree.
class LessonSessions
  ROLES = %w[author reviewer].freeze

  # The book of a lesson, kept for the request while the ledger stands still (as ItemSessions.for).
  def self.for(lesson) = shelf[lesson.id] ||= new(lesson)

  # {lesson id => its book} for many lessons, whose rows are read together (D-428), as ItemSessions.books.
  def self.books(lessons)
    books = shelf
    missing = lessons.uniq(&:id).reject { |lesson| books.key?(lesson.id) }
    if missing.any?
      rows = LessonWork.new(missing)
      missing.each { |lesson| books[lesson.id] = new(lesson, rows) }
    end
    books.slice(*lessons.map(&:id))
  end

  def self.shelf = Course::Reads.fetch(:lesson_sessions) { {} }
  private_class_method :shelf

  # rows: the LessonWork that holds the lesson's rows, shared by the lessons read together.
  def initialize(lesson, rows = LessonWork.new([ lesson ]))
    @lesson = lesson
    @rows = rows
    @authors = {}
    @bases = {}
  end

  def sessions(role) = AgentSession.where(id: ids(role.to_s)).order(:id).to_a

  def ids(role)
    case role
    when "author" then revisions.filter_map(&:author_session_id).uniq
    when "reviewer" then LessonReview.where(lesson_revision_id: revision_ids).distinct.pluck(:agent_session_id)
    else []
    end
  end

  # The roles other than +role+ that the session already holds on the lesson.
  def conflicts(session_id, role) = (ROLES - [ role.to_s ]).select { |r| ids(r).include?(session_id) }

  # The AgentSession rows whose models a review of +revision+ must differ from (D-374).
  #
  # The base of +revision+ is the newest revision of the lesson before it that the teacher approved (an approve_topic
  # decision pins it) and that has a review independent of what its own authors were then. With a base, only the
  # authors of the revisions after it, up to +revision+, count: the base was judged by an independent reviewer, so
  # whoever reads the change cannot share a model with the author of the change. Without a base: every author of the
  # lesson, as before.
  def model_authors(revision)
    @authors[revision.id] ||= begin
      base = base_of(revision)
      base ? authors_between(base.seq, revision.seq) : @rows.sessions(ids("author"))
    end
  end

  # Whether +revision+ has a review that counts (D-316): the rule of Providers.counting, from the rows read together.
  def reviewed?(revision) = @rows.reviewers(revision.id).any? { |session| Providers.independent?(session, model_authors(revision)) }

  # The newest approved revision of the lesson before +revision+, when it has a review on record that was independent
  # of the authors it faced (the delta since its own base, else every author up to it); nil otherwise (no fallback to an
  # older approval: the last approved revision is the one that was read).
  def base_of(revision)
    @bases.fetch(revision.seq) do
      approved = approved_revisions.select { |r| r.seq < revision.seq }.max_by(&:seq)
      @bases[revision.seq] = (approved if approved && independently_reviewed?(approved))
    end
  end

  # The revisions of the lesson in order, without their texts.
  def revisions = @rows.revisions(@lesson.id)

  private

  def independently_reviewed?(revision)
    base = base_of(revision)
    authors = base ? authors_between(base.seq, revision.seq) : authors_between(0, revision.seq)
    @rows.reviewers(revision.id).any? { |session| Providers.independent?(session, authors) }
  end

  def authors_between(after_seq, upto_seq)
    @rows.sessions(revisions.select { |r| r.seq > after_seq && r.seq <= upto_seq }.filter_map(&:author_session_id).uniq)
  end

  # The revisions of the lesson that an approve_topic decision pinned, whenever it was recorded.
  def approved_revisions
    @approved_revisions ||= begin
      pinned = Course::Decisions.approved_lesson_revision_ids(@lesson)
      revisions.select { |r| pinned.include?(r.id) }
    end
  end

  def revision_ids = revisions.map(&:id)
end
