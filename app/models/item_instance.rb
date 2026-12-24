class ItemInstance < ApplicationRecord
  belongs_to :item_revision

  # What the states and the plans ask of thousands of instances, read from an index and never from the row (D-430). elements, left: how many elements of an
  # ordering or left rows of a matching the display has (0 for any other); own_hints: how many hints of its own the instance has (0: the item's are his).
  Facts = Data.define(:id, :item_revision_id, :fingerprint, :elements, :left, :own_hints) do
    # The size Diagnosis::Rules::V1.low_guess? asks for.
    def size(component)
      case component
      when "ordering" then elements
      when "matching" then left
      end
    end
  end
  FACTS_SQL = [ "json_array_length(display_json, '$.elements')", "json_array_length(display_json, '$.left')", "json_array_length(hints_json, '$.hints_en')",
                "json_array_length(hints_json, '$.hints_es')", "json_array_length(hints_json, '$.hints_it')", "json_array_length(hints_json)" ].freeze
  scope :by_facts, -> { from("item_instances INDEXED BY index_item_instances_on_facts") }

  # {instance id => Facts}.
  def self.facts(ids)
    Course::Reads.set(:instance_facts, ids) { |missing| read_facts(by_facts.where(id: missing)).index_by(&:id) }
  end

  # {revision id => [Facts]} by instance id, for every instance of the revisions.
  def self.facts_of(revision_ids)
    read_facts(by_facts.where(id: where(item_revision_id: revision_ids).select(:id))).sort_by(&:id).group_by(&:item_revision_id)
  end

  def self.read_facts(scope)
    scope.pluck(:id, :item_revision_id, :fingerprint, *FACTS_SQL.map { |sql| Arel.sql(sql) }).map do |id, revision_id, fingerprint, elements, left, *hints|
      Facts.new(id, revision_id, fingerprint, elements.to_i, left.to_i, hints.compact.first.to_i)
    end
  end
  private_class_method :read_facts

  # {id => instance}, each with its revision (without the files behind item.json): for the few whose text is read.
  def self.whole(ids)
    return {} if ids.empty?

    rows = where(id: ids).index_by(&:id)
    revisions = ItemRevision.without_files.where(id: rows.values.map(&:item_revision_id).uniq).index_by(&:id)
    rows.each_value { |row| row.association(:item_revision).target = revisions.fetch(row.item_revision_id) }
  end
end
