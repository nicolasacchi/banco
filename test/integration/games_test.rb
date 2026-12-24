require "test_helper"
require_relative "../support/multi_user"
require_relative "../support/games_world"

# D-429, «Giochi»: the free pages pinned by the lessons the student is shown, on a shelf (/games) and one at a time in the whole window (/games/:key).
# Who sees which, what the page of a game says and does not say, where «Prova 3 esercizi» goes, the events with `from`, the menu, Oggi, the comments.
class GamesTest < ActionDispatch::IntegrationTest
  include MultiUser
  include GamesWorld

  JSON_HEADERS = { "Content-Type" => "application/json", "Accept" => "application/json" }.freeze
  ROOT = "/teacher/preview".freeze
  KEY = "math.pages-lamps".freeze
  EMPTY = "Per ora non c'è nessun gioco. Quando ce n'è uno, lo trovi qui.".freeze

  setup { with_pages_store! }
  teardown { drop_pages_store! }

  def page(headers, path) = on(:web, path, headers: headers, remote_addr: EDGE)

  def games = css_select("#games-shelf li").map { |li| li["data-game"] }
  def value(name) = css_select("#game-page").first["data-game-#{name}-value"]
  def no_games(headers)
    page(headers, "/games")
    assert_response :success
    assert_select "#games-empty", EMPTY
    assert_select "#games-shelf", 0
    assert_select "#menu-games", 0
    page(headers, "/novita")
    assert_select "#changelog-entries li[data-entry]"
    assert_select "#changelog-entries li[data-entry=games]", 0 # not told before there is one
    page(headers, "/games/#{KEY}")
    assert_response :not_found
    page(headers, "/today")
    assert_select "#today-games", 0
    assert_select "#menu-games", 0
  end

  def post_json(headers, path, body)
    page(headers, "/today")
    token = css_select("meta[name=csrf-token]").first&.[]("content")
    on(:web, path, method: :post, headers: headers.merge(JSON_HEADERS, "X-CSRF-Token" => token.to_s), params: body.to_json, remote_addr: EDGE)
  end

  def cid = "e-#{SecureRandom.hex(8)}"

  # ---- the shelf and a game -------------------------------------------------------------------------------

  test "the shelf: a card for each game with its picture, title, subject and line, and no number" do
    revision = lamps_page!
    build_games_world([ revision, lamps_page!(key: "math.pages-bare", title: "Senza figura", poster: nil) ])
    page(OFFICIAL, "/games")
    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_includes response.headers["Content-Security-Policy"], "frame-src 'none'"
    assert_select "h1", "Giochi"
    assert_equal [ KEY, "math.pages-bare" ], games
    page(OFFICIAL, "/novita")
    assert_select "li[data-entry=games] a[href='/games']"
    page(OFFICIAL, "/games")
    assert_select "li[data-game='#{KEY}']" do
      assert_select ".game-picture img[src='/page-posters/#{PageShots.poster_sha(revision)}']"
      assert_select "h2 a[href='/games/#{KEY}']", "Le lampade"
      assert_select ".game-subject", @subject.name_it
      assert_select ".game-line", "Tocca il pulsante e accendi le lampade."
    end
    assert_select "li[data-game='math.pages-bare'] .game-picture .ic"
    assert_no_match(/\d/, css_select("main").text, "no count, no percentage")
    assert_select "nav.student-menu a#menu-games[href='/games'][aria-current=page]", "Giochi"
  end

  test "a game: it starts at once with what the lesson would give it, in a frame of the pages' origin, and holds no answer" do
    revision = lamps_page!
    build_games_world([ revision ])
    before = [ PracticeEvent, LessonEvent, AppEvent, PracticeServe ].map(&:count)
    page(OFFICIAL, "/games/#{KEY}")
    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_includes response.headers["Content-Security-Policy"], "frame-src #{Pages.origin}"
    assert_select "#game-back[href='/games']", "Giochi"
    assert_select "h1", "Le lampade"
    assert_select "#comment-open-menu"
    assert_select "nav.student-menu", 0
    assert_select "#game-page[data-state=loading] #game-wait:not([hidden])", /Sto caricando il gioco/
    assert_select "#game-failed[hidden]", /Il gioco non si è avviato.*Le lampade non partono/m
    assert_select "#game-next[hidden]", 1
    view = JSON.parse(value("view"))
    assert_equal Pages.shell_url(revision.bundle_sha256, "1.1"), view["src"]
    assert_equal [ Pages.seed_for("student", KEY), "student" ], view.values_at("seed", "owner")
    assert_equal [ GAME_CARD.to_s, "2", KEY, "/topics/#{TOPIC}/lesson/events" ], [ value("card"), value("block"), value("page"), value("events-url") ]
    assert_equal before, [ PracticeEvent, LessonEvent, AppEvent, PracticeServe ].map(&:count), "opening the page writes nothing"
    # nothing of the lesson around the pin: neither its text nor the answer side of its exercises
    [ "Prova qui", "solution", "final_it", "source_md", "why_free_it", "answer" ].each { |word| assert_not_includes css_select("main").to_s, word }
    page(OFFICIAL, "/topics/#{TOPIC}/lesson")
    block = JSON.parse(css_select("script#lesson-body").first.text)["cards"].last["blocks"].last
    assert_equal view, block["view"], "the lesson gives the page the same seed, owner and address"
  end

  test "an address that is no game is the student's own 404" do
    build_games_world([ lamps_page! ])
    [ "/games/math.nonesiste", "/games/geography.pages-lamps" ].each do |path|
      page(OFFICIAL, path)
      assert_response :not_found
      assert_select "#error-page[data-status=not_found]"
      assert_select "nav.student-menu a#menu-games"
    end
    page(OFFICIAL, "/games/x")
    assert_response :not_found
  end

  # ---- who sees which ------------------------------------------------------------------------------------

  test "a topic he cannot see: nothing for the official student, a draft for the trial one" do
    build_games_world([ lamps_page! ], approve: false, release: false)
    no_games(OFFICIAL)
    page(TRIAL, "/games")
    assert_equal [ KEY ], games
    assert_select "li[data-game='#{KEY}'] .tag", I18n.t("topic.draft")
    page(TRIAL, "/games/#{KEY}")
    assert_response :success
    assert_equal [ "prova-1", Pages.seed_for("prova-1", KEY) ], JSON.parse(value("view")).values_at("owner", "seed")
  end

  test "a topic approved but not released, a page without a passed validation, the pages switched off: no game anywhere" do
    build_games_world([ lamps_page! ], release: false)
    no_games(OFFICIAL)
    release_course!(@course)
    page(OFFICIAL, "/games")
    assert_equal [ KEY ], games
    ENV["BANCO_PAGES_ENABLED"] = "0"
    no_games(OFFICIAL)
  end

  test "a page that did not pass validation is not a game" do
    revision = lamps_page!(passed: false)
    PageValidation.create!(page_revision: revision, kit_version: "1.1", status: "failed", harness_version: "t", chrome_version: "t", attempt: 1, result_json: "{}", shots_json: "[]")
    build_games_world([ revision ])
    no_games(OFFICIAL)
  end

  test "a page pinned by two lessons is one game, at the first of them, with the revision that lesson pins" do
    first = lamps_page!
    second = lamps_page!(title: "Le lampade nuove")
    build_games_world([ first ], other: [ second, lamps_page!(key: "math.pages-more", title: "Altre lampade") ])
    page(OFFICIAL, "/games")
    assert_equal [ KEY, "math.pages-more" ], games
    assert_equal [ TOPIC, OTHER_TOPIC ], css_select("#games-shelf li").map { |li| li["data-topic"] }
    assert_select "li[data-game='#{KEY}'] h2", "Le lampade"
    page(OFFICIAL, "/games/#{KEY}")
    assert_includes JSON.parse(value("view"))["src"], first.bundle_sha256
  end

  # SQLite gives the id of a row that was rolled back to the next one (a dry run, then the real submit).
  test "the pins read in a transaction that is rolled back are forgotten" do
    build_games_world([ lamps_page! ])
    revise = lambda do |body|
      LessonRevision.create!(lesson: @lesson, seq: 2, source_md: "---\n", source_sha256: "2" * 64, rules_version: Validation::Rules.version.to_s, warnings_json: "[]", body_json: JSON.generate(body))
    end
    rolled_back = nil
    LessonRevision.transaction(requires_new: true) do
      rolled_back = revise.(@lesson_revision.body).id
      assert_equal [ KEY ], Pages::Embeds.of_revisions([ rolled_back ])[rolled_back].map { |pin| pin[:key] }
      raise ActiveRecord::Rollback
    end
    assert_equal rolled_back, revise.(@lesson_revision.body.merge("cards" => [])).id, "the id is used again"
    assert_empty Pages::Embeds.of_revisions([ rolled_back ])
  end

  test "only the student and the teacher's preview: the teacher, a guest and nobody are refused, and the view listener has no such page" do
    build_games_world([ lamps_page! ])
    [ "/games", "/games/#{KEY}" ].each do |path|
      [ TEACHER, GUEST, {} ].each do |who|
        page(who, path)
        assert_response :forbidden, "#{path} #{who["Remote-User"]}"
      end
      page(GUEST, "#{ROOT}#{path}")
      assert_response :forbidden
      page(OFFICIAL, "#{ROOT}#{path}")
      assert_response :forbidden
      on(:view, path, remote_addr: EDGE)
      assert_response :not_found
    end
  end

  test "the preview: the same pages on its own addresses, its own saved state, and no address to write to" do
    build_games_world([ lamps_page! ])
    page(TEACHER, "#{ROOT}/games")
    assert_select "li[data-game='#{KEY}'] a[href='#{ROOT}/games/#{KEY}']"
    assert_select "#menu-games[href='#{ROOT}/games']"
    page(TEACHER, "#{ROOT}/games/#{KEY}")
    assert_response :success
    assert_select "#preview-banner"
    assert_select "#game-back[href='#{ROOT}/games']"
    assert_select "#game-practice[href='#{ROOT}/topics/#{TOPIC}/practice/#{SKILL}']"
    assert_nil value("events-url")
    assert_equal Student.where(kind: "preview").last.key, JSON.parse(value("view"))["owner"]
    page(TEACHER, "#{ROOT}/today")
    assert_select "#today-games a[href='#{ROOT}/games']"
  end

  # ---- after a round -------------------------------------------------------------------------------------

  test "«Prova 3 esercizi» goes to the topic of the game, then to the topic Oggi proposes in the subject, then to its own again" do
    build_games_world([ lamps_page! ], other: [])
    page(OFFICIAL, "/games/#{KEY}")
    assert_select "#game-next p", "Vuoi provare 3 esercizi su questo argomento?"
    assert_select "#game-practice[href='/topics/#{TOPIC}/practice/#{SKILL}']", "Prova 3 esercizi"
    @clock = Diagnosis::FakeClock.new(Time.current - 20.days)
    play_topic!(@topic_revision, SKILL, 3)
    page(OFFICIAL, "/games/#{KEY}")
    assert_select "#game-next p", "Vuoi provare 3 esercizi su «Frazioni»?"
    assert_select "#game-next .game-next-short[aria-hidden=true]", "su «Frazioni»"
    assert_select "#game-practice[href='/topics/#{OTHER_TOPIC}/practice/#{OTHER_SKILL}']"
    play_topic!(@other_revision, OTHER_SKILL, 3)
    page(OFFICIAL, "/games/#{KEY}")
    assert_select "#game-next p", "Vuoi provare 3 esercizi su questo argomento?"
    assert_select "#game-practice[href='/topics/#{TOPIC}/practice/#{SKILL}']"
  end

  test "«Prova 3 esercizi» starts from the skill the game trains while it is open, then from the first open one; the skill is never served" do
    build_two_skills_world(lamps_page!, trains: SKILL)
    page(OFFICIAL, "/games/#{KEY}")
    assert_select "#game-practice[href='/topics/#{TOPIC}/practice/#{SKILL}']"
    served = Lessons::StudentBody.for(@lesson_revision, seed: "student")["cards"].flat_map { |c| c["blocks"] }.find { |b| b["type"] == "page" }
    assert_equal KEY, served["page"]
    assert_not served.key?("skill")
    @clock = Diagnosis::FakeClock.new(Time.current - 20.days)
    play_topic!(@topic_revision, SKILL, 3)
    page(OFFICIAL, "/games/#{KEY}")
    assert_select "#game-next p", "Vuoi provare 3 esercizi su questo argomento?"
    assert_select "#game-practice[href='/topics/#{TOPIC}/practice/#{OTHER_SKILL}']"
  end

  test "a game that names no skill starts from the first open one" do
    build_two_skills_world(lamps_page!, trains: nil)
    page(OFFICIAL, "/games/#{KEY}")
    assert_select "#game-practice[href='/topics/#{TOPIC}/practice/#{OTHER_SKILL}']"
  end

  test "the events of a game are the lesson's, marked `games`; another value is refused, and an opening here is not the one in the lesson" do
    build_games_world([ lamps_page! ])
    path = "/topics/#{TOPIC}/lesson/events"
    place = { card: GAME_CARD, block: 2 }
    post_json(OFFICIAL, path, events: [ { kind: "page_opened", client_event_id: cid, **place }, { kind: "page_opened", from: "games", client_event_id: cid, **place },
                                        { kind: "page_opened", from: "games", client_event_id: cid, **place },
                                        { kind: "page_event", from: "games", page_event: "done", data: { round: 1, turns: 2 }, client_event_id: cid, **place },
                                        { kind: "page_failed", from: "games", limit: "ready", client_event_id: cid, **place } ])
    assert_response :success
    assert_equal [ { "block" => 2 }, { "block" => 2, "from" => "games" }, { "block" => 2, "from" => "games", "kind" => "done", "data" => { "round" => 1, "turns" => 2 } },
                   { "block" => 2, "from" => "games", "limit" => "ready" } ], LessonEvent.order(:id).map(&:payload)
    [ "lesson", "", nil, [ "games" ] ].each do |from|
      post_json(OFFICIAL, path, events: [ { kind: "page_opened", from: from, client_event_id: cid, **place } ])
      assert_response :unprocessable_entity, from.inspect
    end
    assert_equal 4, LessonEvent.count
    assert_equal LessonEvent.order(:id).first.at, Lessons::Progress.summary(@official, @lesson_revision).last_at, "a game is not an opening of the lesson"
    assert_equal 0, PracticeEvent.where(kind: "lesson_opened").count
  end

  # ---- the ways in, the language, the comments ----------------------------------------------------------

  test "the menu has «Giochi» after «I miei schemi» and Oggi has one quiet line, in his language" do
    build_games_world([ lamps_page! ])
    page(OFFICIAL, "/today")
    labels = css_select("nav.student-menu a").map(&:text)
    assert_equal "Giochi", labels[labels.index("I miei schemi") + 1]
    assert_select "#course-part #today-games", "Hai voglia di giocare un po'? Apri i giochi"
    assert_select "#today-games a[href='/games']"
    page(OFFICIAL, "/settings")
    assert_select "#menu-games"
    Diagnosis::Preferences.stub(:language, "en") do
      page(OFFICIAL, "/games")
      assert_select "h1", "Games"
      assert_select "h2 a[lang=it]", "Le lampade"
      page(OFFICIAL, "/games/#{KEY}")
      assert_select "#game-next p", "Would you like to try 3 exercises on this topic?"
    end
  end

  test "a comment on the shelf and on a game: its kind, its topic, the teacher's link and the way back to the page" do
    build_games_world([ lamps_page! ])
    comment = ->(path) { post_json(OFFICIAL, "/comments", client_comment_id: "c-#{SecureRandom.hex(8)}", reason: "like", text_it: "Bello #{path}.", page_path: path, anchor: nil, refs: {}) }
    comment.("/games")
    assert_equal [ "games", nil ], Comment.last.then { |c| [ c.page_kind, c.subject_id ] }
    comment.("/games/#{KEY}")
    last = Comment.last
    assert_equal [ "game", "/games/#{KEY}", @subject.id, @topic_revision.id ], [ last.page_kind, last.page_path, last.subject_id, last.topic_revision_id ]
    assert_equal "/teacher/subjects/math/topics/#{TOPIC}", Comments::Place.new(last).link
    comment.("/games/math.nonesiste")
    assert_equal last.id, Comment.last.id, "a game he cannot see is refused"
    page(OFFICIAL, "/comments/#{last.id}")
    assert_select "a[href='/games/#{KEY}']"
    page(TEACHER, "/teacher/comments")
    assert_response :success
    assert_match(/Un gioco/, response.body)
    %w[games game].each do |kind|
      assert_includes Comment::PAGE_KINDS, kind
      assert_includes CommentsHelper::PLACE_ICONS, kind
      %w[comments.place teacher.comments.page].each { |scope| assert I18n.exists?("#{scope}.#{kind}", :it) }
    end
    [ "/games/", "/games/x", "/games/math.x/y" ].each { |path| assert_nil Comments::Pages.parse(path), path }
  end
end
