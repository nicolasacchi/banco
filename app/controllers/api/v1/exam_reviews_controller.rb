module Api
  module V1
    # The review of an exam revision (D-436): one per independent session, banco.exam_review/1. The reviewer opens the paper blind first (as the student gets
    # it, without solutions), answers every question, then opens it whole and compares. Nothing here approves anything.
    class ExamReviewsController < Api::BaseController
      include SubjectScoped

      before_action :load_revision

      # GET /api/v1/exam-revisions/:revision/review[?blind=1]
      def open
        unless reader? || author_read? # D-327: a bot_read or teacher token reads without a session
          session = require_session("reviewer", item: @exam, next_step: next_session) or return
          return unless reviewer_ok?(session)
        end

        latest = @exam.latest_revision
        blind = params[:blind] == "1"
        superseded = latest.id != @revision.id
        answer = { revision_id: @revision.id, exam: @exam.key, seq: @revision.seq, superseded: superseded, blind: blind }
        answer.merge!(blind ? { paper: Exams::StudentBody.paper(@revision) } : { body: @revision.body, warnings: @revision.warnings, checklist: Review::ExamChecklist.all })
        render json: answer.merge(brief: brief_row("exam-review"), next: next_step(blind, superseded, latest))
      end

      # POST /api/v1/exam-revisions/:revision/review {review}
      def submit
        body = parse_json_body or return
        session = require_session("reviewer", item: @exam, next_step: next_session) or return
        return unless reviewer_ok?(session)

        latest = @exam.latest_revision
        return refuse("E-STALE-BASE", "revision", "revision #{@revision.id} is not the latest of #{@exam.key} (#{latest.id})", "banco exam-review open #{latest.id} --blind", 409) unless latest.id == @revision.id

        doc = body["review"]
        return refuse("E-FILES", "review", "send the review as {review: {...}}", "banco exam-review submit REV --file review.json", 422) unless doc.is_a?(Hash)
        if doc["revision"] && doc["revision"].to_s != @revision.id.to_s
          return refuse("E-FILES", "revision", "the file reviews revision #{doc['revision'].inspect}; you are submitting to revision #{@revision.id}", "banco exam-review open #{@revision.id}", 422)
        end

        findings = Review::ExamIntake.call(doc, @revision)
        return if refuse_findings(findings, "fix review.json and run banco exam-review submit #{@revision.id} --file review.json again", dry_run: dry_run?)

        counts = doc["findings"].map { |f| f["severity"] }.tally
        differences = Review::ExamIntake.differences(doc["answers"], @revision)
        return render json: { dry_run: true, status: "passed", codes: [], counts: counts, answers_not_the_key: differences } if dry_run?

        review = ExamReview.create!(exam_revision: @revision, agent_session: session, answers_json: JSON.generate(doc["answers"]), checklist_json: JSON.generate(doc["checklist"]),
                                    findings_json: JSON.generate(doc["findings"]), brief_sha256: Brief.find("exam-review")&.sha256)
        render json: { review_id: review.id, revision_id: @revision.id, counts: counts, answers_not_the_key: differences, stage: Exams::Stage.of(@revision.reload),
                       next: "stop here: the author fixes the findings, or the teacher approves the paper (banco exam status #{@revision.id})" }, status: :created
      rescue ActiveRecord::RecordNotUnique
        refuse("E-SESSION-NOT-INDEPENDENT", "X-Banco-Session", "session #{session.id} has already reviewed revision #{@revision.id}", next_session, 422)
      end

      private

      # A reviewer wrote no revision of the paper and has not reviewed this one; that it runs on another model than every author is require_session's (D-434).
      def reviewer_ok?(session)
        held = ExamSessions.new(@exam).conflicts(session.id, "reviewer")
        if held.any?
          refuse("E-SESSION-NOT-INDEPENDENT", "X-Banco-Session", "session #{session.id} already acted as #{held.join(' and ')} on #{@exam.key}: the reviewer must be another session", next_session, 422)
          return false
        end
        if @revision.reviews.exists?(agent_session_id: session.id)
          refuse("E-SESSION-NOT-INDEPENDENT", "X-Banco-Session", "session #{session.id} has already reviewed revision #{@revision.id}", next_session, 422)
          return false
        end
        true
      end

      # An author of the paper reads what the reviewer reads.
      def author_read?
        raw = request.headers["X-Banco-Session"].to_s
        session = AgentSession.find_by(id: raw) if raw.match?(AgentSession::ID)
        return false unless session&.role == "author" && (session.token_id.nil? || session.token_id == @token.id)

        ApiToken.session_roles(@token.role).include?("author") && ExamSessions.new(@exam).ids("author").include?(session.id)
      end

      def next_step(blind, superseded, latest)
        return "superseded: a review of this revision cannot be filed; run banco exam-review open #{latest.id} --blind" if superseded
        return "answer every question, write your answers down, then banco exam-review open #{@revision.id}" if blind

        "compare your answers, write banco.exam_review/1 (banco brief show exam-review) and run banco exam-review submit #{@revision.id} --file review.json"
      end

      def next_session = "banco session new --role reviewer --agent NAME --model MODEL"

      def load_revision
        @revision = ExamRevision.find_by(id: params[:revision])
        return refuse("E-NOT-FOUND", "revision", "no exam revision #{params[:revision].to_s.first(20).inspect}", "banco exams list --subject KEY", 404) unless @revision

        @exam = @revision.exam
      end
    end
  end
end
