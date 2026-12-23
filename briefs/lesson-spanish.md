---
name: lesson-spanish
version: 7
formats: banco.lesson/2
---

# Brief: lessons of spagnolo (`spanish`), an addendum to `lesson`

Read `banco brief show lesson` first: this addendum adds what is particular to the subject, and nothing here changes a number of that brief.
You write one topic of the course for the student, as there. Work only through `banco`, start with `banco status`, and never ask for a decision: the teacher approves
the topic in the browser, you stop at `awaiting_teacher`. Skeleton of the contracts (W2-0): the rules below are the designer's; the track that builds the
pieces completes this brief when they become available, and a type that is not `available` is refused at submit (`E-LESSON-BLOCK`).

## Colour roles

Roles of the subject's palette (`config/banco/lesson_palette.yml`). The carrier says how a role is told apart without colour.

- `verb` (verbo): the same role as `italian.predicate`, same colour, icon and shape.
- `od` (complemento diretto): the same role as `italian.object`, same colour, icon and shape.
- `oi` (complemento indiretto): icon, icon `hand-helping`, shape circle, question "A chi?".
- `stem` (radice): position, shape square.
- `ending` (desinenza): position, shape ring.
- `stress` (sillaba forte): glyph.
- `trap` (trappola dell'italiano): icon, icon `languages`, shape diamond, question "Somiglia all'italiano ma è diverso?".

## Step verbs

The `tag` of a step in a procedure, an example or a solution:

- `stem` (Trova la radice), icon `scissors`.
- `person` (Guarda la persona), icon `users`.
- `change` (Cambia la vocale forte), icon `replace`.
- `ending` (Aggiungi la desinenza), icon `puzzle`.
- `listen` (Ascolta), icon `volume-2`.
- `thing` (Trova la cosa), icon `box`.
- `whom` (Trova a chi), icon `hand-helping`.
- `swap` (Le diventa se), icon `arrow-left-right`.
- `place` (Metti al posto giusto), icon `move-horizontal`.
- `accent` (Metti la tilde), icon `pen-line`.

## Icons

Only these names, besides the structural ones of the lesson brief, and only with a meaning (`E-LESSON-ICON`):

`scissors`, `users`, `replace`, `puzzle`, `volume-2`, `box`, `hand-helping`, `arrow-left-right`, `move-horizontal`, `pen-line`, `message-circle`, `book-a`, `footprints`, `flower`, `gift`, `zap`, `languages`, `bed`, `sofa`, `armchair`, `lamp`, `tv`, `refrigerator`, `bath`, `toilet`, `cooking-pot`, `blinds` (a window), `library` (a bookcase), `washing-machine` (the objects of a `floor_plan`).

## Types of this subject

| Piece | Kind | Status | Batch | Track |
|---|---|---|---|---|
| `sentence` | diagram | available | r1 | T1 |
| `mirror` | diagram | available | w2-1 | T3 |
| `word_parts` | diagram | available | w2-1 | T3 |
| `floor_plan` | diagram | available | w2-2 | T14 |
| `paradigm` | diagram | draft | w2-2 | T3 |
| `dialogue` | block | available | w2-1 | T3 |
| `tiles` | check | available | w2-1 | T1 |
| `listen` | check option | available | w2-1 | T2 |

Only `available` pieces can be used; `banco lesson submit --dry-run` says what is not. Until a piece lands, use the per-card fallback of the card plan.

## Rules of the subject

- **Bilingual lessons (D-402, `bilingual: true`, the way new lessons are written; read `banco brief show lesson`, «Bilingual lessons»):** the lesson is in Spanish,
  every text with its authored Italian translation (`_es` + `_it`, the `::: it` fence, `it=` in headings). The explanations, the goals, the prompts, the
  messages and the solutions are Spanish; the Italian is the translation, faithful and plain, not a gloss. Italian words inside Spanish text are `[[it:..]]`. A
  lesson that passed before is Italian prose with `_es` keys and `[[es:...]]` spans and is served as it was. One target language per figure.
- A target-language sentence has at most 12 words; vocabulary beyond the first 3000 words is glossed or listed in `teaches_es`. Use common given names in
  sentences (Lucía, Carlos, Marta, Pablo), never the student's or his household's. The tilde and the stress are computed by our engine, never typed by the agent
  (and the accent direction is never tested).
- **Round 6 limits and wording** (the whole list is in `banco brief show lesson`, «Limits and wording»): an exercise `final_es` is at most 120 characters; an item's `teaches_es` at most 40 words;
  every Spanish word inside an Italian text is quoted («es, son») or a span (`[[es:es]]`); never «X lleva Y» or «X takes Y» for «con X, usa Y»;
  a hint restates the rule and never counts or names the mistakes; the message after a wrong answer names the mistake, not the right word; an example step's `tag` prints a chip above a blank step, so it never gives the answer.
- **The persons rule, said this way every time:** «¿El sujeto es yo y otra persona? Es nosotros. ¿Es tú y otra persona, sin yo? Es vosotros. Yo solo y tú solo no cambian.»
- **Everyday words as keys (round 6).** When the keys are function words («in, on, at», «es, son, hay, está»), a hint or a message may still use them: it is refused only when the word is quoted or named as the answer, or stands next to the frame of the key. Write natural sentences.
- **Everyday words as keys (round 7).** The rule holds for any of the 200 most frequent words of the language (`must`, `need`, `hace`) and for a phrase of up to three such words (`have to`, `hay que`): «si hace falta» or «think about have to» is no leak of the key; «Write have to», the phrase in quotes or next to the frame still is.
- **Times.** A clock time such as 8:45 counts as one token in the 12-word cap.
- **Round 7 level.** A form of a word you teach (`teaches_*`, the glossary) is matched by its stem; an irregular form («slept», «ate», «fui») by its verb; the A2 school words (exam, piano, guitar) are known. A `word_parts` form `writ|ing` is read as «writing». The wrong side of a `mistake` is not read for the level. A quotation in «...» is not counted in the 12 words. A short text of shared words with the same Italian («La tilde», «presente») is no copy. A table cell may be `""`; a decode word may carry `parts_it` alone; `[[g:-ing form]]` and a glossary term with parentheses are allowed.
- **A colon before ¿ or ¡ ends a sentence** for the 12-word cap: «Pregunta: ¿Dónde está?» is two.
- Grammar terms are Spanish, with the Italian term in the glossary pair (`term_es: "verbo irregular"`, `term_it: "verbo irregolare"`).
- The forms of verbs come from `spanish/verbs`: irregular forms only from the table.
- Same meaning, same colour as in Italian: `verb` and `od` are the Italian predicate and object.
- Name the traps of Italian where they are (`trap`, the `mirror` notes): a false friend is said once, with its reason.
- Nothing depends on audio: "Ascolta" is optional and its text is always available.

## The words figures (`word_parts`, `mirror`, `dialogue`)

Available now. Our code computes what can be computed; you write the words and the Italian that explains them.

- **`word_parts`** (`view: decode` or `view: syllables`). A word is one key, `form_es`, `form_en`, `form_la` or `form_it`, in split notation: `|` between
  the pieces (`p[ue]d|o`: stem and ending, `[..]` the letters that change), `+` before a piece attached to the word (`dár+se+lo`). Take the marks out and you
  have the written word. At most 16 letters, 4 pieces, 8 syllables, 4 words in a figure; one language beside Italian in a figure.
  - **Spanish** (`form_es`): the syllables and the stressed one are computed; never write them (if you do, they must agree). A tilde that the stress rule does
    not need is refused, and so is a word with a pronoun attached that needs a tilde and has none (`dar+se+lo` is refused, `dár+se+lo` is drawn).
  - **English, Latin, Italian**: you write `syllables: 'hap-py'` and `stress: 1` (counting from 1); the joined syllables must be the word.
  - `decode`: `parts_it` (one short meaning for each piece, at most 6 words) and `meaning_it` (the whole word, at most 12 words). Only write an etymology a
    dictionary gives.
  - Arrows go from a word to the next one (`from`, `to`), with a short `label_it`. `states` change the words (an example's steps), never their number.
  - A select check can ask for `targets: pieces` or `targets: syllables`; the ids are `w1p2` (the second piece of the first word) and `w1s3` (its third syllable).
    The figure the student taps shows the pieces or the syllables alike, with no mark.
- **`mirror`**: the Italian over the other language, 1 to 3 rows, at most 12 words a side (`pieces_it`, and `pieces_es` or `pieces_en`). A piece `'Glie+lo'` is one
  **Different word order:** a pair whose linked pieces come in another order in the two sentences is what a mirror is for, write its links as they are (D-409). The narrow figure draws each sentence whole in its own order, the pieces numbered by their pair, so a text that says «arriba», «abajo» or «a la izquierda» is true at one width only: name the sentence («la frase italiana», «la frase española») instead.
  word written joined. Each link is `[it piece, other piece, same | meaning | shift | false_friend]`: `same` is the same word in both languages (drawn «uguale»), `meaning`
  is another word with the same meaning (es «tu» and it «tuo»: drawn «stesso significato»). A `shift`, a `false_friend` and every piece with no link needs a note
  (`note_it`, at most 12 words) that says why. Links that are all `same` need `same_ok: true`. A piece with no partner stays in its place in the sentence with an empty
  slot opposite; in a bilingual lesson the figure's words («same», «igual», «cambia») are drawn in the language of the lesson, their Italian in its panel. Select ids: `r1i2` (Italian) and `r1t3` (other language).
- **`dialogue`** (one per card): `speakers` (1 to 3 invented first names of at most 12 characters, `voice` 1 to 3), `lines` (2 to 12, each at most 12 words, in
  `text_en` or `text_es`, and `gloss_it` always: the student opens one gloss at a time). `transcript: hidden` only if the card works without it: a device with no
  accepted voice always shows the text. The lines count as words open by default (`E-LESSON-APPARATUS-WORDS`).

## The floor plan (`floor_plan`)

Available now. For the rooms of a home, its furniture and the words of place: *al lado de, enfrente de, entre, a la izquierda de, delante de*. The grid is at most 4 x 4 cells; a room is a
rectangle of whole cells (`x`, `y`, `w`, `h`); a door is a gap in the wall two rooms share (`between: [cocina, salon]`) or in an outside wall (`between: [cocina, outside]` with the room's
`side`); an object stands in a room (`in`), at a `cell` and against a wall of it (`edge`). The labels are the words of the lesson: in a bilingual lesson each is a pair, `label_es` and then
`label_it`. An `icon` is one of the list above; an object with none is drawn as a plain block. A name that is too long for its place becomes a key and the names are listed under the plan.

```
::: diagram floor_plan
alt_es: "Un plano de dos habitaciones, la cocina con una nevera a la izquierda y el salón con un sofá a la derecha, con una puerta entre ellas."
alt_it: "La pianta di due stanze, a sinistra la cucina con un frigo e a destra il salotto con un divano, con una porta in mezzo."
cols: 2
rows: 1
rooms:
  - {id: cocina, label_es: "la cocina", label_it: "la cucina", x: 0, y: 0, w: 1, h: 1}
  - {id: salon, label_es: "el salón", label_it: "il salotto", x: 1, y: 0, w: 1, h: 1}
doors:
  - {between: [cocina, salon]}
items:
  - {id: nevera, label_es: "la nevera", label_it: "il frigo", icon: refrigerator, in: cocina}
  - {id: sofa, label_es: "el sofá", label_it: "il divano", icon: sofa, in: salon}
states:
  - {op_es: "Dos habitaciones", op_it: "Due stanze"}
  - {op_es: "La nevera está en la cocina", op_it: "Il frigo è in cucina", highlight: [nevera]}
:::
```

- **States** light a room or an object (`highlight: [nevera]`): a thick outline, a tint and an underlined name. The plan does not move between steps.
- **A select check** (`targets: rooms` or `targets: items`) asks the student to tap a room or an object. The figure of the check has `given: [cocina, bano]`: the rooms and objects that keep
  their name; every other one is drawn with no name (objects with their picture only), all alike, and they are the candidates, in reading order (rows first). *«Toca la habitación entre la
  cocina y el baño»*: give the kitchen and the bathroom. *«Toca la lámpara del dormitorio»*: give the bedroom; the two lamps are told apart by their room. Never give the answer, never name it in
  `alt_*` or `caption_*` (`E-CHECK-ANSWER-IN-ALT`); with `given` empty the objects are pictures only, which is the vocabulary exercise.
- Two rooms share a cell, a room leaves the grid, a door between rooms with no wall in common, two objects in one place of a cell: `E-LESSON-DIAGRAM`, with the pointer to the line.

## Public repository

The code and these briefs are public. Lessons live in the database, but anything you write into a file or a report the repository can see is public. No name of the student or of the household, no school, no city, no exam-session details, no programme text beyond the fragments of your refs. Say "the student" and "the teacher".

The direction of an accent (è/é, à/á…) is never tested and never makes an answer wrong (D-296); a missing accent and an apostrophe for an accent still count. A diacritic that makes ANOTHER word is not a slip: «porque» / «porqué», «que» / «qué», «como» / «cómo», «el» / «él», «si» / «sí», «tu» / «tú», «mi» / «mí», «se» / «sé» are graded wrong, or as the error value you declare for the pair (D-403). Grade every accepted variant and error value of a typed check with `banco lesson grade --file lesson.md --check ID --answer "…"` before you submit or re-pin; an `accept` list holds at most 20 entries, so a frame with more right answers is shown as the sentence with the part asked.
