# frozen_string_literal: true

module Lessons
  # The word counts of a lesson/2 as the dry run and a refusal print them (D-413), always and with the breakdown, so an author trims by the number and not by
  # trial. The same arithmetic as the validators (`Blocks.prose`, `Blocks.prose_words`, `Blocks.more_prose`, the target layer of a bilingual lesson), cut
  # card by card and block by block:
  #
  #   Lessons::WordReport.call(body) # => {"core" => {"words" => 482, "max" => 500}, "extra" => {...}, "cards" => [{"n" => 1, ..., "blocks" => [...]}], "counted" => "..."}
  #
  # A card's `words` is the prose of its blocks plus its title; `max` is the card cap (core cards only); a callout has its own cap. `more` is the prose of the
  # card's `more` blocks, which counts toward the extra depth and never toward the core. A block that holds no counted words is not listed.
  module WordReport
    COUNTED = "counted: the card title; text and callout text_it; summary points_it; mistake wrong_it, right_it and why_it; example step why_it; procedure step text_it; " \
              "cases text_it, condition_it and example_it of each case; legend role note_it. Never counted: a check and its hints, errors and explanations, the «Prova tu» " \
              "exercises (their text, why_it, hints and solution), an example's problem_it, do_it and result_it, a mistake's group_it, a code block, a table, a diagram or schema " \
              "and its labels, source, dialogue, reveal and oral blocks, the glossary, the front matter. " \
              "A `more` block counts toward the extra depth only. core = the core cards; extra = the extra cards plus the more blocks of the core cards."

    module_function

    def call(body)
      return nil unless body.is_a?(Hash) && body["schema"] == "banco.lesson/2"

      lang = body["bilingual"] == true ? Lang.target(body["subject"]) : nil
      cards = lang ? Parser2.target_view({ "cards" => body["cards"] }, lang)["cards"] : body["cards"].to_a
      rows = cards.select { |card| card.is_a?(Hash) }.map { |card| card_row(card) }
      core = rows.reject { |r| r["level"] == "extra" }
      {
        "core" => { "words" => core.sum { |r| r["words"] }, "max" => Validation::Rules.get(:lesson2, :max_words) },
        "extra" => { "words" => rows.select { |r| r["level"] == "extra" }.sum { |r| r["words"] } + core.sum { |r| r["more"] }, "max" => Validation::Rules.get(:lesson2, :extra_words) },
        "cards" => rows,
        "counted" => COUNTED
      }
    end

    def card_row(card)
      extra = card["level"] == "extra"
      blocks = card["blocks"].to_a.each_with_index.filter_map do |block, i|
        next unless block.is_a?(Hash)

        words = Blocks.prose(block).sum { |t| Blocks.words(t) }
        next if words.zero?

        row = { "n" => i + 1, "type" => block["type"], "words" => words }
        row["max"] = Validation::Rules.get(:lesson2, :callout_words) if block["type"] == "callout"
        row
      end
      row = { "n" => card["n"], "id" => card["id"], "level" => card["level"], "title_words" => Blocks.words(card["title_it"]), "words" => Blocks.prose_words(card), "blocks" => blocks }
      row["max"] = Validation::Rules.get(:lesson2, :max_card_words) unless extra
      more = Blocks.more_prose(card).sum { |t| Blocks.words(t) }
      row["more"] = more
      row
    end
  end
end
