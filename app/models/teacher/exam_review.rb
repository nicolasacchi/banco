module Teacher
  # One exam paper for the teacher (D-436): a revision with its sheet and correction (the latest, or an older one by its number: the one the student did
  # or the approved one, to correct his sheet), the latest review and what the approval still asks for.
  class ExamReview
    # question: the id of a question of the sheet, nil for the whole paper.
    Finding = Data.define(:severity, :question, :quote, :problem, :fix) do
      def severe? = severity != "minor"
    end

    attr_reader :exam, :entry, :revision

    # seq: the number of the revision to read; nil for the latest.
    def initialize(exam, student:, seq: nil)
      @exam = exam
      @entry = Teacher::ExamBoard.new(student: student, exams: Exam.where(id: exam.id)).papers.first
      @revision = entry && exam.revisions.find_by(seq: seq || entry.revision.seq) # whole: the entry has the facts of a card
    end

    def present? = !entry.nil? && !revision.nil?
    def latest? = revision.id == entry.revision.id
    def subject = exam.subject
    def body = revision.body
    def title_it = body["title_it"]
    def points = body["parts"].sum { |part| part["points"] }
    def sheet = @sheet ||= Exams::StudentBody.paper(revision)
    def solutions = @solutions ||= Exams::StudentBody.solutions(revision)

    # The other revisions worth a link: the latest, the approved one, the one the student did.
    def others = { latest: entry.revision, his: entry.his_revision, approved: entry.approved }.compact.reject { |_, other| other.id == revision.id }.to_a.uniq { |_, other| other.id }

    # The view of the preview that has this paper as it is here: the student's own, or the drafts while it is not approved or the course is closed.
    def preview_view = entry.approved_latest? && Course::State.released_revision_id(subject) ? "official" : "drafts"

    # The drawing of this revision in the server's Chrome (D-437), an aid: its pictures and how many of its clips are made; nil before it is drawn.
    def render = @render ||= ExamRender.verdict_for(revision)
    def clips = @clips ||= Speech::Plan.coverage(revision)

    def gate = @gate ||= Exams::Gate.mechanical(revision)
    def approvable? = gate.approvable && !entry.approved_latest?
    def needs_reason? = Exams::Gate.needs_reason?(revision)

    # The operator's words when the approval in force came from the console or the API without this page opened, else nil.
    def attestation
      payload = Exams::Approvals.decision(exam)&.payload
      payload["attest_it"].presence if payload && payload["attested"]
    end

    # The findings the gate reads, those of the weighed reviews (one, nearly always), the gravest first, then in the order of the sheet.
    def findings
      @findings ||= entry.weighed.flat_map(&:findings)
        .map { |f| Finding.new(f["severity"], (f["question"] if question_ids.include?(f["question"])), f["quote"], f["problem_it"], f["fix_it"]) }
        .sort_by.with_index { |f, i| [ ReviewFinding::SEVERITIES.index(f.severity), question_ids.index(f.question) || -1, i ] }
    end

    def checklist = Array(revision.latest_review&.checklist)
    def failed_checks = checklist.select { |point| point["result"] == "fail" }

    private

    # In the order of the sheet.
    def question_ids = @question_ids ||= body["parts"].flat_map { |part| part["questions"].map { |question| question["id"] } }
  end
end
