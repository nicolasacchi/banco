module Search
  # «Vai a» (D-440): the exam papers and the games in the student's search, on top of what the index finds. They are about 40 titles, so they are matched here, in Ruby,
  # against his own catalogs: nothing of them is in the index, and of a paper only the title is read.
  #
  #   Search::Places.new(exams: Exams::Shelf, games: Course::Games).call("esame di storia")   # => [Place]
  #
  # What finds what: the words of the kind alone («prova», «prove d'esame», «giochi») the page of all of them; those words and a subject («esame di storia») the
  # papers, or the games, of that subject; a title or words of it, with the words of the kind or without («longobardi», «gioco globo»), the paper or the game.
  # The interface may be in English, so its words are there too. `typos: true` forgives as the index does (Text.tolerance), for a question that found nothing.
  class Places
    EXAMS = %w[prova prove esame esami exam exams paper papers].freeze
    GAMES = %w[gioco giochi giocare game games].freeze
    FILLERS = %w[the of in for and my mio mia miei mie tutte tutti all].to_set.freeze # what Text::STOPWORDS does not have
    LIMIT = 8

    # kind: :exams, :subject_exams, :exam, :games, :game; subject: a SubjectView or nil; key: of the paper or of the game; title: theirs (Italian).
    Place = Data.define(:kind, :subject, :key, :title) do
      def initialize(kind:, subject: nil, key: nil, title: nil) = super
    end

    def initialize(exams:, games:)
      @exams = exams
      @games = games
    end

    # Does a word of the question, as typed, say «prova», «esame» or «gioco»?
    def named?(query) = terms_of(query).any? { |term| (EXAMS + GAMES).include?(term) }

    def call(query, typos: false)
      terms = terms_of(query)
      return [] if terms.empty?

      @typos = typos
      @last = terms.last
      exam_words, rest = terms.partition { |term| any?(EXAMS, term) }
      game_words, rest = rest.partition { |term| any?(GAMES, term) }
      both = exam_words.empty? && game_words.empty?
      found = []
      found.concat(exams_for(rest, named: exam_words.any?)) if (exam_words.any? || both) && @exams.any?
      found.concat(games_for(rest, named: game_words.any?)) if (game_words.any? || both) && @games.any?
      found.first(LIMIT)
    end

    private

    def terms_of(query)
      Text.query_terms(query).reject { |term| Text::STOPWORDS.include?(term) || FILLERS.include?(term) || term.match?(/\A\p{L}\z/) }.map { |term| Text.fold(term) }
    end

    # +named+: the question says «prova» or «esame».
    def exams_for(terms, named:)
      return [ Place.new(kind: :exams) ] if terms.empty?

      groups = @exams.groups
      if named
        of = groups.select { |group| subject?(group.subject_view, terms) }
        return of.flat_map { |group| [ Place.new(kind: :subject_exams, subject: group.subject_view), *group.entries.map { |entry| exam(group, entry) } ] } if of.any?
      end
      groups.flat_map { |group| group.entries.filter_map { |entry| exam(group, entry) if title?(entry.revision.facts["title_it"], group.subject_view, terms, named) } }
    end

    def games_for(terms, named:)
      return [ Place.new(kind: :games) ] if terms.empty?

      @games.entries.select { |game| (named && subject?(game.subject_view, terms)) || title?(game.title_it, game.subject_view, terms, named) }
            .map { |game| Place.new(kind: :game, subject: game.subject_view, key: game.key, title: game.title_it) }
    end

    def exam(group, entry) = Place.new(kind: :exam, subject: group.subject_view, key: entry.key, title: entry.revision.facts["title_it"])

    def subject?(subject_view, terms) = terms.all? { |term| any?(subject_words(subject_view), term) }

    # Every word is in the title or names the subject, and one at least is the title's own: a subject's name alone, or a number alone, is no question about a paper.
    def title?(title, subject_view, terms, named)
      subject = subject_words(subject_view)
      words = Text.tokens(Text.fold(title)) - subject
      own = terms.select { |term| any?(words, term) }
      return false unless own.any? { |term| named || term.match?(/\p{L}/) }

      (terms - own).all? { |term| any?(subject, term) }
    end

    # The words of its name in every language of the interface: he may read «History» and write «storia».
    def subject_words(subject_view)
      subject = subject_view.subject
      (@subject_words ||= {})[subject.key] ||= begin
        names = I18n.available_locales.map { |locale| I18n.with_locale(locale) { subject.name_it } }
        Text.content_terms(names.flat_map { |name| Text.tokens(Text.fold(name)) }) - FILLERS.to_a
      end
    end

    def any?(words, term) = words.any? { |word| same?(word, term) }

    # The word itself, a word of the same stem, the start of one still being typed; with typos, one within the distance the index allows.
    def same?(word, term)
      return true if word == term || (term == @last && term.length >= 4 && word.start_with?(term))
      return false if word.length < 4 || term.length < 4
      return true if Text.stems(word).intersect?(Text.stems(term))

      @typos && Text.distance(word, term, Text.tolerance(term)) <= Text.tolerance(term)
    end
  end
end
