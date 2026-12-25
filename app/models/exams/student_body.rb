module Exams
  # What the browser is told of a paper (D-436).
  #
  #   paper(revision)      before «Ho finito»: a whitelist built field by field, in the shape of the body. Never an answer, a solution, a model text, a
  #                        rubric, a topic or the teacher's notes; of a paper in another language only the text of the sheet (`text_en`), never the
  #                        Italian beside it. The points of a question and of a part are on the sheet.
  #   solutions(revision)  after it: the whole paper but the teacher's notes, both languages.
  #
  # A text is read with Lessons::Lang.pick(node, "text"): the language of the sheet when the node has it, else the Italian. Figures go through the
  # lessons' own whitelist (Lessons::StudentBody.diagram); `solution_figure` is one figure or a list of 2 to 4.
  module StudentBody
    PAPER = %w[key subject origin minutes tools_it lang].freeze
    PART = %w[id points choose].freeze
    PASSAGE = %w[source_it verse].freeze
    QUESTION = %w[id kind points lines words].freeze
    TABLE = %w[caption_it header_it rows_it].freeze
    # The Italian of a figure in another language, with the solutions only: its table of translations and the twins of the cells of a `table` figure.
    FIGURE_ITALIAN = [ "tr", *Lessons::StudentBody::R2_TWINS ].freeze

    module_function

    def paper(revision)
      body = revision.body
      lang = body["lang"]
      body.slice(*PAPER, "title_it", "scope_it").merge("parts" => body["parts"].map { |part| paper_part(part, lang) })
    end

    def solutions(revision)
      body = revision.body
      body.except("teacher_notes_it").merge("parts" => body["parts"].map do |part|
        part.merge("questions" => part["questions"].map do |question|
          question.merge(question.slice("figure", "solution_figure").transform_values { |drawn| figures(drawn) })
        end)
      end)
    end

    def figures(drawn) = drawn.is_a?(Array) ? drawn.map { |figure| figures(figure) } : Lessons::StudentBody.diagram(drawn)

    def paper_part(part, lang)
      out = part.slice(*PART).merge(text(part, "title", lang), text(part, "instructions", lang))
      if (passage = part["passage"])
        out["passage"] = passage.slice(*PASSAGE).merge(text(passage, "title", lang), text(passage, "text", lang))
      end
      out.merge("questions" => part["questions"].map { |question| paper_question(question, lang) })
    end

    def paper_question(question, lang)
      out = question.slice(*QUESTION).merge(text(question, "text", lang))
      out["items"] = question["items"].map { |item| item.slice("label").merge(text(item, "text", lang)) } if question["items"]
      out["options"] = question["options"].map { |option| option.slice("id").merge(text(option, "text", lang)) } if question["options"]
      out["table"] = question["table"].slice(*TABLE) if question["table"]
      out["figure"] = Lessons::StudentBody.diagram(question["figure"]).except(*FIGURE_ITALIAN) if question["figure"]
      out
    end

    # The one text of the sheet: `<base>_<lang>` where the paper has it, else `<base>_it` (a paper in Italian, or an instruction written in Italian only).
    def text(node, base, lang)
      key = [ ("#{base}_#{lang}" if lang), "#{base}_it" ].compact.find { |k| node.key?(k) }
      key ? node.slice(key) : {}
    end

    private_class_method :figures, :paper_part, :paper_question, :text
  end
end
