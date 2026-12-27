module Writings
  # The task of a writing item as the student reads it (D-407, D-410): what «Scrivi tu» on the topic page and the item's shot draw, from the one reader.
  # stem and format are the language he studies when the item has the pair, else Italian; stem_tr and format_tr their Italian when it is a translation to
  # offer (the «Traduzione» button), nil otherwise. The format is the item's `answer_format_*`, the advice on how to write (tenses, connectives, register),
  # which the rubric grades and so he is told; nil when the item has none. `passage` is the text the task is about (D-445), `passage_tr` its Italian, which he gets only
  # after he has sent his text (the reading rule of D-402). `lang`, `format_lang` and `passage_lang` are the language of the text drawn (nil for Italian).
  #
  #   Writings::Prompt.of(body, "en")   # body: the parsed item revision; the language the subject teaches, or nil
  Prompt = Data.define(:stem, :stem_tr, :lang, :format, :format_tr, :format_lang, :passage, :passage_tr, :passage_lang, :length) do
    def self.of(body, lang)
      stem, stem_tr, stem_lang = sides(body["prompt"] || {}, "stem", lang)
      format, format_tr, format_lang = sides(body, "answer_format", lang)
      passage, passage_tr, passage_lang = sides(body, "passage", lang)
      new(stem: stem.to_s, stem_tr: stem_tr, lang: stem_lang, format: format, format_tr: format_tr, format_lang: format_lang,
          passage: passage, passage_tr: passage_tr, passage_lang: passage_lang, length: Writings::Length.of(body))
    end

    # [the text drawn, its Italian when it is a translation, the language of the text] of a pair.
    def self.sides(hash, base, lang)
      target = lang && hash["#{base}_#{lang}"].presence
      italian = hash["#{base}_it"].presence
      target ? [ target, italian, lang ] : [ italian, nil, nil ]
    end
    private_class_method :sides

    # The text he is given, for the teacher and the API: both layers of a bilingual one; nil when there is none.
    def passage_both = Items::Text.both(passage, passage_tr)

    # Whether the page has an Italian translation to offer for this task. +sent+: he has sent a text, so the Italian of the passage is there too.
    def translations?(sent: false) = !(stem_tr || format_tr || (passage_tr if sent)).nil?
  end
end
