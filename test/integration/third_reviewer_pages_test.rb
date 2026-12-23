require "test_helper"
require_relative "../support/decision_world"
require_relative "../support/multi_user"
require_relative "../support/arbiter_rows"

# D-222: the third reviewer on the teacher's pages: the card with its two opinions, "Segui il
# parere" for one finding and for all the clear ones, and the minor findings as a derived state.
class ThirdReviewerPagesTest < ActionDispatch::IntegrationTest
  include DecisionWorld
  include MultiUser
  include ArbiterRows

  SKILL_PAGE = "/teacher/subjects/math/test/skills/math.normalized-text".freeze

  setup do
    build_decision_world
    @revision = @world[:revisions]["normalized_text"]
  end

  def page(path, headers: TEACHER) = on(:web, path, headers: headers, remote_addr: EDGE)

  def finding!(severity: "major", field: "stem", problem: "Ambiguo.")
    ReviewFinding.create!(item_revision: @revision, source: "review", severity: severity, field: field, quote: "x", problem_it: problem, fix_it: "Chiarisci.")
  end

  def decisions = Decision.where(kind: "dispose_finding")

  test "the card says what the finding is about and whether S sees it, with neutral buttons" do
    sources = finding!(field: "sources/1")
    odd = finding!(field: "weird_new_thing")
    page SKILL_PAGE
    assert_select "#finding-#{sources.id} .field-line", /Riguarda:\s*le fonti: le righe di programma collegate alla domanda\. S non le vede\./
    assert_select "#finding-#{odd.id} .field-line", /Riguarda:.*weird_new_thing.*Non so dire se S la vede/
    assert_select "#finding-#{odd.id} button[value=dismissed]", "Va bene così: scarta il rilievo"
    assert_select "#finding-#{odd.id} button[value=fix_requested]", "Va sistemato: chiedi la correzione"
  end

  test "the opinion is shown as clear with its note and Segui il parere prefilled; an old second opinion is history (D-316)" do
    f = finding!
    assess!(f, "author_right", session: arbiter_session(ArbiterRows::FIRST_MODEL), note: "Il testo è chiaro: una sola lettura.")
    assess!(f, "finding_right", session: arbiter_session(ArbiterRows::OLD_SECOND_MODEL), note: "Non vedo ambiguità.")
    page SKILL_PAGE
    assert_select "#finding-#{f.id} .opinions[data-opinion-state=clear][data-opinion-verdict=author_right]", /Parere chiaro del terzo revisore/
    assert_select "#finding-#{f.id} [data-opinion=first]", /Parere del terzo revisore:.*ha ragione l'autore.*una sola lettura/m
    assert_select "#finding-#{f.id} [data-opinion=second]", 0
    assert_select "#finding-#{f.id} [data-opinion-history=second_opinion]", /Secondo parere, non più richiesto \(D-316\).*Non vedo ambiguità/m
    assert_select "#finding-#{f.id} button[data-follow=author_right]", "Segui il parere"
    assert_select "#finding-#{f.id} input[name=reason_it][value='Seguo il parere del terzo revisore.']"
    assert_select "#finding-#{f.id} input[name=disposition][value=dismissed]"
    assert_equal 0, decisions.count
  end

  test "no opinion yet, an unclear one and an old second opinion alone cannot be followed" do
    none = finding!
    unclear = finding!(problem: "Altro.")
    history_only = finding!(problem: "Terzo.")
    assess!(unclear, "unclear", session: arbiter_session(ArbiterRows::FIRST_MODEL))
    assess!(history_only, "author_right", session: arbiter_session(ArbiterRows::OLD_SECOND_MODEL))
    page SKILL_PAGE
    assert_select "#finding-#{none.id} .opinions", 0
    assert_select "#finding-#{unclear.id} .opinions[data-opinion-state=unclear]", /non è sicuro/
    assert_select "#finding-#{history_only.id} .opinions", 0
    assert_select "#finding-#{history_only.id} [data-opinion-history=second_opinion]"
    assert_select "[data-follow]", 0
    page "/teacher/subjects/math/test"
    assert_select "#open-findings h2", "Rilievi da decidere: 3, di cui nessuno con un parere chiaro."
    assert_select "#follow-opinions-form", 0
  end

  test "following one clear opinion records the usual decision with every guard" do
    f = finding!
    assess_with_old_second!(f, "finding_right")
    page SKILL_PAGE
    assert_select "#finding-#{f.id} button[data-follow=finding_right]"
    assert_select "#finding-#{f.id} input[name=disposition][value=fix_requested]"
    decide("/teacher/findings/#{f.id}/disposition", { disposition: "fix_requested", reason_it: "Seguo il parere del terzo revisore." })
    assert_response :success
    assert_equal [ "fix_requested", "Seguo il parere del terzo revisore." ], decisions.map { |d| JSON.parse(d.payload_json).values_at("disposition", "reason_it") }.sole
    decide("/teacher/findings/#{finding!.id}/disposition", { disposition: "dismissed", reason_it: "Prova." }, csrf: false)
    assert_response :forbidden
    assert_equal 1, decisions.count
  end

  test "the single follow form carries the verdict and refuses when the opinion changed, was decided, or the revision is not in use" do
    f = finding!
    assess_with_old_second!(f, "author_right")
    page SKILL_PAGE
    assert_select "#finding-#{f.id} input[name=follow_verdict][value=author_right]"
    assess!(f, "finding_right", session: arbiter_session(ArbiterRows::FIRST_MODEL))
    decide("/teacher/findings/#{f.id}/disposition", { disposition: "dismissed", follow_verdict: "author_right", reason_it: "Seguo il parere del terzo revisore." })
    assert_response :unprocessable_entity
    assert_match(/non è più chiaro/, json.to_s)
    assert_equal 0, decisions.count

    g = finding!(problem: "Due.")
    assess_with_old_second!(g, "author_right")
    decide("/teacher/findings/#{g.id}/disposition", { disposition: "dismissed", follow_verdict: "author_right", reason_it: "Seguo il parere del terzo revisore." })
    assert_response :success
    assert_equal 1, decisions.count
    decide("/teacher/findings/#{g.id}/disposition", { disposition: "dismissed", follow_verdict: "author_right", reason_it: "Ancora." })
    assert_response :unprocessable_entity
    assert_equal 1, decisions.count
  end

  test "a finding on a superseded, unpinned revision is neither followed one by one nor in bulk" do
    item = Item.create!(subject: @subject, key: "unpinned-1", kind: "diagnosis_item")
    old = ItemRevision.create!(item: item, seq: 1, body_json: @revision.body_json, file_sessions_json: "{}")
    ItemRevision.create!(item: item, seq: 2, body_json: @revision.body_json, file_sessions_json: "{}")
    assert_not_includes BlueprintRevision.where(subject: @subject).order(:seq).last.pinned_item_revision_ids, old.id
    f = ReviewFinding.create!(item_revision: old, source: "review", severity: "major", field: "stem", quote: "x", problem_it: "Ambiguo.", fix_it: "Chiarisci.")
    assess_with_old_second!(f, "author_right")
    decide("/teacher/findings/#{f.id}/disposition", { disposition: "dismissed", follow_verdict: "author_right", reason_it: "Seguo il parere." })
    assert_response :unprocessable_entity
    assert_match(/non è più in uso/, json.to_s)
    decide("/teacher/subjects/math/follow-opinions", { pairs: [ "#{f.id}:author_right" ] })
    assert_equal [ 0, 1 ], json.values_at("decided", "skipped")
    assert_match(/non è più in uso/, json["lines"].join(" "))
    assert_equal 0, decisions.count
  end

  test "the card says why an opinion cannot come when the raiser used the arbiter's model" do
    review = ItemReview.create!(item_revision: @revision, agent_session: arbiter_session(ArbiterRows::FIRST_MODEL, role: "reviewer"), checklist_json: "[]")
    f = ReviewFinding.create!(item_revision: @revision, source: "review", item_review: review, severity: "major", field: "stem", quote: "x", problem_it: "Ambiguo.", fix_it: "Chiarisci.")
    page SKILL_PAGE
    assert_select "#finding-#{f.id} [data-opinion-blocked]", /non può arrivare.*stesso modello/
    other = finding!(problem: "Altro.")
    page SKILL_PAGE
    assert_select "#finding-#{other.id} [data-opinion-blocked]", 0
    assess!(other, "author_right", session: arbiter_session(ArbiterRows::FIRST_MODEL))
    page SKILL_PAGE
    assert_select "#finding-#{other.id} [data-opinion-blocked]", 0
  end

  test "the overview counts the open findings and those with a clear opinion, and one button follows them all" do
    a = finding!
    b = finding!(problem: "Due.")
    finding!(problem: "Tre.")
    assess_with_old_second!(a, "author_right")
    assess_with_old_second!(b, "finding_right")
    page "/teacher/subjects/math/test"
    assert_select "#open-findings h2", "Rilievi da decidere: 3, di cui 2 con un parere chiaro."
    assert_select "#clear-list li[data-clear-finding]", 2
    assert_select "#clear-list li[data-clear-finding='#{a.id}']", /ha ragione l'autore/
    assert_select "#follow-opinions-form button", "Segui il parere su questi 2"
    assert_select "#follow-opinions-form input[name='pairs[]'][value='#{a.id}:author_right']"
    assert_select "#follow-opinions-form input[name='pairs[]'][value='#{b.id}:finding_right']"
  end

  test "the bulk button records one decision per finding; stale, decided, changed and minor ones are skipped and said" do
    a = finding!
    b = finding!(problem: "Due.")
    decided = finding!(problem: "Tre.")
    changed = finding!(problem: "Quattro.")
    minor = finding!(severity: "minor", problem: "Lieve.")
    [ a, decided, changed, minor ].each { |f| assess_with_old_second!(f, "author_right") }
    assess_with_old_second!(b, "finding_right")
    pairs = [ a, b, decided, changed, minor ].map { |f| "#{f.id}:#{f.opinion.verdict}" }
    Decision.create!(kind: "dispose_finding", subject: @subject, payload_json: { finding_id: decided.id, disposition: "fix_requested", reason_it: "Già." }.to_json,
                     request_id: SecureRandom.uuid, teacher_login: "owner", groups: "banco-teacher", remote_addr: EDGE)
    assess!(changed, "finding_right", session: arbiter_session(ArbiterRows::FIRST_MODEL))
    pairs << "#{a.id + 10_000}:author_right" << "garbage"
    decide("/teacher/subjects/math/follow-opinions", { pairs: pairs })
    assert_response :success, response.body
    assert_equal [ 2, 5 ], json.values_at("decided", "skipped")
    followed = decisions.where.not(id: decisions.first.id).map { |d| JSON.parse(d.payload_json).values_at("finding_id", "disposition", "reason_it") }
    assert_equal [ [ a.id, "dismissed", "Seguo il parere del terzo revisore." ], [ b.id, "fix_requested", "Seguo il parere del terzo revisore." ] ].sort, followed.sort
    assert_equal 3, decisions.count
    assert_equal decisions.count, decisions.distinct.count(:request_id)
    assert_match(/già deciso/, json["lines"].join(" "))
    assert_match(/non è più chiaro/, json["lines"].join(" "))
    assert_match(/non è un rilievo grave/, json["lines"].join(" "))
    assert_nil minor.reload.disposition
    # The same request again records nothing new: the findings are decided now.
    decide("/teacher/subjects/math/follow-opinions", { pairs: pairs.first(2) })
    assert_equal [ 0, 2 ], json.values_at("decided", "skipped")
    assert_equal 3, decisions.count
  end

  test "the bulk route refuses a missing token, a student and a guest, and writes nothing" do
    a = finding!
    assess_with_old_second!(a, "author_right")
    body = { pairs: [ "#{a.id}:author_right" ] }
    decide("/teacher/subjects/math/follow-opinions", body, csrf: false)
    assert_response :forbidden
    decide("/teacher/subjects/math/follow-opinions", body, headers: GUEST, remote_addr: EDGE)
    assert_response :forbidden
    decide("/teacher/subjects/math/follow-opinions", body, headers: { "Remote-User" => "student", "Remote-Groups" => "banco-student" })
    assert_response :forbidden
    assert_equal 0, decisions.count
    page "/teacher/subjects/math/test", headers: GUEST
    assert_response :success
    assert_select "form", 0
    assert_select "#clear-list li", 1
    page SKILL_PAGE, headers: GUEST
    assert_select "[data-finding='#{a.id}'] .opinions"
    assert_select "[data-finding] form", 0
  end

  test "a minor finding with a clear opinion is closed or to fix as a derived state, in a collapsed list, never counted" do
    closed = finding!(severity: "minor", problem: "Lieve uno.")
    to_fix = finding!(severity: "minor", problem: "Lieve due.")
    open_minor = finding!(severity: "minor", problem: "Lieve tre.")
    assess_with_old_second!(closed, "author_right")
    assess_with_old_second!(to_fix, "finding_right")
    assess!(open_minor, "unclear", session: arbiter_session(ArbiterRows::FIRST_MODEL))
    before = Decision.count
    page SKILL_PAGE
    assert_select "details.minor-findings[data-minor-findings='3'] summary", "Rilievi lievi (3): non serve decidere"
    assert_select "details.minor-findings #finding-#{closed.id} .closure[data-closure=closed]", "Chiuso dal terzo revisore"
    assert_select "details.minor-findings #finding-#{closed.id} [data-opinion=first]"
    assert_select "details.minor-findings #finding-#{to_fix.id} .closure[data-closure=to_fix]", "Da sistemare: lo dice il terzo revisore"
    assert_select "details.minor-findings #finding-#{open_minor.id} .closure", 0
    assert_select "details.minor-findings #finding-#{open_minor.id} form button[value=dismissed]"
    assert_select "[data-follow]", 0
    page "/teacher/subjects/math/test"
    assert_select "#open-findings h2", "Rilievi da decidere: nessuno."
    assert_equal before, Decision.count
    assert_empty Teacher::TestReview.new(@subject).open_finding_list
  end

  test "Opus alone decides a minor finding; an old second opinion is a history line that changes nothing (D-316)" do
    closed = finding!(severity: "minor", problem: "Lieve uno.")
    to_fix = finding!(severity: "minor", problem: "Lieve due.")
    unclear = finding!(severity: "minor", problem: "Lieve tre.")
    missing = finding!(severity: "minor", problem: "Lieve quattro.")
    assess_with_old_second!(closed, "author_right", "finding_right")
    assess_with_old_second!(to_fix, "finding_right", "author_right")
    assess_with_old_second!(unclear, "unclear", "finding_right")
    assess!(missing, "finding_right", session: arbiter_session(ArbiterRows::OLD_SECOND_MODEL))
    before = Decision.count
    page SKILL_PAGE
    assert_select "#finding-#{closed.id} .closure[data-closure=closed]", "Chiuso dal terzo revisore"
    assert_select "#finding-#{closed.id} [data-opinion-history=second_opinion]", /non più richiesto/
    assert_select "#finding-#{closed.id} [data-opinion=second]", 0
    assert_select "#finding-#{to_fix.id} .closure[data-closure=to_fix]", "Da sistemare: lo dice il terzo revisore"
    assert_select "#finding-#{unclear.id} .closure", 0
    assert_select "#finding-#{unclear.id} form button[value=dismissed]"
    assert_select "#finding-#{missing.id} .closure", 0
    assert_select "#finding-#{missing.id} form button[value=dismissed]"
    assert_equal before, Decision.count
  end

  test "an opinion by a session whose true model equals the raiser's true model is history, not a closure; the minor goes back to the teacher (D-316)" do
    reviewer = AgentSession.create!(label: "r", role: "reviewer", agent: "t", model: "claude-sonnet-5-5")
    review = ItemReview.create!(item_revision: @revision, agent_session: reviewer, checklist_json: "[]")
    f = ReviewFinding.create!(item_revision: @revision, source: "review", item_review: review, severity: "minor", field: "stem", quote: "x", problem_it: "Lieve.", fix_it: "Cambia.")
    assess!(f, "author_right", session: arbiter_session(ArbiterRows::FIRST_MODEL))
    page SKILL_PAGE
    assert_select "#finding-#{f.id} .closure[data-closure=closed]"
    AgentSessionCorrection.create!(agent_session: reviewer, model: ArbiterRows::FIRST_MODEL, reason: "the reviewer ran on Opus", request_id: "tr-1")
    page SKILL_PAGE
    assert_select "#finding-#{f.id} .closure", 0
    assert_select "#finding-#{f.id} [data-opinion-history=same_model_as_raiser]", /stesso modello di chi ha segnalato/
    assert_select "#finding-#{f.id} form button[value=dismissed]"
    assert_select "#finding-#{f.id} [data-opinion-blocked]"
  end

  test "a minor finding whose first slot is blocked stays open with the reason" do
    review = ItemReview.create!(item_revision: @revision, agent_session: arbiter_session(ArbiterRows::FIRST_MODEL, role: "reviewer"), checklist_json: "[]")
    f = ReviewFinding.create!(item_revision: @revision, source: "review", item_review: review, severity: "minor", field: "stem", quote: "x", problem_it: "Lieve.", fix_it: "Cambia.")
    page SKILL_PAGE
    assert_select "#finding-#{f.id} [data-opinion-blocked]"
    assert_select "#finding-#{f.id} .closure", 0
  end

  test "a minor finding raised by an old Haiku session is not blocked: Opus can speak" do
    review = ItemReview.create!(item_revision: @revision, agent_session: arbiter_session(ArbiterRows::OLD_SECOND_MODEL, role: "reviewer"), checklist_json: "[]")
    f = ReviewFinding.create!(item_revision: @revision, source: "review", item_review: review, severity: "minor", field: "stem", quote: "x", problem_it: "Lieve.", fix_it: "Cambia.")
    page SKILL_PAGE
    assert_select "#finding-#{f.id} [data-opinion-blocked]", 0
    assess!(f, "author_right", session: arbiter_session(ArbiterRows::FIRST_MODEL))
    page SKILL_PAGE
    assert_select "#finding-#{f.id} .closure[data-closure=closed]"
  end

  test "a teacher decision on a minor finding wins over the opinions" do
    f = finding!(severity: "minor")
    assess_with_old_second!(f, "author_right")
    decide("/teacher/findings/#{f.id}/disposition", { disposition: "fix_requested", reason_it: "No, va sistemato." })
    assert_response :success
    page SKILL_PAGE
    assert_select "#finding-#{f.id}[data-disposition=fix_requested] .closure", 0
    assert_select "#finding-#{f.id} .decided", /correzione/
  end

  test "opinions never change the review gate or the approval gate" do
    f = finding!
    gate = -> { [ Review::Gate.check(@revision).to_h, Approval::BlueprintGate.check(@blueprint).to_h ] }
    before = gate.call
    assess_with_old_second!(f, "author_right")
    assert_equal before, gate.call
    assert_nil f.reload.disposition
  end
end
