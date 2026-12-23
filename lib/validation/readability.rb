# frozen_string_literal: true

module Validation
  # The readability lint of the Italian text an agent writes (A-06, the item brief
  # rule 6): every string under a key that ends in `_it`. Texts in the language
  # being taught (option texts, table cells, quotes) are not under such keys and
  # are not linted. Thresholds: config/banco/validation_rules.yml.
  #
  # Errors (E-READ with a rule name, E-PHRASE, E-MESSAGE) block approval;
  # warnings (W-GULPEASE, W-PASSAGE-READABILITY, W-ABSOLUTE, W-NEGATIVE-STEM,
  # W-DECIMAL-POINT, W-SELF-CERT) are shown to the reviewer and the teacher.
  module Readability
    MATH = /\$\$.+?\$\$|\$[^$\n]+\$/m
    BOLD = /\*\*(.+?)\*\*/m
    WORD = /[\p{L}\p{N}][\p{L}\p{N}'’_-]*/
    # U+2605 and U+2606 are the programme's own markers (star, empty star), not emoji (D-148).
    EMOJI = /[\u{1F000}-\u{1FAFF}\u{21A9}\u{21AA}\u{2600}-\u{2604}\u{2607}-\u{27BF}\u{2B00}-\u{2BFF}\u{FE0F}\u{200D}\u{20E3}]/
    ABBREVIATIONS = /(?:\b(?:m\.c\.m|m\.c\.d|c\.e)\.|(?<![-\p{L}])\b(?:ecc|es|sig|sigg|dott|prof|art|artt|pag|pagg|cfr|vs|n|nn|p\.es)\.)/i
    # Era abbreviations: a.C. and d.C. end a sentence only when a capital letter follows.
    ERAS = /(?<![\p{L}])[ad]\.\s?C\.(?!\s+\p{Lu}|\s*\z|\s*\n)/
    SECOLO = /(?<![\p{L}])sec\.(?=\s)/i
    # A dotted abbreviation (a.C., d.C., m.c.m.) is one word, not one per letter (D-155).
    DOTTED = /(?<![\p{L}\p{N}])\p{L}(?:\.\p{L})+\.?/
    ROMAN = /\A[IVXLCDM]+\z/
    # An acronym alone between parentheses, after the words it stands for: «prodotto interno lordo (PIL)» (D-324).
    PAREN_ACRONYM = /\(\s*\p{Lu}{3,}\s*\)/
    # The name of an error code or a warning, `W-MATCHING-JUDGE-ROWS`, `E-LESSON-RENDER`: a note of the author's answer names the rule it relies on (D-402).
    ERROR_CODE = /(?<![\p{L}\p{N}-])[EW](?:-[A-Z][A-Z0-9]*)+(?![\p{L}\p{N}-])/

    module_function

    # Lints one text. role: :stem, :message, :passage or :text. negation: false for the Italian of an instance sentence of a bilingual item (D-402): the sentence is
    # the material the student works on, its negation is the content, not the way the instruction is phrased (W-NEGATIVE-STEM). codes: true for the note of an answer
    # to a finding, which may name an error code (ERROR_CODE passes the ALL-CAPS rule, being one word for the sentence length too). quotes: true for the Italian of a
    # bilingual revision, and always for such a note: a «form» or «sentence» of the language it quotes is not counted in the length of a sentence.
    # absolute: false for a text that translates a line (the gloss of a dialogue line): its «never» is the line's, not a claim of the lesson (W-ABSOLUTE).
    def lint(text, field:, role:, findings:, negation: true, codes: false, quotes: false, absolute: true, stem_max: nil)
      return unless text.is_a?(String)

      plain = text.gsub(MATH, " m ")
      markup(plain, field, findings)
      emoji(plain, field, findings)
      caps(plain, field, findings, codes: codes)
      bold(text.gsub(MATH, " m "), field, findings)
      phrases(text, field, findings)
      sentences = sentences_of(strip_markup(quotes || codes ? without_quotations(plain) : plain))
      words = sentences.sum { |s| count_words(s) }
      max = Rules.get(:readability, :max_sentence_words)
      long = sentences.map { |s| count_words(s) }.max.to_i
      findings.add("E-READ", field, "a sentence has #{long} words (at most #{max})", rule: "sentence_length", words: long) if long > max
      stem_max ||= Rules.get(:readability, :max_stem_words)
      if role == :stem && words > stem_max
        findings.add("E-READ", field, "the instruction has #{words} words (at most #{stem_max})", rule: "stem_length", words: words)
      end
      if role == :message && sentences.size > Rules.get(:readability, :max_message_sentences)
        findings.add("E-MESSAGE", field, "the message has #{sentences.size} sentences (at most #{Rules.get(:readability, :max_message_sentences)})", sentences: sentences.size)
      end
      warnings(text, plain, sentences, words, field, role, findings, negation: negation, absolute: absolute)
    end

    # Walks a parsed JSON value and lints every *_it string by its key.
    # skip: keys whose text is in the language being taught (D-112): not linted. bilingual: the document is a bilingual item (D-402): the `stem_it` of an
    # instance's display is the Italian of a sentence, never the instruction. stem_max: the cap of an instruction when it is not the rule's own (a writing task, D-411).
    def lint_document(node, path, findings, skip: [], bilingual: false, codes: false, stem_max: nil)
      case node
      when Hash
        node.each do |key, value|
          field = "#{path}/#{key}"
          if skip.include?(key.to_s) && value.is_a?(String)
            next
          elsif value.is_a?(String) && key.to_s.end_with?("_it")
            lint(value, field: field, role: role_for(key.to_s), findings: findings, negation: !(bilingual && key.to_s == "stem_it" && path.end_with?("/display")) && key.to_s != "task_it", codes: codes, quotes: bilingual, stem_max: stem_max)
          elsif value.is_a?(Array) && key.to_s.end_with?("_it") && value.all?(String)
            # steps_it: a list of short texts, each linted on its own (D-216).
            value.each_with_index { |text, i| lint(text, field: "#{field}/#{i}", role: :text, findings: findings, codes: codes, quotes: bilingual) }
          elsif key.to_s != "quote"
            lint_document(value, field, findings, skip: skip, bilingual: bilingual, codes: codes, stem_max: stem_max)
          end
        end
      when Array
        node.each_with_index { |v, i| lint_document(v, "#{path}/#{i}", findings, skip: skip, bilingual: bilingual, codes: codes, stem_max: stem_max) }
      end
    end

    def role_for(key)
      case key
      when "stem_it", "task_it" then :stem # the task line of an instance is an instruction too (D-402): its length counts, but it is no stem the student answers (no W-NEGATIVE-STEM, D-403)
      when "message_it" then :message
      when "passage_it" then :passage
      else :text
      end
    end

    # ---- rules ---------------------------------------------------------------

    def markup(plain, field, findings)
      bad =
        if plain.match?(/<\/?[a-zA-Z!][^>]*>/) then "an HTML tag"
        elsif plain.match?(/(?<![*\w])\*(?![*\s])[^*\n]+?(?<![*\s])\*(?!\*)/) then "italics"
        elsif plain.match?(/(?<![\w])_(?![_\s])[^_\n]+?(?<![_\s])_(?![\w])/) then "italics"
        elsif plain.match?(/^\s{0,3}\#{1,6}\s/) then "a heading"
        elsif plain.match?(/`/) then "code quotes"
        elsif plain.match?(/\]\(/) || plain.match?(/\bhttps?:\/\//) then "a link"
        elsif plain.match?(/^\s*[-*+]\s+\S/) then "a bullet list (numbered lists only)"
        elsif plain.match?(/\|/) then "a table"
        elsif plain.match?(/~~/) then "strike-through"
        end
      findings.add("E-READ", field, "markup outside the allowed set (#{bad}): only **bold**, $math$, paragraphs and numbered lists", rule: "markup") if bad
    end

    def emoji(plain, field, findings)
      findings.add("E-READ", field, "an emoji or pictogram", rule: "emoji") if plain.match?(EMOJI)
    end

    # An acronym is a word the text talks about, not shouting: one inside a quotation, «ESO», passes wherever it stands (D-411).
    def caps(plain, field, findings, codes: false)
      allowed = Rules.list(:readability, :caps_allowlist)
      # A spreadsheet function name (SOMMA(, CONTA.SE) is a name, not shouting (D-095); so is an acronym that stands
      # alone inside parentheses (D-324) or inside a quotation. Outside them only the allowlist passes. The name of an error code passes in a note (codes).
      plain = plain.gsub(ERROR_CODE, " ") if codes
      word = plain.gsub(QUOTATION, " ").gsub(PAREN_ACRONYM, " ").scan(/\p{L}+(?![(\p{L}]|\.\p{L})/).find do |w|
        w.length >= 3 && w == w.upcase && w != w.downcase && !allowed.include?(w) && !w.match?(ROMAN)
      end
      findings.add("E-READ", field, "an ALL-CAPS word (#{word})", rule: "all_caps", word: word) if word
    end

    def bold(plain, field, findings)
      spans = plain.scan(BOLD).flatten
      max = Rules.get(:readability, :max_bold_spans)
      findings.add("E-READ", field, "#{spans.size} bold spans (at most #{max})", rule: "bold_spans", count: spans.size) if spans.size > max
      longest = spans.map { |s| count_words(s) }.max.to_i
      max_words = Rules.get(:readability, :max_bold_span_words)
      findings.add("E-READ", field, "a bold span has #{longest} words (at most #{max_words})", rule: "bold_span_length", words: longest) if longest > max_words
    end

    def phrases(text, field, findings)
      lower = text.downcase
      Rules.list(:readability, :banned_phrases).each do |phrase|
        findings.add("E-PHRASE", field, "banned phrase: #{phrase}", rule: phrase) if lower.match?(/(?<![[:alnum:]])#{Regexp.escape(phrase)}(?![[:alnum:]])/)
      end
    end

    # determiner, one noun, then solo/sola/soli/sole closing the phrase ("un giorno solo", "una volta sola").
    # "un solo ambiente", "una sola volta": "single" before the noun (D-197).
    SINGLE_BEFORE_NOUN = /\b(un|uno|una)\s+(?:solo|sola)\b/
    # "non danno solo energia", "non solo": "not only" is not an absolute claim (D-197); same clause, up to 3 words between.
    NOT_ONLY = /\bnon\s+(?:\p{L}+\s+){0,3}?(?:solo|soltanto)\b/
    # "quasi tutti", "quasi sempre", "quasi mai", "non sempre", "non tutti": a qualified claim leaves room for the exception, so it is no absolute word (D-402).
    QUALIFIED = /\b(?:quasi|praticamente|non)\s+(?:sempre|ovunque|tutti)\b|\bquasi\s+(?:mai|nessuno)\b/
    SINGLE_ADJECTIVE = /\b((?:un|uno|una|il|lo|la|i|gli|le|ogni|questo|questa|quel|quella)(?:'|\s+)\p{L}+)\s+(?:solo|sola|soli|sole)(?=\s*(?:[,.;:!?)]|\z)|\s+(?:non|si)\b)/

    def warnings(text, plain, sentences, words, field, role, findings, negation: true, absolute: true)
      body = strip_markup(plain)
      if role == :passage
        index = gulpease(body, sentences, words)
        if index && index < Rules.get(:readability, :passage_min_gulpease)
          findings.add("W-PASSAGE-READABILITY", field, "the passage has a Gulpease index of #{index.round} (below #{Rules.get(:readability, :passage_min_gulpease)})", index: index.round)
        end
      elsif words >= Rules.get(:readability, :min_gulpease_words)
        index = gulpease(body, sentences, words)
        if index && index < Rules.get(:readability, :min_gulpease)
          findings.add("W-GULPEASE", field, "Gulpease index #{index.round} (below #{Rules.get(:readability, :min_gulpease)})", index: index.round)
        end
      end
      lower = body.downcase.gsub(/\bda (?:solo|sola|soli|sole)\b/, " ")   # "by oneself", not "only" (D-094)
      lower = lower.gsub(SINGLE_ADJECTIVE, '\\1 ')                                 # "un giorno solo": "single", not "only" (D-189)
      lower = lower.gsub(SINGLE_BEFORE_NOUN, '\\1')
      lower = lower.gsub(NOT_ONLY) { |m| m.sub(/\s*\b(?:solo|soltanto)\z/, "") }
      lower = lower.gsub(QUALIFIED, " ")
      # A word inside «…» or “…” is a quoted form (the taught «mai»), not a claim; so is a negation there: it is the content being asked about, not the instruction.
      claim = lower.gsub(/«[^»]*»|“[^”]*”/, " ")
      if absolute && (w = Rules.list(:readability, :absolute_words).find { |a| claim.match?(/\b#{Regexp.escape(a)}\b/) })
        findings.add("W-ABSOLUTE", field, "an absolute word (#{w}) needs a counterexample check", word: w)
      end
      instruction = claim.gsub(/\$[^$]*\$/, " ")
      if role == :stem && negation && Rules.list(:readability, :negative_stem).any? { |re| instruction.match?(Regexp.new(re)) }
        findings.add("W-NEGATIVE-STEM", field, "the instruction is phrased as a negation")
      end
      if body.match?(/\d\.\d{1,2}(?!\d)/)
        findings.add("W-DECIMAL-POINT", field, "a decimal point where the Italian comma is expected")
      end
      if Rules.list(:readability, :self_cert).any? { |re| lower.match?(Regexp.new(re)) }
        findings.add("W-SELF-CERT", field, "self-certifying wording")
      end
    end

    # ---- helpers ---------------------------------------------------------------

    # A clock time (8:45, 12:05, and in English 10.00, 7.30: hour 0 to 24, minutes 00 to 59) is one token, not two numbers around a colon or a dot.
    CLOCK = /(?<![\p{L}\p{N}:.])(?:\d{1,2}:\d{2}|(?:2[0-4]|[01]?\d)\.[0-5]\d)(?![\p{L}\p{N}]|\.\d)/
    # The opening of a span ([[g:term]], [[time:...]], [[en|it:...]]) is markup, not a word: its letter is not counted.
    SPAN_OPEN = /\[\[[a-z]+(?:[_-][a-z]+)*(?:\|it)?:/

    # a glossary span [[g:term|words]] draws its words, not its term (D-412)
    GLOSS_ALIAS = /\[\[g:[^\]|]*\|/

    def count_words(text) = text.gsub(GLOSS_ALIAS, "[[g:").gsub(SPAN_OPEN, "").gsub(DOTTED, "x").gsub(CLOCK, "x").scan(WORD).size

    # A quotation, «...», “...” or "...": a form or a sentence the text talks about, which the cap on a sentence does not read word by word. An item and a lesson read the
    # same three (D-402): the level lint (Bilingual::QUOTED) leaves the same ones.
    QUOTATION = /«[^»]*»|“[^”]*”|"[^"\n]*"/

    # +text+ without its quotations; one that ends with a stop leaves it, so that the sentence ends there as before.
    def without_quotations(text) = text.gsub(QUOTATION) { |q| q.match?(/[.!?…]\s*[»”"]\z/) ? " . " : " " }

    def strip_markup(text) = text.gsub(BOLD, '\1').gsub(/^\s*\d+\.\s+/, "")

    # Sentences, with the usual abbreviations protected from the split.
    def sentences_of(text)
      protected = text.gsub(ABBREVIATIONS) { |m| m.tr(".", "\u0001") }
      protected = protected.gsub(ERAS) { |m| m.tr(".", "\u0001") }.gsub(SECOLO) { |m| m.tr(".", "\u0001") }
      protected.split(/(?<=[.!?…])\s+|\n+/).map { |s| s.tr("\u0001", ".").strip }.reject { |s| s.scan(WORD).empty? }
    end

    # The Gulpease index: 89 + (300 * sentences - 10 * letters) / words.
    def gulpease(body, sentences, words)
      return nil if words.zero? || sentences.empty?

      letters = body.scan(/\p{L}/).size
      89 + (300.0 * sentences.size - 10.0 * letters) / words
    end
  end
end
