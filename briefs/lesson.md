---
name: lesson
version: 19
formats: banco.lesson/2
---

# Brief: lessons (version 6, `banco.lesson/2`)

You write one topic of the course for one student: a lesson made of short cards, one idea each, with
a picture or a diagram on every idea, small questions to answer on the page, worked examples that
open one step at a time, and a summary with a schema. Keep the language plain: every
line you write must be easy to read, and no card is a wall of text. Kinds: `ripasso` (a topic of the
previous year that the current year needs), `ponte` (a prerequisite the previous year did not teach),
`lezione` (content of the current year), `extra` (outside the programme, D-324: a topic the official
programme gives as already done that the current year's programme does not have;
it stays optional). A lesson is a Markdown file, `lesson.md`; the server parses
it into the data format `banco.lesson/2` (`config/banco/schemas/lesson.json`) and draws it with its
own templates. You write data and text, never HTML or code: the student's browser shows what our
templates draw from your data. The cover (title, picture, goals, the list of cards, the buttons) is
ours: you do not write it.

**Who reads (D-437).** Every text also works for a reader with dyslexia, dyscalculia or an attention disorder: one idea a sentence, one action a step, the reason
beside it, the same word for the same thing, room around, nothing told by a colour or a place alone, everything readable by a voice, one thing at a time.

Start with `banco status` and this brief. Work only through `banco`. Never ask for a decision: the
teacher approves the topic in the browser, you stop at `awaiting_teacher`. The old format
(`banco.lesson/1`, eight sections) is in `banco brief show lesson-v1`; write new lessons in this one.

Before you write, search what exists: `banco search "WORDS" --subject KEY` finds lessons by card, glossary terms, items, skills and findings, drafts included; a near duplicate of something that exists is a finding, so write something new or say why yours differs. To cite a reference text, find the article with `banco search "WORDS" --kind reference_article` and copy the quote from `banco reference show --key KEY`. When you have written an item or a lesson card, run `banco search --like KEY` on it (a key, or a ref such as `item:KEY`; a whole lesson is `lesson:KEY`, its card N `lesson_card:KEY#N`) to find near-duplicates, other instances of the same item included. What you submitted a few minutes ago may not have its vectors yet: the answer then says so (`waiting`, `note`); run it again later.

## The file

`lesson.md`: UTF-8, LF, at most 96 KB (`E-LESSON-SIZE`). A front matter between two `---` lines
(YAML, no aliases, no custom tags), then parts and cards. Write LaTeX in single quotes in YAML
(`'x = \frac{5}{2}'`) or in block scalars (`|-`).

```markdown
---
schema: banco.lesson/2
key: ripasso.math.demo-equations
kind: ripasso
subject: math
title_it: "Equazioni di primo grado: risolvere e verificare"
goals_it:
  - "**Risolvere** un'equazione di primo grado intera"
  - "**Verificare** il risultato nell'equazione di partenza"
skills: [math.demo-equation]
uses: [math.demo-signed-numbers]
refs:
  - {source: seconda-2025-26, line: 12, fragment: "equazioni di primo grado numeriche", role: needed_by}
  - {source: prima-2025-26, line: 7, fragment: "equazioni di primo grado", role: taught_in}
scope: studied
minutes: 30
calculator: false
why_it: "Molti argomenti di quest'anno finiscono con un'equazione come $ax = b$. Se la sai risolvere, il resto è più semplice."
hero:
  type: balance
  alt_it: "Bilancia in equilibrio: a sinistra due scatole x e un peso da 1, a destra sette pesi da 1."
  left: {x: 2, units: 1}
  right: {units: 7}
  x_value: '3'
---

# Per cominciare

## Un'equazione è una bilancia {idea icon=scale id=bilancia}

I due membri sono i due piatti. Una **soluzione** è il numero che tiene i piatti in equilibrio.

::: diagram balance
alt_it: "Bilancia: a sinistra due scatole x e tre pesi da 1, a destra sette pesi da 1."
left: {x: 2, units: 3}
right: {units: 7}
x_value: '2'
:::
```

A worked lesson is public: the demo `test/fixtures/lesson2/demo.md` (math, 10 core cards and 2 extra)
and `test/fixtures/lesson2/demo-italian.md` (italian). Read them before writing.

Front matter fields:

- `key`, `kind`, `subject`, `skills`, `uses`, `refs`, `scope`, `minutes`, `calculator`: exactly as in
  version 1 (`E-LESSON-PARSE`, `E-SKILL-UNKNOWN`, `E-LESSON-REFS`). The fragment of a ref is an exact
  substring of the imported line: take it from `banco syllabus lines`, never from memory.
- An `extra` lesson (key `extra.SUBJECT.slug`): `kind: extra`, `scope: extra`, at least one `taught_in` ref on
  the official programme (`ufficiale-2026-27`); no ref on the current year's programme is needed. Write a short
  recap: the core ideas, near the smallest number of cards and checks the rules allow, no extra cards. Its
  exercises are optional for the student: they are graded as usual but never suggested by Oggi.
- `goals_it`: 1 to 3 lines of at most 12 words, each starting with a verb in bold.
- `why_it`: 2 to 4 sentences (`W-LESSON-WHY`): which later topic this lesson serves, said simply.
  It is shown on the cover under "Vuoi saperne di più?". There is no "why" card.
- `hero` (optional): one diagram, in the same fields as a `diagram` block, drawn large on the cover.
- `book_it` (optional, at most 30 words): what textbooks call the topic. The line "Pagine del libro: le
  indica il docente." is printed by our template. Never a page, chapter or exercise number.
- There is no `finals_it`: the final of an exercise lives in its `try` entry.

## Parts and cards

A level-1 heading (`# Titolo`) at the top level starts a **part** (optional: none, or 2 to 6, each with
at least 2 cards; `E-LESSON-PARTS`). A level-2 heading starts a **card** and ends with a tag in braces:

```
## Titolo della scheda {ROLE [extra] [icon=NAME] [id=SLUG] [tone=ROLE_NAME]}
```

- `ROLE`: `idea`, `example`, `mistakes`, `try` or `summary`. `extra` marks a depth card. `icon=NAME`: one of
  our icons (below); the default comes from the role. `id=SLUG` (`[a-z0-9-]`, at most 32): only when
  another card links to this one. `tone=ROLE_NAME`: a colour role whose colour takes the card's header.
- Each token at most once, the role first. A `## ` line at the top level without a valid tag, text
  before the first card, a `{` or `}` in a title outside `$...$`, a repeated card id: `E-LESSON-CARD`
  with the line. A `## ` or `# ` line inside a directive (for example in a YAML block scalar) is text, never
  a card.
- Core cards: 6 to 14 (`E-LESSON-CARDS`). Order: `idea` and `example` cards in any order, the first `idea`
  before the first `example`, then exactly one `mistakes`, exactly one `try`, exactly one `summary` (the last
  core card). Extra cards (`idea` or `example`, 0 to 4) come after the summary, outside the parts.
- Counts by role: 1 to 9 `idea` cards and 1 to 3 `example` cards (`E-LESSON-CARDS`; a topic that needs more ideas is two topics, or its depth goes to `extra` cards),
  and 1 to 6 blocks on every card (`E-CARD-BLOCKS`: a picture, its text, a callout, a check and a `more` already make five); the `mistakes` card takes up to 8 blocks, as many as its 3 to 8 `mistake` blocks (D-413: the render check draws eight at 390 px).
- **One idea per card.** The title says the idea as a sentence ("Togli lo stesso peso dai due piatti", not
  "Primo principio"). The core path is complete without `more` blocks and extra cards.
- **A visual on every `idea` card** (`E-CARD-NO-VISUAL`): a `diagram`, a `schema`, a `procedure`, or a `cases`
  block with a diagram in at least one case. A formula, a table, a callout or text is not a visual. When no
  diagram type draws the idea truthfully, fold the idea into an `example` card or draw a `flow`: never draw
  something false. An `example` card needs an `example` block, a `mistakes` card 3 to 8 `mistake` blocks, a
  `try` card one `try` block, the `summary` card one `summary` and one `schema` (`E-LESSON-MAP`).
- A card with exactly one text block and one figure (`diagram` or `schema`) draws the figure first, at every width: write the
  text so that it reads after the picture (never "ecco qui sotto"). With any other mix of blocks the order is the order you wrote,
  except that a callout written before the first figure is drawn after it.

Limits (`config/banco/validation_rules.yml`, block `lesson2`):

- At most 500 words of core prose (`E-LESSON-WORDS`: text, callouts, summary, mistakes, the `why_it` of
  example steps, card titles; each `$...$` counts as one word), at most 90 words per core card and 40
  per callout (`E-CARD-WORDS`), 1 to 6 blocks per card (`E-CARD-BLOCKS`; 8 on the `mistakes` card). Depth (`more` blocks and extra
  cards) at most 1000 words, one `more` at most 150 (`E-LESSON-EXTRA-WORDS`).
  A `code` block is outside all of these counts: its program, typed lines, output, title and note are not prose.
- **The dry run prints the counts, always** (D-413): `banco lesson submit DIR --dry-run` answers with `words` (a refusal carries it too): `core` and `extra` with their `max`, and for every card its `words`, its `max` (90, core
  cards), its `title_words`, its `more` words and the `words` of each block that counts (a callout also shows its `max` of 40). Trim by the number, not by trial. **Exactly these fields count** (the target language of a bilingual
  lesson; `$...$` is one word): the card title; `text` and `callout` `text_it`; the `points_it` of a `summary`; `wrong_it`, `right_it` and `why_it` of a `mistake`; the `why_it` of each `example` step; the `text_it` of each
  `procedure` step; the `text_it`, `condition_it` and `example_it` of each case of a `cases` block (a `cases` block is prose: shorten its `text_it`, not only the paragraphs); the `note_it` of each `legend` role. **Never counted:**
  the checks (prompt, hints, errors, explanation), everything in «Prova tu» (the exercise text, its `why_it`, hints and solution: shortening it changes no count), an example's `problem_it`, `do_it` and `result_it`, a mistake's
  `group_it`, tables, diagram and schema labels, `source`, `dialogue`, `reveal` and `oral` blocks (they have the apparatus budget), the glossary and the front matter. A `more` block counts toward the extra depth only.
