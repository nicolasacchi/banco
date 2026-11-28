# frozen_string_literal: true

module Lessons
  # Markup v2, for lessons only (A2.1): the restricted markup of agent text (bold, $latex$,
  # paragraphs, numbered lists) plus unordered lists with one nested level. Items keep markup v1
  # (app/javascript/items/markup_parser.js), so nothing approved changes rendering.
  #
  # This is the strict Ruby mirror of the browser parser's `parse(text, { lists: "v2" })`: where the
  # browser is lenient (an unclosed `$` stays text), this refuses with the line and the construct
  # (E-LESSON-MARKUP). Both are run against test/fixtures/markup/v2.json.
  #
  # Blocks (the shape of the browser parser, string keys so that a JSON compare works):
  #   {"type"=>"p",  "children"=>[node]}
  #   {"type"=>"ol"|"ul", "items"=>[{"children"=>[node], "sub"=>[[node]]}]}   (+ "start"=>n on an "ol" whose first number is not 1)
  # Nodes: {"t"=>"text","v"=>s} | {"t"=>"bold","children"=>[node]} | {"t"=>"math","v"=>latex}
  # D-402: [[it:parole]] is the Italian twin of a language span ({"t"=>"lang","lang"=>"it","v"=>words}); where it may stand is the lesson check's business.
  #
  # With roles: true (banco.lesson/2, A5) two constructs more: a colour role span [[role:text]]
  # ({"t"=>"role","role"=>name,"children"=>[node]}) and a link [text](scheda:SLUG) or
  # [text](argomento:KEY) ({"t"=>"link","kind"=>,"target"=>,"children"=>[node]}); and a formula may
  # hold \role{name}{tex} (KaTeX's macro) but none of the commands in FORBIDDEN_TEX.
  module Markup
    class Refused < StandardError
      attr_reader :line, :construct

      def initialize(line, construct)
        @line = line
        @construct = construct
        super("line #{line}: #{construct}")
      end
    end

    ROLE_NAME = /\A[a-z]+([_-][a-z]+)*\z/
    SPAN_HEAD = /\A([a-z]+(?:[_-][a-z]+)*)(\|it)?:/
    LANG_SPANS = %w[en es la].freeze
    RESERVED_SPANS = (LANG_SPANS + %w[it code g]).freeze
    CODE_MAX = 40
    # a glossary term: letters, spaces, hyphens, apostrophes and parentheses, with a leading hyphen for an ending («-ing form», «imperativo (modo del verbo)»)
    TERM = /\A-?\p{L}[\p{L} '’()-]*\z/
    # A card slug or a topic key; the underscore is in subject keys such as computer_science (D-324).
    LINK_TARGET = /\A[a-z0-9._-]+\z/
    LINK_KINDS = %w[scheda argomento].freeze
    # Commands that would let an agent reach KaTeX's trust functions or redefine the macro (A5).
    FORBIDDEN_TEX = /\\(htmlClass|htmlId|htmlStyle|htmlData|href|url|includegraphics|def|gdef|edef|xdef|newcommand|renewcommand|providecommand|let|futurelet|global|class|cssId|raw|include|input)(?![A-Za-z])/

    # The blank of an exercise sentence: three or more underscores on their own (D-402; a cloze in a language span was always allowed, D-282).
    BLANK = /\A_{3,}(?![\p{L}\p{N}_])/
    ORDERED = /\A(\d+)\.\s+(.*)\z/
    ORDERED_EMPTY = /\A\d+\.\s*\z/
    BULLET = /\A-\s+(.*)\z/
    BULLET_EMPTY = /\A-\s*\z/
    SUB = /\A( {2,4})-\s+(.*)\z/
    DEEP = /\A\s{5,}-\s/
    RULE = /\A\s*([-*_])(\s*\1){2,}\s*\z/

    # One block as it stands in the source: type :p, :ol or :ul; text for a paragraph (lines joined
    # with one space); items for a list: {n:, text:, subs: [text], line:}; source is the block's own lines.
    RawBlock = Struct.new(:type, :line, :source, :text, :items, keyword_init: true)

    module_function

    # The canonical blocks of +text+. line_offset: the line number of the text's first line in the file.
    # target: the language of a language subject's lesson ("en", "es"): a role span's words are then that language unless it says |it.
    def parse(text, line_offset: 1, roles: false, target: nil)
      raw_blocks(text, line_offset: line_offset, roles: roles).map { |b| block_json(b, roles, target) }
    end

    def block_json(block, roles = false, target = nil)
      if block.type == :p
        { "type" => "p", "children" => inline(block.text, block.line, roles: roles, target: target) }
      else
        items = block.items.map { |i| { "children" => inline(i[:text], i[:line], roles: roles, target: target), "sub" => i[:subs].map { |s| inline(s, i[:line], roles: roles, target: target) } } }
        json = { "type" => block.type.to_s, "items" => items }
        # An ordered list keeps the number of its first line (D-335): "start" only when it is not 1.
        json["start"] = block.items.first[:n] if block.type == :ol && block.items.first[:n] != 1
        json
      end
    end

    # The blocks of +text+ before they become nodes; every construct outside v2 raises Refused.
    # inline: the text is one run of inline markup (the `input_before` / `input_after` of a typed gap, drawn on the line of the box): it is a single paragraph, never a
    # list, so «14.» or «- » at its start is the text, not a list marker (D-402).
    def raw_blocks(text, line_offset: 1, roles: false, inline: false)
      return inline_block(text, line_offset, roles) if inline

      lines = text.to_s.gsub(/\r\n?/, "\n").split("\n", -1)
      blocks = []
      current = []
      lines.each_with_index do |line, i|
        if line.strip.empty?
          blocks << build(current, roles) unless current.empty?
          current = []
        else
          current << [ line, i + line_offset ]
        end
      end
      blocks << build(current, roles) unless current.empty?
      blocks
    end

    def inline_block(text, line_offset, roles)
      rows = text.to_s.gsub(/\r\n?/, "\n").split("\n").each_with_index.map { |l, i| [ l, i + line_offset ] }.reject { |l, _| l.strip.empty? }
      return [] if rows.empty?

      rows.each { |line, n| line_level(line, n) }
      block = RawBlock.new(type: :p, line: rows.first[1], source: rows.map(&:first).join("\n"), text: rows.map { |l, _| l.strip }.join(" "))
      inline(block.text, block.line, roles: roles)
      [ block ]
    end

    def build(rows, roles = false)
      rows.each { |line, n| line_level(line, n) }
      block = classify(rows)
      texts = block.type == :p ? [ [ block.text, block.line ] ] : block.items.flat_map { |i| ([ i[:text] ] + i[:subs]).map { |t| [ t, i[:line] ] } }
      texts.each { |text, line| inline(text, line, roles: roles) } # strict: refuses what the browser would show as it is
      block
    end

    def classify(rows)
      first, number = rows.first
      source = rows.map(&:first).join("\n")
      if first.match?(ORDERED) || first.match?(ORDERED_EMPTY)
        list(:ol, rows, source)
      elsif first.match?(BULLET) || first.match?(BULLET_EMPTY)
        list(:ul, rows, source)
      else
        raise Refused.new(number, "a nested item with no item above") if first.match?(/\A\s+-\s/)

        rows.drop(1).each do |line, n|
          raise Refused.new(n, "a list marker inside a paragraph (leave a blank line before the list)") if line.match?(/\A\s{0,1}(\d+\.|-)\s/)
        end
        RawBlock.new(type: :p, line: number, source: source, text: rows.map { |l, _| l.strip }.join(" "))
      end
    end

    # What a whole line shows, before its inline content is read.
    def line_level(line, number)
      raise Refused.new(number, "a heading inside a section") if line.match?(/\A\s*\#{1,6}(\s|\z)/)
      raise Refused.new(number, "a quote (>)") if line.match?(/\A\s*>/)
      raise Refused.new(number, "a rule (---)") if line.match?(RULE)
    end

    def list(type, rows, source)
      marker = type == :ol ? ORDERED : BULLET
      empty = type == :ol ? ORDERED_EMPTY : BULLET_EMPTY
      items = []
      rows.each do |line, n|
        if (m = line.match(marker))
          text = type == :ol ? m[2] : m[1]
          raise Refused.new(n, "a list item without text") if text.strip.empty?
          items << { n: (type == :ol ? m[1].to_i : nil), text: text.strip, subs: [], line: n }
        elsif line.match?(empty)
          raise Refused.new(n, "a list item without text")
        elsif line.match?(ORDERED) || line.match?(BULLET)
          raise Refused.new(n, "an ordered and an unordered list in one block (leave a blank line between them)")
        elsif (m = line.match(SUB))
          raise Refused.new(n, "a nested item with no item above") if items.empty?

          items.last[:subs] << m[2].strip
        elsif line.match?(DEEP) || line.match?(/\A\s+(\d+\.)\s/)
          raise Refused.new(n, "more than one nested level")
        elsif line.match?(/\A\s{2,}\S/)
          # A wrapped line of the item above.
          if items.last[:subs].any? then items.last[:subs][-1] = "#{items.last[:subs].last} #{line.strip}"
          else items.last[:text] = "#{items.last[:text]} #{line.strip}"
          end
        elsif line.match?(/\A\s*-\s/)
          raise Refused.new(n, "a nested item indented by 2 to 4 spaces is expected")
        else
          raise Refused.new(n, "text inside a list (leave a blank line before it, or indent it by 2 spaces)")
        end
      end
      RawBlock.new(type: type, line: rows.first[1], source: source, items: items)
    end

    # Inline nodes of one paragraph or item. Strict: every construct outside $...$ and **...** is refused.
    def inline(text, line, roles: false, target: nil)
      nodes = []
      buffer = +""
      flush = lambda do
        nodes << { "t" => "text", "v" => buffer.dup } unless buffer.empty?
        buffer.clear
      end
      i = 0
      while i < text.length
        ch = text[i]
        nxt = text[i + 1]
        if ch == "\\"
          raise Refused.new(line, "a backslash outside $...$ (math goes between dollar signs)") unless nxt == "$"

          buffer << "$"
          i += 2
        elsif ch == "$"
          stop = closing(text, i + 1)
          raise Refused.new(line, "an unclosed $") if stop.nil?
          raise Refused.new(line, "an empty $$") if stop == i + 1

          flush.call
          tex = text[(i + 1)...stop].gsub("\\$", "$")
          check_tex(tex, line) if roles
          nodes << { "t" => "math", "v" => tex }
          i = stop + 1
        elsif ch == "*" && nxt == "*"
          stop = text.index("**", i + 2)
          raise Refused.new(line, "an unclosed **") if stop.nil? || stop == i + 2

          flush.call
          nodes << { "t" => "bold", "children" => inline(text[(i + 2)...stop], line, roles: roles, target: target) }
          i = stop + 2
        elsif roles && ch == "[" && nxt == "["
          flush.call
          node, i = span(text, i, line, target)
          nodes << node
        elsif roles && ch == "[" && (link = text[i..].match(/\A\[([^\[\]]*)\]\(([^()]*)\)/))
          flush.call
          nodes << link_node(link[1], link[2], line, target)
          i += link[0].size
        elsif roles && ch == "_" && (blank = text[i..].match(BLANK)) && (i.zero? || !text[i - 1].match?(/[\p{L}\p{N}]/))
          buffer << blank[0] # D-402: the blank of an exercise sentence (___), kept in the translation too; only on its own, never ___word___ (that is italics)
          i += blank[0].size
        else
          refuse_char(text, i, line)
          buffer << ch
          i += 1
        end
      end
      flush.call
      nodes
    end

    def refuse_char(text, i, line)
      ch = text[i]
      case ch
      when "*" then raise Refused.new(line, "italics (*)")
      when "_" then raise Refused.new(line, "an underscore outside $...$ (italics or bare math)")
      when "^" then raise Refused.new(line, "a caret outside $...$ (bare math)")
      when "`" then raise Refused.new(line, "backticks")
      when "|" then raise Refused.new(line, "a table (|)")
      when "<" then raise Refused.new(line, "an HTML tag") if text[i + 1].to_s.match?(/[A-Za-z\/!]/)
      when "!" then raise Refused.new(line, "an image") if text[i + 1] == "["
      when "]" then raise Refused.new(line, "a link") if text[i + 1] == "("
      end
    end

    # The [[name:text]] span at +start+: the node and the index after the closing ]]. Dispatches on the name (see the module comment).
    def span(text, start, line, target = nil)
      head = text[(start + 2)..].match(SPAN_HEAD)
      return role_span(text, start, line, target) unless head

      name = head[1]
      if head[2].nil? && (LANG_SPANS.include?(name) || name == "it") then lang_span(text, start, line, name, head[0].size)
      elsif head[2].nil? && name == "code" then code_span(text, start, line, head[0].size)
      elsif head[2].nil? && name == "g" then gloss_span(text, start, line, head[0].size)
      else role_span(text, start, line, target)
      end
    end

    # [[en:words]]: plain words of another language; [[it:parole]] (D-402): Italian words quoted inside target-language text.
    def lang_span(text, start, line, lang, head_size)
      from = start + 2 + head_size
      stop = text.index("]]", from)
      raise Refused.new(line, "an unclosed [[#{lang}: language span") if stop.nil?

      words = text[from...stop]
      raise Refused.new(line, "an empty [[#{lang}: language span") if words.strip.empty?
      raise Refused.new(line, "markup inside a [[#{lang}: language span (it holds plain words)") if words.match?(/[$*\\\[^`|]|<[A-Za-z\/!]/)

      [ { "t" => "lang", "lang" => lang, "v" => words }, stop + 2 ]
    end

    # [[code:x = x + 1]]: literal, at most CODE_MAX characters; it ends at the first "]]".
    def code_span(text, start, line, head_size)
      from = start + 2 + head_size
      stop = text.index("]]", from)
      raise Refused.new(line, "an unclosed [[code: span") if stop.nil?

      code = text[from...stop]
      raise Refused.new(line, "an empty [[code: span") if code.strip.empty?
      raise Refused.new(line, "a code span longer than #{CODE_MAX} characters") if code.length > CODE_MAX

      [ { "t" => "code", "v" => code }, stop + 2 ]
    end

    # [[g:term]]: a term of the lesson's glossary (that it is one is the lesson check's business); [[g:term|words]] (D-412) draws +words+ (an inflected
    # or plural form, «sposati» for the term «sposarsi») and opens the entry of +term+.
    def gloss_span(text, start, line, head_size)
      from = start + 2 + head_size
      stop = text.index("]]", from)
      raise Refused.new(line, "an unclosed [[g: glossary span") if stop.nil?

      term, bar, shown = text[from...stop].partition("|").map(&:strip)
      raise Refused.new(line, "an empty [[g: glossary span") if term.empty?
      raise Refused.new(line, "a glossary term that is not letters, spaces, hyphens, apostrophes and parentheses") unless term.match?(TERM)
      raise Refused.new(line, "a glossary span [[g:term|words]] with no words after the bar") if !bar.empty? && shown.empty?
      raise Refused.new(line, "the words of a glossary span are not letters, spaces, hyphens, apostrophes and parentheses") if !bar.empty? && !shown.match?(TERM)

      [ { "t" => "gloss", "term" => term, **(bar.empty? ? {} : { "text" => shown }) }, stop + 2 ]
    end

    # [[role:text]] or [[role|it:text]] at +start+: the node and the index after the closing ]].
    def role_span(text, start, line, target = nil)
      stop = role_close(text, start + 2)
      raise Refused.new(line, "an unclosed [[ colour role span") if stop.nil?

      inner = text[(start + 2)...stop]
      head, body = inner.split(":", 2)
      raise Refused.new(line, "a [[ that is not a colour role span ([[role:text]])") if body.nil?

      name, italian = head.split("|", 2)
      raise Refused.new(line, "a colour role name that is not lowercase letters, hyphens and underscores") unless name.match?(ROLE_NAME)
      raise Refused.new(line, "#{name} is reserved for a span of its own ([[#{name}:...]]): it cannot be a colour role") if RESERVED_SPANS.include?(name)
      raise Refused.new(line, "only |it follows a colour role name") unless italian.nil? || italian == "it"
      raise Refused.new(line, "a colour role span inside a colour role span") if outside_math(body).include?("[[")
      raise Refused.new(line, "a colour role span without text") if body.strip.empty?

      node = { "t" => "role", "role" => name, "children" => inline(body, line, roles: true, target: target) }
      lang = italian ? "it" : target
      node["lang"] = lang if lang
      [ node, stop + 2 ]
    end

    # Index of the "]]" that closes a role span: a "]]" inside $...$ is LaTeX.
    def role_close(text, from)
      i = from
      while i < text.length
        if text[i] == "\\" then i += 2
        elsif text[i] == "$"
          stop = closing(text, i + 1)
          return nil if stop.nil?

          i = stop + 1
        elsif text[i] == "]" && text[i + 1] == "]" then return i
        else i += 1
        end
      end
      nil
    end

    # +text+ without its $...$ spans (a [[ inside a formula is LaTeX).
    def outside_math(text)
      out = +""
      i = 0
      while i < text.length
        if text[i] == "$" && (stop = closing(text, i + 1))
          i = stop + 1
        else
          out << text[i]
          i += 1
        end
      end
      out
    end

    def link_node(label, target, line, lang = nil)
      kind, id = target.split(":", 2)
      raise Refused.new(line, "a link other than scheda: or argomento:") unless LINK_KINDS.include?(kind) && !id.nil?
      raise Refused.new(line, "a link without a target") if id.empty?
      raise Refused.new(line, "a link target that is not lowercase letters, digits, dots, hyphens and underscores") unless id.match?(LINK_TARGET)
      raise Refused.new(line, "a link without text") if label.strip.empty?

      { "t" => "link", "kind" => kind, "target" => id, "children" => inline(label, line, roles: true, target: lang) }
    end

    # A formula of a lesson/2 text: no command that reaches KaTeX's trust functions or redefines a macro, and
    # \role{name}{tex} with a name made of lowercase letters, hyphens and underscores.
    def check_tex(tex, line)
      if (m = tex.match(FORBIDDEN_TEX))
        raise Refused.new(line, "a command that is not allowed in a formula (\\#{m[1]})")
      end
      tex.scan(/\\role(?![A-Za-z])(.{0,80})/m).each do |(rest)|
        group = rest.match(/\A\{([^{}]*)\}\{/)
        raise Refused.new(line, "\\role takes a role name and a formula") unless group
        raise Refused.new(line, "a colour role name that is not lowercase letters, hyphens and underscores") unless group[1].match?(ROLE_NAME)
      end
    end

    # Every inline node of a lesson/2 text with the line of its paragraph or item: yields (node, line).
    def each_node(text, line_offset: 1, target: nil, inline: false, &block)
      walk = lambda do |nodes, line|
        nodes.each do |n|
          yield n, line
          walk.call(n["children"], line) if n["children"]
        end
      end
      raw_blocks(text, line_offset: line_offset, roles: true, inline: inline).each do |b|
        if b.type == :p then walk.call(inline(b.text, b.line, roles: true, target: target), b.line)
        else b.items.each { |it| ([ it[:text] ] + it[:subs]).each { |t| walk.call(inline(t, it[:line], roles: true, target: target), it[:line]) } }
        end
      end
    end

    # The colour roles a text uses, in [[role:...]] spans and \\role{name}{...} macros: [[name, line]].
    def roles_used(text, line_offset: 1, inline: false)
      names = []
      each_node(text, line_offset: line_offset, inline: inline) do |n, line|
        case n["t"]
        when "role" then names << [ n["role"], line ]
        when "math" then n["v"].scan(/\\role\{([^{}]*)\}/) { |(name)| names << [ name, line ] }
        end
      end
      names
    end

    # The links a text holds: [[kind, target, line]].
    def links_used(text, line_offset: 1, inline: false)
      links = []
      each_node(text, line_offset: line_offset, inline: inline) { |n, line| links << [ n["kind"], n["target"], line ] if n["t"] == "link" }
      links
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
