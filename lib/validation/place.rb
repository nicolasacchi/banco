# frozen_string_literal: true

module Validation
  # The 1-based place of a JSON pointer: every index that follows a key of the lists below, named by it («card 7, block 2»). A pointer into the lesson/1 sections
  # (/sections/mistakes_it/0/1) or any other key has no place. Its own file, so Zeitwerk finds Validation::Place by name (a rake task does not eager load).
  module Place
    NAMES = {
      "cards" => "card", "blocks" => "block", "instances" => "instance", "exercises" => "exercise", "steps" => "step", "checks" => "check", "spans" => "span",
      "options" => "option", "items" => "item", "tiles" => "tile", "elements" => "element", "errors" => "error", "accept" => "accepted answer", "rows" => "row",
      "left" => "left row", "right" => "right entry", "nodes" => "node", "edges" => "edge", "parts" => "part", "cases" => "case", "roles" => "role",
      "hints" => "hint", "skills" => "skill", "refs" => "reference", "sub_items" => "sub item", "questions" => "question"
    }.freeze

    module_function

    def of(field)
      parts = field.to_s.split("/").reject(&:empty?)
      places = parts.each_cons(2).filter_map do |name, index|
        "#{NAMES[name]} #{index.to_i + 1}" if NAMES.key?(name) && index.match?(/\A\d+\z/)
      end
      places.empty? ? nil : places.join(", ")
    end
  end
end
