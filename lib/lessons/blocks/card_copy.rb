# frozen_string_literal: true

module Lessons
  module Blocks
    # W-CHECK-ANSWER-IN-CARD (D-416): a choice, typed or tiles check whose key is printed in the same card before it, in a sentence of the text, a node of a
    # figure, a cell of a table or the card's title: the student can pass it by copying. W-CHECK-ANSWER-IN-DIAGRAM (a figure prints the whole answer) and
    # W-CHECK-ANSWER-IN-PROMPT (the check's own prompt) stay as they are; this one is the phrase that stands in the rest of the card.
    #
    # The key is the right option's text of a choice, the answer and the accepted values of a typed check (number, fraction and normalized_text), the
    # tiles of the answer joined in their order. Text is compared normalised (lowercase, accents folded, markup and punctuation dropped, one space between
    # words) and as whole words, one printed text at a time (a cell, a sentence, a node, never across two). Only a phrase is flagged: a key of fewer than
    # MIN_WORDS words (a number, «Milano», «il Po») is a word the card may rightly say, so it is never a hit; the check passes only for a key that the
    # card says in the same words, in a run. What stands after the check, or in the check's own block, is not read.
    module CardCopy
      CODE = "W-CHECK-ANSWER-IN-CARD"
      MIN_WORDS = 4
      TYPED = %w[number fraction normalized_text].freeze
      MARKUP = /\[\[(?:[a-z_]+(?:\|[a-z]+)?:)?|\]\]|\*\*|\$/

      module_function

      # Adds the warning for every hit of the card (+path+ is the card's JSON pointer).
      def card(card, path, ctx)
        hits(card, path).each do |hit|
          ctx.at(hit[:pointer], hit[:line], base: hit[:base]) do
            ctx.add(CODE, "answer", "the answer #{hit[:key].inspect} is written in the same card before the check (#{hit[:where]}): the student can copy it", key: hit[:key])
          end
        end
      end

      # [{pointer:, base:, line:, key:, where:, component:}] of the checks of a card whose key the card prints before them.
      def hits(card, path)
        seen = [ [ card["title_it"], "the title" ] ]
        out = []
        walk(card["blocks"].to_a, "#{path}/blocks") do |block, at|
          Truth.located_checks(block, at).each do |check, pointer, base|
            keys_of(check).each do |key|
              where = printed_in(key, seen)
              out << { pointer: pointer, base: base, line: block["line"], key: key, where: where, component: check["component"] } if where
            end
          end
          seen.concat(strings_of(block))
        end
        out.uniq { |h| [ h[:pointer], h[:key] ] }
      end

      # Every check of a lesson body: [{card:, block:, place:, key:, where:, component:}], 1-based card and block (the author's numbers).
      def scan(body)
        body["cards"].to_a.each_with_index.flat_map do |card, i|
          hits(card, "/cards/#{i}").map do |h|
            block = h[:pointer][%r{/blocks/(\d+)}, 1].to_i + 1
            { card: i + 1, block: block, place: Validation::Place.of(h[:pointer]), key: h[:key], where: h[:where], component: h[:component], title: card["title_it"] }
          end
        end
      end

      # Blocks in reading order, the ones inside a `more` block after it: yields the block and its pointer.
      def walk(blocks, path, &visit)
        blocks.each_with_index do |block, i|
          at = "#{path}/#{i}"
          visit.call(block, at)
          walk(block["blocks"].to_a, "#{at}/blocks", &visit) if block["type"] == "more"
        end
      end

      def keys_of(check)
        case check["component"]
        when "choice" then [ check["options"].to_a.find { |o| o["id"] == check["answer"] }&.fetch("text_it", nil) ]
        when *TYPED then ([ check["answer"] ] + check["accept"].to_a).grep(String)
        when "tiles"
          tiles = check["tiles"].to_a
          [ Array(check["answer"]).filter_map { |id| tiles.find { |t| t["id"] == id }&.values_at(*Blocks::Check::TEXT_KEYS)&.compact&.first }.join(" ") ]
        else []
        end.compact.select { |k| words(k).size >= MIN_WORDS }
      end

      # What a block prints for the student to read: its prose, the cells of a table, what a figure draws.
      def strings_of(block)
        list = Blocks.prose(block).map { |s| [ s, "a text of the card" ] }
        list += (block["header"].to_a + block["rows"].to_a.flatten).grep(String).map { |s| [ s, "a table cell" ] } if block["type"] == "table"
        list += Blocks.diagrams(block).grep(Hash).flat_map { |d| Truth.printed_strings(d) }.map { |s| [ s, "a figure of the card" ] }
        list
      end

      def printed_in(key, seen)
        needle = words(key)
        hit = seen.find { |text, _| (hay = words(text)).size >= needle.size && contains?(hay, needle) }
        hit&.last
      end

      def contains?(hay, needle) = hay.each_cons(needle.size).any?(needle)

      def words(text) = Truth.words(text.to_s.gsub(MARKUP, " "))
    end
  end
end
