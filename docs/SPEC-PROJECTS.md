# lumi projects: task statuses, sprints, milestones, epics and issues over markdown

> **Evolving into** `docs/SPEC-PROJECTS-V2.md` (proposal, 2026-12-06): issues as book-level notes with several projects, parents and types; projects as views. This file stays normative until the owner accepts v2; §2 (task statuses) survives unchanged.

- Status: **normative** for the server, the TUI/CLI, the web and the Apple client. Written 2026-12-03 (owner request: "implemente mais ferramentas para gerenciamento, como scrum, sistema de sprint, milestone e etc, tornando um bom app para gerenciamento de projetos, rodando em markdown por baixo; e mais opções de marcações como `- [!]`, `- [?]` e diversos outros, tendo um efeito diferente e funcionando como um toggle; pode até ter uma lógica diferente como `- [x!]`").
- Data that proves parity lives in `lumi-spec`: `ops/registry.json` **1.6.0** (1.5.0: `task.setStatus`, `card.setStatus`, `milestone.create`, `epic.create`, `issue.create`, `issue.set`, `issue.list`, `roadmap.read`, the extended `project.status`; 1.6.0: `issue.move`, `issue.create` `board`/`index`; `issue.link.add`, `issue.link.remove` of §3.4 are accepted, not yet in the registry (lands with 1.12.0)), `ops/vectors/status.json`, `status-concurrency.json`, `projects.json`, `projects-concurrency.json`, the family `vectors/taskstatus/` and the LFM suite `vectors/lfm/task-status.json` (LFM 1.3). The Go reference is `go/ops/status.go` + `go/ops/projects.go` (`go/ops/issuelinks.go` and `issue-links.json` land with 1.12.0). Vectors win where they are more precise than this prose.
- Related: `docs/SPEC-OPS.md` §4.3 (meta keys), §5.2 (task addresses), §5.4 (tokens and stamps), §7.2–§7.5; `docs/SPEC-LFM.md` §3.4 (task list items); `docs/SPEC-DATES.md` §3.2 (agenda), §3.4 (recurrence); `docs/SPEC-TEMPLATES.md` (templates and folder rules); `docs/SPEC-PARTE2.md` §5 (Kanban).
- Projects v2 (owner feedback 2026-12-03, authoritative): *"os projetos é para abrir como um arquivo normal; as opções e separação está boa; cada issue pode ser uma nota, inclusive os valores do kanban; lembra que o lumi, embora funcione bem com o mouse, é keyboard first, vim motion; o app é vivo e gostoso de usar"*. §4 (the project note view), §4.1 (project boards), §3.1 (`issue.move`) and SPEC-KEYMAP §4.3/§4.4 carry it.
- Keywords MUST / SHOULD follow RFC 2119.

## 0. TL;DR

1. **Markers are statuses.** `[ ]` `[x]` `[/]` `[-]` `[>]` `[<]` `[!]` `[?]` `[*]` `["]` `[i]` `[b]` `[I]` `[p]` `[c]` `[l]` come from a per-book registry (Obsidian Tasks custom statuses + the alternate-checkbox convention). Each status has a type (TODO, IN_PROGRESS, DONE, CANCELLED, NON_TASK), a `next` for the click cycle, an icon and a tone.
2. **Compound markers** `[<status><modifier>]` add `!` (importante), `?` (dúvida) or `*` (destaque) on top of a status: `[x!]`, `[/?]`, `[ *]`. A lumi extension; Obsidian shows them as text.
3. **`x` still toggles done.** An open status becomes `x`, a done or cancelled one becomes a space; the modifier stays. A click advances to `next`; a picker sets any status (`task.setStatus` / `card.setStatus`).
4. **A project is a folder of markdown**: `project.md`, `backlog.md`, `sprints/`, `milestones/`, `epicos/`, `notas/`. Frontmatter holds the facts; links in frontmatter tie them together; an issue's sprint and lane are where its card is. Computed things (progress, velocity, health, overdue) are never written.
5. **A project opens like a file** (projects v2): `project.md` is a note view with six tabs (Projeto · Backlog · Sprint · Roadmap · Issues · Relatórios) in any pane; every card of a project board is an issue note, moved with `issue.move` (card and status in one plan).
6. **Reads summarise, ops write minimal edits.** `project.status`, `roadmap.read` and `issue.list` are multi-note reads over the project folder; `issue.create` / `issue.set` / `milestone.create` / `epic.create` write frontmatter and cards with the usual planner guarantees (SPEC-OPS §4).

## 1. On disk

```
<P>/project.md               lumi: project, key, status, owner, cadence, workflow, start, target
<P>/backlog.md               board (lanes Ideias | Pronto | Refinar)
<P>/sprints/2026-S49.md      board, lumi: sprint, start, end, goal, capacity, status
<P>/milestones/<nome>.md     lumi: milestone, title, due, status (aberto | concluído), goal; body = description + checklist
<P>/epicos/<nome>.md         lumi: epic, title, status, milestone (link), owner, color, start, target
<P>/notas/<KEY>-<n> <t>.md   lumi: issue, title, status, assignee, est, due, start, target, epic (link), milestone (link), priority, labels, links (§3.4)
```

