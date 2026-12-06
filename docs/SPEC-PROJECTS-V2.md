# lumi projects v2: issues as notes, projects as views

- Status: **proposal, defaults adopted until the owner reviews them** (written 2026-12-06). Once accepted it becomes **normative** and `docs/SPEC-PROJECTS.md` §1, §3.1 (project ops) and §4 are superseded; §2 (task statuses, checkbox markers) is untouched.
- Owner feedback (2026-12-06, pt-BR): *"o sistema de projetos está confuso e pouco intuitivo; quero mais minimalista e explícito; o controle e gerenciamento do backlog dentro dele; minimalista mas melhor para gerenciar; uma issue pode pertencer a mais de um projeto; uma visão geral entre projetos que 'pode ser habilitada'; hierarquia de issues (pai/filho, épico → feature → tarefa); tipos de issue (feature, bug, chore…)"*. Plus: model lumi itself as one project per component (server/API, web, admin, TUI, Apple/macOS, spec, site…) and a general one, so "settings S3" lives once and shows in several.
- Data that proves parity lives in `lumi-spec`: `ops/registry.json` **1.7.0** (additive, §7) and `vectors/projects2/` (§10). Vectors win where they are more precise than this prose.
- Related: `docs/SPEC-PROJECTS.md` (v1), `docs/SPEC-OPS.md` (planners, §4 edit rules, multi-note limit 500), `docs/SPEC-PARTE2.md` §5 (Kanban notes), `docs/SPEC-TEMPLATES.md`, `docs/SPEC-KEYMAP.md` §4.3, `docs/SPEC-AI.md`, `docs/SPEC-DATES.md`, `docs/DESIGN-LANGUAGE.md`, `docs/PERF-BUDGETS.md`.
- Keywords MUST / SHOULD follow RFC 2119.

## 0. TL;DR

1. **An issue is one note, and it is the only place issue data lives.** It sits in one book-level folder (`Issues/`) and carries `type`, `status`, `projects` (one or more), `parent`, `rank`, `cycle`, `release` in its frontmatter.
2. **A project is a light note, not a folder.** `Projetos/<Nome>.md` names a lens over the issues that list it. It owns no files. Deleting it deletes no issue.
3. **Boards, backlog and trees are derived.** Status plus `rank` give the board columns and the backlog order; `parent` gives the tree. No stored board, no lanes, no card links.
4. **Cycles and releases are shared**, one note each (`Ciclos/`, `Releases/`), so "v0.3.0" is one note for every project, not ten.
5. **One screen, four views** (Lista, Quadro, Árvore, Roadmap) with a filter bar, quick capture and a one-key switch to the **general overview** (an optional all-projects project).
6. **v1 books migrate in place** with an idempotent, dry-runnable op; both models coexist until the owner flips the book.

## 1. Why v1 feels confusing (observed in the example book and `lumi-projeto`)

| Symptom in v1 | Cause |
|---|---|
| An issue's status lives in three places: frontmatter `status`, the lane of its card, the checkbox | Boards are stored files; `issue.move` keeps them in sync (P22) |
| Lanes `Ideias / Pronto / Refinar` in the backlog are not statuses of anything | Lanes double as planning state and workflow state |
| One issue cannot be in two projects | The project is the folder; `notas/` is inside it |
| `v0.3.0` exists ten times (`Configurações/milestones/v0.3.0.md`, …), tied back by a hand-written `Roadmap.md` table | Milestones are per project |
| Epics are a separate folder and kind, with their own ops | `epicos/` + `epic.create`; no deeper hierarchy |
| Six tabs, five kinds of file (`project.md`, boards, sprints, milestones, epics) plus notes | Each concept got its own storage and its own screen |
| Moving a card rewrites a whole board note; two peers moving cards conflict on lines | Order lives in file position |

## 2. Alternatives and recommendation

