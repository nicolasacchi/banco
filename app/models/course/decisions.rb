module Course
  # The teacher's decisions about lessons and topics (A6.1), read where the agent side needs them. The agents
  # never write these: the browser does (S4). Payloads are those of DecisionRecorder.
  module Decisions
    module_function

    # {lesson revision id => [payload + "at"]} for send_back_lesson, oldest first (all when ids is nil).
    def lesson_send_backs(revision_ids = nil)
      all = Reads.fetch(:lesson_send_backs) do
        Reads.decisions("send_back_lesson").map { |d| d.payload.merge("at" => d.created_at.utc.iso8601, "decision_id" => d.id) }.group_by { |p| p["lesson_revision_id"] }
      end
      revision_ids ? all.slice(*(all.keys & revision_ids)) : all
    end

    def lesson_sent_back?(revision) = lesson_send_backs.key?(revision.id)

    # {[subject id, topic key] => the approve_topic payloads of it, oldest first}.
    def topic_approvals
      Reads.fetch(:topic_approvals) { Reads.decisions("approve_topic").group_by { |d| [ d.subject_id, d.payload["topic"] ] }.transform_values { |rows| rows.map(&:payload) } }
    end

    # The topic revision id the latest approve_topic of +key+ names, or nil.
    def approved_topic_revision_id(key) = latest_approvals[key]&.fetch("topic_revision_id", nil)

    # {topic key => the payload of its latest approve_topic}.
    def latest_approvals
      Reads.fetch(:latest_approvals) { Reads.decisions("approve_topic").to_h { |d| [ d.payload["topic"], d.payload ] } }
    end

    # Every lesson revision id that an approve_topic decision of +lesson+ pinned (D-374), whenever it was recorded.
    def approved_lesson_revision_ids(lesson)
      topic_approvals.fetch([ lesson.subject_id, lesson.key ], []).filter_map { |payload| payload["lesson_revision_id"] }.uniq
    end

    # Every revision id of an item of +item+'s subject that a topic approval or an entry test approval pinned (D-391), whenever it was
    # recorded: the item_revision_ids of each approve_topic decision, and the items the blueprint revision of each approve_blueprint
    # decision pins (entries and descent pool). A Set.
    def approved_item_revision_ids(item)
      Reads.fetch(:approved_item_revision_ids, item.subject_id) do
        of_subject = ->(kind) { Reads.decisions(kind).select { |d| d.subject_id == item.subject_id }.map(&:payload) }
        topic = of_subject.call("approve_topic").flat_map { |payload| Array(payload["item_revision_ids"]) }
        blueprints = of_subject.call("approve_blueprint").filter_map { |payload| payload["revision_id"] }
        (topic + BlueprintRevision.where(id: blueprints).flat_map(&:pinned_item_revision_ids)).compact.to_set(&:to_i)
      end
    end

    # The attestation words of the latest approve_topic of +key+ when it was a console approval that waived the
    # page-opened requirement (D-260), else nil.
    def attestation(key)
      payload = latest_approvals[key] or return nil
      payload["attested"] ? payload["attest_it"].presence : nil
    end

    # Whether some topic of the course map has an approval whose skills match the map's (A6.1).
    def approved_topic_in?(course)
      wanted = course.body["topics"].to_h { |t| [ t["key"], t["skills"].sort ] }
      approved = Reads.decisions("approve_topic").select { |d| d.subject_id == course.subject_id && wanted.key?(d.payload["topic"]) }
                      .map { |d| [ d.payload["topic_revision_id"], d.payload["topic"] ] }.uniq
      revisions = TopicRevision.light.where(id: approved.map(&:first)).index_by(&:id)
      approved.any? { |id, topic| (revision = revisions[id]) && Catalog.skills_of(revision) == wanted.fetch(topic) }
    end

    # Why the latest course map cannot be opened to the official student yet (A6.1), as plain reasons.
    def release_reasons(subject, course)
      return [ "there is no course map for #{subject.key}" ] unless course

      reasons = []
      approved = SubjectStage.approved_graph(subject)
      reasons << "the course map was not validated against the approved graph of #{subject.key}" unless approved && approved.id == course.skill_graph_revision_id
      reasons << "no topic of the course map is approved" unless approved_topic_in?(course)
      reasons << "the course is already open with this map" if State.released_revision_id(subject) == course.id
      reasons
    end
  end
end
