module Course
  # What each student sees of the courses (A6.2). The topic is the lesson's key; a topic is visible when it
  # has a topic revision under these rules, and a subject with no visible topic is not listed.
  #
  #   official student: a subject whose latest release_course is closed is listed with released: false and
  #                     no topics (never released: not listed); otherwise the map of the latest release_course of the subject, only if it is open; for each
  #                     key the latest approve_topic whose topic revision's skills equal the map's
  #   trial student:    the latest map; the latest topic revision of each key if its skills equal the
  #                     map's (approved: false until the teacher approves that very revision)
  #   preview:          the teacher's preview student (D-309) reads one of two views: :official (as the official student
  #                     sees it: released courses and approved topics) or :drafts (as a trial student: the latest, flagged)
  #
  # The rows are read as sets, one read for all the subjects and once per request (Course::Reads, D-428): the approvals grow with every
  # revision of the course, so nothing here asks the database once per topic or per approval.
  #
  #   Course::Catalog.for(student) # => [SubjectView]
  #   Course::Catalog.for(preview_student, view: :drafts)
  module Catalog
    SubjectView = Data.define(:subject, :mode, :course_revision, :released, :topics, :skills_without_topic)
    # `lang` is the language the subject teaches ("en", "es", nil for any other subject) and `title_target` the entry's title in it (`title_en|es`,
    # nil when the entry has no pair): the course of a subject may hold some entries paired and some not (D-402). `title_it` stays what the CLI,
    # the API and the teacher's pages read.
    TopicView = Data.define(:key, :kind, :title_it, :term, :minutes, :skills, :after, :topic_revision, :approved, :lang, :title_target) do
      # The lesson the topic revision pins, with its text: read when a page asks for it, never for a list.
      def lesson_revision = topic_revision.lesson_revision

      # Outside the programme (D-324): optional, listed apart, never suggested by Oggi nor counted.
      def extra? = kind == "extra"

      # The student's title: the target-language one when the entry has the pair, else the Italian (no toggle for it).
      def title = title_target || title_it

      # Whether the Italian title is a translation to offer (the entry holds both texts).
      def title_paired? = title_target.present? && title_it.present?

      # The title as the browser is told it (D-402): `{title_<lang>:, title_it:}` for an entry with the pair, `{title_it:}` (the one text) otherwise.
      def title_pair = title_paired? ? { "title_#{lang}": title_target, title_it: title_it } : { title_it: title }
    end

    module_function

    VIEWS = %i[official drafts].freeze

    def for(student, view: nil)
      return [] unless student
      return [] unless student.kind == "student" || (student.kind == "preview" && VIEWS.include?(view))

      official = student.kind == "preview" ? view == :official : student.official?
      Reads.fetch(:catalog, official) { subject_views(official).freeze }
    end

    def subject_views(official)
      subjects = Subject.order(:position).to_a
      releases = subjects.to_h { |subject| [ subject.id, latest_release(subject) ] }
      open_ids = releases.values.filter_map { |release| release["course_revision_id"] if open?(release) }
      courses = if official
        revisions = CourseRevision.where(id: open_ids).includes(:skill_graph_revision).index_by(&:id)
        releases.transform_values { |release| revisions[release["course_revision_id"]] if open?(release) }
      else
        CourseRevision.newest.includes(:skill_graph_revision).index_by(&:subject_id)
      end
      shown = shown_revisions(subjects, courses, official: official)
      subjects.filter_map { |subject| subject_view(official, subject, releases[subject.id], courses[subject.id], shown) }
    end

    def open?(release) = release.present? && release["open"] == true

    def subject_view(official, subject, release, course, shown)
      if official && release.present? && !open?(release)
        # Withdrawn after an open release: listed as closed, with no topics (S shows "Il corso non è ancora aperto.").
        return SubjectView.new(subject: subject, mode: :official, course_revision: nil, released: false, topics: [], skills_without_topic: [])
      end
      return nil unless course

      topics = course.body["topics"].filter_map { |entry| (revision = shown[[ subject.id, entry["key"] ]]) && topic_view(entry, subject, revision, official: official) }
      return nil if topics.empty?

      SubjectView.new(subject: subject, mode: official ? :official : :trial, course_revision: course, released: open?(release), topics: topics,
                      skills_without_topic: skills_without_topic(course, topics))
    end

    def latest_release(subject) = Reads.decisions("release_course").reverse_each.find { |d| d.subject_id == subject.id }&.payload

    # {[subject id, topic key] => the TopicRevision shown for it}, for every topic of these maps that has one.
    def shown_revisions(subjects, courses, official:)
      lessons = Lesson.where(subject_id: subjects.map(&:id)).to_a.index_by { |lesson| [ lesson.subject_id, lesson.key ] }
      wanted = subjects.flat_map { |s| (courses[s.id]&.body || { "topics" => [] })["topics"].map { |entry| [ [ s.id, entry["key"] ], entry["skills"].sort ] } }.to_h.slice(*lessons.keys)
      official ? approved_revisions(wanted) : newest_revisions(wanted, lessons)
    end

    # For each topic the latest approved revision with the map's skills. Nearly always it is the latest approval of all, so those are read first; the
    # older approvals of the topics that are left come in one more read.
    def approved_revisions(wanted)
      candidates = wanted.keys.to_h { |topic| [ topic, Decisions.topic_approvals.fetch(topic, []).reverse.map { |payload| payload["topic_revision_id"] } ] }
      revisions = TopicRevision.light.where(id: candidates.values.filter_map(&:first)).index_by(&:id)
      pick = ->(topic) { candidates.fetch(topic).lazy.filter_map { |id| revisions[id] }.find { |revision| skills_of(revision) == wanted.fetch(topic) } }
      shown = wanted.keys.to_h { |topic| [ topic, pick.call(topic) ] }.compact
      left = wanted.keys - shown.keys
      revisions = TopicRevision.light.where(id: candidates.values_at(*left).flat_map { |ids| ids.drop(1) }).index_by(&:id)
      shown.merge(left.to_h { |topic| [ topic, pick.call(topic) ] }.compact)
    end

    def newest_revisions(wanted, lessons)
      newest = TopicRevision.light.where(id: TopicRevision.newest.where(lesson_id: lessons.values_at(*wanted.keys).map(&:id)).pluck(:id)).index_by(&:lesson_id)
      wanted.filter_map { |topic, skills| (revision = newest[lessons.fetch(topic).id]) && skills_of(revision) == skills ? [ topic, revision ] : nil }.to_h
    end

    def topic_view(entry, subject, revision, official:)
      approved = official || Decisions.topic_approvals.fetch([ subject.id, entry["key"] ], []).any? { |payload| payload["topic_revision_id"] == revision.id }
      lang = Lessons::Lang.target(subject.key)
      TopicView.new(key: entry["key"], kind: entry["kind"], title_it: entry["title_it"], term: entry["term"], minutes: entry["minutes"],
                    skills: entry["skills"], after: entry["after"], topic_revision: revision, approved: approved,
                    lang: lang, title_target: (entry["title_#{lang}"].presence if lang))
    end

    # The skills a topic revision practices, sorted.
    def skills_of(topic_revision) = topic_revision.skills.sort

    # The graph and map skills of the subject that no visible topic holds (the pages name those that
    # the diagnosis found to recover or learn). The skills of the map's extra topics are optional, never named (D-324).
    def skills_without_topic(course, topics)
      graph = State.graph_skills(course).map { |s| s["key"] }
      all = graph + course.body["skills"].map { |s| s["key"] }
      optional = course.body["topics"].select { |t| t["kind"] == "extra" }.flat_map { |t| t["skills"] }
      all.uniq - topics.flat_map(&:skills) - optional
    end
  end
end
