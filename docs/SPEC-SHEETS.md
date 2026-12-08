# lumi spreadsheets: live sheets in git-readable text

- Status: **normative** for the web, Apple and TUI clients and the server. Written 2026-12-06 from the "Planilhas" item of `docs/BACKLOG.md`. Open decisions are listed at the end and need the owner's answer before wave S1 ships.
- Extends `docs/SPEC-OPS.md` (registry, planners), `docs/SPEC-KEYMAP.md` §4.2 (`Space |`), `docs/SPEC-LFM.md` (reserved syntax), `docs/SPEC-DATES.md` (date tokens), `docs/PERF-BUDGETS.md`, `docs/CRDT-CLIENT-PROTOCOL.md` (ranged ops). It is consumed by the future charts spec (BACKLOG "Gráficos").
- Keywords MUST / SHOULD follow RFC 2119.

## 0. TL;DR

1. A **sheet** is a markdown note whose body holds a GFM table plus one fenced `lumi-formulas` block. Cells keep their cached values in the table, so any markdown reader, Obsidian, `git diff` and the TUI read a correct sheet without evaluating anything (§1).
2. **Plain `.csv` files** are first-class but separate: opened, edited and saved byte-preserving (delimiter, quoting, EOL, BOM), with no formulas. A CSV can be imported into a sheet and a sheet exported to CSV (§2).
3. Formulas are a **small, closed, pure language** (arithmetic, comparisons, a fixed function list, A1 refs, ranges, cross-sheet and cross-note refs). One spec, one set of vectors (`spec/vectors/sheets`), three evaluators: TS, Swift, Go (§3).
4. Every edit is a **minimal ranged edit** on the note text through new ops in `lumi-ops/1` (`sheet.cell.set`, `sheet.row.insert`, `sheet.col.insert`, `sheet.sort`, …). lumi clients always **show evaluated values** and never write cached values on the live path; the cache in the table is refreshed by **one writer per note** (the server for bound books), so concurrent editors never race on derived cells (§4.5).
5. Pivot tables are a **definition block** plus a computed, read-only output table (§5).
6. No formula can run code, reach the network, read a file outside the book or loop forever. Size and time limits are normative (§6).
7. Web and Mac get the full editor; the TUI reads, recalculates and does simple edits (§7).

## 1. Format decision

### 1.1 What exists today

| Piece | Where | Relevance |
|---|---|---|
| GFM table editor | `web-client/src/lib/table-ops.ts`, `table-commands.ts`, `table-editor.ts`, `table-grid.ts`, `table-live.ts`, `table-keys.ts`; vectors in `table-ops.vectors.test.ts` | Tab/Enter re-align, `Space \|` row/column/align/sort, an editable grid in Live and Reading; one minimal multi-hunk edit and one undo unit per gesture. Tables inside lists and quotes are left alone. |
| Keymap | `docs/SPEC-KEYMAP.md` §4.2, `Space \|` group (`o/O d y j/k a/i D h/l < = > s/S f`), only when `state.table` is true | A sheet MUST reuse these keys; new keys only in the same group (§4.4). |
| Table view note | `lumi-view: table` frontmatter, `TableViewPane`; `docs/SPEC-PROJECTS.md` §4 | A computed read-only table over a folder's frontmatter. Precedent for a view declared in frontmatter and for a read-only output. |
| Note views | `note-views.ts` registry (Kanban, Canvas, table view) with a Source switch | A sheet registers as one more note view. |
| `.canvas` | JSON Canvas 1.0, a note of `kind: canvas` in the registry (`kinds` field, SPEC-OPS §3), edited as multi-hunk line diffs | Precedent: a non-markdown text file is a normal note with its own view and ops. |
| Attachments | `PUT/GET/DELETE /api/vaults/:vault/files/*path` (SPEC.md "Files", `server/docs/FILES.md`), `LUMI_MAX_FILE_MB` | Opaque bytes, no CRDT, last-writer-wins by change log. Wrong store for live editing. |
| Reserved syntax | `docs/SPEC-LFM.md` §4 | Unknown code fences render as code blocks in every renderer; a new fence language needs no LFM bump. |
| Ops | `docs/SPEC-OPS.md` §3 registry contract, §4 planner `plan(text, args, ctx) → {edits, inverse, result}` | Sheet ops are ordinary registry entries. |

### 1.2 Candidates

**(a) `.csv` plus a sidecar formulas file** (`budget.csv` + `budget.formulas.yaml`).

- Git diff: good on the CSV, but one logical change touches two files.
- Interop: Excel and Obsidian open the CSV; the sidecar is lumi-only.
- CRDT: two documents, two lineages, no transaction across them. A row insert must shift references in the second doc.
- Round-trip: a rename or move of one file orphans the other. Needs a pairing rule and a repair tool.

**(b) A markdown note with a GFM table and a fenced `lumi-formulas` block.**

- Git diff: good. The table is line-per-row; the formulas block is line-per-cell.
- Interop: renders as a normal table in Obsidian, GitHub, every lumi renderer and the TUI; the block shows as code. Excel can paste the table. Cached values mean no evaluator is needed to read.
- CRDT: one note, one lineage, one transaction. The cost: derived values live in shared text, so who writes them must be controlled or concurrent recalcs collide (two clients replacing the same `37.5` merge as `5050`); §4.5 makes the cache single-writer. Reuses `table-ops` machinery, ranged ops, undo units, search, links, backlinks, embeds, templates, frontmatter, publish mirrors and the git books spec (`docs/SPEC-GIT.md`) unchanged.
- Round-trip: a markdown table cannot hold a newline or a multi-line cell; pipes need `\|`. Cells are inline markdown. These limits are acceptable for a "sheet of numbers and short text".

**(c) A single `.sheet.csv`-style file with formulas inline** (`=SUM(A1:A3)` cells, RFC 4180 quoting).

- Git diff: good; a single file. The formula is the cell, so a cached value is missing: readers without an evaluator see `=SUM(A1:A3)`.
- Interop: Excel opens it, but writes formulas as text or drops them; there is no cached value, so every consumer must evaluate. Obsidian shows raw text.
- CRDT: a new non-markdown note kind with its own parse of quoting, newlines in cells, BOM and EOL. Every cell edit is a ranged edit inside a quoted field; a quote or comma typed in a cell changes escaping of neighbouring text. Fragile under concurrent edits.
- Round-trip: lossless if the file is kept byte-exact, but any structural rewrite risks re-quoting.

