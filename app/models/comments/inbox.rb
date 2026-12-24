module Comments
  # The teacher's inbox (D-304): the comments, a «Non ho capito» among them (D-433), newest first (by the student's latest message, D-342), with
  # filters. A guest gets the counts only (`counts`), never a row.
  class Inbox
    FILTERS = %i[state reason kind subject who].freeze

    attr_reader :filters

    def initialize(filters = {})
      @filters = FILTERS.to_h { |k| [ k, filters[k].to_s.presence ] }
    end

    def comments
      @comments ||= begin
        scope = Comment.includes(:events, :student, :subject, :lesson_revision, :item_revision).order(id: :desc)
        scope = scope.where(reason: filters[:reason]) if Comment::REASONS.include?(filters[:reason])
        scope = scope.where(page_kind: filters[:kind]) if Comment::PAGE_KINDS.include?(filters[:kind])
        scope = scope.where(subject: Subject.where(key: filters[:subject])) if filters[:subject]
        scope = scope.where(trial: filters[:who] == "trial") if %w[official trial].include?(filters[:who])
        rows = scope.to_a
        rows = rows.select { |c| c.state == filters[:state] } if Comment::STATES.include?(filters[:state])
        rows
      end
    end

    def rows = comments.sort_by { |c| -c.last_student_message_at.to_f }

    # Counts by state, for the page head and for a guest: { "sent" => n, ..., "late" => n } (late: waiting
    # for the teacher longer than the promised answer time, D-349; they are also counted in their state).
    def self.counts
      comments = Comment.includes(:events).to_a
      Comment::STATES.to_h { |s| [ s, comments.count { |c| c.state == s } ] }.merge("late" => comments.count(&:late?))
    end
  end
end
