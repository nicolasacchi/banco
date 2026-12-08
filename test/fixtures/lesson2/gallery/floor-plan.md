---
# Gallery of the `floor_plan` figure (D-420, round 14c), a bilingual english lesson with invented content: a flat with states that light a room and an object, three
# select checks (the room between two named rooms, an object by its picture, an object in a named room), a house of eight rooms on a 4 x 4 grid (its names become keys on
# a phone) and a classroom with plain blocks, two objects against opposite walls and a door to the outside. test/validation/floor_plan_gallery_test.rb draws it in
# Chrome at every viewport and test/system/floor_plan_figures_test.rb on the student's page at 390 px and on a desktop.
schema: banco.lesson/2
bilingual: true
key: ripasso.english.gallery-floor-plan
kind: ripasso
subject: english
title_en: "Rooms and furniture"
title_it: "Le stanze e i mobili"
goals_en:
  - "**Name** the rooms of a home and the things in them"
  - "**Say** where a room is"
goals_it:
  - "**Dare il nome** alle stanze di una casa e alle cose che ci sono"
  - "**Dire** dove sta una stanza"
skills: [english.gallery]
refs:
  - {source: gallery-2026, line: 1, fragment: "house", role: taught_in}
scope: studied
minutes: 20
calculator: false
why_en: "You talk about your home every day."
why_it: "Parli della tua casa ogni giorno."
teaches_en: [bathtub, refrigerator, wardrobe, bookcase, blackboard, entrance, laundry, hall, study, living]
---

## The rooms of a flat {idea short="The flat" short_it="La casa" it="Le stanze di una casa" icon=languages id=flat}

A flat has four rooms. Look at the plan.

::: it
Una casa ha quattro stanze. Guarda la pianta.
:::

::: diagram floor_plan
alt_en: "The plan of a flat with four rooms: the kitchen and the living room on the top, the bedroom and the bathroom below, with doors between them and one to the outside."
alt_it: "La pianta di un appartamento con quattro stanze: la cucina e il soggiorno sopra, la camera da letto e il bagno sotto, con le porte tra loro e una verso l'esterno."
caption_en: "The bed is in the bedroom."
caption_it: "Il letto è nella camera da letto."
cols: 3
rows: 2
rooms:
  - {id: kitchen, label_en: "kitchen", label_it: "cucina", x: 0, y: 0, w: 1, h: 1}
  - {id: living, label_en: "living room", label_it: "soggiorno", x: 1, y: 0, w: 2, h: 1}
  - {id: bedroom, label_en: "bedroom", label_it: "camera da letto", x: 0, y: 1, w: 2, h: 1}
  - {id: bathroom, label_en: "bathroom", label_it: "bagno", x: 2, y: 1, w: 1, h: 1}
doors:
  - {between: [kitchen, living]}
  - {between: [living, bedroom]}
  - {between: [living, outside], side: e}
  - {between: [living, bathroom]}
items:
  - {id: fridge, label_en: "fridge", label_it: "frigo", icon: refrigerator, in: kitchen, edge: n}
  - {id: sofa, label_en: "sofa", label_it: "divano", icon: sofa, in: living, cell: [1, 0]}
  - {id: tv, label_en: "TV", label_it: "televisore", icon: tv, in: living, cell: [2, 0]}
  - {id: bed, label_en: "bed", label_it: "letto", icon: bed, in: bedroom, cell: [0, 1]}
  - {id: lamp, label_en: "lamp", label_it: "lampada", icon: lamp, in: bedroom, cell: [1, 1], edge: e}
  - {id: bath, label_en: "bath", label_it: "vasca", icon: bath, in: bathroom}
states:
  - {op_en: "The whole flat", op_it: "Tutta la casa"}
  - {op_en: "The kitchen has a fridge", op_it: "La cucina ha un frigo", highlight: [kitchen, fridge]}
  - {op_en: "The bed is in the bedroom", op_it: "Il letto è nella camera da letto", highlight: [bed]}
:::

## Between two rooms {idea short="Between" short_it="Tra" it="Tra due stanze" icon=languages id=between}

Say where a room is: next to, opposite, between.

::: it
Di' dove sta una stanza: accanto, di fronte, tra.
:::

::: check select
prompt_en: "Click the room between the kitchen and the bathroom."
prompt_it: "Tocca la stanza tra la cucina e il bagno."
targets: rooms
pick: one
answer: [hall]
errors:
  - {answer: [study], message_en: "The study is next to the bathroom only.", message_it: "Lo studio è accanto al bagno e basta."}
