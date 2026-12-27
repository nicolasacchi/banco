---
name: practice-item
version: 14
formats: banco.item/1
---

# Brief: practice items (version 6)

A practice item is an item of kind `practice_item` (`banco.item/1`, `config/banco/schemas/item.json`).
The student meets it while studying a topic: after a lesson, on one skill, with help on request and an
answer at once. It goes through the same pipeline as a diagnosis item: generator or static instances,
blind verifier, leak scans, expert review (with two more points), blind solve, findings and
responses. Everything in `banco brief show diagnosis-item` applies **unless this brief says
otherwise**: the sources, the component rules, the choice rules, the readability rules, the phrases
never used, the over-absolute rules, the calculating subjects, the supports (`answer_format_it`,
`steps_it`) and the generator and verify contract. Read that brief first.

**Who reads (D-437).** Every text also works for a reader with dyslexia, dyscalculia or an attention disorder: one idea a sentence, one action a step, the reason
beside it, the same word for the same thing, room around, nothing told by a colour or a place alone, everything readable by a voice, one thing at a time.

Start with `banco status` and this brief. Work only through `banco`. Never ask for a decision: you
stop at `awaiting_teacher`.

## What differs from a diagnosis item

- `kind: "practice_item"`. Required: `component`, `prompt`, `error_catalogue`, `tests`, `level`, and
  either `instances` or `generator`. Components: `number`, `fraction`, `expression`, `choice`,
  `ordering`, `matching`, `normalized_text`. No `sub_items`, no `rubric`: practice is closed only.
- `level` (1 to 3): 1 one step or direct; 2 the typical case; 3 combined with prerequisites. A topic
  needs at least one level 1 item per skill.
- `hints_it` (2 to 4 strings, each at most 300 characters; **write 3**) on the item, and optionally
  on an instance (an instance's own hints replace the item's for that instance). Every instance has
  effective hints (`E-HINTS`). Hints are shown one at a time, on request, and counted.
- Hint order: 1 says what to look at or which rule applies; 2 is the first concrete step with this
  instance's numbers; 3 (and 4) is the next step, stopping before the final value.
- A hint never states the key (`E-HINT-KEY`: a string the display-key check would flag, unless it also
  occurs in the display of the same instance; numbers taken from the display are allowed). In a
  `choice` item a hint must not name the key option (`W-HINT-OPTION`); the reviewer judges. Ordering and
  matching have no scan: the reviewer judges.
- Hints obey the readability rules of messages (`E-READ`, `E-PHRASE`): sentences of at most 25 words,
  the second person, kind, no exam-gaming.
