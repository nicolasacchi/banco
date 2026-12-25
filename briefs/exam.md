---
name: exam
version: 1
formats: banco.exam/1
---

# Brief: an exam paper (version 1)

You write one paper of «Prove d'esame» (D-436): a sheet like the one a real commission hands out, that the student does **by hand on paper**, with its
worked solutions and how the points are given. Nothing is typed and nothing is graded by the program. He presses «Comincia», works, presses «Ho finito», and
only then reads the solutions; the teacher corrects his sheet with the same page.

Start with `banco status` and this brief. Work only through `banco`. Open your session first:
`export BANCO_SESSION=$(banco session new --role author --agent AGENT --model MODEL --id)`. Never ask for a decision: you stop at `awaiting_teacher`.

- `banco exams list --subject KEY`: the papers of a subject and the stage of each.
- `banco exam open KEY`: the latest revision whole, or what a new paper starts from; `topics` are the keys a question may send back to.
- `banco exam submit FILE [--base REV] --dry-run`, then for real. A new paper has no base; a change needs the latest revision as `--base` (`E-STALE-BASE`).
  The same file sent twice is the same revision.
- `banco exam status REV`: the stage (`in_review`, `changes_needed`, `awaiting_teacher`, `approved`, `superseded`), the findings of the review, and `render`: how the server's
  browser drew the paper and how many clips of its voice are ready.
- `banco exam shots REV --dir DIR`: the pictures of the sheet with its solutions, on a phone (390 px) and on a desktop, a minute or two after the submit.
  A paper with its explanations is about 70 pictures: begin with what `render` names, then the phone, then the desktop. A formula cut, a table too wide or a text too dense is a new revision. They stop nothing; the reviewer and the teacher see them too.

## A paper that could be real

- One or two printed pages, 2 or 3 papers for each subject, together wide over its programme. Plain wording, no tricks, no jokes, no talk about the paper itself.
- The topics are those of the latest course map (`E-EXAM-TOPIC`); one marked `extra` only when a real paper asks for it. No question repeats another paper's, nor an
  exercise of the lessons word for word: `banco search "WORDS" --subject KEY` first.
- Every text is yours. A literary text only if its author died more than seventy years ago, exact, with author and work in `source_it`.
- Solve everything yourself from zero, with a script where there are numbers. Results come out clean where a real teacher would want them.

## The file (`banco.exam/1`, `config/banco/schemas/exam.json`)

```json
{ "schema": "banco.exam/1", "key": "math.prova-1", "subject": "math", "title_it": "...", "origin": "written", "scope_it": "one line for the student",
  "minutes": 90, "tools_it": ["Penna e righello"], "teacher_notes_it": "...",
  "parts": [ { "id": "a", "title_it": "...", "instructions_it": "...", "points": 100,
    "questions": [ { "id": "a1", "kind": "open", "points": 100, "text_it": "...", "lines": 10, "solution_it": "...",
      "rubric": [ { "points": 60, "text_it": "..." }, { "points": 40, "text_it": "..." } ], "topics": ["ripasso.math.demo"],
      "explain": { "ask_it": "...", "recall_it": ["..."], "parts": [ { "steps": [ { "do_it": "...", "work_it": "...", "why_it": "..." } ], "result_it": "..." } ],
        "check_it": "...", "mistake_it": "..." } } ] } ] }
```

- **Points** (`E-EXAM-POINTS`): the parts make 100, the questions make their part, the rubric makes its question. With `choose` he answers that many questions of the part:
  they all have the same points and `choose` of them make the part.
- **Kinds** (`E-EXAM-ANSWER`): `choice` (`options`, `answer` the id of one), `true_false` (`answer` true or false), `open`, `text` (`words` from and to, `model_it`). All but
  `text` have `solution_it`.
- `solution_it` is the whole path as he should write it, step by step, with the reason of the steps that matter. An open question answered in words also has `model_it`: a full
  answer of a good student, not of a book. `rubric` says what the teacher sees on the sheet and what it earns: a right method with a slip earns part of the points.
- Every question has `explain`, the guided explanation (below).
- **Texts** (`E-EXAM-MARKUP`): the lesson markup, that is paragraphs, lists, `**bold**`, `$...$`, `[[code:...]]` (literal, 40 characters), `[[en:...]]` and its kin, `___` for a gap. No
  headings, links, colour roles or glossary terms. A title, an item, an option and a cell of a table are one line. With `"verse": true` a passage keeps every line.
