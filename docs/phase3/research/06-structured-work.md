# Phase 3 research 06: structured work (Kanban, projects/sprints, canvas, drawing, brainstorm)

- Team: product (PM + design) for structured work tools.
- Status: discovery. No code changed. Date: 2026-11-26.
- Inputs: `docs/SPEC-PARTE2.md` §5, §5a, §6; `docs/CRDT-CLIENT-PROTOCOL.md` §3, §13; `SPEC.md` (roles, API); `docs/DESIGN-LANGUAGE.md` §6; the code cited below.

**Thesis.** lumi already has the hard part: lossless, offset-preserving parsers that turn every board or canvas action into minimal ranged edits, implemented three times (TS, Swift, Go). The current product, though, is a nice Obsidian-compatible board and a canvas. It is not yet a work tool, for four reasons:
1. Cards carry no metadata.
2. Addresses are positional (lane index + card index), so neither an AI nor a CLI can safely name a card.
3. The operations exist only as client-internal planners, not as one typed, shared, server-reachable vocabulary.
4. Nothing spans files: no sprint, no backlog, no project.

Phase 3 should first turn the planners into **one typed op layer** that the UI, keys, palette, CLI, AI harness and Siri all call. Every feature in this report is then a small, testable set of new ops on top of it.

---

## (a) Current state, with evidence

### A1. Kanban

| Aspect | Evidence | Assessment |
|---|---|---|
| Format | Obsidian Kanban: `kanban-plugin: board` frontmatter, `##` lanes, `- [ ]` cards, settings footer kept untouched (`web-client/src/lib/kanban/kanban.ts:1-35`, `SPEC-PARTE2.md` §5) | Correct and lossless. Keep it. |
| Parse model | Segments cover every byte. Cards record `start/end/textStart/checkOffset` in UTF-16 (`kanban.ts:39-60`, `:84-102`) | Excellent base for ranged ops. |
| Ops (web) | `KanbanOp` = add/edit/toggle/delete/move card; add/rename/delete/move lane (`kanban-edits.ts:13-24`). Pure planner `planKanban` → `TextEdit[]` (`:113`) | 9 ops. A move is one transaction. No metadata ops. |
| Addressing | `{lane: number, card: number}` indices (`kanban-edits.ts:14-23`) | **Unsafe for async callers** (AI, CLI, Siri). Indices shift under concurrent edits. |
| Keys | `h/l j/k gg G H/L J/K a o O A Enter/i x dd / r < > u C-r Esc` (`kanban-keys.ts:1-14`) | Good vim grammar. No counts, no visual/multi-select, no `.` repeat, no metadata keys. |
| Undo | `yLiveText` origin `lumi:structured` tracked by the shared `Y.UndoManager`, one action = one step (`web-client/src/lib/live-text-y.ts:13-38`) | Correct, and user-scoped per the protocol. |
| Render | Each card is rendered with `renderMarkdown(card.text)` inside the `lanesVM` `$derived`. The filter `needle` lives in the same derived (`components/kanban/KanbanBoard.svelte:80-90`) | **Perf bug**: every remote op and every filter keystroke re-renders every card's markdown. O(cards) DOMPurify passes per keystroke. |
| Size | `KanbanBoard.svelte` 1,034 lines. Chunk `KanbanBoard-*.js` 25.0 KB raw / 8.8 KB gz, CSS 7.9 / 2.1 KB (dist of 2026-11-24) | Lazy chunk. Fine. |
| Mac | `LumiKit/Structured/Kanban/{Kanban,KanbanEdits,KanbanKeys,KanbanBoardModel}.swift` = 1,328 lines; `LumiUI/Structured/KanbanBoardView.swift` 493 | Full port. |
| TUI | `tui-client/kanban/kanban.go` 310 lines (`Toggle/SetText/Delete/Insert/Move/AddColumn`, `:195-298`); keys in `ui/keys_board.go` 467 lines with Reading/Edit modes | Full port. Pushes through the REST 3-way `/diff`. |
| Tests | web 23 (`kanban.test.ts`) + 13 keyboard (`structured.keyboard.svelte.test.ts`); Mac 21 (`KanbanTests.swift`); TUI `kanban_test.go` 153 lines | The fixtures (`src/test/fixtures/kanban/*.md`, 4 files) are copied to Apple (`Tests/Fixtures/kanban`) but **not to the TUI**. They are round-trip inputs only. **There are no shared op→edits vectors**, so the three planners can drift silently. |
| Card features | No due date, assignee, tag chip, estimate, WIP, swimlane or card-as-note. Card text is just markdown | This is the product gap. |