| | A. Keep project folders, cross-link | **B. Book-level `Issues/`, projects as views (recommended)** | C. Tags as projects |
|---|---|---|---|
| Issue in many projects | `also: [[...]]` hack; one home folder, mirrored lists | native: `projects: [a, b]` | native |
| Moves/links on re-home | file moves break relative links | never moves | never moves |
| Project metadata (owner, dates, status) | yes | yes (project note) | no |
| Obsidian | works | works (properties, wikilinks, Bases/Dataview query `projects`) | works |
| Migration cost | none | one converter | converter, loses metadata |
| Concepts | same as v1 plus a mirror rule | fewest | few, but no project lifecycle |

Recommendation: **B**. The cost is that "everything of a project" is a query, not a directory listing; the explorer shows the project note and the views, and the folder `Issues/` is flat on purpose (§3.1). Obsidian users get one note per issue with real properties and can build their own Bases over `projects`.

## 3. On disk

```
Projetos/<Nome>.md       lumi: project   (one note per project; the overview is one too)
Issues/<KEY>-<n> <t>.md  lumi: issue     (every issue, flat; folder configurable)
Ciclos/<nome>.md         lumi: cycle     (optional; shared)
Releases/<nome>.md       lumi: release   (optional; shared)
```

Folder names are book settings (`projects.folders`, defaults above; pt-BR and en books both keep these ids stable, only the defaults are localised at creation). Anything else stays plain notes.

### 3.1 Issue

```yaml
---
lumi: issue
title: S3 Escopo de conta
key: LUMI-41              # stable id, never recomputed from the file name
type: feature             # registry §4.2
status: doing             # registry §4.1
priority: p1              # p0..p3, closed
projects:                 # one or more, links in ctx.link_style
  - "[[Projetos/Web]]"
  - "[[Projetos/Server]]"
  - "[[Projetos/Apple]]"
parent: "[[LUMI-30 Configurações]]"   # an issue, any projects
rank: "a0m"               # §5
cycle: "[[Ciclos/2026-12 sem 2]]"
release: "[[Releases/v0.3.0]]"
assignee: vinizap
est: 5
start: "2026-12-08"
due: "2026-12-14"
labels: [spec, sync]
closed_at: "2026-12-14"   # written on entering done/canceled, removed on leaving
---
# S3 Escopo de conta
...the note IS the issue detail: description, links, checklists, comments
```

- Required: `lumi: issue`, `title`, `type`, `status`, `projects` (at least one; the overview can create with an explicit project). Everything else optional.
- Key = `<PREFIX>-<n>`; `PREFIX` is the book's `issues.prefix` (default: the first v1 project key, else `ISS`), `n` = highest numeric suffix in the book + 1 (any prefix; v1 keys are kept). The file name is `<KEY> <title>.md`; renaming the file never changes `key`.
- Link values accept markdown links, wikilinks and bare names (file stem, key or title, case-insensitive), as v1 (P16). A link that does not resolve is shown dimmed and is `broken` in reads; never auto-fixed.
- `closed_at` is a recorded fact (it feeds velocity and the cumulative flow, v1 had no source for either). Everything computed (progress, rollup, velocity, overdue, children) stays unwritten.

### 3.2 Project

```yaml
---
lumi: project
title: Web
status: active            # active | paused | archived
owner: vinizap
color: 3                  # tone token or 1-6, optional
start: "2026-11-30"
target: "2027-01-15"
scope: all                # only on the overview: includes every non-archived project
filter: "type:!epic"      # optional default filter (§6.1)
---
```

- The body is free markdown (README of the project). It holds no issue lists.
- **Membership is one-directional:** an issue belongs to a project iff its `projects` resolves to the project note. The project never lists issues (no second source of truth).
- Project `status: archived` hides it from pickers and from the overview; its issues stay and keep their links.
- **Overview** ("Visão geral"): enabled per book (`projects.overview: true`, book settings, `vault.manage`). Enabling runs `project.create` for `Projetos/Visão geral.md` with `scope: all`; disabling archives it. It is a project-shaped view: same four views, grouped by project, issues in several projects appear once with all their project chips. It is optional and off by default for one-project books.
- A "general" project of lumi itself is just a normal project (for work owned by no component); the overview is the cross-component view.

