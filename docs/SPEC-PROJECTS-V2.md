# lumi projects v2: issues as notes, projects as views

- Status: **proposal, defaults adopted until the owner reviews them** (written 2026-12-06, review fixes the same day). Once accepted it becomes **normative** and `docs/SPEC-PROJECTS.md` §1, §3.1 (project ops) and §4 are superseded; §2 (task statuses, checkbox markers) is untouched.
- Owner feedback (2026-12-06, pt-BR): *"o sistema de projetos está confuso e pouco intuitivo; quero mais minimalista e explícito; o controle e gerenciamento do backlog dentro dele; minimalista mas melhor para gerenciar; uma issue pode pertencer a mais de um projeto; uma visão geral entre projetos que 'pode ser habilitada'; hierarquia de issues (pai/filho, épico → feature → tarefa); tipos de issue (feature, bug, chore…)"*. Plus: model lumi itself as one project per component (server/API, web, admin, TUI, Apple/macOS, spec, site…) and a general one, so "settings S3" lives once and shows in several.
- Data that proves parity lives in `lumi-spec`: `ops/registry.json` **1.7.0** (additive, §7) and `vectors/projects2/` (§10). Vectors win where they are more precise than this prose.
- Related: `docs/SPEC-PROJECTS.md` (v1), `docs/SPEC-OPS.md` (planners, §4.3 frontmatter modes and allow-list, §4.4 multi-note plans, §7.8 links, §12 changesets), `docs/CRDT-CLIENT-PROTOCOL.md` §14.6 (frontmatter outside the CRDT), `docs/SPEC-PARTE2.md` §5 (Kanban notes), `docs/SPEC-TEMPLATES.md`, `docs/SPEC-KEYMAP.md` §4.3–§4.4, `docs/SPEC-AI.md`, `docs/SPEC-DATES.md`, `docs/DESIGN-LANGUAGE.md`, `docs/PERF-BUDGETS.md`.
- Keywords MUST / SHOULD follow RFC 2119.

## 0. TL;DR

1. **An issue is one note, and it is the only place issue data lives.** Any note with `lumi: issue` is an issue; new ones go to one flat book-level folder (`Issues/`). It carries `type`, `status`, `projects` (one or more), `parent`, `rank`, `cycle`, `release` in its frontmatter.
2. **A project is a light note, not a folder.** `Projetos/<Nome>.md` names a lens over the issues that list it. It owns no files. Deleting it deletes no issue.
3. **Boards, backlog and trees are derived.** Status plus `rank` give the board columns and the backlog order; `parent` gives the tree. No stored board, no lanes, no card links.
4. **Cycles and releases are shared**, one note each (`Ciclos/`, `Releases/`), so "v0.3.0" is one note for every project, not ten.
5. **One screen, four views** (Lista, Quadro, Árvore, Roadmap) with a filter bar, quick capture and a one-key switch to the **general overview** (an optional all-projects view).
6. **v1 books migrate in place** with an idempotent, dry-runnable op: issues are edited where they are (no link breaks), only the project notes move, and the book flips to v2 in one final step.
7. **Frontmatter is outside the CRDT** (protocol §14.6, per-key last-writer-wins), so every v2 field is designed for that: one rank per issue, set-valued list edits planned by the executor, state-based `closed_at`, readers that tolerate whatever a merge or a hand edit leaves.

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

| | A. Keep project folders, cross-link | **B. Issues are book-level notes, projects as views (recommended)** | C. Tags as projects |
|---|---|---|---|
| Issue in many projects | `also: [[...]]` hack; one home folder, mirrored lists | native: `projects: [a, b]` | native |
| Moves/links on re-home | file moves break relative links | never moves | never moves |
| Project metadata (owner, dates, status) | yes | yes (project note) | no |
| Obsidian | works | works (properties, wikilinks, Bases/Dataview query `projects`) | works |
| Migration cost | none | one converter, in place | converter, loses metadata |
| Concepts | same as v1 plus a mirror rule | fewest | few, but no project lifecycle |

Recommendation: **B**. The cost is that "everything of a project" is a query, not a directory listing; the explorer shows the project note and the views, and `Issues/` is flat on purpose (§3.1). Obsidian users get one note per issue with real properties and can build their own Bases over `projects`.

## 3. On disk

```
Projetos/<Nome>.md       lumi: project   (one note per project; the overview is one too)
Issues/<KEY> <t>.md      lumi: issue     (new issues, flat; folder configurable)
Ciclos/<nome>.md         lumi: cycle     (optional; shared)
Releases/<nome>.md       lumi: release   (optional; shared)
```

- **Kind is the `lumi:` key, not the folder.** Under model 2 an issue is any `.md` note with `lumi: issue`, a project any note with `lumi: project`, and so on, wherever it lives. The folders are only where lumi **creates** them. So migrated v1 issues stay under `<P>/notas/` (§9), a user can file issues in subfolders, and moving a file never changes what it is.
- Folder names are book settings (`projects.folders`, defaults above; pt-BR and en books both keep these ids stable, only the defaults are localised at creation). Anything else stays plain notes.
- New frontmatter keys join the SPEC-OPS §4.3 allow-list in 1.7.0: `type`, `projects`, `parent`, `rank`, `cycle`, `release`, `closed_at`, `aliases`, `scope`, `filter`, `end` (exists), `released_at`.

### 3.1 Issue

```yaml
---
lumi: issue
title: S3 Escopo de conta
key: LUMI-41              # stable id, never recomputed from the file name
type: feature             # registry §4.2
status: doing             # registry §4.1
priority: p1              # p0..p3, closed
projects:                 # one or more, always wikilinks (§3.4)
  - "[[Web]]"
  - "[[Server]]"
  - "[[Apple]]"
parent: "[[LUMI-30 Configurações]]"   # an issue, any projects
rank: "Um8"               # §5
cycle: "[[2026-12 sem 2]]"
release: "[[v0.3.0]]"
assignee: vinizap
est: 5
start: "2026-12-08"
due: "2026-12-14"
labels: [spec, sync]
closed_at: "2026-12-14"   # present iff the status category is done/canceled (§3.1)
---
# S3 Escopo de conta
...the note IS the issue detail: description, links, checklists, comments
```

