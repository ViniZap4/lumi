# lumi charts: a fenced block that points at data

- Status: **normative** for the web, Apple and TUI clients, the server and the publish mirror. Written 2026-12-06 from the "Gráficos" item of `docs/BACKLOG.md`.
- Builds on `docs/SPEC-SHEETS.md` (evaluator, CSV, pivot, canonical value text), `docs/SPEC-OPS.md` (registry, planners), `docs/SPEC-PROJECTS.md` (`project.status` velocity, `sprint.status` burndown), `docs/SPEC-DATES.md` (`agenda.read`), `docs/SPEC-LFM.md` §4 (reserved syntax), `docs/DESIGN-LANGUAGE.md` (§2 colour, §6 motion, §7 accessibility), `docs/PERF-BUDGETS.md`, `docs/SPEC-SLIDES.md` §5 (live embeds) and `docs/SPEC-ESPELHO-SELADO.md` (publish mirrors).
- Keywords MUST / SHOULD follow RFC 2119.

## 0. TL;DR

1. A chart is a fenced `chart` block with a small YAML body. The block holds the **definition**, never the data; the data stays in the sheet, CSV, table, project or agenda it points at (§1).
2. Data extraction is one **pure function** `extract(def, loader, ctx) → Chart` shared by TS, Swift and Go, built on the sheets evaluator and held to `spec/vectors/charts` (§2, §3).
3. Output is a **normalised series JSON**. Every renderer (SVG, TUI characters, static publish) draws from that JSON and nothing else (§3).
4. Web and Mac render SVG with theme tokens, an entry animation and a table fallback (§4). The TUI draws sparklines and bar characters (§5).
5. Slides embed charts live; publish mirrors render them statically from the data already in the published notes (§6, §7).
6. A visual editor writes the block through one op, `chart.set`, as a minimal ranged edit (§8).
7. No code, no remote data, closed query set, hard size limits (§9).

## 1. Format

### 1.1 What exists today

| Piece | Where | Relevance |
|---|---|---|
| Sheet notes, pivot, CSV | SPEC-SHEETS §1.5, §2, §5 | The primary sources; the evaluator already yields typed values. |
| GFM tables | `table-reader.ts`, SPEC-LFM tables | A table in any note is a source. |
| Project reads | `project.status` (`velocity`), `sprint.status` (burndown) | Computed, never stored; charts call the same ops. |
| Agenda | `agenda.read` (SPEC-DATES §3.2) | Dated task counts per day. |
| Live embeds | `transclusion/`, SPEC-SLIDES §5 | Read-only host for a block inside another view. |
| Reserved syntax | SPEC-LFM §4 | Unknown fences render as code; `chart` joins the reserved list with "renders as plain code in 1.x", pinned by `vectors/lfm/reserved.json`. No LFM bump. |

### 1.2 The block

````markdown
```chart
v: 1
type: bar                 # bar | line | area | pie | donut | scatter
title: Gastos por categoria
source: "Financeiro/Orçamento.md"   # see §1.3
x: Categoria
y: [Total]                # one or more columns (series)
agg: sum                  # sum|count|avg|min|max|countd|none (default none)
sort: {by: y, order: desc}
limit: 8
options:
  stacked: false
  legend: auto            # auto|top|bottom|none
  labels: true
  y_min: 0
  format: "0.0"           # canonical number text, SPEC-SHEETS §3.8
```
````

Rules:

1. The body is a **strict YAML subset** (scalars, flow lists and maps, comments; no anchors, tags or multi-line values), at most 8 KB. A parse error renders the block as plain code with a one-line diagnostic chip, never a blank.
2. `v` is optional and defaults to `1`. Unknown keys are preserved on rewrite and ignored on read (forward compatibility).
3. `type`, `source` and the fields of §1.4 are the only required keys; everything else has a default.
4. The block renders where it stands. A note may hold up to 20 chart blocks (the transclusion embed limit); the rest render as code.

### 1.3 Sources

`source` is exactly one of:

