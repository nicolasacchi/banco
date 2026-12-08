module Lint
  # Read-only scans of what the teacher approved, for a lint that was added after the content was written (D-416; D-411 §22 and D-416 point 4 were not
  # retroactive). Each scan reads the approved topics (the topic revision the latest `approve_topic` of each topic names: what the student reads), its
  # lesson revision and its pinned item revisions, runs the existing check in memory and returns the hits. Nothing is written, no decision, no validation row.
  #
  #   Lint::Scan.copyable(subject: "geography")           # W-CHECK-ANSWER-IN-CARD: the checks whose key the card prints before them
  #   Lint::Scan.shuffled_positions                        # E-POSITION-IN-SHUFFLED: a text that names a row or an option by its place
  #
  # A hit is a Hash with :topic, :kind (lesson or item), :ref (the lesson key or the item key and revision), :place (the author's «card 3, block 2»), :field (the JSON pointer) and :message.
  module Scan
    POSITION = "E-POSITION-IN-SHUFFLED".freeze

    module_function

    # [[topic key, TopicRevision]] of the approved topics (of one subject when +subject+ is a key), by key.
    def approved(subject: nil)
      latest = {}
      Decision.where(kind: "approve_topic").order(:id).pluck(:payload_json).each do |json|
        payload = JSON.parse(json)
        latest[payload["topic"]] = payload["topic_revision_id"] if payload["topic"] && payload["topic_revision_id"]
      end
      revisions = TopicRevision.includes(:lesson_revision, lesson: :subject).where(id: latest.values).index_by(&:id)
      latest.filter_map do |key, id|
        revision = revisions[id]
        [ key, revision ] if revision && (subject.nil? || revision.lesson.subject.key == subject)
      end.sort_by(&:first)
    end

    # The checks of each approved topic's lesson that would carry W-CHECK-ANSWER-IN-CARD (lesson/2 only).
    def copyable(subject: nil)
      approved(subject: subject).flat_map do |key, topic|
        lesson = topic.lesson_revision
        next [] unless lesson.lesson2?

        Lessons::Blocks::CardCopy.scan(lesson.body).map do |hit|
          { topic: key, kind: "lesson", ref: "#{lesson.lesson.key} r#{lesson.seq}", place: hit[:place], component: hit[:component],
            message: "#{hit[:key].inspect} is printed in #{hit[:where].delete_suffix(' of the card')} of the card «#{hit[:title]}»" }
        end
      end
    end

    # The E-POSITION-IN-SHUFFLED findings of each approved topic's lesson (the lesson checked again from its source) and of its pinned item revisions
    # (the catalogue's messages and the stored instances' solution, final and hints). It takes minutes: the whole course is some 15 minutes. +progress+, when given, is
    # called with the subject key and its number of topics before each subject is read.
    def shuffled_positions(subject: nil, progress: nil)
      approved(subject: subject).group_by { |_, topic| topic.lesson.subject.key }.flat_map do |key, topics|
        progress&.call(key, topics.size)
        topics.flat_map do |topic_key, topic|
          lesson_positions(topic_key, topic.lesson_revision) + topic.pinned_item_revision_ids.uniq.flat_map { |id| item_positions(topic_key, ItemRevision.find_by(id: id)) }
        end
      end
    end

    def lesson_positions(key, revision)
      subject = revision.lesson.subject
      outcome = Validation::LessonChecks.call(revision.source_md, subject: subject.key, context: Validation::CourseContext.for(subject), allow_reserved: true)
      positions(outcome.findings).map do |f|
        { topic: key, kind: "lesson", ref: "#{revision.lesson.key} r#{revision.seq}", place: f.place, field: f.field, component: nil, message: f.message }
      end
    rescue StandardError => e
      [ { topic: key, kind: "lesson", ref: "#{revision.lesson.key} r#{revision.seq}", place: nil, component: nil, message: "could not be checked: #{e.class}: #{e.message.to_s.first(120)}" } ]
    end

    def item_positions(key, revision)
      return [] unless revision

      item = JSON.parse(revision.body_json)
      subject = Subject.find_by(key: item["subject"])
      return [] unless subject

      context = Validation::CourseContext.for(subject)
      findings = Validation::Findings.new
      Validation::ItemChecks.catalogue_positions(item, findings)
      bilingual = Validation::Bilingual.bilingual?(item) && !Lessons::Lang.target(subject.key).nil?
      material = bilingual && item[Lessons::Bilingual::MARKER] == false
      units = Validation::Units.of(item).select { |u| u.path.empty? }
      units.each do |unit|
        checker = Validation::InstanceChecks.new(unit, context: context, files: revision.files, bilingual: bilingual, subject: subject.key, material: material)
        revision.instances.order(:id).each_with_index do |row, i|
          findings.merge!(checker.call(stored_instance(row), label: "/instances/#{i}"))
        end
      end
      positions(findings).map do |f|
        { topic: key, kind: "item", ref: "#{revision.item.key} r#{revision.seq}", place: f.place, field: f.field, component: nil, message: f.message }
      end
    rescue StandardError => e
      [ { topic: key, kind: "item", ref: "#{revision.item.key} r#{revision.seq}", place: nil, component: nil, message: "could not be checked: #{e.class}: #{e.message.to_s.first(120)}" } ]
    end

    # An instance row as the checks read it (what Validation::ItemRunner kept).
    def stored_instance(row)
      parse = ->(json) { json.present? ? JSON.parse(json) : nil }
      hints = parse.(row.hints_json)
      inst = { "display" => parse.(row.display_json), "answer" => parse.(row.answer_json), "errors" => parse.(row.errors_json), "solution" => parse.(row.solution_json), "accept" => parse.(row.accept_json) }.compact
      hints.is_a?(Hash) ? inst.merge(hints) : inst.merge("hints_it" => hints).compact
    end

    def positions(findings) = findings.select { |f| f.code == POSITION }
  end
end