- Required: `lumi: issue`, `title`, `type`, `status`, `projects` (at least one, never the overview). Everything else optional. A note with `lumi: issue` that lacks a required field is still listed (`incomplete: true`, shown with a dot): unknown → `status` the capture default, `type` the default type, `projects` empty ("sem projeto", visible in the overview and in the "sem projeto" lens). Readers never refuse a hand-made issue.
- **Key** = `<PREFIX>-<n>`; `PREFIX` is the book's `issues.prefix` (default `ISS`; the migration proposes the v1 key when the book has exactly one v1 project, else asks, §9). `n` = `max(issues.seq, highest numeric suffix of any key in the book) + 1`, then `issues.seq` is raised to `n`. `issues.seq` is a server-maintained high-water mark in the book settings (`.lumi/book.yaml` under flock for local books), never lowered, never agent- or user-patched, so **deleting the newest issue never makes its key come back** (a recycled key would silently re-target `LUMI-50` in commit messages, links and other notes).
- **Duplicate keys** (a hand copy, an Obsidian duplicate, `y`/`p` in the explorer) are reported in reads (`duplicate_key: true` on both rows); a reference by that key is `ambiguous`. lumi never renumbers by itself; `issue.set {field: key, value: null}` gives the issue a fresh key (the only way `key` changes). An issue with no `key` gets one on its first lumi write.
- **File name** = `<KEY> <title>.md`, the title made file-safe by `card.promote`'s rule and cut at 80 UTF-16 units on a word boundary. Keys are unique, so names never collide in the flat folder, also on case-insensitive file systems. **lumi never renames an issue file** when the title changes (`issue.set title` writes `title` only); renaming is the user's `note.move`/explorer `r`/Obsidian act, and references survive it (§3.4).
- `closed_at` is a recorded fact (it feeds velocity and the cumulative flow, v1 had no source for either). It is **state-based, not transition-based**: every write of `status` to a done/canceled category writes `closed_at = today` if absent and keeps it if present; every write of an open status removes it. Readers trust `closed_at` only when the current status category is done/canceled (a concurrent hand edit or an LWW merge can leave a stale one) and fall back to the note's `updated_at` when a closed issue lacks it. Everything computed (progress, rollup, velocity, overdue, children) stays unwritten.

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
filter: "type:!epic"      # optional default filter (§6.1)
---
```

- The body is free markdown (README of the project). It holds no issue lists.
- **Membership is one-directional:** an issue belongs to a project iff one of its `projects` resolves to the project note (§3.4). The project never lists issues (no second source of truth).
- Project `status: archived` hides it from pickers and from the overview's project strip; its issues stay, keep their links and still show under their other projects.
- **Overview** ("Visão geral"): enabled per book (`projects.overview: true`, book settings, `vault.manage`). Enabling creates `Projetos/Visão geral.md` with `scope: all` (server-side, one changeset, origin of the session); disabling archives it. It has the same four views over every issue of every non-archived project plus the "sem projeto" ones. Rows appear **once** (counts dedupe) with all their project chips; grouping by project (`group:project`) shows a shared issue under each of its projects, marked `⧉`. The overview is **never a membership target**: `projects` resolving to a `scope: all` note is ignored and `issue.set`/`issue.create` refuse it (`invalid_args`). Off by default.
- A "general" project of lumi itself is just a normal project (for work owned by no component); the overview is the cross-component view.

### 3.3 Cycle and release

- `Ciclos/<nome>.md`: `lumi: cycle`, `title`, `start`, `end`, `goal?`, `capacity?`, `status: planned|active|closed`. Replaces sprints. An issue is in a cycle iff its `cycle` links it (one cycle per issue). Optional: a book with no cycle notes has no cycle UI. **Velocity** of a closed cycle = Σ `est` (1 when absent) of the issues whose `cycle` links it and whose `closed_at` ≤ its `end`; carried issues no longer link it, so they count where they finish. The burndown of the active cycle uses current scope (scope added mid-cycle is not tracked; v1's `➕` stamps have no v2 equivalent).
- `Releases/<nome>.md`: `lumi: release`, `title`, `due?`, `goal?`, `status: open|released`, `released_at?`. Replaces milestones. One per version for the whole book. An issue targets one release.
- Both are shared across projects; a project's cycle or release page is the same view filtered by it (§6).

### 3.4 References (`projects`, `parent`, `cycle`, `release`)

The four reference keys live in frontmatter, which neither lumi's `note.move` (SPEC-OPS §7.8: the scanner skips frontmatter, and in external mode frontmatter is not text) nor a git `mv` rewrites. They must survive renames without a book-wide rewrite.

- **Written form:** always the shortest unambiguous wikilink (`ShortestWikiTarget`), whatever `ctx.link_style`. Reason: Obsidian properties, Bases and Dataview treat only wikilinks in YAML as links; a markdown link in a property is a plain string. `ctx.link_style` (v1 P16, SPEC-OPS §7.8) keeps governing links lumi writes in bodies.
- **Resolution is scoped by kind** (`projects` → `lumi: project` notes, `parent` → issues, `cycle` → cycles, `release` → releases), so an unrelated `Server.md` elsewhere never captures `[[Server]]`. Order: (1) the link by the shared resolver (wikilinks, markdown links, paths); (2) for `parent`, the leading `<KEY>` token of the link text or bare value; (3) stem, `title` or an entry of `aliases`, case- and accent-folded, among notes of that kind. Several matches at one stage → `ambiguous`; none → `broken`. Readers show `broken`/`ambiguous` dimmed; nothing is auto-fixed.
- **Renames:** lumi's title setters (`project.set`, `issue.set`, `cycle.set`, `release.set` `title`) never rename files. A file rename done through lumi (`note.move`, explorer `r`) of a project, cycle or release note appends the old stem to its `aliases`, so step (3) keeps every reference resolving; issues need nothing (step 2). A reference resolved at step 2 or 3 is `stale: true` in reads; `issue.relink {after?}` rewrites stale references to the current shortest wikilink, ≤ 500 notes per request with a `next` cursor (explicit, never automatic, one changeset per request).

## 4. Registries

Both live in book settings next to `task_statuses` (`vaults.book_settings` / `.lumi/book.yaml`), validated like it (bounded size, tokens, cannot be agent-patched), absent = defaults.

### 4.1 Issue statuses (`issue_statuses`)

| id | Name (pt-BR) | Category | Board column |
|---|---|---|---|
| `backlog` | Backlog | backlog | yes (collapsed by default); `default: true` |
| `todo` | A fazer | todo | yes |
| `doing` | Fazendo | active | yes |
| `review` | Revisão | active | yes |
| `done` | Feito | done | yes |
| `canceled` | Cancelado | canceled | hidden on the board, shown in Lista with `status:all` |

- **Categories** (closed set): `backlog`, `todo`, `active`, `done`, `canceled`. Logic uses only the category (open = backlog/todo/active); names, icons and tones are cosmetic. A registry MUST have 2–12 entries with unique ids `[a-z0-9-]{1,24}`, at least one `todo` and one `done`, and exactly one entry with `default: true` (quick capture and `issue.create` without `status`; it SHOULD be in category `backlog`). Several entries MAY share a category (e.g. `refinar`, category `backlog`).
- **The backlog is a category, not a place.** "Backlog control" = the Lista filtered `status:backlog` (every status of that category), ordered by rank, where the user refines, estimates, ranks and assigns a cycle. v1's lanes Ideias/Pronto/Refinar disappear: refinement state is a label (`refinar`) or a status the book adds.
- `x` sets the first `done` entry; on a done/canceled issue it sets the first `todo` entry.
- Status ids are what is written to frontmatter. Readers also accept a display name (folded); writes always write the id.
- **Evolution.** Ids are stable; renaming, recolouring or re-categorising an entry rewrites no file (`closed_at` follows on the issue's next status write; reads use the category, not `closed_at`). An unknown id in a file (removed entry, hand edit, another book's registry) reads as category `todo`, is shown with its raw text and grouped under "Outros" (an extra column on the board); nothing is rewritten. `PATCH /settings` removing an id that issues still use answers `409 {in_use: {<id>: count}}` unless `force`; the supported path is `issue.remap {field: status, from, to}` first (§7).
- Relation to task markers (SPEC-PROJECTS §2): independent. Checkbox markers describe a line inside a note; issue statuses describe an issue. Categories reuse the task types' icon tones so they look alike. Under model 2 the agenda (SPEC-DATES §3.2) closes `lumi: issue` notes by this category, not by `StatusCloses`.

### 4.2 Issue types (`issue_types`)

| id | Name | Level |
|---|---|---|
| `epic` | Épico | 0 |
| `feature` | Feature | 1 |
| `task` | Tarefa | 2 (`default: true`) |
| `bug` | Bug | 2 |
| `chore` | Manutenção | 2 |

- 1–12 entries; each `{id, name, level 0..3, icon?, tone?, default?}`, exactly one default. `level` orders the hierarchy: a **write** that sets `parent` or `type` MUST leave every edge with the parent at a **strictly lower level** than the child (epic → feature → task, bug under a feature or epic). Equal-level nesting (task under task) is refused; use another type or a checklist. Depth is therefore at most 4.
- **Readers never trust the rule.** A registry change, a hand edit, Obsidian, or two valid concurrent writes (peer A sets `X.parent = Y` while peer B changes `Y`'s type to a lower level, per-key LWW on different notes) can leave a violating edge or even a parent cycle. The tree builder walks parents with a visited set and a depth cap of 8; an edge that violates the level rule, exceeds the cap or closes a cycle is `broken_parent`: the child is shown at the root with a warning chip, its subtree intact, and rollups skip the edge. It never loops and never rewrites. Writes that would touch such an issue's `parent` or `type` are validated against the current graph, so the user repairs it with an ordinary `>`/`t`.
- An unknown type id reads as the default type's level-2 leaf behaviour with its raw text shown; `issue.remap {field: type, …}` migrates ids.

## 5. Order: `rank`

- `rank` is a string over the base-62 digits `0-9A-Z a-z` **in ASCII order** (digits < uppercase < lowercase), compared bytewise (fractional indexing). Valid ranks match `^[0-9A-Za-z]{1,64}$` and never end in `0` (so there is always room before any rank); anything else reads as missing. An issue's position among **any** subset (a column, the backlog, a project, the overview) is its rank order; ties break by key (prefix bytewise, then `n` **numerically**, so `LUMI-41` < `LUMI-100`), then path.
- **One rank per issue for the whole book** (owner decision 3, kept). Frontmatter is per-key last-writer-wins outside the CRDT (protocol §14.6): a per-project rank map would be one key, so two people reordering the same issue in two different projects would clobber each other's order. A single scalar rank makes every reorder an independent single-key write. A project or column is a filtered view of the same order; moving in project A can reorder an issue relative to B-only neighbours, which nobody sees in B's view because B shows only its own issues.
- **Generation** `between(a, b)` (`a` empty = before everything, `b` empty = after everything), `go/ops/rank.go`, exact bytes in vectors: walk the digit positions of `a` and `b` (a missing digit of `a` is below `0`, of `b` above `z`); at the first position with at least one free digit strictly between them, pick a digit inside the **middle half** of the free digits, offset by `FNV-1a-32(key) mod` that half's width, and stop; when no digit is free, copy `a`'s digit and go one position deeper. The result is the shortest string strictly between `a` and `b` up to the jitter, never ends in `0`, and grows by one character only when a gap is exhausted at its length (about every 5 inserts into the same gap; ~120 inserts into one gap before 24 characters). Jitter makes two peers placing **different** issues in the same gap land on different ranks; the **same** issue placed twice lands on the same rank (idempotent); equal ranks are harmless (key tie-break).
- **Neighbours come from the executor.** `issue.move`/`issue.create` take `before` and/or `after` issue refs; the executor reads their current ranks from the issue index under the book's rank lock and passes them as `ctx.neighbors {before_rank?, after_rank?}`, so planners stay pure. One side given: the other is that issue's current neighbour in the global order. Refs that are now in the wrong order (a peer moved one) → `stale_address` with fresh rows. A neighbour with no rank: the op first ranks the rank-less rows up to and including it at the end of the ranked order (key order, ≤ 500 notes, else `invalid_args` naming `issue.rerank`).
- **Minimal diff:** a move is one meta patch on one note (`rank`, plus `status` and `closed_at` when the column changes). Different issues never interfere. Two moves of the same issue resolve per key (last writer wins); a mixed result (A's rank, B's status) is valid, because rank is not per column. In inline mode (local books, TUI) the patch lowers to one or two YAML line replacements.
- **Rerank.** Rank length above 24 flags the book `rerank_suggested` (in `project.status`). `issue.rerank {after?}` rewrites only **windows**: maximal runs (≤ 500 issues) of the global order that contain a rank longer than 12, respaced evenly at the shortest length inside the open interval between the ranks just outside the window. The global order is identical after every request, so an interrupted rerank is harmless; untouched issues are never rewritten (small git diffs). One changeset per request, `next` cursor, never automatic.
- A missing `rank` sorts after every ranked issue, by key. Migration and `issue.create` always write one.

## 6. The screen

A project opens like a file (v1 P21 holds): a `lumi: project` note is the registered note view; Reading shows the view, Edit/Source shows the markdown. There is no modal. The overview is the same view on its note.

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
| **Lista** (default) | rows grouped by status (or flat, or by project/type/cycle with `s g`), ordered by rank; the backlog is the `status:backlog` lens; `J`/`K` move the row one place (`issue.move`); plan mode = `V` select + `c` cycle | `issue.list` |
| **Quadro** | one column per non-hidden status (plus "Outros" when unknown ids exist); cards = issues in rank order; drag / `H L` change status, `J K` reorder | `issue.list` + `issue.move` |
| **Árvore** | the hierarchy by `parent` with fold (`zo zc za`), progress rollup per parent | `issue.list {tree}` |
| **Roadmap** | releases as diamonds, cycles as bands, epics and dated issues as bars (`start`..`due`), a today line | `roadmap.read` |

- **Filter bar** (`/`): space-separated terms, AND between terms, OR inside `a,b`: `type:bug,chore status:open|backlog|active|done|all|<id> project:<name>|none assignee:me|<user> cycle:current|next|none|<name> release:<name> parent:<key> label:<x> priority:p0,p1 due:<7d|overdue> text`. `!` negates (`type:!epic`). Values with spaces are double-quoted (`project:"Apple macOS"`). `open` is the default status filter. The grammar is one pure function with vectors (§10); the TUI, web and Apple parse identically; saved filters live in the project note's `filter` (default) and the view state (per pane).
- **Quick lenses** (filter presets, the `s` "show" prefix): `s b` backlog, `s c` current cycle, `s m` mine, `s o` open, `s n` sem projeto (overview), `s a` all; `s g` cycles the grouping. v1's Backlog and Sprint tabs become these.
- **Tree rules:** a child whose parent is not in the current filter shows under a dimmed *ghost* ancestor row so the hierarchy never breaks; ghosts are not selectable for edits. `broken_parent` children sit at the root (§4.2). A parent's progress = done est / total est over its descendant **leaves** (a leaf without `est` counts 1); a parent's own `est` is ignored when it has children. Rollups are computed.
- **Relatórios** is not a tab: `R` opens a header drawer (open/done counts, velocity over closed cycles, §3.3, burndown of the active cycle). In the overview it adds a per-project strip.
- **Quick capture** (`a`, or `Space n i`): one line, `!type` (`!bug`, `!feat` = a unique id prefix), `@user`, a whole-word `p0`..`p3`, `#label`, `+Projeto` (repeatable; `+"Nome com espaço"`; default: the current project, mandatory in the overview), `>KEY` parent, `~5` estimate; `\` before a token keeps it literal (`\p1`); the rest is the title. Enter creates after the cursor's row (else at the end of the backlog lens); `A` adds a child of the cursor's issue. The parser has vectors. Offline on a bound book the line is kept as **Pendente** and sent as `issue.create` with its idempotency key on reconnect; no file and no key exist until the server assigns one (no provisional names to rename later).
- **Issue detail is the note.** `Enter` opens the issue note in the pane (`o` in a split). Its **properties header** (v1 §4.1) shows type, status, projects (chips), parent, cycle, release, priority, est, assignee, dates; `j/k` between fields, `e`/`Enter` edits (one `issue.set`), and a computed "Subissues" strip lists children with progress (never written to the file).
- **Hands:** `x` done/reopen, `m` (or `gS`) status picker, `t` type, `p` projects (multi-pick with `Space`), `>` parent (picker over lower-level issues), `<` clear parent, `c` cycle, `r` release, `V` visual select (every change applies to the selection as one request), `dd` cancel (status → the first `canceled` entry, inline confirm; never deletes the file), `yy` copy link, `u` `.` `?` as in v1. In Roadmap, `t` stays "today" and `h l H L J K + -` keep v1's roadmap meaning; type is edited with `e` there.
- **Undo.** Frontmatter is not in the CRDT, so the Yjs UndoManager cannot undo these writes: on a bound book every project-view write goes through the executor and `u` reverts the last changeset of this pane (`headless-undo`, "Desfazer" toast), `Ctrl-r` re-applies it. A revert whose key changed since (a peer wrote it) is `stale_address` for that note and says so. Local books undo with the TUI's file restore.
- **Navigation:** `Space P p` project picker (last used first), `Space P l` Lista, `Space P b` backlog (Lista + `s b`), `Space P k` Quadro, `Space P t` Árvore, `Space P r` Roadmap, `Space P v` the overview ("visão geral"); `Space P o` + the same letter opens it in a vsplit (v1's `Space P o <x>` meaning kept). `1`–`4` and `]v`/`[v` switch views; `:projeto`, `:issue new <linha>`, `:ciclo`, `:release`. The view is per pane and in the web hash (`?view=list|board|tree|roadmap`).
- **Keymap.** The v2 view is a **new context `projects2`** in SPEC-KEYMAP and `spec/vectors/keymap`, so v1's `project` context rows stay valid for model-1 books during coexistence and are deleted at P4. Collisions checked for P0: `s` is free in `projects2` (v1's `s` sort lived only on the removed Issues tab); `g` stays the `gg`/`gS`/`gp` prefix and holds no lens; `o` is only "open in a split"; `m`, `c`, `p` are edit hands only.
- **Alive** (DESIGN-LANGUAGE): column and group changes use the shared-axis spring (≤ 220 ms); a moved card uses drag/FLIP; a new issue slides in at its rank; a remote change flashes. All off under Reduce Motion; nothing blocks input.
- **Removed vs v1:** the Projeto home tab (its header is the view header), Backlog and Sprint tabs (lenses), Issues table tab (Lista is it; `lumi-view: table` stays a generic note view), Relatórios tab (drawer), the keys `Space P s/i/g`, board notes as the issue store, `epicos/`, per-project `milestones/`, per-project `workflow`, the "Converter cartões" flow for project boards (the migration promotes cards, §9), lanes.