### 3.3 Cycle and release

- `Ciclos/<nome>.md`: `lumi: cycle`, `title`, `start`, `end`, `goal?`, `capacity?`, `status: planned|active|closed`. Replaces sprints. An issue is in a cycle iff its `cycle` links it (one cycle per issue). Optional: a book with no `Ciclos/` has no cycle UI.
- `Releases/<nome>.md`: `lumi: release`, `title`, `due?`, `goal?`, `status: open|released`. Replaces milestones. One per version for the whole book. An issue targets one release.
- Both are shared across projects; a project's cycle or release page is the same view filtered by it (§6).

## 4. Registries

Both live in book settings next to `task_statuses` (`vaults.book_settings` / `.lumi/book.yaml`), validated like it (bounded size, tokens, cannot be agent-patched), absent = defaults.

### 4.1 Issue statuses (`issue_statuses`)

| id | Name (pt-BR) | Category | Board column |
|---|---|---|---|
| `backlog` | Backlog | backlog | yes (collapsed by default) |
| `todo` | A fazer | todo | yes |
| `doing` | Fazendo | active | yes |
| `review` | Revisão | active | yes |
| `done` | Feito | done | yes |
| `canceled` | Cancelado | canceled | hidden on the board, shown in Lista with `status:all` |

- **Categories** (closed set): `backlog`, `todo`, `active`, `done`, `canceled`. Logic uses only the category (open = not done/canceled); names, ids, icons and tones are cosmetic. A registry MUST have 2–12 entries, with at least one `todo`, one `done` (and at most one `backlog`, the default for quick capture).
- **The backlog is a status, not a place.** "Backlog control" = the Lista filtered `status:backlog`, ordered by rank, where the user refines, estimates, ranks and assigns a cycle. v1's lanes Ideias/Pronto/Refinar disappear: refinement state is a label (`refinar`) or a status the book adds (category `backlog`).
- Status ids are what is written to frontmatter; the converter also accepts the display name.
- Relation to task markers (SPEC-PROJECTS §2): independent. Checkbox markers describe a line inside a note; issue statuses describe an issue. Categories reuse the task types' icon tones so they look alike.

### 4.2 Issue types (`issue_types`)

| id | Name | Level |
|---|---|---|
| `epic` | Épico | 0 |
| `feature` | Feature | 1 |
| `task` | Tarefa | 2 |
| `bug` | Bug | 2 |
| `chore` | Manutenção | 2 |

- 1–12 entries; each `{id, name, level 0..3, icon?, tone?}`. `level` orders the hierarchy: a `parent` MUST have a **strictly lower level** than its child (so epic → feature → task, bug under a feature or epic, and no cycle is possible by construction). Equal-level nesting (task under task) is refused; use another type or a checklist. Depth is at most 4.
- A new issue defaults to the registry's type with `default: true` (`task`).

## 5. Order: `rank`

- `rank` is a short string from the alphabet `0-9a-zA-Z` compared bytewise (fractional indexing, LexoRank-like). An issue's position among **any** subset (a column, the backlog, a project) is its rank order; ties break by `key`.
- **One rank per issue for the whole book.** A project or column is a filtered view of the same order, so an issue in three projects has one position and no per-project bookkeeping. Moving in project A can reorder it relative to B-only neighbours; that is acceptable and documented (§12 owner decision 3).
- Insert/move takes `before` and/or `after` (issue refs): the planner reads only those neighbours' ranks and writes the **midpoint** (extending the string by one character when no space is left) plus a 2-character deterministic jitter derived from the issue key. Jitter makes two peers placing different issues in the same gap produce different ranks; equal ranks are harmless (key tie-break).
- **Minimal diff:** a move edits one `rank:` line (and `status:` when the column changes) in one note. No other note is touched, so concurrent moves of different issues never conflict at the text level; two moves of the same issue are last-write (CRDT line replace).
- Rank length above 24 characters flags the book `rerank_suggested`; `issue.rerank {scope}` rewrites ranks evenly in bounded chunks (≤ 500 notes per request, one changeset each), never automatically.
- A missing `rank` sorts last by `key`; the first move or `rerank` writes it.

