# frozen_string_literal: true

module Lessons
  # An answer to an inline check in the texts the student read: his own (Lessons::CheckContest) and the right one (Lessons::Contests.questions).
  # The answer is in the check's stored ids and values, as its key is; an id with no text is given back as it is. nil when there are no words.
  #
  #   Lessons::CheckWords.call(check, { "l1" => "r2" })   # => "Marco – predicato"
  module CheckWords
    TEXT_KEYS = Blocks::Check::TEXT_KEYS

    module_function

    def call(check, answer)
      case check["component"]
      when "choice" then text(check["options"], answer)
      when "matching" then answer.is_a?(Hash) ? answer.map { |l, r| "#{text(check['left'], l) || l} – #{text(check['right'], r) || r}" }.join("; ") : nil
      when "span_select" then list(check["spans"], answer)&.join(", ")
      when "tiles" then list(check["tiles"], answer)&.join(" ") # the line he built, as the page's own sentence
      when "ordering" then list(check["items"], answer)&.join(" → ")
      when "select" then answer.is_a?(Array) ? SelectTargets.names(check, answer.map(&:to_s)).join(", ") : nil
      when "fraction" then answer.is_a?(Hash) ? Diagnosis::AnswerText.fraction(answer) : plain(answer)
      else plain(answer) # number, normalized_text: as typed
      end
    end

    def plain(answer) = answer.is_a?(String) || answer.is_a?(Numeric) ? answer.to_s : nil

    def list(entries, ids) = ids.is_a?(Array) ? ids.map { |id| text(entries, id) || id.to_s } : nil

    def text(entries, id)
      entry = Array(entries).find { |e| e["id"] == id.to_s } or return nil
      TEXT_KEYS.filter_map { |key| entry[key] }.first
    end
  end
end
