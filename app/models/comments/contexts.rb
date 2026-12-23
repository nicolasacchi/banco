module Comments
  # The contexts (Comments::Context) of the comments of a page, read together (D-428): the tries of each student, his earlier comments and the revisions the
  # comments name are loaded once for all of them, not once per comment. Read-only; the same facts as one comment alone.
  #
  #   contexts = Comments::Contexts.new(comments, words: true)
  #   contexts[comment]            # => Comments::Context#to_h
  #   contexts.seq(:item, id)      # => the seq of a revision a context names
  #   contexts.answer_words        # => {ref => what he gave, in words} of every try of these contexts (Teacher::AnswerWords)
  class Contexts
    MODELS = { item: [ ItemRevision, :item_id, Item ], lesson: [ LessonRevision, :lesson_id, Lesson ] }.freeze

    def initialize(comments, words: false)
      @comments = comments
      @words = words
      @built = {}
      @logs = {}
    end

    def [](comment) = @built[comment.id] ||= Context.new(comment, words: @words, contexts: self).to_h

    def answer_words
      @answer_words ||= Teacher::AnswerWords.call(@comments.filter_map { |comment| self[comment][:tries] }
                                                           .flat_map { |tries| tries[:behind_the_comment] + tries.dig(:on_the_item, :rows).to_a }.uniq { |row| row[:ref] })
    end

    def seq(kind, id)
      @seqs ||= {}
      (@seqs[kind] ||= begin
        seen = revisions(kind)
        MODELS.fetch(kind).first.where(id: seen.map(&:id) + newest(kind).values).pluck(:id, :seq).to_h
      end)[id]
    end

    # The newest revision id of the item or lesson of a revision a comment names, and the key of it.
    def newest_id(kind, revision) = newest(kind)[revision[MODELS.fetch(kind)[1]]]

    def key(kind, revision)
      @keys ||= {}
      _, owner, model = MODELS.fetch(kind)
      (@keys[kind] ||= model.where(id: revisions(kind).map { |r| r[owner] }.uniq).pluck(:id, :key).to_h).fetch(revision[owner])
    end

    # The student's tries, with those the comments of this page ask for already read.
    def log(student)
      @logs[student.id] ||= begin
        mine = @comments.select { |comment| comment.student_id == student.id }
        Attempts::Log.new(student).hold(mine, mine.filter_map(&:item_revision).map { |revision| key(:item, revision) }.uniq)
      end
    end

    # The comments the student wrote before this one on the same item, or (a comment with no item) on the same page, oldest first.
    def earlier(comment)
      item_id = comment.item_revision&.item_id
      written_by(comment.student_id).select do |c|
        c.id < comment.id && (item_id ? item_ids[c.item_revision_id] == item_id : c.page_path == comment.page_path)
      end
    end

    private

    def revisions(kind) = @comments.filter_map(&:"#{kind}_revision")

    def newest(kind)
      @newest ||= {}
      model, owner = MODELS.fetch(kind)
      @newest[kind] ||= model.where(owner => revisions(kind).map { |r| r[owner] }.uniq).group(owner).maximum(:id)
    end

    def written = @written ||= Comment.where(student_id: @comments.map(&:student_id).uniq).includes(:events).order(:id).group_by(&:student_id)

    def written_by(student_id) = written.fetch(student_id, [])

    def item_ids = @item_ids ||= ItemRevision.item_ids(written.values.flatten.filter_map(&:item_revision_id))
  end
end
