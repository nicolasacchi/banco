---
name: diagnosis-item
version: 5
formats: banco.item/1
---

# Brief: diagnosis items (version 4)

You write items for the entry diagnosis of one student: closed questions that
show, skill by skill, what the student already does well, what to revisit and
what is new. The goal is to teach and to measure honestly, never to "pass a
check". Every item is data in the `banco.item/1` format (`config/banco/schemas/item.json`,
`additionalProperties: false`); the server grades against instances stored at
validation, so the key never travels to the student.

Start with `banco status` and this brief. Work only through `banco`. Never ask for
a decision: you stop at `awaiting_teacher`.

Before you write, search what exists: `banco search "WORDS" --subject KEY` finds lessons by card, glossary terms, items, skills and findings, drafts included; a near duplicate of something that exists is a finding, so write something new or say why yours differs. To cite a reference text, find the article with `banco search "WORDS" --kind reference_article` and copy the quote from `banco reference show --key KEY`. When you have written an item or a lesson card, run `banco search --like KEY` on it (a key, or a ref such as `item:KEY`; a whole lesson is `lesson:KEY`, its card N `lesson_card:KEY#N`) to find near-duplicates, other instances of the same item included. What you submitted a few minutes ago may not have its vectors yet: the answer then says so (`waiting`, `note`); run it again later.

## What you write

A revision is a folder: `item.json`, optionally `generator.mjs`, and `assets/`.
`verify.mjs` is written only by a verifier session, who never sees the generator. **Making an existing generator bilingual changes what `verify.mjs` reads**: `display.stem_it` becomes `display.stem_en` (`stem_es` in spanish), and an author cannot touch `verify.mjs` (`E-VERIFY-AUTHOR`): submit the bilingual generator, then a **verifier session** (`banco work open ITEM --role verifier`) changes `display.stem_it` to `stem_<lang>` in `verify.mjs` and submits it; until then the item is `awaiting_verifier` (`E-VERIFY-STALE`).

- `verify.mjs` contract: an ES module with a named export `verify(instance)` (sync or
  async) returning `{ok: boolean, reason_it?: string}`; `ok` must be exactly `true` to
  accept. `instance` is `{display, answer, errors, solution, seed}` (plus `accept` when
  the item has one), the same shape the generator returns. The verifier solves the
  `display` independently and compares with `instance.answer`: it must return `ok: true`
  for every clean instance and `ok: false` for the same instance with `answer` replaced
  by a catalogue error value, a +1 mutant or a sign-flip mutant. For `choice` the
  `answer` is an option id, never the option text. A throw counts as a rejection;
  `reason_it` (at most 200 characters) is shown in `E-VERIFY-REJECTS`. Same banned
  globals as generators; no import of the generator.
- `kind`: `diagnosis_item`, `short_answer` or `testlet` (items for studying, with hints and a level, are
  `practice_item`: see `banco brief show practice-item`; a diagnosis item carries neither `level` nor `hints_it`) (a reading passage of
  150-300 words with exactly 5 closed sub-items, all on the same skill: the testlet has one attempt,
  counted for that skill only, `E-TESTLET-SKILLS` otherwise).
- One difficulty level. No hints field: during the diagnosis there is no help.
- Component per item: `number`, `fraction`, `expression`, `choice`, `ordering`,
  `matching`, `normalized_text`, `short_answer`.
- `error_catalogue[]`: `{code, description_it, message_it, implicates[]}`. Codes
  are snake_case and come from the registry or are new and descriptive. The engine reads the
  errors of a skill from the graph alone: a new code must first be in the `errors` of that skill
  in the graph (with the same `implicates`), else `W-ERROR-NOT-IN-GRAPH` and the code is treated
  as unclassified (descent into every parent). Copying the `implicates` of the graph into the catalogue is how you clear `W-ERROR-NOT-IN-GRAPH`, and it is never an `E-COMPOSITE`: the engine reads the graph, so an entry that repeats the graph's list is the graph's to fix; `E-COMPOSITE` is for an `implicates` that the item adds or changes (the engine ignores it) on a skill that is not a composite of them.
