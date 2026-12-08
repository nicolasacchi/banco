module Grading
  module Closed
    # The number component: a numeric field with the Italian decimal comma. The
    # value is an exact Rational, never a Float. A dot is invalid unless the item
    # sets allow_dot (E-03).
    module Numbers
      # detail: the word of an extra_word refusal, as the student typed it (the message names it).
      class Invalid < StandardError
        attr_reader :code, :detail

        def initialize(code, detail = nil)
          @code = code
          @detail = detail
          super(code)
        end
      end

      # Every Unicode space (NBSP, thin, narrow, ideographic ...) is a space; invisible
      # format characters (ZWSP, ZWNJ, ZWJ, word joiner, BOM, soft hyphen) are removed;
      # every minus and plus look-alike (U+2212, U+2010-2015, small and full width,
      # superscript and subscript) is "-" or "+". Anything else that is not a digit,
      # sign, comma or dot stays and the answer is unparseable (invalid), never guessed.
      SPACES = /[[:space:]]/
      INVISIBLE = /[\u00AD\u200B-\u200D\u2060\uFEFF]/
      MINUSES = /[\u2212\u2010-\u2015\uFE63\uFF0D\u207B\u208B]/
      PLUSES = /[\uFE62\uFF0B\u207A\u208A]/
      # Italian thousands grouping: 5.300 or 5.300,50 (a dot every three digits).
      THOUSANDS = /\A[+-]?[1-9]\d{0,2}(?:\.\d{3})+(?:,\d+)?\z/
      # The same with spaces (8 800, 1 600 000): groups of exactly three digits (D-103).
      THOUSANDS_SPACED = /\A[+-]?[1-9]\d{0,2}(?:#{SPACES}\d{3})+(?:,\d+)?\z/
      # A harmless wrapper (D-295): one Latin letter and "=" at the start ("n = -2"), then one pair of
      # parentheses around the whole value ("(-2)"). Either, or both; never repeated, never nested.
      LETTER_PREFIX = /\A[A-Za-z]#{SPACES}*=#{SPACES}*/
      DECIMAL = /\A([+-])?(\d*)(?:([.,])(\d+))?\z/
      # a·10^n, a x 10^n, a×10^n, a*10^n, with ^{n} or a superscript exponent (form "scientific", D-093).
      SCIENTIFIC = /\A(.+?)#{SPACES}*[·⋅×x*]#{SPACES}*10#{SPACES}*\^#{SPACES}*\{?#{SPACES}*([+-]?)#{SPACES}*(\d+)#{SPACES}*\}?\z/i
      SUPERSCRIPTS = "⁰¹²³⁴⁵⁶⁷⁸⁹"
      MAX_EXPONENT = 400

      module_function

      def grade(spec, value)
        return Closed.invalid("unparseable") unless value.is_a?(String)

        members = Equation.members(value)
        members ? written(spec, members) : graded(spec, value)
      rescue Invalid => e
        Closed.invalid(e.code, detail: e.detail)
      end

      # An answer written in full (D-362, Equation): «x = 7,4», «5+4 = 9», «5+4 = 9 = 9». The last member is graded as if it
      # stood alone, so a wrong value stays wrong (and an unreadable one unreadable). It counts only when the left side is accepted
      # (a letter, the expression shown) or the answer is a chain, and every member before the last equals the key; one that does
      # not makes the answer wrong. A member that is not a number is unreadable. A slash stays unreadable, as in a bare number (D-295).
      def written(spec, members)
        *before, last = members
        left_ok = Equation.left_side?(spec, before.first)
        raise Invalid, "unreadable_number" unless left_ok || before.size > 1

        steps = (left_ok ? before.drop(1) : before).map { |member| read(spec, member).first } # a step that is not a number: unreadable, whatever the last says
        result = graded(spec, last)
        return result unless %w[correct wrong_form].include?(result.verdict)

        steps.all? { |value| key?(spec, value) } ? result : Closed.result("wrong", normalized: result.normalized)
      end

      def graded(spec, value)
        answer, written_scientific = read(spec, value)
        normalized = format(answer)
        if key?(spec, answer)
          if spec.form.include?("scientific") && !scientific_shape?(answer, written_scientific)
            Closed.result("wrong_form", form_violations: [ "scientific_notation" ], normalized: normalized)
          else
            Closed.result("correct", normalized: normalized)
          end
        else
          codes = error_codes(spec, answer)
          Closed.verdict_for_errors(codes, normalized: normalized)
        end
      end

      # [Rational, written_as_a·10^n] of a text, by the item's own rules (the form scientific, the unit, the dot, the thousands).
      def read(spec, text)
        text = without_item_unit(spec, text)
        grouped = english_grouped(spec, text)
        return [ grouped, false ] if grouped
        if spec.form.include?("scientific")
          parse_scientific(text, allow_dot: spec.allow_dot, unit: spec.unit, thousands: spec.thousands)
        else
          [ parse(text, allow_dot: spec.allow_dot, unit: spec.unit, thousands: spec.thousands), false ]
        end
      end

      # English writes 1,704 and 12,500 (D-402, round 8): in an english item with `thousands: true` a comma that groups exactly three digits, with no other
      # separator, is grouping, so 1,704 is 1704. 1,5 stays 1.5. When the number read as a decimal is itself right (the key is 1.704), it stays the decimal.
      # nil when the rule does not apply to the text.
      ENGLISH_GROUPED = /\A[+-]?[1-9]\d{0,2}(?:,\d{3})+\z/

      def english_grouped(spec, text)
        return nil unless spec.thousands && spec.subject == "english" && !spec.form.include?("scientific")

        s = clean(text)
        return nil unless s.match?(ENGLISH_GROUPED)

        decimal = begin
          parse(s, allow_dot: spec.allow_dot, unit: spec.unit, thousands: true)
        rescue Invalid
          nil
        end
        return nil if decimal && key?(spec, decimal)

        parse(s.delete(","), allow_dot: spec.allow_dot, unit: spec.unit, thousands: true)
      end

      # A number followed by a word: «2 minuti», «2minuti», «n = 2 metri» (D-386). The word of the item itself (its stems, answer format
      # or solution say it, as a plural or a singular) is dropped and the number is graded; the recorder adds the note. Any other word
      # is refused with a message that names it. The item's own `unit`, % and «percento» are not touched here (D-107, D-317).
      TRAILING_WORD = /\A(.*\d)#{SPACES}*(\p{L}+)\.?\z/m
      NOT_A_UNIT = /\Aper#{SPACES}*cento\z/i
      # Words that follow a number in a stem without being a unit («5 più 2»).
      FUNCTION_WORDS = %w[più meno per diviso fratto elevato elevata alla alle del dei della delle dal dai nel con tra fra una uno che sono fanno vale uguale].freeze
      # A word after a number («dura 5 minuti», «2minuti»; a $math$ part counts as a number), after «quanti/quante/quanto/quanta»
      # («quanti minuti»), or after «espresso in» («espresso in metri»).
      UNIT_CONTEXT = /(?:\d[\d.,]*#{SPACES}*|\b(?:quant[aeio]|espress[oa]\s+in|misurat[oa]\s+in)#{SPACES}+)(\p{L}{3,})/i

      # [number text, word] of an answer that ends with a word after a number; nil when it does not, or when the item's own unit is there.
      def split_trailing_word(spec, text)
        s = clean(text)
        return nil if strip_unit(s, spec.unit) != s

        m = TRAILING_WORD.match(s)
        m && !m[2].match?(NOT_A_UNIT) ? [ m[1], m[2] ] : nil
      end

      # The word the student wrote after the number when it is one the item itself uses; nil otherwise.
      def own_unit_word(spec, text)
        _, word = split_trailing_word(spec, text)
        word if word && item_unit?(spec, word)
      end

      def without_item_unit(spec, text)
        number, word = split_trailing_word(spec, text)
        return text unless word
        raise Invalid.new("extra_word", word) unless item_unit?(spec, word)

        number
      end

      def item_unit?(spec, word)
        wanted = unit_key(word)
        spec.item_texts.any? do |text|
          text.gsub(/\$[^$]*\$/, " 0 ").scan(UNIT_CONTEXT).flatten.any? { |w| !FUNCTION_WORDS.include?(w.downcase) && unit_key(w) == wanted }
        end
      end

      # The word without its ending, so that minuto and minuti, ora and ore, metro and metri are one: a vowel off a word of 4 letters or more,
      # a, e off one of 3. An invariable word (euro, sport) is the word itself.
      def unit_key(word)
        w = word.unicode_normalize(:nfc).downcase
        w.length >= 4 ? w.sub(/[aeio]\z/, "") : w.sub(/[ae]\z/, "")
      end

      # The key, or a value the item accepts as right.
      def key?(spec, answer) = answer == expected_value(spec.answer) || accepted?(spec.accept, answer)

      # Declared errors that match: exact, or (round_to: n, D-135) any answer that rounds half up
      # to the declared value at n decimals. The key is graded before this, so it always wins.
      def error_codes(spec, answer)
        Array(spec.errors).select { |e| error_match?(e, answer) }.map { |e| e["code"] }.uniq
      end

      def error_match?(error, answer)
        declared = expected_value(error["value"])
        n = error["round_to"]
        n.nil? ? declared == answer : declared.round(n, half: :up) == answer.round(n, half: :up)
      rescue ArgumentError, TypeError, ZeroDivisionError
        false
      end

      # Extra exact values the item accepts as right (a convention the teacher left open).
      def accepted?(accept, answer)
        Array(accept).any? { |v| expected_value(v) == answer rescue false }
      end

      # [Rational, written_as_a·10^n]. Without the notation the text is read as a plain number.
      def parse_scientific(text, allow_dot:, unit:, thousands: false)
        s = strip_unit(clean(text), unit).sub(/10([-+]?[#{SUPERSCRIPTS}]+)\z/) { "10^#{Regexp.last_match(1).tr(SUPERSCRIPTS, '0123456789')}" }
        m = SCIENTIFIC.match(s)
        return [ parse(s, allow_dot: allow_dot, thousands: thousands), false ] unless m

        exponent = m[3].to_i
        raise Invalid, "number_too_large" if exponent > MAX_EXPONENT

        mantissa = parse(m[1], allow_dot: allow_dot, thousands: thousands)
        exponent = -exponent if m[2] == "-"
        [ mantissa * Rational(10)**exponent, mantissa ]
      end

      # The declared form: 1 <= |a| < 10 for a·10^n; a plain number only when it is already in that range.
      def scientific_shape?(value, mantissa)
        mantissa = value if mantissa == false
        mantissa.zero? || (mantissa.abs >= 1 && mantissa.abs < 10)
      end

      # The item's unit at the end of the answer is dropped. The match is exact first, then
      # compatibility-folded on the tail only (NFKC: "cm3" and "cm\u00B3" are the same unit, D-107);
      # the digits before the tail are never folded, so a superscript exponent stays itself.
      def strip_unit(s, unit)
        return s unless unit.present?

        s = strip_scale_currency(s, unit)
        return s.delete_suffix(unit).gsub(/#{SPACES}+\z/, "") if s.end_with?(unit)

        word = strip_unit_word(s, unit)
        return word if word

        folded = unit.unicode_normalize(:nfkc)
        (1..[ s.length, unit.length + 2 ].min).each do |k|
          next unless s[-k..].unicode_normalize(:nfkc) == folded

          return s[0...-k].gsub(/#{SPACES}+\z/, "")
        end
        strip_leading_euro(strip_unit_alias(s, unit), unit)
      end

      # A scale unit (mila, milioni, miliardi) may be followed by the currency (D-418): «950 miliardi di euro», «950 miliardi euro», «950 miliardi €», «950 miliardi di €».
      SCALE_UNITS = %w[mila milioni miliardi].freeze

      def strip_scale_currency(s, unit)
        return s unless SCALE_UNITS.include?(unit.strip.downcase)

        s.sub(/(#{Regexp.escape(unit)})#{SPACES}*(?:di#{SPACES}+)?(?:euro|€)\z/i, '\1')
      end

      # A declared unit that is a word of three letters or more (anni, metri, miliardi) is the same word in any case and in the singular or the plural (D-418):
      # «45 Anni», «45 anno», «300 ANNI» are «45 anni». The number stays what is left; a letter before the word is no unit («45 migliaia» is not «mila»).
      UNIT_WORD = /\A(.*\d)#{SPACES}*(\p{L}{3,})\z/m

      def strip_unit_word(s, unit)
        return nil unless unit.match?(/\A\p{L}{3,}\z/)

        m = UNIT_WORD.match(s)
        m && unit_key(m[2]) == unit_key(unit) ? m[1].gsub(/#{SPACES}+\z/, "") : nil
      end

      # A declared unit «€» (or «euro», the same unit) may also come first, as Italians write it (D-416): «€ 273,00», «€273», «-€ 273». Nothing else changes.
      def strip_leading_euro(s, unit)
        return s unless %w[€ euro].include?(unit.strip.downcase)

        rest = s.sub(/\A([+-]?)#{SPACES}*€#{SPACES}*/, '\1')
        rest.empty? || rest == s ? s : rest
      end

      # Other ways to write a declared unit (D-416): the degree sign alone, spaced or as a word stands for a temperature in degrees Celsius («50°»,
      # «50 gradi»), the word alone for a degree of latitude or longitude. Longest first; the word needs a number or a space before it, never a letter.
      UNIT_ALIASES = {
        "°c" => [ "gradi centigradi", "gradi celsius", "° C", "gradi", "°" ],
        "°" => [ "gradi" ],
        # € and euro are one unit, in an item and in a lesson check alike (D-416): a lesson check has no stem that says «euro» for item_unit? to read
        "€" => [ "euro" ],
        "euro" => [ "euro", "€" ]
      }.freeze

      def strip_unit_alias(s, unit)
        UNIT_ALIASES.fetch(unit.gsub(/#{SPACES}+/, "").downcase, []).each do |name|
          rest = s.sub(/#{SPACES}*#{Regexp.escape(name)}\z/i, "")
          return rest if rest != s && !rest.empty? && !rest.match?(/\p{L}\z/)
        end
        s
      end

      # Italian text -> Rational. Raises Invalid(code): empty, use_comma, thousands_separator,
      # ambiguous_mixed_number, unparseable. +thousands+ (the `thousands: true` option of an item or a lesson check, WAVE2 2.11, D-418): a dot or a space that
      # groups exactly three digits (every group after the first has three) before the decimal comma is a separator, so 1.115,00 and 1 115,00 are 1115; without
      # the option both ask for a retype.
      def parse(text, allow_dot: false, unit: nil, thousands: false)
        s = strip_percent(strip_unit(clean(text), unit))
        raise Invalid, "empty" if s.empty?
        s = unwrap(s)
        t = s.sub(/\A([+-])#{SPACES}+/, '\1')
        if t.match?(THOUSANDS_SPACED)
          raise Invalid.new("thousands_separator", without_separators(t)) unless thousands

          s = t = t.gsub(SPACES, "") # D-418: 5 100, 1 600 000 (a space, a thin or a non-breaking one) groups the digits when the item allows the thousands
        end
        raise Invalid, "ambiguous_mixed_number" if s.match?(/\d#{SPACES}+[\d,.]/)

        if t.match?(THOUSANDS) && thousands && !allow_dot
          t = t.delete(".")
        elsif t.match?(THOUSANDS) && !allow_dot
          raise Invalid.new("thousands_separator", without_separators(t))
        end

        m = DECIMAL.match(t)
        raise Invalid, "unreadable_number" if m.nil? || (m[2].empty? && m[4].nil?)
        raise Invalid, "unreadable_number" if m[2].empty? && m[3].nil?
        # A dot that cannot group thousands (0.03125, 5865.2, 12.5) is a decimal comma typed
        # with the wrong key (D-317); 1.250 was refused above as ambiguous and still is.

        sign = m[1] == "-" ? -1 : 1
        integer = m[2].empty? ? "0" : m[2]
        sign * Rational("#{integer}#{".#{m[4]}" if m[4]}")
      end

      # The student's own number with the dots and spaces that group its digits dropped: what the message of thousands_separator shows (D-416).
      def without_separators(t) = t.gsub(/[.[:space:]]/, "")

      # A trailing % or "percento" (with or without a space) is dropped: 45% is 45 (D-317).
      PERCENT = /#{SPACES}*(?:%|per#{SPACES}*cento)\z/i

      def strip_percent(s)
        stripped = s.sub(PERCENT, "")
        stripped.empty? ? s : stripped
      end

      # "n = -2", "(-2)", "n = (-2)" -> "-2". Text that is left empty by the strip is unreadable.
      def unwrap(s)
        s = s.sub(LETTER_PREFIX, "")
        if (m = /\A\((.*)\)\z/m.match(s)) && !m[1].match?(/[()]/)
          s = m[1].gsub(/\A#{SPACES}+|#{SPACES}+\z/, "")
        end
        raise Invalid, "unreadable_number" if s.empty?

        s
      end

      # Unicode look-alikes made plain, invisible characters dropped, edges trimmed.
      def clean(text)
        text.to_s.unicode_normalize(:nfc).gsub(INVISIBLE, "").gsub(MINUSES, "-").gsub(PLUSES, "+").gsub(/\A#{SPACES}+|#{SPACES}+\z/, "")
      end

      # A key value: JSON number, "7/2", "3,5", "3.5", or {"n","d"}.
      def expected_value(value)
        case value
        when Integer then Rational(value)
        when Float then Rational(value.to_s)
        when Hash then Rational(Integer(value["n"]), Integer(value["d"]))
        when String
          s = value.strip.gsub(MINUSES, "-").tr(",", ".")
          Rational(s)
        else raise ArgumentError, "not a number: #{value.inspect}"
        end
      end

      def format(rational)
        rational.denominator == 1 ? rational.numerator.to_s : "#{rational.numerator}/#{rational.denominator}"
      end
    end
  end
end
