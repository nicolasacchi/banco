module Exams
  # The papers of a student for the pages that lead to them (D-440): the menu, Oggi, «Prove d'esame» (`/exams`), a subject's page. Read-only.
  #
  #   shelf = Exams::Shelf.new(course_view, progress)
  #   shelf.any?; shelf.size; shelf.subject_count   # from the keys alone, no paper is read
  #   shelf.open       # => Open, the paper he started last and has not finished, or nil
  #   shelf.groups     # => [Group] his subjects with papers, in his usual order
  class Shelf
    Group = Data.define(:subject_view, :entries, :finished)
    # The title is of the sheet he started with.
    Open = Data.define(:key, :subject_view, :title_it, :started_at)

    def initialize(view, progress)
      @view = view
      @progress = progress
    end

    def any? = keys.any?
    def size = keys.size
    def subject_count = keys.map { |key| subject_key(key) }.uniq.size

    def open
      return @open if defined?(@open)

      key, at, revision_id = @progress.unfinished.find { |found, _, _| keys.include?(found) }
      @open = key && Open.new(key: key, subject_view: @view.subject(subject_key(key)), title_it: ExamRevision.light.find(revision_id).facts["title_it"], started_at: at)
    end

    def groups
      @groups ||= begin
        papers = @view.all_exams.group_by { |entry| entry.exam.subject_id }
        @view.subjects.filter_map do |subject_view|
          entries = papers[subject_view.subject.id] or next
          Group.new(subject_view: subject_view, entries: entries, finished: entries.count { |entry| @progress.state(entry.exam) == :finished })
        end
      end
    end

    private

    def keys = @view.exam_keys
    def subject_key(key) = key.split(".").first
  end
end
