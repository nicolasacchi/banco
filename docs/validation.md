# Mechanical validation (M5)

What happens between `banco work submit` and the teacher's screen. The codes are in
`config/banco/error_codes.yml`, the numbers in `config/banco/validation_rules.yml`
(its version is stored with every validation), the decisions in `docs/decisions.md`
(D-042 to D-044). Everything here is generic: no student, no programme text.

## The cycle of the content agent

```
banco status                          where each subject stands
banco skill-graph open|submit|coverage --subject KEY
banco blueprint open|submit --subject KEY
banco work open ITEM [--role author|verifier]     writes a folder (item.json, generator.mjs, verify.mjs, assets/)
banco work submit DIR [--dry-run]     new revision; --dry-run validates now and stores nothing
banco work status REV [--wait] [--timeout S]   exit 0 passed, 3 failed (codes on stderr), 6 error or timeout (default 900 s); the status has queue_ahead and current_rules_version; timeout_only says a failure is the server's time limit
banco work retry REV [--dry-run]     validate the same revision again: only after a timeout-only failure or a lost job (D-402)
```

A finding says where it is twice (D-413): `field` is the JSON pointer, which counts from 0 (`/cards/6/blocks/1`, `/instances/6`), and `place` says the same with the numbers `lesson grade`, `item grade`
and the pages use, from 1 (`card 7, block 2`, `instance 7`); its `message` begins with the place. A `lesson submit` of a banco.lesson/2, dry run or not, answers (and refuses) with `words`: `core` and `extra` with their caps,
every card with its `words`, `max`, `title_words`, `more` and the counted blocks, and `counted`, the list of the fields that count (`Lessons::WordReport`).

Order for a generated item: the author submits `item.json` and `generator.mjs`; the
validation fails with `E-VERIFY-MISSING` but the 24 instances are stored; a verifier
opens the item with `--role verifier` (item, tests, every stored instance with their expected
answers, never `generator.mjs`) and submits `verify.mjs` on the same base; the
validation then passes. After a later author revision the base's `verify.mjs` is carried forward; when it rejects the new seeds the code is `E-VERIFY-STALE` (D-141) and `banco status` counts the item under `awaiting_verifier` (with the first-submit `E-VERIFY-MISSING`), not `failed`; a verifier refreshes it. No command approves anything: the agent stops at
`awaiting_teacher` (firm rule 2).

A submission is **refused with nothing stored** only when it is not a revision: 422
`E-FILES` (unreadable or missing files), 413 `E-TOO-LARGE`, 404 `E-NOT-FOUND`, 409
`E-STALE-BASE`. Anything else is stored as a revision with a validation row:
`passed`, `failed` (never approved) or `error` (Chrome or the grader did not answer:
retried, never a pass). A graph or a blueprint is validated in the request and
refused with 422 and every code when it has an error (they have no validation table).
Files left out of a submission are carried forward from the base revision.

## The phases of an item revision

1. **Schema** (`E-SCHEMA`): `banco.item/1`. A failure stops the run.
2. **Ruby phase** (`ItemChecks`): skills against the graph (`E-SKILL-UNKNOWN`,
   `E-COMPOSITE`, `E-TESTLET-SKILLS`), sources (`E-SOURCE`), assets (`E-ASSET`), `E-ACCENT-POLICY`,
   `E-PROVA-A-PARAMS`, `E-QUOTE-REF`, the readability of every `*_it` text
   (`E-READ` with a rule, `E-PHRASE`, `E-MESSAGE`, the `W-` warnings), and the scan of
   `generator.mjs` and `verify.mjs` (`E-CODE-GLOBAL`: banned globals, network and
   navigation primitives, imports other than the two libraries, external resources).
   A code-scan error means Chrome is not started.