### 1.3 Comparison

| Criterion | (a) csv + sidecar | (b) md table + block | (c) inline csv |
|---|---|---|---|
| Git-diffable (one logical change = one hunk area) | partial (2 files) | yes | yes |
| Readable without lumi (values visible) | CSV yes, formulas no | yes (cached values) | no (formula text) |
| Obsidian / GitHub render | CSV no | yes | no |
| Excel / Sheets import | yes (CSV) | paste or export | yes, formulas lost or text |
| CRDT minimal edits, one lineage | no (two docs) | yes | yes, but quoting couples cells |
| Reuse of existing table editor and ops | low | high | none |
| Multi-line cells | yes | no (`<br>` convention only) | yes |
| Size ceiling | file | note (see §6) | file |

### 1.4 Recommendation

**Adopt (b) as the sheet format.** It is the only candidate where the file is complete and correct for a reader that never evaluates a formula, where git sees line-per-row changes, and where the CRDT, search, links and sync need no new store. Plain `.csv` files are handled separately (§2) rather than made the sheet format; (a) and (c) stay as documented alternatives and as a possible later "sheet as `.csv` + sidecar" export target (§2.5).

### 1.5 The sheet note

A note is a sheet if its frontmatter has `lumi-view: sheet` (allow-listed, like `lumi-view: table`) **or** its body has exactly one fenced `lumi-formulas` block. The frontmatter key picks the view; the block is the formulas. A note with the block but no key opens as markdown and offers "Abrir como planilha".

````markdown
---
title: Orçamento
lumi-view: sheet
---

| Item  | Qtd | Preço | Total |
| ----- | --: | ----: | ----: |
| Papel | 3   | 12.5  | 37.5  |
| Tinta | 2   | 40    | 80    |
| Soma  |     |       | 117.5 |

```lumi-formulas
v: 1
D2: =B2*C2
D3: =B3*C3
D4: =SUM(D2:D3)
```
````

Rules:

1. **The table is the cache.** Every cell with a formula holds a computed value, rendered by the canonical writer (§3.8), written only by the cache writer (§4.5). Cells without a formula are literal. A reader that ignores the block is correct as of the last cache write; lumi clients never read a formula cell's cache when they can evaluate (they evaluate and show the result).
2. **The block** is a line-oriented `address: source` list, one formula per line, preceded by an optional `v: 1` line. Writers insert a new line at its sorted position (column then row: `A1, A2, B1`), but readers accept any order (concurrent inserts can interleave). If an address appears twice, the **last** line wins and the grid flags the duplicate; the next `sheet.cell.set` on that address removes it. Blank lines and `#` comment lines are allowed and preserved. No YAML anchors, no multi-line values; a formula that does not fit one line is invalid (§6).
3. **Header row.** Row 1 of the sheet is the table header row; sheet rows start at the first body row, so `A1` is the **header cell** of column A. (Decision 2 offers the alternative.)
4. **Addresses are positional** (`D2` is column D, second row of the table including the header). The block is rewritten by every structural op so addresses stay correct (§4.2).
5. **Several tables.** Only the first table after the frontmatter is the sheet. Further tables are plain markdown. A second sheet per note is not supported; use a second note and cross-note refs (§3.6).
6. **Disagreement.** If a cached cell differs from the evaluation (hand edit in `$EDITOR`, git merge, Obsidian, a cross-note source that changed), lumi shows the evaluated value at once, and the cache is corrected by the next cache write (§4.5). **Opening or rendering a sheet never writes** (SPEC-LFM §4 rule). A formula cell edited by hand in the table (cache changed, formula untouched) is a hand edit of the cache and is overwritten; the UI says so once.
7. **Formula in the table.** A cell whose text starts with `=` in the table, with no entry in the block, is promoted to a formula on first open by an explicit prompt, never silently (it may be literal text from Obsidian).

LFM 1.x renders the block as a code fence today and the table as a table; no LFM bump is required. The `lumi-formulas` and `lumi-pivot` (§5) language tags are added to the reserved list in SPEC-LFM §4 in the S0 change, with "renders as plain code in 1.x", and the `reserved` vectors pin it. Only the sheet note view gives them meaning; the markdown Reading view of a sheet note renders them as code.

## 2. Plain `.csv` files

### 2.1 Store

A `.csv` file is a **note of kind `csv`** (like `.canvas`): it lives in the book's notes tree, is edited through the CRDT as text, mirrored to disk by the same debounced mirror, and appears in the explorer. It is not an attachment: `files/*path` is last-writer-wins bytes with no live editing, and a CSV worth editing is worth merging. (Decision 3: a `csv` size ceiling above which the file stays an attachment.)

Server work (today `internal/notes` accepts only `markdown` and `canvas` kinds): a `csv` kind with id `<slug>.csv`, written verbatim with no frontmatter exactly as `storage/fs.WriteNote` writes `.canvas` bodies, under the same `domain.MaxNoteBodyBytes` (4 MiB) cap.

### 2.2 Byte preservation

The CRDT text of a CSV note **is the file, decoded as UTF-8 with nothing normalised**: a BOM stays as a leading U+FEFF, `\r\n` stays `\r\n`, a missing final newline stays missing. The FS mirror writes the text back as UTF-8, so an untouched file round-trips byte-identically with no side record. Every client MUST keep it that way: no LFM §2.1 normalisation, and a Source view whose editor would fold `\r\n` (CodeMirror's default line separator) is configured to keep `\r` as text (as for CRLF boards, SPEC-OPS §4.5). The dialect is **re-detected from the text** on every parse (deterministic, so all clients agree):

| Property | Detected | Preserved on save |
|---|---|---|
| BOM | leading U+FEFF | kept or absent exactly as read (it is text) |
| Encoding | UTF-8 only; a file that is not valid UTF-8 is not a `csv` note and stays an attachment (no guessing) | UTF-8 |
| Line ending | first record terminator, `\r\n` or `\n`; mixed files keep each row's own terminator | per record |
| Final newline | present or not | as read |
| Delimiter | `,` `;` `\t` `\|` by consistent column count over the first 50 records; ties favour the one in the filename hint (`.tsv` = tab) | as read |
| Quoting | RFC 4180 (`"` doubles to `""`; fields with delimiter, quote, CR or LF are quoted) | **per field as read**: a field quoted in the source stays quoted, an unquoted field stays unquoted unless an edit makes quoting necessary |

An edit to one field changes only that field's bytes (and, if its quoting becomes necessary or unnecessary, only that field's quotes). Untouched records are never re-serialised. Sort and other structural ops rewrite records but copy each record's source bytes, including its terminator.