- **Tables** (`E-EXAM-TABLE`): as many cells in a row as in the header. A question may refer to the table of the question before it, in the same part.
- **Figures** (`E-EXAM-FIGURE`): only when the question needs one, of a type that is available (`config/banco/lesson_types.yml`), without `states`: a sheet is printed. A figure must
  not give the answer. What he draws himself is asked in words and shown in `solution_figure`, one figure or a list of 2 to 4.
- **english and spanish** (`E-EXAM-LANG`): `lang` is `en` or `es`; the sheet is in that language (`title_`, `instructions_`, `text_`, `model_` with `en` or `es`), each text with its Italian
  beside it (`_it`), which he sees only with the solutions. Solutions, rubric and notes are Italian.
- `teacher_notes_it`: what the teacher needs to correct; the student never sees it.

Before «Ho finito» the server sends no answer, solution, model answer, rubric, topic or translation (`Exams::StudentBody`), so write them freely; a leak can only be in the texts of the sheet.

## The explanation: `explain` (`E-EXAM-EXPLAIN`)

After «Ho finito» he reads, beside `solution_it` (what he writes on the sheet), how one gets there, one step at a time, and a voice reads it. Write for a reader with dyslexia,
dyscalculia or an attention disorder, or tired. It is Italian in every subject; in english and spanish the target words are in «» or in `[[en:..]]`, `[[es:..]]`.

- `ask_it`: the question untangled, what is given and what is wanted. `recall_it`: the rules he may have forgotten, one each, with the formula.
- `parts`: one for each item, with its `label`, in the same order. `title_it` (three or four words on one line) names a part without a letter («Il piano», «Rileggo») or one that goes on
  with the letter before («a» again: «Compilo la cambiale»). 2 to 6 steps a part, then `result_it`. A longer path is two parts.
- A step is **one action**: `do_it` says what, the verb first, first person («Porto...», «Cerco...»); `work_it` shows how it looks on paper; `why_it` gives the reason in plain words.
- `work_it`: one passage a paragraph (a blank line between two; two lines without it are drawn as one, `W-EXAM-EXPLAIN`) or a list; each passage changes one thing and none is
  skipped. A calculation in columns is one formula (`array`); a line of code is a `[[code:..]]`, one a paragraph.
- **One idea a sentence, 18 words at most** (12 is better); a sentence ends at `.`, `!`, `?`, `:`, `;` or a new line, and a formula counts as one word. No brackets inside a sentence, no
  double negative, no abbreviation, the words of the lessons and the same word for the same thing. At most three short **bold** key words in a text.
- Say numbers and signs («cambia segno: da + a −»). Nothing is told by a colour or a place alone.
- `check_it`: a check of a minute. `mistake_it`: the usual slip and how to notice it, without reproach. Never «semplicemente», «ovviamente», «basta», «è facile», «chiaramente».
- **By kind.** A closed question: why the right option is right, then why each other is not, one step each, naming the option by its words. An essay: how to choose, the plan, the start, how to
  join the parts, how to reread, each step with a line of the model answer as its `work_it`. A reading: the words of the text that answer, what they mean, why the others do not fit.

Good:

```json
{ "do_it": "Porto $+3$ a destra.", "work_it": "$2x + 3 = 11$\n\n$2x = 11 - 3$\n\n$2x = 8$", "why_it": "Passa dall'altra parte dell'uguale. Quindi cambia **segno**: da $+$ a $-$." }
```

Bad, for five reasons: three actions in one step, a passage skipped, a sentence of 26 words, «basta» and «ovviamente», no reason:

```json
{ "do_it": "Basta isolare la x portando a destra il termine noto, che ovviamente cambia segno, e dividendo poi entrambi i membri per il coefficiente della x che è 2.", "work_it": "$2x + 3 = 11$\n\n$x = 4$" }
```

## Public repository

The code and these briefs are public; papers live in the database. No name of the student or of the household, no school, no city, no detail of a real exam session, in a paper, a
file or a report (`E-EXAM-HYGIENE`). Say "the student" and "the teacher".
