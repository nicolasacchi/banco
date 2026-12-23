module Changelog
  # What changed in the course, read from the ledger (D-375): every `approve_topic` that replaced an earlier approved revision of the same topic is
  # one update. No table of its own: the decisions are the record. The teacher reads the reason and the two revision ids; the student reads only
  # that the topic was revised, and only for the topics his course view shows (Course::Catalog), never the teacher's reason.
  #
  #   Changelog::ContentUpdates.all                       # => [Update] newest first, every topic
  #   Changelog::ContentUpdates.for_student(course_view)  # => [Update] for the topics this student sees, from when his course was open
  #   Changelog::ContentUpdates.by_day(updates)           # => [[Date, [Update]]] newest day first, one update per topic and day
  module ContentUpdates
    RECENT_DAYS = 14

    Update = Data.define(:decision_id, :at, :subject_key, :topic, :title_it, :old_revision_id, :new_revision_id, :reason_it, :via, :title_target) do
      def date = at.in_time_zone.to_date

      # The title the student's line shows: the target-language one when the topic's entry has the pair (D-402), else the Italian.
      def title = title_target || title_it
    end

    module_function

    # since: only the updates after that moment. titles: false leaves the topic's key where its title goes (the student's lines take the title from
    # his own course, for_student), so that no course map is read.
    def all(since: nil, titles: true)
      current = {}
      found = Course::Reads.decisions("approve_topic").filter_map do |decision|
        payload = decision.payload
        key = payload["topic"]
        new_id = payload["topic_revision_id"]
        old_id = current[key]
        current[key] = new_id
        next if old_id.nil? || old_id == new_id || (since && decision.created_at <= since)

        Update.new(decision_id: decision.id, at: decision.created_at, subject_key: Course::Reads.subject_by_id(decision.subject_id)&.key, topic: key, title_it: key,
                   old_revision_id: old_id, new_revision_id: new_id, reason_it: reason_of(payload), via: payload["via"].presence || "web", title_target: nil)
      end
      found.reverse!
      titles ? with_titles(found) : found
    end

    # The updates of the topics this student's course view shows. An official student never saw a topic before the teacher opened its subject, so
    # an approval from before that is no news to him; the title is the one his course shows (target-language when the entry has the pair).
    def for_student(view, updates = all(titles: false))
      return [] unless view

      opened = first_open_release_ids
      updates.filter_map do |update|
        subject_view, topic = view.find_topic(update.topic)
        next unless topic
        next if subject_view.mode == :official && update.decision_id < opened.fetch(subject_view.subject.id, Float::INFINITY)

        update.with(title_it: topic.title_it, title_target: topic.title_target)
      end
    end

    # The updates of the last +days+ days, today included (D-378): older ones are no news; the page does not list them.
    def recent(updates, days: RECENT_DAYS, today: Date.current) = updates.select { |update| update.date > today - days }

    # One update per topic and day, grouped by day, newest day first (the day in the school's zone).
    def by_day(updates)
      updates.group_by(&:date).sort_by { |date, _| -date.jd }
             .map { |date, list| [ date, list.uniq(&:topic) ] }
    end

    # {subject id => id of its first open release_course}.
    def first_open_release_ids
      Course::Reads.decisions("release_course").each_with_object({}) do |decision, ids|
        next if ids.key?(decision.subject_id) || decision.payload["open"] != true

        ids[decision.subject_id] = decision.id
      end
    end

    # The teacher's words on the approval: the findings reason, else the operator's or the bot's note, else the attestation.
    def reason_of(payload)
      %w[lesson_findings_reason_it console_reason api_reason attest_it].filter_map { |key| payload[key].to_s.strip.presence }.first
    end

    # The updates with the title the course map gives the topic, from the revision it was approved with (the key when it has none).
    def with_titles(updates)
      maps = TopicRevision.where(id: updates.map(&:new_revision_id).uniq).pluck(:id, :course_revision_id).to_h
      titles = CourseRevision.where(id: maps.values.uniq).pluck(:id, :body_json).to_h { |id, json| [ id, JSON.parse(json)["topics"].to_h { |t| [ t["key"], t["title_it"] ] } ] }
      updates.map { |update| update.with(title_it: titles.dig(maps[update.new_revision_id], update.topic) || update.topic) }
    end
  end
end