### 2.3 Editing

The CSV view is the sheet grid (§4) with no formula bar: cells are literal text. Typing `=SUM(...)` in a CSV cell is stored as that text, never evaluated (it round-trips to Excel as text). Ops are the same `sheet.cell.set`, `sheet.row.insert`, … planners with `kinds: ["csv"]`; each planner operates on the CSV text through a record-aware tokenizer instead of the GFM one. A CSV with ragged rows is shown padded; padding is virtual and never written.

### 2.4 Import and export

- **Import** (`sheet.import`, §4.3): CSV or TSV text (pasted, dropped, or from a `.csv` file in the book) becomes a new sheet note (§1.5). Values are written literally, numbers are not reformatted (`007` stays `007`), the first record becomes the header row. Cells starting with `=`, `+`, `-` or `@` stay text (§6.4).
- **Export** (`sheet.export`): a sheet or `kind: csv` note becomes CSV text with **cached values** (no formulas), RFC 4180, `,` delimiter, `\r\n`, UTF-8 without BOM by default; an option picks `;` and BOM (for Excel in pt-BR locales). Export of a sheet writes a new `.csv` note next to it or downloads it; it never overwrites without confirmation.
- Cells starting with `=`, `+`, `-`, `@` in an **export** are prefixed with `'` only when the option "proteger contra fórmulas" is on (default on for download, off for in-book copies), to avoid CSV injection when opened in Excel.

### 2.5 Alternatives kept

A later wave MAY offer "formulas as `.csv` + `.formulas` sidecar" as an export for tools that want both files, never as the live format.

## 3. Formula language

### 3.1 Principles

1. **Closed and pure.** The language has no user-defined functions, no names beyond the table in §3.5, no side effects, no I/O and no clock except where `ctx` supplies it (§3.5 date functions).
2. **Deterministic.** Same `(sheets, ctx)` gives the same values byte for byte in TS, Swift and Go. Numbers are IEEE 754 binary64; the canonical writer fixes the text form (§3.8).
3. **One spec.** This section plus `spec/vectors/sheets/*.json` define the language; the three implementations are held to the vectors (§7.3).

### 3.2 Syntax

```
formula   = "=" expr
expr      = cmp
cmp       = concat [ ("=" | "<>" | "<" | "<=" | ">" | ">=") concat ]
concat    = add { "&" add }
add       = mul { ("+" | "-") mul }
mul       = pow { ("*" | "/") pow }
pow       = unary { "^" unary }          ; left associative, as Excel
unary     = [ "-" | "+" ] postfix
postfix   = primary [ "%" ]
primary   = number | string | bool | ref | range | call | "(" expr ")"
call      = NAME "(" [ expr { "," expr } ] ")"
```

- **Stored form vs typed form.** The block always stores `,` as argument separator and `.` as decimal point. In a pt-BR UI the formula bar shows and accepts the localised form (`;` separators, `,` decimal: `=ROUND(B2*1,5; 2)`) and translates to the stored form on commit; it never stores the localised form. A UI in English uses the stored form.
- Numbers: decimal `.`, optional exponent. Strings: `"..."` with `""` for a quote. Booleans: `TRUE`, `FALSE`. Function names are case-insensitive on input and stored upper-case.
- Whitespace between tokens is ignored; the canonical writer emits none except after commas.

### 3.3 References

- **Cell** `B7`, absolute markers `$B$7`, `B$7`, `$B7` (kept for the UI and for copy semantics; evaluation ignores `$`). Columns `A`..`ZZZ`, rows 1.. (limits in §6).
- **Range** `B2:D9` (rectangular, normalised so start is top-left); whole column `B:B` and whole row `3:3` resolve to the used extent (so `B:B` includes the header cell, which aggregates skip as text).
- **Named columns** are not supported in S1 (the header text is data, not a name); see decision 6.
- **Cross-sheet, same note**: not available (one sheet per note, §1.5).
- **Cross-note**: `[[Orçamento]]!D4` and `[[Orçamento]]!B2:B9`, using the wikilink resolution of SPEC-LFM §3.7 (title, path, alias; `[[pasta/nota]]`), **within the same book only**, then `!` and a cell or range. A bracketed link that does not resolve to a sheet, CSV or plain-table note of this book is `#REF!`. A heading or block suffix is not allowed.
- References are by **position** at evaluation time. Structural ops rewrite same-note refs (§4.2). **Cross-note refs are not rewritten when the other note changes shape**; they follow the position, and the UI shows a "referência pode ter mudado" chip on a cached value whose source note's structural version moved (decision 7).

### 3.4 Types, coercion and errors

Value types: `number`, `text`, `bool`, `date` (a number with a date flag from §3.5), `empty`, `error`.

- A table cell is parsed as a literal by (after trimming padding): empty to `empty`; `TRUE`/`FALSE` to bool; `^[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?%?$` to number (`%` divides by 100); the SPEC-DATES §2 canonical forms `YYYY-MM-DD`, `YYYY-MM-DD HH:MM`, `YYYY-MM-DDTHH:MM` to date; else text. Nothing relative (`hoje`, `+3d`) and nothing locale-dependent is read, so a literal never depends on the clock or the reader's language. Thousands separators and the decimal comma are not read in the file: `1,5` and `1.000,5` are text. The pt-BR grid accepts `1,5` as input and writes `1.5`; a cell typed elsewhere as `1,5` is shown with a "texto, não número" marker and offered a one-gesture fix. (This differs from the plain-table sort of SPEC-LFM §3.15, which guesses pt-BR numbers; inside a sheet `Space | s` runs `sheet.sort`, which uses these rules.)
- Arithmetic coerces `empty` to 0, bool to 0/1; text that is not a number gives `#VALUE!`. `&` coerces anything to its canonical text. Comparison of unlike types follows number < text < bool as Excel. Text compares by Unicode scalar values after Unicode simple case folding (no locale collation, so TS, Swift and Go agree); `UPPER`/`LOWER` use simple case mapping; `LEN`, `LEFT`, `RIGHT` count Unicode scalar values (not UTF-16 units, bytes or graphemes). The vectors pin non-ASCII cases.
- Aggregates (`SUM`, `AVERAGE`, `MIN`, `MAX`, `COUNT`) over a range **skip** text, bool and empty; passed directly as an argument, a number-like text coerces.