## 7. Ops (registry 1.7.0, additive)

Under `projects.model: 2` (§9) the project ops use v2 semantics; under 1 they behave exactly as in SPEC-PROJECTS §3.1. Every write is one planner returning minimal edits or a meta patch (SPEC-OPS §4), idempotent, with `ctx` carrying `issue_statuses`, `issue_types`, `today`, `neighbors`, and the rows the op reads.

- **Where frontmatter writes are planned.** On a bound book every v2 write is planned **by the executor** against the note's current frontmatter under the room op lock (SPEC-OPS §10.2); live clients never plan v2 meta patches locally (a stale `ctx.meta` would turn an add into a clobber). Local books plan in the TUI/CLI under flock. That is what makes list deltas and `closed_at` exact under concurrency; the remaining per-key LWW cases are hand edits and offline `$EDITOR` edits, which readers tolerate (§3.1, §4.2).

| Op | Scope | Does |
|---|---|---|
| `issue.create {title, type?, projects?, parent?, status?, priority?, est?, assignee?, start?, due?, cycle?, release?, labels?, before?, after?, body?, template?}` | multi (`note.create`; reads the parent chain and neighbours) | One note `<Issues folder>/<KEY> <title>.md`. `projects` defaults to the call's project context; in the overview it is required (`invalid_args`), and the overview is refused. `status` defaults to the `default: true` entry. `rank` from `before`/`after` (§5), else after the last issue of the default status's category in the project's view. The parent and its level are validated. Key from `issues.seq` under the book's key lock (§3.1). One note written: no card, no second step (v1 wrote two). |
| `issue.set {issue, field, value}` | multi (`note.edit`; reads the parent chain and children for `parent`/`type`) | Fields: `title, type, status, priority, est, assignee, start, due, labels, cycle, release, parent, projects, key` (`key: null` only = renumber). `projects` and `labels` take `{add?: [..], remove?: [..]}` (merged against the current list under the lock: concurrent adds both survive) or a full list (replaces); `projects` never becomes empty (`invalid_args`). `status` applies the `closed_at` rule (§3.1). `type` re-checks level against parent and children (`conflict` names the issue). `parent` checks existence, strictly lower level, depth ≤ 4, no cycle. `null` unsets (not for `title`, `type`, `status`, `projects`). The same value is a no-op. |
| `issue.move {issue, status?, before?, after?}` | multi (`note.edit`; 1 note, more only to rank rank-less anchors, §5) | Status and/or rank in one meta patch; the `status` step applies the `closed_at` rule. Idempotent (the jitter is per issue). |
| `issue.rerank {after?}` | multi | Windowed respacing (§5), ≤ 500 notes per request, `{next}` cursor. |
| `issue.relink {after?}` | multi | Rewrites `stale` references (§3.4) to the current wikilink, ≤ 500 notes, `{next}`. |
| `issue.remap {field: status \| type, from, to, after?}` | multi | Rewrites one registry id to another in every issue using it, ≤ 500 notes, `{next}` (registry removal path, §4.1). |
| `issue.list {query?, tree?, limit?, cursor?}` | multi, read | Rows `{path, key, title, type, status, category, priority, projects[], parent?, rank, cycle?, release?, assignee?, est?, due?, closed_at?, depth?, ghost?, broken?, stale?, broken_parent?, duplicate_key?, incomplete?}` sorted by rank; `tree` adds `depth` and ghosts, with rollups `{leaves, done, est, done_est, percent}`. `query` is §6.1's grammar. |
| `project.create {title, owner?, color?, start?, target?}` / `project.set {project, field, value}` | multi | One note in `Projetos/`. `project.set` fields: `title, status, owner, color, start, target, filter` (`title` never renames the file, §3.4). Archiving never touches issues. |
| `project.list` / `project.status {project, velocity?}` | multi, read | List with counts; `status` returns `{issues: {total, open, backlog, active, done}, by_type, cycle?, release?, velocity, health, rerank_suggested}`; the overview takes `project: "all"` and returns it per project. |
| `roadmap.read {project, query?}` | multi, read | v1's shape with `releases[]`, `cycles[]`, `issues[]` (dated, with `type`, `parent`), spans, today. |
| `cycle.create / cycle.set / cycle.plan {cycle, issues[], mode?}` / `cycle.close {cycle, carry? = next\|backlog, after?}` | multi | `plan` sets `cycle` on ≤ 500 issues (one changeset); `close` sets `status: closed` and re-points open issues to the next cycle or clears `cycle` (and for `backlog` moves them to the default status). Never deletes. |
| `release.create / release.set` | multi | One note in `Releases/`; `release.set status released` also sets `released_at`. |
| `project.migrate {project?, map?, promote_cards? = true, finish?, dry_run?, after?}` | multi | §9. |

