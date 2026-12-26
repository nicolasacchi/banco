require "test_helper"
require_relative "../support/multi_user"
require_relative "../support/games_world"
require_relative "../support/exam_world"

# D-440: the ways to the exam papers and to the games: `/exams`, the menu, «Puoi anche» on Oggi, a subject's page, a topic's page, «Vai a» in the search; for the
# official student, a trial student and the teacher's preview.
class ReachTest < ActionDispatch::IntegrationTest
  include MultiUser
  include GamesWorld
  include ExamWorld

  MATH = "math.prova-1".freeze
  PREVIEW = "/teacher/preview".freeze
  GAME = "math.pages-lamps".freeze

  TO_MATH = "/exams?subject=math#exams-math".freeze

  setup { with_pages_store! }
  teardown { drop_pages_store! }

  def page(headers, path) = on(:web, path, headers: headers, remote_addr: EDGE).then { assert_response :success, path }

  def press(headers, path)
    token = css_select("meta[name=csrf-token]").first&.[]("content")
    on(:web, path, method: :post, headers: headers, params: { authenticity_token: token }, remote_addr: EDGE)
  end

  def both_world!(game: true, **options)
    @lesson2_name = "equations"
    @pinned = [ lamps_page! ] if game
    build_exam_world(**options)
  end

  def start!(headers, key, root: "")
    page(headers, "#{root}/exams/#{key}")
    press(headers, "#{root}/exams/#{key}/start")
  end

  def menu = css_select("nav.student-menu a").map { |link| link.text.strip }
  def rows = css_select("details.exam-subject").map { |row| row["data-subject"] }

  test "«Prove d'esame»: his subjects in his order, each a closed row with its counts; the paper he left open on top, until he finishes it" do
    both_world!(subjects: %w[math english italian])
    page(OFFICIAL, "/exams")
    assert_select "h1", "Prove d'esame"
    order = css_select("details.exam-subject h2").map(&:text)
    assert_select "#exam-continue, details[open]", 0
    assert_select "#exams-math summary", /1 prova\z|1 prova\s/
    assert_select "#exams-math .exam-card a[href='/exams/#{MATH}']", "Prova 1: equazioni e numeri"
    page(OFFICIAL, "/subjects")
    assert_equal css_select("#subjects a.subject-name").map(&:text), order
    start!(OFFICIAL, "english.prova-1")
    start!(OFFICIAL, MATH)
    page(OFFICIAL, "/exams?subject=math")
    assert_equal [ "exams-math" ], css_select("details[open]").map { |row| row["id"] }
    assert_select "#exam-continue[data-exam='#{MATH}'] a.button[href='/exams/#{MATH}']", "Continua" # the last one he started
    page(OFFICIAL, "/exams/#{MATH}")
    press(OFFICIAL, "/exams/#{MATH}/finish")
    page(OFFICIAL, "/exams")
    assert_select "#exam-continue[data-exam='english.prova-1']"
    assert_select "#exams-math summary", /1 finita/
  end

  test "with no paper: the page says so, and nothing leads to it" do
    both_world!(approve: false)
    page(OFFICIAL, "/exams")
    assert_select "#exams-empty"
    assert_select "#menu-exams", 0
    page(OFFICIAL, "/today")
    assert_select "#today-exams", 0
    assert_select "#today-games"
    page(OFFICIAL, "/subjects/math")
    assert_select "#to-exams", 0
    page(TRIAL, "/exams") # a trial student has the drafts
    assert_select "#exams-math .exam-card", 2
    assert_select "#menu-exams"
  end

  test "the menu: after «Materie», the same name as the page, current on every page of the papers" do
    both_world!
    page(OFFICIAL, "/today")
    assert_equal "Prove d'esame", menu[menu.index("Materie") + 1]
    [ "/exams", "/exams/#{MATH}" ].each do |path|
      page(OFFICIAL, path)
      assert_select "nav.student-menu a[aria-current=page]", "Prove d'esame"
      assert_select "#topbar-title", "Prove d'esame"
    end
    page(OFFICIAL, "/settings")
    assert_select "#menu-exams[href='/exams']"
  end

  test "Oggi: «Puoi anche» after the suggestions, with what there is; a paper left open is said there" do
    both_world!
    page(OFFICIAL, "/today")
    ids = css_select("main > section").map { |section| section["id"] }
    assert_equal "also", ids[ids.index("course-part") + 1]
    assert_select "#today-exams a.row-stretch[href='/exams']", "Prove d'esame"
    assert_select "#today-exams .topic-meta", "2 prove, in 2 materie"
    assert_select "#today-games .topic-meta", "1 gioco"
    assert_select "#today-exam-left", 0
    start!(OFFICIAL, MATH)
    page(OFFICIAL, "/today")
    assert_select "#today-exam-left", /Hai cominciato:\s+Prova 1: equazioni e numeri/
    assert_select "#today-exam-continue[href='/exams/#{MATH}']", "Continua"
  end

  test "a subject's page and a topic's page lead to the papers and to the game" do
    both_world!
    page(OFFICIAL, "/subjects/math")
    assert_select "#subject-ways a[href='#exams-section']", /Prove d'esame \(1\)/
    assert_select "#subject-ways a[href='/games/#{GAME}']", /Gioco: Le lampade/
    assert_equal [ "Tutte le prove", TO_MATH ], css_select("#exams-section #exams-all").map { |link| [ link.text, link["href"] ] }.first
    page(OFFICIAL, "/topics/#{TOPIC}")
    assert_select ".topic-game[data-game='#{GAME}'] a[href='/games/#{GAME}']", "Gioco: Le lampade"
    assert_select ".topic-game p", "Tocca il pulsante e accendi le lampade."
  end

  test "without a game no page names one, and without papers and games a subject has no ways" do
    both_world!(game: false)
    page(OFFICIAL, "/topics/#{TOPIC}")
    assert_select ".topic-game", 0
    page(OFFICIAL, "/subjects/math")
    assert_select "#subject-ways a", 1
    page(OFFICIAL, "/today")
    assert_select "#today-games, #menu-games", 0
    assert_select "#today-exams"
    Exams::Approvals.stub(:ids, {}) do
      page(OFFICIAL, "/subjects/math")
      assert_select "#subject-ways", 0
      page(OFFICIAL, "/today")
      assert_select "#also", 0
    end
  end

  test "a game pinned by two lessons is on both topics" do
    lamps = lamps_page!
    build_games_world([ lamps ], other: [ lamps ])
    [ TOPIC, OTHER_TOPIC ].each do |topic|
      page(OFFICIAL, "/topics/#{topic}")
      assert_select ".topic-game[data-game='#{GAME}']", 1, topic
    end
    page(OFFICIAL, "/subjects/math")
    assert_select "#subject-ways a", 1
    assert_select "#exams-section", 0
  end

  test "the paper leads back to its subject and to all of them, and a finished one to another" do
    both_world!
    page(OFFICIAL, "/exams/#{MATH}")
    assert_equal [ "/subjects/math#exams-section", TO_MATH ], css_select(".page-ways a").map { |link| link["href"] }
    start!(OFFICIAL, MATH)
    page(OFFICIAL, "/exams/#{MATH}")
    assert_select "#exam-another", 0
    press(OFFICIAL, "/exams/#{MATH}/finish")
    page(OFFICIAL, "/exams/#{MATH}")
    assert_equal [ "Un'altra prova", TO_MATH ], css_select("#exam-another").map { |link| [ link.text, link["href"] ] }.first
  end

  test "the search: «Vai a» on top, for him and in the preview, with its own addresses and its own papers" do
    both_world!
    places = -> { css_select("#search-places a").map { |link| [ link.text, link["href"] ] } }
    page(OFFICIAL, "/search?q=prove+d%27esame")
    assert_equal [ [ "Prove d'esame", "/exams" ] ], places.call
    assert_select "#search-empty", 0
    page(OFFICIAL, "/search?q=gioco+lampade")
    assert_equal [ [ "Le lampade", "/games/#{GAME}" ] ], places.call
    slow = Object.new.tap { |o| def o.call(*, **) = raise(Search::Engine::Busy) }
    Search::Engine.stub(:new, slow) { page(OFFICIAL, "/search?q=gioco+lampade") }
    assert_select "#search-busy"
    assert_equal 1, places.call.size, "«Vai a» does not read the index: it answers when the search is slow (D-441)"
    page(OFFICIAL, "/search?q=zzz")
    assert_select "#search-places", 0
    page(TRIAL, "/search?q=ancora+equazioni")
    assert_equal [ [ "Prova 2: ancora equazioni", "/exams/#{DRAFT_KEY}" ] ], places.call
    page(OFFICIAL, "/search?q=ancora+equazioni")
    assert_empty places.call
    page(TEACHER, "#{PREVIEW}/search?q=esame+matematica")
    assert_equal [ [ "Prove d'esame: Matematica", "#{PREVIEW}/exams?subject=math#exams-math" ], [ "Prova 1: equazioni e numeri", "#{PREVIEW}/exams/#{MATH}" ] ], places.call
  end

  test "the preview: the same ways on its own addresses, the state of its session, the drafts in their view; nothing is written" do
    both_world!
    before = [ AppEvent, Comment, LessonEvent ].map(&:count)
    page(TEACHER, "#{PREVIEW}/today")
    assert_select "#today-exams a.row-stretch[href='#{PREVIEW}/exams']"
    assert_select "#menu-exams[href='#{PREVIEW}/exams']"
    start!(TEACHER, MATH, root: PREVIEW)
    page(TEACHER, "#{PREVIEW}/exams")
    assert_select "#exam-continue a.button[href='#{PREVIEW}/exams/#{MATH}']"
    assert_select "#exams-math .exam-card", 1
    on(:web, "#{PREVIEW}/view", method: :post, headers: TEACHER, params: { view: "drafts" }, remote_addr: EDGE)
    page(TEACHER, "#{PREVIEW}/exams")
    assert_select "#exam-continue", 0
    assert_select "#exams-math .exam-card", 2
    page(TEACHER, "#{PREVIEW}/search?q=ancora+equazioni")
    assert_select "#search-places a[href='#{PREVIEW}/exams/#{DRAFT_KEY}']"
    assert_equal before, [ AppEvent, Comment, LessonEvent ].map(&:count)
    [ GUEST, TEACHER ].each do |headers|
      on(:web, "/exams", headers: headers, remote_addr: EDGE)
      assert_response :forbidden
    end
  end

  test "in English the page, the cards and the search say it in English" do
    both_world!
    Diagnosis::Preferences.record(@official, language: "en")
    page(OFFICIAL, "/today")
    assert_select "#also h2", "You can also"
    assert_select "#today-exams .topic-meta", "2 papers, in 2 subjects"
    page(OFFICIAL, "/exams")
    assert_select "h1", "Exam papers"
    page(OFFICIAL, "/search?q=exam+papers")
    assert_select "#search-places a[href='/exams']", "Exam papers"
    assert_no_match(/translation missing/i, response.body)
  end

  test "a comment on the list is filed as a page of the papers, with no subject; both inboxes name it and lead to it" do
    both_world!
    page(OFFICIAL, "/exams")
    token = css_select("meta[name=csrf-token]").first&.[]("content")
    on(:web, "/comments", method: :post, remote_addr: EDGE, headers: OFFICIAL.merge("Content-Type" => "application/json", "Accept" => "application/json", "X-CSRF-Token" => token.to_s),
                          params: { client_comment_id: SecureRandom.uuid, reason: "other", text_it: "Non trovo la mia.", page_path: "/exams", anchor: nil }.to_json)
    comment = Comment.last
    assert_equal [ "exam", "/exams", nil ], [ comment.page_kind, comment.page_path, comment.subject_id ]
    assert_equal "/teacher/exams", Comments::Place.new(comment).link
    page(OFFICIAL, "/comments/#{comment.id}")
    assert_select "a[href='/exams']"
    assert_match(/Prove d(&#39;|')esame/, css_select("main").to_s)
    page(TEACHER, "/teacher/comments")
    assert_select "strong", /\AProve d'esame/
  end
end
