# frozen_string_literal: true

module Validation
  # E-POSITION-IN-SHUFFLED (D-411): a text that names a row or an option of a shuffled list by its place. The options of a choice, the elements of an ordering, the tiles
  # of a tiles check and the rows and columns of a matching are shuffled for every student (Diagnosis::Rekey, items/matching.js, Lessons::Checks), so «la seconda
  # opzione», «the last row» or «la tercera respuesta» in a solution, a final, a message or a hint points at a place that is not on the student's screen.
  #
  # Conservative on purpose. A place counts only as a reference to a row or an option: an ordinal beside a noun for one of them («la terza risposta», «the first option»,
  # «la primera fila»), or, for a choice and a matching only (an ordering's «il primo» is the first of the answer's sequence, which is meant), an ordinal with its
  # article as the subject («La seconda è sbagliata», «the first one is wrong») or as the answer («È l'ultima.»). «La prima volta», «la prima guerra mondiale», «the first time»
  # and an ordinal of a text or a passage («la prima frase del testo») are prose and never fire. A noun for a sentence («frase», «sentence», «oración») counts only when the
  # list holds sentences (+sentence_list?+): with the words of one sentence, «la prima frase» is the stem's own.
  module ShuffledPosition
    ORDINAL = {
      it: "prim[ao]|second[ao]|terz[ao]|quart[ao]|quint[ao]|penultim[ao]|ultim[ao]",
      en: "first|second|third|fourth|fifth|penultimate|last",
      es: "primer[oa]?|segund[oa]|tercer[oa]?|cuart[oa]|quint[oa]|penúltim[oa]|últim[oa]"
    }.freeze
    # A noun for a row, a column or an option, and (SENTENCE) one for a sentence of a list of sentences.
    ROW = {
      it: "opzione|risposta|alternativa|scelta|riga|voce|colonna|coppia|tessera|casella",
      en: "option|answer|choice|row|column|pair|tile",
      es: "opción|respuesta|alternativa|fila|columna|pareja|ficha"
    }.freeze
    SENTENCE = {
      it: "frase|affermazione|proposizione|definizione",
      en: "sentence|statement|definition",
      es: "frase|oración|afirmación|definición"
    }.freeze
    # «la prima frase del testo»: the place of a line inside a passage the student reads, not of a row.
    PASSAGE = "(?:del|dello|della|dei|nel|nella|di|of|in|from|de|del|en)\\s+(?:the\\s+|la\\s+|el\\s+)?(?:testo|brano|passo|paragrafo|citazione|poesia|lettera|versi?|strofa|canto|periodo|" \
              "text|passage|poem|letter|paragraph|quote|story|dialogue|texto|poema|carta|párrafo|cita|historia|diálogo)"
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

    module_function

    # The matched phrase of +text+ that names a place of a shuffled list, or nil. +kind+: :choice, :matching, :ordering (and a tiles check). +sentences+: the list
    # holds sentences (see +sentence_list?+).
    def find(text, kind:, sentences: true)
      return nil unless text.is_a?(String)

      lower = text.gsub(MATH, " ").unicode_normalize(:nfkc).downcase.tr("\u2019", "'")
      patterns(kind, sentences).each do |re|
        hit = lower[re]
        return hit.strip if hit
      end
      nil
    end

    # Does a list hold at least two sentences? Texts of four words or more, or ending on a stop.
    def sentence_list?(*lists)
      lists.any? do |texts|
        texts.count { |t| t.to_s.match?(/[.!?…]\s*\z/) || t.to_s.scan(Readability::WORD).size >= SENTENCE_WORDS } >= 2
      end
    end

    def message(phrase, where)
      "#{where}: the text names a row or an option by its place (#{phrase.inspect}): the options, elements and rows are shuffled for every student, so name it by its text, never by its place"
    end

    def patterns(kind, sentences)
      @patterns ||= {}
      @patterns[[ kind == :matching || kind == :choice, sentences ]] ||= build(kind == :matching || kind == :choice, sentences).freeze
    end

    def build(bare, sentences)
      ORDINAL.keys.flat_map do |lang|
        nouns = sentences ? "#{ROW[lang]}|#{SENTENCE[lang]}" : ROW[lang]
        ord = "(?:#{ORDINAL[lang]})"
        list = [ Regexp.new("#{FRONT}#{ord}\\s+(?:#{nouns})#{EDGE}(?!\\s+#{PASSAGE}#{EDGE})") ]
        if bare
          list << Regexp.new("#{FRONT}#{ARTICLE[lang]}#{ord}#{ONE[lang]}(?=\\s+(?:#{COPULA[lang]})#{EDGE})")
          list << Regexp.new("#{FRONT}(?:#{VERB[lang]})\\s+#{ARTICLE[lang]}#{ord}#{ONE[lang]}#{STOP}")
        end
        list
      end
    end
    private_class_method :patterns, :build
  end
end
