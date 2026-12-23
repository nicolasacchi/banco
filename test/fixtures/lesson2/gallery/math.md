---
# Gallery of the family `math` (D-414, round 12b): `geometry` (family math) and the `function` element of `cartesian`, a lesson/2 file with invented content.
# Drawn in CI with Chrome at 320, 390, 768 and 1280 px (text size 18, 20, 26 px) with no finding at all (V6), and shown to the lead for the look gate:
#   `geometry`: Pitagora by equivalence, two states of one figure (1), a sector with its arc (2), parallel lines cut by a transversal with the angles and the
#     parallel mark (3), a right isosceles triangle with equal sides and equal angles (4), the height of an obtuse triangle (5), a circle with a chord and
#     radii (6), Talete's parallel cut with a state that lights a piece (7).
#   `cartesian` with `functions`: a parabola with its zeros and vertex (8), a line and a parabola with a state that moves the parabola (9).
# test/validation/math_gallery_test.rb renders it with Chrome at the viewports of lesson2.render and keeps no finding; test/system/geometry_figures_test.rb
# draws every card on the student's page at 390 px.
schema: banco.lesson/2
key: ripasso.math.gallery-geometry
kind: ripasso
subject: math
title_it: "Galleria della geometria e delle funzioni"
goals_it:
  - "**Vedere** le figure della geometria"
skills: [math.gallery-geometry]
refs:
  - {source: gallery-2026, line: 1, fragment: "geometria", role: taught_in}
scope: studied
minutes: 20
calculator: false
why_it: "Mostra le figure della geometria e le funzioni, una dopo l'altra. Il contenuto è inventato."
---

# La geometria piana

## Pitagora, per equivalenza {idea icon=triangle id=pitagora}

Due quadrati uguali, di lato $a + b$. Dentro ci sono sempre gli stessi quattro triangoli. Premi **Passo avanti**.

::: diagram geometry
alt_it: "Due disegni dello stesso quadrato di lato 7. Nel primo ci sono quattro triangoli rettangoli e un quadrato inclinato sull'ipotenusa. Nel secondo gli stessi triangoli lasciano liberi due quadrati, uno su ogni cateto."
caption_it: "Il quadrato grande è sempre lo stesso: le parti che restano sono equivalenti."
points: [[P, 0, 0], [Q, 7, 0], [R, 7, 7], [S, 0, 7], [E, 3, 0], [F, 7, 3], [G, 4, 7], [H, 0, 4], [T, 4, 0], [U, 7, 4], [V, 4, 4]]
silent: [P, Q, R, S, E, F, G, H, T, U, V]
states:
  - op_it: "Quattro triangoli e il quadrato sull'ipotenusa"
    shapes:
      - {id: outer, polygon: PQRS}
      - {id: t1, polygon: PEH, fill: true, role: left}
      - {id: t2, polygon: QFE, fill: true, role: right}
      - {id: t3, polygon: RGF, fill: true, role: left}
      - {id: t4, polygon: SHG, fill: true, role: right}
      - {id: c, polygon: EFGH, fill: true, role: highlight, label_it: '$c^2$'}
    marks:
      - {side: PE, label_it: a}
      - {side: PH, label_it: b}
      - {side: EF, label_it: c}
      - {angle: HEF, right: true}
    highlight: [c]
  - op_it: "Gli stessi triangoli e i quadrati sui cateti"
    shapes:
      - {id: outer, polygon: PQRS}
      - {id: t1, polygon: TQU, fill: true, role: left}
      - {id: t2, polygon: TUV, fill: true, role: right}
      - {id: t3, polygon: HVG, fill: true, role: left}
      - {id: t4, polygon: HGS, fill: true, role: right}
      - {id: qb, polygon: PTVH, fill: true, role: unknown, label_it: '$b^2$'}
      - {id: qa, polygon: VURG, fill: true, role: known, label_it: '$a^2$'}
    marks:
      - {side: PT, label_it: b}
      - {side: TQ, label_it: a}
:::

## Il settore circolare e il suo arco {idea icon=pi id=settore}

Un settore è la parte di cerchio tra due raggi. Il suo arco è un pezzo della circonferenza.

::: diagram geometry
alt_it: "Un cerchio tratteggiato di centro O e raggio 6. Un settore di 60 gradi è colorato, con l'arco in evidenza. I due raggi sono OA e OB."
points: [[O, 0, 0]]
polar:
  - [A, O, 6, 0]
  - [B, O, 6, 60]
shapes:
  - {circle: O, through: A, dashed: true}
  - {sector: AB, centre: O, fill: true, role: highlight, label_it: S}
  - {arc: AB, centre: O, role: left, label_it: l}
marks:
  - {side: OA, label_it: 'r = 6'}
  - {side: OB, label_it: r}
  - {angle: AOB, label_it: '60°'}
:::

## Rette parallele e una trasversale {idea icon=ruler id=parallele}

Le due rette $r$ e $s$ sono parallele. La trasversale $t$ le taglia. Gli angoli $\alpha$ e $\beta$ sono uguali.

::: diagram geometry
alt_it: "Due rette parallele, r sopra e s sotto, tagliate da una trasversale t che le incontra in P e in Q. Gli angoli alfa e beta stanno dalla stessa parte e sono uguali."
points: [[A, 0, 4], [B, 8, 4], [C, 0, 0], [D, 8, 0], [P, 3, 4], [Q, 5, 0], [T, 2, 6], [U, 6, -2]]
silent: [A, B, C, D, T, U]
shapes:
  - {line: AB, label_it: r}
  - {line: CD, label_it: s}
  - {line: TU, label_it: t}
