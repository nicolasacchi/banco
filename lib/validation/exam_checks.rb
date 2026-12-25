# frozen_string_literal: true

module Validation
  # The checks of an exam paper (banco.exam/1, D-436), at the submit, the dry run and over the fixtures: the schema, what the schema cannot say (the
  # points, the answers, the pairs of a paper in another language, the topics), the markup of every text and the figures. Nothing is written.
  #
  #   Validation::ExamChecks.call(body, subject: subject)   # => Findings; subject: the Subject of the key
  module ExamChecks
    TOTAL = 100
    # The fields that hold blocks (paragraphs and lists); every other text is one line.
    BLOCK_FIELD = %r{/(?:instructions|solution|model)_(?:it|en|es)\z|/explain/(?!.*/title_it\z)|/(?:questions/\d+|passage)/text_(?:it|en|es)\z|/teacher_notes_it\z}
    # Not markup: names, codes and the figures, which have their own checks.
    PLAIN = %w[schema key subject origin lang id kind label answer source_it topics figure solution_figure].freeze
    REFUSED_NODES = { "role" => "a colour role", "link" => "a link", "gloss" => "a glossary term" }.freeze
    WARNED_PAIRS = %w[title instructions model].freeze
    TERMS_FILE = "BANCO_HYGIENE_TERMS_FILE"

    module_function

    def call(body, subject:)
      findings = Findings.new
      return findings unless SchemaCheck.call("exam", body, findings)

      Run.new(body, subject, findings).call
      findings
    end

    class Run
      def initialize(body, subject, findings)
        @body = body
        @subject = subject
        @findings = findings
        @lang = body["lang"]
      end

      def call
        names
        points
        @body["parts"].each_with_index do |part, i|
          part["questions"].each_with_index { |question, k| question(question, "/parts/#{i}/questions/#{k}") }
        end
        language
        texts(@body, "") { |text, path| markup(text, path) }
        verses
        hygiene
      end

      private

      def add(code, path, message, rule: code) = @findings.add(code, path, message, rule: "#{rule}#{path}")

      def names
        add("E-EXAM-ID", "/key", "the key #{@body['key']} is not of the subject #{@body['subject']}") unless @body["key"].start_with?("#{@body['subject']}.")
        add("E-EXAM-ID", "/subject", "the paper is of #{@body['subject']}, submitted for #{@subject.key}") unless @body["subject"] == @subject.key
        repeated(@body["parts"].map { |part| part["id"] }).each { |id| add("E-EXAM-ID", "/parts", "two parts are #{id}", rule: id) }
        ids = @body["parts"].flat_map { |part| part["questions"].map { |q| q["id"] } }
        repeated(ids).each { |id| add("E-EXAM-ID", "/parts", "two questions are #{id}", rule: id) }
        each_question { |q, part, path| add("E-EXAM-ID", "#{path}/id", "#{q['id']} is in the part #{part['id']}: its id starts with #{part['id']}") unless q["id"].start_with?(part["id"]) }
      end

      def points
        sum = @body["parts"].sum { |part| part["points"] }
        add("E-EXAM-POINTS", "/parts", "the parts make #{sum} points, not #{TOTAL}") unless sum == TOTAL
        @body["parts"].each_with_index { |part, i| part_points(part, "/parts/#{i}") }
        each_question do |q, _, path|
          given = q["rubric"].sum { |r| r["points"] }
          add("E-EXAM-POINTS", "#{path}/rubric", "#{q['id']}: the rubric makes #{given} points, not #{q['points']}") unless given == q["points"]
        end
      end

      def part_points(part, path)
        each = part["questions"].map { |q| q["points"] }
        choose = part["choose"]
        if choose.nil?
          add("E-EXAM-POINTS", "#{path}/points", "the questions of part #{part['id']} make #{each.sum} points, not #{part['points']}") unless each.sum == part["points"]
        elsif each.uniq.size > 1 || choose >= each.size || each.first * choose != part["points"]
          add("E-EXAM-POINTS", "#{path}/choose", "part #{part['id']}: he answers #{choose} of #{each.size} questions, so they all have the same points and #{choose} of them make #{part['points']}")
        end
      end

      def question(q, path)
        answer(q, path)
        solution(q, path)
        explain(q, "#{path}/explain")
        repeated(Array(q["items"]).map { |item| item["label"] }).each { |label| add("E-EXAM-ID", "#{path}/items", "#{q['id']}: two items are #{label}", rule: label) }
        repeated(Array(q["options"]).map { |option| option["id"] }).each { |id| add("E-EXAM-ID", "#{path}/options", "#{q['id']}: two options are #{id}", rule: id) }
        %w[table solution_table].each { |key| table(q[key], "#{path}/#{key}", q["id"]) if q[key] }
        figure(q["figure"], "#{path}/figure") if q["figure"]
        case (drawn = q["solution_figure"])
        when Array then drawn.each_with_index { |data, i| figure(data, "#{path}/solution_figure/#{i}") }
        when Hash then figure(drawn, "#{path}/solution_figure")
        end
        q["topics"].each_with_index do |key, i|
          add("E-EXAM-TOPIC", "#{path}/topics/#{i}", "#{q['id']}: #{key} is not a topic of the latest course map of #{@subject.key}") unless topics.include?(key)
        end
      end

      def answer(q, path)
        case q["kind"]
        when "choice"
          ids = Array(q["options"]).map { |option| option["id"] }
          add("E-EXAM-ANSWER", "#{path}/answer", "#{q['id']}: the answer #{q['answer'].inspect} is no option (#{ids.join(', ')})") unless ids.include?(q["answer"])
        when "true_false"
          add("E-EXAM-ANSWER", "#{path}/answer", "#{q['id']}: the answer is true or false") unless [ true, false ].include?(q["answer"])
          add("E-EXAM-ANSWER", "#{path}/options", "#{q['id']}: options are for a choice") if q.key?("options")
        else
          %w[answer options].each { |key| add("E-EXAM-ANSWER", "#{path}/#{key}", "#{q['id']}: #{key} is not for a question of kind #{q['kind']}") if q.key?(key) }
        end
      end

      def solution(q, path)
        if q["kind"] == "text"
          add("E-EXAM-ANSWER", "#{path}/model_it", "#{q['id']}: a text needs a model answer") unless q.key?("model_it")
          add("E-EXAM-ANSWER", "#{path}/words", "#{q['id']}: a text needs its range of words, from the smaller to the larger") unless q["words"] && q["words"].first <= q["words"].last
        elsif !q.key?("solution_it")
          add("E-EXAM-ANSWER", "#{path}/solution_it", "#{q['id']}: the worked solution is missing")
        end
      end

      # ---- the guided explanation (D-437) -----------------------------------------------------------------------------

      # A part for each item, short sentences, no word that says how easy it is. An item may go on in a second part with its letter again, and a part may
      # belong to no item (a plan, the rereading): then its title says what it is.
      def explain(q, path)
        labels = Array(q["items"]).map { |item| item["label"] }
        parts = q["explain"]["parts"]
        given = parts.map { |part| part["label"] }
        missing = given.any? ? given.compact.uniq != labels : q["kind"] == "open" && labels.size > 1
        add("E-EXAM-EXPLAIN", "#{path}/parts", "#{q['id']}: a part for each item, with its label and in the same order (items #{labels.join(', ').presence || 'none'}, parts #{given.compact.join(', ').presence || 'without label'})", rule: "labels") if missing
        parts.each_with_index do |part, i|
          next if parts.one? || part.key?("title_it") || (part["label"] && given.index(part["label"]) == i)

          add("E-EXAM-EXPLAIN", "#{path}/parts/#{i}", "#{q['id']}: part #{i + 1} has no letter, or the letter of a part before: it needs a title_it of three or four words", rule: "title")
        end
        texts(q["explain"], path) { |text, at| at.end_with?("/work_it") ? passages(text, at, q["id"]) : readable(text, at, q["id"]) }
      end

      # What he writes on the sheet has one passage a paragraph: the markup joins two lines of one paragraph into one.
      def passages(text, path, id)
        joined = text.split(/\n\s*\n/).find { |block| block.strip.lines.size > 1 && !block.strip.match?(/\A(?:-|\d+\.)\s/) } or return
        add("W-EXAM-EXPLAIN", path, "#{id}: two lines of one paragraph are drawn on one line: leave a blank line between two passages («#{joined.strip.first(60)}»)")
      end

      def readable(text, path, id)
        max = Rules.get(:exam, :explain, :max_sentence_words)
        plain = text.gsub(/\[\[code:.*?\]\]/, " x ").gsub(/\$[^$]*\$/, " x ").delete("*")
        plain.split(/(?<=[.!?:;])\s+|\n+/).each_with_index do |sentence, n|
          words = sentence.split.size
          add("E-EXAM-EXPLAIN", path, "#{id}: a sentence of #{words} words (#{max} at most): «#{sentence.strip.first(70)}»", rule: "words-#{n}") if words > max
        end
        easy = Rules.get(:exam, :explain, :easy_words).find { |word| text.match?(/(?<!\p{L})(?<!non )#{word}(?!\p{L})/i) } # «non basta» is a fact
        add("E-EXAM-EXPLAIN", path, "#{id}: «#{easy}» tells a reader who is stuck that it is easy: say what to do", rule: "easy") if easy
      end

      def table(data, path, id)
        width = data["header_it"].size
        data["rows_it"].each_with_index { |row, i| add("E-EXAM-TABLE", "#{path}/rows_it/#{i}", "#{id}: the row has #{row.size} cells, the header #{width}") unless row.size == width }
      end

      # ---- figures ------------------------------------------------------------------------------------------------

      # A figure of a paper in another language is checked as it is drawn: the text of the sheet in the slots, its Italian apart.
      def figure(data, path)
        type = data["type"]
        return add("E-EXAM-FIGURE", path, "the figure #{type} is not available (config/banco/lesson_types.yml)") unless Lessons::Types.available?(:diagram, type)

        return add("E-EXAM-FIGURE", "#{path}/states", "a paper is printed: a figure has no states (more drawings are a list in solution_figure)") if data.key?("states")

        Lessons::Types.held_back_uses(:diagram, type, data).each { |field, value, _| add("E-EXAM-FIGURE", "#{path}/#{field}", "#{type} #{field}: #{value} is not available yet", rule: value.to_s) }
        errors = Banco::Schemas.for_subject("diagram", @subject.key).validate(data).first(3)
        return errors.each { |e| add("E-EXAM-FIGURE", "#{path}#{e['data_pointer']}", SchemaCheck.message(e), rule: e["type"].to_s) } if errors.any?

        figure_pairs(data, path) if @lang
        shown = @lang ? Lessons::Bilingual.fold(data, @lang).except("lang", "tr") : data
        Lessons::Diagrams.check(shown, subject: @subject.key).each { |f| add(f.code, "#{path}#{f.path}", f.message, rule: f.rule) }
      end

      # The texts of a figure go in pairs like those of the sheet; the forms it says have no translation (`translate_material: false`) are left out by the walker.
      def figure_pairs(data, path)
        # the walker knows the cells of a table figure by the place a lesson keeps its figures in
        Lessons::Bilingual.pairs(data, @lang, "/diagram") do |at, base, target, italian|
          next if target && italian

          add("E-EXAM-LANG", at.sub("/diagram", path), target ? "#{base} of the figure has no Italian beside it" : "#{base} of the figure is only in Italian: its text in #{@lang} is missing")
        end
        return unless data["type"] == "table" && data[Lessons::Bilingual::MARKER] != false

        Lessons::StudentBody::R2_TWINS.each { |key| add("E-EXAM-LANG", "#{path}/#{key}", "the table of the figure has no #{key}: the Italian of its cells") unless data.key?(key) }
      end

      # ---- the language ------------------------------------------------------------------------------------------

      def language
        target = Lessons::Lang.target(@subject.key)
        return add("E-EXAM-LANG", "/lang", target ? "a paper of #{@subject.key} has lang: #{target}" : "lang is for english and spanish only") unless @lang == target

        pairs(@body["parts"], "/parts")
      end

      def pairs(node, path)
        case node
        when Array then node.each_with_index { |value, i| pairs(value, "#{path}/#{i}") }
        when Hash
          node.each_key { |key| orphan(node, key, path) }
          untranslated(node, path) if @lang
          node.each { |key, value| pairs(value, "#{path}/#{key}") unless %w[rubric table solution_table figure solution_figure explain].include?(key) } # the explanation is Italian in every paper
        end
      end

      def orphan(node, key, path)
        base, lang = key.match(/\A(title|instructions|text|model)_(en|es)\z/)&.captures
        return unless base

        if lang != @lang then add("E-EXAM-LANG", "#{path}/#{key}", "the paper has no text in #{lang}")
        elsif !node.key?("#{base}_it") then add("E-EXAM-LANG", "#{path}/#{key}", "#{key} has no Italian beside it (#{base}_it)")
        end
      end

      def untranslated(node, path)
        add("E-EXAM-LANG", "#{path}/text_it", "text_it has no text_#{@lang} beside it") if node.key?("text_it") && !node.key?("text_#{@lang}")
        WARNED_PAIRS.each do |base|
          add("W-EXAM-LANG", "#{path}/#{base}_it", "#{base}_it has no #{base}_#{@lang} beside it") if node.key?("#{base}_it") && !node.key?("#{base}_#{@lang}")
        end
      end

      # ---- texts ------------------------------------------------------------------------------------------------

      # Yields every text of the paper that is markup, with its pointer.
      def texts(node, path, &block)
        case node
        when Hash then node.each { |key, value| texts(value, "#{path}/#{key}", &block) unless PLAIN.include?(key) }
        when Array then node.each_with_index { |value, i| texts(value, "#{path}/#{i}", &block) }
        when String then yield node, path
        end
      end

      def markup(text, path)
        return if verse?(path)

        read(text, path, inline: !path.match?(BLOCK_FIELD))
      end

      def read(text, path, inline:, line: 1)
        return add("E-EXAM-MARKUP", path, "one line is expected here") if inline && text.strip.include?("\n")

        Lessons::Markup.each_node(text, line_offset: line, inline: inline) do |node, at|
          refused = REFUSED_NODES[node["t"]]
          add("E-EXAM-MARKUP", path, "line #{at}: #{refused} is not for an exam paper", rule: node["t"]) if refused
          formula(node["v"], path, at) if node["t"] == "math"
        end
        FormulaSpace.spaced(text).each { |tex| add("W-MATH-SPACE-PUNCT", path, FormulaSpace.message(tex, path)) }
        DecimalComma.bare(text).each { |tex| add("W-MATH-DECIMAL-COMMA", path, DecimalComma.message(tex, path)) }
      rescue Lessons::Markup::Refused => e
        add("E-EXAM-MARKUP", path, "line #{e.line}: #{e.construct}")
      end

      def formula(tex, path, line)
        add("E-EXAM-MARKUP", path, "line #{line}: a colour role is not for an exam paper", rule: "role") if tex.match?(/\\role(?![A-Za-z])/)
        chemistry = Lesson2Checks::Run::MHCHEM_SUBJECTS.include?(@subject.key)
        return add("E-EXAM-MARKUP", path, "line #{line}: \\ce and \\pu are for chemistry and biology", rule: "mhchem") if Lessons::ChemSymbols.mhchem?(tex) && !chemistry
        return unless chemistry

        Lessons::ChemSymbols.unknown(tex).each { |symbol| add("E-CHEM-SYMBOL", path, "line #{line}: #{symbol} is not an element symbol", rule: symbol) }
      end

      # The lines of a poem, one by one: a line that starts with a dash is a line, not a list.
      def verses
        @body["parts"].each_with_index do |part, i|
          passage = part["passage"]
          next unless passage && passage["verse"]

          passage.each do |key, text|
            next unless key.start_with?("text_")

            lines(text, "/parts/#{i}/passage/#{key}")
          end
        end
      end

      # A poem, line by line.
      def lines(text, path)
        text.lines(chomp: true).each_with_index { |line, n| read(line, path, inline: true, line: n + 1) unless line.strip.empty? }
      end

      def verse?(path) = (m = path.match(%r{\A/parts/(\d+)/passage/text_})) && @body["parts"][m[1].to_i]["passage"]["verse"] == true

      def hygiene
        file = ENV[TERMS_FILE].presence
        return unless file && File.file?(file)

        terms = File.readlines(file, chomp: true).map(&:strip).reject { |term| term.empty? || term.start_with?("#") }.map(&:downcase)
        text = JSON.generate(@body).downcase
        add("E-EXAM-HYGIENE", "", "the paper carries a private term (the list is not shown)") if terms.any? { |term| text.include?(term) }
      end

      # ---- helpers ----------------------------------------------------------------------------------------------

      def repeated(list) = list.tally.select { |_, n| n > 1 }.keys

      def each_question
        @body["parts"].each_with_index { |part, i| part["questions"].each_with_index { |q, k| yield q, part, "/parts/#{i}/questions/#{k}" } }
      end

      def topics = @topics ||= (Course::State.latest(@subject)&.body || { "topics" => [] })["topics"].map { |topic| topic["key"] }.to_set
    end
  end
end
