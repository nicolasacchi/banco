require "test_helper"
require_relative "../support/multi_user"
require_relative "../support/exam_world"

# D-436, «Prove d'esame»: the section of a subject's page, the paper before, during and after, what the server says at each step, the teacher's preview,
# the English interface, the comments and «Novità».
class ExamsPagesTest < ActionDispatch::IntegrationTest
  include MultiUser
  include ExamWorld

  PREVIEW = "/teacher/preview".freeze
  MATH = "math.prova-1".freeze
  ENGLISH = "english.prova-1".freeze

  def page(headers, path) = on(:web, path, headers: headers, remote_addr: EDGE)

  # What a form of the page sends, with its token.
  def press(headers, action)
    token = css_select("form[action='#{action}'] input[name=authenticity_token]").first&.[]("value") || css_select("meta[name=csrf-token]").first&.[]("content")
    on(:web, action, method: :post, headers: headers, params: { authenticity_token: token }.compact, remote_addr: EDGE)
  end

  def open_paper(headers, key, root: "")
    page(headers, "#{root}/exams/#{key}")
    return unless css_select("#exam-begin").any?

    press(headers, "#{root}/exams/#{key}/start")
    page(headers, "#{root}/exams/#{key}")
  end

  def finish_paper(headers, key, root: "")
    open_paper(headers, key, root: root)
    page(headers, "#{root}/exams/#{key}/finish")
    press(headers, "#{root}/exams/#{key}/finish")
    page(headers, "#{root}/exams/#{key}")
  end

  def strings(node)
    case node
    when Hash then node.values.flat_map { |value| strings(value) }
    when Array then node.flat_map { |value| strings(value) }
    when String then [ node ]
    else []
    end
  end

  # Every text of the stored paper that is not on the sheet, whatever field holds it: solutions, models, rubrics, topics, notes, translations.
  def hidden_strings(revision)
    sheet = strings(Exams::StudentBody.paper(revision)).join("\n")
    strings(revision.body).uniq.select { |text| text.length > 5 && !sheet.include?(text) }
  end

  # Words of the interface that a short option may repeat («andando»).
  def interface_words = @interface_words ||= I18n.t(".").to_json

  # The whole response as it was sent, and as the browser reads it.
  def assert_nothing_given_away(revision, where)
    said = [ response.body, CGI.unescapeHTML(response.body) ]
    hidden = hidden_strings(revision).reject { |text| interface_words.include?(text) }
    assert_operator hidden.size, :>, 8
    hidden.each { |text| assert said.none? { |body| body.include?(text) }, "#{where}: «#{text}» is in the page before the end" }
    assert_select ".exam-solution, .exam-explain, .exam-index, [data-right], .tr", 0
    css_select("script.exam-draws").each do |script|
      assert_no_match(/answer|solution|model|rubric|topics|notes|explain|recall|"tr"/, JSON.parse(script.text).except("labels").to_json, where)
    end
  end

  # ---- the subject's page ----

  test "Materia: a card for each approved paper after the topics, with its state in words; nothing in a subject without papers" do
    build_exam_world
    page(OFFICIAL, "/subjects/math")
    assert_response :success
    assert_select "section#exams-section h2", "Prove d'esame"
    assert_select "#exams-section li[data-exam]", 1
    assert_select "#exams-section li[data-exam='#{MATH}'][data-state=todo]" do
      assert_select "a[href='/exams/#{MATH}']", "Prova 1: equazioni e numeri"
      assert_select "p[lang=it]", /Equazioni di primo grado/
      assert_select ".pill", "Da fare"
      assert_select ".tag", "90 minuti"
      assert_select ".tag", { text: "Sul modello di una prova vera", count: 0 }
    end
    open_paper(OFFICIAL, MATH)
    page(OFFICIAL, "/subjects/math")
    assert_select "li[data-exam='#{MATH}'][data-state=started] .pill", "Cominciata"
    page(OFFICIAL, "/exams/#{MATH}")
    press(OFFICIAL, "/exams/#{MATH}/finish")
    page(OFFICIAL, "/subjects/math")
    assert_select "li[data-exam='#{MATH}'][data-state=finished] .pill", /\AFinita: \d{1,2} \p{L}+\z/
    said = css_select("#exams-section").text
    (hidden_strings(@papers[MATH]) - [ TOPIC ]).each { |text| assert_not_includes said, text }
  end

  test "Materia: a paper modelled on a real one says so; a subject whose papers are drafts has no section for him" do
    build_exam_world(subjects: %w[math english italian], approve: false)
    page(OFFICIAL, "/subjects/italian")
    assert_response :success
    assert_select "#exams-section", 0
    page(OFFICIAL, "/exams/#{MATH}")
    assert_response :not_found
    approve_exam!(revise_exam!("italian.prova-1") { |body| body["origin"] = "real_variant" })
    page(OFFICIAL, "/subjects/italian")
    assert_select "li[data-exam='italian.prova-1'] .tag", "Sul modello di una prova vera"
  end

  # ---- a paper ----

  test "before «Comincia»: what he needs and how it works, no question, and nothing given away" do
    build_exam_world
    page(OFFICIAL, "/exams/#{MATH}")
    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_select "#exam-page[data-state=todo] h2", "Prova 1: equazioni e numeri"
    assert_select ".exam-needs li", /90 minuti/
    assert_select ".exam-needs li", "Fogli a quadretti"
    assert_select ".exam-needs li", "Calcolatrice non ammessa"
    assert_select ".exam-how li", 3
    assert_select "form[action='/exams/#{MATH}/start'] button", "Comincia"
    assert_select ".exam-sheet", 0
    assert_no_match(/numeri consecutivi/, response.body)
    assert_nothing_given_away(@papers[MATH], "todo")
    page(OFFICIAL, "/exams/#{ENGLISH}")
    assert_select ".exam-needs li", "Fogli a righe"
    assert_nothing_given_away(@papers[ENGLISH], "todo")
  end

  test "«Comincia»: a 303, the times, the whole sheet without script, and nothing given away" do
    build_exam_world(subjects: %w[math english italian])
    travel_to Time.zone.local(2027, 3, 4, 15, 4) do
      page(OFFICIAL, "/exams/#{MATH}")
      assert_difference -> { AppEvent.where(kind: "exam_started").count }, 1 do
        press(OFFICIAL, "/exams/#{MATH}/start")
        assert_response :see_other
        assert_redirected_to "/exams/#{MATH}"
        press(OFFICIAL, "/exams/#{MATH}/start")
      end
      page(OFFICIAL, "/exams/#{MATH}")
      assert_select "#exam-times", "Hai cominciato alle 15:04. Il tempo consigliato è di 90 minuti: finisce alle 16:34."
    end
    travel_to Time.zone.local(2027, 3, 6, 9, 0) do
      page(OFFICIAL, "/exams/#{MATH}")
      assert_select "#exam-times", /Hai cominciato il 4 marzo alle 15:04/
    end
    assert_select ".exam-sheet[data-solved=false]" do
      assert_select ".exam-part-title", /Parte A\. Domande brevi/
      assert_select ".exam-part-title .exam-points", "(20 punti)"
      assert_select ".exam-choose", 0 # its instructions say it
      assert_select "#exam-a1 .exam-options li", 3
      assert_select "#exam-a1 .exam-options .math", "-2"
      assert_select "#exam-a2 .exam-options li", 2
      assert_select "#exam-b2 .exam-items li", /a\)\s*Quale numero segna il punto/
      assert_select "#exam-b2 table th", "Penna"
      assert_select "#exam-b2 [data-exam-figure]", /Retta numerica/
      assert_select "#exam-b1 .exam-lines i", 10
      assert_select ".exam-instructions strong", "uno"
    end
    assert_select "a#exam-finish[href='/exams/#{MATH}/finish']", "Ho finito"
    assert_nothing_given_away(@papers[MATH], "started")

    open_paper(OFFICIAL, "italian.prova-1")
    assert_select ".exam-verse p", 3
    assert_select ".exam-verse .verse-line", 10
    assert_select ".exam-verse .verse-line[data-n='5']", "lo sciabordare delle lavandare"
    assert_select ".exam-source", "Giovanni Pascoli, Myricae"
    assert_select "#exam-b1 .exam-words", "Da 150 a 250 parole."
    assert_nothing_given_away(@papers["italian.prova-1"], "started")
  end

  test "the sheet of a language is in that language, its Italian comes with the solutions only" do
    build_exam_world
    open_paper(OFFICIAL, ENGLISH)
    assert_select ".exam-sheet[lang=en]" do
      assert_select ".exam-kind", "Exam paper"
      assert_select ".exam-part-title", /Part A\. Grammar/
      assert_select ".exam-part-title .exam-points", "(40 points)"
      assert_select "#exam-b1 .exam-options li", /True/
      assert_select ".exam-blank", 3
      assert_select ".tr", 0
    end
    assert_select ".tr-toggle", 0
    assert_nothing_given_away(@papers[ENGLISH], "started")
    press(OFFICIAL, "/exams/#{ENGLISH}/finish")
    page(OFFICIAL, "/exams/#{ENGLISH}")
    assert_select "#exam-page[data-translation=on] .tr-toggle", "Traduzione"
    assert_select "#exam-a1 .tr[lang=it]", "Tom ___ a scuola in autobus."
    assert_select "#exam-a1 li[data-right] .tr", "va"
    assert_select ".exam-passage .tr", /Emma vive a Bath/
    assert_select "#exam-c1 .exam-model", /Hi Sam/
    assert_select "#exam-c1 .exam-model .tr", /Ciao Sam/
  end

  test "«Ho finito»: the solutions under each question, the right option, the points and the topics; the teacher's notes never" do
    build_exam_world
    page(OFFICIAL, "/exams/#{MATH}")
    press(OFFICIAL, "/exams/#{MATH}/finish") # not started: nothing opens
    page(OFFICIAL, "/exams/#{MATH}")
    assert_select "#exam-page[data-state=todo]"
    before = [ PracticeEvent, LessonEvent, PracticeServe, Decision ].map(&:count)
    finish_paper(OFFICIAL, MATH)
    assert_select "#exam-page[data-state=finished]"
    assert_select "#exam-teacher-line", /foglio di carta al docente, che lo corregge/
    assert_select ".exam-solution", 6
    assert_select ".exam-sheet .tr, .tr-toggle", 0
    assert_select "#exam-a1 li[data-right]", 1
    assert_select "#exam-a1 li[data-right]", /b\).*Risposta giusta/m
    assert_select "#exam-a2 li[data-right]", /Falso.*Risposta giusta/m
    assert_select "#exam-b1 .exam-solution" do
      assert_select ".exam-written ol li", 3
      assert_select "[data-exam-figure]", 1
      assert_select ".exam-rubric li", /\A20 punti\s*Passaggi giusti/
      assert_select ".exam-topics a[href='/topics/#{TOPIC}']", TOPIC_TITLE
    end
    assert_select "#exam-b2 .exam-solution table td", "12"
    assert_equal [ "Spiegazione passo per passo", "Come si scrive sul foglio", "Come si danno i punti", "Argomenti da ripassare" ],
                 css_select("#exam-b1 .exam-solution > details[open] > summary").map { |summary| summary.text.strip }
    assert_select ".exam-index a", 6
    assert_select ".exam-index a[href='#exam-b2'] strong", "B2"
    assert_select "#exam-a2 details.exam-explain[open]" do
      assert_select "summary h4", "Spiegazione passo per passo"
      assert_select "h5", "Che cosa ti serve ricordare"
      assert_select ".explain-recall li", 2
      assert_select "section.explain-part .example-step", 2
      assert_select ".example-step:first-child .work-line", [ "2x = 0", "x = 0 : 2", "x = 0" ].size
      assert_select ".example-result", /La frase è falsa/
      assert_select ".callout-warning", /niente soluzione/
    end
    assert_select "#exam-finish, #exam-times, .exam-lines", 0
    assert_no_match(/#{EXAM_NOTES}/, response.body)
    assert_equal before, [ PracticeEvent, LessonEvent, PracticeServe, Decision ].map(&:count), "nothing counts anywhere else"
    assert_equal 1, AppEvent.where(kind: "exam_finished", student: @official).count
  end

  test "an explanation in several parts: each has its letter, its title or both, and the item is written over its first part" do
    build_exam_world
    steps = [ { "do_it" => "Scrivo il conto.", "work_it" => "$12 : 3 = 4$\n\n- [[code:  x = 1]]\n- fine" } ]
    approve_exam!(revise_exam!(MATH) do |body|
      body["parts"][1]["questions"][1]["explain"]["parts"] = [ { "title_it" => "Il piano" }, { "label" => "a" }, { "label" => "b" }, { "label" => "b", "title_it" => "La risposta" } ].map { |part| part.merge("steps" => steps, "result_it" => "Fatto.") }
    end)
    finish_paper(OFFICIAL, MATH)
    assert_equal [ "Il piano", "Punto a", "Punto b", "Punto b: La risposta" ], css_select("#exam-b2 details.explain-part[open] > summary h5").map(&:text)
    assert_equal [ 0, 1, 1, 0 ], css_select("#exam-b2 .explain-part").map { |part| part.css(".explain-item").size }
    assert_select "#exam-b2 .explain-part:first-of-type .work-line", 3
    assert_equal "  x = 1", css_select("#exam-b2 .work-code code").first.text
  end

  test "his switches go to the sheet: the voice, «Più lento» and less movement; a guest's or the teacher's page has none" do
    build_exam_world
    Diagnosis::Preferences.record(@official, listen: false, slower: true, reduce_motion: true)
    open_paper(OFFICIAL, MATH)
    assert_select ".exam-sheet[data-motion=reduced]"
    assert_equal({ "listen" => false, "slower" => true, "url" => "/diagnosis/preferences" }, sheet_voice.except("clips"))
    page(TEACHER, "/teacher/exams/#{MATH}")
    assert_nil JSON.parse(css_select("script.exam-draws").first.text)["voice"]
    assert_select ".exam-explain[open], .exam-index, .exam-fold:not([open])", 0
    assert_select ".exam-explain", 6
  end

  def sheet_voice = JSON.parse(css_select("script.exam-draws").first.text)["voice"]

  test "the page knows which clips are there; before the end it does not say which are missing" do
    build_exam_world
    Dir.mktmpdir do |dir|
      with_env("BANCO_SPEECH_CLIPS_DIR" => dir) do
        open_paper(OFFICIAL, MATH)
        assert_equal false, sheet_voice["clips"], "not heard yet"
        speak_exam!(@papers[MATH], texts: [ "Uno.", "Due." ])
        page(OFFICIAL, "/exams/#{MATH}")
        assert_equal true, sheet_voice["clips"]
        speak_exam!(@papers[MATH], texts: [ "Uno.", "Tre." ], missing: [ "Tre." ])
        page(OFFICIAL, "/exams/#{MATH}")
        assert_equal false, sheet_voice["clips"]
        finish_paper(OFFICIAL, MATH)
        assert_equal [ Speech::Key.for(Speech::Voices.voice_for("it", 1), "Tre.").first(12) ], sheet_voice["clips"]
      end
    end
  end

  test "a question has one name in the index, for a screen reader, for the voice and in a comment" do
    build_exam_world
    finish_paper(OFFICIAL, MATH)
    names = css_select(".exam-index a strong").map { |node| "Domanda #{node.text}" }
    assert_equal names, names.uniq
    assert_equal names, css_select(".exam-question").map { |node| node["aria-label"] }
    assert_equal names, css_select(".exam-question").map { |node| node["data-comment-label"] }
    assert_equal names, css_select(".exam-ask").map { |node| node["data-speak-name"] }
  end

  # ---- a login or a page that expired during the paper ----

  # The forms with their tokens, as in production.
  def with_forgery_protection
    saved = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection = saved
  end

  test "«Ho finito» after the login came back in a new session: the link opens the question, its form finishes" do
    build_exam_world
    with_forgery_protection do
      open_paper(OFFICIAL, MATH)
      reset! # a new session: nothing of the old cookies
      page(OFFICIAL, "/exams/#{MATH}/finish")
      assert_response :success
      assert_equal "no-store", response.headers["Cache-Control"]
      assert_select "h1", "Hai finito la prova?"
      assert_select "a#exam-finish-no[href='/exams/#{MATH}']"
      assert_select ".exam-sheet, .exam-solution", 0
      assert_nothing_given_away(@papers[MATH], "the question")
      assert_no_difference(-> { AppEvent.where(kind: "exam_finished").count }) { page(OFFICIAL, "/exams/#{MATH}/finish") }
      press(OFFICIAL, "/exams/#{MATH}/finish")
      assert_redirected_to "/exams/#{MATH}"
      page(OFFICIAL, "/exams/#{MATH}")
      assert_select ".exam-solution", 6
      page(OFFICIAL, "/exams/#{MATH}/finish") # over: back to the paper
      assert_redirected_to "/exams/#{MATH}"
    end
  end

  test "the address of «Comincia», where a login comes back to, is the paper; «Ho finito» of a paper to do too" do
    build_exam_world
    %w[start finish].each do |step|
      page(OFFICIAL, "/exams/#{MATH}/#{step}")
      assert_response :see_other
      assert_redirected_to "/exams/#{MATH}"
      page(TEACHER, "#{PREVIEW}/exams/#{MATH}/#{step}")
      assert_redirected_to "#{PREVIEW}/exams/#{MATH}"
    end
    assert_equal 0, AppEvent.where(kind: %w[exam_started exam_finished]).count
  end

  test "a form without a good token is asked again on a fresh page, for him and in the preview" do
    build_exam_world
    with_forgery_protection do
      { OFFICIAL => "", TEACHER => PREVIEW }.each do |headers, root|
        paper = "#{root}/exams/#{MATH}"
        on(:web, "#{paper}/start", method: :post, headers: headers, remote_addr: EDGE)
        assert_response :see_other
        2.times { page(headers, URI(response.location).request_uri) }
        assert_select "#exam-again", /Premi ancora una volta/
        press(headers, "#{paper}/start")
        on(:web, "#{paper}/finish", method: :post, headers: headers, params: { authenticity_token: "old" }, remote_addr: EDGE)
        assert_response :see_other
        page(headers, URI(response.location).request_uri)
        assert_select "#exam-again", /Premi ancora una volta/
        press(headers, "#{paper}/finish")
        page(headers, paper)
        assert_select "#exam-page[data-state=finished]"
      end
      on(:web, "/exams/#{MATH}/finish", method: :post, headers: GUEST, remote_addr: EDGE)
      page(GUEST, URI(response.location).request_uri)
      assert_response :forbidden
    end
  end

  test "the browser may follow a form of these pages to the login portal, and no other page's" do
    build_exam_world
    with_env("BANCO_AUTH_URL" => "https://auth.example.test/login") do
      page(OFFICIAL, "/exams/#{MATH}")
      assert_match(/form-action 'self' https:\/\/auth\.example\.test(;|\z)/, response.headers["Content-Security-Policy"])
      page(OFFICIAL, "/subjects/math")
      assert_match(/form-action 'self'(;|\z)/, response.headers["Content-Security-Policy"])
    end
  end

  test "the dates in Italian: the 8th and the 11th take the elided article" do
    build_exam_world
    travel_to(Time.zone.local(2027, 1, 8, 9, 5)) { finish_paper(OFFICIAL, MATH) }
    travel_to Time.zone.local(2027, 1, 20, 9, 0) do
      page(OFFICIAL, "/exams/#{MATH}")
      assert_select "#exam-done", /Hai finito l'8 gennaio alle 09:05/
      page(OFFICIAL, "/subjects/math")
      assert_select "li[data-exam='#{MATH}'] .pill", "Finita: 8 gennaio"
    end
  end

  test "a new approval does not change the sheet he has begun" do
    build_exam_world
    open_paper(OFFICIAL, MATH)
    approve_exam!(revise_exam!(MATH) { |body| body["parts"][0]["questions"][0]["text_it"] = "Quanto vale $4 - 9$?" })
    page(OFFICIAL, "/exams/#{MATH}")
    assert_select "#exam-a1 .math", "3 - 5"
    page(TRIAL, "/exams/#{MATH}")
    press(TRIAL, "/exams/#{MATH}/start")
    page(TRIAL, "/exams/#{MATH}")
    assert_select "#exam-a1 .math", "4 - 9"
  end

  test "who sees what: a trial student the drafts, said so; a paper that is not there is the designed 404; guests and the teacher none" do
    build_exam_world
    page(TRIAL, "/subjects/math")
    assert_select "#exams-section li[data-exam]", 2
    page(TRIAL, "/exams/#{DRAFT_KEY}")
    assert_select "#draft-notice"
    page(OFFICIAL, "/exams/#{DRAFT_KEY}")
    assert_response :not_found
    assert_select "nav.student-menu"
    press(OFFICIAL, "/exams/#{DRAFT_KEY}/start")
    assert_response :not_found
    [ GUEST, TEACHER ].each do |headers|
      page(headers, "/exams/#{MATH}")
      assert_response :forbidden
    end
  end

  test "the preview walks a paper in the session, writes nothing, gives nothing away before its end, and «Ricomincia da capo» forgets it" do
    build_exam_world
    counts = -> { [ AppEvent, LessonEvent, PracticeEvent, Comment ].map(&:count) }
    before = counts.call
    page(TEACHER, "#{PREVIEW}/subjects/math")
    assert_select "#exams-section a[href='#{PREVIEW}/exams/#{MATH}']"
    [ MATH, ENGLISH ].each do |key|
      page(TEACHER, "#{PREVIEW}/exams/#{key}")
      assert_select "#exam-preview-note"
      assert_nothing_given_away(@papers[key], "preview, todo")
      open_paper(TEACHER, key, root: PREVIEW)
      assert_select "#exam-page[data-state=started]"
      assert_nothing_given_away(@papers[key], "preview, started")
      page(TEACHER, "#{PREVIEW}/exams/#{key}/finish")
      assert_nothing_given_away(@papers[key], "preview, the question")
      press(TEACHER, "#{PREVIEW}/exams/#{key}/finish")
      assert_redirected_to "#{PREVIEW}/exams/#{key}"
      page(TEACHER, "#{PREVIEW}/exams/#{key}")
      assert_select ".exam-solution"
    end
    assert_select ".exam-topics a[href^='#{PREVIEW}/topics/']"
    assert_equal before, counts.call
    page(OFFICIAL, "/exams/#{MATH}")
    assert_select "#exam-page[data-state=todo]"
    page(TEACHER, "#{PREVIEW}/exams/#{MATH}")
    press(TEACHER, "#{PREVIEW}/reset")
    page(TEACHER, "#{PREVIEW}/exams/#{MATH}")
    assert_select "#exam-page[data-state=todo]"
  end

  test "changing the view of the preview forgets the papers begun in the other one" do
    build_exam_world
    page(TEACHER, PREVIEW)
    on(:web, "#{PREVIEW}/view", method: :post, headers: TEACHER, params: { view: "drafts" }, remote_addr: EDGE)
    open_paper(TEACHER, MATH, root: PREVIEW)
    assert_select "#exam-page[data-state=started]"
    on(:web, "#{PREVIEW}/view", method: :post, headers: TEACHER, params: { view: "drafts" }, remote_addr: EDGE)
    page(TEACHER, "#{PREVIEW}/exams/#{MATH}")
    assert_select "#exam-page[data-state=started]", 1, "the same view keeps them"
    on(:web, "#{PREVIEW}/view", method: :post, headers: TEACHER, params: { view: "official" }, remote_addr: EDGE)
    page(TEACHER, "#{PREVIEW}/exams/#{MATH}")
    assert_select "#exam-page[data-state=todo]"
  end

  test "the interface in English: the page is English, the sheet keeps the language of the paper" do
    build_exam_world
    Diagnosis::Preferences.record(@official, language: "en")
    page(OFFICIAL, "/subjects/math")
    assert_select "#exams-title", "Exam papers"
    page(OFFICIAL, "/exams/#{MATH}")
    assert_select "#exam-begin", "Start"
    finish_paper(OFFICIAL, MATH)
    assert_select ".exam-sheet[lang=it] .exam-kind", "Prova d'esame"
    assert_select "#exam-a2 .exam-options li", /Falso.*Right answer/m
    assert_select "#exam-b1 .exam-solution[lang=en] h4", "How the points are given"
    assert_no_match(/translation missing/i, response.body)
  end

  test "a comment on a paper is filed under its page, and its list goes back to it" do
    build_exam_world
    page(OFFICIAL, "/exams/#{MATH}")
    token = css_select("meta[name=csrf-token]").first&.[]("content")
    on(:web, "/comments", method: :post, remote_addr: EDGE, headers: OFFICIAL.merge("Content-Type" => "application/json", "Accept" => "application/json", "X-CSRF-Token" => token.to_s),
                          params: { client_comment_id: SecureRandom.uuid, reason: "other", text_it: "Prova.", page_path: "/exams/#{MATH}", anchor: "exam/part:B/exam_question:B2" }.to_json)
    assert_response :success
    comment = Comment.last
    assert_equal [ "exam", @subject.id ], [ comment.page_kind, comment.subject_id ]
    page(OFFICIAL, "/comments/#{comment.id}")
    assert_response :success
    assert_select "a[href='/exams/#{MATH}#exam-b2']"
    assert_equal "/teacher/exams/#{MATH}#exam-b2", Comments::Place.new(comment).link
  end

  test "«Novità» tells him of the papers only once he has one to open" do
    build_exam_world(approve: false)
    page(OFFICIAL, "/novita")
    assert_select "li[data-entry='exam-papers']", 0
    approve_exam!(@papers[MATH])
    page(OFFICIAL, "/novita")
    assert_select "li[data-entry='exam-papers'] a[href='/subjects']"
    assert_select "li[data-entry=games]", 0
  end
end
