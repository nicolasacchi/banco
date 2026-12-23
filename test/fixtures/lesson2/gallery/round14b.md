---
# Round 14b (D-419), invented content: a bar_model whose parts carry a colour role writes each value on its own fill, in the role's `on_mark` colour
# (4.5:1 in the cream, light and dark themes). test/system/round14b_system_test.rb draws it in Chrome at 390 and 1280 px.
schema: banco.lesson/2
key: ripasso.business.gallery-round14b
kind: ripasso
subject: business
title_it: "Galleria della quattordicesima tornata"
goals_it:
  - "**Leggere** i numeri scritti dentro le parti colorate di una barra"
skills: [business.demo-invoice]
refs:
  - {source: prima-2025-26, line: 148, fragment: "la fattura di vendita", role: taught_in}
scope: studied
minutes: 10
calculator: false
why_it: "Una galleria serve a guardare le figure. Il contenuto è inventato."
---

## Il prezzo di listino in parti {idea icon=coins id=parti}

Dal listino togli lo sconto e resta l'imponibile; sull'imponibile calcoli l'IVA.

::: diagram bar_model
alt_it: "Una barra divisa in quattro parti: lo sconto di trenta, l'imponibile di cinquanta, l'IVA di dieci e una parte nascosta. Insieme fanno cento."
view: parts
bars:
  - label_it: 'Il listino'
    parts:
      - {value: '30', label_it: 'sconto', role: discount}
      - {value: '50', label_it: 'imponibile', role: base}
      - {value: '10', label_it: 'IVA', role: tax}
      - {value: '10', label_it: 'resto', hidden: true}
total: {value: '100', label_it: 'il listino'}
:::

Ogni numero sta sul colore della sua parte.
