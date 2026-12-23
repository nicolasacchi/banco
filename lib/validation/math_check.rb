# frozen_string_literal: true

module Validation
  # E-MATH-PARSE (D-411): every formula between `$` of an item, as the student's page draws it. The page hands a formula to KaTeX (with mhchem for \ce and \pu); a
  # formula that KaTeX refuses, `\ce{CH2#CH}` (a `#` after a digit), is drawn as red source text, so it is an error here, as a formula of a lesson that KaTeX refuses is
  # E-LESSON-RENDER. The parse runs in the grader's Node worker (the same vendored KaTeX, the page's own options), once for the whole item, with the formulas
  # of the item's file and of every generated instance. No formula is evaluated: KaTeX reads a string and builds a tree.
  module MathCheck
    # Keys whose strings are no text the student reads as written: the key and the accepted answers, the tests, the rubric.
    SKIP = %w[answer accept errors tests rubric generator verify quote].freeze

    module_function

    # item: the parsed item.json; instances: the stored rows of ItemRunner (a generated one has a seed). Adds E-MATH-PARSE to +findings+.
    def call(item, instances, findings)
      found = []
      walk(item, "", nil, found)
      instances.each do |row|
        next unless row[:seed]

        %i[display solution hints].each { |key| walk(row[key], "/generated/#{key}", row[:seed], found) }
      end
      return if found.empty?

      texts = found.map { |_field, tex, _seed| tex }.uniq
      errors = Grading::Expression.worker.request("op" => "tex", "formulas" => texts)["errors"]
      bad = texts.zip(errors).to_h.compact
      found.each do |field, tex, seed|
        next unless bad.key?(tex)

        findings.add("E-MATH-PARSE", field, "the formula #{tex[0, 40].inspect} does not draw: #{bad[tex].sub(/\AKaTeX parse error: /, '')[0, 160]}", rule: "math-#{tex}", **{ seed: seed }.compact)
      end
    rescue Grading::Expression::Unavailable => e
      raise Roundtrip::Unavailable, e.message
    end

    # Collects [pointer, formula, seed] for every formula in the strings of +node+.
    def walk(node, pointer, seed, found)
      case node
      when String
        formulas(node).each { |tex| found << [ pointer, tex, seed ] }
      when Hash
        node.each { |key, value| walk(value, "#{pointer}/#{key}", seed, found) unless SKIP.include?(key.to_s) }
      when Array
        node.each_with_index { |value, i| walk(value, "#{pointer}/#{i}", seed, found) }
      end
    end

    # The formulas of +text+ as the page's markup parser (`inline` and `closing` of app/javascript/items/markup_parser.js) finds them, left to right: a `\$` is a
    # literal dollar and never opens or closes a formula, a `$` opens one that ends at the next unescaped `$` (a backslash takes the next character with it), an
    # empty pair is two literal dollars. What KaTeX is handed has its `\$` turned into `$`, as the page does.
    def formulas(text)
      found = []
      i = 0
      while i < text.length
        if text[i] == "\\" && text[i + 1] == "$"
          i += 2
        elsif text[i] == "$"
          stop = closing(text, i + 1)
          if stop && stop > i + 1
            found << text[(i + 1)...stop].gsub("\\$", "$").strip
            i = stop + 1
          else
            i += 1
          end
        else
          i += 1
        end
      end
      found
    end

    # Index of the next unescaped "$" at or after +from+, or nil.
    def closing(text, from)
      i = from
      while i < text.length
        if text[i] == "\\" then i += 2
        elsif text[i] == "$" then return i
        else i += 1
        end
      end
      nil
    end
  end
end