| Form | Meaning |
|---|---|
| `"."` | The first table of this note (a sheet's table, or a plain GFM table). |
| `"Pasta/Nota.md"` | A book-relative path (extension kept: `.md`, `.csv`; `#Seção` allowed): the same note as the matching wikilink form below. **The form lumi writes** (source picker, "Criar gráfico", `chart.set`; owner decision 2026-12-08: lumi never writes wikilinks); every row below accepts it in place of `[[Nota]]`. |
| `"[[Nota]]"` | The first table of that note (read, hand-written or from Obsidian). A sheet note is evaluated; cached values are used if evaluation is skipped by limits. |
| `"[[Nota#Seção]]"` | The first table under that heading (same fragment resolver as transclusion). |
| `"[[Nota]]"` plus `table: 2` | The Nth table of the note (1-based). |
| `"[[dados.csv]]"` | A CSV note (SPEC-SHEETS §2); the delimiter is detected, the first row is the header. |
| `"[[Nota]]"` plus `range: "A1:D9"` | An A1 range of a sheet; the first row of the range is the header. |
| `{pivot: Nome}` | The computed output of a `lumi-pivot` block in this note or in `[[Nota]]` (`from:`). |
| `{query: name, args}` | One of the closed queries of §1.5. |

Missing note, unreadable note (permission, sealed, remote offline) and ambiguous names yield an **error state** (§3.3), never stale data.

### 1.4 Mapping

- `x`: a header name (case-sensitive) or a 1-based column index. For `scatter` it is numeric; for `line` and `area` it is ordered (number, date token per SPEC-DATES §1, or text kept in source order); for `bar` it is categorical; `pie` and `donut` use `x` as the label.
- `y`: a header or a list of headers. Each becomes a series. `pie` and `donut` take exactly one.
- `series`: optional header whose distinct values split one `y` into several series (long format). Mutually exclusive with a multi-column `y`.
- `agg`: groups rows by `x` (and `series`) and aggregates `y`. `none` draws rows as they are (required for `scatter`, default for `line` when `x` is unique).
- `sort`: `{by: x|y|<header>, order: asc|desc}`. Default: source order. `limit: N` keeps the first N after sorting; for `pie`/`donut` the remainder folds into one "Outros" slice (`other: true`, default).
- Non-numeric `y` cells count as missing; an error cell (`#DIV/0!`) is missing and flagged. Missing points break a `line` and are skipped elsewhere.

### 1.5 Closed queries

No free query language. A query is a name plus args, mapped to an existing read op, and its result is a table:

| Query | Args | Columns | Backing read |
|---|---|---|---|
| `project.velocity` | `project`, `sprints? = 6` | `Sprint`, `Estimativa` | `project.status.velocity.sprints[]` |
| `sprint.burndown` | `sprint` (path) | `Dia`, `Restante`, `Ideal` | `sprint.status` |
| `project.issues` | `project`, `by: status\|lane\|epic` | `Grupo`, `Total` | `issue.list` grouped |
| `agenda.count` | `from`, `to`, `by: day\|week\|month`, `done? = false` | `Período`, `Tarefas` | `agenda.read` |

New queries are added only through a registry entry with a vector; a client MUST show "consulta desconhecida" for any other name.

## 2. Data extraction

1. `extract(def, loader, ctx) → Chart | {error}` is pure: the caller supplies `loader(ref) → Table | null` (sheet cells, CSV rows, GFM table, query result), exactly the `loader` of SPEC-SHEETS §3.7, plus `ctx {now, tz, locale}`.
2. Sheet and pivot sources go through the **same evaluator package** as the sheets (`web-client/src/lib/sheets/`, `apple-client/Sources/LumiKit/Sheets/`, `spec/go/sheets`); charts add `charts/extract` beside it (`lib/charts/`, `LumiKit/Charts/`, `spec/go/charts`, vendored by `scripts/sync-spec.sh`). No second parser for cells, dates or numbers.
3. Number and date reading follow SPEC-SHEETS §3.4 and SPEC-DATES §1 (locale never changes a stored value). Sheet cells are read only by SPEC-SHEETS §3.4, never by locale; for plain GFM tables and CSV sources only, `1.234,5` is read when `locale` says so and the column is consistently so.
4. Determinism: groups order by `sort`, then first appearance; floats are rounded to 12 significant digits before output; `now` is only read by `agenda.count` and `sprint.burndown` and is part of the vector input.
5. A chart over a sheet evaluates it (SPEC-SHEETS §1.5 rule 1: lumi never reads a formula cell's cache when it can evaluate). Cached values are used only where evaluation is impossible (a limit hit, the public reader); they may lag the formulas until the next cache write (SPEC-SHEETS §4.5).
6. Dependencies are reported (`deps: [noteId]`), so a live chart re-extracts only when a source note changes (coalesced to one frame, ≤ 1 per 100 ms).

## 3. Normalised series JSON

````json
{
  "v": 1,
  "type": "bar",
  "title": "Gastos por categoria",
  "x": {"kind": "category", "label": "Categoria", "values": ["Papel", "Tinta"]},
  "series": [
    {"name": "Total", "values": [37.5, 80], "missing": []}
  ],
  "format": "0.0",
  "options": {"stacked": false, "legend": "auto", "labels": true},
  "stats": {"rows": 2, "points": 2, "truncated": false},
  "table": {"headers": ["Categoria", "Total"], "rows": [["Papel", "37.5"], ["Tinta", "80"]]}
}
````

- `x.kind` is `category`, `number` or `time` (ISO dates; `time` values are ISO 8601 strings). Scatter points are `{x, y}` pairs in `series[].points`.
- `table` is the **accessible fallback**: the same data as canonical text (SPEC-SHEETS §3.8). Every renderer can show it, and the published HTML includes it.
- `pie`/`donut` series values are non-negative; negatives are dropped and counted in `stats.dropped`.
- Colours are **not** in the JSON. Series index `i` maps to the theme (§4.2).
- Keys are emitted in the order above, numbers in canonical text form, so JSON is byte-comparable across implementations.

### 3.3 Error states

`{"error": code, "detail": ...}` with `code` one of `no_source`, `forbidden`, `no_column`, `no_numeric`, `parse`, `too_large`, `unknown_query`. Clients map each to a localised one-line chip with a jump-to-source action; the same codes are vector cases.

## 4. Rendering (web and Mac)

### 4.1 SVG

- Rendered as inline SVG (web: `lib/charts/render.ts` to Svelte; Mac: SwiftUI `Canvas` or `Path` with the same layout function). Layout is pure `layout(chart, size) → geometry` and shared by the vectors for tick values (nice ticks, 1-2-5 steps).
- Size: the width of the prose column, height `aspect: 16/9` by default (`options.height` 120 to 600). Responsive: re-layout on resize, never re-extract.
- Axes use hairlines (DESIGN-LANGUAGE §5), tabular numerals, at most 8 x ticks (thinned, never rotated), 5 y ticks. Direct labels replace the legend when there are 4 or fewer series and room.
- Hover or focus shows a value card (same glass as the hover card); on the keyboard, `Tab` enters the chart and `h/l` move across points, `j/k` across series, `Esc` leaves.

### 4.2 Theme tokens

- Series colours come from the oklch ramps of DESIGN-LANGUAGE §2 (`--chart-1` to `--chart-8`, derived from the accent plus hue steps tuned for colour-blind separation and 3:1 contrast against the paper in light and dark). More than 8 series fold the tail into one muted "Outros".
- Text, axes and gridlines use existing `--fg-muted` / hairline tokens, so every one of the 12 themes works with no per-theme chart code.
- Colour is never the only channel: pie and donut slices carry labels or leader lines; line series differ by end label; scatter series by marker shape when two or more.

### 4.3 Motion

- Entry: bars grow from the baseline, lines draw by stroke offset, areas fade in under their line, pie and donut sweep, scatter points stagger in (≤ 8 ms apart, capped 240 ms total). Named spring "settle", ≤ 220 ms per element, whole sequence ≤ 400 ms, never blocks input.
- Data change: values morph with the glide spring (FLIP on bars, path interpolation on lines); a remote-driven change gets the remote-edit flash on the changed marks only.
- Off when `prefers-reduced-motion` or the app's Reduce Motion is set: the final frame appears at once. Charts off-screen do not animate until they intersect.

### 4.4 Accessibility

- The SVG has `role="img"`, `aria-label` = title plus a generated one-sentence summary ("Barras, 2 categorias, maior: Tinta 80"), and `aria-describedby` pointing at the table fallback.
- A "Ver como tabela" toggle swaps the chart for the `table` as a real `<table>` (web) or an accessibility table (Mac); VoiceOver and screen readers always get the table.
- Focus ring on the active point; contrast and non-colour cues as §4.2.

## 5. TUI

- A chart renders in the preview as characters: bar and pie as horizontal bars (`█▉▊▋▌▍▎▏`, fixed width = pane), line, area and scatter as a sparkline (`▁▂▃▄▅▆▇█`) per series with min, max and last values, and a legend of series names.
- A chart that cannot fit in the pane falls back to the table (§3 `table`). Colour uses the theme's 12-colour mapping when available, else monochrome with distinct fills.
- `--json` and piped output emit the normalised JSON. The TUI is read-only for charts; the block is edited in `$EDITOR` or by `lumi op chart.set`.
- Goldens live in `ui/testdata/golden/chart_*.golden`, rendered from the same vector inputs.

## 6. Slides

- A chart block in a slide, or `![[Nota#Gráfico]]` pointing at a note whose only content is the block, is a live embed (SPEC-SLIDES §5): read-only, no focus, fitted to the stage, entry animation on first reveal of its slide and per fragment step.
- Over a presentation, hover cards and edit affordances are off; the value card shows only on explicit pointer move in the editor view.
- Export (PDF, static HTML) renders the SVG with the final frame and the table fallback as hidden text for PDF tagging.

## 7. Publish mirrors and sealed books

- A published note carrying a chart block is rendered **statically on the server** from the data the viewer is already allowed to see: the published note's own table, or a source note that is itself in the published scope. The output is the SVG plus the table fallback as `<details>`, with no script.
- Data leakage rule: extraction runs with the **publish filter** as `loader`. A source outside the published scope yields the `forbidden` chip with no data, no title of the source, no counts; queries (`project.*`, `agenda.count`) are not evaluated for anonymous readers and render the chip.
- The public reader (`src/public/`) never fetches anything for a chart and sets no cookies; the SVG uses CSS variables from the published theme.
- Sealed (E2E) books: extraction happens only on clients that hold the key; the server never sees data and renders nothing. A sealed book's publish is not supported (unchanged).
- The chart's rendered text counts toward the publish note's size budget; a chart whose output exceeds 256 KB degrades to the table.

## 8. Editing

### 8.1 Op

One registry entry (`lumi-ops/1`, `kinds: ["markdown","sheet"]`, `scope: note`, `caps: ["note.edit"]`, `destructive: false`):

| Op | Args | Edits |
|---|---|---|
| `chart.set` | `{at: line\|"new", def: Partial<Def>, after?: line}` | Rewrites only the YAML lines whose value changed inside the block at `at`, or inserts a new block (with blank-line padding) after `after`/the cursor. Unknown keys and comments are preserved. Inverse is the exact reverse edit. |
| `chart.read` | `{at}` | Result: the normalised JSON (read-only; used by agents and the TUI). |

`result` of `chart.set` returns `{from, to}` offsets of the block. Planners are TS, Swift and Go ports held to `spec/vectors/charts/ops.json`.

### 8.2 Visual editor

- A pane view (not a modal): `Space c` in a note opens "Gráfico" beside the note when the cursor is in a chart block, or creates one on a table under the cursor. Fields: type, source picker (notes with tables, CSVs, queries), x, y, series, aggregation, sort, limit, options. A live preview is the real renderer.
- Every change calls `chart.set`, so each gesture is one minimal ranged edit and one undo unit (origin `lumi:op`, SPEC-SHEETS §4.5). Typing in the Source view also updates the preview; no field is lost by switching.
- "Criar gráfico" in the sheet view and on a GFM table's context menu pre-fills source and first numeric columns. `Space c` joins SPEC-KEYMAP (`spec/vectors/keymap` updated in the same change).

## 9. Security, limits and performance

1. **No code, no network.** The YAML subset has no expressions; the only computation is the closed aggregation set and the closed queries. A chart never fetches a URL, an image or a font; `source` accepts only book-relative paths, wikilinks, `.`, pivot references and closed queries.
2. **Permissions.** Extraction uses the viewer's `note.read` per source note and the federated book's capability ceiling; a denied source is the `forbidden` chip. An AI agent may `chart.read` only within its token scope (SPEC-AI).
3. **Limits** (book settings may lower, never raise): 100 000 source rows read, 5 000 plotted points (a `line` or `scatter` beyond that is decimated by min-max bucketing and `stats.truncated` is true), 8 series, 200 categories (rest folded), 8 KB definition, 20 charts per note, extraction wall time 150 ms (then `too_large`).
4. **Output text** (titles, labels, series names) is escaped in SVG and in the TUI; control characters are stripped. Titles are text only, no markdown.
5. **Performance** (PERF-BUDGETS): extraction and layout of 1 000 points ≤ 16 ms, first paint of a chart with entry animation ≤ 1 frame of work, 60 fps during animation, charts lazy-load as one chunk (`charts` ≈ ≤ 25 KB gz, no charting library; hand-written layout over SVG), off-screen charts do no work until visible. Typing in the note never re-extracts a chart whose sources did not change.

## 10. Clients and rollout

| Client | Capability |
|---|---|
| Web | Render, editor pane, table fallback, slides embed, public reader static render. |
| Apple | Render (SwiftUI), editor sheet, accessibility table, slides embed. |
| TUI | Characters, JSON output, no editor. |
| Server | Extraction in Go for publish mirrors, `chart.set`/`chart.read` in the executor. |

Waves:

- **C0 (spec and vectors).** `spec/vectors/charts`, Go reference `extract` and `layout`, reserved-list entry in SPEC-LFM §4, registry bump with `chart.*`. Gate: vectors green in Go.
- **C1 (web render).** Block render, bar, line, area, pie, donut, scatter; sources `.`, `[[Nota]]`, CSV, sheet range; table fallback; motion; themes.
- **C2 (editor and ops).** `chart.set`, visual pane, keymap, undo; Mac render and editor.
- **C3 (queries, slides, TUI).** `project.*`, `agenda.count`, slides embed, TUI characters.
- **C4 (publish).** Static server render with the publish filter; leakage tests.

## 11. Tests

- **Vectors `spec/vectors/charts`** (shared by Go, TS, Swift; skip when `spec/` is absent, as `ops.vectors.test.ts`): `extract.json` (definition + tables → normalised JSON, including GFM, CSV, sheet range, pivot, missing values, folding, decimation), `queries.json` (stub reads → table), `layout.json` (ticks and geometry for fixed sizes), `errors.json` (every §3.3 code), `ops.json` (`chart.set` text in/out and inverse), `yaml.json` (accepted and rejected body forms). A case is `{name, def, tables, ctx, expect}`.
- Render tests: web snapshot of SVG per type and theme (light and dark), reduced-motion final frame, `aria` attributes, table toggle; Apple offscreen renders for the same cases; TUI goldens.
- Security tests: no network access during extract or render (stubbed fetch throws), `forbidden` for a source outside publish scope with no data in the HTML, escaping of hostile titles, size-limit behaviours.
- Property test: `chart.set` followed by its inverse restores the text byte for byte; `extract` of a table equals `extract` of the same data as CSV.

## Decisions to confirm

1. **Fence language `chart`** (as the backlog says), not `lumi-chart`. Books written in wave C1 will carry it; renaming later needs a migration op. Obsidian renders it as code unless the Charts plugin is installed, whose `chart` syntax differs.
2. **Closed query set** (§1.5) instead of a general query language: adding a query is a registry change, but a block naming a query that later changes shape is a format change.
