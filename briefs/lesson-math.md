---
name: lesson-math
version: 1
formats: banco.lesson/2
---

# Brief: lessons of matematica (`math`), an addendum to `lesson`

Read `banco brief show lesson` first: this addendum adds what is particular to the subject, and nothing here changes a number of that brief.
You write one topic of the course for the student, as there. Work only through `banco`, start with `banco status`, and never ask for a decision: the teacher approves
the topic in the browser, you stop at `awaiting_teacher`. The pieces named here are the ones a maths lesson draws with; a type that is not `available` is refused at submit
(`E-LESSON-BLOCK`). Never draw a figure by hand (an SVG, a picture, ASCII art): if no type below draws it, say it in words or with a `table`.

## Colour roles

Roles of the subject's palette (`config/banco/lesson_palette.yml`). The carrier says how a role is told apart without colour.

- `unknown` (incognita): glyph, shape box, question "Che cosa non so ancora?".
- `known` (numero): glyph, shape weight, question "Che cosa so già?".
- `left` (primo membro): position, shape square, question "Da che parte dell'uguale sta?".
- `right` (secondo membro): position, shape circle, question "Da che parte dell'uguale sta?".
- `coefficient` (coefficiente): icon, icon `x`, shape diamond, question "Per che cosa è moltiplicato?".

In a figure a role is a colour for a piece: the same piece keeps the same role in every state, and its name or its label says which piece it is, so the colour is never the only cue
(`highlight` is a tint, drawn with a thick outline besides). Two or three roles in a figure are enough.

## Step verbs

The `tag` of a step in a procedure, an example or a solution:

- `develop` (Sviluppa), icon `brackets`.
- `move` (Sposta), icon `arrow-left-right`.
- `add` (Somma), icon `sigma`.
- `subtract` (Sottrai), icon `minus`.
- `multiply` (Moltiplica), icon `multiply`.
- `divide` (Dividi), icon `divide`.
- `verify` (Verifica), icon `check-check`.
- `cancel` (Elimina), icon `eraser`.
- `substitute` (Sostituisci), icon `replace`.
- `simplify` (Semplifica), icon `minimize-2`.

## Icons

Only these names, besides the structural ones of the lesson brief, and only with a meaning (`E-LESSON-ICON`):

`scale`, `weight`, `brackets`, `arrow-left-right`, `sigma`, `divide`, `check-check`, `x`, `multiply`, `minus`, `equal`, `plus`, `replace`, `minimize-2`, `ruler`, `chart-line`, `square-function`, `superscript`, `variable`, `calculator`, `layout-grid`, `move-horizontal`, `infinity`, `triangle`, `percent`, `pi`.

## Types of this subject

| Piece | Kind | Status | For |
|---|---|---|---|
| `geometry` | diagram | available | plane geometry: polygons, circles, arcs and sectors, parallels, heights, angles, equal sides; a proof as steps |
| `cartesian` | diagram | available | lines, systems and, with `functions`, a parabola or a line as a curve between x bounds |
| `number_line` | diagram | available | signs, inequalities, intervals, jumps |
| `bar_model` | diagram | available | the parts of a whole, percentages |
| `balance` | diagram | available | the principles of equivalence (natural terms, a positive solution) |
| `equation_parts` | diagram | available | the anatomy of an equation |
| `area_model` | diagram | available | products, the box method |
| `table` | diagram (schema) | available | summaries, tables of values and of signs |

The fields of the first release (`balance`, `number_line`, `equation_parts`, `area_model`, `table`) are in `banco brief show lesson`; this brief says the rest and what to choose.

## What to choose

- A shape, an angle, a segment, a circle, a parallel: `geometry`. Not `cartesian` with four segments, not a `bar_model` of 360 degrees for a sector, not a hand-made figure.
- A line, a system, a parabola, the graph of a function on axes: `cartesian` (with `functions` for a curve). A point on a curve is written with its x only: its y is computed.
- Where a number sits, a jump, an interval, a sign: `number_line` (at most 30 steps; `labels: all` writes every number while the line has room, a 0 to 10 line at 390 px).
- A percentage, a part of a whole, a fraction of a quantity: `bar_model` (at most 4 bars of 8 parts; a `hidden` part is the blank).
- The principle of equivalence on natural numbers: `balance`; with negative terms never a balance, use the `example` steps.
- A proof or a method in steps: one figure with `states` (see «A proof as steps»), never a card of five figures.

