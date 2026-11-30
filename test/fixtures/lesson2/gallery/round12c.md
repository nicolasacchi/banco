---
# Round 12c (D-415), invented content: a card of one sentence and one `schema table` draws the sentence first (the picture-first rule is for pictures),
# a card of one sentence and a real picture still draws the picture first, and a legal `source` whose marked spans are longer than a line wraps them
# inside the card at 390 px. test/system/round12c_system_test.rb draws it in Chrome.
schema: banco.lesson/2
key: ripasso.business.gallery-round12c
kind: ripasso
subject: business
title_it: "Galleria delle correzioni della dodicesima tornata"
goals_it:
  - "**Leggere** una tabella dopo la sua frase"
  - "**Trovare** le parole che contano in un articolo"
skills: [business.demo-invoice]
refs:
  - {source: prima-2025-26, line: 148, fragment: "la fattura di vendita", role: taught_in}
scope: studied
minutes: 10
calculator: false
why_it: "Una galleria serve a guardare le figure. Il contenuto è inventato."
---

## Prima la frase, poi la tabella {idea icon=layout-grid id=tabella}

Ogni misura ha la sua formula: leggi la tabella riga per riga.

::: schema table
alt_it: "Tabella con tre misure di una figura e la formula di ciascuna: l'area della corona, l'area del semicerchio, il perimetro del semicerchio."
header: ["Misura", "Formula"]
rows:
  - ['Area della corona circolare', '$\pi (R^2 - r^2)$']
  - ['Area del semicerchio', '$\pi r^2 : 2$']
  - ['Perimetro del semicerchio', '$\pi r + 2r$']
:::

## Prima la figura, poi la frase {idea icon=layout-grid id=figura}

::: diagram bar_model
alt_it: "Una barra di 7 parti uguali: le prime 3 sono la prima parte, le altre 4 la seconda. Insieme fanno 7."
view: parts
bars:
  - label_it: 'Le parti'
    parts:
      - {value: '3', label_it: 'prima'}
      - {value: '4', label_it: 'seconda'}
total: {value: '7', label_it: 'in tutto'}
:::

Le due parti insieme fanno sette.

## Le parole lunghe della legge {idea icon=landmark id=legge}

::: source
kind: legal
title_it: "Codice di prova, art. 2"
ref: codice-di-prova
parts:
  - text_it: "Il compratore che non ritira la merce entro cinque giorni dalla consegna risponde dei danni che il venditore subisce per la custodia della merce stessa."
    plain_it: "Se il compratore non ritira la merce, paga i danni."
    marks:
      - {text_it: "Il compratore che non ritira la merce entro cinque giorni dalla consegna", role: debtor}
      - {text_it: "risponde dei danni che il venditore subisce per la custodia della merce stessa", role: creditor}
:::