- 2 to 8 checks outside the `try` card, step blanks included, at most 3 blanks, at most 2 more in extra
  cards (`E-LESSON-CHECKS`); do not leave 3 idea or example cards in a row without a check
  (`W-LESSON-CHECKS-SPARSE`). On the `try` card at most 3 checks per exercise and 12 in all.
- At most 12 diagrams, schemas and procedures in core (a `cases` counts each diagram in it), 4 in extras, at most
  6 states in one diagram (`E-LESSON-VISUALS`). A `page` block is not counted: it has its own limit, and the still visual beside it is.
- Sentences of at most 25 words, bold spans of at most 4 words, bold at most 8% of the words of the running text (the `text` and `callout` blocks), no banned
  phrase, no page number (`E-READ`, `E-LESSON-BOLD`, `E-PHRASE`, `E-LESSON-PAGE`), Gulpease at least 50
  (`W-GULPEASE`). Address the student as "tu", kindly and neutrally, never "bravo/brava". No italics, no
  ALL-CAPS words (acronyms excepted), no emoji. Decimal comma. The same notation everywhere.
- Phrases never used: exam-gaming ("la risposta che cercano", "cosa scrivere") and self-certification
  ("è tutto verificato"). No personalisation and no data about the student.

## Blocks

Inside a card, plain paragraphs and lists are text (markup below). Everything else is a fenced block:

```
::: TYPE [ARG] ["Title"]
body
:::
```

A blank line is required before and after every fence. The body is markup for `callout` and `summary`, one
LaTeX formula or a YAML `lines:` list for `math`, YAML for every other type. Only `more` nests: it opens with
`:::: more "Title"`, closes with `::::`, and holds text, `callout`, `math`, `diagram`, `schema`, `table`,
`procedure`; never `check`, `try`, `cases` or another `more`. Unknown types, a block of a later release, an
unclosed fence, a YAML error, a body that fails its schema, a line that starts with three backticks:
`E-LESSON-BLOCK` with the line.

YAML traps: a double-quoted scalar that contains a backslash is refused (`"$a \neq 0$"` silently turns `\n` into a
newline): use single quotes or a block scalar. The words `yes`, `no`, `on`, `off`, `true`, `false` are not
text in YAML: write `"sì"`, `"no"` in quotes. Every `_it` value is markup (inline only), except `text_it`
of text, `more` and `try` solutions and the `result_it` of an example, which may hold lists.
When a script removes a `tag:` line that opens a YAML list item, keep the `- ` marker.

Release 1 blocks (the fields are in the schema; `banco lesson submit --dry-run` tells you what is wrong):