| Error | Written as | Raised by |
|---|---|---|
| `#REF!` | `#REF!` | reference outside the sheet or to a missing / unreadable / non-sheet note |
| `#DIV/0!` | `#DIV/0!` | division or modulo by zero, `AVERAGE` of nothing |
| `#VALUE!` | `#VALUE!` | wrong operand type, wrong argument count |
| `#NAME?` | `#NAME?` | a function name not in §3.5 |
| `#CYCLE!` | `#CYCLE!` | the cell is part of a reference cycle (within one sheet or across notes) |
| `#NUM!` | `#NUM!` | result not finite, domain error (`ROUND` digits out of range) |
| `#PARSE!` | `#PARSE!` | the source text does not parse; the block keeps the source verbatim |
| `#LIMIT!` | `#LIMIT!` | a limit of §6 was hit (depth, range size, steps) |

Errors propagate: any operation with an error operand yields that error (the leftmost). `#CYCLE!`, `#PARSE!` and `#LIMIT!` are lumi tokens (Excel has no equivalent); a literal cell holding an error token is text. `IF` evaluates only the chosen branch, so an error in the other is not raised. An error cell is written to the table as its token and the sheet stays editable.

### 3.5 Functions (S1 set, closed)

| Group | Functions |
|---|---|
| Math | `SUM`, `AVERAGE`, `COUNT`, `COUNTA`, `MIN`, `MAX`, `ROUND(x, digits)`, `ABS`, `FLOOR`, `CEILING`, `MOD`, `POWER`, `SQRT`, `INT` |
| Logic | `IF(cond, a, b)`, `AND`, `OR`, `NOT`, `IFERROR(x, fallback)` |
| Text | `CONCAT`, `LEN`, `UPPER`, `LOWER`, `TRIM`, `LEFT`, `RIGHT`, `TEXT(value, pattern)` with a small pattern set (`0`, `0.00`, `0%`, `yyyy-mm-dd`) |
| Lookup | `COUNTIF(range, crit)`, `SUMIF(range, crit, [sum_range])`, `VLOOKUP(key, range, col, exact)` (exact only in S1: `exact` MUST be `FALSE`/omitted-as-exact, approximate match is `#VALUE!`) |
| Dates | `DATE(y, m, d)`, `YEAR`, `MONTH`, `DAY`, `WEEKDAY`, `DAYS(end, start)`, `EDATE`, `TODAY()`, `NOW()` |

- Criteria in `COUNTIF`/`SUMIF`: a literal, or a comparison prefix (`">10"`, `"<>x"`); no wildcards in S1.
- **Dates** read and write the SPEC-DATES §2 canonical forms: a date is the day count since 1899-12-30 (Excel serial; no 1900 leap-year bug, serials before 1900-03-01 differ from Excel and the vectors say so) with a flag; arithmetic on dates is day arithmetic. `TODAY()`/`NOW()` read `ctx.now` in `ctx.tz` = the book's `timezone` setting (SPEC-DATES §5), never the device zone, so every client and the server agree. They are the **only** non-pure inputs, and the evaluator MUST take them from `ctx`, never a clock. A sheet containing them is "volatile": clients re-render at open and at midnight in `ctx.tz`; the cache is refreshed only when the cache writer runs for another reason (§4.5), never by a timer, so time alone never produces a git change (decision 5). `NOW()` is cached at minute precision.
- No `INDIRECT`, `OFFSET`, `HYPERLINK`, `WEBSERVICE`, `IMPORT*`, `RAND*`, `EVAL`, array formulas or lambdas, now or later without a spec revision.

### 3.6 Recalculation

1. Parse every formula once into an AST; build the dependency graph of cells (ranges are edges to a rectangle, not to each cell).
2. Cross-note refs add nodes `(noteId, address)`. A note is loaded through the session pool when a ref is read; evaluation never writes to a note it did not start from.
3. Evaluate in topological order; every member of a strongly connected component (including a self-reference, and cycles across notes) is `#CYCLE!`; cells that depend on a cycle get `#CYCLE!` by propagation. Detection is on the static graph (`IF` branches count), so the result never depends on evaluation order. Evaluation of a cell is memoised per recalculation.
4. **Incremental**: a changed cell marks its transitive dependents dirty; only those are re-evaluated. A full recalc happens on open and after any structural op.
5. Writing back is the cache writer's job only (§4.5): only cells whose canonical text changed produce edits. Recalculation is idempotent: a second pass over its own output yields no edits.
6. Cross-note depth is at most 8 and at most 32 distinct notes per recalculation; beyond that `#LIMIT!`.

### 3.7 Evaluator interface

```
parse(source) → Ast | {error: "#PARSE!", at: int}
evaluate(sheet: Sheet, loader: (ref) → Sheet | null, ctx: {now, tz, locale}) → Result
Sheet  = { cells: Cell[][], formulas: {addr: source} }
Result = { values: {addr: Value}, changed: {addr: text}, deps: {addr: [noteId]} }
```

Pure, no I/O: the caller supplies `loader`, scoped to what the evaluating principal may read (§6.1). A CSV note or a plain GFM table loads as a `Sheet` with no formulas; this `Sheet` is the `Table` that SPEC-CHARTS §2 `extract` receives from the same loader. The same interface is implemented as `web-client/src/lib/sheets/` (TS), `apple-client/Sources/LumiKit/Sheets/` (Swift) and `spec/go/sheets` vendored into the server and the TUI by `scripts/sync-spec.sh` (Go), as for ops.

