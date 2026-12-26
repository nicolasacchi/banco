module Teacher
  # The teacher's search (D-299): every content kind and every status, the latest revision of each object, with filters. The
  # teacher alone has a second tab, the answers of one student (`?student=KEY` as everywhere on the teacher's pages); a guest asking
  # for it gets 403, as does anyone asking for a kind the scope does not know. Read-only; nothing is recorded.
  class SearchController < Teacher::BaseController
    MAX_QUERY = 200
    LIMIT = 50

    def show
      @query = params[:q].to_s.squish.first(MAX_QUERY)
      @answers_tab = params[:tab] == "answers"
      return head(:forbidden) if @answers_tab && !current_identity&.teacher?

      @subject_filter = params[:subject].to_s.presence
      @kind = params[:kind].to_s.presence
      @status = params[:status].to_s.presence
      @scope = @answers_tab ? Search::Scope::Staff.new(answers_for: viewed_student&.key || "-") : Search::Scope::Staff.new
      kinds = @answers_tab ? [ "student_answer" ] : [ @kind ].compact
      @like = params[:like].to_s.squish.first(200).presence unless @answers_tab
      return show_like if @like
      return unless @query.present?

      @result = Search::Engine.new(scope: @scope).call(@query, subject: @subject_filter, kind: kinds, status: @status, limit: LIMIT)
    rescue Search::Engine::BadKind
      head :forbidden
    rescue Search::Engine::Busy
      @busy = true
    end

    helper_method :kind_choices

    def kind_choices = Search::Doc::STUDENT_KINDS + Search::Doc::STAFF_KINDS

    private

    # "Simili" (D-300): the neighbours of an object, from the stored vectors (lesson:KEY for a whole lesson, D-315). Without an embedding
    # service the page says so; an object whose vectors are not all computed yet says how many texts wait for one.
    def show_like
      @result = Search::Engine.new(scope: @scope).like(@like, subject: @subject_filter, kind: [ @kind ].compact, status: @status, limit: LIMIT)
      @waiting = Search::Vectors.waiting(Search::Embedder.current) if @result.missing.positive?
    rescue Search::Engine::SemanticOff
      @like_off = true
    end
  end
end
