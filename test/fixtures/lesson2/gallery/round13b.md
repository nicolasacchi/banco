---
# Round 13b (D-417), invented content: a ring of stages whose words are wider than the text area of the node. «Disinvestimento:» in the hero (the cover of lessons 975 and
# 616, 146 px wide where the area was 142) and «Immobilizzazioni:» in a card (wider than the box could show). The render check finds nothing at any viewport: the boxes hold their
# longest word. test/validation/round13b_test.rb draws it in Chrome.
schema: banco.lesson/2
key: ripasso.business.gallery-round13b
kind: ripasso
subject: business
title_it: "Galleria della tredicesima tornata"
goals_it:
  - "**Leggere** un giro di fasi con parole lunghe"
skills: [business.demo-invoice]
refs:
  - {source: prima-2025-26, line: 148, fragment: "la fattura di vendita", role: taught_in}
scope: studied
minutes: 10
calculator: false
why_it: "Una galleria serve a guardare le figure. Il contenuto è inventato."
hero:
  type: chain
  alt_it: "Il giro del denaro di un'impresa di giardinaggio. Il denaro serve ad avere un bene: investimento. Il bene viene venduto e torna denaro: disinvestimento. Poi si può investire di nuovo."
  caption_it: "Investimento e disinvestimento: due strade opposte."
  layout: ring
  nodes:
    - {id: den, kind: stage, text_it: "Denaro"}
    - {id: inv, kind: stage, text_it: "Investimento: il bene"}
    - {id: dis, kind: stage, text_it: "Disinvestimento: la vendita"}
  links:
    - {from: den, to: inv, word: "poi"}
    - {from: inv, to: dis, word: "poi"}
    - {from: dis, to: den, word: "poi"}
---

## Un giro con parole lunghe {idea icon=refresh-cw id=giro}

::: diagram chain
alt_it: "Un anello di tre fasi con parole lunghe: l'impresa compra, poi immobilizza il capitale, poi disinveste e riceve il denaro."
layout: ring
nodes:
  - {id: a, kind: stage, text_it: "Disinvestimento"}
  - {id: b, kind: stage, text_it: "Immobilizzazioni: il bene"}
  - {id: c, kind: stage, text_it: "Capitalizzazione: l'acquisto"}
links:
  - {from: a, to: b}
  - {from: b, to: c}
  - {from: c, to: a}
:::
