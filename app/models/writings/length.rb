module Writings
  # How long a writing task asks the text to be, the range the student is shown (D-407, D-445): words for a text, lines for a program. The pair of
  # numbers is what makes a short_answer a writing task, and which pair it is says what he writes; every reader asks here.
  #
  #   Writings::Length.of(body)     # body: the parsed item revision; nil when it is no writing task
  #   Writings::Length.task?(body)
  class Length < Data.define(:unit, :min, :max)
    UNITS = %w[words lines].freeze

    def self.of(body)
      return nil unless body["kind"] == "short_answer"

      unit = UNITS.find { |u| body.key?("#{u}_min") }
      unit && new(unit: unit, min: body["#{unit}_min"], max: body["#{unit}_max"])
    end

    def self.task?(body) = !of(body).nil?

    def program? = unit == "lines"

    # The range under the item's own keys, for the API: {words_min:, words_max:} or {lines_min:, lines_max:}.
    def fields = { "#{unit}_min": min, "#{unit}_max": max }
  end
end
