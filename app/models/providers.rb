# config/banco/providers.yml: which model family a session belongs to and which
# families a role may use (A-08, operator Q8). The model is declared by the session.
module Providers
  CONFIG = Rails.root.join("config/banco/providers.yml")

  module_function

  def config = (@config ||= YAML.safe_load_file(CONFIG))

  # For tests that point the rules elsewhere.
  def reset! = (@config = nil)

  # "anthropic", "openai", ... or "unknown".
  def family(model)
    name = model.to_s.strip.downcase
    return "unknown" if name.empty?

    config.fetch("families").each do |family, patterns|
      return family if Array(patterns).any? { |p| File.fnmatch?(p.downcase, name) }
    end
    "unknown"
  end

  # The model compared across sessions: case and a leading "provider/" ignored.
  def model_key(model) = model.to_s.strip.downcase.split("/").last.to_s

  def rule(role) = config.fetch("roles").fetch(role.to_s, {}) || {}

  def families = config.fetch("families").keys

  # The normalized model that gives the first (and, since D-316, the only) opinion.
  def first_opinion_model = model_key(rule("arbiter")["first_opinion_model"])

  # :first for the arbiter's model, nil for any other model. The second opinion was dropped (D-316): an old
  # assessment of the second model has no slot and only shows as history.
  def opinion_slot(model) = model_key(model) == first_opinion_model ? :first : nil

  # Independence read at the time of reading (D-316), with the TRUE model of every session (AgentSession#model):
  # a session is independent of +authors+ (AgentSession rows) when none of them runs on its model. The write-time
  # refusal below is the same rule, applied once; this one is applied again each time a gate counts a review or a solve.
  def independent?(session, authors)
    mine = model_key(session.model)
    return true if mine.empty? # a session that declared no model (old rows, fixtures) is not held against anyone

    authors.none? { |a| model_key(a.model) == mine }
  end

  # The operator's exception (D-446, D-447): a session opened in one of `same_model_windows` may read, in its role, what its own model wrote.
  # Judged on the moment the session was opened, so what it filed goes on counting after the window has closed.
  def same_model_allowed?(session)
    Array(config["same_model_windows"]).any? do |w|
      model_key(w["model"]) == model_key(session.model) && w["roles"].include?(session.role) &&
        session.created_at && session.created_at >= Time.iso8601(w["from"]) && session.created_at < Time.iso8601(w["until"])
    end
  end

  # Whether what +session+ filed on a lesson or an exercise of +authors+ counts for the gates.
  def counts?(session, authors) = independent?(session, authors) || same_model_allowed?(session)

  # The review or solve rows (ItemReview, BlindSolve, LessonReview, PageReview, ExamReview) that count, among +rows+ on +thing+
  # (an Item, a Lesson, a Page or an Exam): the ones whose session is independent of every author of the thing. On a Lesson (D-374)
  # and on an Item (D-391) the authors are ItemSessions#model_authors of the revision the row reviewed: those after the last
  # approved, independently reviewed base, else every author. +revision+: the item or lesson revision of every row, when the caller has it
  # (else each row's own is read). On those two a row of the operator's exception counts too (D-446).
  def counting(rows, thing, revision: nil)
    rows = rows.to_a
    return rows if rows.empty?

    if thing.is_a?(Lesson) || thing.is_a?(Item)
      sessions = ItemSessions.for(thing)
      by_revision = {}
      counted = rows.select do |row|
        reviewed = revision || (thing.is_a?(Lesson) ? row.lesson_revision : row.item_revision)
        counts?(row.agent_session, by_revision[reviewed.id] ||= sessions.model_authors(reviewed))
      end
      return counted
    end

    authors = ItemSessions.for(thing).sessions("author")
    rows.select { |row| independent?(row.agent_session, authors) }
  end

  # The reviews a gate reads for what they found: the latest that counts and the latest of all. A later review that does not count (a session whose model was
  # corrected) neither hides what an independent one found nor loses what it says itself. +counting+: the reviews that count, of +reviews+.
  def weighed(reviews, counting) = [ counting.max_by(&:id), reviews.max_by(&:id) ].compact.uniq

  # True when the arbiter session runs on another model than the session that raised the finding (D-316: derived at read time).
  def different_from_raiser?(arbiter_session, raiser_session)
    raiser_session.nil? || model_key(raiser_session.model) != model_key(arbiter_session.model)
  end

  # nil when the session may act in its role on +item+ (nil: not item-specific),
  # otherwise the reason, in English, for E-PROVIDER-NOT-ALLOWED. +revision+: the lesson or item revision a reviewer or a
  # solver is about to read; with it the authors compared are the same as in +counting+ (D-374, D-391).
  def refusal(session, item: nil, finding: nil, revision: nil)
    rule = rule(session.role)
    family = session.family
    if rule["allow_families"] && !Array(rule["allow_families"]).include?(family)
      return "a #{session.role} session must run on #{Array(rule['allow_families']).join(' or ')}; this one declares #{session.model.inspect} (family #{family})"
    end
    return "the model #{session.model.inspect} is in no known family: add it to config/banco/providers.yml or use another model" if rule["known_family"] && family == "unknown"

    if rule["different_model_from"] && item
      authors = if revision && (item.is_a?(Lesson) || item.is_a?(Item)) && rule["different_model_from"] == "author"
        ItemSessions.for(item).model_authors(revision)
      else
        ItemSessions.for(item).sessions(rule["different_model_from"])
      end
      mine = model_key(session.model)
      same = authors.find { |a| model_key(a.model) == mine } unless (item.is_a?(Lesson) || item.is_a?(Item)) && same_model_allowed?(session)
      return "a #{session.role} must run on a different model than every author of the item: both are #{session.model.inspect}" if same
    end
    if rule["allow_models"] && !Array(rule["allow_models"]).any? { |p| File.fnmatch?(p.downcase, model_key(session.model)) }
      return "a #{session.role} session must run on one of #{Array(rule['allow_models']).join(', ')}; this one declares #{session.model.inspect}"
    end
    if rule["different_model_from_raiser"] && finding
      raiser = AgentSession.find_by(id: finding.raised_by_session_id)
      return "an arbiter must run on a different model than the session that raised the finding: both are #{session.model.inspect}" if raiser && model_key(raiser.model) == model_key(session.model)
    end
    nil
  end
end
