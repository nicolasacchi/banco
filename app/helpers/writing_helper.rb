# «Scrivi tu» (D-407): the texts the writing box's script says, in the language of the student's interface, and how a program (D-445) is written and shown.
module WritingHelper
  # A sentence of the box: a program has words of its own where a text would be called «testo» (`writing.program`), else the ones of every task.
  def writing_t(key, program, **args) = program ? t("writing.program.#{key}", default: :"writing.#{key}", **args) : t("writing.#{key}", **args)

  # The labels writing_controller.js reads (a count carries its %{count} placeholder: the script fills it in). length: the task's Writings::Length.
  def writing_labels(length)
    said = ->(key, **args) { writing_t(key, length.program?, **args) }
    { one: t("writing.#{length.unit}_one"), other: t("writing.#{length.unit}_other", count: "%{count}"), chars: t("writing.chars", n: "%{n}", max: WritingSubmission::TEXT_MAX),
      sending: t("writing.sending"), sent: t("writing.sent"), empty: t("writing.empty"), too_long: said.call("too_long", max: WritingSubmission::TEXT_MAX),
      pending: said.call("pending"), error: said.call("error"), invalid: t("writing.invalid") }
  end

  # The box he writes in. For a program the browser changes and marks nothing (no capital, no correction, no curly quotes, no red line) and a line of the program is
  # one line of the box: a longer one scrolls sideways, as in the programs of the lessons.
  def writing_box_attributes(prompt)
    return tag.attributes(class: "answer-input wide", rows: 10, lang: prompt.lang) unless prompt.length.program?

    tag.attributes(class: "answer-input wide is-program", rows: prompt.length.max.clamp(8, 18) + 2, wrap: "off", spellcheck: "false", autocapitalize: "off", autocorrect: "off",
                   autocomplete: "off", translate: "no")
  end

  # What he wrote, wherever it is drawn: the student's page and the teacher's.
  def writing_text_class(program) = program ? "writing-text is-program" : "writing-text"
end