### 3.8 Canonical value text

The writer is part of the spec because the cache is written to git and must be byte-identical from TS, Swift and Go:

- **Numbers**: round to 15 significant digits (rounding the exact binary64 value, as `%.15g` / `toPrecision(15)`), then strip trailing zeros and a trailing `.`; `.` decimal, no thousands separators; `-0` prints `0`; plain notation for `1e-7 ≤ |x| < 1e21`, otherwise `d.ddde±N` (`1.5e-9`, `2e+21`); not finite is `#NUM!`. So `=0.1+0.2` caches `0.3`.
- `ROUND(x, n)` rounds half away from zero on that 15-digit decimal form (`ROUND(2.675, 2)` = `2.68`, as Excel), not on the binary value. `SQRT` is IEEE (correctly rounded); `^`/`POWER` with an integer exponent use binary exponentiation, other exponents the host `pow`; differences below the 15th digit vanish in the writer and the vectors avoid ties.
- A formula result never carries a percent format: `=B2/C2` caches `0.25`; use `TEXT(x, "0%")` for `25%`. Literal cells are never rewritten by recalculation, so an authored `25%` stays.
- Booleans `TRUE`/`FALSE`; dates `YYYY-MM-DD`, with a time `YYYY-MM-DDTHH:MM` only if the value has a fraction; text as is, with `|` escaped as `\|` and a newline as `<br>`; errors as §3.4 tokens.
- **Display** is separate: the pt-BR grid shows `1.234,5` and `25/12/2026`-style locale formatting; the file, the Source view, exports and the vectors always hold the canonical text.

## 4. Editing

### 4.1 Live model

A sheet is edited as the **note's text**. The view is a grid over the parsed table and block; every gesture produces one transaction of minimal ranged ops on that text (CRDT protocol §6: never replace-all; the grid reuses `live-text*.ts` and `undo-unit.ts` like Kanban and Canvas). The CRDT carries no cell model, so a TUI in `$EDITOR`, Obsidian or git can edit the same note.

**Padding (deliberate exception to SPEC-LFM §3.15 "what formats").** A cell write (grid input, `sheet.cell.set`, a cache write) replaces only that cell's text and its own trailing padding: the new text is padded to the old cell width when it fits, otherwise the cell simply grows. It never re-pads other rows, and Tab/Enter in the sheet grid do not re-align. Reason: re-aligning a column rewrites every row of it, so two people typing in different rows of one column would rewrite each other's lines (duplicated or lost padding, larger diffs, conflicting hunks in git). The canonical layout of §3.15 is written only by an explicit gesture: `Space | f` (`table.format`), Source-view Tab/Enter (the existing table editor), and structural ops (`sheet.row.*`, `sheet.col.*`, `sheet.sort`), which touch only lines whose text changes. Padding is never significant: the parser strips it.

### 4.2 Ops (registry entries, `kinds: ["sheet","csv"]` unless noted)

All are planners `plan(text, args, ctx) → {edits, inverse, result}` as SPEC-OPS §4; `scope: note`, `caps: ["note.edit"]` (reads: `note.read`). The registry bump adds the kinds `sheet` (a markdown note that is a sheet by §1.5, as `board` is a markdown note that is a board) and `csv` to SPEC-OPS §3 and §4.2. Names follow the registry's `<area>.<noun>.<verb>` pattern (`canvas.node.add`), so they never clash with a future generic table op. On a sheet, the `Space |` commands of SPEC-KEYMAP §4.2 (`table.row.add`, `table.col.move`, …) dispatch to these ops.

| Op | Args | Edits | `destructive` | Notes |
|---|---|---|---|---|
| `sheet.cell.set` | `{addr, value}` (`value` starting with `=` sets a formula, otherwise a literal) | a literal: the one table cell, plus deleting its block line if it had a formula; a formula: the one block line (insert or replace) only. Never any other cell's cache | no | `value: ""` clears. Idempotent. |
| `sheet.cell.setMany` | `{cells: [{addr, value}]}` | one hunk per touched row plus block lines | no | paste and fill; one undo unit |
| `sheet.row.insert` | `{at, where: "above"\|"below", count?}` | new table lines; block lines for rows below renumbered | no | same-note refs shift (below) |
| `sheet.row.delete` | `{at, count?}` | removes table lines and their formulas | yes | refs into deleted rows become `#REF!` |
| `sheet.row.move` | `{from, to}` | swaps lines | no | |
| `sheet.col.insert` | `{at, where, count?, header?}` | every row gains a cell; delimiter row; block addresses re-lettered | no | `table-ops` column insert |
| `sheet.col.delete` | `{at, count?}` | as above | yes | refs become `#REF!` |
| `sheet.col.move` | `{from, to}` | | no | |
| `sheet.col.align` | `{at, align}` | delimiter row only | no | as `table.align` |
| `sheet.sort` | `{col, order, range?}` | reorders row lines; block lines of moved rows rewritten | no | stable, header stays, empty last; typed comparators of §3.4 (numbers, then text by case-folded code point, …), not the pt-BR guessing of LFM §3.15. A formula moves with its row and its relative row refs shift by the row's displacement (as Excel); refs from other cells into the range are **not** rewritten |
| `sheet.recalc` | `{}` | cache cells whose canonical text changed | no | the cache writer's planner (§4.5); idempotent |
| `sheet.read` | `{range?}` | none, `read: true` | no | evaluated typed values plus canonical text, `{header, rows, errors, deps}`; the data source of SPEC-CHARTS and MCP reads |
| `sheet.import` | `{text, delimiter?, name}` | creates a note (`scope: multi`, `caps: note.create`) | no | §2.4 |
| `sheet.export` | `{format: "csv", ...}` | `read: true`, returns text | no | §2.4 |
| `sheet.pivot.set` | `{definition}` | the pivot block (§5) | no | |
| `sheet.pivot.materialize` | `{block, target: "below"\|"note"}` | a plain GFM table (§5) | no | `note` target: `scope: multi`, `note.create` |

Filtering is view state in the grid, not an op, and is never written to the file in S1.