## 6. The screen

A project opens like a file (v1 P21 holds): `Projetos/<Nome>.md` is the registered note view; Reading shows the view, Edit/Source shows the markdown. There is no modal. The overview is the same view on its note.

```
┌ Web · ativo · 42 abertas · ciclo 2026-12 sem 2 ──────────────  ┐
│ Lista  Quadro  Árvore  Roadmap      / type:bug status:open  [×] │
├──────────────────────────────────────────────────────────────── ┤
│ ◐ LUMI-41  S3 Escopo de conta   feature  Web Server Apple  p1  5 │
│ ○ LUMI-42  Cache de ícones      chore    Web                     │
│ a capturar: !bug Crash ao abrir canvas @ana p1 +Web              │
└ j/k mover · a nova · / filtro · m status · p projetos · ? ───── ┘
```

### 6.1 Views and filter

| View | Shows | Source |
|---|---|---|
| **Lista** (default) | rows grouped by status (or flat, or by project/type/cycle with `g`), ordered by rank; the backlog is its `status:backlog` group; plan mode = visual select + `c` cycle | `issue.list` |
| **Quadro** | one column per non-hidden status; cards = issues in rank order; drag / `H L` change status, `J K` reorder | `issue.list` + `issue.move` |
| **Árvore** | the hierarchy by `parent` with fold (`zo zc za`), progress rollup per parent | `issue.list {tree}` |
| **Roadmap** | releases as diamonds, cycles as bands, epics and dated issues as bars (`start`..`due`), a today line | `roadmap.read` |

- **Filter bar** (`/`): space-separated terms, AND between terms, OR inside `a,b`: `type:bug,chore status:open|backlog|active|done|all|<id> project:<name> assignee:me|<user> cycle:current|next|none|<name> release:<name> parent:<key> label:<x> priority:p0,p1 due:<7d|overdue> text`. `!` negates (`type:!epic`). `open` is the default status filter. The grammar is one pure function with vectors (§10); the TUI, web and Apple parse identically; saved filters live in the project note's `filter` (default) and the view state (per pane).
- **Quick lenses** (keys, not tabs): `b` backlog, `c` current cycle, `m` mine, `o` open. They are filter presets; v1's Backlog and Sprint tabs become these.
- **Tree rules:** a child whose parent is not in the current filter shows under a dimmed *ghost* ancestor row so the hierarchy never breaks; ghosts are not selectable for edits. A parent's progress = done est / total est over its descendant **leaves** (a leaf without `est` counts 1); a parent's own `est` is ignored when it has children. Rollups are computed.
- **Relatórios** is not a tab: `R` opens a header drawer (open/done counts, velocity over closed cycles from `closed_at`, burndown of the active cycle). In the overview it adds a per-project strip.
- **Quick capture** (`a`, or `Space n i`): one line, `!type` (`!bug`, `!feat`), `@user`, `p0..p3`, `#label`, `+Projeto` (default: the current project, mandatory in the overview), `>KEY` parent, `~5` estimate; the rest is the title; Enter creates at the end of the backlog or, with the cursor on a row, after it; `A` adds a child of the cursor's issue. The parser has vectors.
- **Issue detail is the note.** `Enter` opens `Issues/…` in the pane (`o` in a split). Its **properties header** (v1 §4.1) shows type, status, projects (chips), parent, cycle, release, priority, est, assignee, dates; `j/k` between fields, `e`/`Enter` edits (one `issue.set`), and a computed "Subissues" strip lists children with progress (never written to the file).
- **Hands:** `x` done, `m` status picker, `t` type, `p` projects (multi-pick with `Space`), `>` parent (picker over lower-level issues), `c` cycle, `r` release, `V` visual select (every change applies to the selection as one request), `dd` cancel/archive with inline confirm, `yy` copy link, `u` `.` `?` as in v1. Final key allocation lands in SPEC-KEYMAP §4.3 in P0 together with `spec/vectors/keymap`.
- **Navigation:** `Space P p` project picker (last used first), `Space P l/b/t/r` Lista/Quadro/Árvore/Roadmap in the current pane, `Space P o` the overview, `Space P O` + letter the same in a vsplit; `1`–`4` and `]v`/`[v` switch views; `:projeto`, `:issue new <linha>`, `:ciclo`, `:release`. The view is per pane and in the web hash (`?view=list|board|tree|roadmap`).
- **Alive** (DESIGN-LANGUAGE): column and group changes use the shared-axis spring (≤ 220 ms); a moved card uses drag/FLIP; a new issue slides in at its rank; a remote change flashes. All off under Reduce Motion; nothing blocks input.
- **Removed vs v1:** the Projeto home tab (its header is the view header), Backlog and Sprint tabs (lenses), Issues table tab (Lista is it; `lumi-view: table` stays a generic note view), Relatórios tab (drawer), the modal-free duplicates `Space P s/i/g`, board notes as the issue store, `epicos/`, per-project `milestones/`, per-project `workflow`, the "Converter cartões" flow for project boards, lanes.

