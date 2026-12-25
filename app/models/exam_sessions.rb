# Who touched an exam paper, by role (D-436): the authors wrote a revision, the reviewers filed a review. Same interface as PageSessions, so Providers
# and the independence checks work on both.
class ExamSessions
  ROLES = %w[author reviewer].freeze

  def initialize(exam)
    @exam = exam
  end

  def sessions(role) = AgentSession.where(id: ids(role.to_s)).order(:id).to_a

  def ids(role)
    case role
    when "author" then ExamRevision.where(exam_id: @exam.id).where.not(author_session_id: nil).distinct.pluck(:author_session_id)
    when "reviewer" then ExamReview.where(exam_revision_id: ExamRevision.where(exam_id: @exam.id).select(:id)).distinct.pluck(:agent_session_id)
    else []
    end
  end

  def conflicts(session_id, role) = (ROLES - [ role.to_s ]).select { |r| ids(r).include?(session_id) }
end
