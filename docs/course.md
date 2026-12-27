# The course: map, lessons, reviews, topics (Phase 1b, S1b)

What the content agent does between a programme and a topic the teacher approves. Formats are in
`config/banco/schemas/` (`course`, `lesson`, `lesson_review`, `topic`), the numbers in
`config/banco/validation_rules.yml` (`course`, `lesson`, `practice`), the codes in
`config/banco/error_codes.yml`, the decisions in `docs/decisions.md` (D-223 to D-235). Everything here
is generic: no student, no programme text.

## The cycle

```
banco course open|submit --subject KEY [FILE] [--dry-run]    the map: seconda skills and ordered topics
banco lessons list --subject KEY
banco lesson open KEY [--dir DIR]       writes DIR/lesson.md and DIR/.base
banco lesson submit DIR [--base N] [--dry-run]     key from the front matter; --dry-run stores nothing
banco lesson status REV
banco lesson render REV --retry            draws a lesson/2 revision's render again without a new revision: only when the latest render failed on the server's time limits alone (`lesson status` says `timeout_only`, D-402)
banco lesson shots REV --dir DIR         downloads the render check's screenshots of a lesson/2 revision (one WebP per card and viewport, one more per further exercise of «Prova tu», D-311)
banco item shots REV [--dir DIR] [--wait]   the 390 px pictures of every instance of an item revision as the student sees it (D-336); review open and solve open request them
banco lesson-review open REV            (reviewer session) the lesson, programme lines, skills, 8 points
banco lesson-review submit REV --file review.json [--dry-run]     the answer names each finding L<review>-<n>
banco findings list --lesson KEY|--topic KEY [--open] [--all]       the lesson findings (D-313); --kind item|lesson on a subject
banco findings respond L<review>-<n> --file response.json [--dry-run]    (author session) lesson_right or fixed
banco work ...                          practice items go through the item pipeline (kind practice_item)
banco topic open|submit KEY [FILE] [--dry-run]       pins "latest" resolved to integers (echoed as stored)
banco topics list --subject KEY         stage of every topic of the map
banco practice progress --subject KEY [--student KEY]
```

No command approves, releases or sends back: the teacher does, in the browser. The agent stops at
`awaiting_teacher`.

## Lessons

`lesson.md` is a front matter (YAML, `safe_load`) and eight `## ` sections in a fixed order. The server
parses it into the `banco.lesson/1` body (`Lessons::Parser`). Markup v2 (`Lessons::Markup`, mirrored by
`app/javascript/items/markup_parser.js` with `{ lists: "v2" }`): paragraphs, `**bold**`, `$latex$`, numbered
and `- ` lists, one nested level; math always between dollar signs (a bare `^`, `_` or backslash is refused).
Lint: word count, bold ratio, sentence length, banned phrases, exercises count, finals, page numbers, the kind's
scope and refs (`Validation::LessonChecks`). One review per revision by another session and another model;
a new revision needs its own review.