- `project.create`, `sprint.create`, `sprint.plan`, `sprint.close`, `sprint.status` and `card.promote` keep their SPEC-OPS §7.5 meaning. `card.promote` writes `title`/`status`/`due`/`assignee`; into a project (a `<KEY>-<n>` note, 2026-12-03 lead decision) it also writes `lumi: issue` and renders the template with the issue variables `{{key}}`/`{{project}}`, exactly as `issue.create`.
- **Issues** of a project are the notes under the project folder with `lumi: issue`, plus the notes under `<P>/notas/` named `<KEY>-<n>[ <title>].md` for the project's `key` (what `card.promote` creates). `<KEY>-<n>` is the issue key; `n` is the highest number in the book + 1.
- **Links** in frontmatter values (`epic`, `milestone`) are written as the target's book-relative path, `.md` kept, double-quoted (`"Lumi App/milestones/GA.md"`), never in `ctx.link_style` and never as a wikilink (amended by the owner decision of 2026-12-08, SPEC-PROJECTS-V2 §3.4; before it they followed `ctx.link_style`). Readers accept that path, and still accept the legacy forms: a markdown link (exact), a wikilink (shortest path, SPEC-OPS §7.8) or a bare name or path matched against the project's milestones/epics (file stem or title, case-insensitive).
- **Cards reference issues by link.** The issue of a card is the first link on its first line that resolves to an issue. On a project board (projects v2) every card SHOULD be an issue: its chips (status, assignee, est, due, start, priority, labels, epic, milestone) come from the issue note's frontmatter; inline tokens of a legacy card still render and win only for a field the note lacks. An issue's board, lane and sprint are those of its card (the backlog first, then sprints in path order; a later board wins). The `sprint` frontmatter key is allowed (hand-written) but never written by an op.
- **Closed issues, epics and milestones**: the frontmatter `status` closes it when, compared case- and accent-insensitively (NFD without combining marks, lowercased, trimmed), it is one of `done, closed, feito, feita, concluído/concluída, fechado/fechada, resolvido/resolvida, cancelado/cancelada, canceled, cancelled, arquivado/arquivada`, or equals the last (Complete) lane of the `workflow` of the nearest project enclosing the note (`StatusCloses`, shared by `project.status`, `issue.list`, `roadmap.read` and `agenda.read`); or, for an issue, its card is done (a DONE/CANCELLED marker or a `**Complete**` lane). SPEC-DATES §3.2 uses the same rule for every dated note.
- **Estimates**: issue `est` (number), else the card's `[est:: n]`, else 1 (the `sprint.status` rule). Multi-note reads use the issue's `est` for its card; `sprint.status` (single note) keeps reading card tokens only.

## 2. Task statuses ("marcações")

### 2.1 The registry

A book's registry is `task_statuses` in its settings: `vaults.book_settings` for bound books (`GET/PATCH /api/vaults/:vault/settings`), `<book>/.lumi/book.yaml` for local books. Absent or empty = the defaults. Planners receive it as `ctx.task_statuses`.