## `geometry`

A figure is a list of **points**, **shapes** that name points and **marks** that name sides and angles. The coordinates are in a frame of your own; the figure scales itself to the
box (one scale for every state, so a figure never jumps between steps). Write it to scale: the figure cannot lie, and the checks refuse a drawing that says something false.

### Points

- `points: [[A, 0, 0], [B, 4, 0], [C, 0, 3]]`: a name and two coordinates. A name is a capital letter with an optional digit or one or two primes: `A`, `H`, `B2`, `A'`, `A''`. A coordinate is an integer, or exact text: `'2,5'` (decimal comma, never a dot), `'5/2'`. At most 24 points, two never in the same place.
- `polar: [[B, O, 6, 60]]`: the point `B` at distance 6 from `O`, at 60 degrees (counter clockwise from the right). For circles, sectors and regular polygons. `O` is named in `points` or before in `polar`.
- A point is drawn (a dot and its name) when a shape or a mark of the state names it. `silent: [P, Q]` keeps the dot and the name off: for the corners of a square you do not name, or the points of a step you do not show.

### Shapes

A shape is a mapping with one main key and, as it needs, `id`, `role`, `fill: true`, `dashed: true` and `label_it` (at most 6 words). At most 16 shapes.

| Main key | Draws | Also |
|---|---|---|
| `polygon: ABC` | a polygon, 3 to 8 vertices in order (`ABCD`); not flat, not crossing itself | `fill`, `label_it` goes inside it |
| `segment: AB` | a segment | `label_it` at its middle |
| `line: AB` | the line through A and B, a little longer than the segment | `label_it` at its end: `r`, `s`, `t` |
| `circle: O` | a circle with centre O | `through: A` or `radius: 5` (one of the two) |
| `arc: AB` | the shorter arc from A to B | `centre: O` (needed), `major: true` for the longer one; A and B at the same distance from O |
| `sector: AB` | the sector between the radii OA and OB and the shorter arc | `centre: O`, `major`, `fill` |
| `chord: AB` | a chord: A and B must be on a circle of the figure | |
| `height: CH` | the dashed height from C to its foot H, the right angle at H, the base prolonged to H when H is beyond it | `base: AB` (needed): H on the line AB, CH at a right angle to it |

`id: t1` names a shape so that a state can light it (`highlight`) and so that a moved piece slides from where it was.

### Marks

A mark names sides and angles of the shapes. At most 24 marks. A side or an angle that no shape draws is refused.

- `{side: AB, label_it: 'a = 3', ticks: 1}`: a label (a name, a length or both: `a`, `3 cm`, `a = 3`) and 1 to 3 ticks. Sides with the same `ticks` must be equal. No `ticks`: no claim.
- `{angle: ABC, label_it: 'α'}`: the angle at B (the vertex is the middle letter), an arc and a label. `arcs: 1..3` stands for equal angles: angles with the same `arcs` must be equal. `right: true` draws the right-angle square (the angle must measure 90 degrees) and takes no arcs.
- `{parallel: [AB, CD], arrows: 1}`: the small arrows of two parallel sides (they must be parallel and not on one line).

A side label sits beside the side, outside the polygon; an angle label inside the angle past its arc; the names of the points near their dots. They never overlap at 390 px: if a figure is too crowded for its labels, it is refused (`E-DIAGRAM-LAYOUT`): drop a label or a mark.

### States and the proof as steps

`states` (2 to 6) overlay the top level, shallowly: a key a state writes (`points`, `polar`, `silent`, `shapes`, `marks`, `highlight`) replaces the top-level one; `op_it` (at most 80 characters) is the sentence of the step. Three ways to a step:

1. **Light a piece**: shapes with an `id` at the top level, states that only say `highlight: [t1]` and an `op_it`.
2. **Show another arrangement**: each state lists its own `shapes` (and `marks`) over the same points, with the same `id` and the same `role` for the same piece, so the student sees the piece move.
3. **Move a point**: a state writes the `points` again with one changed (a vertex that slides).