The findings of a lesson review stay inline in the review row (`lesson_reviews.findings_json`); the n-th one of
review R is `L<R>-<n>` (`LessonFindings`, D-313). `banco findings list` shows them after the items' findings
(`kind: lesson`, the lesson, the revision, `current`, `pinned` by the latest topic revision, the card and block or
the section and exercise, the text, the teacher's `decision` on the lesson: `sent_back` or `topic_approved`, and
the author's latest `response`); `--open` keeps those with no decision and no response on the current or pinned
revision. The author answers with `banco findings respond ID` (`lesson_right` with a short proof, or `fixed` with a
later revision of the same lesson; table `lesson_finding_responses`, append-only), under the rules of D-220: an
author session that did not review the lesson, a readable note of at most 700 characters. The answer is shown to
the teacher on the topic page (the review's line in step 1, the lesson box's list by card, each finding in step 3)
and never decides: the teacher approves the topic (with a reason for a blocker or major) or sends the lesson back.

## Topic stages (`banco topics list`)

| Stage | Meaning |
|---|---|
| `missing` | the map has the topic, nobody has submitted a topic revision |
| `in_review` | a mechanical reason holds (`gate_reasons`): skills differ from the map, a stale pin, the lesson has no review, something is sent back, an item lacks validation, review or blind solve |
| `awaiting_teacher` | no reason; the teacher reads and approves |
| `approved` | the latest `approve_topic` names the latest revision |
| `approved_newer_pending` | an older revision is approved, the latest is not |

`banco status` carries the same counts in each subject's `course` block, with `line_it` for people.

## The teacher's side (S4, D-236)

The agent stops at `awaiting_teacher`. The teacher reads and decides in the browser:

- `/teacher/subjects/:key/course`: the path of the subject (D-241): the topics in order as numbered steps with one badge, what is missing, counts and progress, the primary button "Rivedi e approva", the filter `?only=ready`, the release, the new skills with the programme text.
- `/teacher/subjects/:key/topics/:topic`: a guided review in four steps with a progress bar (D-241): the lesson as the student sees it with its review, one card per exercise (four instances drawn by the student's templates, hints, messages, solution, review), the findings with the third reviewer's opinions, and the approval with its checklist, "Rimanda all'autore" and the next topic.
- `/teacher/subjects/:key/practice?student=KEY` and `/practice/skills/:skill`: the student's states, counts, typical errors, the skills whose exercises the student has all seen (D-348), questions, and every try of a skill.

Decisions (POST, web listener, teacher only): `approve_topic` (`confirm_seen=1`, and `lesson_findings_reason_it` when a lesson review that the gate weighs, the latest that counts or the latest of all, has a blocker or major finding, D-438), `send_back_lesson` (`reason_code`, `comment_it`), `release_course` (`open=1|0`). The gate is `Approval::TopicGate`; its reasons are worded in Italian by `Teacher::Wording`.

## Topics outside the programme (D-324)

A topic of kind `extra` (key `extra.SUBJECT.slug`) is something the official programme (`course.extra_source`,
`ufficiale-2026-27`, imported with `bin/rails banco:syllabus:import SOURCE=ufficiale-2026-27 FILE=-`) gives as already
done and the current year's programme (`seconda-2025-26`) does not have; it is optional.

- Map: a course skill cites `taught_in` on the seconda source or on the official one; a skill whose only `taught_in`
  refs are on the official one is held only by an extra topic (`E-COURSE-EXTRA-SKILL`). An extra topic may also hold
  graph skills that no other topic holds. Citations are checked as any other (exact fragment of a citable line).
- Lesson: `kind: extra`, `scope: extra`, a `taught_in` ref on the official programme (`E-LESSON-REFS`); a short recap.
- Topic: `E-TOPIC-POOL` asks per skill 10 distinct instances, 6 hard to guess and one level 1 item
  (`practice.extra_topic_*`); the rest of the gate is unchanged.
- Student: Materia lists them after the programme's topics under «Fuori programma (facoltativo)», each with a
  «Fuori programma» badge (`Course::StudentView#extra_topics`). Oggi never suggests nor resumes them, the counts of
  Materie and Materia leave them out, and their skills are never named as "senza argomento"; their practice runs
  when the student opens the topic and is graded and recorded like any other.
- Teacher: the course path lists them in their own section «Fuori programma» (`Teacher::CourseReview#extra_steps`),
  the topic page shows the badge; approval and release are the same as for any topic.


## Writing tasks: a text of his own, or a program, corrected by the teacher (D-407, D-445)

A topic may pin **writing tasks** (`writing` in `banco.topic/1`, 1 to 3 pins of the form `{"item": KEY, "revision": N|"latest"}`, stored with integer revisions): the student
writes a text of his own (an Italian narrative or argumentative text, a Spanish biography, an English description or message) and the teacher corrects it. The guided writing
exercises (pieces to order and complete) are as they were; a task is **not an exercise**.

- Item: a `short_answer` of the topic's subject with `words_min` and `words_max` (the range shown to the student, both or neither, 1 to 600; `E-WRITING-RANGE` when the first is
  over the second), or `lines_min` and `lines_max` (1 to 60) when the task asks for a **program** (D-445): exactly one of the two pairs makes a writing task (`Writings::Length`). And `teacher_notes_it` (what the teacher looks at; never served to the student, never translated). The task text is `prompt.stem_it` (`stem_en|es` beside it for
  english and spanish); `passage_it` (or the pair) is a text the task is about, drawn above it. The rubric the schema asks of a short answer stands beside the notes. `E-TOPIC-WRITING` (the pin is not such an item, twice, or also an exercise), a blueprint never
  pins one (`E-BLUEPRINT-WRITING-ITEM`). Independent review and blind solve as for any pinned item (the approval gate reads `TopicRevision#pinned_item_revision_ids`).
- Never in the practice: no serve, no try, no skill state, no part of the topic's completion; `practice/7` and the rules version are unchanged.
- Student: on the topic page after the exercises, «Scrivi tu» (`topics/_writing`, `writing_controller.js`): the task, drawn with the items' markup (a blank line is a paragraph, a numbered list needs a blank line before it; D-410), the item's `answer_format_*` under it as a plain line (the target language with its Italian behind the translation toggle for english and spanish), the range of words or lines, a box with a live count, a draft kept in
  localStorage, «Consegna» (`POST /topics/:topic/writings`, 1 to 4000 characters, idempotent on `client_writing_id`). Then «Consegnato. Lo corregge il docente.» and the text
  read-only; when corrected, the correction under the text and «Scrivi una nuova versione» (a new row; a new text waits for the correction of the last). Oggi says «Il docente ha
  corretto un tuo testo» until he opens the topic page (the app event `writing_correction_seen`). The teacher's preview writes only the preview student.
- A program (D-445): the box and the text after it are in letters of one width, with every space as he typed it; the browser corrects nothing, Enter keeps the indentation of the line above, Tab moves the
  focus. Empty lines do not count. The Italian of a passage in another language is on his page only after he has sent his text.
- Teacher: «Testi da correggere» (`/teacher/writings`): pending first, then corrected, each with the task, the notes, the text and the form «Correzione»; the decision `correct_writing`
  (browser and console, never the API: `DecisionRecorder::Api::KINDS` does not list it). The topic page lists the tasks in «Testi da scrivere». A bot reads with
  `GET /api/v1/writings` and `banco writings list|show` (`bot_read` and `teacher` tokens).
- Data: the append-only `writing_submissions` (a student's own words: never indexed by search, in «Scarica i miei dati»).

## Exam papers: «Prove d'esame» (D-436)

Each subject has 2 or 3 papers (`SUBJECT.prova-N`, `banco.exam/1`) that the student does by hand on paper. A paper is its own content unit, not part of a topic nor of the course map; it
names topics of the map only as places to go back to.

1. The author: `banco exam open KEY`, `banco exam submit FILE --dry-run`, then for real (`Validation::ExamChecks`, all at once). Every question has its guided explanation (`explain`, D-437). A new
   revision is then drawn in the server's Chrome (`RenderExamRevisionJob`): pictures for the reviewer and the teacher (`banco exam shots REV`), and the sentences of «Ascolta», from which
   `SpeakExamRevisionJob` makes the clips (`docs/tts.md`). No gate reads this.
2. The reviewer, on another model: `banco exam-review open REV --blind`, answers everything, `banco exam-review open REV`, looks at the pictures, `banco exam-review submit REV --file review.json`.
3. `awaiting_teacher`: the teacher reads the paper with its solutions at `/teacher/exams/:key` and approves the revision (`approve_exam`, `Exams::Gate`: the latest revision, a review that
   counts, no blocker, a reason for a major, the page opened). At the console: `bin/rails banco:decide KIND=approve_exam TEACHER=<login> REVISION=N ATTEST_IT="..." CONFIRM=1`.
4. The student: `/exams/:key`, «Comincia», «Ho finito», then the solutions (`Exams::Progress`, two app events). He keeps the approved revision until a newer one is approved, and the one he
   started with from then on. `Exams::StudentBody.paper` is what he is told before the end. Nothing counts: no skill state, no completion. He reaches them from the menu and `/exams`, Oggi («Puoi anche»), his subject's page and the search (D-440).

## Lesson format 2 (rich lessons, D-244..D-251)

A lesson revision is `banco.lesson/1` (eight sections, D-224) or `banco.lesson/2` (the `schema:` line of `lesson.md` says which; `banco brief show lesson`
is the format of 2, `lesson-v1` of 1). In 2 the lesson is parts and cards (`## Titolo {idea|example|mistakes|try|summary [extra] [icon=] [id=] [tone=] [short="Nome"]}`)
of typed blocks (`::: diagram balance`, `::: check choice`, `::: example`, ...); a visual on every idea card, 2 to 8 checks answered in the page, a summary
with a schema; colours are roles of the subject's palette and icons are ours (`config/banco/lesson_palette.yml`, `icons.yml`). The numbers are the
`lesson2:` block of `config/banco/validation_rules.yml` (rules version 8). `banco lesson open KEY --schema 2` writes a converted draft of a lesson/1
revision. The review of a lesson/2 has 11 points and findings by card (`brief lesson-review`). Worked examples: `test/fixtures/lesson2/demo.md` and
`demo-italian.md`. What the page and the checks do is built in tracks R1 to R4 of the rich-lessons plan. R1 (D-252) is the Ruby side: `lesson submit` parses and checks a lesson/2
(`Validation::Lesson2Checks`, one finding per fault with its line), `lesson open KEY --schema 2` answers the draft converted from a lesson/1
(`Lessons::Convert1to2`: the old text in cards, no goals, no visual, no check, no schema: those are the author's to-do list), and the page is told only
what `Lessons::StudentBody` serves; an inline check is graded by `Lessons::Checks.grade` (the shared graders) and never counts for a skill state.
