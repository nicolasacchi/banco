# frozen_string_literal: true

module Practice
  # The serve state machine (A8.3), pure. A serve's state is derived from its tries, its hint and
  # solution events and the clock; nothing is stored. An open serve is replaced when the topic revision it was made on is no
  # longer the one the student is shown, or the item revision is no longer pinned there (the caller says so, D-377); else
  # abandoned when it is older than OPEN_SERVE_HOURS or superseded (the caller says a newer serve of the same student on the
  # same item exists). A closed serve stays closed. call derives the Status; step says what an
  # event does to it (table rows 1-18), so the recorder only writes what the step names. A contest («Per me va bene così»,
  # practice/3, D-389) is the student sending the latest try, whatever is not right in it, to the teacher: the try is contested, the serve closes.
  module ServeState
    V7 = Rules::V7

    Status = Data.define(:state, :closed_by, :w, :near_misses, :hints_shown, :solution_sent, :next_try_number, :actions)

    # result: :accept (write), :noop (nothing to write: invalid answer, repeated hint, solution again),
    # :closed (HTTP 409), :bad_hint (HTTP 422). closes_as: the closed_by the event causes. solution_reason:
    # the solution_shown reason to write. auto_hint: write the next hint with auto true (hint_n).
    Step = Data.define(:result, :closes_as, :solution_reason, :auto_hint, :hint_n)

    EVENTS = %i[answer hint solution_request contest].freeze
    # A contested try is the student's act on a stored try, never the outcome of an answer.
    ANSWER_OUTCOMES = (Outcome::OUTCOMES - [ :contested ] + [ :invalid ]).freeze
    # D-389: every try that is not right (the student may be the one who is right: «Per me va bene così»); never a right try, an undetermined one or a contested one.
    CONTESTABLE = %i[typical_error unrecognised form near_miss].freeze

    module_function

    def call(serve:, tries:, events:, hints_total:, now:, superseded: false, replaced: false)
      w, near, closed_by, tries = scan(tries.sort_by(&:try_number))
      solutions = events.select { |e| e.kind.to_s == "solution_shown" }
      # practice/7 (D-433): he has seen the solution, so the exercise is over whatever the tries say: he asked for it, or the teacher's verdict on a try has
      # taken back what closed the serve when the solution was sent (a contest, a last try).
      closed_by ||= :solution if solutions.any?
      hints = events.select { |e| e.kind.to_s == "hint_shown" }.map(&:n).uniq.size
      state = if closed_by then :closed
      elsif replaced then :replaced
      elsif superseded || now - serve_time(serve) > V7::OPEN_SERVE_HOURS * 3600 then :abandoned
      else :open
      end
      Status.new(state: state, closed_by: closed_by, w: w, near_misses: near, hints_shown: [ hints, hints_total.to_i ].min,
                 solution_sent: solutions.any?, next_try_number: state == :open ? tries.size + 1 : nil,
                 actions: actions(state, closed_by, tries.last, solutions))
    end

    # The tries that count: up to and including the one that closed the serve. A try stored after it (the teacher resolved an
    # earlier try right, D-352) is not part of the serve any more: not for its state, not for the fold.
    def counted(tries) = scan(tries.sort_by(&:try_number)).last

    # [wrong tries, near misses, closed_by or nil, the tries up to the closing one] of tries in order of try number.
    def scan(tries)
      w = near = 0
      closed_by = nil
      counted = tries.take_while do |t|
        next false if closed_by

        case contested?(t) ? :contested : t.outcome.to_sym
        when :contested then closed_by = :contested
        when :correct, :correct_aided then closed_by = :correct
        when :typical_error
          w += 1
          closed_by = :wrong
        when :unrecognised, :form
          w += 1
          closed_by = :wrong if w >= V7::MAX_WRONG_TRIES
        when :near_miss
          near += 1
          closed_by = :near_miss if near > V7::MAX_NEAR_MISS_RETRIES
        when :undetermined then closed_by = :undetermined
        else raise ArgumentError, "unknown outcome #{t.outcome.inspect}"
        end
        true
      end
      [ w, near, closed_by, counted ]
    end

    def contested?(try) = try.contested || try.outcome.to_sym == :contested

    def serve_time(serve) = serve.respond_to?(:at) ? serve.at : serve.created_at

    # A try is aided when a hint of the serve was shown, a W try exists on it, or the serve is a re-seen one.
    def aided?(reason:, w:, hints_shown:) = reason.to_s == "reseen" || w.to_i.positive? || hints_shown.to_i.positive?

    def actions(state, closed_by, last, solutions)
      return [] if %i[abandoned replaced].include?(state)

      base = state == :open ? open_actions(last) : closed_actions(closed_by, last, solutions)
      contest_allowed?(state, closed_by, last, solutions) ? base + %i[contest] : base
    end

    # Row 16 (D-389, D-395): a contest is allowed on the latest try when it is not right (CONTESTABLE: typical error, unrecognised, form,
    # near miss) and not contested yet, on an open serve or on one closed `wrong`, `near_miss` or `solution` (the solution he asked for on
    # an open serve does not take the try back); never without a try, on a right try, twice (a try he sent stays sent once the teacher has
    # settled it, and so does a serve that got its solution from a contest, D-433), or on a serve closed any other way (right, undetermined, contested).
    def contest_allowed?(state, closed_by, last, solutions)
      return false unless last && !contested?(last) && !last.sent && CONTESTABLE.include?(last.outcome.to_sym)
      return false if solutions.any? { |e| e.reason.to_s == "after_contest" }

      state == :open || (state == :closed && %i[wrong near_miss solution].include?(closed_by))
    end

    def closed_actions(closed_by, last, solutions)
      case closed_by
      when :correct, :undetermined, :contested then %i[next back]
      when :near_miss then %i[after_solution next back]
      when :solution then %i[after_solution back]
      when :wrong then wrong_actions(last, solutions)
      end
    end

    def open_actions(last)
      return %i[show_solution] unless last

      last.outcome.to_sym == :near_miss ? %i[retry] : %i[retry show_solution]
    end

    # Row 2 (typical error at once, solution not sent yet), row 13 (after "Mostra la soluzione"), row 6.
    def wrong_actions(last, solutions)
      typical = last&.outcome&.to_sym == :typical_error
      return typical ? %i[prova_questo show_solution back] : %i[show_solution back] if solutions.empty?

      row6 = solutions.any? { |e| e.reason.to_s == "after_last_try" }
      row6 && typical ? %i[prova_questo after_solution back] : %i[after_solution back]
    end

    # What event does to a serve in status. outcome: the answer's outcome (Practice::Outcome, or :invalid).
    # hint_n: the n of a hint request. hints_total: how many hints the instance has.
    def step(status, event, outcome: nil, hint_n: nil, hints_total: 0)
      raise ArgumentError, "unknown event #{event.inspect}" unless EVENTS.include?(event)

      case event
      when :answer then answer_step(status, outcome, hints_total)
      when :hint then hint_step(status, hint_n, hints_total)
      when :contest then contest_step(status)
      else solution_step(status)
      end
    end

    def answer_step(status, outcome, hints_total)
      raise ArgumentError, "unknown outcome #{outcome.inspect}" unless ANSWER_OUTCOMES.include?(outcome&.to_sym)
      return result(:closed) unless status.state == :open
      return result(:noop) if outcome.to_sym == :invalid # row 10

      case outcome.to_sym
      when :correct, :correct_aided then result(:accept, closes_as: :correct, solution_reason: "after_correct") # rows 1, 5
      when :typical_error
        status.w.zero? ? result(:accept, closes_as: :wrong) : result(:accept, closes_as: :wrong, solution_reason: "after_last_try") # rows 2, 6
      when :unrecognised, :form then wrong_step(status, outcome.to_sym, hints_total)
      when :near_miss
        status.near_misses.zero? ? result(:accept) : result(:accept, closes_as: :near_miss, solution_reason: "after_last_try") # rows 7, 8
      when :undetermined then result(:accept, closes_as: :undetermined, solution_reason: "after_undetermined") # row 9
      end
    end

    # Rows 3, 4, 6.
    def wrong_step(status, outcome, hints_total)
      return result(:accept, closes_as: :wrong, solution_reason: "after_last_try") if status.w >= V7::MAX_WRONG_TRIES - 1

      auto = outcome == :unrecognised && status.hints_shown < hints_total
      result(:accept, auto_hint: auto, hint_n: auto ? status.hints_shown + 1 : nil)
    end

    # Row 11 (and an idempotent repeat of a hint already shown; row 15 when closed).
    def hint_step(status, n, hints_total)
      return result(:closed) unless status.state == :open
      return result(:bad_hint) unless n.is_a?(Integer) && n >= 1
      return result(:noop, hint_n: n) if n <= status.hints_shown
      return result(:accept, hint_n: n) if n == status.hints_shown + 1 && n <= hints_total

      result(:bad_hint)
    end

    # Rows 12, 13, 14, 15.
    def solution_step(status)
      case status.state
      when :open then result(:accept, closes_as: :solution, solution_reason: "requested")
      when :closed
        if status.solution_sent then result(:noop) # row 14
        elsif status.closed_by == :wrong then result(:accept, solution_reason: "after_wrong") # row 13
        else result(:closed)
        end
      else result(:closed)
      end
    end

    # Rows 16, 17: a contest when `contest` is among the actions; again on a serve already closed `contested` it is
    # a noop (the same answer); anything else is closed (HTTP 409 not_contestable).
    def contest_step(status)
      return result(:accept, closes_as: :contested, solution_reason: status.solution_sent ? nil : "after_contest") if status.actions.include?(:contest)

      status.closed_by == :contested ? result(:noop) : result(:closed)
    end

    def result(kind, closes_as: nil, solution_reason: nil, auto_hint: false, hint_n: nil)
      Step.new(result: kind, closes_as: closes_as, solution_reason: solution_reason, auto_hint: auto_hint, hint_n: hint_n)
    end
  end
end