## 7. Ops (registry 1.7.0, additive)

Under `projects.model: 2` (§9) the project ops use v2 semantics; under 1 they behave exactly as in SPEC-PROJECTS §3.1. Every write is one planner returning minimal edits (SPEC-OPS §4), idempotent, with `ctx` carrying `issue_statuses`, `issue_types`, `link_style`, `stamp`.

| Op | Scope | Does |
|---|---|---|
| `issue.create {title, type?, projects?, parent?, status?, priority?, est?, assignee?, start?, due?, cycle?, release?, labels?, before?, after?, body?, template?}` | multi (`note.create`; reads the parent) | One note `Issues/<KEY> <title>.md`. `projects` defaults to the call's project context; in the overview it is required (`invalid_args`). `status` defaults to the `backlog` entry (else the first `todo`). `rank` from `before`/`after`, else the end of the status group. The parent and its level are validated. One note written: no card, no second step (v1 wrote two). |
| `issue.set {issue, field, value}` | multi (`note.edit`; reads the parent chain for `parent`) | Fields: `title, type, status, priority, est, assignee, start, due, labels, cycle, release, parent, projects`. `projects` takes a list; `issue.set` with `+Web` / `-Web` string values adds/removes one (the list never becomes empty, `invalid_args`). `status` moving into/out of done/canceled writes/removes `closed_at`. `type` change re-checks level against parent and children (`conflict` names the issue). `parent` checks existence, strictly lower level, depth ≤ 4. `null` unsets (not for `title`, `type`, `status`, `projects`). |
| `issue.move {issue, status?, before?, after?}` | note (`note.edit`) | Status and/or rank in one edit; the `status` step stamps `closed_at` as above. Idempotent. |
| `issue.rerank {scope}` | multi | Evenly respaced ranks for `scope` (a project, `all`, or a status), ≤ 500 notes per request, `{next}` cursor. |
| `issue.list {query?, tree?, limit?, cursor?}` | multi, read | Rows `{path, key, title, type, status, category, priority, projects[], parent?, rank, cycle?, release?, assignee?, est?, due?, closed_at?, depth?, ghost?, broken?}` sorted by rank; `tree` adds `depth` and ghosts, with rollups `{leaves, done, est, done_est, percent}`. `query` is §6.1's grammar. |
| `project.create {title, owner?, color?, start?, target?, scope?}` / `project.set {project, field, value}` | multi | One note in `Projetos/`. `project.set` fields: `title, status, owner, color, start, target, filter`. Archiving never touches issues. |
| `project.list` / `project.status {project, velocity?}` | multi, read | List with counts; `status` returns `{issues: {total, open, backlog, active, done}, by_type, cycle?, release?, velocity, health}`; the overview takes `project: "all"` and returns it per project. |
| `roadmap.read {project, query?}` | multi, read | v1's shape with `releases[]`, `cycles[]`, `issues[]` (dated, with `type`, `parent`), spans, today. |
| `cycle.create / cycle.set / cycle.plan {cycle, issues[], mode?}` / `cycle.close {cycle, carry? = next\|backlog}` | multi | `plan` sets `cycle` on ≤ 500 issues (one changeset); `close` sets `status: closed` and re-points open issues to the next cycle or clears `cycle` (and for `backlog` moves them to the backlog status). Never deletes. |
| `release.create / release.set` | multi | One note in `Releases/`; `release.set released` also sets `released_at`. |
| `project.migrate {project?, dry_run?, after?}` | multi | §9. |

