# lumi projects: task statuses, sprints, milestones, epics and issues over markdown

- Status: **normative** for the server, the TUI/CLI, the web and the Apple client. Written 2026-12-03 (owner request: "implemente mais ferramentas para gerenciamento, como scrum, sistema de sprint, milestone e etc, tornando um bom app para gerenciamento de projetos, rodando em markdown por baixo; e mais opções de marcações como `- [!]`, `- [?]` e diversos outros, tendo um efeito diferente e funcionando como um toggle; pode até ter uma lógica diferente como `- [x!]`").
- Data that proves parity lives in `lumi-spec`: `ops/registry.json` **1.5.0** (`task.setStatus`, `card.setStatus`, `milestone.create`, `epic.create`, `issue.create`, `issue.set`, `issue.list`, `roadmap.read`, the extended `project.status`), `ops/vectors/status.json`, `status-concurrency.json`, `projects.json`, the family `vectors/taskstatus/` and the LFM suite `vectors/lfm/task-status.json` (LFM 1.3). The Go reference is `go/ops/status.go` + `go/ops/projects.go`. Vectors win where they are more precise than this prose.
- Related: `docs/SPEC-OPS.md` §4.3 (meta keys), §5.2 (task addresses), §5.4 (tokens and stamps), §7.2–§7.5; `docs/SPEC-LFM.md` §3.4 (task list items); `docs/SPEC-DATES.md` §3.2 (agenda), §3.4 (recurrence); `docs/SPEC-TEMPLATES.md` (templates and folder rules); `docs/SPEC-PARTE2.md` §5 (Kanban).
- Keywords MUST / SHOULD follow RFC 2119.

## 0. TL;DR

1. **Markers are statuses.** `[ ]` `[x]` `[/]` `[-]` `[>]` `[<]` `[!]` `[?]` `[*]` `["]` `[i]` `[b]` `[I]` `[p]` `[c]` `[l]` come from a per-book registry (Obsidian Tasks custom statuses + the alternate-checkbox convention). Each status has a type (TODO, IN_PROGRESS, DONE, CANCELLED, NON_TASK), a `next` for the click cycle, an icon and a tone.
2. **Compound markers** `[<status><modifier>]` add `!` (importante), `?` (dúvida) or `*` (destaque) on top of a status: `[x!]`, `[/?]`, `[ *]`. A lumi extension; Obsidian shows them as text.
3. **`x` still toggles done.** An open status becomes `x`, a done or cancelled one becomes a space; the modifier stays. A click advances to `next`; a picker sets any status (`task.setStatus` / `card.setStatus`).
4. **A project is a folder of markdown**: `project.md`, `backlog.md`, `sprints/`, `milestones/`, `epicos/`, `notas/`. Frontmatter holds the facts; links in frontmatter tie them together; an issue's sprint and lane are where its card is. Computed things (progress, velocity, health, overdue) are never written.
5. **Reads summarise, ops write minimal edits.** `project.status`, `roadmap.read` and `issue.list` are multi-note reads over the project folder; `issue.create` / `issue.set` / `milestone.create` / `epic.create` write frontmatter and cards with the usual planner guarantees (SPEC-OPS §4).

## 1. On disk

```
<P>/project.md               lumi: project, key, status, owner, cadence, workflow, start, target
<P>/backlog.md               board (lanes Ideias | Pronto | Refinar)
<P>/sprints/2026-S49.md      board, lumi: sprint, start, end, goal, capacity, status
<P>/milestones/<nome>.md     lumi: milestone, title, due, status (aberto | concluído), goal; body = description + checklist
<P>/epicos/<nome>.md         lumi: epic, title, status, milestone (link), owner, color, start, target
<P>/notas/<KEY>-<n> <t>.md   lumi: issue, title, status, assignee, est, due, start, target, epic (link), milestone (link), priority, labels
```