| Marker | Name (pt-BR) | Type | Next (click) | Icon | Tone |
|---|---|---|---|---|---|
| `[ ]` | A fazer | TODO | `/` (default registry; was `x`, amended by SPEC-QUADRO-VIVO §9.1, preset "Ciclo em dois passos" keeps `x`; the `taskstatus` `cycle` vectors follow) | circle | muted |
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
- **Validation** (`ValidateTaskStatuses`, the server's PATCH and local readers): 1–64 entries; each `symbol` one BMP character that is not a line break, `[` or `]`, unique; `type` one of the five; `name` 1–40 characters; `next` names an entry; `icon` an optional token `[a-z0-9-]{1,32}` and `tone` an optional SPEC-CORES-TIPOS §2 tone on write (hex refused; a stored invalid tone reads as the entry's default tone; amended by SPEC-CORES-TIPOS §12 A8; `icon` stays its own family, not the kind icons); the registry MUST contain a TODO space and a DONE `x` (the toggle and GFM depend on them). A local `book.yaml` that fails validation reads as the defaults. `PATCH {"task_statuses": []}` restores the defaults; the view returns the effective list and `task_statuses_custom`.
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
| `issue.create {project, title, status?, assignee?, est?, due?, start?, target?, priority?, labels?, epic?, milestone?, sprint?, board?, lane?, index?, body?, card?, template?, folder?}` | multi, `note.create` + `note.edit` | Creates `<folder or P/notas>/<KEY>-<n> <title>.md` with `lumi: issue` and the given fields (epic/milestone resolved to links; labels from a list or a comma string, `#` dropped). Unless `card: false`, a card `[<KEY>-<n> <title>](rel.md) ^id` (or the wikilink) goes to `index` (1.6.0; default the end) of `lane` (default the first lane) of `board` (1.6.0: the backlog or a sprint, by path, sprint name or `backlog`; not with `sprint`, `invalid_args`), else of the named `sprint`, else of the backlog; `status` defaults to that lane's title (`A fazer` without a card). The body comes from `template`, else the issues folder's folder rule template (SPEC-TEMPLATES rendering with the issue variables `{{key}}` and `{{project}}`, in the body and the frontmatter; the template's allow-listed frontmatter fills fields the issue leaves empty), else `# <title>` + `body`. With a template, `body` goes at the template's first `{{cursor}}`; else at the end of the first section headed `Descrição` (any level, case and accents ignored); else after the template, past a blank line. Steps: the note, then the card (both inserts). Result `{path, key, board?, card?, template?, rule?}`. Needs a project `key`. |
| `issue.set {issue, field, value}` | multi, `note.edit` | Sets one frontmatter field: `title, status, assignee, est, due, start, target, priority, labels, tags, epic, milestone` (`null` unsets; the same value is a no-op). `status` also moves the issue's card to the lane of that name on its board (case-insensitive; the status takes the lane's spelling; `**Complete**` checks it). `sprint` moves the card (or adds one) to the end of the sprint's first lane, `null` = the backlog, deleting it from its old board (insert before delete) and setting `status` to the lane; it never writes `sprint`. Cards moved across folders keep their relative links. Idempotent. |
| `issue.move {issue \| card + from, board?, to_lane?, to_index?}` (1.6.0) | multi, `note.edit`, idempotent | Moves an issue's card and sets the issue's `status` to the destination lane's title, in one plan (one changeset, one undo). The card is the issue's (`issue`, found like `issue.list`: the backlog, then sprints; a later board wins) or the one `card` addresses on board `from`. `board` is the destination (a path, or in a project a sprint name or `backlog`; default the card's board; an issue without a card → the backlog). `to_lane` is a lane ref, exact as `card.move` (unknown → `stale_address`), default the card's lane on the same board or the first lane; `to_index` default the end. Within a board the board step is `card.move`'s (entering a `**Complete**` lane checks the card and stamps `✅` when `ctx.stamp`; leaving it unchecks); across boards it inserts in the destination before deleting from the source (`sprint.plan`'s order; a `^id` added when missing; relative links rewritten). An issue without a card gains one. A card that links no issue moves the same way without a status step (legacy cards). Steps: the destination board, the issue (only when its status changes), the source board (across boards). Result `{board, card, issue?, status?, from?}`. |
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

- The server hands the project ops (`project.status`, `roadmap.read`, `issue.list`, `issue.create`, `issue.set`, `issue.move`, `milestone.create`, `epic.create`; `sprint.create` reads only `project.md`) every note of the project folder (`issue.set`, `issue.move`: the folder above the issue, or above `from`, holding `project.md`; a project at the book root: the whole book), bounded by the multi-op limit (500 notes); `issue.create` also gets its template candidates and the rules' templates. `ctx.task_statuses` comes from the book settings for every plan, and the agenda index rebuilds a book when its registry changes.
- Local books plan in the TUI/CLI with the same planners (inline frontmatter), reading `task_statuses` from `.lumi/book.yaml`.
- Live clients (web, Mac) plan `task.setStatus` / `card.setStatus` locally (SPEC-OPS §11) and call the executor for the multi-note ops of bound books (`issue.create`, `issue.move`, `issue.set`, `card.promote`), so a board gesture on a project board is one changeset and one "Desfazer".
- **Converter cartões em issues** (board ⋯ / palette, project boards): the candidates are the cards whose first line links no note (no wikilink, no internal markdown link) and has a title; the client shows the count, then sends one `/ops` request with one `card.promote` per card (one changeset; the executor replans each op over the notes the previous ones left, so `KEY-n` stays sequential). No batch op is needed (decision P24).

### 3.4 External links on issues (LUMI-345; accepted, not yet in the registry (lands with 1.12.0))

> **Status: accepted, not yet in the registry (lands with 1.12.0).** This section is accepted and normative for 1.12.0, but registry 1.11.0 has no `issue.link.*` op, no `links` property type and no `note.meta.set` guard; no client or server implements it yet. Only the icon ids `link.commit`, `link.pr` and `link.repo` ship now (`spec/vectors/icons`).

An issue can point at work that lives outside the book: a commit, a pull or merge request, a repository, or any web page (a CI run, a design file, a ticket elsewhere). Both project models (v1 and SPEC-PROJECTS-V2) use the same key and ops; nothing here depends on a particular forge.

**On disk.** The issue frontmatter key `links` is a flat list of strings. Each item is one canonical URL (below), written bare or as a markdown link when it has a title:

```yaml
links:
  - "https://forge.example/acme/app/pull/12"
  - "https://forge.example/acme/app/commit/0123456789abcdef0123456789abcdef01234567"
  - "[Build log](https://ci.example/runs/981)"
```

- In the title, `\`, `[` and `]` are escaped with `\`; the URL is everything between the first unescaped `](` and the final `)`.
- Only these two shapes are written. The kind, repository and ref are **derived** from the URL every time it is read, never stored (§1: computed things are never written). A flat list of strings is what every reader of the frontmatter subset already parses, what the server's per-key meta path already stores, and what Obsidian shows as a list property with clickable URLs. A list of maps would need all of that to change.
- At most **32** links per issue, and the rendered key at most 4 KB (the meta patch limit, SPEC-OPS §4.3). A lone string (`links: https://…`, hand-written) reads as a list of one. A map is unreadable: the ops refuse it rather than overwrite it.
- `links` is **not a wikilink or note reference**. Links to notes stay in `parent`, `projects` and the body (SPEC-LFM §3.7: lumi never writes `[[ ]]`). An item whose URL has no scheme is invalid (below), so a note path can never be mistaken for one.

