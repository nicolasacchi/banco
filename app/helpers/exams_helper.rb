# The exam papers (D-436): the section of a subject's page, the paper's page and the sheet, `exams/_sheet`, which the teacher's page draws too.
#
# The texts of a paper are the lesson's markup. The server writes them as HTML from the lesson's own reader (Lessons::Markup), so that the sheet is whole
# without script; a text with a formula also carries its source (`data-source`), and exam_sheet_controller.js draws it again with the lesson's text
# renderer. Tables and figures are the lesson's too: their data goes into the sheet's own JSON (`draws`).
module ExamsHelper
  # The paper a subject is written on at school.
  SQUARED_PAPER = %w[math chemistry business computer_science].freeze
  # The blank of an exercise sentence: wide enough for a word written by hand.
  BLANK = /_{3,}/

  def exam_href(key) = spath("/exams/#{key}")

  # Where the papers of one subject are on «Prove d'esame»: its row is open.
  def exams_of_subject_href(key) = spath("/exams?subject=#{key}#exams-#{key}")

  # The student's papers for the pages that lead to them (the menu, Oggi, «Prove d'esame»). One read model for the request.
  def course_exams = @_course_exams ||= Exams::Shelf.new(student_course, exam_progress)

  # The papers of one subject that this student sees, [Exams::Catalog::Entry].
  def subject_exams(subject) = course_view.exams(subject)

  def exam_progress = @_exam_progress ||= Exams::Progress.new(acting_student, session: session)

  # [words, tone, icon] of the state of a paper on its card.
  def exam_state(exam)
    case exam_progress.state(exam)
    when :finished then [ t("exams.state.finished", day: exam_day(exam_progress.finished_at(exam))), :success, "circle-check" ]
    when :started then [ t("exams.state.started"), :info, "step-practice" ]
    else [ t("exams.state.todo"), :muted, nil ]
    end
  end

  # «25 dicembre», with the year when it is not this one.
  def exam_day(time)
    day = time.in_time_zone.to_date
    I18n.l(day, format: day.year == Time.zone.today.year ? "%-d %B" : "%-d %B %Y")
  end

  # «alle 15:04», or «il 24 dicembre alle 15:04» on another day («l'8 gennaio», «l'11 gennaio»).
  def exam_moment(time)
    local = time.in_time_zone
    clock = local.strftime("%H:%M")
    return t("exams.at_time", time: clock) if local.to_date == Time.zone.today

    t([ 8, 11 ].include?(local.day) ? "exams.on_day_at_time_elided" : "exams.on_day_at_time", day: exam_day(time), time: clock)
  end

  # Squared or lined paper, unless the tools of the paper already say which.
  def exam_paper_line(paper)
    return nil if paper["tools_it"].any? { |tool| tool.match?(/fogli|quadretti/i) }

    t(SQUARED_PAPER.include?(paper["subject"]) ? "exams.start.squared" : "exams.start.lined")
  end

  # ---- the sheet ----

  # What the head of a page with a sheet needs: the lesson's styles for its tables and figures.
  def exam_sheet_head(*bodies)
    safe_join([ *%w[lesson_roles lesson lesson/text].map { |sheet| stylesheet_link_tag(sheet) }, lesson_family_stylesheets(bodies.compact) ], "\n")
  end

  # A word of the sheet itself (points, true, name), in the language of the sheet whatever the language of the interface.
  def exam_word(lang, key, **options) = t("exams_sheet.#{lang}.#{key}", **options)

  # The field `base` of a node: the text of the sheet and, when the body holds it (after the end), its Italian as a translation node.
  def exam_field(node, base, lang, kind: :block, verse: false)
    target = node["#{base}_#{lang}"] unless lang == "it"
    return exam_text(node["#{base}_it"], kind: kind, verse: verse) unless target

    italian = node["#{base}_it"]
    safe_join([ exam_text(target, kind: kind, verse: verse, lang: lang), (exam_italian(italian, kind: kind, verse: verse) if italian) ].compact)
  end

  def exam_italian(text, kind: :block, verse: false)
    content_tag(kind == :inline ? :span : :div, exam_text(text, kind: kind, verse: verse), class: "tr", lang: "it", data: { nospeech: "" })
  end

  # One text of a paper. kind: :block (paragraphs and lists) or :inline; verse: a poem, a line for each line and a number every five.
  def exam_text(text, kind: :block, verse: false, lang: nil)
    return exam_verse(text, lang) if verse

    html = kind == :inline ? exam_nodes(Lessons::Markup.inline(text, 1, roles: true)) : exam_blocks(Lessons::Markup.parse(text, roles: true))
    data = text.include?("$") ? { exam_text: kind, source: text } : {}
    content_tag(kind == :inline ? :span : :div, html, class: "exam-text", lang: lang, data: data)
  end

  # What he writes on the sheet in a step of an explanation: a line for each paragraph or item of a list. A line of code keeps close to the next one.
  def exam_work(text)
    lines = Lessons::Markup.raw_blocks(text, roles: true).flat_map do |block|
      block.type == :p ? [ block.text ] : block.items.flat_map { |item| [ block.type == :ol ? "#{item[:n]}. #{item[:text]}" : item[:text], *item[:subs] ] }
    end
    safe_join(lines.map { |line| tag.p(exam_text(line, kind: :inline), class: class_names("work-line", "work-code": line.start_with?("[[code:"))) })
  end

  # What a part of an explanation is called: the letter of the item it explains, its own title, or both («Punto a: il conto»); the only part of a question may
  # have neither.
  def exam_explain_part_name(part)
    [ (t("exams.explain.part", label: part["label"]) if part["label"]), part["title_it"] ].compact.join(": ").presence || t("exams.explain.steps")
  end

  # The voice of the sheet: his switches (with the one for its movement), and which of the server's clips there are to play.
  def exam_voice(revision, finished:)
    Diagnosis::Preferences.lesson(acting_student).slice(:listen, :slower, :reduce_motion).merge(url: "#{base_path}/preferences", clips: exam_clips(revision, finished: finished))
  end

  # true: every clip of the paper is there. false: none to count on. After the end, the clips that are missing, by the first letters of their keys: a key is made
  # from the text it says, so before the end the page does not say which ones.
  def exam_clips(revision, finished:)
    keys = Speech::Plan.entries(revision).map(&:key)
    missing = keys.reject { |key| Speech::Clips.exist?(key) }
    return keys.any? if missing.empty?

    finished && missing.size < keys.size ? missing.map { |key| key.first(12) } : false
  end

  # The texts the scripts of the sheet need: the lesson's (all of them for a figure) and those of the solutions one question at a time.
  def exam_labels(figures:)
    lesson = figures ? lesson2_texts : lesson2_texts.slice("speech", "first_step", "next_step_example", "steps_count")
    lesson.merge("guide" => t("exams.guide").stringify_keys)
  end

  # "Parte A", unless the title already says it; nothing for the only part of a sheet.
  def exam_part_label(part, lang, alone:)
    return nil if alone || part.values_at("title_#{lang}", "title_it").compact.first.match?(/\A(parte|part|traccia|sezione)\b/i)

    exam_word(lang, "part", letter: part["id"].upcase)
  end

  # The number of a question on the sheet: its place in the part ("b3" is 3).
  def exam_question_number(question) = question["id"][/\d+/]

  # What a question is called: «B1», or its number in a sheet of one part.
  def exam_question_name(question, alone:) = alone ? exam_question_number(question) : question["id"].upcase

  def exam_table(table, draws)
    draws["tables"] << { "caption_it" => table["caption_it"], "header" => table["header_it"], "rows" => table["rows_it"] }.compact
    render "exams/table", table: table, index: draws["tables"].size - 1
  end

  def exam_figure(figure, draws)
    draws["figures"] << figure
    tag.div(tag.p(figure["alt_it"], class: "dg-fallback"), class: "block block-diagram", data: { exam_figure: draws["figures"].size - 1, comment_anchor: "figure" })
  end

  private

  def exam_blocks(blocks)
    safe_join(blocks.map do |block|
      next tag.p(exam_nodes(block["children"])) if block["type"] == "p"

      items = block["items"].map do |item|
        sub = tag.ul(safe_join(item["sub"].map { |nodes| tag.li(exam_nodes(nodes)) })) if item["sub"].any?
        tag.li(safe_join([ exam_nodes(item["children"]), sub ].compact))
      end
      content_tag(block["type"], safe_join(items), start: block["start"])
    end)
  end

  def exam_nodes(nodes)
    safe_join(nodes.map do |node|
      case node["t"]
      when "text" then exam_plain(node["v"])
      when "bold" then tag.strong(exam_nodes(node["children"]))
      when "math" then tag.span(node["v"], class: "math")
      when "code" then tag.code(node["v"], class: "code-span")
      when "lang" then tag.span(node["v"], class: "lang lang-#{node["lang"]}", lang: node["lang"])
      end
    end)
  end

  def exam_plain(text)
    parts = text.split(/(#{BLANK})/)
    safe_join(parts.map { |part| part.match?(/\A#{BLANK}\z/) ? tag.span(part, class: "exam-blank") : part })
  end

  def exam_verse(text, lang)
    n = 0
    stanzas = text.strip.split(/\n\s*\n/).map do |stanza|
      tag.p(safe_join(stanza.lines(chomp: true).map do |line|
        n += 1
        tag.span(exam_nodes(Lessons::Markup.inline(line, 1, roles: true)), class: "verse-line", data: { n: (n if (n % 5).zero?) })
      end))
    end
    content_tag(:div, safe_join(stanzas), class: "exam-text exam-verse", lang: lang)
  end
end
