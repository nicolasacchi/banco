module Teacher
  # The teacher's words for what the software says in English (the reasons of the
  # approval gates, the decision refusals). Known sentences are turned into Italian;
  # an unknown one is shown as it is, so nothing is hidden by a missing rule.
  module Wording
    RULES = [
      [ /\Athe graph revision (\d+) of this test is not approved\z/, ->(_names, *) { "Prima approva il grafo su cui poggia questo test." } ],
      [ /\Aa reason is required\z/, ->(_names, *) { "Scrivi il motivo." } ],
      [ /\Athe answer was already decided as (\w+)\z/, ->(_names, verdict) { "Questa risposta era già decisa: #{I18n.t("teacher.grading.outcome.#{verdict}", locale: :it, default: verdict)}. La tua scelta di adesso non è stata registrata: la pagina era vecchia." } ],
      [ /\Aa comment is required\z/, ->(_names, *) { "Scrivi il commento." } ],
      [ /\Athe reply is empty\z/, ->(_names, *) { "Scrivi la risposta." } ],
      [ /\Athe reply is longer than (\d+) characters\z/, ->(_names, n) { "La risposta è troppo lunga: al massimo #{n} caratteri." } ],
      [ /\Athe comment is closed: reopen it first\z/, ->(_names, *) { "Il commento è chiuso: riaprilo prima di rispondere." } ],
      [ /\Athe comment was withdrawn by the student\z/, ->(_names, *) { "Lo studente ha ritirato il commento: non c'è niente da fare." } ],
      [ /\Athe comment is already (\w+)\z/, ->(_names, *) { "Il commento è già stato letto, ha una risposta o è chiuso." } ],
      [ /\Athe comment is not closed\z/, ->(_names, *) { "Il commento non è chiuso." } ],
      [ /\Aenabled is true or false\z/, ->(_names, *) { "Scegli se accendere o spegnere il formulario." } ],
      [ /\Athe entry test of (\w+) has no formula sheet\z/, ->(_names, *) { "Questo test non ha un formulario da accendere." } ],
      [ /\Athe test pins no item\z/, ->(_names, *) { "Il test non contiene nessun item." } ],
      [ /\Athe test was not played to the end as the preview student, and not confirmed as seen in full\z/, ->(_names, *) { "Gioca il test fino in fondo con «Prova come S», oppure apri «Tutte le domande» e conferma di averle viste." } ],
      [ /\Avalidation has not passed\z/, ->(_names, *) { "Il controllo meccanico non è passato." } ],
      [ /\Ano expert review on this revision\z/, ->(_names, *) { "Manca la revisione dell'esperto." } ],
      [ /\Ano blind solve on this revision\z/, ->(_names, *) { "Manca la prova alla cieca." } ],
      [ /\Ano independent expert review on this revision/, ->(_names, *) { "La revisione dell'esperto non è indipendente: è dello stesso modello di chi ha scritto la domanda." } ],
      [ /\Ano independent blind solve on this revision/, ->(_names, *) { "La prova alla cieca non è indipendente: è dello stesso modello di chi ha scritto la domanda." } ],
      [ /\A(\d+) blocker or major finding\(s\) without the teacher's disposition\z/, ->(_names, n) { "#{n} rilievi gravi senza una tua decisione." } ],
      [ /\A(\d+) finding\(s\) the teacher asked to fix: a new revision is needed\z/, ->(_names, n) { "Hai chiesto una correzione (#{n}): serve una revisione nuova." } ],
      [ /\Athe teacher sent this revision back: a new revision is needed\z/, ->(_names, *) { "Hai rimandato questa revisione: serve una revisione nuova." } ],
      [ /\Aitem revision (\d+) was not opened in the preview\z/, ->(names, id) { "Apri la schermata dell'abilità dell'item #{label(id.to_i, names)}." } ],
      [ /\Aitem revision (\d+) does not exist\z/, ->(names, id) { "L'item #{label(id.to_i, names)} non esiste." } ],
      [ /\Athe topic (\S+) is not in the latest course map of (\w+) with the same skills\z/, ->(_names, *) { "L'argomento non è più nella mappa del corso con le stesse abilità: serve una versione nuova dell'agente." } ],
      [ /\Athe pinned lesson revision (\d+) is not the newest revision of its lesson \((\d+)\)\z/, ->(_names, *) { "La lezione fissata non è l'ultima versione: serve un argomento nuovo." } ],
      [ /\Aitem revision (\d+) is no longer the newest passed revision of its item: (\d+) replaced it\z/, ->(names, id, _newer) { "L'item #{label(id.to_i, names)} ha una versione più nuova: serve un argomento nuovo." } ],
      [ /\Athe lesson revision has no review by an independent session\z/, ->(_names, *) { "La lezione non ha ancora la revisione di un altro agente." } ],
      [ /\Athe lesson revision has no render without errors yet: the render check has not run\z/, ->(_names, *) { "Il controllo grafico della lezione non è ancora stato fatto." } ],
      [ /\Athe lesson revision has no render without errors: the render check could not run, it runs again\z/, ->(_names, *) { "Il controllo grafico non è riuscito: riprova tra poco." } ],
      [ /\Athe lesson revision has no render without errors: the render check found (\d+) error\(s\) \(.*\)\z/, ->(_names, n) { "Il controllo grafico ha trovato #{n == '1' ? '1 errore' : "#{n} errori"}: serve una versione nuova della lezione." } ],
      [ /\Athe page (\S+) \(revision (\d+)\) has not passed validation in Chrome\z/, ->(_names, key, _id) { "La pagina interattiva #{key} non ha ancora passato il controllo: serve una versione nuova." } ],
      [ /\Athe page (\S+) \(revision (\d+)\) has no review by an independent session\z/, ->(_names, key, _id) { "La pagina interattiva #{key} non è stata ancora riletta da un altro agente." } ],
      [ /\Athe page (\S+) \(revision (\d+)\) has (\d+) blocker finding\(s\) in its latest review\z/, ->(_names, key, _id, n) { "La revisione della pagina interattiva #{key} ha #{n == '1' ? '1 rilievo bloccante' : "#{n} rilievi bloccanti"}: serve una versione nuova." } ],
      [ /\Athe teacher did not confirm having tried the page (\S+) \(revision (\d+)\)\z/, ->(_names, key, _id) { "Prova la pagina interattiva #{key} e spunta la casella." } ],
      [ /\Athe teacher sent the lesson revision back\z/, ->(_names, *) { "Hai rimandato questa lezione: serve una versione nuova." } ],
      [ /\Athe topic review page of revision (\d+) was not opened\z/, ->(_names, *) { "Apri la pagina dell'argomento e leggila." } ],
      [ /\Athe teacher did not confirm reading the lesson and the sample instances\z/, ->(_names, *) { "Conferma di aver letto la lezione e le istanze campione." } ],
      [ /\Aa reason is required to approve despite the blocker or major findings of the lesson review\z/, ->(_names, *) { "La revisione della lezione ha rilievi gravi: scrivi perché approvi lo stesso." } ],
      [ /\Atopic revision (\d+) is not the latest of (\S+): approve the latest\z/, ->(_names, *) { "Questa non è l'ultima versione dell'argomento: approva l'ultima." } ],
      [ /\Aexam revision (\d+) is not the latest of (\S+): approve the latest\z/, ->(_names, *) { "Questa non è l'ultima revisione della prova: approva l'ultima." } ],
      [ /\Athe exam revision has no review by an independent session\z/, ->(_names, *) { "La prova non ha ancora la revisione di un altro agente." } ],
      [ /\Athe review of the exam revision has a blocker\z/, ->(_names, *) { "La revisione ha trovato un errore bloccante: serve una revisione nuova della prova." } ],
      [ /\Athe page of exam revision (\d+) was not opened\z/, ->(_names, *) { "Apri la pagina della prova e leggila." } ],
      [ /\Athe teacher did not confirm reading the paper and its solutions\z/, ->(_names, *) { "Conferma di aver letto il foglio e le soluzioni." } ],
      [ /\Aa reason is required to approve despite the major findings of the review\z/, ->(_names, *) { "La revisione ha rilievi gravi: scrivi perché approvi lo stesso." } ],
      [ /\Athe course map was not validated against the approved graph of (\w+)\z/, ->(_names, *) { "La mappa del corso non poggia sul grafo approvato." } ],
      [ /\Ano topic of the course map is approved\z/, ->(_names, *) { "Nessun argomento della mappa è approvato." } ],
      [ /\Athe course is already open with this map\z/, ->(_names, *) { "Il corso è già aperto con questa mappa." } ],
      [ /\Athe course of (\w+) is not open\z/, ->(_names, *) { "Il corso non è aperto." } ],
      [ /\Athere is no course map for (\w+)\z/, ->(_names, *) { "Non c'è ancora una mappa del corso." } ],
      [ /\Aopen is 1 or 0\z/, ->(_names, *) { "Scegli se aprire o chiudere il corso." } ],
      [ /\Asubject is a subject key, or an empty string to clear the recommendation\z/, ->(_names, *) { "Scegli una materia, oppure togli il consiglio." } ],
      [ /\Ano subject is recommended now\z/, ->(_names, *) { "Non c'è nessun consiglio da togliere." } ],
      [ /\A(\w+) is already the recommended subject\z/, ->(_names, *) { "Questa materia è già quella consigliata." } ],
      [ /\Athe course of (\w+) is not open to the student\z/, ->(_names, *) { "Il corso di questa materia non è ancora aperto allo studente." } ],
      [ /\Aa correction is required\z/, ->(_names, *) { "Scrivi la correzione." } ],
      [ /\Athe correction is at most (\d+) characters\z/, ->(_names, n) { "La correzione è troppo lunga: al massimo #{n} caratteri." } ],
      [ /\Awriting submission (\d+) is not a student's text: the preview's texts are not corrected\z/, ->(_names, *) { "Questo è un testo della prova come studente: non si corregge." } ]
    ].freeze

    module_function

    # reasons: English strings of a gate or a refusal. names: {revision id => item key}.
    def italian(reason, names = {})
      text = reason.to_s
      if (m = text.match(/\Aitem revision (\d+) is not approvable: (.*)\z/m))
        inner = m[2].split("; ").map { |r| italian(r, names) }.join(" ")
        return "#{label(m[1].to_i, names)}: #{inner}"
      end
      RULES.each do |pattern, make|
        m = text.match(pattern) or next
        return make.call(names, *m.captures)
      end
      text
    end

    def label(id, names) = names[id] || "revisione #{id}"
  end
end