- A hint restates the rule and never counts or names the mistakes: on a judge item («which of these are wrong?») «Look at the verb after he/she/it» helps, «Two rows are wrong, and one is the -s» is the answer. The same for the message after a wrong answer, which names the mistake and never the right word.
- Keys that are function words («in, on, at», «es, son, hay»): a hint may use them unless it quotes them, names them as the answer or sets them next to the frame of the key. A clock time such as 8:45 counts as one token in the 12-word cap, and a colon before ¿ or ¡ ends a sentence. This holds for any of the 200 most frequent words of the language (`hace`, `must`, `need`) and for a phrase of up to three such words (`have to`, `hay que`, `going to`): «si hace falta» does not leak the key «hace», «think about have to» does not leak «have to»; «Write have to», «have to» in quotes or next to the frame still do.
- Never «X takes Y» for «with X, use Y» in a hint, a message or a solution («the verb takes -s»; say «after he, she or it, add -s»).
- `diagnosis_item`, `short_answer` and `testlet` items must not carry `level` or `hints_it`.
- **Grade before you re-pin.** Whether a variant is accepted cannot be read off the lists: before you submit a revision, grade every `accept` entry and every error `value` through the student's own path with `banco item grade --file ITEM_FOLDER_OR_ITEM.json --instance N --answer "…"` (a local item, nothing is stored; `--answer` may be repeated, `--answers-file` takes `{instance, answer}` pairs; with no `--file` it grades a stored revision, `banco item grade REV …`). Each must give the verdict you mean (the key, an `accept` entry, or the declared error with its code). Do it again for every re-pin: a changed key or frame moves what a variant means.
- **A diacritic that makes another word is not a slip.** An accent that turns a word into a different one («porque» / «porqué», «el» / «él», «si» / «sí», «e» / «è») is graded wrong, or as the error value you declare for it, never «correct with a note». Declare the pair as an error value when the student may confuse it.
- **Too many right variants: narrow the frame.** An instance's `accept` holds at most 20 entries. A typed answer that has more right variants than that (free word order, optional adverbs, every contraction × every synonym) is a frame that is too wide: do not widen the list. Show the sentence and ask for the part (a gap with a cue in brackets), or a choice, so that the right answers are few.
- **What the grader already reads (D-421): do not spend `accept` entries on it.** A typed answer outside the language courses is also graded without a leading «è», «sono», «si chiama/si chiamano», «si tratta di», «la risposta è» and an article («è il saccarosio», «la vacuola», «l'enzima si chiama maltasi» are right where «saccarosio», «vacuola», «maltasi» are; «non è …» never), with a name and its symbol or acronym in brackets («carbonio (C)», «REL»), and with any hyphen look-alike («A‑U‑G» is «A-U-G»). A number is also read with «circa», with a final full stop, with the words of the item's own texts after it («5 uccelli», «24 legami a idrogeno»), with a unit in the singular or the plural or in any case («1 dominio», «2700 kj»), and «zero»/«nessuno» where the key is 0. A year typed in a text box is also read with «nel», «il», «l'anno», «circa» and «d.C.» («circa 1492», «nel 1492 d.C.»), so those forms need no `accept` entry. Grade to be sure; list only what is really different.
- A practice item is never pinned by a blueprint (`E-BLUEPRINT-PRACTICE-ITEM`), and a topic pins only
  practice items for its exercises (and, under `writing`, the writing tasks of the last section).
- A typed answer (`normalized_text`) whose words have a common acronym accepts both: the full words and
  the acronym, one as the instance's key and the other in that instance's `accept` (accepted «prodotto
  interno lordo» and «PIL»; an item-level `accept` far from the keys is `W-ACCEPT-ITEM-LEVEL`). Case is
  folded unless the item says `case_sensitive: true`, so «pil» and «Pil» pass too; a dotted form
  («P.I.L.») is another string: add it to `accept` when a student may type it. In the texts, put the
  acronym in parentheses after the words when it matters: «prodotto interno lordo (PIL)» (D-324).
  A text in `accept` is never also the `value` of one of the instance's `errors` (`E-ACCEPT-IS-ERROR`: the grader tries
  `accept` first, so that wrong answer would be marked right).
  A key that is a sentence with a comma or a semicolon needs an `accept` entry with the same sentence without it: the grader compares commas (`W-SENTENCE-COMMA-VARIANTS`, a warning).
- An item of an `extra` topic (outside the programme, D-324) cites the official programme as a
  programme line: `{"kind": "seconda_line", "ref": "ufficiale-2026-27:N", "fragment": "..."}`, checked
  like any programme line (`E-SOURCE`: the line exists, is citable, holds the exact fragment) and shown
  to the reviewer among the programme lines. Do not fall back to `inferred` for it.

## A writing task: a text of his own (D-407)

A topic may also ask the student for a **text of his own**, which the teacher corrects: an Italian narrative or argumentative text, a Spanish biography, an English description or
message. It is not an exercise: no answer is graded, no hint, no instance, nothing counts for finishing the topic, and the guided writing exercises (pieces to order and complete)
stay exercises as they are. Write it as an item of kind `short_answer` (`banco.item/1`, `config/banco/schemas/item.json`) with:

- `prompt.stem_it`: the task, in plain words: who writes to whom or about what, what the text must hold (three or four things), in the form the student will write it (a narrative, a
  biography, a message). For `english` and `spanish` the task is written in the language the student writes, `stem_en|es`, with its Italian under `stem_it` (D-402, the same pair
  as every student text; the sentence caps of the target language apply to the task too).