- **Bounds.** Single-issue writes touch 1 note, plus up to 8 ancestors and the direct children read for `parent`/`type` checks. Bulk writes (`cycle.plan`, `cycle.close`, selection edits, `issue.rerank`, `issue.relink`, `issue.remap`, `project.migrate`) are capped at the multi-note limit of 500 per request, with a `next` cursor beyond it. Selection edits from a client are one `/ops` request with N `issue.set` actions (one changeset, one "Desfazer"), as P24.
- **Reads without the note limit.** Handing the planner up to 500 notes cannot serve a 5 000-issue book. The server keeps an **issue index** (like the agenda index in `internal/notes`: parsed frontmatter rows of every `lumi: issue`/`project`/`cycle`/`release` note, updated on every note change and rebuilt when a registry changes) and hands read ops and `ctx.neighbors` rows, not note text; reads paginate (`limit` ≤ 1000, `cursor`). Bound-book clients read rows from the executor and refresh them on `vault.head` / `/changes`; they keep the last rows for offline reading. Local books in the TUI/CLI read frontmatter directly. Planners stay pure over rows `{path, frontmatter, mtime}`.
- **Old clients and v1 ops** on a model-2 book: the executor answers `unsupported_model` for `milestone.create`, `epic.create`, `sprint.create/plan/close/status`, board-bound `issue.create`/`issue.move` args and v1 `issue.set` fields (`epic`, `milestone`, `sprint`), so a pre-P1 client can never write v1 structures into a v2 book. `card.promote` into a v2 book creates a v2 issue (type from the template, `projects` from the folder rule or the picker). Registry 2.0.0 removes the v1 ops after the coexistence period (§9).
- **AI agents (SPEC-AI).** All of the above go through the executor, so role ∩ token scope ∩ `ai_policy` applies unchanged. `issue.create/set/move/list`, `project.list/status`, `roadmap.read`, `cycle.*`, `release.*` are agent-reachable. Impact: (1) issue bodies are untrusted content and taint the run as today; (2) a run whose writes reach more than 20 distinct notes **cumulatively** (so splitting into small requests does not avoid it), and any `cycle.close`, `issue.rerank`, `issue.relink`, wait for human confirmation like destructive writes; (3) `project.migrate` and `issue.remap` need `vault.manage` (they change the book's model or its registries' meaning) and are therefore never reachable by an `lpk_` token, like `projects.model`, `issue_statuses`, `issue_types`, `issues.prefix` and the folder settings; (4) an agent cannot set `projects` to a project of a book outside its scope (references resolve book-locally).
- **Concurrency.** Keys: `issue.create` on a bound book takes the book's key lock and `issues.seq`, so two peers always get distinct keys; there are no offline creates (Pendente, §6.1); local books take the flock. On a federated book the counter belongs to the home server; a follower refuses `issue.create` (`forbidden`) until P1 decides how it forwards the op, so two servers never mint the same key. Two edits to different fields of one issue merge (per-key); the same scalar field is last-write; `projects`/`labels` deltas merge (executor-planned). `rank` follows §5.