**Reference rewriting.** For `sheet.row.*` and `sheet.col.*` (sort: see its row above), every same-note reference in the block (and in any pivot definition) is rewritten in the same edit set so the inverse restores both. Rules: a ref moves with its target; a range grows or shrinks with inserts and deletes inside it; a ref to a deleted cell is written as `#REF!`; `$` markers are preserved. Fill/copy of a formula (`sheet.cell.setMany` from the UI) shifts relative refs like Excel and leaves `$` parts. A structural op renumbers every block line below the change, so its diff grows with the formula count. Known limitation of positional refs in shared text: a formula written concurrently with a structural op by another person (offline, or in the same instant) keeps the address it was typed against, and the person who wrote it fixes it (the evaluated value is visible at once).

**Addresses in ops** use A1 (`D2`); the registry `$defs` adds `cellAddr`, `rangeAddr`, `colRef`. Errors use SPEC-OPS §6 codes plus `sheet.bad_address`, `sheet.out_of_range`, `sheet.not_a_sheet`.

### 4.3 One example

```
sheet.cell.set {"addr":"B2","value":"4"}          (web client, origin lumi:op, one undo unit)
  | Papel | 3   | 12.5  | 37.5  |   →   | Papel | 4   | 12.5  | 37.5  |
  edits (UTF-16 offsets into the note): { from: <B2>, to: <B2>+1, insert: "4" }
  inverse: the same, with "3"
  result: { changed: ["B2"], dirty: ["D2","D4"] }   the grid shows D2 = 50, D4 = 130 at once

sheet.recalc {}                                      (server cache writer, ~2 s later, origin op:recalc)
  | Papel | 4   | 12.5  | 50    |      | Soma  |     |       | 130   |
  edits: "37.5" → "50" (padded to width 5), "117.5" → "130"
```

One hunk from the person, two from the writer; no realign, no block change.

### 4.4 Keyboard

The sheet reuses SPEC-KEYMAP §4.2 verbatim inside the grid and the source table: `Tab`/`Shift-Tab`/`Enter` move between cells (no re-align in the grid, §4.1), `Space | o/O d y j/k a/i D h/l < = > s/S f` map to `sheet.row.insert`, `sheet.row.delete`, row duplicate (`sheet.cell.setMany` on a new row), `sheet.row.move`, `sheet.col.insert`, `sheet.col.delete`, `sheet.col.move`, `sheet.col.align`, `sheet.sort` and `table.format`. Additions use only keys free in that group (`f` is already `table.format`); SPEC-KEYMAP and `spec/vectors/keymap` change together:

| Keys | Mode | Op | Notes |
|---|---|---|---|
| `Space \| r` | N (table, sheet) | re-evaluate now; in a local or sealed book also `sheet.recalc` (§4.5) | |
| `Space \| /` | N (table, sheet) | filter prompt | view only |
| `Space \| p` | N (table, sheet) | `sheet.pivot.set` dialog | |
| `Space \| e` | N (table, sheet) | `sheet.export` | |
| `=` | grid, cell focused | enter formula editing | the formula bar is a one-line editor with vim insert/normal, `Esc` commits to the cell |
| `Ctrl-a` / `Ctrl-x` on a number | grid | `sheet.cell.set` +1/−1 | as vim |

The grid is keyboard-complete: `hjkl` cell cursor, `0`/`$` row start/end, `gg`/`G` column ends, counts, `i`/`a`/`Enter` edit, `x`/`d` clear, `y`/`p` copy and paste a rectangle (`v` visual selection), `u` undo. The mouse has click, drag-select and a fill handle. Reduce Motion rules of DESIGN-LANGUAGE apply to any cell flash.

### 4.5 Cache writer, undo and origins

The cache is derived data in shared text. If every client wrote it, two clients recalculating the same cell concurrently would each replace `37.5` with `50`, and the CRDT keeps both inserts (`5050`); clients with different inputs (a cross-note source one of them has not synced, `TODAY()` across midnight) would overwrite each other forever, and every Viewer opening a sheet would produce writes. So:

1. **Clients never write formula caches on the live path.** A gesture writes only what the person changed (a literal cell, a block line, a structure). The grid shows evaluated values immediately; a formula cell's cache is never read by a client that can evaluate it.
2. **Bound books: the server is the single cache writer per note.** The `wsync` hub holds the note's doc; when the note has been quiet for the FS-mirror debounce (about 2 s) after any update whose origin is not `op:recalc`, it runs the Go evaluator (`spec/go/sheets`) as the book (cross-note refs within the book), plans `sheet.recalc` and applies the edits in one transaction with origin `op:recalc`, before the FS mirror writes, so the file on disk and in git carries fresh caches. Its own update does not re-trigger it, and a second pass is empty (idempotent), so there is no feedback loop. The same applies after `/ops`, `/diff` (TUI) and `fswatch` merges, which reach the same doc. Server SHOULD also re-cache sheets of the book whose cross-note `deps` include the flushed note (at most 32 per flush). `op:recalc` is added to SPEC-OPS §10.5 as a server-only origin; no credential can claim it.
3. **Local-only books**: the one client is the only writer; it applies `sheet.recalc` on the same idle debounce with an origin its UndoManager does not track.
4. **Sealed books**: the server cannot evaluate, and automatic client writes would race. Caches are written only by an explicit `Space | r` (`sheet.recalc` by one person) and by export. Between those the file's caches may be stale; lumi views are not (rule 1).
5. **Residual race**: a person typing a literal into a formula cell while the writer replaces that cell's cache can merge both texts; the person sees the merged literal at once and undoes or retypes. The debounce makes this window small.
6. **Undo.** One gesture is one undo unit (`undo-unit.ts`) and only reverts the user's own edits (CRDT protocol §6). Cache writes are never in anyone's undo stack; after an undo the writer re-derives the caches.
7. **Origins.** Edits made by an op carry `lumi:op` on the live path and `op:<client>` / `ai:<runtime>` headless (SPEC-OPS §10.5); cache writes carry `op:recalc`. Headless writes (agents, CLI) go through `POST /ops` and changesets; `sheet.row.delete` and `sheet.col.delete` are `destructive` and wait for human approval for `lpk_` agents (SPEC-AI).
8. **Concurrency summary.** Different cells: disjoint ranged edits, merged by the CRDT, one cache write afterwards. Same cell: CRDT text merge, as for any text. A formula edited while someone edits values: the block line and the table cells are disjoint ranges; the writer evaluates the merged state once.