- **Bounds.** Single-issue writes touch 1 note, plus up to 8 ancestors read for `parent` checks. Bulk writes (`cycle.plan`, `cycle.close`, selection edits, `issue.rerank`, `project.migrate`) are capped at the multi-note limit of 500 per request, with a `next` cursor beyond it. Selection edits from a client are one `/ops` request with N `issue.set` actions (one changeset, one "Desfazer"), as P24.
- **Reads without the note limit.** Hands-the-planner-500-notes cannot serve a 5 000-issue book. The server keeps an **issue index** (like the agenda index in `internal/notes`: parsed frontmatter rows, rebuilt on change and when a registry changes) and hands read ops `rows`, not note text; reads paginate (`limit` ≤ 1000, `cursor`). Live clients compute the same rows from their open book's notes locally (SPEC-OPS §11); local books in the TUI/CLI read frontmatter directly. Planners stay pure over rows `{path, frontmatter, mtime}`.
- **Deprecated under model 2** (return `unsupported_model`): `milestone.create`, `epic.create`, `sprint.create/plan/close/status`, board-bound `issue.create`/`issue.move` args. `card.promote` into a v2 book creates an `Issues/` note (type from the template, `projects` from the folder rule or the picker). Registry 2.0.0 removes them after the coexistence period (§9).
- **AI agents (SPEC-AI).** All of the above go through the executor, so role ∩ token scope ∩ `ai_policy` applies unchanged; `issue.*`, `project.list/status`, `roadmap.read`, `cycle.plan`, `release.*` are in the default allowlist of `ops` (it is the executor). Impact: (1) issue bodies are untrusted content and taint the run as today; (2) writes that touch more than 20 notes in one run (`cycle.close`, `cycle.plan`, selection edits) and `issue.rerank`/`project.migrate` wait for human confirmation like destructive writes; (3) `projects.model`, `issue_statuses`, `issue_types` and the folder settings are book settings (`vault.manage`, sessions only), never reachable by an `lpk_` token; (4) an agent cannot set `projects` to a project of a book outside its scope (links are book-local).
- **Concurrency.** Two peers creating issues get distinct `n` only if the executor serialises key assignment: `issue.create` on a bound book takes the book's per-prefix key lock (the same place v1's `n` is computed); offline replicas create with a provisional file name and rename on reconnect (key conflict → next free `n`, reported). Two edits to different fields of one issue merge (distinct lines); the same field is last-write.

## 8. TUI / CLI

| Command | Does |
|---|---|
| `lumi issue create <livro> <linha de captura> [--project P …] [--type T] [--parent K] [--status S] [--before K \| --after K]` | `issue.create` (the capture line of §6.1 or flags) |
| `lumi issue set <livro>/<chave> <campo> <valor\|nenhum>` | `issue.set` (fields also in pt-BR: tipo, projetos, pai, ciclo, release) |
| `lumi issue move <livro>/<chave> [<status>] [--before K \| --after K]` | `issue.move` |
| `lumi issue list <livro> [<filtro>] [--tree] [--json]` | `issue.list`; the filter is §6.1's text |
| `lumi project list\|create\|status [<projeto>\|--all]` / `lumi roadmap <livro>[/<projeto>]` | project ops; `--all` is the overview |
| `lumi cycle create\|plan\|close` · `lumi release create\|set` | cycle and release ops |
| `lumi project migrate <livro> [--project P] [--dry-run]` | §9 |

