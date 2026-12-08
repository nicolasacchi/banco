# frozen_string_literal: true

module Validation
  # E-POSITION-IN-SHUFFLED (D-411): a text that names a row or an option of a shuffled list by its place. The options of a choice, the elements of an ordering, the tiles
  # of a tiles check and the rows and columns of a matching are shuffled for every student (Diagnosis::Rekey, items/matching.js, Lessons::Checks), so «la seconda
  # opzione», «the last row» or «la tercera respuesta» in a solution, a final, a message or a hint points at a place that is not on the student's screen.
  #
  # Precise on purpose (D-418; the first rule, D-411, gave 153 hits on the approved course and only 4 were real). A text names a place of the shuffled list only when the
  # ordinal can refer to nothing else the student sees, in three forms:
  #   - an ordinal beside a noun for a row, a column or an option of the list's own kind («la terza risposta», «the first option», «la primera fila»); a choice has no
  #     «riga», «colonna» or «coppia»; a noun for a sentence («frase», «sentence», «oración») counts only when the list holds sentences (+sentence_list?+);
  #   - for a choice and a matching only (an ordering's «il primo» is the first of the answer's sequence, which is meant), an ordinal with its article as the subject
  #     («La seconda è sbagliata», «the first one is wrong»);
  #   - the same as the answer («È l'ultima.», «Choose the second one.»), when the verb opens its clause or follows the word for the answer («La risposta è la terza.»).
  # And never when the ordinal has another referent: inside a quotation or a `[[lang:..]]` span, with a syllable or an accent in the text, when the stem, the prompt or
  # an option of the list itself says the same ordinal («il quarto numero», an option «La prima»), when it counts a noun of the text («la prima frase del testo»,
  # «la prima coppia nella figura», «la prima frase dice:», «la seconda frase: …», «la prima riga che chi riceve legge», «l'ultima risposta di Josh»), the sentences of a
  # passage the student reads (a stem with two statements), or the second member of a pair or a count the text has just named («Il primo numero è…, il secondo è…»,
  # «sono due frasi: la seconda…»). What stays flagged is a bare ordinal or an ordinal with a row noun that only the shuffled list can explain.
  module ShuffledPosition
    ORDINAL = {
      it: "prim[ao]|second[ao]|terz[ao]|quart[ao]|quint[ao]|penultim[ao]|ultim[ao]",
      en: "first|second|third|fourth|fifth|penultimate|last",
      es: "primer[oa]?|segund[oa]|tercer[oa]?|cuart[oa]|quint[oa]|penúltim[oa]|últim[oa]"
    }.freeze
    # A noun for a row, a column or an option, and (SENTENCE) one for a sentence of a list of sentences. A choice has options only: its «riga» is a line of the text.
    ROW = {
      it: "opzione|risposta|alternativa|scelta|riga|voce|colonna|coppia|tessera|casella",
      en: "option|answer|choice|row|column|pair|tile",
      es: "opción|respuesta|alternativa|fila|columna|pareja|ficha"
    }.freeze
    OPTION = {
      it: "opzione|risposta|alternativa|scelta|voce",
      en: "option|answer|choice",
      es: "opción|respuesta|alternativa"
    }.freeze
    SENTENCE = {
      it: "frase|affermazione|proposizione|definizione",
      en: "sentence|statement|definition",
      es: "frase|oración|afirmación|definición"
    }.freeze
    # «la prima frase del testo»: the place of a line inside a passage or a figure the student reads, not of a row.
    PASSAGE = "(?:del|dello|della|dei|nel|nella|nello|di|of|in|from|de|del|en)\\s+(?:the\\s+|la\\s+|el\\s+)?(?:testo|brano|passo|paragrafo|citazione|poesia|lettera|versi?|strofa|canto|periodo|" \
              "figura|tabella|schema|grafico|immagine|mappa|disegno|messaggio|e-mail|" \
              "text|passage|poem|letter|paragraph|quote|story|dialogue|figure|table|chart|picture|map|texto|poema|carta|párrafo|cita|historia|diálogo|figura|tabla|gráfico|mapa|imagen)"
    EDGE = "(?![[:alpha:]])"
    FRONT = "(?<![[:alpha:]])"
    # What ends a reference that is the answer itself: «È l'ultima.», «Choose the second one.»
    STOP = "(?=\\s*(?:[.,;:!?)»\"]|\\z))"
    COPULA = {
      it: "è|era|sono|non",
      en: "is|are|was|isn't|aren't|doesn't|does|has|fits|works|sounds",
      es: "es|está|son|no|va|vale|sirve"
    }.freeze
    ARTICLE = { it: "(?:(?:la|il|lo)\\s+|l'\\s*)", en: "the\\s+", es: "(?:la|el|las|los)\\s+" }.freeze
    VERB = { it: "è|era|scegli|vale", en: "is|choose|pick|select|take", es: "es|elige|escoge|vale" }.freeze
    ONE = { it: "", en: "(?:\\s+one)?", es: "" }.freeze
    MATH = /\$[^$]*\$/
    SENTENCE_WORDS = 4

    # What the ordinal can name outside the list.
    QUOTED = /«[^»]*»|“[^”]*”|"[^"]*"|\[\[[^\]]*\]\]/
    # A syllable or an accent: the ordinal counts the syllables of a word («la sillaba forte è la penultima»).
    SYLLABLE = /sill?ab|síla?b|\btilde|\baccent/i
    # After the noun: a text that says (a sentence of a text «dice»), a relative clause («la prima riga che chi riceve legge»), a person's
    # own words («l'ultima risposta di Josh»).
    SAYS = /\A\s+(?:dice|dicono|spiega|spiegano|racconta|afferma|says?|dice)(?![[:alpha:]])/i
    # A label heads a listing («Prima frase: …», «Seconda frase: …»): the ordinal has no article and opens a sentence.
    LABEL = /\A\s*:/
    LABEL_FRONT = /(?:\A|[.!?;]\s*)\z/
    RELATIVE = /\A\s+(?:che|that|which|que)(?![[:alpha:]])/i
    OWNED = /\A\s+(?:di|of|de)\s+(?-i:\p{Lu})/i
    # The noun an ordinal counts when it is no row: «il primo numero è…, il secondo è…», «la prima crociata».
    CONTENT = "numer[oi]|rapporto|reagente|membro|fattore|termine|addendo|valore|cognome|califfo|criterio|crociata|continente|provincia|redazione|tempo|lato|angolo|" \
              "equazione|incognita|punto|numero|number|term|member|factor|ratio|número|término|miembro"
    # «le due cose», «sono due frasi»: a count of something else than the rows, which the next ordinal takes up.
    ROW_STEMS = "opzion|rispost|alternativ|scelt|righ|voc|colonn|copp|tesser|casell|option|answer|choice|row|column|pair|tile|opcion|opción|respuest|fila|pareja|ficha"
    SENTENCE_STEMS = "fras|affermazion|proposizion|definizion|sentence|statement|definition|oracion|oración|afirmacion|afirmación"
    # The words for «the answer», before a verb that opens the answer form: «La risposta è la terza.»
    ANSWER = "risposta|soluzione|scelta|giusta|corretta|quindi|allora|dunque|answer|solution|choice|so|then|respuesta|solución|entonces|correcta"
    # The ordinals as one key, in the three languages, and where the student sees them: after an article or a preposition with its article.
    ORDINAL_KEYS = {
      first: %w[prim first primer], second: %w[second segund], third: %w[terz third tercer], fourth: %w[quart fourth cuart],
      fifth: %w[quint fifth], penultimate: %w[penultim penúltim], last: %w[ultim últim last]
    }.freeze
    ECHO = "(?<![[:alpha:]])(?:(?:il|lo|la|le|gli|i|dal|dalla|dallo|nel|nella|nello|del|della|dello|al|alla|allo|the|el|las|los|en)\\s+|l')"

    module_function

    # The matched phrase of +text+ that names a place of a shuffled list, or nil. +kind+: :choice, :matching, :ordering (and a tiles check). +sentences+: the list
    # holds sentences (see +sentence_list?+). +shown+: what the student reads beside the list (the stem, the prompt, a passage, a table's cells) and +options+ the texts of the
    # list itself: an ordinal that they say too is theirs.
    def find(text, kind:, sentences: true, shown: nil, options: [])
      return nil unless text.is_a?(String)

      plain = text.gsub(MATH, " ").unicode_normalize(:nfkc).tr("\u2019", "'")
      return nil if plain.match?(SYLLABLE)

      outside = plain.gsub(QUOTED, " ")
      quoted = outside.size != plain.size
      echo = [ shown, *options ].grep(String).map { |t| t.gsub(MATH, " ").unicode_normalize(:nfkc).tr("\u2019", "'") }
      passage = passage?(shown)
      patterns(kind, sentences).each do |form, re|
        outside.to_enum(:scan, re).map { Regexp.last_match }.each do |m|
          next if echoed?(echo, m[:ord])

          after = outside[m.end(0)..]
          ok = form == :row ? row_hit?(m, after, outside[0...m.begin(0)], passage) : !quoted && bare_hit?(form, sentences, outside[0...m.begin(0)])
          return m[0].strip.downcase if ok
        end
      end
      nil
    end

    # Does a list hold at least two sentences? Texts of four words or more, or ending on a stop.
    def sentence_list?(*lists)
      lists.any? do |texts|
        texts.count { |t| t.to_s.match?(/[.!?…]\s*\z/) || t.to_s.scan(Readability::WORD).size >= SENTENCE_WORDS } >= 2
      end
    end

    # The strings of +nodes+ (hashes, arrays, strings) as one text, one line each: what the student reads beside a list.
    def texts(*nodes)
      nodes.flat_map { |node| Canonical.strings(node).map(&:last) }.join("\n")
    end

    # A text the student reads that holds a passage: two statements (a stem that is one sentence and a question is no passage).
    def passage?(shown)
      return false unless shown.is_a?(String)

      shown.gsub(MATH, " ").split(/(?<=[.!…»”])\s+/).count { |s| !s.end_with?("?") && s.scan(Readability::WORD).size >= 3 } >= 2
    end

    def message(phrase, where)
      "#{where}: the text names a row or an option by its place (#{phrase.inspect}): the options, elements and rows are shuffled for every student, so name it by its text, never by its place"
    end

    # An ordinal beside a noun: not a sentence of a passage, a label, a relative clause, a person's words.
    def row_hit?(match, after, before, passage)
      return false if after.match?(SAYS) || after.match?(RELATIVE) || after.match?(OWNED) || (after.match?(LABEL) && before.match?(LABEL_FRONT))

      !(passage && match[:noun].match?(sentence_nouns))
    end

    # A bare ordinal: not the second member of a pair or a count the text has just named, and, for the answer form, the verb opens its clause.
    def bare_hit?(form, sentences, before)
      return false if before.match?(count(sentences)) || before.match?(/#{ordinal_any}\s+(?:#{CONTENT})(?![[:alpha:]])/io)
      return true unless form == :answer

      before.match?(/(?:\A|[.!?:;]\s*)\z/) || before.match?(/(?<![[:alpha:]])(?:#{ANSWER})\s*\z/i)
    end

    # Do the stem, the prompt or an option of the list say the same ordinal, after an article («il quarto numero», an option «La prima»)?
    def echoed?(echo, word)
      stems = ORDINAL_KEYS.values.find { |list| list.any? { |stem| word.downcase.start_with?(stem) } } or return false
      re = /#{ECHO}(?:#{stems.join('|')})/i
      echo.any? { |t| t.match?(re) }
    end

    def count(sentences)
      @count ||= {}
      @count[sentences] ||= /(?<![[:alpha:]])(?:due|tre|quattro|cinque|two|three|four|dos|tres|cuatro)\s+(?!(?:#{ROW_STEMS}#{"|#{SENTENCE_STEMS}" if sentences}))\p{L}+/i
    end

    def ordinal_any = @ordinal_any ||= "(?:#{ORDINAL.values.join('|')})"
    def sentence_nouns = @sentence_nouns ||= /\A(?:#{SENTENCE.values.join('|')})\z/i

    def patterns(kind, sentences)
      @patterns ||= {}
      @patterns[[ kind == :matching || kind == :choice, kind == :choice, sentences ]] ||= build(kind == :matching || kind == :choice, kind == :choice, sentences).freeze
    end

    def build(bare, choice, sentences)
      ORDINAL.keys.flat_map do |lang|
        nouns = choice ? OPTION[lang] : ROW[lang]
        nouns = "#{nouns}|#{SENTENCE[lang]}" if sentences
        ord = "(?<ord>#{ORDINAL[lang]})"
        list = [ [ :row, Regexp.new("#{FRONT}#{ord}\\s+(?<noun>#{nouns})#{EDGE}(?!\\s+#{PASSAGE}#{EDGE})", Regexp::IGNORECASE) ] ]
        if bare
          list << [ :subject, Regexp.new("#{FRONT}#{ARTICLE[lang]}#{ord}#{ONE[lang]}(?=\\s+(?:#{COPULA[lang]})#{EDGE})", Regexp::IGNORECASE) ]
          list << [ :answer, Regexp.new("#{FRONT}(?:#{VERB[lang]})\\s+#{ARTICLE[lang]}#{ord}#{ONE[lang]}#{STOP}", Regexp::IGNORECASE) ]
        end
        list
      end
    end
    private_class_method :patterns, :build, :row_hit?, :bare_hit?, :echoed?, :ordinal_any, :sentence_nouns, :count
  end
end