- A `number` error whose value is a non-terminating decimal (a calculator result such as 9,8067 or
  3,3333) is declared with `round_to`: `{code, value: "9,81", round_to: 2}` matches every answer
  that rounds half up to 9,81 at 2 decimals. It never matches the key (`E-GEN-SCHEMA` if it would).
  Implicates into another subject whose graph is not approved yet: leave them out of the item and
  declare them as `deferred_implicates` in your graph (an item implicate there is only
  `W-IMPLICATE-PENDING`, and the engine ignores it anyway).
- Generators export `generate(seed, rng)` and return
  `{display, answer, errors: [{code, value}], solution: {steps, final}}`. They
  import only `/lib/rng.mjs` and `/lib/fmt.mjs`. No `Math.random`, `Date`,
  `performance`, `crypto`, `Intl`, `toLocaleString`, `eval`, `Function`, `fetch`,
  `XMLHttpRequest`, `WebSocket`, dynamic `import(`, `importScripts`.
- Pools: a generator gives 24 clean seeds of 1..200. A static item has at least 2
  instances. Per skill in a blueprint: at least 6 distinct instances over at
  least 2 items, 3 of them hard to guess, unless the skill declares
  `redo_reserve: false`.
- Instances of one item must look different to the student: different cases or rows, not the same rows reshuffled (`W-INSTANCES-ALIKE` warns when two instances share more than half of their matching rows, ordering elements, or choice options under the same stem).
- Run `banco work submit DIR --dry-run` until it exits 0, then submit. For a new generator item the dry run exits 0 with `status: awaiting_verifier` (`E-VERIFY-MISSING`): the files are clean, submit for real and a verifier writes verify.mjs.
- The cycle: `banco work open ITEM` (or a new folder named after the item key; `work open` writes `$TMPDIR/banco-work/ITEM` (outside the repo; a verifier gets `ITEM.verifier`, never the author's folder, and `work open` refuses a folder of the other role) unless you pass `--dir`, and reopening a folder deletes files the opened revision does not have; the CLI warns when a `--dir` is inside a git work tree),
  edit, `banco work submit DIR --dry-run`, `banco work submit DIR`, `banco work
  status REV --wait`. The first submit fails with `E-VERIFY-MISSING` but stores the
  instances: a verifier then runs `banco work open ITEM --role verifier` (item,
  tests and every stored instance with its answer, never the generator) and submits
  `verify.mjs`. When you later change the generator (or item.json) and resubmit, the verify.mjs of the base is carried forward and may reject the new seeds: that is `E-VERIFY-STALE`, not a broken item. Change nothing; the verifier refreshes verify.mjs, and `banco status` counts the item as `awaiting_verifier`, not `failed`. Always start from `work open`: it records the base revision in `.banco/work.json`; a hand-made folder for an existing item has no base and fails with `E-STALE-BASE` (the fix is to open it, or pass `--item KEY --base REV`). The graph first: `banco skill-graph open|submit --subject KEY`.
- The teacher can send an item back ("Rimanda"). `banco work open ITEM` and `banco
  work status REV` then carry `teacher_comments`: for each one the revision, a
  `reason_code` (`wrong_key`, `ambiguous_text`, `wrong_error_code`, `off_programme`,
  `too_hard`, `too_easy`, `unclear_wording`, `other`) and a `comment_it`. Read them
  before you edit; a sent-back revision is never approved, so answer with a new
  revision that fixes what the comment says. `banco status` counts them in
  `items.sent_back`.
- Reviewers and blind solvers report on a revision; you read what they wrote with
  `banco work status REV --json` (and `banco work open ITEM`): `review_findings`, each
  with `source` (`review` or `blind_solve`), `severity`, `instance`, `field`, the exact
  `quote`, `problem_it`, `fix_it` and the teacher's `disposition` once there is one. Fix
  every blocker and major finding in a new revision, or answer it (below). You cannot dispose of a finding.
- Answer every blocker and major finding after a review or a blind-solve round (D-220). List them with
  `banco findings list --subject KEY --open` (only findings on the current or a pinned revision;
  without `--open` you also get older revisions, marked `current: false`), then for each one write `response.json` and run
  `banco findings respond FINDING --file response.json` (use `--dry-run` first). Two answers only.
  `{"stance": "item_right", "note_it": "..."}`: the item is right, and the note is a short proof the
  teacher can check (the key, the rule, the source; for a second answer, why it is wrong).
  `{"stance": "fixed", "revision_id": N, "note_it": "..."}`: a later revision of the same item fixes it,
  and the note says what changed. The note is Italian, at most 700 characters, sentences of at most 25 words (`E-READ`; an error code such as `W-MATCHING-JUDGE-ROWS` may be named), short sentences, and
  follows the readability rules. Use a new author session that did not raise the finding. Your answer
  never closes the finding: the teacher reads it and decides in the browser. A minor finding you will fix at the next revision may instead be answered `{"stance": "noted", "note_it": "..."}` («Annotato per la prossima revisione», D-411): no revision, a blocker or major is refused, and the finding stays open.
- A `normalized_text` item that does not measure accents says `accent_policy: "flag"`
  (a slip in an accent is then credited with a note); one that does says `strict`.
  Choice, ordering, matching and the other components carry no `accent_policy`
  (they are graded by id; the validator refuses it with E-ACCENT-POLICY).
- When the answer is a word of a sentence the student must analyse, put the sentence
  in the stem between `«` and `»`: a key found only inside the quotes is the material
  and gets no W-ANSWER-IN-STEM. A key outside the quotes still does.
- `accept` may also sit on one instance (D-081): other spellings of that instance's
  key only, so another instance's key is never accepted.
  A text in `accept` (the item's or the instance's) is never also the `value` of one of that instance's `errors`: the grader
  tries `accept` first, so that wrong answer would be marked right (`E-ACCEPT-IS-ERROR`).
  A `normalized_text` key that is a sentence with a comma or a semicolon («No salimos, ya que llovía.») needs an `accept` entry (the instance's or the item's) with the same sentence with the comma left out: the grader compares commas, so the student who omits it is marked wrong (`W-SENTENCE-COMMA-VARIANTS`, a warning).

## The writing rules (version 1)

1. **Sources.** Every skill cites a line of the prior-year programme, or is
   declared `middle_school` or `not_in_prima`; and it has a line of the current
   year's programme that needs it, directly or through a skill that depends on it.
   A citation is `(source, line, fragment)` with the fragment an exact substring
   of the line. Never cite a transcriber line (headings, page markers). Never
   invent a page number, a line number or a quotation: if you do not have it, say
   so in the item's `sources` as `inferred` with the reason.
2. **First item: hard to guess.** The first item of a skill is written
   (`number`, `fraction`, `expression`, `normalized_text`), an `ordering` of 4 or
   more, or a `matching` of 4 or more pairs. A `choice` as first item needs a
   written `choice_only_reason_it` that the teacher will read.
3. **Choice.** 3 to 5 options, 4 preferred, never 2. Every distractor is a typical
   error with its own code. **Exactly one option is defensible**: before you submit,
   try to defend each distractor; if you can, rewrite it. Distractors are the
   mistakes a real learner makes, not nonsense and not "all of the above".
4. **Messages.** Every typical error has `message_it` of at most two sentences:
   the wrong step and the right one. It never scolds and never gives the key of
   another instance.
5. **No help, no solution in the text.** The solution lives in `solution`. The
   text of the correct option appears nowhere outside the options (stem, table,
   figure alt, SVG text; in a testlet, also the passage: a key option of 20 or
   more characters found word for word in `passage_it` is `E-SOLUTION-IN-DISPLAY`).
   Options, rows and steps are shuffled for every student, so a solution step or final never says «dall'alto», «nell'ordine delle righe», «l'opzione b» or names `l1`, `r2`, `e3`: name the option by its text (`W-SOLUTION-STORED-ORDER`, a warning). Nor does any solution, final, hint or `message_it` name a row or an option by its ordinal, «la seconda opzione», «l'ultima», «La prima è sbagliata», «the first row», «la tercera respuesta» (`E-POSITION-IN-SHUFFLED`, an error, D-411); «la prima volta» and «la prima guerra mondiale» are prose and fine, and «la prima frase» names a place only when the options or elements are themselves sentences.
   A formula never ends in a spacing command (`\;`, `\,`, `\quad`) right before a mark: `$C_3H_6$.`, not `$C_3H_6\;$.` (`W-MATH-SPACE-PUNCT`, a warning). A decimal inside a formula is written `1{,}5`, not `1,5` (`W-MATH-DECIMAL-COMMA`, a warning, D-411): KaTeX draws a plain comma with a space after it.
6. **Readability** (plain language for readers who need it). Italian sentences of
   at most 25 words; the instruction (stem) at most 60 words; bold only on key
   words, at most 3 spans of at most 4 words; no ALL-CAPS words, no italics, no
   emoji; mathematics between `$...$`; decimal comma. One idea per sentence, no
   double negations.
   A short text of your own to read before the question (an informative text, the
   text to summarise) goes in the item's `passage_it` (kinds `diagnosis_item` and
   `short_answer`; up to 2400 characters, linted as a passage, shown to the student,
   the grader, the solver and the teacher above the question; in a legacy revision of english or spanish (no `bilingual` flag) the passage
   and a rubric's `model_answer_it` are in that language and are not linted as Italian; in a bilingual revision they are pairs, see below). It is not part of the
   stem, so the 60-word cap does not count it. A quoted excerpt of an imported text goes in `prompt.quote`
   `{ref, text}`, not in the stem: `banco reference list` shows the imported
   reference texts and `banco reference show --key KEY` their body; `text` must be
   an exact substring of it (E-QUOTE-REF). If no suitable text is imported, do not
   paste an excerpt into the stem or the options: write the item without it and
   report the missing text; the operator imports public-domain excerpts with their
   source (D-074).
7. **Phrases never used.** No exam-gaming ("la risposta che cercano", "cosa
   scrivere", "se il prof", "a lezione") and no self-certification
   ("è verificato"). No personalisation and no data about the student.
8. **No over-absolute rules.** Every "sempre", "mai", "solo" in a rule or a
   message is tested against a counterexample before it is written (some in
   offers, enough after the adjective, the existence condition of a fraction
   holds for every denominator). When a rule has exceptions, name it as a
   tendency or leave it out.
9. **Test use, not metalanguage.** In foreign languages the item measures use
   (choose the form, complete the sentence), not the grammar terms. In Italian,
   clause and logical analysis is content. Keep terms neutral until the
   textbook's own terms are known.
10. **Facts with sources.** History, law, biology and geography facts carry a
    source. No borderline or disputed cases (for example mining among the
    economic sectors, or "Australia as a continent"). A law or a reference text
    (the Costituzione, a statute) is cited with source kind `legal_text`: `ref` is
    the act and article (`Costituzione art. 3`), `fragment` an optional exact
    phrase. `textbook` is only the student's own textbook.
11. **Transcription doubts go to the teacher.** If a programme line is unclear,
    cut off or looks like a transcription error, do not guess and do not build on
    it: write it in your report to the teacher and leave the skill out until the
    answer.
12. **The previous year's exam (Prova A) is one instance, not the target.** Use only
    its structure, with new numbers (the item's optional `exclude_params`: the exam's values, each written
    as it would appear; an instance that shows one fails `E-PROVA-A-PARAMS`); the declared error
    answers differ from each other and from the key; lcm items use numbers that
    are not coprime. Never copy its numbers, its wording or its answers.
    Per-instance spellings (normalized_text): an instance may carry `accept`, other
    spellings of its own key (`"accept": ["x = 0"]` on the instance whose key is `0`; for English, a key `did not go` with `"accept": ["didn't go"]`); the
    item's `accept` applies to every instance (`W-ACCEPT-ITEM-LEVEL` warns when an item-level entry is not within one edit of every key: move it to the instance). The item's `tests` (`must_accept`, `must_reject`) run on the first
    stored instance only (the first clean seed: seed 1 unless seed 1 throws or is rejected, in which case the next one), so write them for that instance's
    key; an instance's own `tests` run on that instance (use them for any other seed). A `matching` key is by default a one-to-one pairing: each of the n left entries gets a different one of the n+1 right entries (one is left over), or of n right entries (no spare, D-411: the last pair is then given by elimination, so use it only when a believable spare does not exist, and keep 4 or more rows); a key that repeats a right id is rejected (reported as `E-GEN-SCHEMA` on the answer, also for a static item). A `matching` that classifies cases (4 or more rows and 3 or more categories, or 6 or more rows and 2 categories; always fewer categories than rows) sets `display.reuse_right: true` on every instance: the key may repeat a category; the right column is then the categories alone (no spare). With 2 categories (a right/wrong judge) give every instance at least 2 rows of each category (`W-MATCHING-JUDGE-ROWS`): one category for every row must not be all right but one. A dropdown cloze page (one form per sentence, a form may be needed twice) is the same shape: set `reuse_right: true`, list each form once in the right column, with fewer forms than sentences. The right column of a `matching` is plain text (no `$`, no backslash:
    `E-MATCHING-RIGHT-MARKUP`). A `form_skill` should be a prerequisite of the item's skill
    (`W-FORM-SKILL-CLOSURE` otherwise: credit, but no tail suspect).
13. **Calculating subjects.** Numeric items are generators. A numeric answer
    without letters uses `number` or `fraction`; `expression` is only for answers
    with letters or irrational values, with one-digit exponents. To isolate a letter
    (`r = ...`) give the answer `{latex, unknown}` with `form: ["isolate"]`: the student may
    type `r = I/(Ct)` or just `I/(Ct)`. Without `isolate`, `y = ...` is not the key
    of an expression item, so say in the stem what to write (the student and the blind solver see only the stem, table and options: there is no placeholder). A `normalized_text` item always has a question in its prompt or stem that names what to write (a word, a term, a name). To ask for an algebraic fraction in lowest terms (the student
    cancels a common polynomial factor) give `form: ["reduced"]`: a fraction whose numerator and
    denominator, polynomials in one letter, still share a factor is `wrong_form`
    (`common_factor_not_cancelled`); `lowest_terms` only checks integer content. Business amounts
    use `number` with unit euro and 2 decimals; computer science states the
    KB convention in the stem. Business and chemistry stems say the calculator is allowed, in every numeric stem (mathematics allows it too, said once on the start screen, not in the stems); a `number` item may list other right values in `accept` (`["273,15"]`, for a convention the teacher leaves open) and may declare `form: ["scientific"]` to ask for `a·10^n` with 1 <= a < 10 (the same value in another shape is `wrong_form`, violation `scientific_notation`); elsewhere numbers are chosen for hand
    calculation.
14. **Scope.** No content of the in-progress (star-empty) lines and no content of
    the following year inside items of skills the student has already studied.

## English and Spanish in the target language, with the Italian (D-402)

An item of `english` or `spanish` may be written in the language it teaches, with every student text also in Italian: `"bilingual": true` and the pairs
`<base>_en|_es` + `<base>_it`. The whole of this is in `banco brief show practice-item`, «English and Spanish»: read it, it applies to diagnosis items,
short answers and testlets too (a testlet's sub items inherit the flag). What changes in the rules above:

- **Rule 6, readability.** The Italian lint runs on **every** `_it` text of a bilingual item, `passage_it` and `model_answer_it` included (they are the Italian
  translations there: the passage is `passage_en|_es` + `passage_it`, the model answer `model_answer_en|_es` + `model_answer_it`). The target text is
  linted as the target language: sentences of at most 12 words, the instruction at most 60, words of the first 3 000 of the language (`teaches_en|_es` for
  the others, at most 40 words; the lemma is enough, no inflected forms), common given names only (Tom, Amy, Emma, Jack, Sophie; Lucía, Carlos, Marta, Pablo), never the student's or his household's. A form of a word the item teaches is covered by its stem (`teaches_es: [limpiar]` covers «limpié» and «limpiamos»; the key, the accepted answers and the error values of the item are covered the same way), an irregular form by its verb («slept», «ate», «fui» need nothing: `config/banco/lexicon/{en,es}_irregular.txt`) and the A2 school words (exam, piano, guitar, calculator; piano, guitarra, horario) are in `{en,es}_school.txt`. A quotation in «...», “...” or "..." is not counted in the 12 words either, in the instruction, the hints, the messages, the steps and the solution alike.
- **Rule 5, no key in the text.** The scans run twice, on the target text and on the Italian one (the student can always open it): `E-SOLUTION-IN-DISPLAY`
  (the Italian of the key option is looked for as well), `E-SUPPORT-LEAK`, `W-TESTLET-LEAK`, `W-ANSWER-IN-STEM`, `W-MESSAGE-GIVES-KEY`. No exercise
  whose Italian text is the answer. A key that is one of the 200 most frequent words of the language (`hace`, `must`, `need`) or a phrase of up to three such words (`have to`, `hay que`) is read like a function word: «si hace falta» does not leak «hace», «Write have to», «have to» in quotes or next to the frame still do.
- **A reading passage is a comprehension text.** The passage's Italian is **not** shown to the student before he answers (it appears with the solution, or when the
  item or sub items are closed), otherwise he would answer from the Italian: write it, complete and faithful, but never rely on it in the questions. The
  instruction and the question stems have their Italian as usual, and so do the options.
- **Form material is not translated.** An item that tests a form (choose the form, fill a gap with it, judge sentences) says `"translate_material": false` at its root: the instance sentence, the options and rows and the `final` are target-only, with no `stem_it` in the display, `text_it` or `final_it`; the instruction, hints, messages and solution steps stay paired. When to use it, the matching drop-down and typed gaps: `banco brief show practice-item`, «Form material is not translated».
- **Rubric.** The rubric stays Italian (`expected_it`, a teacher text); the model answer is a pair.
- **A legacy item** (no flag) is validated and served exactly as before; a bilingual one is checked for completeness (`E-LANG-PAIR-MISSING`, `-ORPHAN`),
  shape (`E-LANG-PAIR-SHAPE`), language (`E-LANG-TRANSLATION-LANG`, `E-LANG-TRANSLATION-COPY`, `E-LESSON-LANG`) and the flag (`E-LANG-BILINGUAL-FLAG`).
  The entry test is not in scope of the first rewrite: do not convert a diagnosis item unless the teacher asks.

## Supports: answer format and steps

The student page already explains every input (the decimal comma, the fraction boxes, the
formula editor, choices, ordering, matching, text) in a help box that opens at any moment, and the
start screen explains how the test works. Do not repeat that in the stem. Two optional fields add
what only your item knows. Neither changes grading or what the item measures.

- `answer_format_it` (a string, at most 300 characters): the required form of the answer, with a
  format example, shown under the input. Use it when the form is not obvious from the stem, for example
  `"Scrivi la frazione ridotta, per esempio 3/4."` or `"Scrivi il risultato in euro, con due decimali."`
- `steps_it` (2 to 6 short strings): what to do, shown as a numbered list above the input. Use it
  for a long item, so that a student with reading or attention difficulties does not lose the thread.
  Say what to do, never how: `"Leggi la tabella."`, `"Calcola il totale."`, `"Scrivi il risultato."`
  A step that names the method the skill is about (a rule, a formula, a procedure) is
  `W-STEPS-METHOD`; the method is what the item measures.

Where they go: on the item, or on a testlet sub item, they apply to every instance; an instance may
carry its own in `display` (`display.answer_format_it`, `display.steps_it`, also in what a generator
returns) when its text differs. The readability rules apply to each text, and each step is linted on its own.

The leak rule is strict and checked per instance: no text of these fields may contain the key or any
declared error value of the instance it is shown with (`E-SUPPORT-LEAK`, compared as the other leak checks
compare). A format example must be a value that is neither a key nor a declared error of any instance:
for a number or a fraction pick one that no instance answers, or write the form in words.

## Public repository

The code and these briefs are public. Items for the course live in the database,
but anything you write into a report or a file the repository can see is public.
No name of the student or of the household, no school, no city, no exam-session
details, no programme text. Say "the student" and "the teacher".

The direction of an accent (è/é, à/á…) is never tested and never makes an answer wrong (D-296); a missing accent and an apostrophe for an accent still count.