**URL rules (`CanonicalLinkURL`).** A URL is accepted only when all of these hold, checked in order. The first failure is the refusal reason (`invalid_args`, `details.reason`):

| # | Rule | Reason |
|---|---|---|
| 1 | trimmed, non-empty | `url_malformed` |
| 2 | at most 1024 bytes | `url_too_long` |
| 3 | printable ASCII only, with no space, `"`, `<`, `>`, `\`, `^`, `` ` ``, `{`, `\|`, `}` (non-ASCII hosts are written in punycode, other characters percent-encoded) | `url_malformed` |
| 4 | a scheme, and it is `https` (any case). `http`, `javascript:`, `data:`, `file:`, `mailto:` and the rest are refused | `url_scheme` (`url_malformed` when there is no scheme) |
| 5 | `https://` followed by an authority | `url_malformed` |
| 6 | no userinfo (`user@`, `user:password@`) | `url_credentials` |
| 7 | the host is a DNS name (labels `[a-z0-9-]`, 1–63 characters, no leading or trailing `-`, compared case-folded) or an IPv6 literal; an optional port 1–65535 | `url_malformed` |
| 8 | every `%` is followed by two hex digits | `url_malformed` |
| 9 | no credential parameter in the query or the fragment: a `&`- or `;`-separated name, case-folded, among `access_token`, `token`, `private_token`, `id_token`, `refresh_token`, `password`, `passwd`, `pwd`, `secret`, `client_secret`, `api_key`, `apikey`, `auth`, `sig`, `signature`, `x-amz-signature`, `x-amz-credential`, `x-goog-signature`, `x-goog-credential`; and no lumi token (`lp[acks]_` followed by 16 or more of `[A-Za-z0-9_-]`) anywhere | `url_credentials` |

The **canonical form** is `https://`, then the lowercased host, then the port (`:443` dropped), then the rest exactly as written. A bare host gets the path `/`. Paths, queries and fragments are case-sensitive and never rewritten: lumi does not guess that two different strings name the same page. Two URLs are the same link when their canonical forms are equal.

A **title** is trimmed, 1–120 UTF-16 code units, with no control character, U+2028, U+2029 or U+FFFD (`title_invalid`).

**Kinds (`IssueLinkOf`).** The kind comes from the shape of the canonical URL's path, never from the host name, so a self-hosted forge works the same as a public one. Empty path segments are dropped. In the repository path, a `-` segment ends it (as in `/grp/app/-/commit/…`), and it needs at least two segments.

| kind | path shape | `repo` | `ref` | default label | icon (SPEC-NAVEGACAO §6) |
|---|---|---|---|---|---|
| `commit` | `<repo…>/commit/<hex>` or `<repo…>/commits/<hex>`, the hash 7–64 hex digits and the last segment | the segments before | the first 7 hex digits, lowercased | `repo@ref` (`acme/app@0123456`) | `link.commit` |
| `pr` | `<repo…>/pull/<n>`, `pulls/<n>`, `merge_requests/<n>` or `pull-requests/<n>` (n from 1 to 9 digits, no leading zero), with at most one more segment after it (a tab such as `/files`) | the segments before | `#n` | `repo#n` (`acme/app#12`) | `link.pr` |
| `repo` | a last segment ending in `.git` (the clone URL) | the path without `.git` | — | `repo` | `link.repo` |
| `url` | anything else, including a bare `<owner>/<name>` page | — | — | host + path, without the query, the fragment or a trailing `/` | the site icon, else `link.external` |

The examples above are illustrations, not a list of supported vendors. A title, when present, replaces the default label. The view a planner returns and a client shows is `{url, kind, host, repo?, ref?, title?, label}`.

**Ops** (single-note, kind `markdown`, cap `note.edit`, idempotent, not destructive). The note MUST be an issue (`lumi: issue`; else `invalid_args`, reason `not_issue`).

| Op | Does |
|---|---|
| `issue.link.add {url, title?}` | Canonicalises `url`. If the issue already has an item with that canonical URL, the item keeps its place: with no `title`, or the same one, nothing is written (`outcome: unchanged`); a different `title` rewrites that item (`retitled`; `""` clears the title). Otherwise the item goes at the end (`added`; a 33rd link is `too_many`, a key over 4 KB is `too_large`). Result `{link, index, outcome, count}`. |
| `issue.link.remove {url}` | Removes every item whose URL is the argument's canonical form, or whose URL is the argument exactly as written (so a hand-written item that breaks the rules can still be removed). A missing link writes nothing (`removed: 0`). Removing the last link unsets `links`. Result `{removed, count}`. |