- `words_min` and `words_max` (both; 1 to 600): the range **shown to the student**, plain numbers a student at this level can reach in the time of the topic (for example 60 and 120).
  It is advice, not a limit: the text is capped at 4000 characters.
- `lines_min` and `lines_max` (both; 1 to 60) **in the place of the two above** when he has to write a **program** (D-445). Exactly one of the two pairs makes a writing task. The page then says
  «Da 5 a 12 righe», counts the lines that are not empty, and gives him a box with letters of one width that keeps every space, as an editor does; Enter keeps the indentation of the line above.
  Say in the task which language the program is in and what it must print or give back. Show a short example of what goes in and what comes out.
- `passage_it` (or `passage_en|es` with its Italian in `passage_it`), when the task is about a text: he reads it above the task, under «Brano», and the teacher sees it beside his text. The Italian
  of a passage in another language is there only after he has sent his text, as in every exercise. Do not copy the text into the task.
- `teacher_notes_it`: what the teacher looks at when she corrects, in Italian, the points of the task and the slips to expect (tenses, agreement, order of the facts, the register
  of a message), at most 1200 characters. The student **never** reads it and it is never translated, never a model text. Write for her, not for the student.
- The `rubric` that the schema asks of every short answer (two or three points with `expected_it`, a threshold and a `model_answer_it`, a pair in a bilingual item) stands beside the
  notes: it tells the reviewer what a good text holds. `skill` is a skill of the topic's subject, `sources` as any item.

A writing task goes through the same review and blind solve as any item (D-168: the blind solver sends a sample text), and the topic pins it **beside** the exercises, never in them:
`"writing": [{"item": "it-write-1", "revision": "latest"}]` (`banco brief show topic`). A blueprint never pins one (`E-BLUEPRINT-WRITING-ITEM`).

## Messages and solutions: what the student reads

- **Right away after a typical error**: the `message_it` of the catalogue entry, at most two sentences:
  the wrong step and the rule that holds; it never gives the key. Then the student gets "Prova
  questo": a new instance in which the same mistake is possible again. So make every catalogue code
  appear in the `errors[]` of several instances: a code carried by fewer than 3 instances is
  `W-PRACTICE-CODE-SPARSE`. Error values must be what a student making that mistake would really
  type; they differ from each other and from the key.
- **An answer no code explains**: the student reads that it matches no mistake we know, and gets hint
  1 and one more try. The second wrong answer shows the solution.
- **After a correct answer**, and on request: the worked `solution` of the instance (`steps` and
  `final`). Each step says what is done and why, in short sentences, and the last step ends at the
  key. A step is correct on its own: the reviewer checks them one by one.
- The solution is shown after the attempt, never before; it may state the key, the hints may not.
- In a `choice`, `matching` or `ordering` item the options, rows and steps are shuffled for every student: a step, final or hint never says «dall'alto», «nell'ordine delle righe», «l'opzione b» or names `l1`, `r2`, `e3`; name the option by its text (`W-SOLUTION-STORED-ORDER`, a warning).
- **Never name a row or an option by its place** (D-411, `E-POSITION-IN-SHUFFLED`, an error): not «la seconda opzione», «l'ultima riga», «la terza», «La prima è sbagliata», «the first option», «the last row», «la primera respuesta», in a step, a final, a hint or the `message_it` of a catalogue entry of a `choice`, `matching` or `ordering` item. Name it by its text («la risposta con 12»). Prose with an ordinal is fine («la prima volta», «la prima guerra mondiale», «la prima frase del testo»); «la prima frase» names a place only when the options or elements are themselves sentences.
- A formula never ends in a spacing command (`\;`, `\,`, `\quad`) right before a mark: `$C_3H_6$.`, not `$C_3H_6\;$.` (`W-MATH-SPACE-PUNCT`, a warning).
- **A decimal inside a formula is written `1{,}5`, not `1,5`** (D-411, `W-MATH-DECIMAL-COMMA`, a warning): KaTeX draws a plain comma as punctuation with a space after it, so `$6 \cdot 2,5$` reads «2, 5». The page rewrites an old bare comma, but a new text stays clean. A list inside a formula uses «;» («$(2; 4)$»).

