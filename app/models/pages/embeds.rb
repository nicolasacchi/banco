# The page blocks of a lesson/2 body: which page revisions a lesson revision pins (SPEC B4).
module Pages
  module Embeds
    module_function

    # [{card:, block:, key:, revision:, caption_it:, skill:, level:}] in card order.
    def of(body)
      Array(body["cards"]).flat_map do |card|
        Array(card["blocks"]).filter_map do |block|
          next unless block["type"] == "page"

          { card: card["n"], block: block["n"], key: block["page"], revision: block["revision"], caption_it: block["caption_it"], skill: block["skill"], level: card["level"] }
        end
      end
    end

    # What a stored lesson revision pins never changes (the ledger is append-only), so each one is read once in the life of the process: the menu asks
    # on every page, and the lessons are long. {lesson revision id => pins}, most of them empty. What was read in a transaction that is rolled back (a dry
    # run) is forgotten, as in LedgerReads: SQLite gives the ids of the rows that went away to the next ones. A test starts with none.
    PINS = Concurrent::Map.new

    # The same for many lesson revisions, without loading their texts (D-428, D-429): {lesson revision id => [{card:, block:, key:, revision:, caption_it:, skill:}]};
    # a lesson with no page is not in it.
    def of_revisions(lesson_revision_ids)
      unread = lesson_revision_ids.reject { |id| PINS.key?(id) }
      if unread.any?
        pins = read_pins(unread)
        ApplicationRecord.current_transaction.after_rollback { unread.each { |id| PINS.delete(id) } }
        unread.each { |id| PINS[id] = pins.fetch(id, []).freeze }
      end
      lesson_revision_ids.index_with { |id| PINS[id] }.reject { |_, pins| pins.empty? }
    end

    # One query for all of them; SQLite reads the pins inside the stored bodies.
    def read_pins(ids)
      columns = [ "card.value, '$.n'", "block.value, '$.n'", "block.value, '$.page'", "block.value, '$.revision'", "block.value, '$.caption_it'", "block.value, '$.skill'" ]
      rows = LessonRevision.where(id: ids).where("instr(lesson_revisions.body_json, ?) > 0", %("type":"page"))
                           .joins("JOIN json_each(lesson_revisions.body_json, '$.cards') AS card JOIN json_each(card.value, '$.blocks') AS block")
                           .where("json_extract(block.value, '$.type') = 'page'").order(:id, Arel.sql("card.key"), Arel.sql("block.key"))
                           .pluck(:id, *columns.map { |at| Arel.sql("json_extract(#{at})") })
      rows.group_by(&:first).transform_values { |list| list.map { |_, card, block, key, revision, caption, skill| { card: card, block: block, key: key, revision: revision, caption_it: caption, skill: skill } } }
    end
    private_class_method :read_pins

    def revision_ids(body) = of(body).filter_map { |e| e[:revision].is_a?(Integer) ? e[:revision] : nil }
  end
end
