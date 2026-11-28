# frozen_string_literal: true

module Validation
  # W-TABLE-WIDTH (D-412): a table that the student's phone would draw wider than its box. The browser finds it only after the revision is stored and drawn (a
  # lesson's E-LESSON-OVERFLOW, an item shot's E-ITEM-OVERFLOW: «a table 6 px too wide at 390 px»), so the dry run makes the one estimate that is cheap: a column
  # cannot be narrower than its longest word (the cells wrap at spaces), so the table is at least the sum over its columns of the longest word plus the cell's padding
  # and borders. The word is measured with the layout's own character widths (lesson/diagrams/common.js `estimate`) scaled to what Chrome measured in the two
  # places (the lesson font at 390 px: «hablasteis» 85,2 px at 19 px type; an item's: 103,2 px at 23 px), which the estimate overshoots by 9 %.
  #
  # An aid, never a verdict: it is right to a few percent, so a table that is a pixel or two too wide can pass and the shots stay the authority. A formula has no such
  # estimate (KaTeX lays out subscripts, fractions and roots; nothing short of drawing it says how wide it is): the item's shot and the lesson's render check find a
  # wide formula, and the page draws every formula at the same size in a lesson and in an item (D-412).
  module TableWidth
    EM_SCALE = 0.91
    # The box a table has at a 390 px window, its type size and the cell's padding and borders, all measured in Chrome (D-335 for the lesson, D-412 for the item).
    SPACES = {
      lesson: { box: 312, font: 19, cell: 26 }, # a kept grid on a phone: a wider table is stacked into cards and cannot overflow (blocks/table.js keepsGrid)
      item: { box: 288, font: 23, cell: 31 }    # .prompt table.data inside .table-wrap
    }.freeze
    # blocks/table.js: a grid is kept when it is compact (every cell after the first column at most 3 characters, at most 7 columns) or narrow (at most 5 columns and at
    # most KEEP_MAX_PX by the characters of each column's longest cell).
    KEEP_MAX_PX = 310
    KEEP_MAX_COLUMNS = 5
    CHAR_PX = 9
    CELL_PX = 26
    COMPACT_CELL_CHARS = 3
    COMPACT_MAX_COLUMNS = 7

    module_function

    # A cell as plain words: spans, bold and the dollar signs of a formula taken away.
    def plain(cell)
      cell.to_s.gsub(/\[\[[a-z_|-]+:(.*?)\]\]/m, '\1').delete("*").gsub(/\$([^$]*)\$/, '\1').gsub(/\\[a-zA-Z]+|[{}^_]/, "").strip
    end

    # The width in em of a word, by the character classes of the layout's estimate.
    def word_em(word)
      word.each_char.sum do |ch|
        if ch.match?(/[ilI.,;:'!|]/) then 0.3
        elsif ch.match?(/[mwMW]/) then 0.85
        elsif ch.match?(/[A-Z0-9]/) then 0.62
        else 0.54
        end
      end
    end

    # What the table needs at least, in px, in a place: the longest word of each column and the cell's padding and borders.
    def min_px(header, rows, space)
      columns = [ header, *rows ].map { |line| Array(line) }
      width = columns.map(&:size).max.to_i
      (0...width).sum do |i|
        longest = columns.flat_map { |line| plain(line[i]).split(/\s+/) }.map { |w| word_em(w) }.max.to_f
        (longest * EM_SCALE * space[:font]).ceil + space[:cell]
      end
    end

    # Twin of keepsGrid in blocks/table.js: whether a lesson's table stays a grid under 600 px.
    def keeps_grid?(header, rows)
      lines = [ Array(header), *rows.map { |r| Array(r) } ]
      widest = (0...lines.map(&:size).max.to_i).map { |i| lines.map { |line| plain(line[i]).strip.length }.max }
      return true if widest.size <= COMPACT_MAX_COLUMNS && !rows.empty? && rows.all? { |row| Array(row).drop(1).all? { |c| plain(c).length <= COMPACT_CELL_CHARS } }
      return false if widest.size > KEEP_MAX_COLUMNS

      widest.sum { |chars| chars * CHAR_PX + CELL_PX } <= KEEP_MAX_PX
    end

    # The warning's words, or nil when the table fits (or, in a lesson, when it stacks). +where+: lesson or item.
    def message(header, rows, where)
      return nil unless header.is_a?(Array) && rows.is_a?(Array)
      return nil if where == :lesson && !keeps_grid?(header, rows)

      space = SPACES.fetch(where)
      need = min_px(header, rows, space)
      return nil if need <= space[:box]

      "the table is estimated at least #{need} px wide (its longest words and the cells' padding) in a #{space[:box]} px box at a 390 px window, so it would scroll sideways. " \
        "Shorten the longest word of a column, drop a column or break the table in two"
    end
  end
end