3. **Instances**: listed ones (static items, testlets, the short answer's prompt), or
   generated: seeds 1..200 run in the harness in two fresh Chrome contexts
   (`E-GEN-THROW`, `E-GEN-TIMEOUT`, `E-GEN-SCHEMA`, `E-GEN-NONDETERMINISTIC`,
   `E-GEN-POOL`). The first 24 clean seeds are materialized as `item_instances`
   (append-only, once per revision), even when verify is missing.
4. **Instance checks** on each instance: the key must not reach what the student reads
   (`E-DISPLAY-KEY`, `E-SOLUTION-IN-DISPLAY`, `W-ANSWER-IN-STEM`, `W-MESSAGE-GIVES-KEY`; in a testlet also `W-TESTLET-LEAK`), the size rules of
   choice, ordering and matching, coded distractors, component fit, the solution
   against the key (`E-STEP-INCONSISTENT`), and the supports `answer_format_it` and `steps_it`
   (`E-SUPPORT-LEAK` for the key or a declared error value, `W-STEPS-METHOD`; D-216).
   Added by D-411 and D-412 (error registry 48): `E-MATH-PARSE` (a formula between `$` of the item or of a generated instance that KaTeX with mhchem cannot parse,
   read once in the grader's Node worker with the page's own options: `\ce{CH2#CH}`), `W-STEM-REPEATED` (an instance's `display.stem_it` that repeats the item's
   `prompt.stem_it`: the page draws it once, a new item leaves the copy out), `W-TABLE-WIDTH` (a lesson table that stays a grid on a
   phone and whose longest words and cell padding exceed its box at 390 px: an estimate, the render check stays the authority; `Validation::TableWidth`; an exercise's table is measured and stacked by the page, D-445),
   `E-POSITION-IN-SHUFFLED` (a solution step, final, hint or error message of a choice, matching or ordering item, and a message, explanation, solution or final of a
   lesson check or exercise, that names a row or an option of a shuffled list by its place: «la seconda opzione», «the last row», «la tercera respuesta»; an ordinal
   beside a noun for a row or an option, or with its article as the subject or the answer of a choice or a matching; «la prima volta» and a place in a passage are
   prose; an ordinal that the stem, the prompt, a quotation or an option's own text also says, the noun of a pair or a count the text named, a syllable and a choice's «riga»
   are not the list's, D-418; `Validation::ShuffledPosition`) and `W-MATH-DECIMAL-COMMA` (`$1,5$` between two digits: KaTeX draws «1, 5», so a decimal is written `1{,}5`; the pages
   rewrite the bare comma before KaTeX, `items/decimal_comma.js`, so stored texts draw well and the warning keeps new ones clean; a `\ce{}` group is left alone).
   Added by D-422: `E-ITEM-SPAN` (`Validation::ItemSpans`, on item.json and on each generated instance): a span the student's page prints with its brackets. An item
   draws only `[[it:..]]` and `[[code:..]]` (closed, not blank, a code line of at most 40 characters); `[[es:..]]`, `[[en:..]]`, `[[la:..]]`, `[[g:..]]` and a role span
   are the lessons' and stay text; a catalogue message (`message_*`, drawn with `textContent` and repeated by «Ricorda») and a matching's right-hand label (an `<option>`)
   draw no span at all. The tests, sources, accepted answers, keys, error values and the teacher's notes are not read.
5. **Round trip** (`Roundtrip`): the grader accepts the key, gives each error value its
   own code, treats two error values as different answers, and accepts none of 200
   random well-formed answers (`E-ROUNDTRIP`, `E-ERROR-NEVER-GENERATED`,
   `E-ACCEPTS-RANDOM`).
6. **Verify**: `verify` accepts every clean seed and rejects the catalogue error values
   and the +1 and sign-flip mutants (`E-VERIFY-MISSING`, `E-VERIFY-REJECTS`,
   `E-VERIFY-VACUOUS`). Verify runs on every clean seed of the 200, not only the 24 stored; the
   `E-VERIFY-REJECTS` detail lists all rejected seeds, the reasons and `first_rejected` (the display and answer of the first one), `rejected_samples` (up to 8 rejected instances with reason, display, answer and `in_stored_pool`, false for a seed `work open --role verifier` did not list), and `details.verify`
   reports `checked` and `rejected` (dry run included).

`E-VERIFY-AUTHOR` and `E-SESSION-NOT-INDEPENDENT` are the submit-time rules of the next
section; they refuse a submission and store nothing.

## Sessions, independence, review and blind solve (M6)

Every write of the content cycle carries `X-Banco-Session`: the CLI sends the id in
`BANCO_SESSION`, which `banco session new --role R --agent A --model M --id` prints. A
session has one role (author, verifier, reviewer, solver, grader) and declares its model;
`config/banco/providers.yml` maps models to families. The rules guard against mistakes,
not against intent: the model is declared, not proven.

- `work submit`: only a verifier session adds or changes `verify.mjs`
  (`E-VERIFY-AUTHOR`, also in a dry run); a verifier sends nothing else; an author's
  resubmission carries `verify.mjs` forward unchanged. `item_revisions.file_sessions`
  records who wrote each file as it stands.
- `work open --role verifier` (the session's role decides) never returns `generator.mjs`.
- The sessions that authored `item.json` or `generator.mjs`, the verifier, the reviewer
  and the solver of one item are disjoint (`E-SESSION-NOT-INDEPENDENT`), and a second
  round of review or solve uses a session that did not see the first.
- Reviewer and blind solver: a model different from the model of every author session (the family may be the same, D-070). Since
  D-391 "every author" means the authors of the revisions after the last approved base (a revision an approved topic or entry test
  pins) that has an independent review and an independent blind solve on record (`ItemSessions#model_authors`); without such a
  base, every author of the item. The refusal and the read-time counting use the same function, so `Review::Gate` and
  `Approval::TopicGate` see the delta. Grader: Claude only (`E-PROVIDER-NOT-ALLOWED`). Reviewer and solver receive item
  text only; the grader reads the student's answers.
- The operator's exception (D-446, D-447): `same_model_windows` in `config/banco/providers.yml` names a model, its roles and a window of
  time; a session opened in it may review or solve a lesson or an exercise of its own model, and it counts (`Providers.counts?`).
  It is never a base, exam papers and free pages keep the rule, and the teacher's pages say that the model is the author's.
- `banco review open|submit REV`: `review open` also reads without a session (D-158); `banco.review/1` with the 11-point checklist. Refused:
  evidence that says nothing, repeated or under 4 words (`E-REVIEW-EMPTY`), a fail
  without a finding, a quote that is not an exact substring of the item text or of the
  instance it names (`E-QUOTE-NOT-FOUND`). The item text is item.json, the instances
  shown (every stored instance for the reviewer, D-133; the blind solver gets 8 of a generator item) and the programme lines the skill cites.
- `banco solve open|submit REV`: display-only instances; the server grades with the
  student's graders. A disagreement is a blocker finding `E-BLIND-SOLVE-MISMATCH`; a
  `dont_know` is a major one; a short answer is recorded and not graded.
- Findings are append-only. Their dispositions are decisions of the teacher
  (`dispose_finding`, M9b). `Review::Gate.approvable?(revision)`: validation passed, a
  review and a blind solve on the exact revision, every blocker and major finding
  disposed, none of them as `fix_requested`.
- Short answers: `banco submissions --pending --json` (grader session) and
  `banco grade propose ATTEMPT --file grade.json`: rubric points exactly once, integer
  scores, quotes that are exact substrings of the student's text after normalization
  (`E-QUOTE-NOT-FOUND`), no grader that authored the item (`E-GRADER-IS-AUTHOR`).
  A proposal counts only after a `confirm_grade` decision (M9a/b).

## Chrome and the harness

Agent code runs only in Chrome (firm rule 3). In production Chrome is the
`banco-chrome` sidecar: `BANCO_CHROME_HOST` is resolved to an IP before Ferrum
connects, one browser context per run is disposed in `ensure`, and a reaper disposes
the contexts that no live run owns. Test, development and CI launch a local Chrome
(`BROWSER_PATH`) with Ferrum's `ignore_default_browser_options` and curated flags
(never `--disable-web-security`). Every use goes through `ChromeRunner`'s shared
`flock` with three slots (`tmp/chrome.lock`, `tmp/chrome.lock.1`, `tmp/chrome.lock.2`, `ChromeRunner::SLOTS`, D-402 and D-408: three runs at once, a Chrome and a context for each, the reaper only when the other slots are free; the `chrome` queue has two threads and the item shots' queue `chrome_shots` one of its own); a dry run waits for it up to 25 s
(`BANCO_DRY_RUN_CHROME_WAIT`) and answers 409 `E-CHROME-BUSY` when it is still taken.

Chrome loads `/h/<run-token>/harness.html` from the harness listener (port 3200,
internal): a cookie-less page with a CSP that allows no connection, no image and no
frame, holding no token and no secret. `Math.random`, `Date`, `performance.now` and
`crypto` throw inside it. The run token is an HMAC bound to a stored revision or to
the staged files of a dry run, valid for 10 minutes. `BANCO_HARNESS_URL` says where
Chrome reaches the listener (`http://banco-harness:3200` in production).

## The render check of a lesson/2 revision (D-249, D-255, D-311)

A stored banco.lesson/2 revision is drawn in the server's Chrome by `RenderLessonRevisionJob` (queue `chrome`, priority 10:
item validation goes first). The harness listener serves `/h/<lrev-token>/lesson-render.html` (the student's CSS, importmap and
modules, the student's projection of the body, a CSP with no connection); `lesson/render_host.js` draws every card with every
"more", step and state shown and reports. `Validation::LessonRenderRunner` visits the viewports of `lesson2.render`
(390 x 844 and 1280 x 800 cream, 1280 dark for core cards; extra cards at 390 cream), and appends one `lesson_renders` row:
`passed`, `failed` (errors below) or `error` (Chrome did not answer; never a pass).

Each card is looked at in every state the student can reach (D-311): the card as drawn (the first exercise of «Prova tu» shown),
then `exN` (exercise N shown instead: the pager shows one at a time), `open` (every closed part of the card opened at once: a
closed `<details>`, «Mostra il testo» of a listening check; the glossary bubbles one at a time) and `exN-open`. Each state is
measured like the card and has its own 5 s; an error and a shot carry `state` (none for the card as drawn). The opened states of
a viewport run after its last picture (an opened part can make a short page scrollable, and the fixed bars of the next pictures were
then painted differently from run to run). Pictures: the card as drawn at every viewport (the cover, with the lesson's hero figure, too: card 0, D-335), another exercise at the first viewport
(the phone), and any further state where it found something. The oral is drawn with the student's form. Not drawn: solutions,
feedback and the oral's model answer (answers, from the server). A free page is its poster, never the page itself: the
harness listener serves `/page-posters/SHA` under the rule of the web listener (D-435).

| code | what |
|---|---|
| `E-LESSON-RENDER` | an exception, a formula KaTeX refuses, markup printed as text (`[[es:hablar]]`, `$a^3$`: a field drawn as plain text, D-310), a card that does not draw, a time budget (a floor of 90 s per revision plus 2 s for each shot already taken, at most 600 s: `LessonRenderRunner.budget_for`; 5 s per card and viewport; D-402 round 7). A render that fails on its time limits alone (every error is a `timeout:` finding, `LessonRender#timeout_only?`) is the server's limit, not a verdict: `RenderLessonRevisionJob` queues it again with a wait (5, then 10 minutes) until three such failures stand in a row, and `POST /api/v1/lesson-revisions/ID/render` (`banco lesson render REV --retry`, a content token, only when the latest render is timeout-only; `409 E-RETRY-REFUSED` otherwise) draws it again without a new revision. An item validation that timed out on its last attempt (`E-GEN-TIMEOUT` with `detail.server_limit`, `ItemValidation#timeout_only?`) is queued again the same way, and `POST /api/v1/work/revisions/ID/retry` (`banco work retry REV`) also re-queues a revision that has no verdict because its job was lost (no row and no queued job for `generator.stale_minutes`), "Stampa riassunto e schema" over one A4 page |
| `E-LESSON-OVERFLOW` | the page wider than the window, or something wider inside than its box (the box of a `code` block scrolls sideways on purpose and is not counted, D-329); also a formula that a box cuts off (a glyph or a coloured member tile outside the box that clips or scrolls it, the card or the window) and a coloured tile that does not hold its fraction (a lone equation is drawn with member tiles and scrolls sideways in its own box when it is wider than it) |
| `E-DIAGRAM-LAYOUT` | a layout that answered an error, two labels overlapping, a label outside its figure, a box's text crossing its border or a box's icon outside it or on its text |
| `E-DIAGRAM-SMALL-TEXT` | a diagram label under `min_text_px` (a guard: the layout never draws one) |

Screenshots are WebP, quality 80, stored by content in `storage/lesson_shots/<sha256>.webp`. `banco lesson status REV` shows the
result, `banco lesson shots REV --dir D` downloads the images, `/teacher/lesson-revisions/ID/shots` shows them to the teacher.
`bin/purge-lesson-shots` (weekly) deletes the files of renders older than 30 days whose revision is neither pinned by a topic
revision nor the latest of its lesson; the rows stay. `Approval::TopicGate` gains the reason "the lesson revision has no render
without errors" for lesson/2. A revision stored before the job existed: `bin/rails runner 'RenderLessonRevisionJob.perform_later(ID)'`.
Tests: `test/validation/lesson_render_runner_test.rb` (Chrome), `test/validation/lesson_render_states_test.rb` (Chrome: every exercise,
the closed parts, the glossary bubble, the mirror piece, the oral's form), `test/validation/lesson_render_timing_test.rb` (a large
timeline with a five-state zoom stays under the per-card seconds), `test/integration/lesson_render_test.rb`.

Time and the sidecar (D-293 follow-up). The result keeps `timings`: for each card and viewport the seconds of the page's own stepping
(`inspect`) and of the picture (`shot`), so a slow card is told apart from a slow Chrome. The picture is where the seconds go on a map
card: with the sidecar's `--use-gl=angle --use-angle=swiftshader` the compositor rasterizes through SwiftShader on the CPU, and the stroked
land paths of a map (two huge `vector-effect: non-scaling-stroke` paths) cost 25 to 48 s and 130 CPU seconds for one first picture
(1.2 s and 1 CPU second without GPU rasterization), while the rest of the machine's frames stall behind it; the next card then misses its
5 s. The history lesson (a map card, then a timeline card) timed out on card 2 for this reason, not because of the timeline. The sidecar
therefore runs with `--disable-gpu-rasterization` beside the two SwiftShader flags (WebGL stays available for free pages; the compositor
and the canvas are as before). A cold run of the whole history lesson: 34 s for four viewports with it, a timeout at the first card without.

The seconds outside the cards (D-335, item 23). The viewports of one render share one browser context, so only the first loads the page's files
(some hundred requests to the harness listener, whose Puma threads the API shares; the host page preloads no module it does not import); the
second and third take them from the cache. The host bounds what `ready` waits for (24 s in all, `?ready_ms=` for less) and names it in the error;
the result's `loads` has, per viewport, `open` (the page's load) and `ready` (the host's readiness), apart from the `timings` of the cards: a render
whose cards are fast and whose total is not is told by them.

## The shots of an item as the student sees it on a phone (D-336)

On demand, never part of a verdict. `POST /api/v1/item-revisions/ID/shots` (a content role; `banco item shots REV --dir DIR --wait`) enqueues
`RenderItemRevisionJob` once (queue `chrome_shots`, a thread and a slot of its own since D-408: it never waits behind the validations or the lesson renders; a `queued` request whose job is gone is answered with an `error` row by `ExpireLostItemRendersJob` every 15 minutes); `Validation::ItemRenderRunner` opens the harness listener's
`/h/<irev-token>/item-render.html?n=N` (`HarnessController#item`, `items/render_host.js`) for each stored instance in one browser
context at 390 x 844, cream, device scale 1, and takes a WebP of the whole page (never under 844 px tall). The page is the student's own: the same CSS, importmap,
templates, MathLive, KaTeX and figures (`Items::Figures`), inside the practice page's card (a `practice_item`) or the sitting's, unanswered, with what
`Diagnosis::ItemPresenter` tells the browser and nothing else (no key, error value, hint or solution). A writing task (a `short_answer` with a range of words, or of lines for a program) is pictured as «Scrivi tu» draws it (D-410, D-445): the text it is about when it has one, the task once with its answer format and the range, an empty box and «Consegna», no «Non lo so», no «Come si risponde». Choices, matching rows and ordering steps are
shuffled with the fixed seed `item-shots|REVISION|N`; each shot's metadata says the `seed` and the `shown_order` (stored ids in the order
drawn), so a number in the picture maps to the stored id. The host measures each instance and the runner records its findings (all aids, never a
gate): `E-ITEM-OVERFLOW` (the page wider than the window, something wider than its box, a long formula that scrolls sideways) and `E-ITEM-RENDER` (an exception or
console error, a KaTeX error, markup printed as text, a figure that did not draw, a timeout). Numbers: the `item_render` block of
`validation_rules.yml` (300 s per revision, 12 s per instance, 40 instances, 30 minutes before a lost request is asked again). The rows are
`item_renders` (append-only: `queued`, then `passed`, `failed` or `error`); the pictures live in the lesson shots' store
(`storage/lesson_shots/<sha256>.webp`) and `bin/purge-lesson-shots` removes those of an old, unpinned, superseded item revision too. `banco review open` and
`banco solve open` request the shots and print `item_shots.fetch`; the briefs `review` (4) and `solve` (3) say to look at them first. Tests:
`test/validation/item_render_runner_test.rb` (Chrome), `test/integration/item_shots_api_test.rb`.

## Tests

`bin/rails test test/validation/` (every `E-` and `W-` code has a fixture in
`code_fixtures_test.rb`; the good fixture passes with 24 instances),
`bin/rails test test/validation/cli_fixtures_test.rb` (the compiled CLI against the
API listener), `node --test 'lib/harness/test/*.test.mjs'`. Chrome tests skip when
`BROWSER_PATH` is not set. `contract/examples/` is written by the integration tests
with `UPDATE_CONTRACT=1`; CI runs them and fails on a dirty diff.

Generator `tests` (D-078, D-080): `must_accept`, `must_reject` and `blank` run on the first stored instance, which is the first clean seed (seed 1 unless seed 1 throws or is rejected; `banco work submit --dry-run` lists the instances); keep `must_accept` empty when the key changes with the seed. E-ACCEPTS-RANDOM ignores a random expression that equals the key in value. A listed instance may carry its own `tests` (`must_accept`, `must_reject`, D-085) for its own `accept`; an instance may also carry `accept` (D-081, normalized_text) for variants that depend on the seed, e.g. `didn't go` / `did not go`; skill-graph `*_it` texts get `W-GRAPH-READABILITY` when an item would fail E-READ.

## The author answers the findings (D-220)

After a review or a blind-solve round the author answers every blocker and major finding with `banco findings respond ID --file response.json`: `item_right` with a short proof, or `fixed` with the later revision that fixes it. `banco findings list --subject S --open` lists what is left. The teacher reads the key, the solver's raw answer and the author's note on the skill screen, then decides. A response never disposes of a finding.

The findings of a lesson review are answered the same way (D-313): their id is `L<review>-<n>`, the stance `lesson_right` or `fixed` (a later revision of the same lesson), and `banco findings list` shows them with `kind: lesson` (`--kind`, `--lesson KEY`, `--topic KEY`). See `docs/course.md`.

## The third reviewer (D-222)

An `arbiter` session reads a finding with the item, its instances and the author's response, and records who is right with `banco findings assess ID --file assessment.json`: `author_right`, `finding_right` or `unclear`, plus a plain Italian note. One model gives the opinion: claude-opus-5-5 (D-316 dropped the second opinion of claude-haiku-4-5-20251001, which the lead's agents could not run; past second opinions stay in the ledger as history and never change a state). The arbiter holds no other role on the item (`E-SESSION-NOT-INDEPENDENT`) and runs on another model than the session that raised the finding (`E-PROVIDER-NOT-ALLOWED`); nothing is said about the author's model. `banco findings list` shows the assessments of a finding only to a valid session of the token that is not an arbiter still to assess it; anyone else (no session, another token's session, an arbiter that has not assessed it) gets a count. The opinion cannot be filled when the session that raised the finding ran on the arbiter's model, read with the true models of D-316 (`E-PROVIDER-NOT-ALLOWED`): the finding stays open, the card says so in one line, and the teacher decides without it. An opinion given by a session whose true model equals the raiser's true model, because a correction moved either, does not count and shows as history (`different_model_from_raiser`, derived at read time; a minor finding it had closed goes back to the teacher). "Segui il parere" (one finding or many) re-checks on the server that the finding is undecided, the opinion is still clear with the same verdict and the revision is still current or pinned.

The effective opinion is the latest counting assessment of the first model (`FindingOpinion`): none, clear (`author_right` or `finding_right`) or unclear. For blocker and major findings the teacher follows a clear opinion with one click, one finding or all of them; each is a normal `dispose_finding` decision. A minor finding is decided by the opinion alone (D-239, the operator's "Opus decides minors"): `author_right` closes it, `finding_right` marks it to fix, `unclear` or no opinion leaves it open; an old second opinion stays on the card as history ("secondo parere, non più richiesto (D-316)"). This is a derived state, never a decision row; a teacher decision wins. Assessments are not read by `Review::Gate` or `Approval::BlueprintGate`.


## The bilingual courses (D-402)

A revision of `english` or `spanish` with `bilingual: true` writes every student text twice: the language it teaches under `<base>_en|_es`, its Italian under `<base>_it`
(an option's `text`, `final`, a table's `header`/`rows` and `quote.text` keep the target text and take `<key>_it`). `Validation::Bilingual` is the one checker; the item and
lesson checks run on two layers, the target layer (the target text under its legacy key, so every pre-D-402 check reads it unchanged, findings mapped back to `stem_en`) and the
Italian layer (leak scans: E-SOLUTION-IN-DISPLAY, E-SUPPORT-LEAK, E-HINT-KEY, W-HINT-OPTION, W-STEPS-METHOD, in the finding's message «in the Italian translation»).

- **Codes:** E-LANG-BILINGUAL-REQUIRED / -FLAG, E-LANG-PAIR-MISSING / -ORPHAN / -SHAPE / -CONFLICT (a warning, W-LANG-PAIR-CONFLICT, for a label of three words or fewer), E-LANG-TRANSLATION-LANG / -COPY, E-LESSON-LANG (Italian in a `_en` text),
  W-LANG-SPAN-REDUNDANT, W-LANG-LEVEL (now on items too), W-TOPIC-LANG-MIXED (a warning only), W-LANG-FRAME-BLANK. `lang.bilingual_required` is empty until the cut-over.
- **W-LANG-FRAME-BLANK:** a bilingual typed-answer instance whose shown stems hold a second line with `___` that `Grading::Frame` does not read as the instruction
  («in place of ___», «en lugar de ___», «al posto di ___») switches the whole-sentence acceptance off; two gaps in one line are not a second line.
- **Lints:** the Italian lint now reaches `passage_it` of a bilingual item; in a legacy english or spanish item `passage_it` and `model_answer_it` stay target text and are skipped.
  The target lint (12-word sentences, 60-word stem, W-LANG-LEVEL with `config/banco/lexicon/{en,es}_names.txt` and `teaches_en|_es` on an item) runs on every `_en|_es` text.
- **A reading text per instance:** an instance may carry its own passage in `display` (`passage_it` legacy, `passage_<lang>` + `passage_it` bilingual), which overrides the item's;
  three to five questions on each text. It is linted, paired and checked like any text; it is read for the key apart from the display's other strings (a comprehension key may be a
  word of its text; a long key option, 20 characters or more, stated word for word is E-SOLUTION-IN-DISPLAY, in both layers); a sub item of a testlet has none (E-GEN-SCHEMA). Two
  instances on different passages are not alike (W-INSTANCES-ALIKE). Pool rules are unchanged. The blind solver never gets the Italian of a passage, the item's or the instance's.
- **Stored hints:** a bilingual instance stores its effective hints as `{hints_en|hints_es: [...], hints_it: [...]}`; a legacy item keeps an Italian array.
- **Review:** `Review::Checklist::TRANSLATION_POINTS` are ids 14 and 15 for a bilingual item (positions 12 and 13 accept either id); a bilingual lesson review has 13 points
  (`Review::LessonChecklist`, `lesson_review.json`, `briefs/lesson-review.md`). Findings: `translation_fidelity`, `translation_leak`.
- **Lessons:** the budgets count the target text, Gulpease runs on the Italian; the render check adds the states `tr` and `exN-tr` (the cover too) and the findings
  «translation missing», «translation empty», «translation overflow» (all E-LESSON-RENDER). A target text outside a translation unit means the author left a field unpaired.
