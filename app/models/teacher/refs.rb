module Teacher
  # What the teacher's pages say about a key (D-218): the Italian
  # name of a skill or an item and the facts of its card, read from the current graph, the
  # latest test and the item's latest revision. One instance serves one request: it
  # remembers what it has read, and a page that lists many items reads them together (`preload_items`, D-428). Read-only; the student never sees keys, so none of this
  # reaches the student's pages.
  class Refs
    COMPONENTS = %w[number fraction expression choice ordering matching normalized_text short_answer testlet].freeze
    KEY = /\A[a-z0-9][a-z0-9._-]*\z/

    Line = Data.define(:source, :line, :text)
    Name = Data.define(:key, :label)
    SkillCard = Data.define(:kind, :key, :name, :subject, :label_it, :layer, :scope, :note_it, :test_kind, :test_kind_reason_it, :lines, :inferred,
                            :needed_by, :prerequisites, :pinned, :in_test, :has_block, :has_report)
    ItemCard = Data.define(:kind, :key, :name, :subject, :revision, :skill, :skill_name, :component, :seq, :pinned, :instances, :status, :findings,
                           :open_findings, :blind, :review_fails, :corrections, :skill_in_test, :item_kind)

    # The record or the key as a card, nil when nothing has that key.
    def resolve(target)
      case target
      when Item then item_card(target.id)
      when ItemRevision then item_card(target.item_id)
      else
        key = target.to_s
        return nil unless key.match?(KEY)

        key.include?(".") ? skill(key) : item(key)
      end
    end

    def skill(key)
      @skills ||= {}
      @skills.fetch(key) { @skills[key] = build_skill(key) }
    end

    def item(key)
      @items ||= {}
      @items.fetch(key) { @items[key] = (id = Item.where(key: key).pick(:id)) && item_card(id) }
    end

    # Reads the cards of many items together: item ids, or keys.
    def preload_items(ids: [], keys: [])
      records = [ *(Item.where(id: ids) if ids.any?), *(Item.where(key: keys) if keys.any?) ].uniq
      build_items(records)
      @items ||= {}
      records.each { |record| @items[record.key] = @item_cards[record.id] }
    end

    # The Italian name of a skill key: the graph's, else the course map's (a skill the course adds); the key itself when neither knows it.
    def skill_label(key) = skill_row(key)&.dig("label_it") || course_labels(key)[key] || key

    def self.component_name(component) = I18n.t("teacher.refs.component.#{component}", default: component.to_s)

    private

    def subject_of(key) = Course::Reads.subject(key.to_s.split(".").first)

    # The current graph of a subject: its latest revision (what the teacher's graph page shows).
    def graph(subject)
      @graphs ||= {}
      @graphs.fetch(subject.id) do
        revision = Course::State.latest_graph(subject)
        @graphs[subject.id] = revision && JSON.parse(revision.body_json)
      end
    end

    def blueprint(subject)
      @blueprints ||= {}
      @blueprints.fetch(subject.id) do
        revision = Course::State.latest_blueprint(subject)
        @blueprints[subject.id] = revision && [ revision, JSON.parse(revision.body_json) ]
      end
    end

    def skill_row(key)
      subject = subject_of(key) or return nil
      Array(graph(subject)&.dig("skills")).find { |s| s["key"] == key }
    end

    # {skill key => its name} of the course map of the key's subject.
    def course_labels(key)
      subject = subject_of(key) or return {}
      (@course_labels ||= {})[subject.id] ||= Array(Course::State.latest(subject)&.body&.dig("skills")).to_h { |s| [ s["key"], s["label_it"] ] }
    end

    def names(subject, keys)
      keys.map { |k| Name.new(k, Array(graph(subject)&.dig("skills")).find { |s| s["key"] == k }&.dig("label_it") || k) }
    end

    def build_skill(key)
      return nil unless key.match?(KEY) && key.include?(".")

      subject = subject_of(key) or return nil
      row = skill_row(key) or return nil
      body = graph(subject)
      lines = Array(row["refs"]).select { |r| r["role"] == "taught_in" }.map { |r| Line.new(r["source"], r["line"], line_texts(subject)[[ r["source"], r["line"] ]]) }
      needed_by = body["skills"].select { |s| Array(s["prerequisites"]).include?(key) }.map { |s| s["key"] }
      entry = test_entry(subject, key)
      override = blueprint(subject) && Array(blueprint(subject)[1]["kind_overrides"]).find { |o| o["skill"] == key }
      pinned = entry ? Array(entry["items"]).size : 0
      SkillCard.new(:skill, key, row["label_it"], subject, row["label_it"], row["layer"], row["scope"], row["scope_reason_it"],
                    override && override["kind"], override && override["reason_it"], lines, lines.empty?,
                    names(subject, needed_by), names(subject, Array(row["prerequisites"])), pinned, !entry.nil?, pinned.positive?, report?(subject))
    end

    def test_entry(subject, key)
      body = blueprint(subject)&.last or return nil
      (Array(body["entries"]) + Array(body["descent"])).find { |e| e["skill"] == key }
    end

    # The report page has a row for every skill once a student's run exists.
    def report?(subject)
      @reports ||= DiagnosisRun.joins(:student).where(students: { kind: "student", key: Student::OFFICIAL_KEY }).distinct.pluck(:subject_id).to_set
      @reports.include?(subject.id)
    end

    # {[source key, line number] => text} of the programme lines the subject's graph cites.
    def line_texts(subject)
      @line_texts ||= {}
      @line_texts[subject.id] ||= begin
        refs = Array(graph(subject)&.dig("skills")).flat_map { |s| Array(s["refs"]) }
        SyllabusLine.joins(:syllabus_source).where(syllabus_sources: { key: refs.map { |r| r["source"] }.uniq }, number: refs.map { |r| r["line"] }.uniq)
                    .pluck("syllabus_sources.key", :number, :text).to_h { |key, number, text| [ [ key, number ], text&.strip ] }
      end
    end

    def item_card(id)
      build_items(Item.where(id: id).to_a) unless @item_cards&.key?(id)
      @item_cards[id]
    end

    # The cards of these items, each table read once for all of them; nil for an item with no revision.
    def build_items(records)
      @item_cards ||= {}
      records = records.reject { |record| @item_cards.key?(record.id) }
      return if records.empty?

      revisions = ItemRevision.newest.where(item_id: records.map(&:id)).select(:id, :item_id, :seq, :body_json).index_by(&:item_id)
      ids = revisions.values.map(&:id)
      read = { instances: ItemInstance.where(item_revision_id: ids).group(:item_revision_id).count, statuses: ItemRevision.statuses(ids),
               findings: ReviewFinding.where(item_revision_id: ids).pluck(:item_revision_id, :id, :severity).group_by(&:first),
               blinds: last_of(BlindSolve, ids, :results_json), reviews: last_of(ItemReview, ids, :checklist_json) }
      records.each { |record| @item_cards[record.id] = (revision = revisions[record.id]) && build_item(record, revision, **read) }
    end

    # {item revision id => one column of its latest row of the model}.
    def last_of(model, ids, column)
      model.where(id: model.where(item_revision_id: ids).group(:item_revision_id).select("MAX(id)")).pluck(:item_revision_id, column).to_h
    end

    def build_item(record, revision, instances:, statuses:, findings:, blinds:, reviews:)
      body = revision.body
      skill_key = body["skill"].to_s
      component = %w[diagnosis_item practice_item].include?(body["kind"]) ? body["component"] : body["kind"]
      subject = Course::Reads.subject_by_id(record.subject_id)
      title = body["title_it"].presence
      skill_name = skill_label(skill_key)
      name = title || I18n.t("teacher.refs.item_name", skill: skill_name, component: self.class.component_name(component))
      pinned_ids = blueprint(subject) ? blueprint(subject)[0].pinned_item_revision_ids : []
      found = findings.fetch(revision.id, [])
      open = found.count { |_, id, severity| %w[blocker major].include?(severity) && !dispositions.key?(id) }
      blind = blinds[revision.id]
      review = reviews[revision.id]
      ItemCard.new(:item, record.key, name, subject, revision, skill_key, skill_name, component, revision.seq, pinned_ids.include?(revision.id),
                   instances.fetch(revision.id, 0), statuses.fetch(revision.id), found.size, open, blind && blind_outcome(blind),
                   review && JSON.parse(review).count { |c| c["result"] == "fail" }, corrections_count(record.key),
                   !skill_key.empty? && !test_entry(subject, skill_key).nil?, record.kind)
    end

    def dispositions = @dispositions ||= ReviewFinding.dispositions

    def blind_outcome(results_json)
      results = JSON.parse(results_json)
      { ok: results.count { |r| %w[correct short_answer].include?(r["verdict"]) }, total: results.size }
    end

    def corrections_count(key)
      @corrections ||= Teacher::Corrections.call.then { |c| (c.short_answers + c.verdicts).map(&:item_key).tally }
      @corrections.fetch(key, 0)
    end
  end
end