## 8. TUI / CLI

| Command | Does |
|---|---|
| `lumi issue create <livro> <linha de captura> [--project P …] [--type T] [--parent K] [--status S] [--before K \| --after K]` | `issue.create` (the capture line of §6.1 or flags) |
| `lumi issue set <livro>/<chave> <campo> <valor\|+v\|-v\|nenhum>` | `issue.set` (fields also in pt-BR: tipo, projetos, pai, ciclo, release; `+v`/`-v` on `projetos`/`rótulos` send `{add}`/`{remove}`) |
| `lumi issue move <livro>/<chave> [<status>] [--before K \| --after K]` | `issue.move` |
| `lumi issue list <livro> [<filtro>] [--tree] [--json]` | `issue.list`; the filter is §6.1's text |
| `lumi issue rerank\|relink <livro>` · `lumi issue remap <livro> status\|type <de> <para>` | the maintenance ops, following `next` until done |
| `lumi project list\|create\|status [<projeto>\|--all]` / `lumi roadmap <livro>[/<projeto>]` | project ops; `--all` is the overview |
| `lumi cycle create\|plan\|close` · `lumi release create\|set` | cycle and release ops |
| `lumi project migrate <livro> [--project P] [--map "Bloqueado=doing" …] [--no-promote-cards] [--finish] [--dry-run]` · `lumi project migrate <livro> --revert` | §9 |