- `project.create`, `sprint.create`, `sprint.plan`, `sprint.close`, `sprint.status` and `card.promote` keep their SPEC-OPS §7.5 meaning. `card.promote` writes `title`/`status`/`due`/`assignee`; into a project (a `<KEY>-<n>` note, 2026-12-03 lead decision) it also writes `lumi: issue` and renders the template with the issue variables `{{key}}`/`{{project}}`, exactly as `issue.create`.
- **Issues** of a project are the notes under the project folder with `lumi: issue`, plus the notes under `<P>/notas/` named `<KEY>-<n>[ <title>].md` for the project's `key` (what `card.promote` creates). `<KEY>-<n>` is the issue key; `n` is the highest number in the book + 1.
- **Links** in frontmatter values are written in `ctx.link_style` (markdown `[GA](../milestones/GA.md)` by default, or the shortest wikilink `[[GA]]`), relative to the note that holds them. Readers accept a markdown link (exact), a wikilink (shortest path, SPEC-OPS §7.8) or a bare name or path matched against the project's milestones/epics (file stem or title, case-insensitive).
- **Cards reference issues by link.** The issue of a card is the first link on its first line that resolves to an issue. An issue's board, lane and sprint are those of its card (the backlog first, then sprints in path order; a later board wins). The `sprint` frontmatter key is allowed (hand-written) but never written by an op.
- **Closed issues, epics and milestones**: the frontmatter `status` closes it when, compared case- and accent-insensitively (NFD without combining marks, lowercased, trimmed), it is one of `done, closed, feito, feita, concluído/concluída, fechado/fechada, resolvido/resolvida, cancelado/cancelada, canceled, cancelled, arquivado/arquivada`, or equals the last (Complete) lane of the `workflow` of the nearest project enclosing the note (`StatusCloses`, shared by `project.status`, `issue.list`, `roadmap.read` and `agenda.read`); or, for an issue, its card is done (a DONE/CANCELLED marker or a `**Complete**` lane). SPEC-DATES §3.2 uses the same rule for every dated note.
- **Estimates**: issue `est` (number), else the card's `[est:: n]`, else 1 (the `sprint.status` rule). Multi-note reads use the issue's `est` for its card; `sprint.status` (single note) keeps reading card tokens only.

## 2. Task statuses ("marcações")

### 2.1 The registry

A book's registry is `task_statuses` in its settings: `vaults.book_settings` for bound books (`GET/PATCH /api/vaults/:vault/settings`), `<book>/.lumi/book.yaml` for local books. Absent or empty = the defaults. Planners receive it as `ctx.task_statuses`.

| Marker | Name (pt-BR) | Type | Next (click) | Icon | Tone |
|---|---|---|---|---|---|
| `[ ]` | A fazer | TODO | `x` | circle | muted |
| `[x]` | Feito | DONE | ` ` | check | success |
| `[/]` | Em andamento | IN_PROGRESS | `x` | half | accent |
| `[-]` | Cancelado | CANCELLED | ` ` | cancel | muted |
| `[>]` | Adiado | TODO | `x` | forward | warning |
| `[<]` | Agendado | TODO | `x` | calendar | info |
| `[!]` | Importante | TODO | `x` | alert | danger |
| `[?]` | Dúvida | TODO | `x` | question | warning |
| `[*]` | Destaque | NON_TASK | `*` | star | warning |
| `["]` | Citação | NON_TASK | `"` | quote | muted |
| `[i]` | Info | NON_TASK | `i` | info | info |
| `[b]` | Marcador | NON_TASK | `b` | bookmark | accent |
| `[I]` | Ideia | NON_TASK | `I` | idea | warning |
| `[p]` | Prós | NON_TASK | `p` | thumbs-up | success |
| `[c]` | Contras | NON_TASK | `c` | thumbs-down | danger |
| `[l]` | Local | NON_TASK | `l` | pin | info |