explain_en: "The hall is between the kitchen and the bathroom."
explain_it: "L'ingresso è tra la cucina e il bagno."
diagram:
  type: floor_plan
  alt_en: "A plan with six rooms in two rows. Two rooms on the top row have their names, the others have none."
  alt_it: "Una pianta con sei stanze su due file. Due stanze della fila in alto hanno il nome, le altre no."
  cols: 4
  rows: 2
  rooms:
    - {id: kitchen, label_en: "kitchen", label_it: "cucina", x: 0, y: 0, w: 1, h: 1}
    - {id: hall, label_en: "hall", label_it: "ingresso", x: 1, y: 0, w: 1, h: 1}
    - {id: bathroom, label_en: "bathroom", label_it: "bagno", x: 2, y: 0, w: 1, h: 1}
    - {id: study, label_en: "study", label_it: "studio", x: 3, y: 0, w: 1, h: 1}
    - {id: living, label_en: "living room", label_it: "soggiorno", x: 0, y: 1, w: 2, h: 1}
    - {id: bedroom, label_en: "bedroom", label_it: "camera da letto", x: 2, y: 1, w: 2, h: 1}
  doors:
    - {between: [kitchen, hall]}
    - {between: [hall, bathroom]}
    - {between: [bathroom, study]}
    - {between: [hall, living]}
    - {between: [bathroom, bedroom]}
  given: [kitchen, bathroom]
:::

## What is it? {idea short="Objects" short_it="Oggetti" it="Che cos'è?" icon=languages id=objects}

Furniture has names. Look at the pictures.

::: it
I mobili hanno un nome. Guarda le immagini.
:::

::: check select
prompt_en: "Click the sofa."
prompt_it: "Tocca il divano."
targets: items
pick: one
answer: [sofa]
errors:
  - {answer: [armchair], message_en: "That is an armchair. A sofa is for two or three people.", message_it: "Quella è una poltrona. Un divano è per due o tre persone."}
explain_en: "The sofa is the big seat in the living room."
explain_it: "Il divano è la seduta grande nel soggiorno."
diagram:
  type: floor_plan
  alt_en: "A plan with two rooms and four pieces of furniture drawn as pictures, with no names."
  alt_it: "Una pianta con due stanze e quattro mobili disegnati come immagini, senza nomi."
  cols: 2
  rows: 1
  rooms:
    - {id: living, label_en: "living room", label_it: "soggiorno", x: 0, y: 0, w: 1, h: 1}
    - {id: bedroom, label_en: "bedroom", label_it: "camera da letto", x: 1, y: 0, w: 1, h: 1}
  doors:
    - {between: [living, bedroom]}
  items:
    - {id: sofa, label_en: "sofa", label_it: "divano", icon: sofa, in: living, edge: n}
    - {id: armchair, label_en: "armchair", label_it: "poltrona", icon: armchair, in: living, edge: s}
    - {id: tv, label_en: "TV", label_it: "televisore", icon: tv, in: bedroom, edge: n}
    - {id: bed, label_en: "bed", label_it: "letto", icon: bed, in: bedroom, edge: s}
:::

::: check select
prompt_en: "Click the lamp in the bedroom."
prompt_it: "Tocca la lampada nella camera da letto."
targets: items
pick: one
answer: [bedlamp]
errors:
  - {answer: [livinglamp], message_en: "That lamp is in the living room.", message_it: "Quella lampada è nel soggiorno."}
explain_en: "The lamp in the bedroom is next to the bed."
explain_it: "La lampada nella camera da letto è accanto al letto."
diagram:
  type: floor_plan
  alt_en: "A plan with a living room and a bedroom. Each room has two pieces of furniture, drawn as pictures. Only the bedroom has its name."
  alt_it: "Una pianta con un soggiorno e una camera da letto. Ogni stanza ha due mobili, disegnati come immagini. Solo la camera da letto ha il nome."
  cols: 2
  rows: 1
  rooms:
    - {id: living, label_en: "living room", label_it: "soggiorno", x: 0, y: 0, w: 1, h: 1}
    - {id: bedroom, label_en: "bedroom", label_it: "camera da letto", x: 1, y: 0, w: 1, h: 1}
  items:
    - {id: livinglamp, label_en: "lamp", label_it: "lampada", icon: lamp, in: living, edge: n}
    - {id: sofa, label_en: "sofa", label_it: "divano", icon: sofa, in: living, edge: s}
    - {id: bed, label_en: "bed", label_it: "letto", icon: bed, in: bedroom, edge: n}
    - {id: bedlamp, label_en: "lamp", label_it: "lampada", icon: lamp, in: bedroom, edge: s}
  given: [bedroom]
