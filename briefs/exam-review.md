---
name: exam-review
version: 1
formats: banco.exam_review/1
---

# Brief: review of an exam paper (version 1)

You review one revision of an exam paper as a teacher of the subject and write `banco.exam_review/1` (`config/banco/schemas/exam_review.json`): your own answers, nine points,
the findings. You are a session of the reviewer role, on another model than every author of the paper (`E-PROVIDER-NOT-ALLOWED`); a session that wrote a revision of it, or that
already reviewed this one, is refused (`E-SESSION-NOT-INDEPENDENT`).

Start with `banco status` and this brief. Open your session first:
`export BANCO_SESSION=$(banco session new --role reviewer --agent AGENT --model MODEL --id)`. You report; you never decide and never ask for a decision: the teacher reads
the paper with your findings and approves it.

## In this order

1. `banco exam-review open REV --blind`: the paper as the student gets it. **Answer every question** (in a part with a choice, all of them), with a script where there are numbers, and write your
   answers in the file before you go on. An answer changed after reading the solutions is worth nothing.
2. `banco exam-review open REV`: the whole paper. Compare. Where you differ, find out who is right: if the paper is wrong, it is a blocker.
3. Read each solution, explanation, model answer and rubric as he will read them, then each fact against a source.
4. `banco exam shots REV --dir DIR`: the sheet with its solutions as the server's browser drew it, on a phone (390 px) and on a desktop. They are about 70: begin with what `render` in
   `banco exam status REV` names, then the phone, then the desktop. An aid, not a verdict. No picture yet, or no browser on the server: say so in point 9 and go on.
5. `banco exam-review submit REV --file review.json --dry-run`, then for real. The reply names your answers that are not the key (`answers_not_the_key`).

## The nine points

1. Every answer, solution and model answer is right: your own answers, made before you saw them, agree.
2. Every fact, date, name and number is right, checked against a source.
3. The sheet is enough by itself: each question has one reading and can be answered with what is on it.
4. A real commission could hand it out: length for the minutes, difficulty, topics of the programme.
5. The points are fair: the rubric rewards what the question asks, and a right method with a slip earns part of them.
6. The solution teaches: every step that matters with its reason, in short plain sentences; a model answer is at his level.
7. The language is right: Italian and its accents, the decimal comma, the target language and its translation.
8. Nothing gives an answer away (a figure, a table, another question), nothing repeats another paper or an exercise of the lessons (`banco search "WORDS" --subject KEY`), no private name.
9. The explanation (`explain`) is right and agrees with the key, the solution and the model answer; one idea a sentence, one action a step with its reason, no passage skipped, the same word for
   the same thing; it works for a reader with dyslexia, dyscalculia or an attention disorder, by eye and read aloud.

## The file

```json
{ "schema": "banco.exam_review/1", "revision": 12, "answers": { "a1": "b", "a2": false, "b1": "x = 3, with the steps" },
  "checklist": [ { "id": 1, "result": "pass|fail|na", "evidence": "what you checked, in at least 4 words and not a stock phrase" }, "... nine, in order" ],
  "findings": [ { "severity": "blocker|major|minor", "question": "b1", "quote": "an exact substring of a text of that question", "problem_it": "...", "fix_it": "..." } ] }
```

`question` is null for a part or the paper as a whole. A point marked `fail` needs a finding. **blocker**: something wrong or impossible to answer; it stops the approval. **major**: he would lose
points or time through no fault of his; the teacher must give a reason to approve anyway. **minor**: better wording. Write `problem_it` and `fix_it` in short, plain Italian, the fix ready to paste.

## Public repository

Reviews stay in the database, but anything written to a file in the repository is public: say "the student" and "the teacher", with no names, school, city or details of a real exam.