- `X` reads as `x` (GFM). A symbol outside the registry is an open task named after itself whose `next` is `x` (Obsidian Tasks).
- **Validation** (`ValidateTaskStatuses`, the server's PATCH and local readers): 1–64 entries; each `symbol` one BMP character that is not a line break, `[` or `]`, unique; `type` one of the five; `name` 1–40 characters; `next` names an entry; `icon`/`tone` optional tokens `[a-z0-9-]{1,32}`; the registry MUST contain a TODO space and a DONE `x` (the toggle and GFM depend on them). A local `book.yaml` that fails validation reads as the defaults. `PATCH {"task_statuses": []}` restores the defaults; the view returns the effective list and `task_statuses_custom`.
- **Icons and tones** are theme tokens: each client maps the icon token to its glyph (web/Mac symbol, TUI cell: ☐ ☑ ◐ ☒ » ◷ ! ? ★ ❝ ℹ ⚑ ✦ + − ⌖, ASCII `[x]`-style fallbacks) and the tone to a theme colour (`muted`, `primary`, `accent`, `success`, `warning`, `danger`, `info`, `secondary`).

### 2.2 Markers and compound markers

The checkbox of a markdown task and of a board card is one rule (`ParseCheckbox`): `[` + a status character + an optional modifier + `]`, followed by a space, a tab or the end of the line. The status is any BMP character except a line break, `[` or `]`; the modifier is one of `!` (Importante), `?` (Dúvida), `*` (Destaque), allowed after any status including the space (`[ !]` is an open, important task). `[  ]`, `[abc]`, `[x#]` and `[/]x` are not markers.

- Compound markers are written only when the user picks a modifier; the editor offers them, the toggle keeps them.
- Every marked list line is a task line for addressing (`{h, n}`, SPEC-OPS §5.2), NON_TASK ones included, so an address does not move when a status changes type.
- Degradation: Obsidian renders single-character statuses (with a theme or Tasks) and shows compound markers as text; GitHub shows `[/]` & co as text. A file stays plain markdown.

### 2.3 Behaviour

| Gesture | Effect |
|---|---|
| `x` (reader, editor normal mode, board) / `task.toggle` / `card.toggle` | An open status (TODO, IN_PROGRESS, unknown) becomes the registry's first DONE (`x`); DONE or CANCELLED becomes its first TODO (space). The modifier stays. A NON_TASK marker is refused (`invalid_args`). With `checked`: idempotent. |
| Click / tap on the marker | `task.setStatus {cycle: true}`: advance to `next`. One-character ranged edit, one undo step. |
| Right-click / long-press / `gS` (a task line in the editor, a focused marker in the reader, the focused board card; `g s` stays sync) | A status picker: the book's statuses (icon, name, `[symbol]`) and the three modifiers; picks call `task.setStatus` / `card.setStatus`. |

- **Done-ness**: DONE and CANCELLED count as done for the agenda, burndown, sprint carry, issue progress and `checked` in reads. CANCELLED renders dimmed and struck; IN_PROGRESS shows as "em andamento" in the agenda and Início.
- **NON_TASK** markers are callout-like bullets: no checkbox semantics, not agenda items, never checked by moves into `**Complete**` lanes.
- **Stamps** (when `ctx.stamp`, SPEC-OPS §5.4): entering DONE stamps `✅ today`, entering CANCELLED stamps `❌ today`; leaving DONE removes `✅`, leaving CANCELLED removes `❌`. Changing to a status of the same type stamps nothing.
- **Recurrence** (SPEC-DATES §3.4) triggers only when an item enters DONE from a not-done status; the copy gets the TODO symbol and keeps the modifier (`[x!]` → copy `[ !]`).
- **Reads** carry a status view `{symbol, type, modifier?}` (`note.outline` tasks, `board.read` cards, `agenda.read` items, op results) only when the marker is not a plain `[ ]`/`[x]`/`[X]`; plain books read byte-for-byte as before.

### 2.4 Ops

- `task.setStatus {task, symbol? | cycle?, modifier?}` (markdown) and `card.setStatus {card, symbol? | cycle?, modifier?}` (boards; a card without a checkbox gains `[<symbol><modifier>] `). `symbol` must be in the book's registry; `cycle` advances to `next`; `modifier` is `!`, `?`, `*` or `""` (clear); omitted = keep. `symbol` and `cycle` together are `invalid_args`; at least one of the three is required. Idempotent. Result `{task | card, checked, status?, next?}`.

## 3. Projects

### 3.1 Ops (registry 1.5.0)

| Op | Kind | Does |
|---|---|---|
| `milestone.create {project, name, due?, goal?, description?}` | multi, `note.create` | Creates `<P>/milestones/<name>.md`: `lumi: milestone`, `title`, `status: aberto`, `due?`, `goal?`; body `# <name>` + the description. Name made file-safe (card.promote's rule). |
| `epic.create {project, name, milestone?, owner?, color?, start?, target?, description?}` | multi, `note.create` | Creates `<P>/epicos/<name>.md`: `lumi: epic`, `title`, `status: aberto`, `milestone` (a link to the resolved milestone; unknown → `not_found`), `owner` (without `@`), `color` (`#rrggbb`, `1`–`6` or a tone token), `start`, `target` (`target ≥ start`). |
| `issue.create {project, title, status?, assignee?, est?, due?, start?, target?, priority?, labels?, epic?, milestone?, sprint?, lane?, body?, card?, template?, folder?}` | multi, `note.create` + `note.edit` | Creates `<folder or P/notas>/<KEY>-<n> <title>.md` with `lumi: issue` and the given fields (epic/milestone resolved to links; labels from a list or a comma string, `#` dropped). Unless `card: false`, a card `[<KEY>-<n> <title>](rel.md) ^id` (or the wikilink) goes to the end of the backlog's first lane, or of the named sprint's first lane, or of `lane`; `status` defaults to that lane's title (`A fazer` without a card). The body comes from `template`, else the issues folder's folder rule template (SPEC-TEMPLATES rendering with the issue variables `{{key}}` and `{{project}}`, in the body and the frontmatter; the template's allow-listed frontmatter fills fields the issue leaves empty), else `# <title>` + `body`. With a template, `body` goes at the template's first `{{cursor}}`; else at the end of the first section headed `Descrição` (any level, case and accents ignored); else after the template, past a blank line. Steps: the note, then the card (both inserts). Result `{path, key, board?, card?, template?, rule?}`. Needs a project `key`. |
| `issue.set {issue, field, value}` | multi, `note.edit` | Sets one frontmatter field: `title, status, assignee, est, due, start, target, priority, labels, tags, epic, milestone` (`null` unsets; the same value is a no-op). `status` also moves the issue's card to the lane of that name on its board (case-insensitive; the status takes the lane's spelling; `**Complete**` checks it). `sprint` moves the card (or adds one) to the end of the sprint's first lane, `null` = the backlog, deleting it from its old board (insert before delete) and setting `status` to the lane; it never writes `sprint`. Cards moved across folders keep their relative links. Idempotent. |
| `issue.list {project, open?, sprint?, assignee?, epic?, milestone?, label?}` | multi, read | The project's issues in key order: `{path, key?, title, status?, done, est, assignee?, due?, priority?, labels?, epic?, milestone?, board?, lane?, sprint?}`. |
| `project.status {project, velocity? = 3}` | multi, read | SPEC-OPS §7.5's fields (now with issue-aware sprint sums) plus `milestones[]`, `epics[]` (progress), `issues {total, open, closed}`, `recent_issues` (10 highest keys), `velocity {sprints: [{path, name, done_est}], average}` and `health` for the current sprint. |
| `roadmap.read {project}` | multi, read | `{project, today, key?, title?, start?, target?, from?, to?, sprints: [{path, name, start?, end?, status?, goal?, current?, total_est, done_est}], milestones: [...], epics: [...]}`, each list sorted by its date (undated last), `from`/`to` the span of every date. |
| `project.list` | multi, read | Unchanged. |

### 3.2 Computations

- **Progress** of a milestone or epic: `{issues, done, est, done_est, percent}` with `percent = floor(100·done_est/est)` (0 when `est` is 0). A milestone counts the issues linking it plus the issues of its epics that link no milestone themselves; with no issues, its `percent` comes from its body checklist (`tasks`, `tasks_done`; NON_TASK markers ignored).
- **State** (computed): `concluído` when the status closes it, else `atrasado` when `due` (milestones) or `target` (epics) is before today, else `aberto`.
- **Velocity**: the last `velocity` (1–26) sprints with `status: closed`, by `end` then path; each sprint's `done_est` = Σ estimates of its finished cards (a `**Complete**` lane or a DONE/CANCELLED marker); `average` rounded to 2 decimals.
- **Health** of the current sprint (`start ≤ today ≤ end`, not closed): `{sprint, days, elapsed, days_left, total_est, done_est, expected_est, scope_added, state}` where `expected_est = round2(total·elapsed/days)`, `state` = `on_track` when `done ≥ expected − 10 %·total`, `at_risk` when `≥ expected − 25 %·total`, else `behind`; `scope_added` = Σ estimates of cards whose `➕` is after `start`.

### 3.3 Executor and clients

- The server hands the project ops (`project.status`, `roadmap.read`, `issue.list`, `issue.create`, `issue.set`, `milestone.create`, `epic.create`; `sprint.create` reads only `project.md`) every note of the project folder (`issue.set`: the folder above the issue holding `project.md`), bounded by the multi-op limit (500 notes); `issue.create` also gets its template candidates and the rules' templates. `ctx.task_statuses` comes from the book settings for every plan, and the agenda index rebuilds a book when its registry changes.
- Local books plan in the TUI/CLI with the same planners (inline frontmatter), reading `task_statuses` from `.lumi/book.yaml`.
- Live clients (web, Mac) plan `task.setStatus` / `card.setStatus` locally (SPEC-OPS §11) and call the executor for the multi-note ops of bound books.

## 4. Views

Web and Mac (TUI: text equivalents in §5):

1. **Projeto** (project home): header (name, key, status, owner, dates), the active sprint (goal, days left, burndown sparkline from `sprint.status`, progress, health), milestones with progress bars and state, epics, recent issues, quick actions (Nova issue, Novo sprint, Planejar sprint, Fechar sprint, Novo marco).
2. **Backlog**: the backlog board plus a "planejar sprint" mode: multi-select cards → `sprint.plan` into the active or next sprint, with a capacity meter (Σ est against `capacity`).
3. **Sprint**: the sprint board plus a header with goal, dates, burndown, capacity and "Fechar sprint" (carry to the backlog or the next sprint).
4. **Roadmap**: a timeline (weeks/months) from `roadmap.read`: sprints as bands, milestones as diamonds, epics as bars from start to target, a today line; dragging changes dates through `issue.set` / `note.meta.set` (`due`, `start`, `target`).
5. **Issues**: a table over `issue.list` (KEY, título, status, responsável, est, sprint, épico, marco, prazo), sorting, filters, grouping, inline edits through `issue.set`. The generic "visão de tabela" over frontmatter for any folder is declared in a note's frontmatter (`lumi-view: table`, `columns: [...]`, both allow-listed) and is read-only in its definition. Its source is the note's own folder; a hand-written `folder:` key (not in the meta allow-list, so never written by an op; no `..`) overrides it. Columns match `[A-Za-z0-9_.-]`, at most 16; without `columns` it shows `title, status, tags, updated_at`.
6. **Relatórios**: velocity bars (`project.status.velocity`), burndown per sprint (`sprint.status`), burn-up and cumulative flow from the `➕`/`✅` stamps.

Status markers in every surface: the status icon in its tone, a small modifier badge, CANCELLED dimmed and struck, NON_TASK as a callout-like bullet.

Scrum helpers (templates wave, `docs/SPEC-TEMPLATES.md`): "Planejamento" opens the backlog plan mode; "Daily" opens today's daily note in the project from a template listing yesterday / today / blocked issues per assignee; "Revisão/Retro" creates the sprint review note from a template with the done issues and retro sections. Default templates live in `Modelos/Projeto/`.

## 5. TUI / CLI

| Command | Does |
|---|---|
| `lumi project list [--book B]` / `lumi project status <livro>/<projeto> [--velocity N]` | `project.list` / `project.status`; text: sprint health line, milestones and epics with bars, issue counts, velocity, recent issues |
| `lumi project create …` | registry sugar for `project.create` |
| `lumi milestone create <livro>/<projeto> <nome> [--due D] [--goal G] [--description T]` | `milestone.create` (date words: hoje, amanhã, +3d, 25/12, ISO) |
| `lumi epic create <livro>/<projeto> <nome> [--milestone M] [--owner O] [--color C] [--start D] [--target D]` | `epic.create` |
| `lumi issue create <livro>/<projeto> <título> [--est N] [--assignee A] [--due D] [--priority p1] [--label L …] [--epic E] [--milestone M] [--sprint S] [--lane L] [--status S] [--no-card] [--template T] [--body T]` | `issue.create` |
| `lumi issue set <livro>/<issue> <campo> <valor\|nenhum>` | `issue.set`; fields also in pt-BR (título, responsável, estimativa, prazo, início, alvo, prioridade, rótulos, épico, marco) |
| `lumi issue list <livro>/<projeto> [--open\|--closed] [--sprint S] [--assignee A] [--epic E] [--milestone M] [--label L]` | `issue.list` as a table |
| `lumi roadmap <livro>/<projeto> [--width N]` | `roadmap.read` as a text timeline |
| `lumi task status <livro>/<nota> <status\|próximo> [--match T \| --line N] [--modifier !\|?\|*\|nenhum]` | `task.setStatus` (`card.setStatus` on boards); a status is a symbol, a registry name, a type word (feito, cancelado, andamento) or `próximo` |
| `lumi task statuses [--book B]` | the book's registry and the modifiers |
| `lumi task toggle <livro>/<nota> (--match T \| --line N) [--checked true\|false]` | `task.toggle` (`card.toggle` on boards), the item found like `task status` |

The reader draws statuses with the theme's glyphs (`◐`, `☒`, `☑!` …) and keeps `x` working on them; boards and the explorer preview draw card statuses (non-plain markers show even when `show-checkboxes` hides plain boxes); `lumi agenda` and Início show the marker and "em andamento". Every verb takes `--json` (`lumi-cli/1`).

## 6. Security and LGPD

- No new routes: the ops run through `POST /ops` with the registry caps (role ∩ `lpk_` scope ∩ `ai_policy`); `task_statuses` is part of `PATCH /settings` (`vault.manage`, sessions only) and is audited as a flag, never its content.
- Changesets record op names and addresses (`issue`, `field`), never values (SPEC-OPS §10.6).
- The registry holds labels and tokens only; validation bounds its size and characters.

## 7. Decisions made in this wave

| # | Decision |
|---|---|
| P1 | Any BMP character but a line break, `[` or `]` is a status; unknown ones are open tasks (Obsidian Tasks). `X` is `x`. |
| P2 | Modifiers are `!` `?` `*` only, allowed after any status including the space (`[ !]`), because the toggle keeps the modifier. |
| P3 | `checked` in reads now means DONE or CANCELLED (before: any non-space character). Plain markers are unaffected; no existing vector changed. |
| P4 | Reads add a status view only for non-plain markers, so existing results stay byte-identical. |
| P5 | NON_TASK lines stay task lines for addressing; toggles refuse them; the agenda drops them; moves and sprint carry treat them as not done. |
| P6 | `task.toggle` writes the registry's first DONE / first TODO symbol; a registry MUST have a TODO space and a DONE `x`. |
| P7 | `❌` stamps CANCELLED (Tasks convention); the token reader gains `cancelled` (`metaOf`). |
| P8 | LFM 1.3 is a minor bump: the owner's request approves moving the 1.0 pins `task-dash-status` / `task-slash-status` (as 1.1 did). The tree is pinned to the default registry: items gain `status`/`modifier`; NON_TASK items have no `checked`. |
| P9 | Issues are recognised by `lumi: issue` or by a `KEY-n` file under `notas/`. (2026-12-03) `card.promote` into a project writes `lumi: issue` and fills `{{key}}`/`{{project}}` like `issue.create` (vector `card.promote/project-issue-template`). |
| P10 | An issue's sprint is derived from its card; ops never write `sprint`. `issue.set sprint` moves the card; `issue.set status` follows the card to the lane of that name. |
| P11 | Multi-note reads use the issue's `est` for its card; `project.status` sprint sums became issue-aware (identical without issues); `sprint.status` is unchanged. |
| P12 | Progress is an integer percent (floor); milestone progress falls back to its checklist; states are computed (`aberto`, `concluído`, `atrasado`). |
| P13 | Velocity = last N closed sprints by end date (default 3); health thresholds 10 % / 25 % of the sprint's total estimate. |
| P14 | `issue.list` was added (not in the request) for the Issues view and the CLI. |
| P15 | Cards moved across folders (`sprint.plan`, `sprint.close`, `issue.set sprint`) rewrite their relative markdown links (a backlog at `<P>/` and sprints at `<P>/sprints/` would otherwise break issue links). |
| P16 | Frontmatter links follow `ctx.link_style`; readers accept markdown links, wikilinks and bare names. |
| P17 | `issue.create` honours the template arg, else the issues folder's rule, rendered with SPEC-TEMPLATES plus `{{key}}`/`{{project}}`. (2026-12-03) `body` with a template: `{{cursor}}`, else the end of the `Descrição` section, else appended (vectors `issue.create/template-body-*`). |
| P20 | (2026-12-03, lead decision) Closing statuses are folded (case and accents) and include `arquivado/a`, `cancelada`, `concluída`, `fechada`, `resolvida`, `feita`; the agenda closes notes with the same `StatusCloses` (SPEC-DATES §3.2; vectors `agenda.read/closing-statuses*`, `project.status/closing-folded`). |
| P18 | Registry 1.5.0 (after `board.settings.set` 1.3.0 and templates 1.4.0); 63 ops. Meta allow-list gains `milestone, epic, sprint, priority, labels, target, color, est, columns`. |
| P19 | The TUI draws statuses with the default registry (a bound book's custom names/icons are not fetched for drawing); planners always use the book's registry. (2026-12-03) `lumi task statuses` / `lumi task status` read the bound book's registry from its settings (`.lumi/book.yaml` locally) for names and symbol words. |

## 8. Status

| Piece | State |
|---|---|
| lumi-spec | `feat/1203-pm`: `go/ops/status.go`, `go/ops/projects.go`, status-aware markdown/kanban/agenda/sprint planners, registry 1.5.0, vectors `status` (28), `status-concurrency` (3), `projects` (35), family `taskstatus`, LFM suite `task-status` (27, lfm 1.3). |
| Server | `feat/1203-pm`: vendored spec, `task_statuses` in book settings (validated, audited), `ctx.task_statuses` in every plan and the agenda index, project ops read the project folder, `issue.create` templates. |
| TUI/CLI | `feat/1203-pm`: the verbs of §5, reader/board/agenda rendering. go.mod pin bump pending the spec push. |
| Web | `feat/1203-pm`: TS ports (`ops/status.ts`, `status-ops.ts`, `projects.ts`, `issue-templater.ts`; every vector incl. `taskstatus` and LFM `task-status`), statuses in the reader, Live Preview, split preview, hover card, canvas text, boards, Agenda and Início, click-to-cycle and the picker (`gS`, right-click, long-press), Configurações do livro → Tarefas, the project sheet (`Space P …`: Projeto, Backlog with plan mode, Sprint, Roadmap, Issues, Relatórios), the create flows (`Space n p/s/m/e/i`), the `lumi-view: table` note view and project ceremony templates (`Modelos/Projeto/`). No cumulative-flow chart (markdown keeps only ➕/✅ stamps, not lane moves): Relatórios shows the work per lane now. |
| Mac | Its own batch: Swift ports, LFM 1.3 renderer, the views of §4, the picker (`gS`) and click-to-cycle. |
