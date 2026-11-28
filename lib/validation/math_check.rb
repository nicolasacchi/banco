# frozen_string_literal: true

module Validation
  # E-MATH-PARSE (D-411): every formula between `$` of an item, as the student's page draws it. The page hands a formula to KaTeX (with mhchem for \ce and \pu); a
  # formula that KaTeX refuses, `\ce{CH2#CH}` (a `#` after a digit), is drawn as red source text, so it is an error here, as a formula of a lesson that KaTeX refuses is
  # E-LESSON-RENDER. The parse runs in the grader's Node worker (the same vendored KaTeX, the page's own options), once for the whole item, with the formulas
  # of the item's file and of every generated instance. No formula is evaluated: KaTeX reads a string and builds a tree.
  module MathCheck
    # Keys whose strings are no text the student reads as written: the key and the accepted answers, the tests, the rubric.
    SKIP = %w[answer accept errors tests rubric generator verify quote].freeze
    # An instance of the page's own kind of spans: $...$ and $$...$$ (Readability::MATH).
    FORMULA = Readability::MATH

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
        node.scan(FORMULA).each { |span| found << [ pointer, strip(span), seed ] }
      when Hash
        node.each { |key, value| walk(value, "#{pointer}/#{key}", seed, found) unless SKIP.include?(key.to_s) }
      when Array
        node.each_with_index { |value, i| walk(value, "#{pointer}/#{i}", seed, found) }
      end
    end

    # The formula without its delimiters, as the markup parser hands it to KaTeX.
    def strip(span) = span.start_with?("$$") ? span[2..-3].strip : span[1..-2].strip
  end
end