marks:
  - {parallel: [AB, CD]}
  - {angle: APT, label_it: 'α', arcs: 1}
  - {angle: CQP, label_it: 'β', arcs: 1}
:::

## Il triangolo rettangolo isoscele {idea icon=triangle id=isoscele}

Due lati hanno lo stesso segno: sono uguali. I due angoli con due archetti sono uguali.

::: diagram geometry
alt_it: "Un triangolo ABC con l'angolo retto in A. I due cateti AB e AC hanno un segno e misurano 4. Gli angoli in B e in C hanno due archetti: sono uguali."
points: [[A, 0, 0], [B, 4, 0], [C, 0, 4]]
shapes:
  - {polygon: ABC, fill: true, role: left, label_it: T}
marks:
  - {side: AB, ticks: 1, label_it: '4'}
  - {side: AC, ticks: 1, label_it: '4'}
  - {side: BC, label_it: '$4\sqrt{2}$'}
  - {angle: CAB, right: true}
  - {angle: ABC, arcs: 2}
  - {angle: BCA, arcs: 2}
:::

## L'altezza di un triangolo ottuso {idea icon=ruler id=altezza}

L'altezza cade fuori dal triangolo: si prolunga la base.

::: diagram geometry
alt_it: "Un triangolo ottuso ABC con la base AB di 6 centimetri. L'altezza CH è tratteggiata e cade fuori dal triangolo, sul prolungamento della base. In H c'è un angolo retto."
points: [[A, 0, 0], [B, 6, 0], [C, -2, 4], [H, -2, 0]]
shapes:
  - {polygon: ABC, fill: true, role: left}
  - {height: CH, base: AB, label_it: h}
marks:
  - {side: AB, label_it: 'b = 6 cm'}
:::

## La corda e i raggi {idea icon=pi id=corda}

Una corda unisce due punti della circonferenza. I raggi sono tutti uguali.

::: diagram geometry
alt_it: "Una circonferenza di centro O. Tre raggi OA, OB e OC hanno lo stesso segno. La corda AB unisce A e B. L'angolo al centro AOB è segnato con una lettera."
points: [[O, 0, 0], [A, 5, 0], [B, 3, 4], [C, -4, 3]]
shapes:
  - {circle: O, through: A}
  - {chord: AB, label_it: corda}
  - {segment: OA}
  - {segment: OB}
  - {segment: OC}
marks:
  - {side: OA, ticks: 1}
  - {side: OB, ticks: 1}
  - {side: OC, ticks: 1, label_it: r}
  - {angle: AOB, arcs: 1, label_it: 'φ'}
:::

## Talete: una parallela a un lato {idea icon=triangle id=talete}

La retta DE è parallela a BC. Divide i lati AB e AC in parti uguali. Premi **Passo avanti** per vedere il triangolo piccolo.

::: diagram geometry
alt_it: "Un triangolo ABC con l'angolo retto in A. Il segmento DE unisce i punti di mezzo dei lati AB e AC ed è parallelo a BC. I lati AD e DB sono uguali, AE ed EC sono uguali."
points: [[A, 0, 0], [B, 8, 0], [C, 0, 6], [D, 4, 0], [E, 0, 3]]
shapes:
  - {id: big, polygon: ABC, fill: true, role: left}
  - {id: small, polygon: ADE, fill: true, role: right}
marks:
  - {parallel: [DE, BC]}
  - {side: AD, ticks: 1, label_it: '4'}
  - {side: DB, ticks: 1, label_it: '4'}
  - {side: AE, ticks: 2, label_it: '3'}
  - {side: EC, ticks: 2, label_it: '3'}
  - {angle: EAD, right: true}
states:
  - {op_it: "Il triangolo e la parallela"}
  - {op_it: "Il triangolo piccolo ADE", highlight: [small]}
:::

# Le funzioni

## Una parabola con i suoi punti {idea icon=chart-line id=parabola}

La parabola $y = x^2 - 4x + 3$ taglia l'asse $x$ in 1 e in 3. Il vertice è in $(2, -1)$.

::: diagram cartesian
alt_it: "Piano cartesiano con la parabola y uguale x al quadrato meno 4x più 3. Passa per i punti 1 e 3 dell'asse x e ha il vertice, in basso, nel punto di coordinate 2 e meno 1."
x: ['-1', '6']
y: ['-2', '6']
grid: true
functions:
  - id: f
    eq: 'y = x^2 - 4x + 3'
    role: left
    label_it: '$y = x^2 - 4x + 3$'
    points:
      - {x: '1'}
      - {x: '3'}
      - {x: '2', label_it: V}
:::

## Una retta e una parabola {idea icon=chart-line id=retta-parabola}

La parabola sale di due: la retta resta dov'è. Premi **Passo avanti**.

::: diagram cartesian
alt_it: "Piano cartesiano con una retta che sale piano e una parabola. Nel secondo passo la parabola, tratteggiata prima, è salita di due e taglia la retta."
x: ['-1', '6']
y: ['-2', '8']
grid: true
functions:
  - {id: r, eq: 'y = 1/2x + 1', role: right, label_it: retta}
  - {id: f, eq: 'y = x^2 - 4x + 3', role: left, label_it: parabola}
states:
  - {op_it: "La retta e la parabola"}
  - op_it: "La parabola sale di due"
    functions:
      - {id: r, eq: 'y = 1/2x + 1', role: right, label_it: retta}
      - {id: f, eq: 'y = x^2 - 4x + 3', role: left, dashed: true}
      - {id: g, eq: 'y = x^2 - 4x + 5', role: unknown, label_it: nuova}
:::
