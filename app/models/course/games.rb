module Course
  # «Giochi» (D-429): the free pages pinned by a `page` block of the lesson revision the student is shown, in the topics he can see, that can run
  # (a passed validation, BANCO_PAGES_ENABLED), so that he can open them without going through the lesson. One entry for each page, at its first pin in
  # course order; the revision is the one that lesson pins, never a newer one. Read-only, and nothing here counts. The pins and what can run are read once
  # per request, as sets (Course::Reads, D-428): the menu asks `any?` on every page.
  #
  #   games = Course::Games.new(course_view)
  #   games.any?                 # is there a game (the menu entry, Oggi's line)
  #   games.entries              # => [Entry] in course order
  #   games.size                 # how many, without reading one
  #   games.of_subject(sv)       # => [Entry] of the topics of one subject
  #   games.of_topic(sv, topic)  # => [Entry] pinned by the lesson of one topic, also when another topic has them first
  #   games.find(key)            # => Entry or nil
  #   games.practice(entry)      # => Practice(topic:, skill:): where «Prova 3 esercizi» goes
  class Games
    # pin: {card:, block:, key:, revision:, caption_it:, skill:} (Pages::Embeds); view: Pages::Served, what the browser is told of the page.
    Entry = Data.define(:subject_view, :topic, :pin, :view) do
      def key = pin[:key]
      def title_it = view["title_it"]
      # What he does, in one line: the caption the lesson gives the page, else the page's own instructions.
      def line_it = Search::Text.plain(pin[:caption_it]).presence || view["instructions_it"]
    end
    Practice = Data.define(:topic, :skill)

    def initialize(view) = @view = view

    def any? = places.any?

    def size = places.size

    def entries = @entries ||= build(places)

    def of_subject(subject_view) = build(placed(shown.select { |sv, _| sv.subject.id == subject_view.subject.id }))

    def of_topic(subject_view, topic) = build(placed([ [ subject_view, topic ] ]))

    def find(key) = (place = places[key.to_s]) && build({ key.to_s => place }).first

    # The topic of the page while it is not done, else the one Oggi would propose first in the same subject (its own again when the subject has none
    # left); the skill is the one the page trains (`skill` of its block) while it is open, else the one Oggi names, else the first that is not done.
    def practice(entry)
      topic = entry.topic
      following = @view.next_topic(entry.subject_view) if @view.status(topic) == :done
      topic = following.topic if following
      unfinished = topic.skills.reject { |s| StudentView::DONE.include?(@view.state(s)&.state) }
      trained = entry.pin[:skill] if unfinished.include?(entry.pin[:skill])
      Practice.new(topic: topic, skill: trained || following&.skill || unfinished.first || topic.skills.first)
    end

    private

    # {page key => [SubjectView, TopicView, pin]}, in course order.
    def places = @places ||= placed(shown)

    # The topics he sees, [[SubjectView, TopicView]] in course order.
    def shown = @shown ||= Pages.enabled? ? @view.subjects.flat_map { |sv| (@view.programme_topics(sv) + @view.extra_topics(sv)).map { |topic| [ sv, topic ] } } : []

    def pins = @pins ||= shown.any? ? pins_of(shown.map { |_, topic| topic.topic_revision.lesson_revision_id }) : {}

    def placed(topics)
      topics.each_with_object({}) do |(subject_view, topic), out|
        pins.fetch(topic.topic_revision.lesson_revision_id, []).each { |pin| out[pin[:key]] ||= [ subject_view, topic, pin ] }
      end
    end

    # The pins of these lesson revisions whose page revision exists, is of that page and has a passed validation.
    def pins_of(lesson_revision_ids)
      Reads.fetch(:page_pins, lesson_revision_ids) do
        next {} unless PageValidation.exists?(status: "passed")

        pins = Pages::Embeds.of_revisions(lesson_revision_ids)
        runnable = PageRevision.joins(:page, :validations).where(id: pins.values.flatten.map { |pin| pin[:revision] }, page_validations: { status: "passed" }).distinct.pluck(:id, "pages.key").to_h
        pins.transform_values { |list| list.select { |pin| runnable[pin[:revision]] == pin[:key] } }.reject { |_, list| list.empty? }
      end
    end

    def build(places)
      return [] if places.empty?

      revisions = PageRevision.where(id: places.values.map { |_, _, pin| pin[:revision] }).includes(:page, :validations, :files).index_by(&:id)
      places.values.map do |subject_view, topic, pin|
        Entry.new(subject_view: subject_view, topic: topic, pin: pin, view: Pages::Served.of(revisions.fetch(pin[:revision]), student: @view.student.key))
      end
    end
  end
end
