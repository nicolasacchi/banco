module Teacher
  # The teacher's first page as a dashboard (D-242): "Da fare adesso", the teacher's pending actions across all
  # subjects with the most blocking first, and one row per subject. It reads Teacher::Home (the same numbers as
  # the pages behind it) and adds nothing of its own to the business rules. Read-only.
  class Dashboard
    # One line of "Da fare adesso". kind is the locale key under teacher.dashboard.todo; subject is nil for
    # the lines about the whole system. extra: the "di cui M con un parere chiaro" count and the link to the bulk section.
    Todo = Data.define(:kind, :subject, :count, :href, :extra, :extra_href, :reason) do
      # The line in words, for the page and for the API.
      def text_it
        case kind
        when :release
          return I18n.t("teacher.dashboard.todo.release_ready") if reason.empty?

          I18n.t("teacher.dashboard.todo.release", missing: reason.map { |m| I18n.t("teacher.dashboard.missing.#{m}") }.to_sentence(two_words_connector: " e ", last_word_connector: " e "))
        when :test_blocked then I18n.t("teacher.dashboard.todo.test_blocked", reason: reason)
        when :jobs, :backup then reason
        else count ? I18n.t("teacher.dashboard.todo.#{kind}", count: count) : I18n.t("teacher.dashboard.todo.#{kind}")
        end
      end
    end
    # What one student did in one subject: the diagnosis line (official student only), the last activity, the
    # skills the student practised.
    StudentCell = Data.define(:student, :diagnosis, :last_at, :practised)
    Release = Data.define(:approved, :total, :consent, :warmup, :open)

    # Seconds between two polls of the open page; the test sets it short.
    def self.poll_seconds = ENV.fetch("BANCO_DASHBOARD_POLL", "20").to_i.clamp(1, 600)
    # Polls that find nothing before the page backs off to 60 s (a test raises it so a slow browser never gets there).
    def self.slow_after = ENV.fetch("BANCO_DASHBOARD_SLOW_AFTER", "10").to_i.clamp(1, 100_000)

    attr_reader :home, :student

    def initialize(student: Student.official)
      @student = student
      @home = Home.new(student: student)
    end

    def rows = home.rows

    def students = @students ||= Student.real

    def release
      @release ||= begin
        subjects = Subject.with_entry_test.order(:position).to_a
        official = Student.official
        Release.new(subjects.count { |s| SubjectStage.approved_graph(s) && SubjectStage.approved_blueprint(s) }, subjects.size,
                    home.consent_recorded?, !official.nil? && Diagnosis::Warmup.complete?(official), home.released?)
      end
    end

    # The pending actions, most blocking first: findings, graphs, tests ready, tests blocked, topics, exam papers, corrections, texts, contests, comments, the
    # system's lines (failed jobs, a late backup), release.
    def todos
      @todos ||= [ findings, graphs, tests_ready, tests_blocked, topics, exams, corrections, writings, contested, comments, system_lines, release_line ].flatten
    end

    # The numbers of what waits, for the strip above the list: findings to decide, answers to correct, topics and exam papers to approve, comments without an answer (of every
    # student, as the inbox), open contests, texts.
    Counts = Data.define(:findings, :corrections, :topics, :exams, :comments, :contests, :writings)

    def counts
      @counts ||= Counts.new(rows.sum { |r| r.waiting.to_h[:findings].to_i }, home.corrections, rows.sum { |r| r.course&.awaiting.to_i }, exam_papers.values.sum,
                             waiting_comments, contests, writing_board.count)
    end

    # What the student sent to the teacher with «Per me va bene così» and she has not settled, however old (Teacher::Contests, D-433). The page behind it is
    # «Contestazioni».
    def contests = @contests ||= student ? Contests.new(student: student).open_count : 0

    # The cell of one student in one subject (D-217 student list).
    def cell(student, subject)
      cells[student.id].fetch(subject.id)
    end

    private

    def findings
      rows.filter_map do |r|
        n = r.waiting.to_h[:findings].to_i
        next unless n.positive?

        test = r.has_blueprint
        Todo.new(:findings, r.subject, n, test ? href(:teacher_test_path, r, "#open-findings") : nil,
                 r.clear.positive? ? r.clear : nil, r.clear.positive? ? href(:teacher_test_path, r, "#follow-opinions-form") : nil, nil)
      end
    end

    def graphs = rows.select { |r| r.waiting.to_h.key?(:graph_to_approve) }.map { |r| Todo.new(:graph, r.subject, nil, href(:teacher_graph_path, r), nil, nil, nil) }

    def tests_ready = rows.select { |r| r.waiting.to_h.key?(:test_to_approve) }.map { |r| Todo.new(:test_ready, r.subject, nil, href(:teacher_test_path, r), nil, nil, nil) }

    def tests_blocked = rows.select(&:blocked).map { |r| Todo.new(:test_blocked, r.subject, nil, href(:teacher_test_path, r), nil, nil, r.blocked) }

    def topics
      rows.select { |r| r.course&.awaiting.to_i.positive? }.map { |r| Todo.new(:topics, r.subject, r.course.awaiting, href(:teacher_course_path, r, "?only=ready"), nil, nil, nil) }
    end

    # The exam papers whose latest revision has a review that counts and no blocker, and is not approved (D-438), one line for each subject.
    def exams = exam_papers.map { |subject, n| Todo.new(:exams, subject, n, "#{with_student("/teacher/exams")}#exams-#{subject.key}", nil, nil, nil) }

    # {Subject => papers that wait for her}, in the order of the subjects.
    def exam_papers = @exam_papers ||= ExamBoard.new(student: nil, facts: false).by_subject.transform_values { |papers| papers.count(&:waiting?) }.select { |_, n| n.positive? }

    def corrections
      home.corrections_by_subject.sort_by { |s, _| s.position.to_i }.map { |s, n| Todo.new(:corrections, s, n, with_student("/teacher/corrections"), nil, nil, nil) }
    end

    # The texts the student wrote himself that wait for her correction (D-407), one line for each subject.
    def writings
      writing_board.pending_by_subject.sort_by { |s, _| s.position.to_i }.map { |s, n| Todo.new(:writings, s, n, with_student("/teacher/writings"), nil, nil, nil) }
    end

    def contested = contests.zero? ? [] : [ Todo.new(:contests, nil, contests, "#{with_student("/teacher/grading")}#open-contests", nil, nil, nil) ]

    def comments = waiting_comments.zero? ? [] : [ Todo.new(:comments, nil, waiting_comments, "/teacher/comments#comment-due", nil, nil, nil) ]

    # The comments where the student has the last word (Comment#waiting_for_teacher?): one she only marked as read still waits.
    def waiting_comments = @waiting_comments ||= Comments::Inbox.counts.values_at("sent", "read").sum

    def writing_board = @writing_board ||= Writings::Board.new(student: student)

    # What the operator should look at on the installation (D-369): jobs that failed for good in the last 24 hours, and a backup that is late or
    # missing. Each line is made only when there is something to say, and its Italian text is in `reason`. Nothing of it reaches the student.
    def system_lines
      [ jobs_line, backup_line ].compact
    end

    def jobs_line
      failed = Health.jobs.dig(:failed_24h, :by_class) or return nil
      return nil if failed.empty?

      classes = failed.map { |name, n| "#{name} (#{n})" }.to_sentence(two_words_connector: " e ", last_word_connector: " e ")
      Todo.new(:jobs, nil, failed.values.sum, nil, nil, nil, I18n.t("teacher.dashboard.todo.jobs", count: failed.values.sum, classes: classes))
    end

    def backup_line
      backup = Health.backup
      return nil unless backup.is_a?(Hash) && backup[:status] != "ok"

      text = backup[:age_hours] ? I18n.t("teacher.dashboard.todo.backup_stale", hours: backup[:age_hours].floor) : I18n.t("teacher.dashboard.todo.backup_missing")
      Todo.new(:backup, nil, nil, nil, nil, nil, text)
    end

    # Only when it is the teacher's turn: every subject is approved and the diagnosis is not open yet.
    def release_line
      return [] if release.open || release.approved < release.total || release.total.zero?

      [ Todo.new(:release, nil, nil, "#release-state", nil, nil, release_missing) ]
    end

    def release_missing = [ (:consent unless release.consent) ].compact

    def href(helper, row, anchor = "")
      Rails.application.routes.url_helpers.public_send(helper, key: row.subject.key) + anchor
    end

    def with_student(path) = student && !student.official? ? "#{path}?#{{ student: student.key }.to_query}" : path

    # {student id => {subject id => StudentCell}}, a few grouped queries per student.
    def subject_ids = @subject_ids ||= Subject.pluck(:id)

    def cells
      @cells ||= students.to_h do |s|
        diagnosis = s.official? ? diagnosis_lines(s) : {}
        last = last_activity(s)
        practised = PracticeServe.where(student: s).joins(TopicRevision.joined_to("practice_serves")).group("lessons.subject_id").distinct.count(:skill_key)
        [ s.id, subject_ids.to_h { |id| [ id, StudentCell.new(s, diagnosis[id], last[id], practised[id].to_i) ] } ]
      end
    end

    def diagnosis_lines(student)
      Diagnosis::Availability.for(student).to_h { |r| [ r.subject.id, I18n.t(r.label_key, **r.label_args) ] }
    end

    def last_activity(student)
      found = []
      found << DiagnosisEvent.joins(:diagnosis_run).where(diagnosis_runs: { student_id: student.id }).group("diagnosis_runs.subject_id").maximum(:at)
      found << PracticeServe.where(student: student).joins(TopicRevision.joined_to("practice_serves")).group("lessons.subject_id").maximum(:created_at)
      found << PracticeAttempt.where(student: student).joins(:practice_serve).joins(TopicRevision.joined_to("practice_serves")).group("lessons.subject_id").maximum(:answered_at)
      found.each_with_object({}) do |h, out|
        h.each do |subject_id, at|
          at = Time.zone.parse(at.to_s) unless at.respond_to?(:utc)
          out[subject_id] = at if at && (out[subject_id].nil? || at > out[subject_id])
        end
      end
    end
  end
end