## 5. Pivot tables

A pivot is a **definition block** and a **computed, read-only output**.

````markdown
```lumi-pivot
source: "Financeiro/Orçamento.md"   # a sheet, csv or table note of this book: a book-relative path (what lumi writes) or a wikilink (read), quoted; or "." for this note
rows: [Categoria]
cols: [Mês]
values:
  - {field: Total, agg: sum}
  - {field: Item, agg: count}
filter: "{Qtd} > 0"
sort: {by: Total, order: desc}
```
````

- **Definition**: the block is YAML (strict subset: scalars, flow lists and maps, no anchors), at most 16 KB. Fields name header texts of the source (case-sensitive). `agg` is one of `sum`, `count`, `avg`, `min`, `max`, `countd`. `filter` uses the formula language over header names in braces (`{Qtd} > 0`) and is validated with the same parser.
- **Output**: computed, never stored in the CRDT as cells. A pivot is rendered in the view under the sheet as a read-only table (with totals row and column). The Source view shows only the block. `sheet.export` of a pivot exports the computed table.
- **Materialise**: an explicit op `sheet.pivot.materialize` writes the current output as a plain GFM table in a new note (or below the block). That table is then ordinary markdown that no longer updates.
- **Pivot on a CSV source** works the same; `source` may be a `.csv` note.
- Evaluation uses the same evaluator package and the same limits (§6); results are deterministic (groups ordered by `sort`, then by first appearance). Vectors live in `spec/vectors/sheets/pivot.json`.
- The pivot is a **note view feature**, so Apple and web render it; the TUI shows the output as a table preview (§7).
- Interactive "drag fields" authoring is a UI over `sheet.pivot.set`; the file stays the source of truth.

## 6. Security, limits and performance

### 6.1 Execution model

1. **No code.** The evaluator interprets the AST of §3.2 and calls only the §3.5 builtins. It has no `eval`, no dynamic function lookup by arbitrary name (a name not in the table is `#NAME?` before any dispatch), no reflection, no regular expressions from user input (only fixed `COUNTIF` criteria).
2. **No network, no filesystem.** Functions that fetch (`WEBSERVICE`, `IMPORTDATA`, `HYPERLINK`) do not exist. The only cross-document read is a `[[note]]!A1` resolved by the host through `loader` for a note the **current user can already read**. A cross-note ref to a note without `note.read` is `#REF!`, not a leak: the error carries no title or size.
3. **No external links.** A cell is text; `=HYPERLINK` is absent; a literal URL in a cell renders under the normal markdown link rules (sanitised by DOMPurify), never auto-fetched. Favicons go through the existing proxy only.
4. **CSV injection.** Import never promotes a text cell starting with `=`, `+`, `-` or `@` to a formula (§2.4); export protects on request (§2.4).
5. **Agents and taint.** A formula written by an agent is a write like any other. Evaluation during an `lpk_` run uses a loader limited to the token's scope: a cross-note ref outside it is `#REF!` for that run, and values read from other notes taint the run as any read does (SPEC-AI).
6. **Sealed books.** A sealed book's sheets are evaluated on the client only; the server never sees formulas or values, and `/ops` on a sealed book is refused as for any note op.
7. **Publish mirrors** serve the markdown with cached values; formulas blocks are included only if the owner's publish scope includes them (default: stripped, values stay). The public reader never evaluates. A cached cell whose formula reads a note **outside** the publish scope is published as `#REF!` (home applies this in the same filter that strips the block), so the cache cannot leak an unpublished note.
8. **Privacy.** Cross-note refs resolve inside one book, and book roles grant `note.read` book-wide, so a cache written by the server exposes nothing a reader of the sheet could not read directly. Client-side evaluation runs as the viewing user; pivots likewise.

### 6.2 Limits (normative defaults; book settings may lower, never raise)