| Block | What it is | Fields |
|---|---|---|
| text | paragraphs and lists | markup |
| `callout tip\|warning\|remember\|rule ["Titolo"]` | a box with an icon and a fixed label; a title is a line of its own under the label (never «Consiglio: Titolo») | markup, 40 words |
| `math` | a formula, large | one LaTeX formula, no quotes needed (one matching pair of quotes around it is dropped, D-310), or `lines: [{tex, note_it?}]` (2 to 4: a chain of transformations; mark what changes with `\role{highlight}{...}`). The `note_it` of a line is drawn between it and the next line and says how to get there (\"togli 3 da tutti e due\" goes on the line that is left); the last line takes no note (`W-MATH-LAST-NOTE`) |
| `procedure ["Titolo"]` | numbered steps, each with its verb | `steps: [{tag?, text_it, example_tex?}]` (2 to 6); a step with no `tag` has no chip (two «Rileggi» in a row only repeat: tag the first), and the line of verbs on top names the tagged steps only |
| `cases ["Titolo"]` | 2 to 4 side-by-side cases | `cases: [{title_it, icon?, tone?, condition_it?, text_it, example_it?, diagram?}]` |
| `legend` | colour, icon and label of each role, with the question it answers | `roles: [{role, note_it?, question_it?}]` (2 to 8) |
| `example` | a worked example that opens one step at a time | `problem_it`, `steps: [{tag?, do_it, why_it, blank?}]` (2 to 8, each `do_it` + `why_it` at most 30 words), `result_it?`, `diagram?` (its `states` match the steps one to one) |
| `mistake` | a card to turn: wrong, then right | `group_it?`, `wrong_it`, `right_it`, `why_it`, `code?` (a code of the skill's error catalogue, `W-MISTAKE-CODE`) |
| `check COMPONENT` | a question answered on the page | see Checks |
| `more "Titolo"` | collapsed "Vuoi saperne di più?" | nested blocks, 150 words |
| `summary` | the summary | one list of 3 to 5 points, 20 words each (`E-LESSON-SUMMARY`); put the key word of each point in bold (`**Verifica**`) |
| `schema concept_map\|flow\|table` | the schema a student could copy by hand | see Diagrams |
| `diagram TYPE` | a drawing | see Diagrams |
| `table` | a table, at most 4 columns and 10 rows | `caption_it?`, `header`, `rows`. On a phone a narrow table stays a grid and a wider one stacks; a grid whose longest words and cell padding add up to more than its box (312 px at 390 px) is `W-TABLE-WIDTH` (an estimate: shorten the longest word or drop a column) |
| `page` | a free page (a small interactive scene or a game, `banco brief page`): only in an extra card, beside a still visual, at most 2 in a lesson (`E-LESSON-FREEPAGE`) | `page` (its key), `revision` (`latest` or a number), `caption_it?`, `skill?` (the skill it trains, one of the lesson's `skills`: after a game the exercises start from it; name it for every game) |
| `try` | the exercises, one at a time | `intro_it?`, `exercises: [{text_it, diagram?, check or checks (up to 3, for parts a, b, c), final_it?, solution_it or solution_steps}]` (4 to 8, `E-LESSON-EXERCISES`) |

**«Stampa riassunto e schema» is one A4 page.** The summary card and its schema (`schema concept_map|flow|table`) are printed together, and the render check, run on the
stored revision, refuses a print that takes two pages (`E-LESSON-RENDER`, «Stampa riassunto e schema takes 2 pages»): the dry run cannot see it, so stay well under it. The
summary is 3 to 5 points of at most 20 words, the schema is small: a `flow` with few nodes and texts of a few words (a flow node's `text_*` is **at most 80 characters, markup
included**: `[[es:..]]`, `**bold**` and `$..$` count too, and a long node makes the print taller), a `concept_map` of at most 6 words a node (`E-LESSON-DIAGRAM`), a `table` of at most 4
columns and a few rows. When the render check says two pages, cut nodes or words from the schema, never the summary's points.

A step `tag` is one of the verbs of the subject (below). A `try` exercise answered with a `check` is graded by
our code; one without a check keeps a `final_it` (`W-LESSON-FINAL-MISSING` when it has neither;
`W-LESSON-FINAL-IN-TRY` when the exercise text gives the final away). `solution_steps` is a list of tagged
steps `{tag?, do_it, why_it}`; `solution_it` is markup text. The solution is shown only when the student asks.

Not available yet (`E-LESSON-BLOCK`, "not available yet"): any block, diagram type, layout, view, check component
or check option that the registry `config/banco/lesson_types.yml` does not list as `available`. The subjects other
than math and italian have an addendum with their roles, verbs, icons and pieces: `banco brief show lesson-SUBJECT`
(for example `lesson-biology`; the subject key with hyphens).

## The `code` block: a whole program to copy and try

A program S can copy and run (D-329). It is for the subjects that teach programming (today: `computer_science`, Visual Basic). It is not a
visual: an idea card still needs its diagram. It is never graded and holds no answer, so it is served whole: never put the answer of a check of
the same card in its `output` (a number check asking what the program prints is answered by reading the box).

```
::: code
lang: vb
title_it: "Il programma controlla la quota"
text: |
  Module Program
      Sub Main()
          Console.Write("Quota in piedi: ")
          Dim quota As Integer = CInt(Console.ReadLine())
          Console.WriteLine("Quota: " & quota & " piedi")
      End Sub
  End Module
input_it:
  - "35000"
output: |
  Quota in piedi: 35000
  Quota: 35000 piedi
note_it: "Scrivi 35000 e premi Invio."
:::
```

| Field | What |
|---|---|
| `lang` | `vb` and nothing else (`E-LESSON-CODE-LANG`) |
| `text` | the whole program, in a YAML `|` block: newlines and indentation are kept, and the box never wraps. At most 60 lines of 90 characters, no tab: indent with four spaces (`E-LESSON-CODE-SIZE`, `E-LESSON-CODE-TAB`) |
| `title_it?` | a short name; without it the box says "Programma". Markup, one line |
| `input_it?` | what S types while the program runs, one entry per line, in order (the page adds «Dopo ogni riga premi Invio»). At most 12 entries of 40 characters |
| `output?` | the screen at the end of the run, in a YAML `|` block, at most 30 lines of 90 characters, no tab |
| `note_it?` | one short sentence under the box (markup, at most 200 characters) |

The page draws a monospaced box with a «Copia» button (it copies `text` exactly; the button then says «Copiato»), then «Scrivi:» with the input
lines, then «Sullo schermo vedi:» with the output. A line longer than the phone scrolls sideways inside the box. Write the program as the
exam programme writes it (`Module Program`, `Sub Main()`, `CInt(Console.ReadLine())`), and give the numbers S types and the lines the screen
shows from a real run: a decimal is printed with the comma on a computer set to Italian. Nothing in `text`, `input_it` or `output` is markup: write `$` and
`[[` freely. The words around the program (the card's text, `title_it`, `note_it`) are markup and keep the reading rules (`E-READ`).
The block goes in a card of the lesson, not in a `more` block.

## The docs family: `document`, `source`, `reveal`, `oral`

Four pieces for documents, texts to read and answers to rehearse. They are `available` as far as the table says; the draft kinds are refused
(`banco lesson submit --dry-run --allow-reserved` checks them against their draft schema).

**`diagram document`, `kind: invoice`** (`view: sheet` the invoice as a document, `view: cascade` the rows as a waterfall). You give the goods, the
discounts and the costs; **our code computes every row** (the amounts are `Lessons::Money`, in exact euros, VAT rounded half up to the cent) and draws
them. Never write a total.

```yaml
::: diagram document
alt_it: "Fattura di Cartoleria Alfa a Studio Beta: 800 quaderni a 2,50 euro, sconto del 10%, spese del venditore 60,00 euro, IVA 22%, totale 2.319,20 euro."
kind: invoice
view: sheet                        # sheet | cascade (default sheet)
head: {seller_it: "Cartoleria Alfa srl", buyer_it: "Studio Beta", number: '41', date: '2026-10-12'}
lines:                             # 1 to 6: quantity times price; vat is 22, 10, 5 or 4
  - {text_it: "Quaderni A4", qty: '800', price: '2,50', vat: '22'}
discounts: ['10']                  # successive percentages, each on what is left (at most 4)
costs:                             # at most 4: documented false = the seller's own cost, inside the imponibile; true = advanced for the buyer, outside
  - {text_it: "Imballaggio", amount: '60,00', documented: false}
  - {text_it: "Corriere pagato per il cliente", amount: '50,00', documented: true}
interest: {rate: '6', days: 60, year: 360}   # optional: on the net goods, added after the documented costs
rows: [gross, discounts, net, costs_in, base, vat, costs_out, interest, total]   # optional subset; the order is ours
hide: [base, total]                # rows drawn as an empty box with "?" (a sheet only; a cascade cannot hide a row)
mark: [base]                       # the dashed fence around net, the seller's costs and the imponibile; another row id is outlined
error: documented_costs_taxed      # draw the invoice as that typical error computes it (see below)
states: [{rows: [gross], op_it: "Il lordo."}, {rows: [gross, discounts, net], op_it: "Togli lo sconto."}]   # rows, hide and mark per state
:::
```

- `error` is one of: `taxable_base_on_gross`, `vat_on_gross_added_to_net`, `documented_costs_taxed`, `undocumented_costs_untaxed`,
  `undocumented_costs_omitted`, `successive_discounts_added`, `two_rates_single_rate`, `two_rates_combined`, `vat_added_as_amount`. The error must
  change the total of this invoice (`E-LESSON-DIAGRAM`). The drawing is then titled "Fattura con un errore".
- Two VAT rates: every cost must be `documented: true` (an own cost has no rate).
- Every euro amount written in `alt_it` or `caption_it` must be an amount the figure computes or you wrote in the data (a price, a cost), and never the
  amount of a hidden row (`E-LESSON-ALT`). Invented names only.
- The amounts a check asks come from the same code: ask the value, never copy it from a drawing the student can read. `verify: {fn: money.row, args:
  {qty: '800', price: '2,50'}}` recomputes a line when `verify` is available.

**`source`, `kind: legal`**: the words of a law with the plain version first. The quotation is an exact substring of the imported reference text
(`ref`, `banco references list`; `E-QUOTE-REF`), never from memory.

```yaml
::: source
kind: legal
title_it: "Costituzione, art. 74"
ref: costituzione-artt-55-96          # an imported reference text
open: plain                           # plain (default) | original: which text the switch shows first
parts:                                # 1 to 4 commi, at most 60 words each
  - text_it: "Il Presidente della Repubblica, prima di promulgare la legge, può con messaggio motivato alle Camere chiedere una nuova deliberazione."
    plain_it: "Prima di firmare la legge, il Presidente può rimandarla alle Camere. Deve spiegare perché."   # required on a core card
    marks: [{text_it: "Presidente della Repubblica", role: guarantee}]   # exact words of text_it, a role of the subject
guide: [{span_it: "con messaggio motivato", note_it: "Deve scrivere il motivo."}]   # "Leggi con me": exact spans of a part
:::
```

The student sees "In parole semplici" first and the switch "Testo della legge"; both are printed. A source counts as a visual, one per card, at most 3
cards whose only visual is a source; the plain versions count in the 250 words open by default and the quotations behind the switch in the 240 words
of originals (`E-LESSON-APPARATUS-WORDS`). The other kinds (`written`, `iconographic`, `material`) are W2-2.

**`reveal`**: think first, then turn. Ungraded, nothing is stored.

```yaml
::: reveal
prompt_it: "Pensaci: perché il Senato non riforma?"     # the front
answer_it: "..."                                         # the back, at most 40 words
:::
::: reveal
who_it: "Sei il venditore"
year: '-27'                                              # optional
situation_it: "Hai spedito la merce. Il cliente non paga da due mesi. Che cosa fai?"   # replaces prompt_it
options:                                                 # 2 to 4, exactly one real
  - {id: a, text_it: "Aspetto ancora", then_it: "Il tempo passa."}    # then_it at most 25 words
  - {id: b, text_it: "Gli scrivo", then_it: "Resta una prova scritta.", real: true}
real_it: "Di solito si manda prima un sollecito scritto."   # replaces answer_it, at most 40 words
:::
```

With options the card is a crossroads: S picks a road, sees what comes of it, then turns to what really happened; the real road is marked in words. Our
line "Le altre strade sono ipotesi: nessuno sa come sarebbe andata." is always added: never ask what would have happened. A reveal with options counts as
a visual, one per card; a plain one does not.

**`oral`**: rehearse an answer for the oral exam. S puts the outline in order (graded like an ordering) and then reads the model answer.

```yaml
::: oral
question_it: "Spiega come si arriva dal lordo al totale di una fattura."
outline: [{id: o1, text_it: "Parto dal lordo"}, {id: o2, text_it: "Tolgo gli sconti"}, {id: o3, text_it: "Calcolo l'IVA"}]   # 3 to 7
answer: [o1, o2, o3]                  # every outline id once, in order
errors: [{answer: [o2, o1, o3], code: business_discounts_added, message_it: "Prima il lordo."}]   # other orders
connectives: ["prima", "poi", "infine"]
terms: ["lordo", "netto"]
model_it: "Parto dal lordo. Poi tolgo gli sconti. Infine calcolo l'IVA."   # at most 120 words, shown only after the outline is right or the second try
:::
```

Nothing is recorded: our fixed line on the card says it is optional and that no one listens. One oral per card; it counts as a visual.

## Checks

`::: check COMPONENT` with `choice`, `number`, `fraction`, `normalized_text`, `matching` or `span_select`. The
fields are those of a practice item of the same component, plus:

- `prompt_it`; `errors: [{answer, code?, message_it}]`: each wrong option should be a typical error of the skills'
  catalogue, with a message that helps; `explain_it`: shown after a right answer or after the second wrong one,
  it teaches (it is not "giusto").
- `number` and `fraction`: the answer is exact, decimal comma (`number`: an integer or `2,5`; a fraction such as `5/2` is a `fraction` answer, the student cannot type it in a `number` box); `input_before` and `input_after` put the box
  inside its formula (`$x =$` then the box). A `number` check whose answer may carry its unit («25 anni», «50 °C», «273,00 €») declares it with `unit:`; the grader drops it at the end of the answer, glued or spaced, and grades the number alone (`unit: anni`, `answer: '25'`: «25», «25 anni» and «25anni» are right). Without `unit:` a word after the number is `invalid` (`extra_word`) unless the prompt or `answer_format_it` uses it as a unit word. A declared `°C` also takes `°`, `° C`, `gradi` and `gradi centigradi`, a declared `°` takes `gradi`, a declared `€` also takes the sign first (D-416); write the key as the number alone. `matching`: with `reuse_right: true` it is a classification (a row per
  item, the categories as chips). `span_select`: the sentence split into `spans: [{id: s1, text_it}]`, the answer
  is a list of span ids; `accept: [[s1, s2, s3]]` (at most 6 sets, D-413) lists other sets that are right too, each graded as a set like the answer: the key span alone, or the whole clause that holds it (a set is never also an `errors` answer, `E-ACCEPT-IS-ERROR`; the student is never told). `select` takes `accept` of target sets the same way (the part and the whole it belongs to). `normalized_text`: when the words of the answer have a common acronym, accept both, one as
  `answer` and the other in `accept` (accepted «prodotto interno lordo» and «PIL»; case is folded, so «pil» passes too;
  a dotted «P.I.L.» only if listed). In the text, put the acronym in parentheses after the words when it matters:
  «prodotto interno lordo (PIL)» (D-324).
  **A typed spreadsheet formula: `formula: sheet`** (D-413; `normalized_text` only). The answer is then read as a sheet reads it: spaces outside a string literal, the case outside the literals and a leading `=` are nothing (`=INDIRETTO ( C2 )`, `indiretto(c2)` and `INDIRETTO(C2)` are `=INDIRETTO(C2)`); a string literal between `"` is exact, with its spaces, its case and its accents (`"  "` is not `" "`); a trailing `;` or `.` is wrong, and nothing else is forgiven (no slip, no contraction, no comma twin). `answer`, `accept` and `errors` are read the same way, so one spacing is enough in `accept` and an error that differs from the key only by spaces is `E-LESSON-CHECK`. The page never sees the option.
  **An amount in words: `format: amount_words`** (D-413; `normalized_text` only): the spaces around the slash of `milletrecentodiciotto/00` and a leading or trailing «euro», glued or not, are nothing, so one spelling is enough in `accept` (not 20); the rest is graded as any text. Opt-in per check; the page never sees it.
  A text in `accept` is never also an `answer` of an entry of `errors`: the grader tries `accept` first, so that wrong
  answer would be marked right (`E-ACCEPT-IS-ERROR`; the comparison ignores case, spaces, final punctuation and the
  direction of an accent, as the grader does).
  **Grade every variant before you submit or re-pin.** Whether a variant is accepted cannot be read off the lists: grade every `accept` entry and every error `answer` with `banco lesson grade --file lesson.md --check ID --answer "…"` (the lesson you have on disk, nothing is stored and no REV is given; `ID` is CARD.BLOCK, CARD.BLOCK.exN, CARD.BLOCK.exN.P or CARD.BLOCK.stepN; `--answer` may be repeated, `--answers-file` takes `{check, answer}` pairs; a tiles, ordering or matching check takes its ids with `--ids`, which is the WORD `lesson` or `shown`, never a list: `shown` is the preview's shuffle (`e1`, `l1`, `r1`: by place on the student's screen, from 1), `lesson` the ids as you wrote them in the file; a matching is graded with `--ids lesson --answer '{"l1":"r1","l2":"r2"}'` (left id to right id), and without `--ids` the answer is read by those shown places when they fit; `banco lesson grade --help` says it again). Each must give the verdict you mean (right, the declared error with its code, wrong). Do it again at every re-pin: a changed key moves what a variant means. `banco lesson grade REV …` grades a stored revision.
  **A diacritic that makes another word is not a slip.** An accent that turns a word into another one («porque» / «porqué», «el» / «él», «si» / «sí», «e» / «è») is graded wrong, or as the error value you declare for it, never «correct with a note» (the slip rule, D-296, is for the same word with a missing or wrong mark). Declare the pair as an error with its teaching message when the student may confuse it.
  **More than 20 right variants: narrow the frame.** An `accept` list holds at most 20 entries. A typed answer that has more right variants than that (free word order, optional adverbs, every contraction with every synonym) is a frame that is too wide: do not widen the list. Show the sentence and ask for the part (a gap, with a cue in brackets), or make it a choice, so that the right answers are few.
  **What the grader already reads (D-421): do not spend `accept` entries on it.** A typed answer outside the language courses is also graded without a leading «è», «sono», «si chiama/si chiamano», «si tratta di», «la risposta è» and an article («è il saccarosio», «la vacuola», «l'enzima si chiama maltasi»; «non è …» never), with a name and its symbol or acronym in brackets («carbonio (C)»), and with any hyphen look-alike (the U+2011 the cards print). A number is also read with «circa», with a final full stop, with the words of the check's own texts after it (its prompt and the `input_before`/`input_after` beside the box: «4 figli»), with a unit in the singular or the plural or in any case («1 dominio», «2700 kj»), and «zero»/«nessuno» where the key is 0. A blank after an elided word («l'___») takes the whole sentence too. A year typed in a text box is also read with «nel», «il», «l'anno», «circa» and «d.C.» («circa 1492», «nel 1492 d.C.»), so those forms need no `accept` entry. Grade to be sure; list only what is really different.
- The answer is among the options, the answer is not in its own prompt, no error equals the answer
  (`E-LESSON-CHECK`, `W-CHECK-ANSWER-IN-PROMPT`). A check may ask the student to reason on a picture, never to
  copy the answer from it. At least one check after each idea worth checking.
- **The key is not written in the same card either (`W-CHECK-ANSWER-IN-CARD`, D-416).** A choice, typed or tiles check whose key, a phrase of four words or more (the right option, the answer, an accepted value, the tiles in order), is printed before it in the card, in a text, a cell of a table, a node of a figure or the title, can be passed by copying: the warning names it, and the teacher's topic page lists those checks. Ask for the idea, not for the words the card has just shown: change the question (another example, a new sentence, the rule applied to a new case), or take the phrase out of the card. A single word or a number is never flagged.
- A step `blank` inside an `example` is a check (`choice`, `number`, `fraction`, `normalized_text`) that hides the
  rest of the example until it is answered: put one faded step in at least one example, and put nothing before
  it that gives it away.
  The page does not show the `do_it` of a blank step before the answer, only its `why_it` and the question: a number or
  a cell reference that the `do_it` gives («Scrivi 8 in B3.») must also be said by an earlier step, the problem, the card
  or the `prompt_it`, or the student cannot answer (`W-BLANK-STEP-DATUM`).
- Options, chips, `tiles` and `ordering` items draw the same inline markup as the prompt (`[[es:vivimos]]`, `$x^{12}$`, bold):
  write them as you write the text. `tiles`: the page says «La tua risposta» and «Le tessere», which fit words, facts and
  symbols; add `builds: sentence` when the tiles build a sentence, and it says «La tua frase» and «Le parole» (D-310).
- Right is "Sì.", wrong is "Non ancora." with your hint, both in ink: there is no green, no red, no score. The
  lesson's checks never count for the skill states.

## Diagrams

`::: diagram TYPE` (a drawing) or `::: schema TYPE` (a schema). Every diagram has `alt_it` (5 to 50 words, says
what the picture shows; `E-LESSON-ALT`), `caption_it?`, `size: s|m|l`, and optional `states` (2 to 6, the student
steps through them). **A state overlays the top level, shallowly**: the effective state is the top-level object with
each key present in the state replacing the top-level key of the same name. `op_it` (and `groups`,
`next_label_it`) exist only in states; `alt_it`, `caption_it`, `size` and `x_value` are top level only
(`E-LESSON-DIAGRAM`). A label is plain text or text with `$...$`, at most 6 words (a concept map node 6, an edge
label 3). Numbers are exact strings: `"-3"`, `"2,5"` (comma, never a dot), `"5/2"`; `"-inf"` and `"+inf"` only in
number line intervals.

| Type | For | Fields |
|---|---|---|
| `balance` | the principles of equivalence, **only for equations with natural terms and a positive solution** | `left`, `right`: `{x: boxes (at most 12), units: weights (at most 24)}`; `x_value` (positive; omitted exactly when both plates hold the same number of boxes); `try: {from, to}` (the student puts a number in the box; the range holds the solution); `states` with `op_it` and `groups: n` (both plates divisible by n). The plates are level at `x_value` (with `states`, every state): the drawing cannot lie, so a balance is tilted only when both plates hold the same number of boxes (then there is no `x_value`) |
| `number_line` | signs, inequalities, intervals | `min`, `max`, `step` ((max - min)/step an integer, at most 30), `labels: all\|ends\|marks`, `marks: [{at, label_it?, kind: dot\|open\|closed\|cross, role?}]`, `intervals`, `jumps: [{from, by, label_it?, role?}]`. With `labels: all` every number is written while the line has room (a 0 to 10 line at 390 px); where the numbers have to be thinned out, the ends and the ticks of the marks keep theirs |
| `equation_parts` | the anatomy of an equation | `parts: [{tex, role, label_it?}]` in order (the members and the `=`), `brackets: [{from, to, label_it, role?}]` over whole parts (at most 4) |
| `area_model` | products, the box method | `rows`, `cols` (at most 4), `cells` |
| `cartesian` | lines, systems | `x: [min, max]`, `y: [min, max]`, `x_label_it?`, `y_label_it?` (the names of the axes, at most 6 words each, drawn under the x axis and over the y axis), `grid`, `lines: [{id, eq, label_it?, role?}]` with `eq` as `y = 2x + 1`, `x = 3` or `2x + 3y = 6` (rational coefficients), `points: [{x, y, label_it?, role?, on_lines?: [ids]}]` (a point with `on_lines` lies exactly on each line), `segments`, `functions: [{id, eq, from?, to?, label_it?, role?, dashed?, points?: [{x, label_it?, role?}]}]` (at most 3: a parabola or a line as `y = x^2 - 4x + 3` between x bounds, drawn smooth; a point on it has its x written and its y computed; see `banco brief show lesson-math`), `states` (each state may carry `op_it`, the sentence of the step) |
| `geometry` | plane geometry: polygons, circles, arcs and sectors, parallels, heights, angles, equal sides; a proof as steps | `points: [[A, 0, 0], ...]` (names with coordinates, at most 24), `polar: [[B, O, 6, 60]]`, `silent`, `shapes: [{polygon: ABC \| segment: AB \| line: AB \| circle: O + through or radius \| arc: AB + centre \| sector: AB + centre \| chord: AB \| height: CH + base: AB, id?, role?, fill?, dashed?, label_it?}]` (at most 16), `marks: [{side: AB, label_it?, ticks?: 1-3} \| {angle: ABC, label_it?, arcs?: 1-3, right?} \| {parallel: [AB, CD]}]` (at most 24), `highlight: [shape ids]`, `states` (2 to 6, `op_it`): the drawing cannot lie (equal ticks need equal sides, a right angle 90 degrees, a height a foot on its base); see `banco brief show lesson-math` |
| `sentence` | logical and grammatical analysis | `text_it`, `parts: [{id?, text_it, role, label_it?, question_it?, implied?}]` (exact substrings of `text_it`, in order, at most 10; **the figure draws only its parts: a stretch of `text_it` that no part covers is not drawn**, so give every stretch a part, `role: muted` for the ones you do not colour; an `implied` part such as "(noi)" is drawn dashed), `links`, `layout: line\|centre`, `states` with `op_it`, `next_label_it` (a part with the same `id` keeps its role) |
| `concept_map` (schema) | classifications | `root`, `nodes: [{id, text_it, role?, icon?}]`, `edges: [{from, to, label_it?}]` forming a tree of depth at most 3 with at most 4 children per node, `links` (at most 3 cross links); in a bilingual lesson `translate_material: false` makes the nodes target-only (verb forms: `text_en|es` with no `text_it`), the edge labels stay a pair |
| `flow` (schema) | procedures, and a loop (Do While) as a flowchart | `nodes: [{id, kind: step\|decision\|end, text_it (at most 80 characters, markup included), role?}]`, `edges: [[from, to, "label"?]]`: one main chain, a decision has 2 or 3 branches, no cycles among the edges; `loops: [{from, to, label_it?}]` (at most 2): the one way back, an arrow from a node under a decision to that decision (see «A flow that repeats»). A decision is drawn as a diamond |
| `network` | who is linked to whom, by what | `layout: pair\|row\|triangle\|hub\|fan\|grid`, `centre` (hub), `into` (fan), `nodes: [{id, label_it, icon?, role?, note_it?, badge_it?}]` (2 to 8, label 6 words, note 25), `edges: [{from, to, kind, label_it?, what?}]` (at most 12 per state; `kind`: owes, pays, elects, trusts, appoints, commands, advises, votes_laws, vetoes, orders, promises, gives, sends; `what`: goods, money, document, order, promise, signature, information, vote), `holds: [{node, items_it}]`, `everyone: true` (a node "Tutti gli altri", id `everyone`), `filter: true` (hub: kind chips), states with `edges`, `holds`, `hide: [ids]`, `badges`, `op_it`. An arrow never reaches a hidden node |
| `chain` | causes, effects, cycles. NOT a plot or any other sequence of events: a `line` has at most one `event` node and a link that is not causal carries no word, so a sequence of facts («poi», «dopo», «intanto») is a `flow` (the words go on its edges) or a `timeline` | `layout: line\|fan\|ring`, `nodes: [{id, kind: cause\|event\|effect\|stage, area?, text_it}]` (3 to 10, 8 words) written in reading order (a fan: the causes, the one event, its effects), `links: [{from, to, word?, causal?: false, back?: true}]` (a link goes to the next node, or into the event of a fan; word: perché, quindi, per questo, porta a, poi; at most 2 not causal, 1 back, a line only), `remove: true` ("Togli una causa"), states with `show: [ids]`, `op_it`; a ring has stages only |
| `timeline` | dated facts in order (years), or the order of tenses around now | `scale: years` (history, geography): `from`, `to` (signed years as text, `'-146'` is 146 a.C.; `'0'` is refused: there is no year 0), `every` (tick step), `centuries: true` (bands), `lanes: [{id, label_it}]` (1 to 3), `periods: [{from, to, label_it, role?}]` (6 per state), `events: [{id, at, label_it, note_it?, role?, approx?, lane?}]` (12 per state, label 6 words, note 25, written in any order), `spans: [{from, to, show_value?}]` (event ids; the duration is computed, never written), `measure: true` (extra cards: choose two events), states that zoom (`from`, `to`, `periods`, `events`, `spans`, `op_it`). `scale: tense` (english, spanish): `window: ['-3', '3']` (0 is now, the unit is the order), `marks: [{id, at, span: point\|range\|habit\|plan, to?, from?, text_en or text_es, label_it, role?, uncertain?}]` (8, the sentence 8 words; a range has `to`, a plan has `from` before `at`, a habit may have `to`), states with `marks`, `window`, `op_it`. Durations and centuries are always computed by the components (`verify: {fn: chrono.duration}` on a number check) |
| `flow` `layout: line` | a journey with stations and a token | `nodes` (the stations in order, at most 8, label 4 words, `actor_it?`, no `edges`), `branch: {from, to, label_it?, nodes}` (one second lane, at most 4), `returns: [{from, to, label_it?}]` (at most 3, backwards along their lane), `token`, states with `token`, `via` (the stations the token passes, along drawn edges or returns), `op_it` |
| `table` (schema) | summaries | `header`, `rows` (at most 4 columns, 10 rows); the same `W-TABLE-WIDTH` estimate as the `table` block |
| `register` | computer science: the digits of an n-bit register with weights, a computed readout, bit switches and goals (`view: row`), or all the codes of 3 or 4 bits on a circle (`view: ring`) | `view`, `width`, `value`, `base`, `read`, `weights`, `groups`, `toggle`, `states`...: see `banco brief show lesson-computer-science` |
| `column_calc` | computer science: an addition, subtraction or multiplication in columns inside a register; carries, borrows and partial products are computed | `op`, `a`, `b`, `width`, `base`, `reveal`, `read`: see `banco brief show lesson-computer-science` |
| `map` | where things are: continents, countries, regions of Italy, the ancient Mediterranean | `base` (`world`, `europe`, `africa`, `asia`, `north_america`, `south_america`, `oceania`, `arctic`, `antarctic`, `italy`, `mediterraneo_antico`), `detail`, `graticule`, `highlight: [{id, role?, pattern?}]` (ids of the gazetteer, never names, never coordinates on the ancient base; at most 20 for each state, the twenty regions of Italy), `sides: [{role, label_it}]` (at most 4, one for each colour role: the legend names the side before it lists the regions, «Nord», «Impero»), `bands`, `places: [{id, role?}]` (on `italy` the nineteen regional capitals besides `rome`: `aosta`, `turin`, `milan`, `trento`, `venice`, `trieste`, `genoa`, `bologna`, `florence`, `perugia`, `ancona`, `l-aquila`, `campobasso`, `naples`, `bari`, `potenza`, `catanzaro`, `palermo`, `cagliari-it`), `points: [{lat, lon, label_it?, role?}]`, `lines`, `routes: [{via: [ids], role?, label_it?}]`, `slider` with `regions_since` (ancient base), `candidates`, `states`. A place or a point with a `role` is a marker in the shape and the colour of the role. Not yet: `arrows`, `compare`, `inset`, a circle `value` |
| `insolation` | why the same light warms less far from the equator | `latitudes` (at most 4), `subsolar` (`'23,4'`, `'-23,4'`), `stepper`, `spread`, `states`; the spread 1/cos is computed and printed |
| `cross_section` | altitude and climate, a river's profile | `x: {to, unit}`, `points: [[x, altitude in m]]`, `features`, `belts: [{from_alt, to_alt, label_it, role?}]`, `lapse: {base_temp, per_km}`, `stepper`; the exaggeration is computed and printed |
| `climograph` | climate: rain as bars, temperature as a line, the arid months | `station: geo/stations.ID` (a vetted station: its Italian name, numbers and source come from the table, `E-LESSON-DATA` for an id that is not there) or `place_it`, `lat?`, `alt_m?`, `temp` and `precip` (12 numbers each, `source_it`); `show: [bars, line, arid, range, total]` (`arid` needs bars and line, `range` needs the line, `total` needs the bars; the default is bars and line), `compare: {station or temp, place_it}` (a second, dashed temperature line), `read: true` (a month stepper), `states` with `show: [...]` and `op_it`: add the layers in order, so one scale is on screen at a time. The arid months (P <= 2T), the total, the range and the extremes are computed by us: never write them. A check never asks a number the figure prints or the stepper reads (`W-CHECK-ANSWER-IN-DIAGRAM`, `E-CHECK-ANSWER-BY-SIMULATION`); a figure in a `try` exercise has no `read` |
| `bar_model` | the parts of a whole, percentages | `view: parts` (`bars: [{label_it, parts: [{value, label_it, role?, hidden?}]}]`, at most 4 bars of 8 parts; `total: {value, label_it?}`, every bar adds up to it; a `hidden` part is the blank, one per bar, and needs the total) or `view: percent` (exactly one of `base`, the value of 100 %, and `anchor: {pct, value}`, one known point; `unit: euro\|none`; `marks: [{pct, label_it, role?}]` at most 6 between 0 and 300; `hide: [pct]`, the marks whose value is a blank; `chain: [{pct}]`, at most 3 successive percentages, each on a new line). Every value is computed exactly |
| `seats` | the quorum and the majorities of an assembly | `layout: hemicycle\|grid`, `seats` (at most 1000, a grid 200), `groups: [{id?, label_it, seats, role?}]` (never real parties), `present`, `yes` (everyone present votes yes or no), `thresholds: [legal_number, present_majority, absolute_majority, two_thirds, three_fifths]` (integers: a tie is not a majority), `try: {present: [lo, hi], yes: [lo, hi]}` (two sliders; the readout of every value inside the ranges is reachable, so a check there asks another number or says in `reachable_ok_it` why not) |
| `word_parts` | words in pieces: what each piece means (`view: decode`), or the syllables and where the voice falls (`view: syllables`) | `view`, `words: [{form_it\|form_en\|form_es\|form_la: 'p[ue]d\|o', parts_it?, meaning_it?, syllables?, stress?, label_it?}]` (1 to 4 words, 16 letters, 4 pieces; `\|` between pieces, `[..]` letters that change, `+` an attached piece; one language beside Italian), `arrows: [{from, to: from + 1, label_it?}]`, states with `words`, `op_it`. Spanish syllables, stress and the tilde rule are computed, never written (a tilde that breaks the rule is refused); for English, Latin and Italian write `syllables: 'hap-py'` and `stress: 1`. A select check can ask `targets: pieces` or `syllables` (ids `w1p2`, `w1s3`); see `lesson-spanish`, `lesson-english`, `lesson-biology` |
| `mirror` | the Italian over another language, piece by piece | `rows: [{pieces_it, pieces_es\|pieces_en, links: [[it, other, same\|meaning\|shift\|false_friend]], notes: [{side, piece, note_it}], roles?}]` (1 to 3 rows, 12 words a side; `'Glie+lo'` is one word written joined), `same_ok`. `same` is the same word (drawn «uguale»), `meaning` another word with the same meaning (drawn «stesso significato»). A `shift`, a `false_friend` and a piece with no link need a note of at most 12 words; when the links cross (the two sentences put the linked pieces in a different order: an adverb, an adjective) write them as they are, that is what a mirror shows: the wide figure crosses the lines, the narrow one (a phone) draws each sentence whole in its own order with the pieces numbered by their pair, and names the two languages at the head; select ids `r1i2`, `r1t3`; see `lesson-spanish`, `lesson-english` |
| `formula` | chemistry: a formula decoded piece by piece (key, arrows from the subscripts, the count computed, the molecules from the library); never type a count | `formulas: ['3 H2O']` (1 to 3, symbols case-exact), `show: [parts, count, molecules]`, `focus`, `states`: see `banco brief show lesson-chemistry` |
| `molecule` | chemistry: 2D molecules from the library with the symbol inside every atom; a salt or a metal is a patch of "unità", never a molecule. The library holds H2O, CO2, CO, H2O2, O2, O3, CH4, NH3, N2, Cl2, H2 and the organic C2H6, C2H4, C2H2, C3H8, C2H5OH, CH3COOH, CH3NH2, CH3CH2CH2CH3, CH(CH3)3, C6H12, C6H6 (the key is the condensed formula as a school book writes it: ethanol is `C2H5OH`, not `C2H6O`; the two butanes are `CH3CH2CH2CH3` and `CH(CH3)3`, never `C4H10`) | `items: [{formula, label_it?}]` (at most 6), `style: balls\|sticks`, `show: [symbols, angle, partial]`: see `banco brief show lesson-chemistry` |
| `periodic_table` | chemistry: periods 1 to 4 or the main groups; a tap opens the element card; a list by group on a phone | `range`, `show: symbol\|symbol_name\|symbol_z`, `highlight: [{symbols, label_it?}]` (at most 4 sets), `mark_latin`, `states`: see `banco brief show lesson-chemistry` |
| `strand` | biology: a nucleotide, a strand or a double strand; the bottom is the complement of the top, a base a state hides is never sent to the page | `mode`, `kind`, `top`, `bottom` (double only), `labels`, `hide_bottom`, `highlight`, `unzip`, `states`: see `banco brief show lesson-biology` |
| `cell` | biology: one or two cells (`bacterium`, `animal`, `plant`) drawn by us, the same in every lesson; the parts each kind may have come from the vetted table `bio/cell_parts` (a bacterium with a nucleus, an animal cell with a wall are refused) and every cell has membrane, cytoplasm, DNA and ribosomes | `labels: all\|tap\|none`, `cells: [{kind, label_it?, parts}]`, `notes: [{part, text_it}]`, `highlight`, `paths: [{from, to, label_it?}]`, `fill: {vacuole: low\|mid\|high}`, `states`; select `targets: parts` (ids `c1.nucleoid`): see `banco brief show lesson-biology` |
| `nested` | "is made of": boxes inside boxes (cell, tissue, organ...) | `levels: [{id, label_it, example_it?}]` from the inside out (3 to 6), `inside: {label_it, note_it?}` (dashed in the innermost box, not a level), `focus`, states with `focus`, `op_it`; select `targets: levels` (the names hidden, the examples shown): see `banco brief show lesson-biology` |
| `floor_plan` | a plan of a home, a classroom or a shop: rooms, doors, furniture; where things are (next to, opposite, between) | `cols`, `rows` (the grid, at most 4 x 4), `rooms: [{id, label_it, x, y, w, h, role?}]` (1 to 12 rectangles of whole cells, `x` and `y` from 0, no two share a cell, ids like `kitchen`, `outside` is taken), `doors: [{between: [room, room\|outside], side?, at?}]` (a gap in the wall two rooms share; a door to `outside` names the room's `side` `n\|e\|s\|w`; `at` is the cell of that wall, counted from the top or the left, 0 by default; one door for each place), `items: [{id, label_it, icon?, in, cell?: [x, y], edge?: n\|e\|s\|w}]` (0 to 16 objects in a room: `cell` the cell of the plan, the room's first one by default, `edge` the wall of the cell it stands against, the middle by default; a cell holds one object or two against opposite walls; an `icon` is one of the subject's list, with none the object is a plain block; ids are shared with the rooms), `highlight: [ids]`, `states` with `highlight` and `op_it` (a lit room or object has a thick outline, a tint and an underlined name). Each room and object has a name of at most 6 words, drawn in its room and under its icon; when one of them does not fit its place (a long word in a narrow cell) every name becomes a key (A, B.. for the rooms, 1, 2.. for the objects) with the names listed under the plan, so the same plan works at 390 px. In a select check the figure has `given: [ids]`: the rooms and objects that keep their name (the others are drawn with none, in one style, and are the candidates: `targets: rooms` or `items`, in reading order, rows first); ask «the room between the kitchen and the bathroom» with those two given, or «the lamp in the bedroom» with the bedroom given; never `given` the answer, and the alt text must not name it. Doors and the grid are computed: a door joins rooms that share a wall; a room that leaves the grid or overlaps another is `E-LESSON-DIAGRAM` |

What a balance cannot draw: negative terms, negative or zero solutions, and subtraction on a plate have no honest
picture on a balance. For signs use a `number_line` (jumps); for equations with negative terms use the `example`
steps and a `flow`; never a balance with the signs dropped.

### A flow that repeats: `loops`

A pre-test loop (`Do While n < 50` ... `Loop`) is a flow with a decision and a way back. The `edges` stay a tree: no cycle among them. The way back is written
apart, in `loops`: `from` is the node that ends the body, `to` is the decision it goes back to, `label_it` (at most 6 words, optional) is written on the arrow.

```
::: diagram flow
alt_it: "Un ciclo Do While: n parte da 1. Il rombo chiede se n è minore di 50. Sì: n diventa n per 3 e si torna alla domanda. No: si scrive n."
nodes:
  - {id: a, kind: step, text_it: "n vale 1"}
  - {id: q, kind: decision, text_it: "n < 50?", role: condition}
  - {id: b, kind: step, text_it: "n = n * 3"}
  - {id: e, kind: end, text_it: "Scrivi n"}
edges:
  - [a, q]
  - [q, b, "Sì"]
  - [q, e, "No"]
loops:
  - {from: b, to: q, label_it: "torna alla domanda"}
:::
```

- Never draw the way back as a node: no «Torna alla domanda» end node, no dead-end box. The `loops` arrow is the way back.
- `to` is a `decision`; `from` is under it (reached from it along the `edges`) and is not an `end`; at most 2 loops; the same loop is not written twice.
- A step that loops back has no edge: the loop is its next node (`b` above). A step has one next node, an edge or a loop, not both.
- Two ends of an inner decision can both go back to the outer one: two loops (`{from: a, to: q}` and `{from: b, to: q}`).
- The decision is drawn as a diamond sized to its text: a short question stays on one line, a long one is wrapped and the diamond widens, never a smaller text. Keep the question short anyway (a few words ending with `?`), the branch labels one word (`Sì`, `No`).
- `loops` is for the tree layout. `layout: line` has `returns` (backwards along a lane) instead.

Choose by subject: math uses `balance` for the principles, `number_line` for signs and inequalities, `area_model` for
products, `cartesian` for lines, systems and parabolas, `geometry` for shapes, angles and proofs in steps, `equation_parts` for anatomy; italian uses `sentence` for analysis,
`concept_map` for classifications, `flow` for procedures such as "trova il predicato", `table` in summaries.

## Markup (version 2, lessons)

- Blocks are separated by a blank line; lists `1. ` and `- ` with one nested level (as in version 1).
- Inline: `**bold**`, `$latex$`, `\$` for a literal dollar sign.
- Where it is drawn (D-310): the texts of the blocks, the titles of cards, `cases`, `callout`, `procedure`, `more`, `dialogue`,
  `source` and of a mistakes group, table header cells and cells, figure labels, options, chips and tiles. The lesson's `title_it`
  and every `alt_it` are plain text. The render check reports markup that reaches the page as written (`E-LESSON-RENDER`,
  "markup printed as text").
- **Colour roles**: `[[role:text]]` in text (for example `[[subject:Il treno]] [[predicate:è arrivato]]`) and
  `\role{unknown}{x}` in a formula. The role must be in the palette of the lesson's subject (`E-LESSON-ROLE`). Use
  the same role for the same thing in text, formulas and diagrams on every card. At most 3 roles whose carrier is an
  icon in the running text of one card (`E-CARD-ROLES`). The legend is ours: a card that uses roles shows one line of
  explanation under its title; add a `legend` block when a card is about the roles.
- **Links**: `[testo](scheda:SLUG)` to a card of the same lesson (the card needs `id=SLUG`), `[testo](argomento:KEY)`
  to a topic of the subject's course map (`E-LESSON-LINK` when it does not exist).
- **Words of another language** (D-282): `[[en:When I arrive, I will call you.]]`, `[[es:...]]` (and `[[la:...]]`) in any `_it` text, only in a
  subject that teaches that language (`E-LESSON-LANG`: english `en`, spanish `es`; `la` in italian, history, law_economics, biology). Plain words, no markup
  inside; the Italian lint skips them and a target-language sentence has at most 12 words (`E-READ`). Words beyond the first 3000 of the language, the
  lesson's glossary and `teaches_en` / `teaches_es` are `W-LANG-LEVEL`. In an english or spanish lesson a colour role span is target-language text
  (`[[time:when I arrive]]`); an Italian one says `[[time|it:momento]]`. A key holding such words ends in the language: `text_en`, `form_es`.
  A cloze keeps its cue, `When I ___ (get) home`, without a warning. In a bilingual lesson (below) a blank is written `___` on its own, in the text and in its
  Italian alike. `[[it:ho fame]]` is the Italian twin: Italian words quoted inside target-language text, allowed only there.
- **Code**: `[[code:soldi = soldi + 8]]`, at most 40 characters, literal (`<`, `>`, `=`, `"`, `;`, `$` allowed; `]]` cannot be typed), in the body font.
- **Glossary** (front matter `glossary: [{term_it, def_it, example_it?}]`, at most 12; `def_it` and `example_it` are short Italian, `def_it` at most 240 characters): `[[g:promulgazione]]` in a text gives the word
  with a small book icon that opens the definition; `[[g:sposarsi|sposati]]` draws its own words (an inflected form, a plural) and opens the entry of the term. A term of several words wraps like any text. The card lists its words under it ("Parole di questa scheda", counted in the 250 apparatus words).
- **Chemistry** (chemistry and biology only): `$\ce{2H2 + O2 -> 2H2O}$` and `$\pu{25 kJ/mol}$`; every symbol in `\ce{}` or `\mathrm{}` is an element symbol,
  case-exact (`E-CHEM-SYMBOL`).
- **A mark after a formula**: end the formula where the maths ends and put the full stop, comma or `?` right after the closing `$`: `$C_3H_6$.`, never `$C_3H_6\;$.` (a spacing command `\;`, `\,`, `\:`, `\ ` or `\quad` at the end of a formula before a mark shows a gap before the mark: `W-MATH-SPACE-PUNCT`). The page already keeps the mark glued to the formula, and a `\ce{}` that ends in a subscript needs no trailing `\;` either: the page does not draw the invisible width that mhchem adds past the formula's end.
- **Never name a row or an option by its place** (D-411, `E-POSITION-IN-SHUFFLED`, an error): the options of a `choice`, the items of an `ordering`, the tiles and the rows and columns of a `matching` are shuffled for every student, so the `message_it` of an error, the `explain_it`, and the solution, steps and final of a «Prova tu» exercise whose check has them never say «la seconda opzione», «l'ultima», «La prima è sbagliata», «the first option», «the last row» or «la tercera respuesta». Name it by its text. Prose with an ordinal is fine («la prima volta», «la seconda guerra mondiale»); «la prima frase» names a place only when the options are themselves sentences.
- **A decimal inside a formula is written `1{,}5`, not `1,5`** (D-411, `W-MATH-DECIMAL-COMMA`, a warning): KaTeX draws a plain comma as punctuation with a space after it, so `$6 \cdot 2,5 = 15$` reads «2, 5». The page rewrites a bare comma between two digits (a `\ce{}` group aside), so an approved lesson draws well, but a new text stays clean. A list inside a formula uses «;» («$(2; 4)$»).
- **Ascolta**: the card has a button that reads it aloud with the device's voice (only voices the operator accepted); nothing in the lesson may depend on
  it. A check can be heard: `listen: {text_en: "I will call you when I get home."}` on a `choice`, `matching` or `span_select` (the text stays behind
  "Mostra il testo").
- Refused (`E-LESSON-MARKUP`, with line and construct): headings inside a block, tables, `<` tags, any other link,
  images, `*italic*`, `_italic_`, backticks, `>` quotes, `---`, bare math (any `^`, `_` or backslash outside
  `$...$`), an unclosed `$` or `**`, and in any formula `\htmlClass`, `\htmlId`, `\htmlStyle`, `\htmlData`,
  `\href`, `\url`, `\includegraphics`, `\def`, `\gdef`, `\newcommand`.

## Bilingual lessons (english and spanish, D-402)

The courses of `english` and `spanish` are written in the language they teach, and every text has its **authored Italian translation** one tap away. You write
both: the target text first, then the Italian next to it. Open the lesson with `bilingual: true` in the front matter. (A lesson that passed before keeps being
served as it was; the flag is required of new revisions once the courses are rewritten.) The Italian is never generated for the student: the student sees what you
wrote. The lessons of every other subject are unchanged.

**Front matter.** Every text is a pair, the target under `_en` (english) or `_es` (spanish), the Italian under `_it`:

```yaml
bilingual: true
title_en: "Modals: can, could, should"
title_it: "I modali: can, could, should"
goals_en: ["**Use** can and should with the base verb"]
goals_it: ["**Usare** can e should con il verbo base"]
why_en: "Modal verbs help you ask, offer and say what is possible."
why_it: "I verbi modali servono a chiedere, offrire e dire che cosa è possibile."
glossary:
  - {term_en: "modal verb", term_it: "verbo modale", def_en: "A verb that helps another verb.", def_it: "Un verbo che aiuta un altro verbo."}
```

`book_it` stays Italian only (it points to the Italian textbook). `[[g:modal verb]]` in target text names `term_en`; in the Italian text `[[g:verbo modale]]` names `term_it`. A term is letters, spaces, hyphens, apostrophes and parentheses, and may start with a hyphen: `[[g:-ing form]]`, `[[g:imperativo (modo del verbo)]]`.

**Headings.** The title is the target text; the tag adds the Italian: `## Can + the base verb {idea short="Base verb" short_it="Verbo base" it="Can + il verbo base" icon=hand-helping}`
(`short_it` is 2 to 28 characters like `short`). A part: `# Modals {it="I modali"}`. Without `it=` the title has no translation: `E-LANG-PAIR-MISSING`.

**Prose blocks.** A paragraph run is the target text of a `text` block; the fence `::: it` **directly after it** (after one blank line) is its translation: the same
number of paragraphs and list items. The same for a `callout` and a `summary` (one list of points, the Italian list in the fence). A fence that does not follow
such a block, or follows one that already has its Italian, is `E-LESSON-BLOCK`; a text block without its fence is `E-LANG-PAIR-MISSING` with its line.

```
## Can + the base verb {idea short="Base verb" short_it="Verbo base" it="Can + il verbo base"}

After a modal verb the next verb does not change: no -s, no to.

::: it
Dopo un verbo modale il verbo che segue non cambia: niente -s, niente to.
:::

::: callout tip "Remember" it="Ricorda"
Say can play, never can plays.
:::

::: it
Si dice can play, mai can plays.
:::
```

A titled fence (`callout`, `procedure`, `cases`, `more`) writes its Italian title as `it="..."` after the target title.

**YAML blocks** (checks, example, try, mistake, cases, legend, procedure, figures, ...) write the pair on adjacent keys: `prompt_en` then `prompt_it`, every option
`{id: a, text_en: "plays", text_it: "suona"}`, `message_en` / `message_it` of an error, `explain_*`, `solution_*`, `final_*`, `intro_*`, `title_*`, `alt_*`, `caption_*`,
`label_*`, `op_*`, `note_*`. Lists pair by index (the same length). The answer, `accept`, `errors[].answer` and the other graded keys are never paired. The student
sees the target text; the Italian opens with the button «Traduzione» (the card, or one block), or always if he set it in Impostazioni.

**Table cells.** A `table` block (and a figure of type `table`) keeps its cells in `header` / `rows` **in the target language** and adds the Italian as `header_it` /
`rows_it`, the same shape (same number of columns and rows). **An empty cell** is written `""` (in both layers: `""` in `rows` and in `rows_it`) and is drawn blank; so is a blank corner `header` cell. A **table of forms** (`have got`, `watch → watches`) has no honest Italian: say `translate_material: false` on the table (block or figure) and write the cells in the target language only, with `caption_*` paired.

**Form material is not translated.** In a check or a `try` exercise that tests a form, `translate_material: false` (on the `check` block, on the exercise, or on a check inside an exercise) makes the options, rows and elements (`text_en` with no `text_it`), the exercise's sentence with its blank (`text_en`) and its `final_en` target-only: a translation would give the key away («beve» / «bere»). The `prompt_*` (the instruction, never the sentence with the blank), `explain_*`, `message_*`, `solution_*` and the steps stay paired. A `mistake` block's `wrong_en` and `right_en` are always target-only (no `wrong_it`, no marker; a translation would be the same for both), its `why_*` and `group_*` are a pair. An Italian text beside material is `E-LANG-PAIR-ORPHAN`. Form material is read for the level like any target text (`W-LANG-LEVEL`): a form it teaches goes in `teaches_en|es`, unless it is the key or a declared error value of the check (the taught forms are not flagged).

**Where the sentence of a form check goes.** A typed gap (`normalized_text`, `number`, `fraction`): in `input_before` / `input_after`, one inline run drawn on the line of the box (a text such as `14.` or `- 5 cm` is text, never a list), with the accent keyboard below the sentence; a typed «Prova tu» exercise whose gaps carry the sentence needs no `text_<lang>` at all. A check with options, rows, tiles or a figure (`choice`, `matching`, `ordering`, `tiles`, `select`): `sentence_en` / `sentence_es` on the check, target-only (no `sentence_it`; an Italian one is `E-LANG-PAIR-ORPHAN`), drawn above the options, never in the prompt. A `try` exercise that is a choice keeps its sentence in the exercise's `text_<lang>`. `sentence_<lang>` on a typed gap or a `span_select` (its text) is `E-LESSON-CHECK`. The text around the box of a typed gap (`input_before`, `input_after`), the sentence, the options and the tiles are not read for `W-ABSOLUTE`.

**`label_*` or the legacy pairs.** A `word_parts` word's `form_en` with its gloss `label_it`, a dialogue line's `text_en` with `gloss_it` and a mirror's `pieces_it` / `pieces_en` are already pairs: write only the Italian gloss, never `label_en`. Every other label, note, caption, `op_*`, `alt_*` is a pair `label_en` + `label_it`.

A `word_parts` decode word's `parts_it` and `meaning_it` stand alone like `label_it`; a pair `parts_es` + `parts_it` needs both sides complete. `meaning_it` is optional: a decode word may carry `parts_it` alone (one meaning for each piece), and the dry run and the render check say the same about it. A tense `timeline` mark keeps its sentence in `text_en|es` (no `text_it`); its `label_en` + `label_it` are a pair.

**Metalanguage and Italian quoted in target text.** Quote the words you talk about, «-es», «he plays»: words inside «...» or `[[en:..]]` are not read for the level, nor counted as Italian or Spanish in an Italian text (`E-LANG-TRANSLATION-LANG` ignores them). An Italian word inside target text is `[[it:..]]` or «...» (no `E-LESSON-LANG`, not a word of the level). Grammar words (verb, noun, singular, plural, sílaba, tilde, femenino, pronombre...) and the beginner words (thirteen, grandad, pen, lección...) are in `config/banco/lexicon/{en,es}_{grammar,basic}.txt`; `teaches_en|_es` takes up to 150 more. A sentence ends at `.`, `?`, `!` also after a lone letter and inside `.»` `?»`; a `;` splits; at most 12 words each. Words in «...» and `[[es:..]]` spans are not counted in the 12 words; a colon followed by a quote, a capital or a span (or after a closing quote) ends a sentence. To quote a form in Italian text, write `[[es:..]]`: the Italian copy of a target form is then no `E-LANG-TRANSLATION-COPY`. A topic may carry `teaches_en|es` too. The level check reads lemmas («aprendes», «buscas», «quedáis» and «tenéis» pass when «aprender», «buscar», «quedar» and «tener» do): do not list inflected forms in `teaches_*`.

**Flow edge labels.** An edge is `[from, to, "label"]`, a bare string with no `_it` beside it, so the label is written in the target language and its Italian goes in
`edges_it`, a list **as long as `edges`**, one entry for each edge in the same order: the Italian label, or `~` (null) for an edge with no label.

```
edges:
  - [s, q]
  - [q, a, "última"]
  - [q, b, "penúltima"]
edges_it:
  - ~
  - "ultima"
  - "penultima"
```

A flow with a labelled edge and no `edges_it` (or a label with `~` under it, or an Italian label under an edge without one) is `E-LANG-PAIR-MISSING`; the
Italian label follows the rules of every pair (not the target copied, not the target's words). The labels of the `loops` and of the `branch` are `label_en|es` /
`label_it` pairs as any other `label`; only the edges, which are lists and not objects, use `edges_it`.

**Material, not translated piece by piece.** The sentence of a `span_select` (`text_en`) and its spans, the tiles, the text a check reads aloud (`listen: {text_en: ...}`), the sentence of a `sentence`
figure (its `text_en`, never beside a `text_it`) and its parts (`parts[].text_en`) are target text with no Italian twin: translate the sentence in the check's `prompt_it` (or `explain_it`). A `sentence` figure puts its
explanation in `alt` and `caption` (pairs), and the Italian names of the roles in `label_en` / `label_it`. The figure draws only its parts: a stretch of the sentence that no part covers (a comma, a word you left uncoloured) disappears from the picture, so cover the whole sentence, `role: muted` for what you do not colour. The taught word in a `sentence` figure («never», «nunca») is material: it raises no `W-ABSOLUTE`.

**Parity.** The Italian must say what the target says, no more, no less: the same paragraphs and list items, the same `___` blanks, the same formulas and digits,
the same bold words, the same colour roles (`[[subject:...]]` in both texts; the Italian one may say `[[subject|it:...]]`) and the same `[[g:..]]` terms
(`E-LANG-PAIR-SHAPE`). A translation that is the target text copied (`E-LANG-TRANSLATION-COPY`), that is not Italian (`E-LANG-TRANSLATION-LANG`), a target text
that holds Italian words (`E-LESSON-LANG`), two equal target strings with two different Italian ones in one block (`E-LANG-PAIR-CONFLICT`), a translation with no
target (`E-LANG-PAIR-ORPHAN`) and a `_en` pair in a lesson without the flag, or a `_en` in a spanish lesson (`E-LANG-BILINGUAL-FLAG`) are refused. Two equal target strings with two Italian versions: a warning (`W-LANG-PAIR-CONFLICT`) up to 3 words, an error beyond; a step that repeats the exercise `final` with another Italian is a warning too. Two equal target texts whose Italian has the same words (a full stop, a capital letter or markup does not make another translation) are no conflict. A short text made of words that both languages share («La tilde», «La persona», «Haber cambia con la persona»; at most 6 words, each an easy word of the language or in the glossary / `teaches_*`, no `el`, `los`, `que`, no letter Italian lacks) with the same text in the Italian is no copy.

**The topic's title in the course map is not yours.** `title_en|es` of the topic in the course map belongs to the **course revision** (the orchestrator's `banco course` work), never
to the lesson or the topic file: ignore `W-TOPIC-LANG-MIXED` when it names only that title (it clears when the course revision has the pair). The lesson's own `title_*` is yours.

**Level.** The target text is held to the target lint (`E-READ`: at most 12 words a sentence; `W-LANG-LEVEL`: the first 3000 words, the glossary, `teaches_en` /
`teaches_es`, the common given names); the Italian to the Italian lint (25 words, `W-GULPEASE` on the translated core prose). The budgets (words a card,
500 core words) count the target text. A `[[en:..]]` span inside English text is redundant (`W-LANG-SPAN-REDUNDANT`) unless it marks a unit the lesson discusses
(a glossary term, a `teaches_en` word); the Italian text keeps its `[[en:..]]` spans for English words quoted in Italian. The check is by lemma, so a regular inflection of a word of the list needs no entry in `teaches_en|es`; the same holds for what the lesson teaches (a form of a `teaches_en|es` word or of a glossary term is matched by its stem: `teaches_es: [limpiar]` covers «limpié»), for an irregular form, read as its verb («slept», «ate», «fui»: `config/banco/lexicon/{en,es}_irregular.txt`) and for the A2 school words (exam, piano, guitar, homework: `{en,es}_school.txt`). A `word_parts` form such as `writ|ing` is read as the joined word («writing»), never as its pieces. The wrong side of a `mistake` (`wrong_en|es`) is a misspelling on purpose and is not read for the level; its `right_en|es` is. A quotation in «...», “...” or "..." is not counted in the 12-word cap.

**Never a leak by translation.** The student can always open the Italian: a question whose Italian text is the answer (a «translate this» check whose Italian
prompt is the key, vocabulary matching whose Italian side gives the answer) is a flaw even if no check refuses it; the reviewer files it as `translation_leak`.
The Italian of an `explain`, a `message` and a `solution` is shown only after the answer, like the target text.

**Limits and wording the checks keep catching (D-402, round 6).**

- **Caps.** The `final_en|es` of a `try` exercise (the short final answer) is at most 120 characters (`E-SCHEMA`): a longer result is a sentence in the solution, not the final. An item's `teaches_en|es` holds at most 40 words (see `banco brief show practice-item`).
- **Every target word in Italian text is quoted or a span.** «is, are» bare in an Italian sentence is refused as not Italian (`E-LANG-TRANSLATION-LANG`): write «is, are» or `[[en:is]]`. The same for `[[es:..]]` in a spanish lesson.
- **Never «X takes Y» for «with X, use Y».** «The verb takes -s» says the verb owns an ending; say what the student does: «With he, she or it, add -s». The same for a preposition («after "depend", use on», never «depend takes on»).
- **A hint restates the rule; it never counts or names the mistakes.** «Look at the verb after he/she/it» is a hint; «You made two mistakes: the -s and the order» is a judge that gives the key away. This holds for the hints of a check, of an exercise and of an item.
- **A message after a wrong answer names the mistake, not the right word.** «Here the verb has no -s» names it; «Write play» is the key.
- **An example step's `tag` prints a chip above a blank step.** The chip is on the page before the student answers, so a `tag` must not give the answer (a faded step tagged «+ -s» tells him what to type).
- **Two checks in one exercise** (`checks:`) get their «a)», «b)» from the page: never write the label in a prompt (`W-CHECK-LABEL-DOUBLED`).
- **Spanish persons rule** (a spanish lesson, said the same way every time): «¿El sujeto es yo y otra persona? Es nosotros. ¿Es tú y otra persona, sin yo? Es vosotros. Yo solo y tú solo no cambian.»

**An `E-LESSON-BLOCK` refusal names the line of the bad key** (not the block's opening fence) when the YAML gives the key a line; the plain-text fields of a figure (`alt_*`, the `note_*` and `question_*` of a figure, in both languages) refuse `[[..]]` markup: quote with «...».

Names in sentences are common given names (Tom, Amy, Lucía), never the student's or his household's.

## Colour roles, icons and verbs

Roles of the palette (`config/banco/lesson_palette.yml`; the carrier says how a role is told apart without
colour). Every subject also has `highlight` (cambia), `correct` (giusto), `wrong` (non ancora), `muted` (secondario).

- math: `unknown` (incognita), `known` (numero), `left` (primo membro), `right` (secondo membro), `coefficient`
  (coefficiente, with an icon).
- italian: `predicate` (predicato), `subject` (soggetto), `complement` (complemento), `object` (complemento
  oggetto), `time` (tempo), `cause` (causa), `purpose` (fine), `agent` (agente), all with an icon.

Icons (`config/banco/icons.yml`): only these names, and only with a meaning (`E-LESSON-ICON`). For every subject:
`lightbulb`, `pencil-ruler`, `triangle-alert`, `notebook-pen`, `list-checks`, `telescope`, `compass`, `book-open`,
`info`, `circle-help`, `sparkles`, `map`. Math also: `scale`, `weight`, `brackets`, `arrow-left-right`, `sigma`,
`divide`, `check-check`, `eraser`, `x`, `multiply`, `minus`, `equal`, `plus`, `replace`, `minimize-2`, `ruler`,
`chart-line`, `square-function`, `superscript`, `variable`, `calculator`, `layout-grid`, `move-horizontal`,
`infinity`, `triangle`, `percent`, `pi`. Italian also: `zap`, `user`, `puzzle`, `box`, `clock`, `milestone`, `target`,
`user-round`, `map-pin`, `link`, `highlighter`, `repeat`, `git-branch`, `quote`, `pen-line`, `undo-2`,
`message-circle-question`. Do not use an icon only to decorate.

Step verbs (`tag`, with their Italian label and icon, in procedures, example steps and solution steps):

- math: `develop` (Sviluppa), `move` (Sposta), `add` (Somma), `subtract` (Sottrai), `multiply` (Moltiplica),
  `divide` (Dividi), `verify` (Verifica), `cancel` (Elimina), `substitute` (Sostituisci), `simplify` (Semplifica).
- italian: `predicate` (Trova il predicato), `ask` (Chiedi chi? che cosa?), `agree` (Controlla l'accordo), `mark`
  (Segna le parti), `turn` (Gira la frase), `decide` (Decidi).

## Correctness

Every number of examples, checks, exercises and solutions is yours to get right and the reviewer recomputes them
in exact arithmetic. A diagram must say what the text says. A rule of language or science must hold in standard
usage with its common exceptions; every "sempre", "mai", "solo" is checked against a counterexample before you
write it. A fact that depends on the textbook is written neutrally or left out. If a programme line is unclear or
looks like a transcription error, do not guess: report it to the teacher and leave the skill out.

## The cycle

1. `banco lessons list --subject KEY` shows the lessons, their rules version, reviews and send-backs.
2. `banco lesson open KEY` writes `lesson.md` and `.base` into a folder under `$TMPDIR/banco-work/`. For a topic
   whose latest revision is `banco.lesson/1`, `banco lesson open KEY --schema 2` writes a draft in this format,
   converted from it: the content is yours to rewrite into cards, with a visual on every idea. A new lesson has no
   revision yet: start the folder yourself.
3. Edit, then `banco lesson submit DIR --dry-run` until it exits 0, then `banco lesson submit DIR`. A finding says its `place` from 1 («card 7, block 2»: the numbers `lesson grade` and the page use) and begins its message with it; its `field` is the JSON pointer, which counts from 0 (`/cards/6/blocks/1`). An identical
   file replays the latest revision, unless a `page` block with `revision: latest` now has a newer page to pin: then it is a new revision. `E-STALE-BASE` means someone submitted first: open again.
4. After a stored revision, the server draws every card in its own browser and checks it (`lesson status REV`
   shows the result: an exception, a label too long for its diagram, text under the student's size, a card
   wider than a phone). Fix the data, not the checker. Every exercise of «Prova tu» and every closed part (a
   «Mostra il testo», a «Descrizione») is drawn and checked too; an error says its `state` (`ex3` is exercise 3).
   `banco lesson shots REV --dir D` downloads the screenshots (named `revREV-card-NN_...`, one more per exercise, `revREV-card-NN-ex3_...`, so a shared folder keeps every revision's files): look
   at your own cards at 390 pixels wide (a phone) before you ask for a review. The time of the render grows with the
   pictures it takes (90 s plus 2 s for each, at most 600 s). A render that failed on its **time limits alone** (every error
   `E-LESSON-RENDER` «timeout:») is the server's limit, never your cards: the server draws it again by itself, with a wait,
   up to three times; do not cut cards or exercises for it, and when it stays failed ask at once with
   `banco lesson render REV --retry` (only for a render that timed out; `lesson status` says `timeout_only`).
5. A reviewer of another model reads it (`banco lesson-review open|submit`, see that brief). Read the result with
   `banco lesson status REV`. Answer by a new revision that fixes what they say; a new revision needs its own
   review. Then answer every blocker and major finding (D-313): `banco findings list --lesson KEY --open` lists
   them, each with its id `L<review>-<n>` (also in `lesson status`), and `banco findings respond ID --file
   response.json` (use `--dry-run` first) sends one of two answers. `{"stance": "lesson_right", "note_it": "..."}`:
   the lesson is right, and the note is a short proof the teacher can check. `{"stance": "fixed", "revision_id": N,
   "note_it": "..."}`: a later revision of the same lesson fixes it, and the note says what changed. The note is
   Italian, at most 700 characters, sentences of at most 25 words (`E-READ`); it may name an error code (`W-MATCHING-JUDGE-ROWS`). Use an author session that did not review the lesson. Your
   answer never closes the finding: the teacher reads it beside the finding and decides in the browser. A minor finding you will fix at the next revision may instead be answered `{"stance": "noted", "note_it": "..."}` («Annotato per la prossima revisione», D-411): no revision, a blocker or major is refused, and the finding stays open.
6. The lesson belongs to a topic (`banco topic submit`, see the topic brief). The teacher reads the whole topic
   and approves it in the browser.

## Public repository

The code and these briefs are public. Lessons live in the database, but anything you write into a file or a
report the repository can see is public. No name of the student or of the household, no school, no city, no
exam-session details, no programme text beyond the fragments of your refs. Say "the student" and "the teacher".

The direction of an accent (è/é, à/á…) is never tested and never makes an answer wrong (D-296); a missing accent and an apostrophe for an accent still count.
