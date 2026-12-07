# Brief: issue model (inline issues, nesting, subprojects)

- Epic **[[LUMI-142 Issue sem nota própria issues inline numa nota (zero, uma ou várias), vínculo|LUMI-142]]** in `~/lumi/lumi-projeto`: [[LUMI-171 Issue simples (só título) vive inline na nota do pai ou do backlog raiz;|LUMI-171]] (inline issues), [[LUMI-172 Uma issue ligada a várias notas (notas de apoio), mostradas no card e no|LUMI-172]] (one issue, several supporting notes), [[LUMI-173 Issue com subissues mostra um Quadro das filhas dentro da própria nota (escopo|LUMI-173]] (children board inside an issue note), [[LUMI-174 Subprojetos projeto dentro de projeto, com rollup de progresso|LUMI-174]] (subprojects with rollup). Related: [[LUMI-141 Visões de projeto unificadas Quadro padrão, seletor direto (Quadro, Lista por|LUMI-141]] (unified project views), [[LUMI-167 Granularidade das pastas de issues por livro (issues.shard day, month ou year) e|LUMI-167]] (issue folder granularity / `relocate --from any`), [[LUMI-131 Desempenho com 50 mil issues issue.set status 562 ms (meta 300) e issue.list 366|LUMI-131]] (50k perf), [[LUMI-132 registro 1.8.0 issue.relocate não declara o argumento limit (o executor recusa);|LUMI-132]] (registry 1.8.0 `issue.relocate` arg bug).
- Written 2026-12-07 by the PO. **The data-model part needs an Opus spec review before any client code** (new file-format surface, index rows, agent gates).
- Normative sources: `docs/SPEC-PROJECTS-V2.md` (§3.1 issue, §3.4 refs, §3.5 index, §4.2 levels, §5 rank, §6 screen, §7 ops, §9 migration), `docs/SPEC-OPS.md` (§4.3 meta allow-list, §5.2 task addresses, §5.4 inline tokens, §7.2 `task.promote`, §10 executor, §12 changesets), `docs/CRDT-CLIENT-PROTOCOL.md` (ranged ops, §14.6 frontmatter outside CRDT), `docs/SPEC-LFM.md` (task items, `^id`), `docs/SPEC-PROJECTS.md` (v1 cards, history only), `docs/SPEC-AI.md` (§ agent gates).

## 1. Goal and the owner's words

> "nem toda issue precisa ser uma nota… uma nota pode ser várias issue, ou nem ser, e isso pode ser visualizado com o estilo do card no kanban ou um valor adicional na issue nas outras visualizações, e essa conexão aparece se uma nota pertence a outra nota por uma única issue"
>
> "nos casos onde aquela issue é simples ao ponto de ter apenas um título vale deixar junto tudo na nota da backlog raiz"
>
> "quando uma issue tem subissues ela pode ter um kanban dentro da nota com as subissues dentro para ter uma visão de escopo daquela issue, ou até um projeto dentro do outro"
>
> One issue may link several supporting notes.

Outcome: an issue is a **row with a key**, stored in one of two shapes: a **note issue** (today's `lumi: issue` file) or an **inline issue** (a keyed task line inside any note). Both appear in every view (Lista, Quadro, Árvore, Roadmap, filters, `issue.list`) with the same fields; the UI marks which shape, and shows the note-to-note connection. Simple issues cost one line, not one file; they promote to a note when they grow and demote back when they are still simple.

## 2. Current state (confirmed by grep, 2026-12-07)

| Repo | What exists | Where |
|---|---|---|
| spec | v2.1 planners and vectors, registry 1.8.0; no inline notion. Task tokens (`#p1`, `#tag`, `@user`, `[est:: n]`, `@{date}`, `^id`), `task.promote`, `task.setStatus` already exist | `spec/go/ops/projects2*.go`, `tokens.go`, `meta.go`, `spec/ops/registry.json`, `spec/vectors/projects2/*.json` |
| server | issue index (frontmatter rows only, never bodies), executor wiring for v2 ops, `since` deltas, agenda index parses bodies for tasks | `server/internal/notes/issue_index.go`, `ops_projects2*.go`, `ops_projects_layout.go`; `server/docs/OPS.md` |
| web | index store (IndexedDB `lumi-index`), Lista/Quadro/Árvore, properties header with a computed "Subissues" strip (no board), TS planners | `web-client/src/lib/projects2/{issue-index,index-store,p2book,p2api}.ts`, `lib/ops/projects2*.ts`, `components/projects/{IssuesView,IssueProps,IssueCardDetail,IssuePaneView,ProjectHome}.svelte` |
| tui | `lumi issue ...` verbs, interactive project screen | `tui-client/cmd_projects2*.go`, `ui/project_view.go`, `ui/project_board.go` |
| apple | Lista/Quadro/Árvore, header, Swift planners (cycle/release planners still missing, [[LUMI-125 Portar planejadores Swift cycle. , release. , project.set migrate, issue.relink|LUMI-125]]) | `apple-client/Sources/LumiKit/Projects/*`, `Sources/LumiKit/Ops/{OpsProjects,OpsMeta,OpsTokens}.swift`, `App/` |
| site | docs only | `site/src/docs` |

Facts that shape the design:
- `lumi-projeto` has **189** issue files; **102** have an empty body (only the H1 or nothing). These are the migration candidates (§3 W5).
- Frontmatter is outside the CRDT (per-key LWW, no Yjs undo). Inline lines are **body text**: edits are ordinary ranged ops, live, undoable by the session UndoManager, mergeable. This is the main upside of inline issues and must be preserved (no replace-all, one minimal edit per gesture).
- §3.5 says indexers never read bodies. Inline rows break that rule unless detection is cheap (decision D1).
- `issue.relocate` already exists with another meaning (move a file to its shard); the new cross-note op is named `issue.refile`.
- No `inline`, `issue.promote`, `issue.demote` or subproject concept exists anywhere (`grep -rn "inline" docs/SPEC-PROJECTS-V2.md` finds only the TUI "inline mode" of frontmatter planning).

## 3. Design (recommended; the spec wave turns this into normative text)

### 3.1 Inline issue line

Canonical form, built only from tokens the book already reads (SPEC-OPS §5.4), so Obsidian shows a normal task with tags:

```markdown
- [ ] LUMI-170 Trocar o ícone do card #ui #p2 @ana [est:: 2] @{2026-12-14}
  Descrição em linhas continuadas (parágrafos ou itens não-tarefa, indentados).
  - [ ] LUMI-171 Subissue inline (filha por indentação) #p3
```

- **Recognition.** A task item (any list depth, outside fences and frontmatter) whose first token after the checkbox is a key `^[A-Z][A-Z0-9]{1,9}-\d+$` is an **issue line**. A task without a key stays a plain task (agenda, Tasks plugin unchanged). A line whose first token is a wikilink is a **reference line**, never an issue (promote stubs, §3.4).
- **Fields.** title = rest of the line minus tokens; status = the task marker through the book's task status registry mapped to the first issue status of the category (` ` → registry default, `/` → first `active`, `x` → first `done`, `-` → first `canceled`), plus `[status:: id]` **only** when the real status differs from that default; priority `#p0..#p3`; labels `#tag`; assignee `@user`; `est` `[est:: n]`; due `@{date}`; `[start:: d]`, `[type:: bug]` (default `task` omitted), `[cycle:: [[c]]]`, `[release:: [[r]]]`, `[projects:: [[A]], [[B]]]` (only when it differs from the inherited value), `[notes:: [[a]], [[b]]]` (§3.5), optional `[rank:: Um8]`, optional trailing `^id`. Unknown tokens and text are preserved byte for byte by every write.
- **Parent is positional, never a token.** An issue line nested under another issue line is its child. A top-level issue line in a **note issue** has that note as parent. In a project note or a plain note it has no parent. `issue.set parent` on an inline issue is a **refile** (moves the line, with its subtree).
- **Projects are inherited:** nearest ancestor issue line, else the host note (a note issue: its `projects`; a project note: itself; any other note: its frontmatter `projects`, else none, row flagged `incomplete` and shown under "sem projeto").
- **Body** of an inline issue = its continuation lines (indented non-issue content). Promotion moves them to the note body.
- **Level rule** (§4.2) applies to inline types too; a violating write is `conflict`, readers use `broken_parent`.
- **Identity.** Row `id` = `<host note id>#<KEY>` on bound books, `<book-relative path>#<KEY>` on local books. A refile is `removed` + new row in the same delta page. A key present twice is `duplicate_key` on both rows (as §3.1 v2), repaired by `issue.set {key: null}`.
- **Keys.** The same counter, lock and `issues.seq` as note issues (§3.1): `issue.create` mints, the high-water mark counts every inline key too, so a hand-typed or copied `LUMI-999` can never be re-minted. Inline creation online only (Pendente capture works as today). Federation followers refuse every key-minting op, inline included. Hand-typed keyed lines are legal; lumi never renumbers them.
- **Order.** Exactly §5: rank-less rows sort after ranked ones by key; `issue.move` on an inline issue writes `[rank:: …]` on the line (neighbours without rank are ranked first, same rule). File line order is only the display order of children inside a "Quadro das filhas" column when ranks tie. Readers hide the `[rank::]` token in Live Preview and Reading.

### 3.2 Host detection and index (decision D1)

Recommended: a host note carries `issues: inline` in frontmatter (allow-list key, written by lumi). The executor and the local clients **auto-set** it on the first write that creates, adopts or finds a keyed task line; the index reads only frontmatter, and parses bodies **only for hosts**. Hand-pasted keyed lines in an unflagged note are indexed after the next lumi save of that note (autoflag on save) and a hint is shown in the editor. This keeps §3.5's "index cost independent of body size" for the 99% of notes that are not hosts, and keeps server, TUI and Apple identical (the server must not use the agenda index shortcut).

Index rows gain `inline: true`, `host` (note id), `line` (transient, display only), `notes[]` (resolved supporting notes, §3.5), `origin` (`note` | `inline`) and rollups count both shapes. `issue.list {since}` re-derives all rows of a changed host (`removed` carries the dropped `<host>#<KEY>` ids). Budgets stay §11 at 50 000 rows; hosts are expected to hold 1-300 lines; a host over 2 000 lines is indexed but flagged `oversized_host`.

### 3.3 Ops (registry 1.9.0, additive)

All inline writes are **text planners** `plan(text, args, ctx) → {edits, inverse, result}` on the host note (SPEC-OPS §4), minimal ranged edits, idempotent, one changeset. Address: `{note, key}` (stale_address if the key moved; `ambiguous` on duplicate key).

| Op | Does |
|---|---|
| `issue.create {inline: true, in?, ...}` | Appends one line to host `in` (default: the project rule `rules.inline` = `[[note]]`, else the project note) under the heading `Issues` (created if absent; setting `issues.inline_heading`), or as a child under `parent`. Mints the key. Sets host flag. |
| `issue.set` on an inline issue | Same fields as today, lowered to token edits (`status` = one marker char, plus `[status::]` when needed; `closed_at` is not stored: readers use the `✅ date` stamp that `task.setStatus` already writes, else the note's `updated_at`). `notes`/`labels`/`projects` take `{add, remove}`. |
| `issue.move` on an inline issue | Status and/or `[rank::]` token edit, one hunk. |
| `issue.promote {issue, folder?, template?, keep_stub? = true}` (multi) | Creates `Issues/YYYY/MM/<KEY> <title>.md` (rules of §3.6 apply for folder/template) with the **same key**, all line fields as frontmatter (inherited `projects` and positional `parent` made explicit, `rank` written), body = continuation lines **and the nested inline children** (dedented, so nesting survives). The line becomes a reference line `- [x] [[KEY Title]] <tokens> ^id` (stub; `keep_stub: false` deletes the line). One changeset, revertable. Like `task.promote`. |
| `issue.demote {issue, into?, force?}` (multi, destructive) | Inverse: only for a **simple** note issue (body empty, or only paragraphs/lists up to 20 lines with no headings, embeds or tables; no frontmatter keys outside the inline-representable set; `children` allowed, they come along). Writes the line (and children) into `into` (default: its parent's host, else the project's `rules.inline`), then deletes the note. Refuses with `conflict {backlinks: n}` when other notes link the file (other than issue `parent`/`notes`/projects references, which resolve by key); `force` accepts broken links. Needs human confirmation for agents. |
| `issue.refile {issue, to?, parent?, before?, after?}` (multi) | Moves a line with its subtree between hosts, or under another issue (inline target) or into a note issue's body (note-issue target). The key stays. Two-note plan, one changeset, one "Desfazer". This is what `issue.set parent` lowers to for inline issues. |
| `issue.adopt` on a task line `{note, line\|h}` | "Transformar em issue": mints a key into an existing plain task line in place (token edits, host flag). Counterpart `issue.release` for inline issues is refused in 1.9.0 (cancel instead, D7). |
| `issue.set {field: notes}` / `notes` key | Supporting-note links (§3.5). |
| `project.set {field: parent}` | Subprojects (§3.6). |
| `project.status {rollup: true}` | Adds `rollup {issues, percent, children[]}`. |

Registry 1.9.0 also adds `issue.list` row fields (`inline`, `host`, `notes`, `origin`), `project.status` rollup, the allow-list keys `issues`, `notes` (issue notes) and `parent` on project notes. Old clients on a 1.9.0 book: inline rows they do not understand are simply task lines (no corruption); the executor answers `unsupported_inline` to inline args from a client that does not declare `registry >= 1.9.0`.

### 3.4 Promote, demote, stubs and links

Promotion keeps the key, so references by key keep resolving: step 2 of §3.4's resolver (leading key token of the last path segment) is extended to resolve a `[[KEY ...]]` or bare key to an inline row (host + line). Obsidian cannot follow a key-only link to an inline line (it shows an unresolved link); the stub reference line and the host heading keep the human path readable. Documented limitation, not a bug.

### 3.5 Supporting notes and the connection ([[LUMI-172 Uma issue ligada a várias notas (notas de apoio), mostradas no card e no|LUMI-172]])

- `notes`: set-valued list of wikilinks (frontmatter on note issues, `[notes:: [[a]], [[b]]]` on inline). Resolves to any plain note.
- **Card style (Quadro):** note issue = solid card with the note icon; inline issue = flat card with a dashed left edge and a host chip ("em Backlog Web"); a `notes` count chip (`+2`) when `notes` is non-empty. **Other views:** a quiet `origem` column/value: `nota`, `inline · <host>`, `+N notas`. Tokens, not colours: icon token + tone token, themes untouched.
- **"Pertence a" (derived, never written):** for a note S, the issues whose `notes` resolve to S give S's header a line "Pertence a <host note> via <KEY>" **only when exactly one issue links S** (the owner's "por uma única issue"); with several it shows "N issues" with a picker. In the host's view the same edge appears as the chip on the card.

### 3.6 Children board and subprojects ([[LUMI-173 Issue com subissues mostra um Quadro das filhas dentro da própria nota (escopo|LUMI-173]], [[LUMI-174 Subprojetos projeto dentro de projeto, com rollup de progresso|LUMI-174]])

- **Quadro das filhas.** An issue note with at least one child (inline or note) shows a **computed** board of its direct children in Reading and Live, above the body's continuation, using the existing Quadro component with the filter `parent:<KEY>` (descendants toggle `d`). Nothing is written to the file (Obsidian sees only the inline lines). Header progress = §6.1 leaf rollup. `A` creates a child **inline** by default (`Shift+A`: as a note); the board's gestures call the same ops. Visibility: per-device preference `projects.children_board: auto|off` (default auto); one extra frame budget: render ≤ 50 ms for 100 children.
- **Subprojects.** `lumi: project` notes gain `parent: "[[Projeto]]"` (kind-scoped resolver, same wikilink form). Depth ≤ 3, no cycle, never the overview. `project.status {rollup}` aggregates the project's own issues plus every descendant project's, counting an issue once (dedupe by key); the Visão geral and the project picker show the tree; the filter `project:X` includes descendants by default (`project:=X` exact). A broken or cyclic parent reads as a root with a warning chip, like `broken_parent`.

### 3.7 Agents (SPEC-AI)

`issue.create/set/move/adopt/refile/promote` are agent-reachable (role ∩ scope ∩ `ai_policy`); each distinct host note counts toward the 20-note cumulative limit; inline text is untrusted note content and taints the run as today. `issue.demote` (deletes a note) and `issue.release` need human confirmation. Refuse from agent origin: writing `issues`, `notes` on a project note, `project.set parent` (changes rollups; `vault.manage`-level). `note.meta.set` of `issues` from an agent origin is `403 agent_forbidden` (autoflag is executor-owned), like `key`.

## 4. Waves

| Wave | Deliverable | Size |
|---|---|---|
| **W0 spec** | Amend specs, registry 1.9.0, Go planners, vectors | L |
| **W1 server** | Host-aware index, executor, `since`, autoflag, agent gates | L |
| **W2 inline in clients** (web, TUI, Apple in parallel) | Parse, row display, card styles, create/set/move/promote/demote/refile, planners port | L web, M TUI, L Apple |
| **W3 children board and notes** ([[LUMI-173 Issue com subissues mostra um Quadro das filhas dentro da própria nota (escopo|LUMI-173]], [[LUMI-172 Uma issue ligada a várias notas (notas de apoio), mostradas no card e no|LUMI-172]] UI) | Quadro das filhas, `notes` chips, "Pertence a" | M per client |
| **W4 subprojects** ([[LUMI-174 Subprojetos projeto dentro de projeto, com rollup de progresso|LUMI-174]]) | `parent` on projects, rollup, tree in pickers and overview | M |
| **W5 compaction migration** | Opt-in demote of title-only issues | S |

Dependencies: W0 -> everything. W1 -> W2 (clients can start parsing against W0 vectors while W1 lands; no write path until W1). W2 -> W3 -> W5. W4 needs W0 and W1 only; it can run in parallel with W2/W3. Cross-brief: [[LUMI-141 Visões de projeto unificadas Quadro padrão, seletor direto (Quadro, Lista por|LUMI-141]] (unified views) owns the Quadro-as-default and filter bar, W2/W3 add styles and the `parent:`/`origem` terms on top (coordinate: merge [[LUMI-141 Visões de projeto unificadas Quadro padrão, seletor direto (Quadro, Lista por|LUMI-141]]'s filter grammar first, or add the terms to the same `filter.ts` vectors in W0); [[LUMI-167 Granularidade das pastas de issues por livro (issues.shard day, month ou year) e|LUMI-167]] (shard granularity) changes only where `promote` creates the file, via `issue.create`'s existing folder logic, no conflict; the explorer-previews brief consumes `project.status rollup` (W4).

### W0 spec (Opus review: YES, data model, file format, index, agents)
- **Specs to amend first**, in this order: `SPEC-PROJECTS-V2.md` (new §14 "Inline issues"; touch §3.1 note vs inline shapes, §3.2 "body holds no issue lists" becomes "MAY hold inline issues", §3.4 resolver step for keys, §3.5 rows + host detection + budgets, §5 rank token, §6.1 card styles/children board/`origem`/filter terms `shape:` `parent:` `project:=`, §7 table + bounds + agents, §9 compaction, §12 decisions), `SPEC-OPS.md` (§4.3 allow-list `issues`, `notes`, project `parent`; §5.2 address `{note, key}`; §7 new ops; §10 executor note-limit rule for host reads; §14 gates), `SPEC-LFM.md` (a short note: keyed task items and reference lines are task items, the render tree does not change; LFM version unchanged unless the spec agent finds a render change), `CRDT-CLIENT-PROTOCOL.md` (§14.6: `issues` flag outside the CRDT; inline ops are ordinary ranged ops, plus a conformance vector row), `SPEC-AI.md` (gates of §3.7), `SPEC-KEYMAP.md` + `spec/vectors/keymap` (new rows in `projects2`; suggested `Space P u` promote, `Space P U` demote, `Space P f` refile, `a` capture inline by default, `A` child inline, `gn` supporting notes picker; verify against existing collisions), `PERF-BUDGETS.md` §3.6 (host parse, children board render).
- **Code/data:** `spec/ops/registry.json` 1.9.0; Go planners `projects2_inline.go` (parse, print, create/set/move/promote/demote/refile/adopt), `projects2_subproject.go`; vectors `spec/vectors/projects2/{inline,promote,demote,refile,subproject,index-inline}.json` + schemas.
- **Vector must cover:** round trip of every token form; unknown tokens preserved; nested children (3 levels) and continuation lines; CRLF; tab indentation; line inside fenced code is not an issue; `[[KEY Title]]` reference line is not an issue; duplicate key; hand-typed key ahead of `issues.seq` bumps the counter; status mapping both ways incl. `[status::]` only when needed; `closed` stamp; move writes one hunk; promote of a node with children (dedent), demote simple vs not simple, backlinks refusal; refile between hosts and under a note issue; level violation; index delta for a refile (remove + add same page); subproject cycle/depth/dedupe rollup; agent-origin refusals.
- **Acceptance:** `go test ./...` in `spec/` green; every ranged edit proven minimal (diff size asserted); TS and Swift runners get the new vectors skipped-with-reason until W2; Opus review report attached to the spec PR commit message or `docs/briefs` follow-up; unresolved items become the decisions below.

### W1 server
- Host-aware indexing in `server/internal/notes/issue_index.go` (frontmatter flag, body parse for hosts only, memory bound), `issue.list` rows and `since`, executor planning of inline ops under the room op lock (reads host note text, not index rows), autoflag, key lock/`issues.seq` including inline keys, follower refusal, agent gates and `note.meta.set` refusals, `unsupported_inline`, `project.status rollup`, subproject validation, backlink counts for demote. `server/docs/OPS.md` updated.
- **Tests:** unit + vectors via `go test ./...` (`GOTOOLCHAIN=go1.26.11`); a 50 000-issue bench with 1 000 hosts (index update <= 5 ms, memory <= 60 MB); concurrency vectors (two peers appending lines in one host, a refile racing a toggle); agent-run tests (20-note cap counts hosts).
- **Acceptance:** index never reads body of non-host notes (test asserts byte reads); toggling the marker of an inline issue is a single-char Yjs update (WS test); deleting the newest inline issue never recycles the key.

### W2 clients (web, TUI, Apple)
- Common: port the planners and parser (vectors), render inline rows in Lista, Quadro, Árvore and Roadmap with the card styles of §3.5, create (`a` default inline), edit/move/status, promote (`Space P u`), demote (`U`), refile (`f` picker), "Transformar em issue" on a task line (palette, editor gesture), keyboard-first everywhere, hints (`f`) on the new controls, pt-BR and en strings, Reduce Motion respected (card flip between shapes uses the shared-axis spring <= 220 ms, off under Reduce Motion), no new modal.
- **Web:** `lib/projects2/` (row type, `origem`), `lib/ops/projects2-inline.ts`, live editing uses `LiveText.applySeq` with origin `lumi:op` for inline edits when the host is open (one undo unit), executor otherwise (`ops-wire.ts` keys). **Bundle:** shell.js budget <= 180.4 KB, so the planner and styles go in the lazy `projects` chunk.
- **TUI:** `lumi issue create --inline [--in NOTE]`, `lumi issue promote|demote|refile`, `lumi issue list` shows `origem`; interactive screen keys per SPEC-KEYMAP; local-book path: planner under flock, host flag autoset, index reads hosts only; goldens updated (`go test ./ui -update`, review diffs).
- **Apple:** Swift planners (`OpsProjectsInline.swift`) held to the vectors, rows in `Projects/`, Kanban cards, header chips; key handling only through `KeyRouter` (not `.onKeyPress`, see risks); offscreen renders only.
- **Acceptance:** the same vector pass count on all three; a flow test: capture inline -> edit -> toggle -> promote -> demote returns the original line (round trip); inline rows appear in the Roadmap when dated; no frame over budget in `PERF-BUDGETS.md` with 5 000 rows of which 1 000 inline.

### W3 children board and supporting notes
- Web and Mac: computed "Quadro das filhas" in the issue note view (Reading and Live; Source never shows it), `d` descendants, `A`/`Shift+A`, progress header; TUI: a "Filhas" section with the status columns as a compact board in the issue pane (`lumi issue show` prints it).
- `notes` picker (`gn`) and chips on cards, header line "Pertence a ... via KEY", `+N notas` value in Lista/Árvore.
- **Acceptance:** with 0 children nothing renders; board edits are one changeset each; the connection line shows only for a single linking issue; screenshots (offscreen/headless Playwright) of both card shapes in two themes; keyboard-only run through board, picker and promote.

### W4 subprojects
- Server validation and rollup (W1 contract), `lumi project set <p> parent <q>`, project header field and picker, tree in the project picker and the Visão geral, `project:X` includes descendants, Relatórios per-subproject strip.
- **Acceptance:** cycle and depth refusals; an issue in parent and child counts once; archived children stay in the rollup only when `status:all`.

### W5 compaction migration (lumi-projeto)
- Op `issue.demote` driven by a reviewed plan: Configurações do livro -> Projetos -> "Compactar issues simples" (dry-run first, `lumi issue compact <book> [--project P] [--dry-run] [--apply]`): lists issues with an empty body (or only the H1), no frontmatter outside the inline set, no backlinks except references by key, moving them into the project's `rules.inline` note (or the project note), in batches <= 100 with `next`, one changeset per batch, revertable for 30 days. **Opt-in, never automatic, never part of `project.migrate`.** For `lumi-projeto` expect about 100 of 189 files; `Roadmap.md`-style hand tables and `parent:` links keep resolving by key (verify with `issue.list` before and after: same keys, same fields, same order).
- **Acceptance:** dry-run on a copy of `~/lumi/lumi-projeto` reports the candidate count; apply + revert on the copy restores byte-identical files (the real book is never modified by agents).

## 5. Decisions

| # | Decision | Recommended default |
|---|---|---|
| **D1 (owner)** | On-disk inline grammar and discovery: keyed task line (key first, canonical SPEC-OPS tokens, positional parent) found through a host flag `issues: inline` set by lumi, versus scanning every body | Adopt the grammar of §3.1 and the host flag of §3.2 (the cheap index rule is the price of 50k scale; hard to change once users have written lines) |
| **D2 (owner)** | `issue.demote` deletes the note (recoverable by changeset revert for 30 days) vs moving it to an archive folder | Delete after the backlink guard; the key and fields live on in the line |
| **D3 (owner)** | Subproject filter semantics: `project:X` includes descendants, rollup counts once | Include descendants by default, `project:=X` exact |
| D4 | Promote leaves a stub reference line | Yes (`keep_stub: true`) |
| D5 | Inline create is the default of `a`/capture; `Shift+A`/`--note` creates a note | Yes (owner: "vale deixar junto tudo na nota da backlog raiz") |
| D6 | Priority `#p2` token vs `[priority::]` | `#p2` (SPEC-OPS §5.4 canonical) |
| D7 | `issue.release` for inline issues | Refuse (use cancel); revisit if asked |
| D8 | Inline `closed_at` | Not stored; derive from the `✅` stamp |
| D9 | Default inline host per project | `rules.inline`, else the project note (Issues heading) |

## 6. Risks and gotchas

- **Format lock-in:** D1 is the only irreversible one; the Opus review must attack it first (Obsidian round trip, Tasks plugin interplay: `#p2` and `@ana` are read as tags by Obsidian, `[status::]` as a Dataview field).
- **Double handling of keys on Mac (apple 7eb6b4a):** new keys go through `KeyRouter` only; do not add `.onKeyPress` on views already routed.
- **Frontmatter vs body undo:** inline edits are undoable in the Yjs session; note-issue edits are not. The UI must make "Desfazer" behave the same to the user.
- **Hot paths:** shell.js budget <= 180.4 KB (currently over by design, [[LUMI-104 shell.js 180,4 KB acima da linha de 180 KB; size-gate pede aprovação (run, api)|LUMI-104]]/135: do not add to it), index at 50 000 rows, no body parse of non-hosts, typing path <= 220 ms motion.
- **Key hygiene:** copy/paste of lines duplicates keys (`duplicate_key`), Obsidian does not follow key-only links, `[[KEY]]` resolution is a lumi feature; document both limits in `docs/` (site docs follow-up).
- **Concurrency:** two peers editing one host append lines concurrently (fine, CRDT); a refile racing an edit follows SPEC-OPS §15 (edit-vs-move hazard); the server plans against current text under the room lock.
- **Local tooling (CLAUDE.md):** server tests with `GOTOOLCHAIN=go1.26.11`, libyrs stripped; disk is low (clean DerivedData, `.build`, temp worktrees after use); Docker through colima with a temp `DOCKER_CONFIG`.
- **Process:** never launch GUI apps (no `open`/osascript; offscreen renders, headless Playwright with a mock API); commits through `/private/tmp/claude-501/s/054369440633/scratchpad/safe-commit.sh` (no git time Mon-Fri 08-19 or 01-07); **never** Co-Authored-By or any Claude attribution; submodules push to **both** remotes (`origin` with `git -c credential.helper= -c credential.helper='!gh auth git-credential' push origin main`, then `gitea`), the umbrella pushes to `origin` only; do not modify `~/lumi/lumi-projeto`.

## 7. Ready-to-paste agent prompts

Common footer for all prompts: "Commit through `/private/tmp/claude-501/s/054369440633/scratchpad/safe-commit.sh -m '<conventional message>'` (`git pull --rebase` first, add only your files). Never add Co-Authored-By or any Claude attribution. Submodule repos: push `origin` then `gitea`; the umbrella: origin only. Never launch GUI apps. Disk is low: clean build output. Final report under 150 words: commits (hash + repo), tests run and results, anything blocked, decisions you took."

**P1: spec agent (W0).**
> You are the spec agent for lumi epic [[LUMI-142 Issue sem nota própria issues inline numa nota (zero, uma ou várias), vínculo|LUMI-142]] (issue model: inline issues, promote/demote/refile, supporting notes, children board, subprojects). Read `/Users/vinizap/Projects/personal/lumi/CLAUDE.md`, `docs/briefs/issue-model.md` (sections 1-5 are your contract, the owner's words included), `docs/SPEC-PROJECTS-V2.md`, `docs/SPEC-OPS.md` (§4, §5, §7.2, §10, §12), `docs/CRDT-CLIENT-PROTOCOL.md` §14.6, `docs/SPEC-LFM.md` task items, `docs/SPEC-AI.md`, `docs/SPEC-KEYMAP.md`. Amend, in this order, SPEC-PROJECTS-V2 (new §14 plus the touched sections listed in the brief W0), SPEC-OPS, SPEC-LFM note, CRDT protocol §14.6, SPEC-AI, SPEC-KEYMAP and `spec/vectors/keymap`, PERF-BUDGETS §3.6. In the `spec/` submodule add registry 1.9.0, Go planners `projects2_inline.go` and `projects2_subproject.go`, vectors under `spec/vectors/projects2/` with schemas (list in the brief), and keep `go test ./...` green. Use the recommended defaults D1-D9; where you find a hole, choose the simplest rule, record it in §13-style "choices fixed by the reference planners", and list it in your report. Do not touch client or server code. Edits to inline lines must be minimal ranged edits, idempotent, with inverse. Commit spec repo changes (`feat(spec, projects): ...`), push `origin` and `gitea`, then bump the submodule pointer and commit docs in the umbrella (`docs(monorepo): ...`, origin only). End by requesting the Opus review (do not start W1).

**P2: Opus spec reviewer.**
> Review, adversarially and read-only, the diff of the W0 spec commits for [[LUMI-142 Issue sem nota própria issues inline numa nota (zero, uma ou várias), vínculo|LUMI-142]] against `docs/briefs/issue-model.md`. Try to break: the inline grammar (Obsidian/Tasks plugin round trip, fences, CRLF, tabs, duplicate keys, hand-typed keys), host flag and index cost at 50 000 issues, CRDT behaviour of each op (is every edit minimal, ranged, undoable, convergent under two peers; refile and promote atomicity across two notes), key minting and recycling, level rules with positional parents, promote/demote round trip and backlink guard, agent gates (20-note cap, taint, confirmations, forbidden meta keys), subproject cycle/rollup double counting, vector coverage gaps. Report severity-ranked findings with the exact doc section or vector, and a verdict (ship / fix then ship). Do not edit files.

**P3: server agent (W1).** (after review passes)
> Implement W1 of `docs/briefs/issue-model.md` in `server/` (read CLAUDE.md "Server layout", `server/docs/OPS.md`, the amended `SPEC-PROJECTS-V2.md` §14 and the vendored planners from `spec/` via `scripts/sync-spec.sh`). Deliver: host-aware index (frontmatter-only for non-hosts), `issue.list` rows and `since` for inline rows, executor wiring and room-lock planning of the inline ops, autoflag of `issues: inline`, key lock including inline keys, follower refusal, `unsupported_inline`, `project.status rollup` and subproject validation, backlink counts for demote, agent gates and `note.meta.set` refusals, docs. Tests: `GOTOOLCHAIN=go1.26.11 go test ./...`, a 50 000-issue bench with 1 000 hosts meeting the budgets in the brief, concurrency and agent tests. Commit `feat(server, projects): ...`, push both remotes, bump the umbrella pointer.

**P4: web agent (W2/W3/W4 web).**
> Implement the web parts of `docs/briefs/issue-model.md` (W2, then W3, then W4) in `web-client/`. Read CLAUDE.md "Web client", `PERF-BUDGETS.md`, the amended specs and `src/lib/projects2/*`, `src/lib/ops/projects2*.ts`, `src/components/projects/*`. Port the TS planners/parser held to `spec/vectors/projects2` (un-skip the inline vectors), render inline rows and card styles, create/edit/move/promote/demote/refile, supporting-notes chips and "Pertence a", computed Quadro das filhas, subproject tree and `project:X` descendants. Live edits go through `LiveText.applySeq` with origin `lumi:op`. Keyboard-first (keys from SPEC-KEYMAP), pt-BR and en catalogs with parity tests, Reduce Motion, lazy chunk only (shell.js <= 180.4 KB). Tests: `npm test`, `npx svelte-check`, `npm run build`, headless Playwright with a mock API for screenshots (no GUI). Commit `feat(web, projects): ...`, push both remotes, bump the umbrella.

**P5: TUI agent.**
> Implement the TUI parts of `docs/briefs/issue-model.md` in `tui-client/` (W2, W3, W4): local-book planners under flock with the host flag, `lumi issue create --inline/--in`, `issue promote|demote|refile`, `origem` in lists and JSON, "Filhas" board section in the issue pane, `lumi project set <p> parent`, rollups, keys per SPEC-KEYMAP, i18n pt-BR/en (typed keys, lint allowlist), goldens (`go test ./ui -update`, review the diffs). Tests never touch the real `~/.config/lumi`. `go test ./... && go vet ./...`. Commit `feat(tui, projects): ...`, push both remotes, bump the umbrella.

**P6: Apple agent.**
> Implement the Apple parts of `docs/briefs/issue-model.md` in `apple-client/` (W2, W3, W4): Swift planners (`Sources/LumiKit/Ops/OpsProjectsInline.swift` etc.) held to the vectors, index rows with the cache-dir index, Lista/Quadro/Árvore rendering, card styles, promote/demote/refile, supporting-notes chips, Quadro das filhas, subprojects. Keys only through `KeyRouter` (never add `.onKeyPress` where it is routed, see apple 7eb6b4a). L10n catalogs pt-BR/en with parity. No GUI launch: `swift test`, offscreen renders; delete `.build`, DerivedData and the generated xcodeproj after. Commit `feat(apple, projects): ...`, push both remotes, bump the umbrella.

**P7: compaction agent (W5).**
> Implement W5 of `docs/briefs/issue-model.md`: `issue.demote` batch driver with dry-run (`lumi issue compact`, the settings screen entry in web and Mac, `--apply`), on top of W1/W2. Verify only on a **copy** of `~/lumi/lumi-projeto` (never the real book): dry-run count (expected about 100 of 189), apply, check `issue.list` equality of keys/fields/order, revert and compare bytes. Add a regression test and a short pt-BR note in `server/docs/OPS.md`. Commit per repo, push both remotes, bump the umbrella.

## 8. Size summary

W0 L (spec + vectors + Opus review), W1 L, W2 L/M/L (web, TUI, Apple, parallel), W3 M, W4 M, W5 S. Critical path: W0 -> review -> W1 -> W2 -> W3 -> W5. W4 parallel after W1.

> **Owner decisions (2026-12-07):** every recommended default in this brief is adopted.