The TUI gets the four views as panes of the Bubbletea project screen (list, board, tree as text, roadmap as text timeline); keys follow §6. `--json` is `lumi-cli/1`.

## 9. Migration and coexistence

`projects.model` is a book setting: `1` (default for existing books) or `2` (default for books created after P3). A book is in one model; clients read the setting and render accordingly. v1 code paths stay untouched under 1.

**Principle: edit in place, move only project notes, flip last.** Issue files never move, so every body link, card link, Roadmap table link and external reference (git history, commit messages) to a v1 issue keeps working, and v1 views keep working on a project until the final step. The migration is two phases:

1. **Convert** — `project.migrate {project, map?, promote_cards?, dry_run?, after?}`, one v1 project per call (≤ 500 notes written, `next` cursor, one changeset per request, revertable). Re-runnable: it **recomputes** v2 fields from the v1 data, so a second run produces no edits (idempotent by result, not by a marker), and a run after someone moved a v1 card refreshes `status`/`rank`/`cycle`. No `project` = the dry-run plan for every project.
2. **Finish** — `project.migrate {finish: true}` (`vault.manage`, session only): moves each `<P>/project.md` to `Projetos/<title>.md` with `note.move` (body links to it are rewritten; issues already point at the new path, written in phase 1 as a wikilink to `Projetos/<title>`), and sets `projects.model: 2`. Refused while any project has unconverted issues, an unresolved `needs_mapping`, or the book has unsynced offline replicas.

