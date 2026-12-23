# frozen_string_literal: true

module Validation
  # E-ITEM-SPAN (D-422): a span the student's page would print with its brackets. An item draws two spans, [[it:..]] and [[code:..]]
  # (`items/markup_parser.js`, ITEM_SPAN and plainSpan: a closing "]]", a body that is not blank, a code line of at most 40 characters);
  # every other head ([[es:..]], [[en:..]], [[la:..]], [[g:..]], [[role|it:..]]) is a lessons' span and stays text in an item.
  # Two places draw no span at all: a feedback message of the catalogue (`message_*`, shown with textContent after a wrong try and
  # repeated by «Ricorda») and a right-hand label of a matching (`display.right`, an <option> of a native select holds text only).
  module ItemSpans
    HEAD = /\[\[([a-z]+(?:[_-][a-z]+)*)(\|it)?:/
    DRAWN = %w[it code].freeze
    CODE_MAX = 40
    # Not drawn for the student: the grader's values, the teacher's notes, the sources and the self-tests.
    SKIP = %w[tests sources accept answer value implicates teacher_notes_it].freeze

    module_function

    # node: item.json, or the parts of one generated instance; path: where +node+ is, as a JSON pointer.
    def call(node, findings, path: "", seed: nil)
      walk(node, path, findings, seed, plain: false)
    end

    def walk(node, path, findings, seed, plain:)
      case node
      when Hash
        node.each do |key, value|
          next if SKIP.include?(key.to_s) || key.to_s.start_with?("description_")

          field = "#{path}/#{key}"
          walk(value, field, findings, seed, plain: plain || plain_text?(path, key.to_s))
        end
      when Array
        node.each_with_index { |value, i| walk(value, "#{path}/#{i}", findings, seed, plain: plain) }
      when String
        problem = plain ? plain_problem(node) : problem(node)
        findings.add("E-ITEM-SPAN", path, problem, seed: seed) if problem
      end
    end

    def plain_text?(path, key)
      (key.start_with?("message_") && path.match?(%r{/error_catalogue/\d+\z})) || (key == "right" && path.end_with?("/display"))
    end

    # The first span of +text+ that an item prints as text, said for the author; nil when every span is drawn.
    def problem(text)
      text.scan(HEAD) do
        head = Regexp.last_match
        name = head[1]
        unless DRAWN.include?(name) && head[2].nil?
          return "#{head[0]}…]] is printed as text in an exercise: only [[it:…]] and [[code:…]] are drawn there; write the words plainly or quote them «…»"
        end

        close = text.index("]]", head.end(0))
        body = close && text[head.end(0)...close]
        next if body && !body.strip.empty? && (name != "code" || body.length <= CODE_MAX)

        return "#{head[0]}… is printed as text: the span needs a closing ]] and words inside#{name == 'code' ? ", and a code line of at most #{CODE_MAX} characters" : ''}"
      end
      nil
    end

    def plain_problem(text)
      head = text[HEAD] or return
      "#{head}…]] is printed as text: a feedback message and a matching label are plain text, no span is drawn there; write the words plainly or quote them «…»"
    end
  end
end
