module Course
  # Where a topic of the latest course map stands for the agent (A4): missing, in_review, awaiting_teacher,
  # approved, approved_newer_pending. The agent-side gate reasons are the mechanical half of the teacher's
  # approval; the rest of it (the teacher read the page, the confirmation) is Approval::TopicGate (S4). The
  # agent stops at awaiting_teacher: no command goes further (firm rule 2).
  module TopicStage
    # One topic of the map. topic: its entry; latest: its latest TopicRevision (nil while missing); approved_revision_id: what the latest approve_topic
    # named. What the agents' gate says (stale_pins, lesson_pin, gate_reasons) is read when asked for: a topic with an approval has its stage without it,
    # and the pages that only count the stages never read the reviews and the blind solves of the whole course (D-428).
    class Row
      attr_reader :topic, :latest, :approved_revision_id

      def initialize(topic, latest: nil, approved_revision_id: nil, pins: nil)
        @topic = topic
        @latest = latest
        @approved_revision_id = approved_revision_id
        @pins = pins
      end

      def stage
        return "missing" unless latest
        return "approved" if approved_revision_id == latest.id
        return "approved_newer_pending" if approved_revision_id

        gate_reasons.any? ? "in_review" : "awaiting_teacher"
      end

      def stale_pins = latest ? pinned.first : []
      def lesson_pin = latest && pinned.last
      def gate_reasons = @gate_reasons ||= latest ? TopicStage.reasons(latest, topic, stale_pins, lesson_pin, @pins) : []

      private

      def pinned = @pinned ||= TopicStage.stale_pins(latest, @pins)
    end

    module_function

    # {topic key => Row} for each topic of the subject's latest course map, in map order; nil without a map.
    def rows(subject) = rows_of([ subject ])[subject.id]

    # {subject id => rows} for several subjects, whose topics are read together (D-428): the teacher's first page asks for all of them.
    # Kept for the request (Course::Reads).
    def rows_of(subjects)
      known = Reads.fetch(:topic_stages) { {} }
      missing = subjects.reject { |subject| known.key?(subject.id) }
      known.merge!(build(missing)) if missing.any?
      known.slice(*subjects.map(&:id))
    end

    def build(subjects)
      entries = subjects.to_h { |subject| [ subject.id, State.latest(subject)&.body&.fetch("topics") ] }
      newest = TopicRevision.newest.where(lesson: Lesson.where(key: entries.values.compact.flatten.map { |t| t["key"] })).pluck(:id)
      latest = TopicRevision.light.where(id: newest).includes(:lesson).index_by { |r| r.lesson.key }
      approved = Decisions.latest_approvals
      # The topics with no approval need their pins for the stage; the others only when a page asks for their reasons.
      decided, undecided = latest.partition { |key, _| approved.key?(key) }.map { |pairs| Pins.new(pairs.map(&:last)) }
      entries.transform_values do |topics|
        topics&.to_h do |entry|
          key = entry["key"]
          revision = latest[key]
          [ key, revision ? Row.new(entry, latest: revision, approved_revision_id: Decisions.approved_topic_revision_id(key), pins: approved.key?(key) ? decided : undecided) : Row.new(entry) ]
        end
      end
    end

    # What some topic revisions pin, as the stages and the gate ask about it: each table read once for all of them (D-428), at the first question.
    class Pins
      def initialize(revisions)
        @revisions = revisions
      end

      # The texts of the revisions, read together before the first one is asked for its pins (D-430).
      def read_texts = TopicRevision.read_bodies(@revisions)

      # The ids of these that exist.
      def existing(ids) = ids.uniq.select { |id| item_ids.key?(id) }

      # The newest passed revision of the item of a pinned revision; nil when there is none or the pinned one does not exist.
      def newest_passed(id) = item_ids[id] && newest[item_ids[id]]

      def newest_lesson_revision_id(revision) = lesson_books.fetch(revision.lesson_id).revisions.last.id

      # Whether the lesson revision the topic pins has a review that counts.
      def lesson_reviewed?(revision)
        book = lesson_books.fetch(lesson_ids.fetch(revision.lesson_revision_id))
        book.reviewed?(book.revisions.find { |r| r.id == revision.lesson_revision_id })
      end

      private

      def item_ids = @item_ids ||= ItemRevision.item_ids(@revisions.flat_map(&:pinned_item_revision_ids))

      # {item id => its newest passed revision}
      def newest
        @newest ||= begin
          books = ItemSessions.books(item_ids.values)
          statuses = ItemRevision.statuses(books.values.flat_map { |book| book.revisions.map(&:id) })
          books.transform_values { |book| book.newest_passed(statuses) }
        end
      end

      # {pinned lesson revision id => its lesson's id}
      def lesson_ids = @lesson_ids ||= LessonRevision.where(id: @revisions.map(&:lesson_revision_id)).pluck(:id, :lesson_id).to_h

      def lesson_books = @lesson_books ||= LessonSessions.books(Lesson.where(id: (lesson_ids.values + @revisions.map(&:lesson_id)).uniq).to_a)
    end

    # [pins whose item has a newer passed revision, {pinned:, latest:} of the lesson]
    def stale_pins(revision, pins = Pins.new([ revision ]))
      pins.read_texts
      exercises = revision.body["practice"].flat_map { |entry| entry["items"].map { |pin| [ entry["skill"], pin ] } }
      writing = revision.writing_pins.map { |pin| [ nil, pin ] } # D-407: a writing task is pinned like an exercise, with no skill
      stale = (exercises + writing).filter_map do |skill, pin|
        newest = pins.newest_passed(pin["revision"])
        { skill: skill, item: pin["item"], pinned: pin["revision"], newest_passed: newest.id } if newest && newest.id != pin["revision"]
      end
      [ stale, { pinned: revision.lesson_revision_id, latest: pins.newest_lesson_revision_id(revision) } ]
    end

    def reasons(revision, entry, stale, lesson_pin, pins = Pins.new([ revision ]))
      out = []
      practice = revision.body["practice"].map { |p| p["skill"] }.sort
      out << "the skills of the topic differ from the course map (#{practice.join(', ')} against #{entry['skills'].sort.join(', ')})" if practice != entry["skills"].sort
      out << "the pinned lesson revision is not the newest (#{lesson_pin[:pinned]}, newest #{lesson_pin[:latest]})" if lesson_pin[:pinned] != lesson_pin[:latest]
      out << "#{stale.size} pinned item revision(s) are not the newest passed revision of their item" if stale.any?
      out << "the lesson revision has no review by an independent session" unless pins.lesson_reviewed?(revision)
      out << "the teacher sent the lesson revision back" if Decisions.lesson_send_backs.key?(revision.lesson_revision_id)
      ids = pins.existing(revision.pinned_item_revision_ids)
      not_passed = ItemRevision.statuses(ids).values.count { |status| status != "passed" }
      out << "#{not_passed} pinned item revision(s) have not passed validation" if not_passed.positive?
      not_worked = ids.size - Review::Gate.worked_ids(ids).size
      out << "#{not_worked} pinned item revision(s) lack an expert review or a blind solve" if not_worked.positive?
      sent = Teacher::SendBacks.by_revision(ids).size
      out << "the teacher sent #{sent} pinned item revision(s) back" if sent.positive?
      out
    end
  end
end