## English and Spanish: written in the language, with the Italian one tap away (D-402)

In `english` and `spanish` the student reads the exercises in the language he is learning and can open the Italian of every text with the
«Traduzione» button. An item of these subjects opts in with `"bilingual": true` (the item's root; a testlet's sub items inherit it). Then **every
student text is written twice**, and both texts are yours to write: never leave one to a machine.

- **Where the two texts go.** The target text is under `<base>_en` (english) or `<base>_es` (spanish), its Italian under `<base>_it`: `prompt.stem_en` +
  `prompt.stem_it`, `answer_format_en|_it`, `steps_en|_it` (lists of the same length), `hints_en|_it` (item and instance), `error_catalogue[].message_en|_it`,
  `display.stem_en|_it`, `solution.steps[].text_en|_it`, `display.figure.alt_en|_it`, `display.table.caption_en|_it`. A few keys have no suffix and
  already hold the target text: an option's, element's or row's `text`, a table's `header` and `rows`, `quote.text`, the solution's `final`; their
  Italian goes beside them as `text_it`, `header_it`, `rows_it` (the same shape), `quote.text_it`, `final_it`. Every option, element and row has its `text_it`
  (a name or a number too: the check says «copy» only when the text has a word of four letters that is not quoted) **unless the item is form material, see below**.
- **Not translated, on purpose.** The key and everything graded (`answer`, `accept`, `errors[].value`, `paradigm_forms`, `tests`), the typed fragments,
  `quote.ref`, and the teacher's own texts: `description_it`, `choice_only_reason_it`, `notes_it`, the rubric's `expected_it`. They stay as they are
  and in Italian. The sentences the practice page writes by itself («Giusto», «Ci sei quasi», «Giuste: N su M») are in the student's interface
  language, not content: do not write them.