- Both ops write one per-key meta patch (external mode) or minimal edits of the YAML block (inline mode), with `meta_inverse` / `inverse` as usual, so "Desfazer" and changeset revert work unchanged.
- One op per link rather than a whole-list `issue.links.set`. An outside system adds a link without reading the list first, retries are safe (idempotent by URL), and two writers adding different links never drop each other's: the executor plans each op on the current value. A whole-list set would need a read-modify-write and would lose concurrent adds.
- They are not `issue.set` fields: `issue.set` is a multi-note op (status moves cards), and the link ops touch only the issue note, so they plan on one note like `comment.*`.
- `note.meta.set` MUST refuse to **set** `links` on an issue (`invalid_args`, reason `issue_links_op`), so every item an op writes has passed the rules. It may still unset it. On any other note `links` stays an ordinary user property (SPEC-PROPRIEDADES §5).
- Hand edits (in an editor, Obsidian, git) can still put anything there. That is why the display rules below re-validate on read.

**Display (every client).**

- Readers run `IssueLinkOf` on every item. A valid item renders as a link chip: the kind icon (`link.commit`, `link.pr`, `link.repo`; for `url`, the site icon per SPEC-LFM §3.13, else `link.external`), the label, and the `↗` external marker. Icon and text use the link colour (SPEC-CORES-TIPOS §4 `link.external`: no tone). The accessible name is "<kind name>, <label>". An item that fails the rules renders as **inert text** (never an `href`, never opened), in `ink3`.
- **Never fetch the URL.** No preview, no title lookup, no status badge (open or merged, CI state) and no unfurl. The only network request a link chip may cause is the site icon of a `url` link, through the account's own server (`GET /api/favicons/:host`, SSRF-guarded, the same rule as SPEC-LFM §3.13). Local books, the anonymous public reader and the setting off show `link.external`. Commit, PR and repo chips use lumi's own icons and request nothing.
- Opening a chip (click, `Enter` on the row, hint mode `f`) opens the canonical URL in the system browser with `noopener`/`noreferrer`. It never opens inside the app. On the web: `target="_blank" rel="noopener noreferrer"` and `referrerpolicy="no-referrer"`.
- Where links show: the issue properties rail and panel (a `links` row, SPEC-PROPRIEDADES type `links`), the issue note's properties header, and the Issues table as an optional `links` column (count plus the first chip). Cards and the quiet line (SPEC-QUADRO-VIVO §11.1) show none in v1.
- Keyboard: on the `links` row, `a` opens a paste box (URL, then `Tab` for an optional title; `Enter` runs `issue.link.add`). `j`/`k` walk the chips, `Enter` opens one, `y` copies its URL, `e` edits its title (`issue.link.add` with `title`), and `d d` removes it (`issue.link.remove`, with the "Desfazer" toast). A refusal shows its reason as one line under the box, e.g. *"Só links https"*, *"Links com senha ou token não são salvos"*, *"Link inválido"* (pt-BR, with English copy).

**Outside systems.** A CI job, a forge webhook relay or a script attaches links through the existing executor, with no new route and no new auth:

```
POST /api/vaults/:vault/ops
Authorization: Bearer lpk_…              (an agent token; or a user session)
{"idempotency_key": "<ULID>",
 "ops": [{"op": "issue.link.add", "note": "<issue id or path>",
          "args": {"url": "https://forge.example/acme/app/pull/12"}}]}
```

- The executor's usual gates apply: role ∩ `lpk_` scope ∩ the book's `ai_policy` (SPEC-AI), with the origin `ai:<runtime>` for agent tokens. Both ops are `note.edit` writes. They are not destructive, so no human confirmation, unless the run is tainted (SPEC-AI). Retrying with the same idempotency key or the same URL is safe.
- The CLI is `lumi issue link add <livro>/<issue> <url> [--title T]` and `lumi issue link remove <livro>/<issue> <url>` (`--json` as usual). The MCP tools are `lumi_issue_link_add` and `lumi_issue_link_remove`.
- lumi does not pull from forges and needs no forge credentials. An integration that maps commits to issues (for example by a `LUMI-123` key in a commit message) is the outside system's job; it resolves the issue through `issue.list` or the key index and then calls `issue.link.add`.

## 4. Views

### 4.0 The project note view (projects v2, owner 2026-12-03)