### A2. Canvas

| Aspect | Evidence | Assessment |
|---|---|---|
| Format | JSON Canvas 1.0, text/file/link/group nodes, edges (`web-client/src/lib/canvas/canvas.ts:14-78`) | Portable (Obsidian-compatible). Keep it. |
| Sync rule | JSON in `Y.Text`, multi-hunk Myers line diff per commit, multi-line empty canvas, tolerant read of exactly one missing comma, never auto-heal (`CRDT-CLIENT-PROTOCOL.md` §13.1; `text-diff.ts:145 diffEdits`; `canvas-recover.ts:198`) | Mature, but **JSON is a hostile CRDT carrier**: separators (`,`) are the merge hazard. That shapes the drawing decision (B5). |
| Ops | `CanvasOp = (d) => d` model transforms: `patchNodes/patchEdge/addNode/addEdge/removeItems`, then `commitCanvas(current, op)` → `TextEdit[]` (`canvas.ts:275-360`) | Model-level ops, not typed or addressable records. Easy to wrap. |
| Keys | `Tab/S-Tab` cycle, `hjkl` pan, `HJKL` nudge, `+ = zi`, `_ zo`, `0 zf`, `a` text, `f` file, `d`, `c 1..6`, `u/C-r` (`canvas-keys.ts:1-13`) | No spatial focus (`hjkl` always pans), no connect-by-keyboard, no multi-select by keyboard, no group/align/layout. |
| Render | `CanvasView.svelte` 1,317 lines: every node is a DOM element via `{#each cards}` with `{@html renderMarkdown(text)}` inline in the template (`:890`, `:905`). No viewport culling | Fine to about 150 nodes. A 1k-node brainstorm will drop frames. |
| Size | `CanvasView-*.js` 28.0 KB / 10.1 KB gz, CSS 10.4 / 2.5 KB | OK. |
| Mac | `LumiKit/Structured/Canvas/*` 1,690 lines + `CanvasBoardView.swift` 812 | Full port. |
| TUI | Read-only outline (`tui-client/canvas/canvas.go` 298 lines; `SPEC-PARTE2.md` §6) | Correct scope. |
| Tests | web 31 + 17 merge + 9 recover; Mac 28 + 17 model + 14 modes | Strong. |

### A3. Everything else

- **Drawing / ink:** nothing exists (no matches for ink/freehand/drawing in `web-client/src/lib` or `docs`).
- **Brainstorm / mind map:** nothing exists. Mermaid renders mindmaps read-only (it is in the dist chunks), but it is not editable.
- **Projects / sprints:** nothing exists. The server knows only `kind: markdown|canvas` by path (`CRDT-CLIENT-PROTOCOL.md` §13).
- **Frontmatter is not in the CRDT.** The server's `Y.Text` holds the body only. Frontmatter changes go through PATCH, which accepts only `title`, `tags` and the publish flag (`server/internal/notes/notes.go:553-700`). Any metadata-driven model therefore needs a contract change (C3).
- **Members** are readable by any member (`GET /api/vaults/:vault/members`, `SPEC.md:438`), so they can supply assignees.
- **The palette** is untyped closures (`web-client/src/lib/palette.ts:2-10`: `run: () => void`). There is no command or op registry an external caller could enumerate.
- **Apple:** no App Intents yet (no `AppIntent` in `apple-client`).

---

## (b) Proposals, ranked by impact / effort

### Ranking

| # | Proposal | Impact | Effort | Tier |
|---|---|---|---|---|
| P1 | **Typed op layer** (`lumi-ops`): one schema, three planners, shared vectors, stable addressing | high | L | MVP (foundation) |
| P2 | Kanban card metadata (due, assignee, tags, estimate, done date) as inline tokens + chips + keys | high | M | MVP |
| P3 | Render memoization + canvas culling (perf budgets) | high | S | MVP |
| P4 | Server op endpoint `POST …/ops` (headless execution for CLI/AI, non-sealed books) | high | M | MVP |
| P5 | Projects + sprints + backlog as plain files (hybrid model), burndown derived from the file | high | L | MVP-lite (create/plan/close + burndown), the rest later |
| P6 | Kanban: WIP limits, card-as-note (promote), multi-select, counts, `.` repeat | medium | M | MVP: WIP + promote; later: multi-select |
| P7 | Canvas: spatial focus, keyboard connect, marquee, align/snap guides, auto-layout | medium | M | MVP: spatial focus + connect; later: the rest |
| P8 | Brainstorm: capture mode on canvas + mind map as a view over a markdown outline | medium | M | MVP: outline mind map; later: capture wall |
| P9 | Freehand ink: `.svg` ink notes, one stroke per line, embedded in canvas/markdown | medium | L | Later (v3.1). Format decided now |
| P10 | Swimlanes (assignee / tag / priority grouping) | low-med | M | Later. View-only grouping, no file change |

