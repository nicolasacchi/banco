require "test_helper"

# D-418: the read-only scan over the approved course (`banco:lint:shuffled_positions`) gave 153 hits of E-POSITION-IN-SHUFFLED and a reviewer found only 4
# real ones. These cases are the triage turned into fixtures: the four real hits stay flagged, and one text of every false pattern passes, with the stem,
# the prompt and the list it was written beside.
class ShuffledPositionTriageTest < ActiveSupport::TestCase
  SP = Validation::ShuffledPosition

  def flagged?(text, kind:, shown: nil, options: [], sentences: false)
    !SP.find(text, kind: kind, sentences: sentences, shown: shown, options: options).nil?
  end

  # ---- the four real hits -------------------------------------------------------------------------------------------------------------------

  REAL = {
    "matching rows named by their ordinal (explain)" => [ "7 < 7 è falso, quindi la prima è falsa e la seconda vera. 7 >= 7 e 7 <> 8 sono veri. Not gira il vero di 7 = 7.", :matching, "x vale 7. Ogni condizione è vera o falsa?", [], false ],
    "matching rows, a step" => [ "Con And la prima è falsa, con Or la seconda è vera.", :matching, "x vale 7. Ogni condizione è vera o falsa?", [], false ],
    "matching rows, another step" => [ "La terza è vera; Not gira il vero della quarta in falso.", :matching, "x vale 7. Ogni condizione è vera o falsa?", [], false ],
    "an option sentence named by its place" => [ "La prima frase è breve, dice l'orario e lo ripete.", :choice, "Un annuncio in stazione deve essere facile da ascoltare. Quale frase è meglio per l'annuncio?",
                                                  [ "Il treno parte alle nove. Ripeto: alle nove.", "Il treno delle nove, che viene da Milano, parte tra poco dal binario due.", "Attenzione prego." ], true ]
  }.freeze

  REAL.each do |name, (text, kind, shown, options, sentences)|
    test "real: #{name}" do
      assert flagged?(text, kind: kind, shown: shown, options: options, sentences: sentences), text
    end
  end

  # ---- one text of every false pattern ------------------------------------------------------------------------------------------------------

  QUIET = {
    # the second member of a pair, a formula, a reaction, a count the text just named
    "pair: first and second reactant" => [ "Il primo reagente è un acido, il secondo è una base: il sale è cloruro di potassio.", :choice, "In $\\ce{HCl + KOH ->}$ che tipo di reazione è?", [ "Sintesi.", "Neutralizzazione." ] ],
    "pair: first number and second" => [ "Il primo numero è la latitudine: cerca la linea orizzontale. Il secondo è la longitudine.", :matching, "", [ "30° nord, 90° est" ] ],
    "pair: x and y of the two numbers" => [ "Guarda i segni dei due numeri: il primo è la $x$, il secondo è la $y$.", :matching, "", [ "$P(8; 0)$" ] ],
    "pair: first and second ratio" => [ "Il primo rapporto è quaderni : euro. Il secondo è euro : quaderni. Tieni lo stesso ordine.", :choice, "Due quaderni costano 3 euro.", [ "$2 : 3 = 8 : x$" ] ],
    "count: two sentences" => [ "Sono due frasi. La seconda è la conseguenza.", :choice, "", [ "That's why", "Because" ] ],
    "count: the two things" => [ "Se nessun fatto causa l'altro, chiediti: le due cose si oppongono, o la seconda è una cosa in più?", :matching, "", [ "Il pavimento era bagnato, ___ Teresa è scivolata." ], true ],
    # syllables
    "syllable: the accents family" => [ "La sillaba forte è già scritta. È l'ultima, la penultima o la terzultima? Poi guarda come finisce la parola.", :matching, "", [ "«re-loj»: la sílaba fuerte es «loj»" ], true ],
    "syllable: tilde" => [ "La tilde va sulla sillaba forte. Qui è l'ultima.", :choice, "", [ "a", "b" ] ],
    "syllable: counted by the stem" => [ "Conta dalla prima: e è la prima, ve la seconda, de la terza, rai la quarta.", :choice, "Dante scrive: «e vederai color che son contenti». Conta le sillabe dalla prima. Quale di queste sillabe è la quarta?", [ "rai", "ve" ] ],
    # a sentence of a text or a passage the prompt shows
    "passage: the last sentence of the stem" => [ "Guarda l'ultima frase: parla del presente o di dopo?", :choice, "La nonna preparava i biscotti. Il nipote contava le stazioni. Una settimana dopo non avrebbe più visto il treno.", [ "quello che vede la nonna", "i pensieri del nipote" ], true ],
    "passage: the first sentence of the stem, a quotation" => [ "Rileggi l'ultima frase: come si sente Lorenzo?", :choice, "«Lorenzo tornò nella sua vecchia scuola. Le aule erano vuote e silenziose. Lorenzo sentì un nodo alla gola.» Che cosa fa lo spazio?", [ "Fa da sfondo ai fatti, e basta.", "Fa sentire la tristezza di Lorenzo." ], true ],
    "says: the second sentence says" => [ "La seconda frase dice «must study or train until they are 18»: [[en:must]] è un obbligo.", :choice, "", [], true ],
    "says: the first sentence says, no quotation" => [ "La prima frase dice: la scuola è obbligatoria fino a 16 anni.", :choice, "", [ "a lungo lungo lungo lungo", "b lungo lungo lungo lungo" ], true ],
    "label: a listing of the sentences" => [ "Prima frase: un appuntamento, senza pronome. Seconda frase: Hugo non esce di casa.", :choice, "", [], true ],
    "figure: a pair of the figure" => [ "[[en:College]] sembra «collegio», ma vuol dire un'altra cosa. Guarda la prima coppia nella figura.", :choice, "Amy è americana. Dove studia?", [ "All'università.", "Alla scuola superiore." ] ],
    "owned: the last answer of a person of the dialogue" => [ "Alto e chiaro descrivono l'aspetto. Per il carattere leggi l'ultima risposta di Josh.", :choice, "Rileggi il dialogo. Com'è Sam di carattere?", [ "alto", "simpatico" ] ],
    "relative: the first line of an inbox" => [ "L'oggetto è la prima riga che chi riceve legge, nell'elenco dei messaggi, prima di aprire l'e-mail.", :matching, "", [ "Leggi qui", "Buongiorno" ] ],
    # a row of a table the stem prints (a choice has no rows)
    "table: the last row of the stem's journey" => [ "Nell'ultima riga il Senato ha approvato, ma ha cambiato l'articolo 4. Nella riga prima, la Camera.", :choice, "Ecco il viaggio di una legge. Che cosa succede adesso?", [ "Torna alla Camera, che vota un'altra volta" ] ],
    # content: a ranking, a name, a quoted statement
    "quote: a statement of the list" => [ "«L'Asia è il terzo continente per grandezza»: è falsa. L'Asia è il primo, il più grande.", :matching, "", [ "L'Asia è il terzo continente per grandezza." ], true ],
    "quote: the final" => [ "Vere: «Il Canada è il secondo…», «Una ragazza partita da Stoccolma…». False: «La capitale degli Stati Uniti…».", :matching, "", [], true ],
    "quote: a sentence of the answer" => [ "La frase giusta: «Hoy, en el cine, Marta y Sara se han sentado en la primera fila.»", :choice, "", [ "se ha sentado", "se han sentado" ] ],
    "quote: a clause of the stem's sentence" => [ "La principale è «Ugo ha preso l'ombrello»: è la quarta, ma non dipende da nessuna.", :matching, "«Anche se non pioveva ancora, siccome il cielo era nero, prima di uscire Ugo ha preso l'ombrello.»", [ "Ugo ha preso l'ombrello" ] ],
    "subject: a name, not a row" => [ "Castro è il secondo.", :choice, "Una ragazza messicana si chiama Laura Hernández Castro. Di chi è di solito il cognome Castro?", [ "del padre", "della madre" ] ],
    "subject: a place, not a row" => [ "Una terra conquistata fuori dall'Italia, che paga tributi a Roma, è una provincia. La Sicilia è la prima.", :choice, "Dopo il 241 a.C. la Sicilia paga tributi a Roma. Che cos'è?", [ "Una colonia romana", "Una provincia romana" ] ],
    "subject: an article of the Constitution" => [ "La Parte I va dall'articolo 13 al 54: il 54 è l'ultimo. Parla di un dovere dei cittadini.", :choice, "L'articolo 54 chiede ai cittadini di essere fedeli alla Repubblica.", [ "Nella Parte I", "Nella Parte II" ] ],
    # the ordinal is the stem's own, or the option's own text
    "stem: the stem says the same ordinal" => [ "Il successore si chiama califfo e il primo è Abu Bakr.", :choice, "Dopo la morte di Maometto, nel 632, chi è il primo califfo?", [ "Harun al-Rashid", "Abu Bakr" ] ],
    "stem: the prompt names the fourth row" => [ "Con l'elenco: Bassa, Media, Media, Alta, Alta. La quarta è Alta.", :choice, "Le ordini con l'elenco personalizzato. Dopo l'ordinamento, che priorità ha la quarta riga?", [ "Bassa", "Media", "Alta" ] ],
    "option: the options are called first and second" => [ "Anche la seconda è vera. Ma Calc si ferma alla prima vera.", :choice, "Prima condizione: maggiore di 5. Seconda condizione: maggiore di 50.", [ "La prima", "La seconda", "Tutte e due" ] ],
    "option: the options are crusades" => [ "La prima è del 1099, la quarta del 1204 e quella di Luigi IX del 1270.", :choice, "Quale crociata guida Riccardo Cuor di Leone?", [ "La prima crociata", "La quarta crociata", "La terza crociata" ] ],
    "option: the sector is the primary one" => [ "In quel ramo le attività sono in ordine: la prima è la più sviluppata.", :choice, "Quale settore è il più sviluppato?", [ "Il primario: pecore e legname", "Il secondario: le fabbriche" ] ],
    "option: the final is an option" => [ "Tra le tre redazioni, la Quarantana è l'ultima.", :choice, "Quale frase è vera?", [ "Tra le tre redazioni, la Quarantana è l'ultima.", "La storia si svolge tra il 1840 e il 1842." ], true ]
  }.freeze

  QUIET.each do |name, (text, kind, shown, options, sentences)|
    test "quiet: #{name}" do
      assert_not flagged?(text, kind: kind, shown: shown, options: options, sentences: sentences || false), text
    end
  end

  # ---- the precision stays: the same forms beside the list itself are still flagged -------------------------------------------------------------

  test "an ordinal with a row noun, or the bare ordinal as subject or answer, of a list with nothing else to name, is flagged" do
    [ [ "Guarda la seconda opzione.", :choice ], [ "La prima è sbagliata perché manca il verbo.", :choice ], [ "È l'ultima.", :choice ], [ "La risposta è la terza.", :matching ],
      [ "Nella seconda riga manca il verbo.", :matching ], [ "Tra le tre opzioni, la seconda è giusta.", :choice ], [ "Hai preso la prima opzione: rileggi.", :choice ] ].each do |text, kind|
      assert flagged?(text, kind: kind, shown: "Quale frase è giusta?", options: [ "Lei mangia la mela", "Lei mangiano la mela" ]), text
    end
  end

  test "a bare ordinal beside a quotation is the quoted thing's, not the list's; the answer form needs its verb to open the clause" do
    assert_not flagged?("«Il primo tempo è stato noioso, ma il secondo è stato emozionante.» Le due cose sono in contrasto.", kind: :matching)
    assert flagged?("Quindi è l'ultima.", kind: :choice)
    assert_not flagged?("Hugo è il primo.", kind: :choice)
  end

  test "a quotation and an echoed ordinal do not hide a row noun of the list outside them" do
    assert flagged?("Nel testo c'è «la prima frase», ma guarda la seconda opzione.", kind: :choice)
  end
end