- **A project opens like a normal file.** `project.md` (`lumi: project`) is a registered note view, like Board (kanban) and Canvas: opening it in any pane (explorer Enter, a link, the palette, `:e`, `Ctrl-w v`, a deep link, `lumi open`) shows the **Projeto view** in that pane. The usual mode switch applies: Reading = the project view, Edit/Source = the markdown. There is no modal sheet (web ProjectSheet, Mac overlay: removed).
- **Six tabs** inside the view, as today: **Projeto · Backlog · Sprint · Roadmap · Issues · Relatórios** (§4.2). Keys `1`–`6` pick a tab, `]v` / `[v` the next / previous (`gt` stays the task toggle). The tab is remembered per pane (saved with the split layout) and, on the web, in the hash: `#/b/<vault>/n/<project>?view=home|backlog|sprint|roadmap|issues|reports`.
- **`Space P p/b/s/r/i/g` navigate**: they open the current book's project note (several projects: a quick picker, last used first) at that tab **in the current pane**; `Space P o <letter>` opens it in a vsplit; `Space P l` opens Backlog in plan mode. Splits are just panes: Sprint board on the left, Roadmap on the right.
- **Create dialogs** (Nova issue, Novo sprint, Novo marco, Novo épico, Fechar sprint) stay small keyboard prompts: Enter confirms, Tab moves between fields, Esc cancels.
- **Keyboard-first** (SPEC-KEYMAP §4.3, context `project`): `j`/`k` (counts start with `7`–`9`, E12), `gg`/`G`, `Ctrl-d`/`Ctrl-u`, `h`/`l`, `/` `n` `N`, `Enter` open, `o` open in a split, `x` done, `e` edit, `a` add, `dd` archive/delete with an inline `y`/`n`, `V` visual select, `yy` copy link, `u` undo, `.` repeat, `f` hints, `?` the tab's keys, `:` lumi's command line (`:sprint close`, `:issue new <título>`, `:plan`, `:roadmap months|weeks`; E11). Per tab: Backlog `V` + `p` plans into the active sprint, `P` into the next; Roadmap `h`/`l` shift the selected item by a day (a week in the weeks zoom), `H`/`L` its end, `J`/`K` rows, `+`/`-` zoom, `t` today; Issues a cell cursor (`h j k l`), `e`/`Enter` edit the cell (Enter commits one `issue.set`, Esc cancels), `s`/`S` sort, `g r` group by the column; Relatórios `h`/`l` chart, `t` table. The legend line shows the tab's keys; the mouse still works everywhere.
- **Alive** (DESIGN-LANGUAGE): tab switches slide on the shared axis (named spring, ≤ 220 ms); opening an issue from a card morphs the card into the note header; card moves use the drag/FLIP motion; the burndown sparkline draws in; numbers count up softly; collaborators' changes flash. All off under Reduce Motion; nothing blocks input.

### 4.1 Project boards and issues as notes