### P1. Typed op layer: the single most important decision

**Recommendation.** Define every structured mutation as a named, versioned, JSON-schema'd op with a pure planner `(text, args) → {edits: TextEdit[], result}`. All callers use it:
- the UI (mouse and keys), the palette and vim ex (`:card move Doing`);
- the CLI (`lumi op …`), the AI harness tools and Siri App Intents;
- the server endpoint (P4).

Nothing else may write structured notes.

- **Namespaces (MVP set, 34 ops):**
  - `task.{toggle,add,edit,delete}` works on any markdown task, including reader toggles, which today live in `editor-boot.ts:186 toggleTaskHeadless`.
  - `card.{add,edit,move,delete,archive,setMeta,promote}`
  - `lane.{add,rename,move,delete,setWip}`
  - `board.{create,read}`
  - `sprint.{create,plan,close,status}`, `project.{create,list,status}`
  - `canvas.{create,read}`, `canvas.node.{add,update,remove}`, `canvas.edge.{add,remove}`, `canvas.group`, `canvas.layout`
  - `outline.{add,indent,outdent,move}` (mind map)
- **Addressing (stable, concurrency-safe).** Cards are addressed by content, not by position:
  ```json
  {"note":"sprint-2026-w49","lane":"Doing","card":{"h":"3f9a12c0","i":2}}
  ```
  - `h` is an 8-hex FNV-1a hash of the card's raw lines without the EOL. `i` is a hint index.
  - The resolver tries `(lane, i)` first, then any card in the board with hash `h`.
  - If nothing matches → `409 stale_address`, with a fresh `board.read` in the body.
  - Duplicate hash → the nearest to `i`; if still ambiguous → `409 ambiguous`.
  - `^block-id` (Obsidian's block ref syntax) is the **persistent** id. It is written only when a card is promoted, linked from another file, or put into a sprint (P5). This avoids polluting every card with ids and keeps files Obsidian-clean.
  - Canvas nodes already have stable `id`s, so they are addressed directly.
- **Preconditions.** Every op may carry `{"epoch": "...", "expect": {"h": "..."}}`. Planners are deterministic. A failed precondition never partially applies.
- **Where the code lives.**
  - TS: `web-client/src/lib/ops/`, wrapping `kanban-edits.ts` and `canvas.ts`.
  - Swift: `LumiKit/Ops/`, wrapping `KanbanEdits.swift` and `Canvas.swift`.
  - Go: extract `tui-client/kanban` + `canvas` into a **cgo-free** `server/pkg/ops` that the TUI imports. That gives one Go copy for server and TUI and removes one of the four implementations.
- **Conformance.** Add `docs/phase3/vectors/ops/*.json`, each `{name, input, op, edits, output, result|error}`, run by vitest, `swift test` and `go test`. Target: ≥ 120 vectors at MVP, including concurrency pairs (two ops on one base, merged through Yjs, must parse). This is the same discipline as `bookstatus.cases.json`.
- **Budgets.** A planner takes ≤ 1 ms on a 500-card board and ≤ 3 ms on a 1,000-node canvas (M1, web). An op touches only bytes it owns: `editCost(edits)` ≤ the changed card/node lines + 2 EOLs. Vectors assert this.

### P2. Kanban card metadata (inline tokens, rendered as chips)

**Recommendation.** Keep metadata **inside the card line**, so it lives in the `Y.Text`, merges as ranged ops and works offline and in the TUI. Use the token syntaxes Obsidian already renders, so files stay portable:

| Field | Token | Origin | Example |
|---|---|---|---|
| due date | `@{2026-12-05}` | Obsidian Kanban native | `- [ ] Revisar PR @{2026-12-05}` |
| time | `@@{14:00}` | Obsidian Kanban native | |
| tags / priority | `#tag`, `#p1`..`#p3` | Obsidian | |
| assignee | `@username` (book member) | lumi; plain text elsewhere | `@vinizap` |
| estimate | `[est:: 3]` | Dataview inline field | |
| done date | `✅ 2026-11-26` | Obsidian Tasks | auto-stamped on toggle / move to a `**Complete**` lane |
| created | `➕ 2026-11-20` | Obsidian Tasks | stamped by `card.add` (setting, default on in sprint boards) |
| link to note | `[[Note]]` | native | card-as-note (P6) |

- **Parser.** A token scanner over `card.text` returns `{due, time, tags, assignees, est, done, created}`, each with its offsets, so `card.setMeta` edits only the token's span or appends `" " + token`. Unknown text is never touched.
- **UI.** The card body shows the prose without tokens. A chip row shows a due chip (red when past, amber within 48 h), an avatar stack, an est pill and tag dots. In Reading, chips are focus targets for hint mode `f`.
- **Assignees.** `@` autocompletes from `GET /members` (cached per book; works offline from the cache). An unknown handle renders as plain text, never as an error.
- **Keys (Edit mode), avoiding the existing bindings:**
  - `md` due date (natural pt-BR input: `amanhã`, `sex`, `+3d`, `5/12`); `ma` assign (`ma` again toggles self); `mt` tags; `me` estimate; `mp` cycles priority.
  - `m` is free on the board today (`kanban-keys.ts:1-14`). The mnemonic is "meta".
  - Counts: `3J` moves the card down 3; `2L` moves it two lanes right.
- **Filter grammar** (extends `/`): `@me`, `@ana`, `#p1`, `due:<7d`, `due:overdue`, `est:>3`, `is:done`, free text. One parser is shared by web, Mac and TUI and covered by vectors.

### P3. Performance (the cheap high-impact fix)

- **Kanban:** memoize `renderMarkdown` by card raw text (an LRU of 4,096 entries, shared with canvas). Split `needle` filtering out of the HTML derivation (`KanbanBoard.svelte:80-90`).
  - Budget: typing in the filter ≤ 2 ms/keystroke at 500 cards; a remote op ≤ 4 ms main-thread at 500 cards (today O(cards) DOMPurify per update).
- **Canvas:**
  - Cull nodes outside the viewport + 1 screen of margin.
  - Below zoom 0.4, render text nodes as skeleton blocks (title line only, no prose HTML).
  - Memoize node HTML by text.
  - Budget: 60 fps pan/zoom at 1,000 nodes / 1,500 edges on an M1 Air and a mid Android; ≤ 300 DOM nodes mounted at any zoom; edges in one SVG path layer.
- **Mac:** the same rules for `CanvasBoardView.swift` (lazy layers outside the visible rect).
- **Gate:** a Playwright perf test with a synthetic 1k-node canvas and a 500-card board, failing on a long task > 50 ms during scripted pan/filter. It runs with the mock API (agents never launch GUI apps).

### P4. Server op endpoint (headless execution)

`POST /api/vaults/:vault/notes/:id/ops` with body `{"epoch","ops":[...],"idempotency_key"}`:
- **Capability** `note.edit`, checked per op (read-only ops need `note.read`). Mirrors and read-only books → `403`.
- **Execution:** under the doc lock, the Go planner (`server/pkg/ops`) plans against the current `Y.Text` and applies the ranged deletes/inserts as **one yrs transaction**. The origin is `lumi:op:<user>:<client>`, so live peers see a normal remote update and the remote-edit flash fires.
- **Response:** `{results:[...], state_vector, crdt_epoch}`. Status codes: `409 stale_address|ambiguous|epoch_mismatch`, `422 invalid_op`.
- **Audit:** `note.op` with op names only, never content (LGPD).
- **Rate limit:** 60 ops/min/user by default.
- **Batching:** `ops[]` on one note is atomic. **Cross-note ops are not atomic.** `sprint.plan` moving cards from backlog to sprint does insert-in-target **before** delete-in-source, under one idempotency key. A crash leaves a duplicate, never a loss. The client shows "card duplicado" with a resolve action.
- **Sealed books:** the server cannot plan on ciphertext. For sealed books, ops run **only client-side** (web/Mac session or a local CLI with keys). The endpoint returns `409 sealed_client_only`. The AI harness and CLI must therefore execute ops locally when a book is sealed. The same planners make that free.
- **TUI:** keeps planning locally and pushing the 3-way `/diff` (no change). `lumi op` from Claude Code uses the server endpoint for bound books and local planning plus a direct file write for local-only books.

### P5. Projects, sprints, backlog: plain files, hybrid model

**Decision:** cards are the default unit of work, and notes are the escalation. Do not make every task a note (the Jira/Obsidian-Projects model): it explodes the file count, kills the TUI and makes "move a card" a cross-file metadata write. Do not invent a new file type either: kanban notes already are the sprint board.

```
projetos/lumi-v3/                 a project = a folder with a project.md
  project.md                      frontmatter: lumi: project, key: LV3, status, owner, cadence: 2w
  backlog.md                      kanban note (kanban-plugin: board), lanes: Ideias | Pronto | Refinar
  sprints/
    2026-S49.md                   kanban note + frontmatter: lumi: sprint, start, end, goal, capacity
    2026-S51.md
  notas/LV3-12 Sync de ink.md     a promoted card (card-as-note): frontmatter status/assignee/due
```

- **Sprint board** = an Obsidian Kanban note whose lanes are the workflow (`A fazer | Fazendo | Revisão | Feito`). `Feito` carries `**Complete**`. Every card in a sprint gets a `^id` (P1) so moves across files keep identity.
- **`sprint.create {project, name?, start, end, goal, capacity?}`** creates the board from a template: lanes from `project.md` `workflow:`, default four.
- **`sprint.plan {sprint, cards:[addr…]}`** moves cards from backlog (cross-note, insert-then-delete).
- **`sprint.close {sprint, carry: "next"|"backlog"}`** moves unfinished cards and sets `status: closed` (frontmatter PATCH, C3).
- **Burndown, derived purely from the file, no history store.** Remaining(d) = Σ est of cards with no `✅` date ≤ d, plus cards whose `➕` date is ≤ d (cards added mid-sprint count from their `➕` date, which shows scope creep).
  - Unestimated cards count 1 (shown as "contagem").
  - It renders as a 120×32 sparkline in the sprint header and a full chart in `sprint.status`.
  - It is computable by AI, CLI and TUI from the file alone (offline, sealed-safe).
  - Limitation (accepted): a card moved back out of `Feito` loses its `✅` stamp. That is correct for a burndown.
- **Project home** (`project.md` rendered): current sprint with its burndown, backlog count, overdue cards across sprint boards (a scan of `projetos/<p>/**` kanban notes, client-side, ≤ 50 ms for 50 boards).
- **Velocity** (later): Σ done est per closed sprint, derived the same way.
- **What stays out of MVP:** cross-project roadmaps, dependencies (`blocked-by`), time tracking, Gantt.

### P6. Kanban: WIP, card-as-note, multi-select

- **WIP:** `lane.setWip` stores `lumi-wip: {Fazendo: 3}` in frontmatter (C3). Obsidian ignores it, which is portable.
  - Over the limit, the lane header count turns amber, and a `H/L`/drag into a full lane plays the error shake (`DESIGN-LANGUAGE.md` §6.5) but **still moves the card**, with the hint "WIP excedido (4/3)".
  - Never blocking (owner pillar: never block input).
- **Promote** `gp`, op `card.promote`: creates `notas/<KEY>-<n> <title>.md` and replaces the card text with `[[<KEY>-<n> <title>]]` + tokens kept + `^id`. `Enter` on a linked card opens the note (already: link routing). The counter `n` = max existing + 1, scanned from file names (no server counter).
- **Multi-select:** `v` starts a visual selection over cards in the lane order (`j/k` extend), then `H/L/md/ma/x/d` apply to all as one op batch = one undo step. Later tier.
- **`.` repeat** of the last board op (later; reuses the op record from P1, which makes it trivial).

### P7. Canvas improvements

- **Spatial focus:** with a node selected, `hjkl` moves focus to the nearest node in that direction (cone ±45°, weighted distance). With nothing selected, `hjkl` pans as today. `HJKL` keeps nudging. This makes canvas navigation as fast as the explorer.
- **Keyboard connect** `ge`: hint labels appear on every visible node, typing a label creates an edge from the selection with auto sides (`canvas-view.ts:114 autoSides`). `gE` adds an edge with a label prompt.
- **Marquee / multi-select:** shift-drag; `v` + spatial `hjkl` extends the selection; `G` groups the selection (`canvas.group`).
- **Align and snap guides** while dragging (later); `=` distributes the selection.
- **`canvas.layout {algo: "tree"|"grid"|"radial", root?}`:** deterministic layout as one multi-hunk commit (one undo step, objects keep their order, so the diff touches only x/y). Used by brainstorm and the AI ("organize este canvas").
- **Budget:** a drag commits once on pointer-up, never per frame. The live position is local-only (already the case; keep it).

### P8. Brainstorm and mind map

- **Mind map = a view over a markdown outline** (decision). The source of truth is a nested list in a normal `.md` note with frontmatter `lumi-view: mindmap`. Why:
  - it is diffable and merges as ranged ops with no JSON hazards;
  - it reads well in any editor and in the TUI;
  - AI can write it trivially;
  - layout is automatic (radial/tree), so there are no coordinates to sync.
- It is registered as a note view through `note-views.ts:83 registerNoteView` alongside Board/Canvas, with Reading | Edit | Source modes (§5a).
- **Keys (Edit):** `Enter` sibling, `Tab` child, `S-Tab` outdent, `J/K` reorder, `hjkl` spatial focus, `zc/zo` fold, `Space` center. These are `outline.*` ops = list-line edits.
- **Capture wall** (later): a canvas "captura" mode. `Enter` commits a sticky and opens the next one in a flow grid (no mouse; ≤ 16 ms from key to a visible new sticky). `Esc` exits. Clustering with `v` + `G` group, colour by `c 1..6`.
- **Bridges:** "Converter em canvas" turns a mind map into a canvas (tree layout, edges), a one-shot create. "Converter em quadro" turns top-level items into lanes and children into cards.
- **No AI required.** With AI configured, the harness adds `canvas.cluster` suggestions as a preview the user accepts (it never auto-applies).

### P9. Freehand drawing: format decision

**Decision: a separate `.svg` ink note, not a JSON Canvas extension.**
- JSON Canvas has no ink type. Adding a custom node type breaks Obsidian and other readers.
- Stroke arrays inside JSON reproduce the comma-merge hazard (§13.1) at high volume: two people drawing at the same time means concurrent first-element inserts all day.
- **SVG siblings need no separators**, so concurrent appends of whole lines always merge into valid XML.
- SVG opens everywhere: browsers, Finder Quick Look, Obsidian embeds `![[x.svg]]`, and JSON Canvas `file` nodes already embed images.

Format, normative draft:
```xml
<svg xmlns="http://www.w3.org/2000/svg" data-lumi-ink="1" viewBox="0 0 2000 1400">
<g id="ink">
<path id="s-k3f9" d="M120 340l3 1 4 2 6 1…" stroke="#e5484d" stroke-width="2.5" data-w="18 22 25 24…" data-t="1764150000"/>
<path id="s-k3fa" d="M…" stroke="currentColor" stroke-width="4"/>
</g>
</svg>
```
- **One stroke per line.** A commit appends or removes whole lines inside `<g id="ink">` (the multi-hunk line diff from §13.1 applies unchanged). Coordinates are integer, relative `l` segments, simplified with RDP ε = 0.6 px at capture: ≈ 5 B/point, ≈ 60 points/stroke ≈ 350 B/stroke. 1,000 strokes ≈ 350 KB, well under the 4 MiB note limit. A soft cap of 5,000 strokes per file shows "dividir desenho".
- **Pressure** is optional in `data-w` (quantised widths). Renderers without lumi draw a uniform stroke: degraded but faithful.
- **Erase** = remove stroke lines (`ink.stroke.remove`). Partial erase splits a stroke into two lines (later). Undo goes through the UndoManager.
- **Security (pillar 1):** ink files are untrusted SVG.
  - Web renders them **only as `<img src="blob:">`** (no script, no foreign fetch) and, for editing, from the parsed path subset onto a `<canvas>`. It never inlines raw SVG markup.
  - Mac parses the `path` subset natively, never WebKit.
  - The parser accepts only `svg/g/path` + the attributes listed above. Anything else in the file is preserved byte for byte but ignored.
  - The publish reader uses `<img>` too.
- **Server:** kind `ink` derived from `*.svg` carrying `data-lumi-ink`. Plain `.svg` stays an attachment.
- **Placement:** ink lives standalone (a sketch note), as a canvas `file` node (annotate a board), or embedded in markdown. "Ink over canvas" = a full-canvas-size ink file node locked at the back (later).
- **Input:** pointer and pressure on web (Pointer Events, coalesced events, rendering at display refresh ≥ 60 Hz with predicted points), PencilKit-free custom capture on Mac (trackpad / tablet). The TUI shows "desenho (N traços)" and opens it in the GUI with `lumi open`.

### P10. Swimlanes (later)

A view-only grouping (`gs` cycles none → assignee → priority → tag). The file is untouched; moving a card across swimlanes = `card.setMeta`. This beats Obsidian Kanban without forking the format.

---

## Keyboard grammar summary (all clients; changes go into SPEC-PARTE2)

| Context | New keys (Edit mode unless noted) |
|---|---|
| Board | `md` due · `ma` assign · `mt` tags · `me` estimate · `mp` priority · counts on `J/K/H/L` · `gp` promote · `v` visual (later) · `gs` swimlanes (later) · `/` gains the filter grammar · `W` set WIP for lane |
| Sprint board | `:sprint plan` (opens backlog picker in a vsplit; `Enter` pulls the card) · `:sprint close` · `gB` jumps to backlog · `gS` jumps to current sprint (Reading too) |
| Canvas | `hjkl` spatial focus when selected · `ge`/`gE` connect · `v` extend · `G` group · `=` distribute (later) · `gl` layout menu · `I` capture mode (later) |
| Mind map | `Enter` sibling · `Tab` child · `S-Tab` outdent · `J/K` reorder · `zc/zo` · `Space` center |
| Ink | `p` pen · `e` eraser · `1..6` colour · `[ ]` width · `u/C-r` |
| Everywhere | `:op <name> <args>` ex command runs any typed op (power users, tests, parity with CLI) |

Conflict check: `m` and `g*` are unbound on the board and canvas today (`kanban-keys.ts:1-14`, `canvas-keys.ts:1-13`). `-` stays the explorer (SPEC-PARTE2 §5b). `Ctrl-hjkl` stays pane navigation.

## Motion ("alive", within DESIGN-LANGUAGE §6)

- An op from someone else (live peer, CLI or AI) glides the card to its new lane on the glide spring with a remote flash. The author's avatar ghost trails for 700 ms (the flash token). AI-originated ops are tagged `origin: lumi:op:ai:*` and get a distinct, calm violet flash plus an "IA" chip on the change, so the user always sees what the machine did.
- Overdue chips breathe once on board open (no perpetual motion). Burndown sparkline draws on the gentle spring the first time.
- Sprint close: completed cards collapse into the `Feito` count with a 26 ms stagger (≤ 14 items, then instant).
- Ink strokes render on a 1-frame path; no motion on the drawing path (latency budget ≤ 16 ms pen → pixel).

---

## (c) Contract and spec deltas

**C1. New spec `docs/SPEC-OPS.md` (normative).** It defines:
- the op envelope `{op, v, note, args, expect?, epoch?}`, the result and error codes (`stale_address`, `ambiguous`, `epoch_mismatch`, `invalid_op`, `sealed_client_only`, `forbidden`);
- the addressing rules (hash `FNV-1a-32` over raw card lines without EOL, lowercase hex);
- the 34 MVP ops with JSON Schema;
- the planner purity rules (deterministic, minimal edits, never replace-all);
- `docs/phase3/vectors/ops/` as conformance. The AI harness and CLI teams consume this schema directly as tool definitions.

**C2. SPEC-PARTE2 §5 Kanban:** add the token table (P2), the filter grammar, the WIP frontmatter key, the `^id` rule (written only on promote / sprint / cross-file link), done/created stamping, and the new keys. **§6 Canvas:** spatial focus, `ge` connect, `canvas.layout`. **New §6b Ink** and **§6c Mind map view**.

**C3. Server PATCH meta.** Extend `PATCH /api/vaults/:vault/notes/:id` with `meta: {key: value|null}`:
- **Allow-listed keys only:** `lumi`, `status`, `due`, `start`, `end`, `goal`, `capacity`, `key`, `owner`, `assignee`, `workflow`, `lumi-wip`, `lumi-view`, `cadence`.
- Values: scalars or flat arrays/maps ≤ 4 KB.
- Per-key last-writer-wins, written to the YAML frontmatter while preserving unknown keys and their order (the existing `notes.go:605` re-read path).
- Carried in federation `noteMeta2` and audited as `note.meta`.
- Capability `note.edit`. Canvas → 400 (no frontmatter). Sealed books → the frontmatter is inside the envelope; client-side only.

**C4. Server op endpoint** `POST /api/vaults/:vault/notes/:id/ops` (P4), plus `GET …/structure` returning `board.read` / `canvas.read` JSON. `GET …/structure` is a cheap read for AI/CLI without shipping the client parser. It has an ETag = state vector hash.

**C5. CRDT protocol §13:**
- add kind `ink` (path `*.svg` + root marker), with the id rule `<slug>.svg`;
- extend §13.1 "JSON in text" to "structured text": ink uses the same multi-hunk rule but has no tolerated corruption, because none is possible;
- add the origin convention `lumi:op:<actor>` for server-applied ops (§6 origin tagging).

**C6. Shared Go package `server/pkg/ops`** (cgo-free). `tui-client` imports it and its `kanban/`, `canvas/` packages are deleted. That leaves 3 implementations (TS, Swift, Go) instead of 4, all bound by vectors.

**C7. Audit + LGPD:** op audit rows hold names and ids only. AI-originated ops carry `actor_kind: ai` and the delegating user, so "who moved my card" always has a human answer.

---

## (d) Risks

| Risk | Likelihood | Mitigation |
|---|---|---|
| Planner drift across TS/Swift/Go breaks a board on one client | high without vectors | C1 vectors are mandatory in CI for all three; Go is shared by server+TUI (C6). |
| Content-hash addressing fails after a concurrent edit of the same card | medium | `409 stale_address` + fresh structure; the AI/CLI retries once with re-resolution; UI ops address by live offsets (no hash needed). |
| Cross-note `sprint.plan` partial failure duplicates cards | low | insert-before-delete + idempotency key + "card duplicado" resolver; vectors for retry. |
| Inline tokens clutter card text for Obsidian users | medium | All chosen tokens are ones Obsidian Kanban/Tasks/Dataview already render or tolerate; the UI hides them behind chips. |
| Frontmatter LWW loses a concurrent sprint goal edit | low | Rare field, small values; LWW per key (not per file); audited. |
| SVG ink as an XSS vector (web, publish reader, federation) | medium, critical impact | `<img>`-only rendering, a strict path-subset parser, never inline markup; security tests in the web, Mac and publish suites. |
| 1k-node canvases are slow on low-end devices | medium | P3 culling + LOD + perf gate in CI. |
| Scope creep into Jira | high | Out of MVP: dependencies, time tracking, Gantt, roadmaps, custom fields beyond the allow-list. |
| Sealed books cannot use server ops | certain | Designed in: client-side execution with the same planners; `409 sealed_client_only` tells AI/CLI to go local. |
| Keymap parity cost (every key ×3 clients + goldens) | high | Ship keys per tier, never one client ahead; the key tables in SPEC-PARTE2 are the source, tested in each client's keyboard suite. |

**MVP cut (proposed phase 3 wave order):**
1. P1 + P3 + C1/C6. Foundation and perf, no user-visible features except speed.
2. P2 + P4 + C3/C4. Metadata, filters, headless ops; unblocks AI and CLI teams.
3. P5-lite + P6 (WIP, promote) + P8 mind map. Projects, sprints, burndown.
4. P7 (spatial, connect, layout).
5. **Later (v3.1+):** P9 ink, capture wall, multi-select, swimlanes, velocity.

---

## (e) Questions for the owner

1. **Unit of work: cards or notes?**
   - Options: (a) cards by default, promote to a note on demand (hybrid); (b) every task is a note with frontmatter, and boards are views/queries; (c) cards only.
   - **Recommended: (a).** File count stays sane, TUI and Obsidian stay first-class, and moves stay one-file ranged ops.
2. **Card token syntax.**
   - Options: (a) the ecosystem mix in P2 (`@{date}`, `@user`, `#tag`, `[est:: n]`, `✅ date`); (b) Obsidian Tasks emoji everywhere (`📅`, `✅`, `➕`, `🔼`); (c) lumi-only syntax designed with the "markdown on steroids" language effort.
   - **Recommended: (a) now.** If the new language ships, it must read these tokens as-is (no migration).
3. **Drawing format.**
   - Options: (a) separate `.svg` ink notes, one stroke per line; (b) a custom `ink` node inside JSON Canvas; (c) postpone drawing entirely.
   - **Recommended: (a), but build it in v3.1** after the op layer and projects.
4. **Should AI/CLI ops on bound books execute on the server (`POST …/ops`)?**
   - Options: (a) yes for non-sealed books, client-side for sealed; (b) always client-side (the CLI needs a local replica/session).
   - **Recommended: (a).** Claude Code and Siri need a headless path; sealed books fall back automatically.
5. **WIP limits: block or warn?**
   - Options: (a) warn (shake + amber count), the move still happens; (b) hard block unless confirmed.
   - **Recommended: (a).** Consistent with "never block input".
6. **Persistent card ids (`^id`) in files.**
   - Options: (a) only when promoted / in sprints / cross-linked; (b) on every card; (c) never (hash addressing only).
   - **Recommended: (a).**
7. **Project structure convention.**
   - Options: (a) a folder + `project.md` (`lumi: project`), `backlog.md`, `sprints/`; (b) a single `project.md` holding sprints as sections; (c) user-defined via settings.
   - **Recommended: (a)** as the default template, with paths configurable in `project.md` (`sprints_dir`, `backlog`).
8. **Sprint cadence default and naming.**
   - Options: (a) 2 weeks, named `AAAA-S<semana ISO>`; (b) 1 week; (c) free-form names.
   - **Recommended: (a)**, editable per project (`cadence:`).
