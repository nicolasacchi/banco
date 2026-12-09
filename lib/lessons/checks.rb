# frozen_string_literal: true

module Lessons
  # Grading of the inline questions of a lesson/2 (A9). The declared fields of a check are mapped to the spec the shared
  # graders take (Grading::Closed: choice, number, fraction, normalized_text, matching), with the id_map of the very
  # Diagnosis::Rekey call that shuffled this student's options; a span_select is graded as a set here. Grading stays pure
  # and shared; Grading::Recorder is not used and nothing counts for a skill state.
  #
  #   Lessons::Checks.grade(check, response, id_map, subject: "math") -> Graded
  #
  # +response+ is what the browser sent: a shown id (choice), a string (number, normalized_text), {"n","d","w"?}
  # (fraction), {shown left id => shown right id} (matching), [shown span ids] (span_select), at most 200 characters.
  module Checks
    MAX_RESPONSE = 200
    # verdict: "right" | "wrong" | "invalid"; code: the error code of the matched typical error (or the grader's slip);
    # message_it: the hint of the matched error, or why an answer cannot be read; error_index: which errors[] entry.
    Graded = Data.define(:verdict, :code, :message_it, :error_index, :normalized, :grader_version) do
      def right? = verdict == "right"
      def wrong? = verdict == "wrong"
      def invalid? = verdict == "invalid"
    end
    SLIPS = %w[it_accents es_accents it_apostrophe_accent].freeze # their hints are grading.slips.* (the page's language, D-356)

    module_function

    def grader_version = Grading.git_sha

    # Does an `input: bits` check show its switches (T9)? Not when an error under test is `padding_missing`: the switches always give the
    # whole width, so only a typed answer can be too short.
    def bits_switches?(check)
      check["input"] == "bits" && check["errors"].to_a.none? { |e| e["code"] == "padding_missing" }
    end

    # Is the response of a size the endpoint accepts at all (A9: at most 200 characters, student data)?
    def small?(response) = JSON.generate(response).size <= MAX_RESPONSE * 3 && flat_strings(response).all? { |s| s.size <= MAX_RESPONSE }

    def flat_strings(value)
      case value
      when String then [ value ]
      when Array then value.flat_map { |v| flat_strings(v) }
      when Hash then value.flat_map { |k, v| flat_strings(k) + flat_strings(v) }
      else []
      end
    end

    # The pure Rekey result for a check and seed (choice, matching, ordering), or an empty one.
    def rekey(check, seed)
      case check["component"]
      when "choice" then Diagnosis::Rekey.call(display: { "options" => check["options"] }, component: "choice", answer: check["answer"], seed: seed)
      when "matching" then Diagnosis::Rekey.call(display: { "left" => check["left"], "right" => check["right"] }, component: "matching", answer: check["answer"], seed: seed)
      when "tiles" then sequence_rekey(check, "tiles", seed)
      when "ordering" then sequence_rekey(check, "items", seed)
      else Diagnosis::Rekey::Result.new(display: {}, id_map: {}, shown_order: {})
      end
    end

    # Tiles and ordering items are shown shuffled (ids e1..eN) by the ordering re-key: never the key, its reverse, the stored
    # listing or a declared error as the first view.
    def sequence_rekey(check, field, seed)
      errors = check["errors"].to_a.map { |e| { "value" => e["answer"] } }
      Diagnosis::Rekey.call(display: { "elements" => check[field] }, component: "ordering", answer: check["answer"], seed: seed, errors: errors)
    end

    # {shown id => stored id} of a check for +seed+ (choice, matching, tiles, ordering: the shuffle; span_select: s1..sN in order;
    # select: t1..tN in the figure's reading order).
    def id_map(check, seed)
      return SelectTargets.id_map(check) if check["component"] == "select"
      return check["spans"].each_with_index.to_h { |s, i| [ "s#{i + 1}", s["id"] ] } if check["component"] == "span_select"

      rekey(check, seed).id_map
    end

    # The components whose input hands over JSON text (the page sends the text of items/*.js `raw`): the server reads it as data.
    STRUCTURED = %w[fraction matching span_select tiles ordering select].freeze

    # A String that is JSON for a Hash or an Array becomes that data, for the components that take data; anything else stays as sent.
    def structured(check, response)
      return response unless response.is_a?(String) && STRUCTURED.include?(check["component"]) && response.start_with?("{", "[")

      parsed = JSON.parse(response)
      parsed.is_a?(Hash) || parsed.is_a?(Array) ? parsed : response
    rescue JSON::ParserError
      response
    end

    def grade(check, response, id_map = nil, subject: nil)
      return invalid("unparseable") unless small?(response)

      response = structured(check, response)

      case check["component"]
      when "span_select" then span_select(check, response, id_map || {})
      when "tiles", "ordering" then sequence(check, response, id_map || {})
      when "select" then select(check, response, id_map || {})
      when "fraction" then closed(check, response, id_map, subject, form: check["mixed"] ? [ "mixed" ] : [])
      else closed(check, response, id_map, subject)
      end
    end

    def invalid(code, version = grader_version, detail: nil)
      Graded.new(verdict: "invalid", code: code, message_it: Grading::Result.message(code, detail: detail), error_index: nil, normalized: nil, grader_version: version)
    end

    # ---- the shared graders ----------------------------------------------------------------------

    # D-402: in a bilingual check the text the student read is the target one (`prompt_en`, `message_en`): `message_it` of a Graded is the message as the
    # student reads it, the target text of a pair (the reply's `tr` gives the Italian), else the Italian text of a legacy check.
    def message_of(entry) = entry && Lang.pick(entry, "message")

    def closed(check, response, id_map, subject, form: [])
      errors = check["errors"].to_a
      spec = Grading::Spec.new(
        component: check["component"], subject: subject, answer: check["answer"],
        errors: errors.each_with_index.map { |e, i| { "code" => "e#{i}", "value" => e["answer"] } },
        accept: accept_of(check), unit: check["unit"], form: form,
        profile: check["profile"], thousands: check["thousands"], contractions: check["contractions"], formula: check["formula"], format: check["format"],
        # a number may end with words they use (D-386); the text drawn beside the box is the check's own text too (D-421)
        item_texts: [ Lang.pick(check, "prompt"), Lang.pick(check, "answer_format"), check["input_before"], check["input_after"] ].grep(String),
        # a written word may be answered with the whole sentence around the check's `___` (D-339): the frame is its prompt
        display: { "options" => check["options"], "left" => check["left"], "right" => check["right"],
                   "stem_it" => (Lang.pick(check, "prompt") if check["component"] == "normalized_text") }.compact
      )
      result = Grading::Closed.grade(spec, response, id_map: id_map.presence)
      from_result(result, errors, spec.display)
    end

    # The accepted values of a check (D-409). A written answer whose key or accepted value holds a comma («Sí, te lo doy») is right without it («sí te lo doy»): the
    # grader ignores a final full stop and the case but not a comma, and an author should not have to list every comma-less twin. A comma between two digits is a
    # decimal mark and stays. A twin that equals a declared wrong answer is not added (that answer is declared wrong).
    def accept_of(check)
      accept = check["accept"]
      return accept unless check["component"] == "normalized_text" && check["formula"] != "sheet" # a comma in a formula is the decimal mark or an argument mark

      known = [ check["answer"], *accept ].compact.map(&:to_s)
      declared = check["errors"].to_a.filter_map { |e| e["answer"]&.to_s }
      twins = known.filter_map { |t| t.gsub(/(?<!\d),|,(?!\d)/, " ").squeeze(" ").strip if t.match?(/(?<!\d),|,(?!\d)/) }
      twins = twins.reject { |t| known.include?(t) || declared.any? { |d| Grading::Closed::Text.same_answer?(d, t) } }.uniq
      twins.empty? ? accept : accept.to_a + twins
    end

    def from_result(result, errors, display = {})
      return invalid(result.invalid_code, result.grader_version, detail: result.invalid_detail) if result.invalid?

      case result.verdict
      when "correct"
        Graded.new(verdict: "right", code: nil, message_it: nil, error_index: nil, normalized: result.normalized, grader_version: result.grader_version)
      when "nearly_correct" # one pair off is right, with the note (D-301)
        Graded.new(verdict: "right", code: nil, message_it: Grading::PairNote.line(display, result.normalized), error_index: nil, normalized: result.normalized, grader_version: result.grader_version)
      when "typical_error"
        index = result.error_codes.filter_map { |c| c[/\Ae(\d+)\z/, 1]&.to_i }.first
        entry = index && errors[index]
        slip = result.error_codes.find { |c| SLIPS.include?(c) }
        Graded.new(verdict: "wrong", code: entry&.[]("code") || slip, message_it: message_of(entry) || (slip && I18n.t("grading.slips.#{slip}")), error_index: index, normalized: result.normalized, grader_version: result.grader_version)
      else
        Graded.new(verdict: "wrong", code: nil, message_it: nil, error_index: nil, normalized: result.normalized, grader_version: result.grader_version)
      end
    end

    # ---- span_select: a set of span ids ------------------------------------------------------------

    def span_select(check, response, id_map)
      return invalid("unparseable") unless response.is_a?(Array) && response.all?(String)
      return invalid("empty") if response.empty?

      stored = response.map { |id| id_map[id] }
      return invalid("unparseable") if stored.any?(&:nil?) || stored.uniq.size != stored.size

      set = stored.sort
      normalized = JSON.generate(set)
      return Graded.new(verdict: "right", code: nil, message_it: nil, error_index: nil, normalized: normalized, grader_version: grader_version) if accepted_sets(check).include?(set)

      index = check["errors"].to_a.index { |e| e["answer"].is_a?(Array) && e["answer"].sort == set }
      entry = index && check["errors"][index]
      Graded.new(verdict: "wrong", code: entry&.[]("code"), message_it: message_of(entry), error_index: index, normalized: normalized, grader_version: grader_version)
    end

    # The sets of stored ids that a span_select or select check takes as right (D-413): the answer, then each `accept` entry, every one sorted.
    def accepted_sets(check)
      [ check["answer"], *check["accept"] ].map { |ids| ids.to_a.map(&:to_s).sort }
    end

    # ---- tiles and ordering: a sequence of ids ------------------------------------------------------

    # +response+: the shown ids (e1..eN) in the order the student built (tiles) or left (ordering). Right when it equals the
    # answer or one of the declared accept sequences; a typical error when it equals an errors[] sequence.
    def sequence(check, response, id_map)
      return invalid("unparseable") unless response.is_a?(Array) && response.all?(String)
      return invalid("empty") if response.empty?

      stored = response.map { |id| id_map[id] }
      return invalid("unparseable") if stored.any?(&:nil?) || stored.uniq.size != stored.size
      return invalid("incomplete") if check["component"] == "ordering" && stored.size != check["items"].size

      normalized = JSON.generate(stored)
      right = [ check["answer"] ] + check["accept"].to_a
      return Graded.new(verdict: "right", code: nil, message_it: nil, error_index: nil, normalized: normalized, grader_version: grader_version) if right.include?(stored)

      index = check["errors"].to_a.index { |e| e["answer"] == stored }
      entry = index && check["errors"][index]
      Graded.new(verdict: "wrong", code: entry&.[]("code"), message_it: message_of(entry), error_index: index, normalized: normalized, grader_version: grader_version)
    end

    # ---- select: tap targets of a drawing -----------------------------------------------------------

    # +response+: the tapped tN. pick `one`: exactly one tap, right when it is any member of the answer; `many`: exactly the set.
    def select(check, response, id_map)
      return invalid("unparseable") unless response.is_a?(Array) && response.all?(String)
      return invalid("empty") if response.empty?

      stored = response.map { |id| id_map[id] }
      return invalid("unparseable") if stored.any?(&:nil?) || stored.uniq.size != stored.size

      set = stored.sort
      normalized = JSON.generate(set)
      answer = check["answer"].to_a.map(&:to_s)
      right = check["pick"] == "one" ? (set.size == 1 && answer.include?(set.first)) || accepted_sets(check).drop(1).include?(set) : accepted_sets(check).include?(set)
      return Graded.new(verdict: "right", code: nil, message_it: nil, error_index: nil, normalized: normalized, grader_version: grader_version) if right

      index = check["errors"].to_a.index { |e| e["answer"].is_a?(Array) && e["answer"].map(&:to_s).sort == set }
      entry = index && check["errors"][index]
      Graded.new(verdict: "wrong", code: entry&.[]("code"), message_it: message_of(entry), error_index: index, normalized: normalized, grader_version: grader_version)
    end
  end
end