The TUI gets the four views as panes of the Bubbletea project screen (list, board, tree as text, roadmap as text timeline); keys follow §6. `--json` is `lumi-cli/1`.

## 9. Migration and coexistence

`projects.model` is a book setting: `1` (default for existing books) or `2` (default for books created after P3). A book is in one model; clients read the setting and render accordingly. v1 code paths stay untouched under 1.

`project.migrate {project?, dry_run?, after?}` converts one v1 project folder per call (so ≤ 500 notes, one changeset, revertable with the existing revert) and, with no `project`, returns the plan for all of them. Rules:

| v1 | v2 |
|---|---|
| `<P>/project.md` | `Projetos/<title>.md` (moved with link rewriting); `key`, `workflow` kept as `legacy:` keys for rollback |
| `<P>/notas/<KEY>-<n>…md` and notes with `lumi: issue` | moved to `Issues/`; add `type` (from the epic it belonged to: none; `labels` containing `bug` → `bug`; else `task`), `projects: [link]`, `rank` (from card order: backlog first, then sprints), `cycle` (from the sprint of its card), `release` (from its milestone), `parent` (from its epic) |
| `status` / lane | mapped by name through `issue_statuses` (lane `Ideias`/`Refinar` and `Backlog` → `backlog`, `Pronto` → `todo`, `Fazendo` → `doing`, a Complete lane → `done`); unmapped names listed in the plan as `needs_mapping` and left as `legacy_status:` |
| `<P>/epicos/*.md` | `Issues/` notes with `type: epic`, `projects`, `start`/`due` from `start`/`target`, `release` from the milestone; their children get `parent` |
| `<P>/milestones/*.md` | `Releases/<name>.md`, **merged by name across projects** (the ten `v0.3.0` become one; `due` taken from the earliest, conflicts reported); the checklist body is dropped from progress and kept as text |
| `<P>/sprints/*.md` | `Ciclos/<name>.md`, merged by name |
| `<P>/backlog.md`, sprint boards | moved to `Arquivo/Projetos v1/<P>/`, left as Kanban notes (still valid, no longer read) |

- **Idempotent:** each created or moved note gets `migrated_from: <old path>`; a second run skips what carries it and reports `unchanged`. A partly migrated project (interrupted) resumes.
- **Dry run** returns `{moves, creates, edits, merges, conflicts, needs_mapping}` and writes nothing. Real runs require the book to have no unsynced offline replica for the folder (else `conflict`, retry after sync).
- **Rollback:** the changeset revert restores files and removes created notes; the archive folder keeps the v1 boards intact.
- **Coexistence:** P1–P3 ship both models; v1 books keep working in every client. Flipping is a deliberate act (`lumi project migrate`, or "Migrar projetos" in Configurações do livro → Projetos, with the dry-run shown first), after which `projects.model` becomes 2. v1 deprecation is announced at P3; registry 2.0.0 and v1 code removal come at least one release later (P4).
- The owner's `lumi-projeto` book converts to: one project per component (v1 folders `Configurações`, `Admin`, `Git`, `Leitura`, … become projects of the same names, and cross-component issues later gain a second project), one `v0.3.0`, and `Roadmap.md`'s hand table is replaced by the Roadmap view.

## 10. Conformance

