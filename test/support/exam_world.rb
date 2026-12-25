require_relative "student_course_world"

# «Prove d'esame» (D-436) on top of StudentCourseWorld (math, with its topic): `build_exam_world` adds the subject english with a released course of one
# topic, and three papers from test/fixtures/exams: math.prova-1 (approved), math.prova-2 (a draft, the same sheet under another title), english.prova-1
# (approved, bilingual). `subjects:` with "italian" adds that subject and italian.prova-1 (a poem). Everything is invented but the poem.
#
#   build_exam_world                                   # @papers => {key => ExamRevision}
#   build_exam_world(subjects: %w[math italian english], approve: false)
#   revise_exam!("math.prova-1") { |body| body["title_it"] = "Prova 1, seconda versione" }   # a new revision, not approved
#   review_exam!(revision, findings: [...]); view_exam!(revision); approve_exam!(revision)    # rows, without the gate
module ExamWorld
  include StudentCourseWorld

  EXAM_FIXTURES = Rails.root.join("test/fixtures/exams")
  DRAFT_KEY = "math.prova-2".freeze
  # Strings of the fixtures that only the solutions, the rubrics or the teacher's notes hold.
  EXAM_SECRETS = { "math" => [ "Porto $-7$ a destra", "Verifica scritta.", "Torno al numero di partenza" ], "italian" => [ "Il campo e la nebbia.", "aspettavo mio zio", "Faccio la scaletta" ],
                   "english" => [ "terza persona", "Emma vive a Bath", "Hi Sam", "Chi cammina non va in macchina" ] }.freeze
  EXAM_NOTES = "Nota per il docente".freeze

  def exam_body(key) = JSON.parse(File.read(EXAM_FIXTURES.join("#{key}.json")))

  def build_exam_world(subjects: %w[math english], approve: true, release: true)
    build_student_world(release: release)
    (subjects - [ "math" ]).each { |subject| exam_course!(subject, release: release) }
    @papers = subjects.to_h { |subject| [ "#{subject}.prova-1", store_exam!(exam_body("#{subject}.prova-1")) ] }
    @papers.each_value { |revision| review_exam!(revision) }
    @papers.each_value { |revision| approve_exam!(revision) } if approve
    @papers[DRAFT_KEY] = store_exam!(exam_body("math.prova-1").merge("key" => DRAFT_KEY, "title_it" => "Prova 2: ancora equazioni")) if subjects.include?("math")
    @papers
  end

  # A second subject with a course of one topic, ripasso.SUBJECT.demo, approved and (release:) open. @subject stays math.
  def exam_course!(key, release: true)
    math = @subject
    @subject = Subject.create!(key: key, name_it: { "english" => "Inglese", "italian" => "Italiano" }.fetch(key, key.humanize), position: Subject.maximum(:position) + 1)
    graph = JSON.parse(JSON.generate(ValidationFixtures::GRAPH).gsub("math", key))
    SkillGraphRevision.create!(subject: @subject, seq: 1, body_json: JSON.generate(graph))
    skill = SKILL.sub("math", key)
    topic_key = "ripasso.#{key}.demo"
    course = build_course_map(skills: [], topics: [ { key: topic_key, kind: "ripasso", title_it: "Ripasso di prova", skills: [ skill ], minutes: 30, term: 1, after: [] } ])
    lesson = Lesson.create!(subject: @subject, key: topic_key, kind: "ripasso")
    body = JSON.generate(lesson_body.stringify_keys.merge("key" => topic_key, "subject" => key, "title_it" => "Ripasso di prova", "skills" => [ skill ]))
    lesson_revision = LessonRevision.create!(lesson: lesson, seq: 1, source_md: "---\n", source_sha256: Digest::SHA256.hexdigest(topic_key), rules_version: Validation::Rules.version.to_s, warnings_json: "[]", body_json: body)
    items = Array.new(2) { |i| make_practice_item("#{key.tr('_', '-')}-demo-#{i + 1}", skill, instances: 12) }
    approve_topic!(make_topic(lesson_revision, { skill => items }, course: course))
    release_course!(course) if release
  ensure
    @subject = math
  end

  def exam_author = @exam_author ||= AgentSession.create!(label: "exam-author", role: "author", agent: "claude-code", model: "claude-opus-5")
  def exam_reviewer = @exam_reviewer ||= AgentSession.create!(label: "exam-reviewer", role: "reviewer", agent: "omp", model: "gpt-5.2")

  # A revision of the paper the body names, on top of its latest one.
  def store_exam!(body, author: exam_author)
    subject = Subject.find_by!(key: body["subject"])
    Exams::Submit.store(body: body, subject: subject, base: Exam.find_by(key: body["key"])&.latest_revision, author: author).first
  end

  def revise_exam!(key, author: exam_author)
    body = JSON.parse(Exam.find_by!(key: key).latest_revision.body_json)
    yield body
    store_exam!(body, author: author)
  end

  def review_exam!(revision, findings: [], session: exam_reviewer)
    answers = revision.body["parts"].flat_map { |part| part["questions"] }.to_h { |q| [ q["id"], q["answer"].nil? ? "La mia risposta." : q["answer"].to_s ] }
    ExamReview.create!(exam_revision: revision, agent_session: session, answers_json: JSON.generate(answers),
                       checklist_json: JSON.generate((1..9).map { |id| { id: id, result: "pass", evidence: "Controllato il punto #{id} del foglio." } }), findings_json: JSON.generate(findings))
  end

  # The server heard the paper say +texts+ and has their clips, but for +missing+. The caller sets BANCO_SPEECH_CLIPS_DIR.
  def speak_exam!(revision, texts: [ "Ciao." ], missing: [])
    segments = texts.map { |text| { lang: "it", text: text, voice: 1 } }
    ExamRender.create!(exam_revision: revision, status: "passed", rules_version: "16", harness_version: "h", result_json: "{}", shots_json: "[]", segments_json: JSON.generate(segments))
    (texts - missing).each { |text| Speech::Clips.put(Speech::Key.for(Speech::Voices.voice_for("it", 1), text), "clip") }
  end

  def exam_finding(severity, question: "b1", quote: "Risolvi e verifica", problem_it: "Il testo non dice quante cifre servono.", fix_it: "Scrivi quante cifre servono.")
    { severity: severity, question: question, quote: quote, problem_it: problem_it, fix_it: fix_it }
  end

  def view_exam!(revision) = Exams::Gate.record_view!(revision)

  def approve_exam!(revision)
    Decision.create!(kind: "approve_exam", subject: revision.exam.subject, payload_json: JSON.generate(exam_revision_id: revision.id, exam: revision.exam.key, seq: revision.seq),
                     request_id: SecureRandom.hex(4), teacher_login: "owner", remote_addr: "127.0.0.1")
  end
end