- `backlog.md` and `sprints/*.md` still open as **Board** view, with a thin **project header bar**: project name › Sprint 2 · Sync, days left, burndown sparkline, "abrir projeto" (`g p`).
- **Every card is an issue note.** "Adicionar cartão", quick add and `a`/`o`/`O` on a project board run `issue.create {project, title, board, lane, index}`: `<P>/notas/<KEY>-<n> <title>.md` plus its link card exactly where the user typed it, in one changeset.
- **Chips come from the issue note** (status, assignee, est, due, start, priority, labels, epic, milestone); inline tokens of legacy cards still render and win only for a field the note lacks.
- **The card detail panel** of a project card edits the issue note: frontmatter through `issue.set` (one op per field, one undo each) and the note's body inline as markdown through the note's live session.
- **Moving a card between lanes** (drag, `H J K L`, Shift-arrows) runs `issue.move`: card and status in one changeset (one undo). Moving into the Complete lane closes the issue (its status is the lane's title, which `StatusCloses` treats as closed). Moving across boards (backlog ↔ sprint) is the same op with `board`.
- **`Enter` on a card opens the issue note** in the pane (Reading and Edit; `i` still edits the card text), `o` in a split. The note shows the issue fields as an editable **properties header** (keyboard: `j`/`k` between fields, `e`/`Enter` edit, one `issue.set` per commit), then the body.
- **Legacy cards** (no issue): board ⋯ / palette "Converter cartões em issues" (§3.3).
- Non-project boards are unchanged (inline tokens, `Enter` follows the card's link, `o` in a split).

### 4.2 The tabs

1. **Projeto** (project home): header (name, key, status, owner, dates), the active sprint (goal, days left, burndown sparkline from `sprint.status`, progress, health), milestones with progress bars and state, epics, recent issues, quick actions (Nova issue, Novo sprint, Planejar sprint, Fechar sprint, Novo marco).
2. **Backlog**: the backlog board (§4.1) plus a "planejar sprint" mode: multi-select cards (`V`, or `x`/Space in plan mode) → `sprint.plan` into the active (`p`) or next (`P`) sprint, with a capacity meter (Σ est against `capacity`).
3. **Sprint**: the sprint board (§4.1) plus a header with goal, dates, burndown, capacity and "Fechar sprint" (carry to the backlog or the next sprint).
4. **Roadmap**: a timeline (weeks/months) from `roadmap.read`: sprints as bands, milestones as diamonds, epics as bars from start to target, a today line; dragging or `h`/`l`/`H`/`L` change dates through `issue.set` / `note.meta.set` (`due`, `start`, `target`; one write after 600 ms idle).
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
| `lumi issue create <livro>/<projeto> <título> [--est N] [--assignee A] [--due D] [--priority p1] [--label L …] [--epic E] [--milestone M] [--sprint S \| --board B] [--lane L] [--index N] [--status S] [--no-card] [--template T] [--body T]` | `issue.create` |
| `lumi issue set <livro>/<issue> <campo> <valor\|nenhum>` | `issue.set`; fields also in pt-BR (título, responsável, estimativa, prazo, início, alvo, prioridade, rótulos, épico, marco) |
| `lumi issue list <livro>/<projeto> [--open\|--closed] [--sprint S] [--assignee A] [--epic E] [--milestone M] [--label L]` | `issue.list` as a table |
| `lumi issue link add <livro>/<issue> <url> [--title T]` · `lumi issue link remove <livro>/<issue> <url>` | `issue.link.add` / `issue.link.remove` (§3.4, accepted, not yet in the registry (lands with 1.12.0)); a refusal prints its reason and exits 2 |
| `lumi issue move <livro>/<issue> [<coluna>] [--board backlog\|<sprint>] [--index N]` · `lumi issue move <livro>/<quadro> --card ID\|JSON [<coluna>] …` | `issue.move` (1.6.0): the card and the status, one changeset |
| `lumi card promote --all <livro>/<quadro> [--dry-run]` | one `card.promote` per card that links no note, in one request (one changeset); `--dry-run` lists them |
| `lumi roadmap <livro>/<projeto> [--width N]` | `roadmap.read` as a text timeline |
| `lumi task status <livro>/<nota> <status\|próximo> [--match T \| --line N] [--modifier !\|?\|*\|nenhum]` | `task.setStatus` (`card.setStatus` on boards); a status is a symbol, a registry name, a type word (feito, cancelado, andamento) or `próximo` |
| `lumi task statuses [--book B]` | the book's registry and the modifiers |
| `lumi task toggle <livro>/<nota> (--match T \| --line N) [--checked true\|false]` | `task.toggle` (`card.toggle` on boards), the item found like `task status` |

The reader draws statuses with the theme's glyphs (`◐`, `☒`, `☑!` …) and keeps `x` working on them; boards and the explorer preview draw card statuses (non-plain markers show even when `show-checkboxes` hides plain boxes); `lumi agenda` and Início show the marker and "em andamento". Every verb takes `--json` (`lumi-cli/1`).

TUI project boards (projects v2): on a project's backlog or sprint, `a`/`o` (Edit) run `issue.create` at the typed position, `H J K L` run `issue.move` (the status follows), `Enter` (Edit) opens the issue note (`i` edits the card), `o` (Reading) opens the card's link in a vsplit and `g p` opens `project.md`. The TUI has no project note view: `lumi project status` / `roadmap` / `issue list` are its text equivalents.

## 6. Security and LGPD

- No new routes: the ops run through `POST /ops` with the registry caps (role ∩ `lpk_` scope ∩ `ai_policy`); `task_statuses` is part of `PATCH /settings` (`vault.manage`, sessions only) and is audited as a flag, never its content.
- Changesets record op names and addresses (`issue`, `field`), never values (SPEC-OPS §10.6).
- The registry holds labels and tokens only; validation bounds its size and characters.
- **Issue links (§3.4, accepted, not yet in the registry (lands with 1.12.0)).** https only; URLs with userinfo, a credential parameter or a lumi token are refused, so a pasted signed or tokenised URL never lands in a file that syncs, federates and may be published. Clients never fetch a link: the only request a chip may cause is a `url` link's site icon through the account's own server (SPEC-LFM §3.13), so opening an issue tells no third party that someone read it. Opening a link sends no referrer. Changesets and the audit record `issue.link.*` with the issue, never the URL or the title (SPEC-OPS §10.6); the URL is content, covered by the book's LGPD export and erasure like any frontmatter. Readers re-validate every item, so a hand-edited `javascript:` or `http:` item is inert text.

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
| P16 | Frontmatter links follow `ctx.link_style`; readers accept markdown links, wikilinks and bare names. **Superseded 2026-12-08** (owner, "Option A"): frontmatter links are written as quoted book-relative paths, never wikilinks; readers still accept every form (SPEC-PROJECTS-V2 §3.4). |
| P17 | `issue.create` honours the template arg, else the issues folder's rule, rendered with SPEC-TEMPLATES plus `{{key}}`/`{{project}}`. (2026-12-03) `body` with a template: `{{cursor}}`, else the end of the `Descrição` section, else appended (vectors `issue.create/template-body-*`). |
| P20 | (2026-12-03, lead decision) Closing statuses are folded (case and accents) and include `arquivado/a`, `cancelada`, `concluída`, `fechada`, `resolvida`, `feita`; the agenda closes notes with the same `StatusCloses` (SPEC-DATES §3.2; vectors `agenda.read/closing-statuses*`, `project.status/closing-folded`). |
| P18 | Registry 1.5.0 (after `board.settings.set` 1.3.0 and templates 1.4.0); 63 ops. Meta allow-list gains `milestone, epic, sprint, priority, labels, target, color, est, columns`. |
| P21 | (projects v2) A project is a note view of `project.md` with six tabs, not a modal; the tab is per pane and in the web hash (`?view=`). `Space P …` navigate in the pane; `Space P o <x>` in a vsplit. |
| P22 | `issue.move` is one multi op (card step + issue status step), not a client-side pair of ops, so one changeset and one undo cover both; `to_lane` is exact like `card.move`; cross-board moves reuse `sprint.plan`'s insert-before-delete and relinking. Legacy cards move without a status step; an issue without a card gains one. |
| P23 | `issue.create` gains `board` and `index` (not `sprint` + `board` together) so the card lands where the user typed. |
| P24 | "Converter cartões em issues" is N `card.promote` ops in one `/ops` request (one changeset), not a new batch op: the executor already replans op by op, so numbering stays sequential. |
| P25 | On project boards a card's chips come from its issue note; inline tokens win only for a field the note lacks. `Enter` opens the issue note in Reading and Edit (`i` edits the card text; SPEC-KEYMAP `state.project`). |
| P26 | Multi-note concurrency pairs (`note` + `notes`) prove `issue.move`'s board step against a peer's `card.edit`; the edit-vs-move hazard of SPEC-OPS §15 applies to it unchanged. |
| P27 | (LUMI-345, 2026-12-17; accepted, not yet in the registry (lands with 1.12.0)) External links on issues are one frontmatter key `links`, a flat list of strings (a canonical URL, or `[title](url)`), not a list of `{kind, url, title, ref}` maps. The shared frontmatter subset, the server meta path, `validateMetaPatch` and Obsidian all handle flat lists today; kind, repo and ref are derived on read, so nothing computed is stored. |
| P28 | (accepted, not yet in the registry (lands with 1.12.0)) Two single-note ops, `issue.link.add` (idempotent by canonical URL, retitles in place) and `issue.link.remove` (canonical or exact match, missing = no-op), rather than one whole-list `issue.links.set`: no read-modify-write for outside systems, and concurrent adds both survive. Not destructive: the inverse restores the list. |
| P29 | (accepted, not yet in the registry (lands with 1.12.0)) Kinds come from path shapes (`commit/<hex>`, `pull\|pulls\|merge_requests\|pull-requests/<n>`, `*.git`), never from host names, so self-hosted forges work and no vendor is named. A bare `<owner>/<name>` page stays `url`: two-segment paths are too often blog posts or CI runs to call them repositories. |
| P30 | (accepted, not yet in the registry (lands with 1.12.0)) Only https; no userinfo, no credential parameters, no lumi tokens; 1024-byte URLs, 120-unit titles, 32 links, 4 KB key. `note.meta.set` cannot set `links` on an issue. Readers re-validate and never fetch. |
| P19 | The TUI draws statuses with the default registry (a bound book's custom names/icons are not fetched for drawing); planners always use the book's registry. (2026-12-03) `lumi task statuses` / `lumi task status` read the bound book's registry from its settings (`.lumi/book.yaml` locally) for names and symbol words. |

## 8. Status

| Piece | State |
|---|---|
| lumi-spec | `feat/1203-pm`: `go/ops/status.go`, `go/ops/projects.go`, status-aware markdown/kanban/agenda/sprint planners, registry 1.5.0, vectors `status` (28), `status-concurrency` (3), `projects` (35), family `taskstatus`, LFM suite `task-status` (27, lfm 1.3). |
| Server | `feat/1203-pm`: vendored spec, `task_statuses` in book settings (validated, audited), `ctx.task_statuses` in every plan and the agenda index, project ops read the project folder, `issue.create` templates. |
| TUI/CLI | `feat/1203-pm`: the verbs of §5, reader/board/agenda rendering. go.mod pin bump pending the spec push. |
| lumi-spec v2 | `feat/1203-projects-v2`: registry 1.6.0 (`issue.move`, `issue.create` `board`/`index`), `go/ops/issuemove.go`, 22 vectors in `projects`, family `projects-concurrency`, keymap contexts `project` and `calendar` (732 cases). |
| Server v2 | `feat/1203-projects-v2`: vendored 1.6.0, `issue.move` reads the project folder (above the issue or `from`; a root project reads the book). |
| TUI/CLI v2 | `feat/1203-projects-v2`: `lumi issue move`, `lumi issue create --board/--index`, `lumi card promote --all`, issue-aware project boards (§5). |
| Web | `feat/1203-pm`: TS ports (`ops/status.ts`, `status-ops.ts`, `projects.ts`, `issue-templater.ts`; every vector incl. `taskstatus` and LFM `task-status`), statuses in the reader, Live Preview, split preview, hover card, canvas text, boards, Agenda and Início, click-to-cycle and the picker (`gS`, right-click, long-press), Configurações do livro → Tarefas, the project sheet (`Space P …`: Projeto, Backlog with plan mode, Sprint, Roadmap, Issues, Relatórios), the create flows (`Space n p/s/m/e/i`), the `lumi-view: table` note view and project ceremony templates (`Modelos/Projeto/`). No cumulative-flow chart (markdown keeps only ➕/✅ stamps, not lane moves): Relatórios shows the work per lane now. |
| Issue links (§3.4) | **Accepted, not yet in the registry (lands with 1.12.0).** Shipped now: only the icon ids `link.commit`/`link.pr`/`link.repo` (`spec/vectors/icons`). Parked for 1.12.0 in lumi-spec: registry 1.12.0, `go/ops/issuelinks.go` (+ the `note.meta.set` guard), `ops/vectors/issue-links.json` (23), props `links` type and route. Server, web, Apple and TUI: after 1.12.0 lands (re-vendor the planners; the rail row, chips and keys of §3.4; the TUI `lumi issue link` verbs). |
| Mac | Its own batch: Swift ports, LFM 1.3 renderer, the views of §4, the picker (`gS`) and click-to-cycle. |