- **The target text** (`E-READ`, `W-LANG-LEVEL`, `W-ABSOLUTE`, `E-LESSON-LANG`): sentences of at most **12 words** (a full stop, `?` or `!` ends one, also after a lone letter
  «acaba en n. Lleva» and inside a closing quote `.»` `?»`; a `;` splits), the instruction at most 60; the words of the first 3 000 of the language, plus the grammar words
  (`config/banco/lexicon/{en,es}_grammar.txt`: verb, noun, singular, plural, sílaba, tilde...) and the beginner words (`{en,es}_basic.txt`: thirteen, grandad, pen, lección...);
  any other word the item teaches goes in the item's optional `teaches_en` / `teaches_es` list (**at most 40 words**, each at most 40 characters). Words inside «...», syllable pieces
  (`ja-mon`, `-es`) and form material are not read for the level. A form of a word the item teaches is covered by its stem (`teaches_es: [limpiar]` covers «limpié» and «limpiamos»; the key, the accepted answers and the error values of the item are covered the same way), an irregular form by its verb («slept», «ate», «fui» need nothing: `config/banco/lexicon/{en,es}_irregular.txt`) and the A2 school words (exam, piano, guitar, calculator; piano, guitarra, horario) are in `{en,es}_school.txt`. A quotation in «...», “...” or "..." is not counted in the 12 words either, in the instruction, the hints, the messages, the steps and the solution alike. An absolute word (always, never, nobody; siempre, nunca, nadie) is `W-ABSOLUTE` here too; «only» and «solo» are not one, so «Write only the missing words» is fine.
  No Italian word in a `_en` or `_es` text; to quote one write it inside «...» (`[[it:..]]` is drawn too, but never in a message or a matching's right-hand label).
  English is British by default. Use **common given names** (Tom, Amy, Emma, Jack, Sophie; Lucía, Carlos, Marta, Pablo; the lists are in
  `config/banco/lexicon/{en,es}_names.txt`), never the student's or his household's, and no famous person unless the skill is about him. Invented, plausible contexts.
- **Every target word in Italian text is quoted.** «is, are» bare in an Italian text is refused as not Italian (`E-LANG-TRANSLATION-LANG`): write «is, are».
- **Spans in an item** (`E-ITEM-SPAN`): an exercise draws only `[[it:..]]` and `[[code:..]]`. `[[en:..]]`, `[[es:..]]`, `[[la:..]]`, `[[g:..]]` and role spans are the lessons' and are printed with their brackets; a message of the `error_catalogue` and a matching's right-hand label draw no span at all. Quote with «...».
- **The persons rule of a spanish item**, said this way every time: «¿El sujeto es yo y otra persona? Es nosotros. ¿Es tú y otra persona, sin yo? Es vosotros. Yo solo y tú solo no cambian.»
- **The Italian text** is a faithful, plain translation (not a gloss, not a hint), at most 25 words a sentence like every Italian text, and it says what the target says:
  nothing added, nothing dropped, the same level. It must be Italian (`E-LANG-TRANSLATION-LANG`) and written, not copied (`E-LANG-TRANSLATION-COPY`). Two equal target texts are no conflict when their Italian has the same words (a full stop, a capital or markup is not another translation), and a short text made of words that both languages share («La tilde», «Haber cambia con la persona», at most 6 words, no `el`, `los`, `que`, no letter Italian lacks, every word an easy word of the language or in `teaches_en|es`) with the same Italian is no copy.
- **Same shape in both languages** (`E-LANG-PAIR-SHAPE`, `E-LANG-PAIR-MISSING`, `E-LANG-PAIR-ORPHAN`): the same number of `___` blanks, the same formulas
  `$…$` and numbers, the same `**bold**` words, the same paragraphs and list items, and a list as long as its translation.
- **The translation must not give the key away** (`E-SOLUTION-IN-DISPLAY`, `E-SUPPORT-LEAK`, `E-HINT-KEY`, `W-HINT-OPTION`, `W-MESSAGE-GIVES-KEY`, run on the
  target text **and** on the Italian one): the student can always open the Italian. So no «translate this» exercise whose Italian prompt is the exercise, no
  vocabulary matching whose Italian options are the answer, no Italian hint or stem that names the key. A mistake lives in the target text.
- **A reading passage** (`passage_en|_es` + `passage_it`) is a comprehension text: its Italian is shown to the student only **after** he has answered (with the
  solution, or once the exercise is closed), never before, so he cannot answer from the Italian. Write it anyway, complete and faithful. The instruction and the
  question stems keep their Italian as usual.
- **Generators** emit both layers in `display`, `solution` and `hints_*`; `verify.mjs` reads the target text (`instance.display.stem_en`). A static item lists both. **Making an existing generator bilingual changes what `verify.mjs` reads**: `display.stem_it` becomes `display.stem_en` (`stem_es` in spanish), and an author cannot touch `verify.mjs` (`E-VERIFY-AUTHOR`): submit the bilingual generator, then a **verifier session** (`banco work open ITEM --role verifier`) changes `display.stem_it` to `stem_<lang>` in `verify.mjs` and submits it; until then the item is `awaiting_verifier` (`E-VERIFY-STALE`).
- **A translation button drawn by the page.** A stem whose Italian has more than 20 words (`LONG_WORDS` in `app/javascript/items/bilingual.js`) gets a small «IT» translation button of its own on the practice page, drawn by the page next to the text (the exercise's «Traduzione» opens the same translation). It is not a stray element and not a defect of the item: it is how a long translation is offered. Do not write it, and do not cut the Italian to hide it; a reviewer does not file it.
- **Stored and served as written.** An item with no `bilingual` flag is validated and served exactly as before, until a new revision opts in. `bilingual` with a
  `_en` text in a revision without the flag, or a `_es` text in english, is `E-LANG-BILINGUAL-FLAG`.

### Contractions (D-398)

The grader reads contractions both ways (D-398): `isn't` and `is not` are the same answer, so a contraction cannot be accepted when its full form is an error value (or the reverse); it is `E-ACCEPT-IS-ERROR`. Declare the contraction in `accept` only when its full form is also right.

### A typed spreadsheet formula: `"formula": "sheet"` (D-413)

A `normalized_text` item whose answer is a spreadsheet formula (`=A2&" "&B2`, `=INDIRETTO(C2)`, `=SE(A1>5;"Sì";"No")`) takes the item-level option `"formula": "sheet"` (item root or sub item). Without it the answer is graded as a
sentence: spaces and quotation marks count, a trailing `;` or `.` is dropped, and you would have to list every spacing in `accept` (at most 20). With it the grader reads the formula as a sheet does:

- **Spaces outside a string literal are nothing**: `=INDIRETTO ( C2 )`, `INDIRETTO(C2 )` and `=A2 & " " & B2` are the key `=INDIRETTO(C2)` and `=A2&" "&B2`.
- **A string literal (between `"` quotation marks) is exact**: its spaces, its case, its accents. `"  "` (two spaces) is not `" "`; `"Sì"` is not `"sì"` or `"Si"`.
- **The case outside the literals is nothing**: `=indiretto(c2)` is `=INDIRETTO(C2)`.
- **A leading `=` is nothing**, in the answer and in `key` and `accept` alike: `INDIRETTO(C2)` is right for `=INDIRETTO(C2)`.
- **Nothing is dropped at the end**: `=INDIRETTO(C2);` and `=INDIRETTO(C2).` are wrong. Argument marks (`;`) and the decimal comma are kept as typed.
- No accent slip, typo («ci sei quasi» still reads the typed text), contraction or whole-sentence reading applies: a different function name or reference is wrong, or the declared error value it equals (an error value is read the same way, so
  `E-ACCEPT-IS-ERROR` compares formulas as the grader does).

Write the key with the spacing a sheet shows, grade a few spacings with `banco item grade` before you submit, and say in `answer_format_it` that the formula starts with `=` only if you want the student to write it.

### An amount in words: `"format": "amount_words"` (D-413)

A `normalized_text` item whose answer is an amount written in words as on a cheque (`milletrecentodiciotto/00`) takes the item-level option `"format": "amount_words"` (item root or sub item). The grader then ignores
the **spaces around the slash** (`/00`, ` /00`, `/ 00`, ` / 00` are one answer) and a **leading or trailing «euro»**, glued or not (`euro mille…`, `…/00 euro`, `…/00euro`), on the answer, the key, `accept` and the error values alike,
so one spelling is enough in `accept` and `E-ACCEPT-IS-ERROR` compares them as the grader does. Everything else is graded as any text (case, a final full stop, accents, a different number word or other cents are as before); a «euro» in the middle is a word and stays wrong.

### A number with its unit: `"unit"` (D-416)

When the student may write the unit after the number («25 anni», «116 anni», «50 °C», «273,00 €»), declare it: `"unit": "anni"` on the item root (or in an instance's `display`, or in a sub item). The grader then drops the unit at the end of the answer, glued or after a space
(`25anni`, `25 anni`; `cm3` and `cm³` are one unit) and grades the number alone. Without a `unit`, a word after the number is accepted only when the stem or the `answer_format_it` itself uses it as a unit word; any other is `invalid` (`extra_word`), and the student reads «Scrivi solo il numero, senza «anni».».
A declared `°C` also takes `°`, `° C`, `gradi` and `gradi centigradi`; a declared `°` (a latitude) takes `gradi`; a declared `€` also takes the sign first (`€ 273,00`, `€273`). Write the key as the number alone (`"answer": 25`), never with the unit, and put the unit in `answer_format_it` («Scrivi il numero di anni.»).

```json
{"component": "number", "unit": "anni", "answer": 25, "prompt": {"stem_it": "Quanti anni passano tra il 1970 e il 1995?", "answer_format_it": "Scrivi il numero di anni."}}
```

Grade «25», «25 anni» and «25anni» with `banco item grade` before you submit.

### Form material is not translated (`translate_material: false`)

In an exercise that tests a **form** of the language (choose the right form, fill a gap with a form, judge a sentence right or wrong, put forms in order, match a form to its
name) the **material** stays target-only: the instance sentence with its blank (`display.stem_en`), the options, elements or rows that are forms
(`display.options|elements|left|right[].text`) and the `final`. Its Italian would give the key away («Quante/Quanti» → Cuántas/Cuántos; «am/is/are» → «essere»: all the same, or the
answer) or mislead. A form-material instance has no Italian line of its own, so give each instance its task in `display.task_en|es` + `display.task_it` («Make the question.» / «Fai la domanda.»): one short paired instruction, drawn above the sentence, never the key. Say it once, at the item's root: `"translate_material": false` (next to `"bilingual": true`; a testlet's sub items inherit it; without `bilingual` it is
`E-LANG-BILINGUAL-FLAG`). Then:

- no `stem_it` in the instance's `display`, no `text_it` in an option, element or row, no `final_it`; an Italian text beside material is `E-LANG-PAIR-ORPHAN`;
  none is served to the student (the page draws no translation of it) and the solver and the Italian-layer leak scans read none;
- the **instruction** (`prompt.stem_en|_it`, `answer_format_*`, `steps_*`), the **hints**, the **catalogue messages** and the **solution steps** stay paired as always: the
  student can open the Italian of everything he is told about the exercise, never of what he has to work on;
- the material is still linted for the sentence length (12 words) but not for the level or absolute words: a deliberate misspelling (`jámon`, `brujúla`) or a piece of a word is fine there.

When to use it: every item whose options differ only in form (am/is/are, Do/Does, tilde or none, plural endings), every gap or typed answer that is a form, every right/wrong
judge of sentences. Do **not** use it when the text is a plain translation task by nature (vocabulary where the Italian is the point is already forbidden: no «translate this»)
or a reading text (a passage keeps its after-the-answer rule). Without the marker the rule is the old one: every text has its Italian.

- **Matching.** The right-hand labels sit in a drop-down, where their Italian could not be seen; with the marker a form-to-name matching needs no `text_it` on either column.
  The judge rows (`right`/`wrong`, `correct`/`has a mistake`) are the sentences themselves: material, with no Italian that would show the intended meaning.
- **Typed gaps** (`normalized_text`): the sentence with the `___` and the answer are material; put a cue in brackets after the gap, `___ a bike? (you / have got)`; the instruction
  and the hints carry the Italian. One blank per instance line (`W-LANG-FRAME-BLANK`), and a gap that stands for an auxiliary is a gap like any other.
- **The `work` folder.** `banco work open ITEM` writes the latest revision into `item.json` and **overwrites** the file in the folder: a rewrite script that edits `item.json` must
  run after `work open`, never before, and keep its own copy of anything it has not submitted.

## Pools

- A generated item keeps `generator.pool` of 24 clean seeds; a static practice item has at least 10
  instances (`E-PRACTICE-POOL`). Instances must differ in display and fingerprint.
- Instances of one item must look different to the student: different cases or rows, not the same rows reshuffled (`W-INSTANCES-ALIKE`).
- A `matching` with 2 categories (a right/wrong judge) has at least 2 rows of each category in every instance (`W-MATCHING-JUDGE-ROWS`).
- A classification (`reuse_right: true`) has fewer chips than rows, **or as many when one chip is never a right answer** (a distractor, «why» among «because, so, but»): four rows and four chips with one unused chip need no fifth row (`E-MATCHING-SIZE`).
- A `matching` has at most 4 rows (a right/wrong judge, two labels, at most 5: 3 + 2 lets the split vary): more rows are `W-MATCHING-ROWS` (a warning), 7 or more `E-MATCHING-ROWS` (an error in a new submission); from 4 rows it is already hard to guess and more rows only use up his tries, so split a longer list into two items. A right/wrong judge has 4 or 5 rows here (at least 4: `E-MATCHING-SIZE`; at least 2 of each option: `W-MATCHING-JUDGE-ROWS`; 5 rows are not warned).
- Per skill a topic needs at least 20 distinct instances over its 2 to 6 pinned items, 12 of them hard
  to guess (written answers, an ordering or matching of 4 or more): plan the items so that the pool
  reaches that. Write the first, level 1, item first. An `extra` topic (outside the programme, D-324:
  optional exercises) needs 10 distinct instances per skill, 6 of them hard to guess.
- Do not copy the lesson's exercises or worked examples (`W-TOPIC-INSTANCE-IN-LESSON`) and do not reuse
  the instances of the diagnosis items of the skill (`W-PRACTICE-DIAGNOSIS-OVERLAP`).

## Reviewers and solvers

A reviewer checks 13 points: the 11 of the review brief, plus 12 (hints: 2 to 4 per instance, from the
rule to the next step; none states the key; the last stops before the final value) and 13 (messages
and solution: each typical-error message names the mistake and the rule without the key; each
solution step is correct, says why, and ends at the key). A review of a practice item with another
number of points is `E-REVIEW-CHECKLIST`. The blind solver sees what the student sees before asking
for help: prompt and display, never hints, messages or solutions. Findings are answered with
`banco findings respond`, exactly as for diagnosis items.

## The cycle

`banco work open ITEM`, edit, `banco work submit DIR --dry-run`, `banco work submit DIR`,
`banco work status REV --wait`: the same as for diagnosis items (new generators wait for a verifier). A validation that failed with `E-GEN-TIMEOUT` and `timeout_only` is the server's time limit, not your generator: the server queues it again by itself; ask at once with `banco work retry REV` (also for a revision that stays `validating` after a restart).
`banco items list --subject KEY --kind practice --current` lists the practice items only. The teacher
can send an item back ("Rimanda"); read `teacher_comments` before you edit. When the items of a skill
have passed, been reviewed and been solved blind, the topic file pins them (`banco brief show topic`).

## Public repository

The code and these briefs are public. Items live in the database, but anything you write into a file
or a report the repository can see is public. No name of the student or of the household, no school,
no city, no exam-session details, no programme text. Say "the student" and "the teacher".

The direction of an accent (è/é, à/á…) is never tested and never makes an answer wrong (D-296); a missing accent and an apostrophe for an accent still count. A diacritic that turns a word into another one (porque/porqué, el/él, e/è) is not a slip: it is wrong (D-403).

## Round 11 additions (D-411)

- **A reading-comprehension key is stated in the text, never computed.** The answer to a question about a passage is a word, number or phrase that the passage says. If the student must add, subtract
  or infer («a los 16» from «14 + 2»), it asks for a second skill and the review passes it as «inference»: put the figure in the text, or ask a different question.
- **A writing task's `teacher_notes_it` is plain Italian for the teacher, with no bullets.** A line starting with `-` or `*` is `E-READ` (markup: only numbered lists `1.`, `2.` are allowed) and each sentence has at most 25 words,
  as every Italian text. Write short numbered points or short sentences. The task text (`prompt.stem_it`, and `stem_en|es`) may have 80 words instead of 60: the plan of the text fits in it.
- **Typed short answers and contractions: `"contractions": "off"`.** The item-level option (item root, or a sub item) switches the contraction reading of D-398 off, so «Yes, there's.» is not «Yes, there is.» and the
  classic slip can be tested in a typed item. Leave it out otherwise.
- **A matching may have as many right entries as rows (no spare)**, besides n+1: the last pair is then given by elimination (one pair less to know), so use it only when a believable spare does not exist, and keep 4 or more rows.
  The student's page says «nessuna resta fuori».
- **A quoted all-caps acronym passes** in an Italian text: «ESO» between «…». A table cell that is the solution of a table-reading item does not trip `E-SOLUTION-IN-DISPLAY` through the `final` alone.
- **A formula KaTeX cannot draw is `E-MATH-PARSE`**: `\ce{CH2#CH}` fails (a `#` after a digit); write `\ce{CH2\bond{#}CH}` or another form that draws.