:::

## A big house {idea short="A house" short_it="Una casa" it="Una casa grande" icon=languages id=house}

A big house has many rooms. The master bedroom is next to the bathroom.

::: it
Una casa grande ha molte stanze. La camera matrimoniale è accanto al bagno.
:::

::: diagram floor_plan
alt_en: "The plan of a big house on a grid of four by four cells with eight rooms, the doors between them and one to the outside, and five things inside."
alt_it: "La pianta di una casa grande su una griglia di quattro per quattro celle con otto stanze, le porte tra loro e una verso l'esterno, e cinque cose dentro."
cols: 4
rows: 4
rooms:
  - {id: hall, label_en: "entrance hall", label_it: "ingresso", x: 0, y: 0, w: 1, h: 2}
  - {id: kitchen, label_en: "kitchen", label_it: "cucina", x: 1, y: 0, w: 2, h: 1}
  - {id: dining, label_en: "dining room", label_it: "sala da pranzo", x: 1, y: 1, w: 2, h: 1}
  - {id: study, label_en: "study", label_it: "studio", x: 3, y: 0, w: 1, h: 2}
  - {id: living, label_en: "living room", label_it: "soggiorno", x: 0, y: 2, w: 2, h: 2}
  - {id: bathroom, label_en: "bathroom", label_it: "bagno", x: 2, y: 2, w: 1, h: 1}
  - {id: bedroom, label_en: "master bedroom", label_it: "camera matrimoniale", x: 3, y: 2, w: 1, h: 2, role: muted}
  - {id: laundry, label_en: "laundry room", label_it: "lavanderia", x: 2, y: 3, w: 1, h: 1}
doors:
  - {between: [hall, outside], side: w}
  - {between: [hall, kitchen]}
  - {between: [kitchen, dining]}
  - {between: [dining, living]}
  - {between: [study, dining]}
  - {between: [bathroom, living]}
  - {between: [bedroom, bathroom]}
  - {between: [laundry, bathroom]}
items:
  - {id: fridge, label_en: "refrigerator", label_it: "frigorifero", icon: refrigerator, in: kitchen, cell: [1, 0]}
  - {id: table, label_en: "table", label_it: "tavolo", in: dining, cell: [2, 1]}
  - {id: sofa, label_en: "sofa", label_it: "divano", icon: sofa, in: living, cell: [0, 3]}
  - {id: washer, label_en: "washing machine", label_it: "lavatrice", icon: washing-machine, in: laundry}
  - {id: bed, label_en: "double bed", label_it: "letto matrimoniale", icon: bed, in: bedroom, cell: [3, 3]}
states:
  - {op_en: "Eight rooms", op_it: "Otto stanze"}
  - {op_en: "The master bedroom and the bathroom", op_it: "La camera matrimoniale e il bagno", highlight: [bedroom, bathroom]}
:::

## A classroom {idea short="Classroom" short_it="Aula" it="Un'aula" icon=languages id=classroom}

The board is on the wall. The desk is under the board.

::: it
La lavagna è sul muro. La cattedra è sotto la lavagna.
:::

::: diagram floor_plan
alt_en: "A classroom seen from above with a board and a desk on the left, a bookcase and a window at the top right, a chair, a door to the corridor and a door to the outside."
alt_it: "Un'aula vista dall'alto con una lavagna e una cattedra a sinistra, una libreria e una finestra in alto a destra, una sedia, una porta verso il corridoio e una verso l'esterno."
cols: 2
rows: 2
rooms:
  - {id: class, label_en: "classroom", label_it: "aula", x: 0, y: 0, w: 2, h: 2}
doors:
  - {between: [class, outside], side: s, at: 0}
  - {between: [class, outside], side: w, at: 1}
items:
  - {id: board, label_en: "board", label_it: "lavagna", in: class, cell: [0, 0], edge: n}
  - {id: desk, label_en: "desk", label_it: "cattedra", in: class, cell: [0, 0], edge: s}
  - {id: shelf, label_en: "bookcase", label_it: "libreria", icon: library, in: class, cell: [1, 0], edge: w}
  - {id: window, label_en: "window", label_it: "finestra", icon: blinds, in: class, cell: [1, 0], edge: e}
  - {id: chair, label_en: "chair", label_it: "sedia", icon: armchair, in: class, cell: [0, 1]}
highlight: [desk]
:::
