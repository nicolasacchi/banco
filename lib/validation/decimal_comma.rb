# frozen_string_literal: true

module Validation
  # W-MATH-DECIMAL-COMMA (D-411): inside `$…$`, KaTeX draws a plain comma as punctuation and puts a space after it, so `$1,5$` reads «1, 5» (two numbers). A decimal is
  # written `1{,}5`. The pages rewrite a comma between two digits to `{,}` before KaTeX (items/decimal_comma.js, which this file mirrors) so the stored texts that already
  # hold the bare comma draw well; a NEW text should still be clean. A \ce{} or \pu{} group is left alone (mhchem reads its own text). A list inside a formula uses «;»
  # in our course («(2; 4)»), and a comma followed by a space is a list anyway: only a digit, a comma and a digit with no space between count.
  module DecimalComma
    FORMULA = FormulaSpace::FORMULA
    BARE = /\d,\d/
    CHEM = /\\(?:ce|pu)\s*\{/

    module_function

    # The tex of each inline formula of +text+ that writes a decimal with a bare comma.
    def bare(text)
      return [] unless text.is_a?(String) && text.include?("$") && text.include?(",")

      text.scan(FORMULA).filter_map { |(tex)| tex.strip if bare_tex?(tex) }
    end

    # Does the tex itself (no dollar signs) hold a digit, a comma and a digit outside a \ce{} or \pu{} group?
    def bare_tex?(tex) = outside_chemistry(tex).match?(BARE)

    # +tex+ with every \ce{…} and \pu{…} group (balanced braces) replaced by a space.
    def outside_chemistry(tex)
      out = +""
      i = 0
      while (m = CHEM.match(tex, i))
        out << tex[i...m.begin(0)] << " "
        i = group_end(tex, m.end(0))
      end
      out << tex[i..]
    end

    # The index after the brace that closes the group opened just before +from+ (the end of the string when it never closes).
    def group_end(tex, from)
      depth = 1
      j = from
      while j < tex.length
        case tex[j]
        when "\\" then j += 1
        when "{" then depth += 1
        when "}" then (depth -= 1).zero? and return j + 1
        end
        j += 1
      end
      tex.length
    end

    def message(tex, where)
      "#{where}: the formula $#{tex.to_s[0, 40]}$ writes a decimal with a bare comma, which KaTeX draws as a punctuation mark with a space after it («1, 5»): write the decimal comma as {,} ($1{,}5$)"
    end
  end
end