In `lumi-spec`, `vectors/projects2/`:
- `rank.json`: midpoint, extension, jitter determinism, tie-break, `before`/`after` edge cases, rerank spacing.
- `query.json`: the filter grammar (terms, negation, OR lists, `me`, `current`, dates) over a fixture book; and `capture.json`: the capture line parser.
- `tree.json`: level rule, cycle impossibility, depth cap, ghost ancestors, leaf rollup.
- `ops.json`: every §7 op (create with multi-project, set `projects`/`parent`/`type` conflicts, move, closed_at stamping, plan, close), plus `unsupported_model`.
- `migrate.json`: a v1 fixture (the example book's `Lumi App`, and a two-project one with duplicate milestones) → expected v2 tree, dry run, second run idempotent, interrupted run resume, unmapped status.
- `concurrency.json`: two peers moving different issues, same issue, inserting in the same gap, creating keys.
- `keymap/` additions for context `project` (SPEC-KEYMAP; one table, one change).
- Go reference in `go/ops/projects2.go`; TS and Swift ports run the same vectors; the TUI uses the Go planners.
- Clients keep screen tests (view order, filters reachable by keyboard only, goldens for the TUI in pt-BR and English) and the hard-coded copy lints.

## 11. Rollout and budgets

| Wave | Delivers |
|---|---|
| **P0** | This spec accepted; registry 1.7.0, Go planners, vectors, keymap rows; `issue_statuses`/`issue_types` validation; SPEC-OPS and SPEC-KEYMAP edits. No client change. |
| **P1** | Server: issue index, executor wiring (`ctx`, key lock, cursors), book settings (`projects.model`, registries, folders), agent confirmation rule, `project.migrate`; TUI/CLI verbs and text views. |
| **P2** | Web: the project view (Lista, Quadro, Árvore), filter bar, quick capture, pickers, properties header, overview toggle; TS planner port. |
| **P3** | Mac parity; Roadmap and the Relatórios drawer on all three; "Migrar projetos"; v2 default for new books; v1 deprecation notice; templates for v2 (`Modelos/Projeto/`). |
| **P4** | Registry 2.0.0: v1 ops and code removed; optional one-way **Kanban export** of a view (a generated Obsidian-kanban note, never read back); Bases/Dataview recipes in the docs. |

Budgets (to be copied into `docs/PERF-BUDGETS.md` in P0): open a project view with 5 000 issues, first paint ≤ 100 ms from the index (virtualised rows; 60 fps scroll); filter keystroke → repaint ≤ 50 ms at 5 000 issues; `issue.move` optimistic paint ≤ 16 ms, durable ≤ 300 ms p95 on the executor; server read op over 5 000 rows ≤ 150 ms p95; TUI first render ≤ 150 ms at 5 000 issues; no new eager bundle weight (the view is a lazy chunk, ≤ 25 kB gz).

Security and LGPD: no new routes; assignees are usernames already in the book; changesets record op names and addresses, never values (SPEC-OPS §10.6); the issue index lives in server memory/DB under the book's access rules and is wiped with the book.

## 12. Owner decisions

Adopted as defaults until the owner reviews them. Everything else in this spec (registries, filter grammar, keys, wave order) is cheap to change later; these three are not, because they change files on disk.

1. **File format of an issue.** Recommended: frontmatter fields exactly as §3.1, `projects` a list of links, `parent` one link, `rank` a string, no stored board and no per-project lists. Alternative: keep issue data in `project.md`-owned lists or board notes (rejected: two sources of truth, the cause of v1's confusion).
2. **Folder layout.** Recommended: one flat `Issues/` for the book, one note per project in `Projetos/`, shared `Ciclos/` and `Releases/`. Alternative: keep one folder per project with issues inside and cross-links for the second project (rejected: moving an issue between projects breaks links; "lives once" cannot hold).
3. **Rank storage.** Recommended: one fractional `rank` string per issue for the whole book, midpoint plus key jitter, explicit `issue.rerank`. Alternatives: a `rank` map per project (order per project, bigger diffs and frontmatter) or order by file position in a board note (v1; conflict-prone). If per-project order proves necessary, the map can be added later as a second field without breaking this one.
