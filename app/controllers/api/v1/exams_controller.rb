module Api
  module V1
    # The exam papers (D-436): list a subject's papers, open one, submit a revision (banco.exam/1), read its state with the reviews. Everything is checked at
    # the submit (Validation::ExamChecks); a job then draws the paper in Chrome (its pictures, its voices, D-437), which gates nothing. Nothing here approves anything: the author stops at awaiting_teacher.
    class ExamsController < Api::BaseController
      include SubjectScoped

      MAX_BODY = 1024 * 1024

      before_action :load_subject, only: :index
      before_action :load_revision, only: %i[status shots shot]

      # GET /api/v1/subjects/:subject/exams
      def index
        approved = Exams::Approvals.ids
        rows = Exam.where(subject: @subject).includes(revisions: :reviews).order(:key).filter_map do |exam|
          latest = exam.latest_revision or next
          { exam: exam.key, title_it: latest.body["title_it"], origin: latest.body["origin"], minutes: latest.body["minutes"], latest_revision_id: latest.id, seq: latest.seq,
            stage: Exams::Stage.of(latest), approved_revision_id: approved[exam.key], reviews: latest.reviews.size, findings: tally(latest.reviews) }
        end
        render json: { subject: @subject.key, rows: rows }
      end

      # GET /api/v1/exams/:key: the latest revision whole, or what a new paper starts from. `topics` are the keys a question may send back to.
      def open
        key = params[:key].to_s
        subject = subject_of(key)
        return refuse("E-NOT-FOUND", "subject", "no subject #{key.split('.', 2).first.inspect}", "banco status", 404) unless subject

        latest = Exam.find_by(key: key)&.latest_revision
        render json: { exam: key, subject: subject.key, exists: !latest.nil?, latest: latest && { revision_id: latest.id, seq: latest.seq, stage: Exams::Stage.of(latest) },
                       body: latest ? latest.body : skeleton(key, subject.key), topics: topics(subject), brief: brief_row("exam"),
                       next: "write the paper (banco brief show exam), then banco exam submit FILE#{" --base #{latest.id}" if latest} --dry-run" }
      end

      # GET /api/v1/exam-revisions/:revision
      def status
        revision = @revision
        stage = Exams::Stage.of(revision)
        reviews = revision.reviews.includes(agent_session: :corrections).sort_by(&:id)
        render json: { revision_id: revision.id, exam: revision.exam.key, seq: revision.seq, stage: stage, rules_version: revision.rules_version, warnings: revision.warnings,
                       reviews: reviews.map { |r| { id: r.id, session_id: r.agent_session_id, model: r.agent_session.model, independent: r.independent?, findings: r.findings } },
                       gate_reasons: Exams::Gate.mechanical(revision).reasons, render: ExamRender.summary(revision), next: next_step(stage, revision) }
      end

      # GET /api/v1/exam-revisions/:revision/shots: the pictures of the solved sheet (D-437), in pieces, at 390 px and on a desktop.
      def shots
        row = ExamRender.verdict_for(@revision)
        return refuse("E-NOT-FOUND", "shots", "revision #{@revision.id} has not been drawn yet", "banco exam status #{@revision.id}", 404) unless row

        shots = row.shots.map { |s| s.merge("available" => LessonShots.exist?(s["sha256"]), "path" => "/api/v1/exam-revisions/#{@revision.id}/shots/#{s['sha256']}") }
        render json: { revision_id: @revision.id, exam: @revision.exam.key, status: row.status, errors: row.errors_list, shots: shots }
      end

      # GET /api/v1/exam-revisions/:revision/shots/:sha
      def shot
        known = ExamRender.where(exam_revision_id: @revision.id).any? { |r| r.shots.any? { |s| s["sha256"] == params[:sha] } }
        bytes = LessonShots.read(params[:sha]) if known
        return refuse("E-NOT-FOUND", "sha", known ? "the image was removed by the purge" : "revision #{@revision.id} has no such image", "banco exam shots #{@revision.id} --dir DIR", 404) unless bytes

        send_data bytes, type: "image/webp", disposition: "inline"
      end

      # POST /api/v1/exams/submit {base, exam}
      def submit
        return refuse("E-TOO-LARGE", "body", "the request is over #{MAX_BODY / 1024} KB", "shorten the paper", 413) if request.raw_post.bytesize > MAX_BODY

        body = parse_json_body or return
        doc = body["exam"]
        return refuse("E-FILES", "exam", "send the paper as {exam: {...}, base: REV}", "banco exam submit FILE", 422) unless doc.is_a?(Hash)

        key = doc["key"].to_s
        return refuse("E-FILES", "key", "the key of a paper is SUBJECT.prova-N, for example math.prova-1", "banco exam submit FILE", 422) unless key.match?(Exam::KEY)

        subject = subject_of(key)
        return refuse("E-NOT-FOUND", "key", "no subject #{key.split('.', 2).first.inspect}", "banco status", 404) unless subject

        findings = Validation::ExamChecks.call(doc, subject: subject)
        return if refuse_findings(findings, "fix the paper and run banco exam submit FILE --dry-run again", dry_run: dry_run?)

        author = require_session("author") or return
        exam = Exam.find_by(key: key)
        if (same = Exams::Submit.replay_of(exam, doc))
          RenderExamRevisionJob.perform_later(same.id) unless dry_run? # it draws only what was not heard yet, and goes on with the clips that are missing
          return render json: { exam: key, revision_id: same.id, seq: same.seq, replayed: true, warnings: same.warnings }
        end
        return unless base_ok?(body["base"], exam&.latest_revision, key)

        warnings = findings.warnings.map(&:to_h)
        return render json: { dry_run: true, status: "passed", codes: [], warnings: warnings } if dry_run?

        store(doc, key, subject, exam&.latest_revision, warnings, author)
      end

      private

      def load_revision
        @revision = ExamRevision.find_by(id: params[:revision])
        refuse("E-NOT-FOUND", "revision", "no exam revision #{params[:revision].to_s.first(20).inspect}", "banco exams list --subject KEY", 404) unless @revision
      end

      def subject_of(key) = Subject.find_by(key: key.split(".", 2).first)

      def tally(reviews) = reviews.flat_map(&:findings).map { |f| f["severity"] }.tally

      def topics(subject)
        (Course::State.latest(subject)&.body || { "topics" => [] })["topics"].map { |topic| topic.slice("key", "kind", "title_it") }
      end

      def skeleton(key, subject)
        lang = Lessons::Lang.target(subject)
        { "schema" => "banco.exam/1", "key" => key, "subject" => subject, "title_it" => "", "origin" => "written", "scope_it" => "", "minutes" => 90, "tools_it" => [],
          **(lang ? { "lang" => lang } : {}), "parts" => [], "teacher_notes_it" => "" }
      end

      def next_step(stage, revision)
        case stage
        when "superseded" then "banco exam status #{revision.exam.latest_revision.id}"
        when "in_review" then "stop here until another session on another model reviews it: banco exam-review open #{revision.id} --blind"
        when "changes_needed" then "fix the paper and submit a new revision: banco exam submit FILE --base #{revision.id}"
        when "awaiting_teacher" then "stop here: the teacher reads the paper and approves it"
        else "nothing to do: the student has this revision"
        end
      end

      def base_ok?(base, latest, key)
        if latest
          return true if base.to_s == latest.id.to_s

          refuse("E-STALE-BASE", "base", "the base is revision #{base.inspect}; the latest of #{key} is #{latest.id}", "banco exam open #{key}", 409)
          return false
        end
        return true if base.nil?

        refuse("E-NOT-FOUND", "base", "the paper #{key} has no revision #{base}", "banco exam submit FILE (a new paper has no base)", 404)
        false
      end

      def store(doc, key, subject, base, warnings, author)
        revision, replayed = Exams::Submit.store(body: doc, subject: subject, base: base, warnings: warnings, author: author)
        return refuse("E-STALE-BASE", "base", "another revision of #{key} was stored at the same time", "banco exam open #{key}", 409) if revision.nil?

        RenderExamRevisionJob.perform_later(revision.id)
        render json: { exam: key, revision_id: revision.id, seq: revision.seq, replayed: replayed, warnings: revision.warnings, next: next_step("in_review", revision) },
               status: replayed ? :ok : :created
      end
    end
  end
end