| v1 | v2 (phase 1 unless said) |
|---|---|
| `<P>/project.md` | phase 2: `Projetos/<title>.md` (`note.move`); `key` → `legacy_key`, `workflow` → `legacy_workflow` (kept for rollback and the status map); `status: arquivado` → `archived`; `cadence`, sprint settings dropped from logic, kept as text |
| issues (`lumi: issue` under `<P>`, `<P>/notas/<KEY>-<n>…`) | **stay in place**; add `type` (`bug` when `labels` has `bug`, else `task`), `projects: ["[[Projetos/<title>]]"]` (merged with any existing value), `rank` (from card order: backlog lanes left to right, then sprints in path order; issues without a card after, by key), `cycle` (the sprint of its card; v1's "a later board wins"), `release` (from `milestone`, else its epic's milestone), `parent` (from `epic`). The v1 keys `epic`, `milestone`, `sprint` are removed in the same patch (no second source of truth; revert restores them); `target` becomes `due` when `due` is absent, else stays as text. Inline tokens of the issue's card that v1 chips showed because the note lacked the field (`est`, `due`, `start`, `assignee`, `priority`, labels) are written into the frontmatter. |
| `status` / lane | the frontmatter `status` (else the card's lane) is mapped, folded, by: an id or name in `issue_statuses`; `Ideias`/`Refinar`/`Backlog` → the default (backlog) status; `Pronto`/`A fazer` → `todo`; `Fazendo`/`Em andamento` → `doing`; `Revisão` → `review`; v1 `StatusCloses` words → `canceled` for cancelado/canceled/cancelled/arquivado, `done` for the rest and for the project's Complete lane; then `map`. Anything else is `needs_mapping` in the plan and **blocks the real run of that project** (no half-converted issue without a valid status). |
| legacy cards on the project's boards (no linked note) | with `promote_cards` (default): `card.promote` into a v2 issue (inline tokens → frontmatter, continuation lines → body, rank/cycle as above), the card rewritten to link it, so nothing a card held is left only in an unread board. Cards linking a non-issue note: reported, untouched. |
| `<P>/epicos/*.md` | stay in place; gain `lumi: issue`, `type: epic`, a new `key`, `projects`, `due` from `target`, `release` from `milestone`, `status` mapped as above; their issues get `parent` |
| `<P>/milestones/*.md` | `Releases/<name>.md`, **merged by name across projects** (the ten `v0.3.0` become one): `due` the earliest (others reported), `status: open` while any source is open, each source's body (checklist included) kept under a `## <Projeto>` heading. The milestone note stays, gains `legacy: release` and a link to the release. |
| `<P>/sprints/*.md` | `Ciclos/<name>.md`, merged by name **only when start and end are equal** (then `capacity` summed, goals listed per project); different dates → `Ciclos/<name> (<Projeto>).md`, reported. The sprint board stays where it is as a plain Kanban note (still valid, no longer read). |
| `<P>/backlog.md`, archived (`***`) cards | stay as plain Kanban notes; archived cards' issues keep their own status (a closed card with an open issue → reported). |

- **Dry run** returns `{edits, creates, merges, moves (phase 2 only), conflicts, needs_mapping, promoted_cards, unlinked_cards}` and writes nothing; the UI ("Migrar projetos" in Configurações do livro → Projetos) shows it first and lets the user fill the status map and the `issues.prefix` (default: the single v1 key, else `ISS`).
- **Concurrency during migration:** phase 1 runs through the executor like any op (per-note locks); live v1 users keep working, and a re-run picks up their changes. Real runs require no unsynced offline replica for the project's notes (else `conflict`, retry after sync).
- **Rollback:** `lumi project migrate <livro> --revert` (or the UI) sets `projects.model: 1` and reverts every migration changeset in reverse order (SPEC-OPS §12; notes edited since are reported as `stale_address` and left as they are). Changesets live 30 days, which bounds the rollback window; the dry-run screen says so.
- **Coexistence:** P1–P3 ship both models; v1 books keep working in every client. Flipping is a deliberate act; after it the executor refuses v1 ops (§7), so a client older than P1 can read but not corrupt a v2 book. v1 deprecation is announced at P3; registry 2.0.0 and v1 code removal come at least one release later (P4).
- The owner's `lumi-projeto` book converts to: one project per component (v1 folders `Configurações`, `Admin`, `Git`, `Leitura`, … become projects of the same names, and cross-component issues later gain a second project with `p`), one `v0.3.0`, and `Roadmap.md`'s hand table is replaced by the Roadmap view. Its existing links to issues keep resolving because no issue file moved.

## 10. Conformance

In `lumi-spec`, `vectors/projects2/`:
- `rank.json`: `between` exact bytes (start, end, both, prefix-related neighbours like `a`/`a1`, the never-ends-in-`0` rule), jitter determinism (same key twice = same rank, different keys in one gap = different ranks in order), key tie-break with numeric `n`, a growth bound (200 inserts into one gap stay ≤ 40 characters), rerank windows (global order preserved after every chunk, untouched rows unchanged), rank-less anchors.
- `refs.json`: the resolution chain (link, key token, stem/title/aliases), kind scoping, `ambiguous`, `broken`, `stale`, rename-with-aliases, `relink`.
- `query.json`: the filter grammar (terms, negation, OR lists, quoting, `me`, `current`, `none`, dates) over a fixture book; and `capture.json`: the capture line parser (escapes, quoted projects, whole-word priority).
- `tree.json`: level rule on writes, `broken_parent` on reads (level violation, cycle, depth over the cap), ghost ancestors, leaf rollup.
- `registry.json`: validation (one default, unique ids), unknown status/type reads, `in_use`, `remap`.
- `ops.json`: every §7 op (create with multi-project, `issues.seq` after deleting the newest, duplicate keys, set `projects` add/remove/full/empty, `parent`/`type` conflicts, move, `closed_at` state rule both ways, plan, close, overview refused as a target), plus `unsupported_model`.
- `migrate.json`: a v1 fixture (the example book's `Lumi App`, and a two-project one with duplicate milestones, same-name sprints with equal and different dates, a custom lane, legacy cards with tokens and continuation lines, an issue whose card token supplies `est`) → expected v2 files, dry run, second run with no edits, re-run after a v1 card move, `needs_mapping` blocking, finish, revert; body links to issues unchanged.
- `concurrency.json`: two peers moving different issues, the same issue (mixed per-key outcome), inserting different issues into the same gap, `projects` add vs add, add vs remove, status done vs reopen (`closed_at` consistent), creating keys.
- `keymap/` additions for context `projects2` (SPEC-KEYMAP; one table, one change).
- Go reference in `go/ops/projects2.go` + `go/ops/rank.go`; TS and Swift ports run the same vectors (clients need `rank`, `query`, `capture`, `tree` and `refs` locally for optimistic paint and offline reading; writes are executor-planned on bound books); the TUI uses the Go planners.
- Clients keep screen tests (view order, filters reachable by keyboard only, goldens for the TUI in pt-BR and English) and the hard-coded copy lints.

## 11. Rollout and budgets

| Wave | Delivers |
|---|---|
| **P0** | This spec accepted; registry 1.7.0, Go planners (`projects2.go`, `rank.go`), vectors, keymap context `projects2`; `issue_statuses`/`issue_types` validation; SPEC-OPS (allow-list keys, §3) and SPEC-KEYMAP edits. No client change. |
| **P1** | Server: issue index, executor wiring (`ctx.neighbors`, key lock and `issues.seq`, rank lock, cursors, executor-only planning of v2 meta), book settings (`projects.model`, registries, folders, prefix), `unsupported_model` for v1 ops on model-2 books, agent confirmation rule, `project.migrate` (both phases, revert); TUI/CLI verbs and text views. |
| **P2** | Web: the project view (Lista, Quadro, Árvore), filter bar, quick capture (with Pendente), pickers, properties header, overview toggle; TS planner port. |
| **P3** | Mac parity; Roadmap and the Relatórios drawer on all three; "Migrar projetos"; v2 default for new books; v1 deprecation notice; templates for v2 (`Modelos/Projeto/`). |
| **P4** | Registry 2.0.0: v1 ops, the keymap context `project` and v1 code removed; optional one-way **Kanban export** of a view (a generated Obsidian-kanban note, never read back); Bases/Dataview recipes in the docs. |

Budgets (copied into `docs/PERF-BUDGETS.md` §3.6 in P0): open a project view with 5 000 issues, first paint ≤ 100 ms from the first index page (virtualised rows; 60 fps scroll); filter keystroke → repaint ≤ 50 ms at 5 000 issues; `issue.move` optimistic paint ≤ 16 ms, durable ≤ 300 ms p95 on the executor; server read op over 5 000 rows ≤ 150 ms p95; index update after a note change ≤ 5 ms; TUI first render ≤ 150 ms at 5 000 issues; no new eager bundle weight (the view is a lazy chunk, ≤ 25 kB gz).

Security and LGPD: no new routes; assignees are usernames already in the book; changesets record op names and addresses, never values (SPEC-OPS §10.6); the issue index lives in server memory/DB under the book's access rules and is wiped with the book.

## 12. Owner decisions

Adopted as defaults until the owner reviews them. Everything else in this spec (registries, filter grammar, keys, wave order) is cheap to change later; these three are not, because they change files on disk.

1. **File format of an issue.** Recommended: frontmatter fields exactly as §3.1, `projects` a list and `parent`/`cycle`/`release` single references, **always written as wikilinks** (the only links Obsidian properties and Bases understand; bodies keep `link_style`), `rank` a string, `closed_at` state-based, no stored board and no per-project lists. Alternative: keep issue data in `project.md`-owned lists or board notes (rejected: two sources of truth, the cause of v1's confusion); or markdown links in frontmatter (rejected: invisible to Obsidian as links).
2. **Folder layout.** Recommended: kind by `lumi:` key, new issues in one flat `Issues/`, one note per project in `Projetos/`, shared `Ciclos/` and `Releases/`; migrated v1 issues and epics **stay where they are** so no link breaks. Alternatives: move every issue into `Issues/` during migration (rejected as a default: markdown links in bodies and other notes break or need a book-wide rewrite that exceeds the 500-note bound; a later explicit `note.move` stays possible); one folder per project with cross-links (rejected: "lives once" cannot hold).
3. **Rank storage.** Recommended: one fractional `rank` string per issue for the whole book, midpoint-in-the-middle-half plus key jitter, explicit windowed `issue.rerank`. Kept after review because frontmatter is per-key LWW outside the CRDT: a per-project rank map would be one key and concurrent reorders in two projects would overwrite each other. Alternatives: a `rank` map per project (that clobbering, bigger diffs) or order by file position in a board note (v1; conflict-prone). If per-project order proves necessary, it can be added later as one key per project (`rank_<id>`), never a map.

## 13. P0 details (fixed by the reference planners and vectors)

Where the spec left a choice, the reference code (`lumi-spec` `go/ops/rank.go`, `projects2*.go`) took the simplest deterministic rule; `vectors/projects2` pins each one. Clients port these rules, not their own.

**Rank (§5).**
- Alphabet `0-9A-Za-z`, compared bytewise; valid = 1..64 characters and not ending in `0`. Anything else reads as missing.
- `between(a, b, key)`: digit by digit. When the free digits `lo..hi` (strictly between a's and b's digit) exist, take the middle half of them and pick `lo + w/4 + jit mod (w − 2·(w/4))`, with `jit` = FNV-1a 32 of the key (the issue's key, else its path) masked to 31 bits. With no free digit copy a's digit (0 when a is exhausted) and go one digit deeper. `a ≥ b` or an invalid end is `rank full` (the executor answers `stale_address` for neighbours in the wrong order). Longer than 64 is also `rank full`.
- Thresholds: a rank over 12 characters is respaced by `issue.rerank`; over 24 sets `rerank_suggested`.
- Respacing: the shortest length `L` whose valid numbers between the bounds number at least `count`; the k-th rank is the ordinal `a + ⌊(2k−1)·m / (2·count)⌋` mapped back to base 62, computed with big integers.
- Order: rank, then key (prefix bytewise, `n` numerically, whole key bytewise), then path; an issue without a valid rank sorts after every ranked one by key. Equal ranks are harmless: a placement next to an issue uses the nearest strictly lower or higher rank as the other bound, so the issue lands beside the whole tie.
- Rank-less anchors (`before`/`after` naming an issue without a rank) are ranked first, in order after the last ranked issue, in the same changeset.

**Keys and files.** The next key is `prefix-(max(issues.seq, highest numeric suffix of any issue key, file-name keys of v1 issues included) + 1)`; deleting the newest issue therefore never recycles its key. `issue.create` returns `{path, key, seq, rank}` and the executor stores `seq`. Files are `<Issues folder>/<KEY> <title>.md` with unsafe characters turned into spaces, whitespace collapsed, cut at 80 UTF-16 units on a word boundary. A duplicated key makes the address `ambiguous`.

**`closed_at`.** Entering a closed category (done or canceled) writes today when the field is absent (an existing one is kept); entering any other category removes it; setting a closed status again repairs a missing one; creating an issue already closed writes it.

**Writes.** `issue.set` with the current value is a no-op (no step). `projects` and `labels` accept a full list or `{add, remove}`; removal of unknown entries is ignored; `labels: []` unsets, `projects` never ends empty and never holds the overview (`scope: all`). `title` never renames the file. A v1 field or argument on a model-2 book is `unsupported_model`, as is any v2-only op on a model-1 book. `note.move` of a project, cycle or release note on a model-2 book appends the old stem to `aliases` (no duplicates) so references resolve as `stale`, not `broken`.

**Cycles.** `cycle.close` closes the cycle (a no-op when already closed) and carries every open issue to the next cycle (when the closed one is current: the next planned one; otherwise the earliest not-closed cycle starting after its end); with none, `invalid_args`. `carry: backlog` clears `cycle` and moves the issue to the default status. Closed issues keep their cycle. `cycle.plan` takes `mode: add | remove`; `remove` only clears issues that point at that cycle.

**Reads.** `issue.list` returns `{rows, total, next}` where `next` is a numeric offset cursor; `limit` ≤ 1000. The default status filter is `open` (backlog, todo and active categories); text terms match the folded title and key.

**Migration (§9).** `project.migrate` reads the key prefix from `issues.prefix`, else the single v1 project's key, else `ISS`; keys are minted per project in dry-run order and not reused across projects. Promoted cards become issues under `Issues/` and their cards link them; a later run recognises such a card as the existing issue. Ranks follow the order D (§9); a run is a no-op when the converted issues' ranks are already strictly increasing along D, so converting a second project later (ranked after the first) does not rewrite the first. Links written by the migration are the shortest unambiguous wikilink at the time (path-qualified while v1 notes of the same name still exist). `finish` is refused (`conflict`) until every project is converted and mapped.

**Deferred past P0.** `card.promote` into a model-2 book (P1, executor); the depth-cap case of §4.2 is unreachable under the strict level rule (max chain length is the 4 levels) and has no vector; server-only parts (locks, issue index, settings, `unsupported_model` enforcement on the wire) are P1.
