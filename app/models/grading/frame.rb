module Grading
  # The sentence a `___` blank sits in (D-339, D-352), read from the text the student was shown: the instance display's stem,
  # else the item's own stem (prompt.stem) when the blank is there. A bilingual item is read in its target language (Items::Text.stem), never in
  # the Italian translation. Pure: no database, no clock.
  #
  # The frame is the line of the text that holds the blank, after the last → before the blank, without the label before the
  # last colon that comes ahead of the blank («Negativa con will: She ___ the train.» is «She ___ the train.»); a colon inside a quotation (a "…" literal, «…», “…”) is not a label end. The prefix is the words before
  # the blank, the suffix the words after it. A bracketed cue right after the blank («___ (get)») is not a word of the
  # sentence. Words compare case-insensitively, without the punctuation around them, with the apostrophes made one mark
  # and the direction of an accent ignored (D-296). Outside the blank a wrong or missing accent is no error either (D-416): the words round the
  # blank compare with their diacritics folded (jardin for jardín), the blank keeps its own comparison. A line that is the instruction itself («… al posto di ___») is not a sentence
  # and does not count as a blank.
  #
  #   frame = Grading::Frame.from_stem("«La mia scuola non ha una biblioteca.» → My school ___ a library.")
  #   frame.part("My school doesn't have a library")  # => "doesn't have"
  #   frame.fill("doesn't have")                      # => "My school doesn't have a library."
  class Frame
    BLANK = /_{3,}/
    # «scrivi le parole che vanno al posto di ___»: the instruction names the blank, it is not the sentence that has one. In a bilingual item (D-402)
    # the instruction is in the language it teaches («Write the words in place of ___», «Escribe las palabras en lugar de ___»): the same line.
    INSTRUCTION = /(?:al[[:space:]]+posto[[:space:]]+di|in[[:space:]]+place[[:space:]]+of|en[[:space:]]+(?:el[[:space:]]+)?lugar[[:space:]]+de)[[:space:]]+_{3,}/i
    OPENING_APOSTROPHE = /\A(?:#{Closed::Text::APOSTROPHES.source}|')/
    # A colon followed by a space may end a label (D-418): the text up to the last one before the blank is the instruction, unless the answer holds it as the
    # sentence's own words («Para la videollamada: le doy las gracias ___ …»); see +Frame#wider+.
    LABEL_END = /:[[:space:]]/
    # The letter that is never folded away (año is not ano); a sentence written without it gets its own message (D-418).
    TILDE = "ñ"
    # A sentence ends at . ! ? … (a closing quote or bracket may follow) and a space; the blank's own sentence is read when the line holds several (D-421).
    SENTENCE_END = /[.!?\u2026]+[»\u201D"')]*/
    CUE = /(?<=_)[[:space:]]*\([^)]*\)/
    EDGE_PUNCTUATION = /\A[^\p{L}\p{N}]+|[^\p{L}\p{N}]+\z/
    # A word one letter off a word of the frame still counts as the frame's word (a plural, a typo) from this length.
    CLOSE_MIN_LETTERS = 4
    # An Italian word elided before a vowel (D-421): «l'___» is the article and the word that fills the blank. The token «l'ordine» of an answer is read as «l'» and
    # «ordine», on the frame's side as well, so «Pago l'___ subito.» meets «Pago l'ordine subito.»; the English contractions (don't, it's) are not in the list.
    ELIDED = /\A([^\p{L}\p{N}]*(?:l|dell|all|un|nell|sull|dall|quest|c|d)(?:#{Closed::Text::APOSTROPHES.source}|'))(?=\p{L})/i
    ELIDED_BEFORE = /(?<![\p{L}\p{N}])(?:l|dell|all|un|nell|sull|dall|quest|c|d)(?:#{Closed::Text::APOSTROPHES.source}|')\z/i

    attr_reader :prefix, :suffix, :before, :after, :wider

    class << self
      # The frame of what the student was shown for a spec: the instance's stem when it holds exactly one blank, else the
      # item's stem and the instance's together (the blank may sit in the item's own prompt). nil when there is not exactly one
      # blank in the sentences shown, or no word besides it.
      def for_spec(spec)
        instance = Items::Text.stem(spec.display)
        from_stem(instance) || from_stem([ spec.prompt_stem, instance ].grep(String).join("\n"))
      end

      # How many lines of +stem+ hold a blank, the instruction line («… in place of ___») not counted. More than one means that the frame cannot tell
      # the sentence from a line that names the blank in words it does not know (D-402: validation warns, W-LANG-FRAME-BLANK).
      def blank_lines(stem)
        stem.is_a?(String) ? plain(stem).lines.grep_v(INSTRUCTION).count { |l| l.match?(BLANK) } : 0
      end

      # The frame of a stem, or nil when the stem does not hold exactly one blank or the sentence has no word besides it.
      def from_stem(stem)
        return nil unless stem.is_a?(String)

        text = plain(stem).lines.grep_v(INSTRUCTION).join
        return nil unless text.scan(BLANK).size == 1

        line = text.lines.find { |l| l.match?(BLANK) }
        blank = line =~ BLANK
        arrow = line[0...blank].rindex("→")
        line = line[(arrow + 1)..] if arrow
        blank = line =~ BLANK
        # The sentence is what follows the last colon before the blank (the label before it is the instruction). D-418: a colon may also be inside the sentence
        # («Para la videollamada: le doy las gracias ___ …»), so the frames that keep the text before each earlier colon are tried first (+Frame#wider+).
        cuts = label_ends(line[0...blank])
        frame = built(line[(cuts.last || 0)..])
        return nil unless frame

        frame.wider = ([ 0 ] + cuts.first([ cuts.size - 1, 0 ].max)).filter_map { |from| built(line[from..]) }.freeze if cuts.any?
        frame.sentence = sentence_frame(line[(cuts.last || 0)..])
        frame
      end

      # Where a label may end in +head+ (the line before the blank): after each «: » that is not inside a quotation ("Totale: ", «…», “…”), because the
      # colon of a string literal or a quoted phrase belongs to the sentence (D-418).
      def label_ends(head)
        head.enum_for(:scan, LABEL_END).filter_map do
          at = Regexp.last_match.begin(0)
          Regexp.last_match.end(0) unless quoted?(head[0...at])
        end
      end

      # Whether the end of +text+ is inside a quotation: an odd number of straight quotes, or an opening «/“ with no closing » / ” after it.
      def quoted?(text)
        return true if text.count('"').odd?

        opening = text.rindex(/[«\u201C]/)
        !opening.nil? && (text.rindex(/[»\u201D]/) || -1) < opening
      end

      # The frame of the blank's own sentence in +line+ (from just after the sentence end before the blank, to the first sentence end after it, included), nil
      # when it is the whole line or has no word outside the blank (D-421). A «¡» or «¿» that opens the sentence stays with it.
      def sentence_frame(line)
        blank = line =~ BLANK
        starts = line[0...blank].enum_for(:scan, /#{SENTENCE_END.source}[[:space:]]+/).map { Regexp.last_match.end(0) }
        from = starts.last || 0
        stop = line.match(/#{SENTENCE_END.source}(?=[[:space:]]|\z)/, blank)&.end(0) || line.length
        return nil if from.zero? && stop >= line.rstrip.length

        built(line[from...stop])
      end

      # The frame of one line of the stem (the cue after the blank dropped), nil when no word is left outside the blank.
      def built(line)
        before, after = line.sub(CUE, "").split(BLANK, 2)
        frame = new(words(before), words(after), before: before.to_s.strip, after: after.to_s.strip)
        frame.prefix.empty? && frame.suffix.empty? ? nil : frame
      end

      # The word keys of a text: split at spaces, the punctuation around each word dropped, the empty ones left out.
      def words(text)
        text.to_s.split(/[[:space:]]+/).flat_map { |t| pieces(t).map { |_range, piece| key(piece) } }.reject(&:empty?)
      end

      # [[range in the token, text], ...]: a token is one piece, or two when it opens with an elided Italian word glued to the next one («l'ordine»).
      def pieces(token)
        cut = token[ELIDED, 1]&.length
        cut ? [ [ 0...cut, token[0...cut] ], [ cut...token.length, token[cut..] ] ] : [ [ 0...token.length, token ] ]
      end

      # A word key with its diacritics folded (D-416), the form the words outside the blank are compared in.
      def folded(key) = Closed::Text.fold_diacritics(key)

      def key(token, case_sensitive: false)
        t = Closed::Text.normalize(token.to_s, case_sensitive: case_sensitive).gsub(EDGE_PUNCTUATION, "")
        Closed::Text.fold_direction(t)
      end

      private

      # The markup of a stem (**bold**, [[en:span]]) is not part of the sentence.
      def plain(stem)
        stem.gsub(/\[\[(?:[a-z_]+(?:\|[a-z]+)?:)?/, "").gsub("]]", "").delete("*")
      end
    end

    # The frames with a longer label than this one's (none when the line has no colon before the blank), widest first.
    attr_writer :wider

    # The frame of the blank's own sentence when the line holds several (nil when it is the line itself), tried after the line's frames.
    attr_accessor :sentence

    # prefix, suffix: the word keys; before, after: the sentence's own text each side of the blank (no label, no cue).
    def initialize(prefix, suffix, before: "", after: "")
      @wider = [].freeze
      @prefix = prefix.freeze
      @suffix = suffix.freeze
      @folded_prefix = prefix.map { |w| self.class.folded(w) }.freeze
      @folded_suffix = suffix.map { |w| self.class.folded(w) }.freeze
      @before = before.to_s.freeze
      @after = after.to_s.freeze
    end

    # The whole sentence with +filler+ in the blank, as text. A filler that opens with an apostrophe ('s got) joins the word before it, and so does the
    # word after an elision («l'» + «ordine», D-421).
    def fill(filler)
      head, filler, tail = around(filler)
      "#{head}#{filler}#{tail}"
    end

    # [text before the blank, the filler, text after it], the pieces of #fill.
    def around(filler)
      filler = filler.to_s.strip
      head = before.empty? ? "" : (filler.match?(OPENING_APOSTROPHE) || before.match?(ELIDED_BEFORE) ? before : "#{before} ")
      tail = after.empty? || after.match?(/\A[[:punct:]]/) ? after : " #{after}"
      [ head, filler, tail ]
    end

    # The words the student typed between the frame's prefix and suffix, as typed, when she wrote the whole sentence
    # (at least one word between); else nil. The frame's words compare with their diacritics folded (D-416) unless +strict+.
    def part(answer, strict: false)
      wider.lazy.filter_map { |frame| frame.part(answer, strict: strict) }.first || own_part(answer, strict) || sentence&.part(answer, strict: strict)
    end

    # The frame of the sentence the answer is: the widest whose own words open the answer (a sentence that keeps the text before a colon), else this one, else the
    # blank's own sentence of a line of several when the answer is that one alone; this one when none fits.
    def fitting(answer)
      wider.find { |frame| frame.part(answer) } || (own_part(answer, false) ? self : nil) || (sentence if sentence&.part(answer)) || self
    end

    # The word of the frame, as written in the stem, whose ñ the answer leaves out («manana» for «mañana»), when that is the only thing wrong outside the blank; else nil.
    def missing_tilde(answer)
      wider.lazy.filter_map { |frame| frame.missing_tilde(answer) }.first || own_missing_tilde(answer) || sentence&.missing_tilde(answer)
    end

    def own_missing_tilde(answer)
      return nil unless (@folded_prefix + @folded_suffix).any? { |w| w.include?(TILDE) }

      tokens = tokens_of(answer)
      return nil if tokens.size < prefix.size + suffix.size + 1

      keys = tokens.map { |t| self.class.folded(t.last) }
      got = keys.first(prefix.size) + (suffix.empty? ? [] : keys.last(suffix.size))
      want = @folded_prefix + @folded_suffix
      return nil unless got.map { |k| k.tr(TILDE, "n") } == want.map { |k| k.tr(TILDE, "n") }

      lost = got.zip(want).find { |g, w| g != w && w.include?(TILDE) } or return nil
      written = "#{before} #{after}".split(/[[:space:]]+/).find { |word| self.class.folded(self.class.key(word)) == lost.last }
      (written || lost.last).gsub(EDGE_PUNCTUATION, "")
    end

    def own_part(answer, strict)
      tokens = tokens_of(answer)
      return nil if tokens.size < prefix.size + suffix.size + 1

      keys = strict ? tokens.map(&:last) : tokens.map { |t| self.class.folded(t.last) }
      want_prefix, want_suffix = strict ? [ prefix, suffix ] : [ @folded_prefix, @folded_suffix ]
      return nil unless keys.first(prefix.size) == want_prefix
      return nil unless suffix.empty? || keys.last(suffix.size) == want_suffix

      between = tokens[prefix.size...(tokens.size - suffix.size)]
      answer[between.first.first.begin...between.last.first.end]
    end

    # Did the answer count as the whole sentence only because a diacritic outside the blank was folded (D-416)?
    def accent_ignored?(answer) = !part(answer).nil? && part(answer, strict: true).nil?

    # How many different words of the frame (outside the blank) the answer holds, a word one letter off included, diacritics folded.
    def shared_words(answer)
      mine = self.class.words(answer).map { |w| self.class.folded(w) }.uniq
      (@folded_prefix + @folded_suffix).uniq.count { |w| mine.any? { |m| close?(m, w) } }
    end

    private :own_part, :own_missing_tilde

    private

    # [[range of the token in the text, its key], ...] for the tokens that hold a letter or a digit.
    def tokens_of(text)
      out = []
      text.to_s.scan(/\S+/) do |token|
        range = Regexp.last_match.begin(0)...Regexp.last_match.end(0)
        self.class.pieces(token).each do |part, piece|
          key = self.class.key(piece)
          out << [ (range.begin + part.begin)...(range.begin + part.end), key ] unless key.empty?
        end
      end
      out
    end

    def close?(a, b)
      return true if a == b

      [ a, b ].min_by(&:length).length >= CLOSE_MIN_LETTERS && Closed::Text.damerau(a, b) == 1
    end
  end
end