One claim for each state; the last state is the conclusion the text then writes with a `math` block. A proof is the figure and its states, not five cards. Never draw in a state what a check on the same card asks (`W-CHECK-ANSWER-IN-DIAGRAM`).

### Example 1: Pitagora by equivalence

Two squares of side 7 hold the same four right triangles (legs 3 and 4). In the first the rest is the square on the hypotenuse, in the second the squares on the legs: so the three areas are equivalent.

```
::: diagram geometry
alt_it: "Due disegni dello stesso quadrato di lato 7. Nel primo ci sono quattro triangoli rettangoli e un quadrato inclinato sull'ipotenusa. Nel secondo gli stessi triangoli lasciano liberi due quadrati, uno su ogni cateto."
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
```

All the points are `silent`: the corners need no names, the marks name them. The text then says: the big square is the same, so $c^2 = a^2 + b^2$.

### Example 2: a sector and its arc

The sector of a circle of radius 6 between two radii that make 60 degrees. `polar` puts A and B on the circle exactly; the dashed circle is the whole; the arc is drawn again over the sector's edge in another role.

```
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
```

### Other figures in a line

- Parallels cut by a transversal: three `line`s, `{parallel: [AB, CD]}`, and the angles `{angle: APT, arcs: 1}` at the two crossing points (a point named in `points` on both lines).
- Similar triangles and Talete: two `polygon`s with the same roles, the sides with `ticks`, `{parallel: [DE, BC]}`; a state lights the small triangle. Name the second triangle `A'B'C'`.
- The height of an obtuse triangle: `{height: CH, base: AB}` with H outside AB.
- A circle with a chord: `circle` with `through`, `chord`, the radii as `segment`s with equal `ticks`.

Not for this type: solids, perspective, a construction with a compass, a figure that is only a sketch (draw to scale). A `select` check over a `geometry` figure is refused for now (no target set): ask with a `number`, a `choice` or a `normalized_text` check and let the figure show the case.

## `cartesian` with `functions`

A curve of degree 2 at most (a parabola, a line) between x bounds, drawn smooth and cut where it leaves the window. Written as `functions: [{id, eq, from?, to?, label_it?, role?, dashed?, points?}]`, at most 3 for each state; the ids are also not the ids of `lines`.

```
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
```

- `eq` is `y = x^2 - 4x + 3`, `y = -1/2x^2 + 3`, `y = 2x - 1` (the `y =` may be left out): exact coefficients (`1/2`, `1,5`), `x^2` or `x²`, nothing of degree 3, no brackets.
- `from` and `to` (default: the window) are exact numbers, `from` smaller than `to`; the curve is drawn between them.
- `points: [{x, label_it?, role?}]` (at most 4): the point on the curve at that x. **You write the x, never the y**: it is computed exactly, so a point cannot be off the curve; it must be inside the bounds and the window.
- Several states: write `functions` again in a state to move a curve (`y = x^2 - 4x + 5` is the same parabola two higher); `dashed: true` keeps the old one as a ghost.
- A parabola is a `function`, never the dots of a table of values joined by segments.

## Rules of the subject

- Every number a figure prints comes from the lesson's own text and is right: lengths, angles, coordinates. Never a measurement the figure does not have.
- A figure and its text agree: what the card says about the sides, the angles, the parallels is what the marks draw. The alt text says what the figure shows, not the answer of a check.
- Names: the points of a figure are capital letters in alphabetical order round the shape; a second figure of the same card (a similar triangle) uses the primes.
- A formula in a label is `$...$` and counts as one word (`$c^2$`, `$4\sqrt{2}$`); a length is `3 cm` or `3`, the unit in the text.
- A proof is stated before it is drawn, in one sentence, and concluded after the last state; never leave the student to guess what the colours stand for.

## Public repository

The code and these briefs are public. Lessons live in the database, but anything you write into a file or a report the repository can see is public. No name of the student or of the household, no school, no city, no exam-session details, no programme text beyond the fragments of your refs. Say "the student" and "the teacher".