| Limit | Default |
|---|---|
| Rows per sheet note | 5 000 (hard 10 000) |
| Columns | 52 (`A`..`AZ`; hard 702) |
| Cells | 100 000 |
| Note size for a sheet | 1 MB (below the server's 4 MiB `domain.MaxNoteBodyBytes`) |
| Formulas per sheet | 5 000 |
| Formula source length | 1 000 characters |
| AST depth | 64 |
| Range size in one reference | 100 000 cells |
| Cross-note depth / distinct notes | 8 / 32 |
| Evaluation steps per recalculation | 2 000 000 (counted nodes visited); beyond: `#LIMIT!` for the cells not yet done |
| CSV note for live editing | 2 MB; larger stays an attachment, read-only preview (decision 3) |
| Pivot output cells | 50 000 |

A limit is a **deterministic count**, never a wall-clock timeout, so all three implementations stop at the same cell. Wall-clock guards (a worker that is killed) are additional and only surface "cálculo interrompido", never a different value.

### 6.3 Performance budgets

New rows for `docs/PERF-BUDGETS.md` §3 (tier **warn** until two stable weeks, then **block**; reference hardware §1; sizes §2; corpora §4 gets a "5 000-row sheet" and a "100-formula chain" corpus):

| Metric | Budget |
|---|---|
| Cell edit to painted value, 1 000-row sheet, 50 dependents | p95 ≤ 16 ms on web and Mac (the 8.3 ms keystroke budget still holds for the text path) |
| Full recalc on open, 5 000 rows, 5 000 formulas | p95 ≤ 120 ms web, ≤ 80 ms Mac, ≤ 150 ms TUI/Go |
| Incremental recalc after a cell edit | p95 ≤ 5 ms for ≤ 100 dependents |
| Open a sheet to first paint, 5 000 rows | ≤ 250 ms (grid virtualised: rows in view plus 2 screens) |
| Idle | 0 frames; no timers except the volatile-date midnight re-render (no write) |
| Server cache writer | ≤ 20 ms p95 per flush of a 1 000-formula sheet; never on the WS fan-out path |
| Bundle | evaluator + grid in one lazy chunk; ≤ 35 KB gzip for the evaluator; the editor chunk is not loaded for a note without the block |

## 7. Clients, waves and tests

### 7.1 Clients

| Client | Support |
|---|---|
| Web | full: grid view, source view, formula bar, ops, pivot view, CSV open/edit/import/export, hover preview of a cross-note ref (`[[x]]!A1` shows the value) |
| Apple (Mac first) | full, same keys; TextKit 2 source view; SwiftUI grid; L10n pt-BR/en |
| TUI | read: renders the table with evaluated values, shows §3.4 error tokens; `lumi sheet get <note> [A1:B3]`, `lumi sheet set <note> A1 <value>`, `lumi sheet recalc`, `lumi sheet export`; grid view with `hjkl` and `i` to edit a cell; no pivot authoring (it renders the output); no drag/fill. Uses the Go evaluator and `/ops` (REST-only client) |
| Server | the cache writer for bound books (§4.5); evaluates for `/ops` (`sheet.read`, `sheet.recalc`), `lumi-cli` and MCP tools; never stores a second copy of values (the table is the only copy) |
| Public reader | cached values only |

Searching a sheet indexes the cached table text (the markdown is the index); `Space s` search needs no change.

### 7.2 Waves

- **S0 spec and vectors.** This document, `spec/vectors/sheets` (parse, coerce, each function, errors, cycles, cross-note, canonical writer, ref rewriting on each structural op, pivot), Go reference evaluator in `spec/go/sheets`, registry entries and `ops.vectors` cases. Keymap rows.
- **S1 web and server writer.** Server: `csv` note kind, the §4.5 cache writer and `op:recalc` (the Go evaluator already exists from S0). Web: TS evaluator, sheet note view, `sheet.cell.*`/`sheet.row.*`/`sheet.col.*`/`sheet.sort`/`recalc`, undo units, cross-note refs, CSV note kind with byte preservation, import/export, perf rows.
- **S2 Mac.** Swift evaluator, grid, keys, CSV, L10n.
- **S3 server ops and TUI.** Sheet ops in `/ops` and `lumi sheet`, TUI grid, MCP tools from the registry, `lpk_` allowlist entries for `sheet.cell.*`.
- **S4 pivot and charts hand-off.** `lumi-pivot` block and view; expose `sheet.read {range}` (typed values) as the single data source charts consume (the "Gráficos" item); ranges are the chart's data binding.
- **S5 extras (each needs a decision):** `VLOOKUP` approximate, named columns, conditional formats, filters saved in the file.

### 7.3 Tests

- **Vectors first**: each case `{sheet text, args, expected text|values|errors}`; a language is conformant when every vector passes; the TS, Swift and Go runners are in CI (web `sheets.vectors.test.ts` skipping without `spec/` as `ops.vectors.test.ts` does; `swift test`; `go test ./...`).
- **Property tests**: recalc idempotence (second pass is empty), convergence (two Yjs replicas editing different cells and the same cell, then one writer pass: identical text, no doubled caches), ref rewriting round-trip (op then inverse is byte-identical), CSV parse/serialise identity on unmodified records, sort stability.
- **Fuzz**: formula parser and CSV tokenizer on random bytes: never panics, never exceeds limits.
- **Security tests**: CSV injection import/export, cross-note read without `note.read`, tainted `lpk_` writes, cycle across notes, limit hits equal in all three languages.
- **Interop fixtures**: a sheet opened in Obsidian and GitHub renders as a table (checked by the LFM `tables` vectors); a CSV from Excel (BOM, `;`, `\r\n`) round-trips byte-identically with one cell edited.
- **Perf**: harness per PERF-BUDGETS §6 with the new corpora.

## Owner decisions

Status 2026-12-06: the recommended options below are adopted as defaults until the owner reviews them.

1. **Sheet format.** Options: (a) csv + sidecar, (b) markdown table + `lumi-formulas` block, (c) inline `.sheet.csv`. **Recommended: (b).**
2. **Header row and A1.** Options: row 1 is the header (A1 is a header cell) / row 1 is the first body row and the header is outside the grid. **Recommended: the header is row 1, as in the file the user sees.**
3. **CSV as note or attachment.** Options: always a note, always an attachment, note up to a size. **Recommended: a `csv` note up to 2 MB and valid UTF-8, an attachment (read-only preview) otherwise.**
4. **Cell editing on a hand-edited cached value.** Options: evaluator wins silently, evaluator wins with a one-time notice, hand value becomes a literal and drops the formula. **Recommended: evaluator wins with a one-time notice** (the overwrite is the next cache write, §4.5, never an on-open write).
5. **Volatile date functions (`TODAY`, `NOW`).** Options: allow with recalc on open only, allow with a midnight tick, forbid in S1. **Recommended: allow; views re-render at open and at midnight in the book's timezone, but the cache is refreshed only when the note is written for another reason (no timer writes, no daily git churn); mark the sheet volatile.**
6. **Named columns (`[Preço]`) in formulas.** Options: S1, later, never. **Recommended: later (S5); A1 refs only in S1.**
7. **Cross-note ref stability.** Options: positional only with a "may have changed" chip, rewrite on the other note's structural change, refer by header name. **Recommended: positional with the chip; rewriting across notes needs a multi-note transaction that offline replicas cannot guarantee.**
8. **Formulas in publish mirrors.** Options: strip formulas and publish values, publish both, publish nothing. **Recommended: strip formulas, publish cached values.**
9. **Argument separator and locale.** Options: store `,` and accept `;` in pt-BR UI, store per-locale, `;` only. **Recommended: store the invariant form (`,` separator, `.` decimal) and show/accept the localised form (`;`, `,` decimal) in the pt-BR formula bar and grid; per-locale storage would make the same file mean different things.**
10. **TUI scope.** Options: read only, read plus simple edit, full grid. **Recommended: read plus single-cell edit and `lumi sheet` commands; no pivot authoring.**
11. **Who writes cached values.** Options: every client recalculates and writes (the first draft of this spec), the server is the single writer per note, no stored cache (formula cells empty in the file). **Recommended: the server as single writer for bound books, the sole client for local books, explicit only for sealed books (§4.5).** Every-client writing duplicates concurrent cache text in the CRDT and loops between clients with different inputs; no stored cache loses the "readable without lumi" property that chose format (b).
