module Practice
  # The sentences the student reads from the practice engine (A8.2, A9.4), in the language of his page (D-356). Every sentence is an
  # approved stored text chosen by code (firm rule 1): the locale files (course.*.yml, grading.*.yml) and the item's error
  # catalogue, which is course content (Italian, or in a bilingual item the language it teaches with its Italian beside it, D-402). Nothing is generated.
  module Messages
    module_function

    # The sentence of an answer's outcome. typical: the catalogue message of the first error code
    # (nil when the item has none). closing: the serve ends with this answer after a wrong try, so a
    # non-typical failure says "second_wrong" (rows 6 and 8 of the state machine).
    # near: :typo or :one_word (Grading::NearText.kind, practice/3) words a near miss, :era (D-421) the line of a wrong era on a right year; nil is the grader's own near miss (a spelling policy).
    def feedback(outcome, typical: nil, violations: [], closing: false, hint: true, near: nil)
      unrecognised = I18n.t(hint ? "practice.unrecognised" : "practice.unrecognised_no_hint")
      case outcome.to_sym
      when :correct then I18n.t("practice.correct")
      when :correct_aided then I18n.t("practice.correct_aided")
      when :typical_error then typical.presence || unrecognised
      when :unrecognised then closing ? I18n.t("practice.second_wrong") : (near&.to_sym == :era ? I18n.t("practice.era_swap") : unrecognised)
      when :form then closing ? I18n.t("practice.second_wrong") : form(violations)
      when :near_miss then closing ? I18n.t("practice.second_wrong") : near_miss(near)
      when :contested then I18n.t("practice.contested")
      when :undetermined then I18n.t("practice.undetermined")
      end
    end

    # The keys of a graded reply that hold the sentence: `{message_it}` (the page's sentence; for a legacy item the catalogue message is Italian text
    # as it always was) or, for a typical error of a bilingual item, the catalogue message in the language it teaches and its authored Italian,
    # `{message_<lang>, message_it}` (D-402). entry: the item's catalogue entry for the code, nil when it has none. Everything but the catalogue
    # message is chrome and stays one sentence in the page's language.
    def feedback_keys(outcome, entry, **options)
      target = entry && Items::Text.message(entry)
      text = feedback(outcome, typical: target, **options)
      lang = entry && Items::Text.lang(entry, "message")
      return { message_it: text } unless lang && outcome.to_sym == :typical_error && target.present?

      { "message_#{lang}": text, message_it: entry["message_it"] }
    end

    # The line after a try that is not right on an item with rows (D-363): how many rows were right, never which. rows: [right, total] or nil.
    # nil when the try is right, was sent to the teacher or could not be judged, or when every row is right.
    def rows_line(outcome, rows)
      return nil unless rows && %i[typical_error unrecognised form near_miss].include?(outcome.to_sym)

      right, total = rows
      I18n.t("practice.rows_right", right: right, total: total) if right < total
    end

    def near_miss(near)
      case near&.to_sym
      when :typo then I18n.t("practice.near_typo")
      when :one_word then I18n.t("practice.near_one_word")
      else I18n.t("practice.near_miss")
      end
    end

    # The note under a right answer written as a whole sentence around the blank: only the words in place of ___ were asked.
    def full_sentence_note(part) = I18n.t("practice.full_sentence_note", part: part)

    # The note under a right number that was written with a unit word of the item (D-386): the number was graded, next time only the number.
    def unit_word_note(word) = I18n.t("practice.unit_word_note", word: word)

    # The checker's form violations (and the fraction ones) as a sentence (grading.form.*); the generic one for a violation without its own.
    def form(violations)
      violation = Array(violations).first
      violation ? I18n.t("grading.form.#{violation}", default: :"practice.form") : I18n.t("practice.form")
    end

    # An extra line with a credit: the accents note or the form message of a declared form skill.
    def note(evidence_key, violations: [], pair_note: nil)
      case evidence_key.to_s
      when "nearly_correct" then pair_note
      when "orthography_slip" then I18n.t("practice.accents_note")
      when "wrong_form_declared" then form(violations)
      end
    end

    def state_it(state) = I18n.t("states.#{state}")

    # The word for a skill the student reads on his pages (D-378): the state's, except a skill the entry test showed and nothing since moved, which
    # is «Già sapevi» wherever the topic is listed (the subject list, the topic page, the practice header). +skill_state+: a Practice::SkillState.
    def skill_state_it(skill_state) = skill_state.known? ? I18n.t("state_known") : state_it(skill_state.state)

    # Corrections without help counted toward demonstration (0..3), only while the skill is "in studio"; nil otherwise.
    def clean_count(why) = why[:code].to_s == "in_study" ? why[:n].to_i.clamp(0, 3) : nil

    # The "perché" sentence of a SkillState's why = {code:, ...}.
    def why_it(why)
      why = why.dup
      code = why.delete(:code)
      why[:date] = why[:date].strftime("%d/%m/%Y") if why[:date].respond_to?(:strftime)
      why[:previous] = state_it(why[:previous]).downcase if why[:previous]
      I18n.t("why.#{code}", **why)
    end

    # What a skill still needs to be demonstrated (practice/6 section 5: 3 distinct exercises right without help, 2 of them hard
    # to guess), read from the fold's why: {exercises:, long:, more_long:} or nil when nothing is missing.
    #   exercises: new right exercises needed (the larger of the 3 in all and the 2 hard to guess); long: how many of them hard to guess;
    #   more_long: true when the hard ones are asked on top of the plain count (the plain count is the larger need). When the hard ones alone are
    #   the larger need (two right ones, both easy: 2 of 3, and 2 hard ones still to go), the plain count is not named at all, so that the line
    #   never says «2 of 3» next to «still 2» about the same thing (D-378).
    # A skill not begun, or only seeded to recover or to learn, lacks everything; demonstrated, consolidated and «da ripassare» lack nothing here.
    def missing(why)
      case why[:code].to_s
      when "in_study" then done, low = why[:n].to_i, why[:low].to_i
      when "not_seen", "seed_to_recover", "seed_to_learn" then done = low = 0
      else return nil
      end
      need = [ Rules::V6::DEMONSTRATE_CORRECT_UNAIDED - done, 0 ].max
      need_long = [ Rules::V6::DEMONSTRATE_MIN_LOW_GUESS - low, 0 ].max
      return nil if need.zero? && need_long.zero?

      return { exercises: need_long, long: need_long, more_long: false } if need_long > need

      { exercises: need, long: need_long, more_long: need.positive? && need_long.positive? }
    end

    # The sentences of what is missing, as one text; nil when nothing is missing.
    def missing_it(why)
      gap = missing(why) or return nil
      only_long = gap[:long].positive? && !gap[:more_long] # the count is met; only the hard ones are lacking
      lines = [ I18n.t(only_long ? "practice.missing.long" : "practice.missing.exercises", count: gap[:exercises]) ]
      lines << I18n.t("practice.missing.long_among", count: gap[:long]) if gap[:more_long]
      lines.join(" ")
    end

    # The one line of Oggi's «Riprendi» card for a topic: the most useful thing missing across its skills. entries: [[skill label, why], ...].
    # The skill nearest to done comes first; nil when nothing is missing.
    def close_line(entries)
      gaps = entries.filter_map { |label, why| (gap = missing(why)) && [ label, gap ] }
      label, gap = gaps.min_by { |_, g| g[:exercises] }
      I18n.t("today.close_line.exercises", skill: label, count: gap[:exercises]) if gap
    end

    # The page's line when the served exercise is the same item as the one before (Practice::Repeat, D-348).
    def same_item_it = I18n.t("practice.same_item")

    def reason_it(reason)
      case reason.to_s
      when "prova_questo" then I18n.t("practice.try_this_reason")
      when "reseen" then I18n.t("practice.reseen")
      when "after_solution" then I18n.t("practice.after_solution")
      end
    end
  end
end
