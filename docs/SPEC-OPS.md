# lumi operations layer (`lumi-ops/1`)

- Status: **normative** for the server executor, the TUI/CLI, the web and the Apple client. Written 2026-11-26 for Phase 3 WP 2.1/2.2 (`docs/phase3/PHASE3-PROPOSAL.md` §3, §4, C2–C8). Implementation status is tracked in §16.
- Data that proves parity lives in the `lumi-spec` repo (nested at `spec/`): `ops/registry.json`, `ops/registry.schema.json`, `ops/vectors/*.json` and the Go reference planners in `go/ops`. This document is the prose; the registry and the vectors win where they are more precise.
- Related: `docs/CRDT-CLIENT-PROTOCOL.md` §3 (minimal ranged ops), §6 (origins), §13.1 (JSON in text) and §14 (operations); `docs/SPEC-PARTE2.md` §5 (Kanban) and §6 (Canvas); `SPEC.md` (capabilities).
- Keywords MUST / MUST NOT / SHOULD follow RFC 2119.

---

## 0. TL;DR

1. **One registry.** Every structured mutation and every structured read is a named, versioned op in `ops/registry.json`, with a JSON Schema for its args, the capabilities it needs, and whether it is destructive or idempotent. MCP tools, CLI verbs, ex/palette commands, App Intents, the server validator and the TS/Swift types are **generated** from it. Nobody hand-writes a tool list.
2. **One planner shape.** `plan(text, args, ctx) → {edits, inverse, result, meta?}`. Edits are UTF-16, ascending, disjoint and minimal. `inverse` undoes them without any CRDT undo state. Planners are pure and deterministic.
3. **Content addresses.** Cards are `{lane, h, i}` (FNV-1a 32-bit hash of the card lines plus an index hint) or `{id}` (`^block-id`). Tasks and list items are `{h, n}` (line hash plus occurrence) or `{id}`. Canvas nodes and edges use their `id`. A target that moved or changed gives `409 stale_address` with a fresh read; the executor never guesses.
4. **One executor endpoint** for headless callers: `POST /api/vaults/:vault/ops`. Batched; ops on one note are one yrs transaction; cross-note ops run insert-before-delete under one idempotency key; `207` on partial failure. Origins are derived from the credential (`op:web|tui|apple|cli`, `ai:<runtime>`), never read from the body. Every headless write is a changeset with a stored inverse.
5. **Frontmatter stays outside the CRDT.** Ops that touch frontmatter return a `meta` patch (per-key last-writer-wins, `note.meta.set`); in whole-file mode the planner lowers it into edits of the YAML block.
6. **Vectors are the gate.** ≥ 120 vectors (today 197), ≥ 10 concurrency pairs (14), ≥ 5 non-BMP cases (9). Each states the expected edits **and** inverse. Go, TS and Swift MUST pass all of them.
7. **CLI contract `lumi-cli/1`:** exit codes 0–10 and the `--json` envelope `{ok, data | error:{code, message_pt, details}}` (§13).

---

## 1. Principles

- **Minimal ranged edits, never replace-all** (CRDT protocol §0 rule 3). A planner touches only the bytes it owns. A card move is one delete plus one insert in one transaction.
- **Filesystem is the source of truth; computed things are never written.** Reads (`board.read`, `note.outline`, `sprint.status`, …) never produce edits. Opening, rendering or indexing a note produces zero CRDT updates.
- **No guessing.** When an address does not resolve uniquely, the op fails with a fresh read. Callers (AI, CLI) re-resolve and retry once.
- **Portable formats.** Obsidian Kanban, JSON Canvas 1.0, Obsidian/Dataview/Tasks inline tokens. `^id` is written only when a card is promoted, put in a sprint or cross-linked.
- **Same behaviour everywhere.** Live clients plan locally against their Y.Doc (0 RTT, offline); headless callers go through the executor; local and sealed books plan on the client. All of them run the same planner semantics, held together by the vectors.

## 2. Where things live

| Artifact | Path (in `lumi-spec`) | Notes |
|---|---|---|
| Registry | `ops/registry.json` | `contract: "lumi-ops/1"`, semver `version` |
| Registry meta-schema | `ops/registry.schema.json` | validates the registry itself |
| Vectors | `ops/vectors/<family>.json`, `ops/vectors/vector.schema.json` | families: `board`, `task`, `outline`, `note`, `canvas`, `multi`, `concurrency` |
| Go reference planners | `go/ops` (module `github.com/ViniZap4/lumi-spec/go`, go 1.24, zero deps, cgo-free) | imported by the server and the TUI |
| Vector generator | `go/cmd/genvectors` | hand-written cases → vectors (§8.2) |
| TS planners | `web-client/src/lib/ops/` (WP 2.4) | |
| Swift planners | `apple-client/Sources/LumiKit/Ops/` (WP 2.4) | |

## 3. Registry contract

Each entry of `ops[]`:

| Field | Type | Meaning |
|---|---|---|
| `name` | string | `namespace.verb` (`card.move`, `canvas.node.add`) or a bare verb (`search`). Stable forever. |
| `version` | int | Bumped only when the semantics of an existing op change incompatibly. Adding an optional arg is not a bump. |
| `summary` / `summary_pt` | string | English description (MCP tool description, CLI `--help`) and the pt-BR palette/ex label. |
| `caps` | string[] | Capabilities required, all of them (`note.read`, `note.edit`, `note.create`, …). The executor intersects them with the caller's role, the `lpk_` token scope and the book's AI ceiling. |
| `read` | bool | Never edits. Maps to MCP `readOnlyHint`. |
| `destructive` | bool | Removes user content (`card.delete`, `lane.delete`, `task.delete`, `canvas.node.remove`, `canvas.edge.remove`). Maps to MCP `destructiveHint`; agent runs MUST confirm (Q15). |
| `idempotent` | bool | Replaying the same op on its own result yields no edits. Maps to MCP `idempotentHint`. `task.toggle`/`card.toggle` become idempotent when `checked` is given. |
| `kinds` | string[] | Note kinds it applies to: `markdown`, `board`, `canvas`. Empty for multi-note and vault ops. |
| `scope` | `note` \| `multi` \| `vault` | One note's text; several notes (creates, cross-note moves); the whole book (search). |
| `executor` | `planner` \| `server` | `server` ops (only `search` today) have no text planner; they are listed so every surface comes from one registry. |
| `aliases` | `{mcp, cli, ex}` | MCP tool name (`lumi_board_move_card` = `card.move`), CLI verb (`lumi card move`), ex command (`:card move`). |
| `args` | JSON Schema | Arguments. Shared shapes are in the registry's `$defs` (`cardAddr`, `lineAddr`, `laneRef`, `metaChange`, `nodeSpec`, …). |

Generation rules:
- **MCP:** one tool per non-`server` op, named by `aliases.mcp`, `inputSchema` = `args` with `$defs` inlined, annotations from `read`/`destructive`/`idempotent`. The tool list is byte-stable for prompt caching (sorted by name).
- **CLI:** `lumi op <name> --args '{…}'` for every op, plus the sugar verbs in `aliases.cli`. Arguments are validated against `args` before any network call (exit 2 on failure).
- **Ex / palette:** `:op <name> {json}` for every op; `aliases.ex` gets argument sugar defined per client in SPEC-KEYMAP. Palette entries use `summary_pt`.
- **App Intents and TS/Swift types** are generated from `args`.
- **Server validation:** the executor validates `args` against the schema (`422 invalid_args`) before planning.

The 46 ops of `lumi-ops/1` 1.0.0 (38 writes, 8 reads):

| Family | Ops |
|---|---|
| Reads | `note.read`, `note.outline`, `search`, `board.read`, `canvas.read`, `sprint.status`, `project.list`, `project.status` |
| Notes | `note.create`, `note.append`, `note.edit`, `note.meta.set` |
| Tasks | `task.toggle`, `task.add`, `task.edit`, `task.delete` |
| Cards | `card.add`, `card.edit`, `card.toggle`, `card.move`, `card.delete`, `card.archive`, `card.setMeta`, `card.promote` |
| Lanes | `lane.add`, `lane.rename`, `lane.move`, `lane.delete`, `lane.setWip` |
| Boards | `board.create` |
| Projects and sprints | `project.create`, `sprint.create`, `sprint.plan`, `sprint.close` |
| Canvas | `canvas.create`, `canvas.node.add`, `canvas.node.update`, `canvas.node.remove`, `canvas.edge.add`, `canvas.edge.remove`, `canvas.group`, `canvas.layout` |
| Outline (mind map) | `outline.add`, `outline.indent`, `outline.outdent`, `outline.move` |

This is report 06's MVP list (34) plus `note.create`, `note.append`, `note.edit` (report 04's write verbs, needed by the AI "write" skill) and `card.toggle` (the board `x` key), plus the read ops.

## 4. Planner contract

### 4.1 Shape

```
plan(text, args, ctx) → { edits: Edit[], inverse: Edit[], result?: any, meta?: MetaPatch, meta_inverse?: MetaPatch }
Edit      = { from: int, to: int, insert: string }     // UTF-16 code units, replace text[from:to) with insert
MetaPatch = { set?: {key: value}, unset?: [key] }
```

- **Pure and deterministic.** Same `(text, args, ctx)` → same output, byte for byte, in every language. No clock, randomness or I/O: the date and the id seed come from `ctx`.
- **All or nothing.** A failed plan returns an error and no edits (§6).
- **`edits`** are in the coordinates of `text`:
  - offsets are **UTF-16 code units** (Yjs and JS semantics) and never split a surrogate pair;
  - sorted ascending by `from`, then `to`; disjoint; empty no-ops dropped;
  - **touching edits are fused**: when one edit ends where the next starts, they become one edit (the second's insert appended). After applying, their ranges would collapse onto one offset and the inverse would be ambiguous;
  - **minimal**: a replacement is trimmed to its own common prefix and suffix in UTF-16 units, never splitting a pair (the `diffRange` of `web-client/src/lib/text-diff.ts`, ported exactly).
- **`inverse`** is in the coordinates of the new text and restores `text` exactly: for edits `e₁…eₙ` (ascending), `inverseₖ = {from: eₖ.from + Δₖ, to: eₖ.from + Δₖ + len(eₖ.insert), insert: text[eₖ.from:eₖ.to]}` where `Δₖ` is the length change of the edits before `eₖ`. It is ascending and disjoint too. Changesets store it (§12).
- **`result`** is the op's typed answer (the new card address, the generated id, the read view).
- **`meta`** is a frontmatter patch (external mode only, §4.3); `meta_inverse` restores the previous values of the touched keys.
- A live client applies `edits` right-to-left in **one** transaction; the server applies them in one yrs transaction (`Doc.ApplyEdits`, WP 0.7).

### 4.2 Planning context (`ctx`)

| Field | Meaning |
|---|---|
| `kind` | `markdown` \| `board` \| `canvas`. An op whose `kinds` excludes it fails with `wrong_kind`. |
| `frontmatter` | `external` (default) or `inline` (§4.3). |
| `meta` | The note's current frontmatter in external mode (WIP limits, sprint dates, stamping). |
| `today` | Local date `YYYY-MM-DD` for stamps and sprint defaults. The executor uses the caller's timezone (default `America/Sao_Paulo`). |
| `seed` | Seed for generated ids. The executor uses `idempotency_key + "#" + op_index`, so a retried request generates the same ids. |
| `stamp` | Enables `✅`/`➕` date stamps. Defaults to on when `meta.lumi == "sprint"`, off otherwise. |
| `path` | The note path (multi-note ops resolve relative paths from it). |

Generated ids (deterministic):
- `^block-id`: 6 lowercase base-36 characters of `FNV-1a-32(seed + "#" + n)` (most significant digit first), `n` = 1, 2, … within one plan.
- Canvas node and edge ids: 16 lowercase hex = `hex8(FNV-1a-32(seed + "#" + n)) + hex8(FNV-1a-32(seed + "@" + n))`, the same counter.

### 4.3 Frontmatter modes

Frontmatter is not in the CRDT (protocol §1). The server's `Y.Text` holds the body only; local files hold everything.

- **`external`** (server executor, live clients bound to a server): `text` is the body. Ops that change frontmatter (`note.meta.set`, `lane.setWip`, `lane.rename` with a WIP limit, `sprint.close`) return `meta`. The executor applies it through PATCH meta (per-key last-writer-wins, the existing YAML re-read path in `notes.go`), audits it as `note.meta`, and carries it in federation `noteMeta2`.
- **`inline`** (local books, the TUI, sealed books on the client): `text` is the whole file and the planner lowers the patch into minimal edits of the YAML block: an existing key's lines are replaced (trimmed), new keys are appended after the last non-blank line of the block, unset keys are deleted, and a block is created at offset 0 when there is none.
- **Allow-listed keys:** `title`, `tags`, `lumi`, `status`, `due`, `start`, `end`, `goal`, `capacity`, `key`, `owner`, `assignee`, `workflow`, `lumi-wip`, `lumi-view`, `cadence`, `kanban-plugin`. `id` and `created_at` are immutable (`immutable_key`). At most 64 keys and 4 KB of rendered YAML per patch. Values: string, number, bool, a flat list of scalars, or a flat map of string → number|string (`lumi-wip`).
- **YAML written:** `key: value` lines; strings plain when safe (letters, digits, space, `_ . / ( ) + -`, not a YAML keyword or number), else double-quoted JSON strings; ISO dates plain; lists as `  - item` blocks; maps as `  key: value` blocks with sorted keys; new keys in sorted order.

### 4.4 Multi-note plans

Ops with `scope: multi` read several notes and return ordered **steps**:

```
planMulti({notes: {path: {text, kind?, meta?}}, paths: [existing paths]}, args, ctx)
  → { steps: [{note, create?, kind?, edits, inverse, meta?, meta_inverse?}], result }
```

- **Creates** (`note.create`, `board.create`, `canvas.create`, `project.create`, `sprint.create`, the note of `card.promote`) are a step with `create: true` whose edits insert the whole initial body into an empty text. In external mode the frontmatter is the step's `meta`; in inline mode it is part of the text. A create whose path exists fails with `conflict`.
- **Insert before delete.** Steps that insert content come before steps that delete it (`sprint.plan` inserts into the sprint, then deletes from the backlog; `sprint.close` inserts into the next sprint or the backlog, then deletes from the closing sprint; `card.promote` creates the note, then rewrites the card). A crash between steps duplicates a card; it never loses one. Clients show "card duplicado" with a resolve action.
- Cards that cross notes get a `^id` first (when they have none), so identity survives the move.

### 4.5 Kinds and parsing

- Board text follows `web-client/src/lib/kanban/kanban.ts` exactly (lossless segments: preamble, `## ` lanes, cards with indented continuation lines, gaps, the `***` archive divider and the `%% kanban:settings` footer; `**Complete**` lane flag; CRLF files keep CRLF; the dominant list marker and continuation indent are reused for new cards).
- Markdown tasks and list items are recognised outside fenced code blocks and outside frontmatter: `^[ \t]*([-*+]|\d{1,9}[.)])[ \t]+` with an optional `[c] ` checkbox (one BMP character).
- Canvas text is JSON Canvas 1.0 and follows §7.6.

## 5. Addressing

### 5.1 Cards

```json
{"lane": "Fazendo", "h": "3f9a12c0", "i": 2}      // content address
{"id": "k3f9a1"}                                   // persistent ^block-id
```

- **Hash `h`:** FNV-1a 32-bit over the **UTF-8 bytes** of the card's source from the start of its first line to the end of its last line's content, **without the final line break** (internal line breaks stay as they are in the file, CR included), formatted as 8 lowercase hex digits. FNV-1a: `h = 2166136261; for each byte b: h = (h XOR b) * 16777619 mod 2³²`.
- **Resolution** (all implementations MUST follow these steps in order):
  1. `id` given: the card whose first line ends with ` ^<id>` (outside code spans). None → `stale_address`; two → `ambiguous`.
  2. The hinted slot: lane titled `lane`, card index `i`, hash equal to `h` → that card.
  3. Otherwise every card of the board with hash `h`: none → `stale_address`; exactly one → that card; several → among those in the lane titled `lane`, the one nearest to `i` (`|index − i|`); a tie, or several matches with none in that lane → `ambiguous`.
- Op results return the card's **new** address, so callers chain ops without a read.
- Live clients (keys, mouse) address cards by live offsets and do not need hashes; the hash exists for asynchronous callers (AI, CLI, Siri).

### 5.2 Tasks and list items

```json
{"h": "9be1c2d0", "n": 1}      // the 2nd task line whose hash is 9be1c2d0
{"id": "t1abc"}
```

- `h` = FNV-1a 32-bit hex of the **whole line** (indentation, marker and checkbox included) without its line terminator (CR stripped).
- `n` = 0-based occurrence among the **task** lines (for `task.*`) or the **list-item** lines (for `outline.*`) with that hash, in document order, outside fences and frontmatter.
- `id` = a ` ^<id>` at the end of the line.

### 5.3 Lanes

A lane is its title (`"Fazendo"`), or `{"title": "Fazendo", "i": 1}` when titles repeat (`i` = the lane index). A missing title → `stale_address`; a repeated title without a matching `i` → `ambiguous`.

### 5.4 Inline metadata tokens (cards and tasks)

Readers accept every form; writers emit the canonical form (owner decision Q11 (a)).

| Field | Canonical | Also read |
|---|---|---|
| due | `@{2026-12-05}` | `[due:: 2026-12-05]`, `📅 2026-12-05` |
| time | `@@{14:00}` | |
| priority | `#p1` … `#p3` | |
| tags | `#tag` | |
| assignee | `@user` | |
| estimate | `[est:: 3]` | |
| created | `➕ 2026-11-20` | |
| done | `✅ 2026-11-26` | |
| block id | `^k3f9a1` (last token of the first line) | |

- Tokens start at the line start or after a space or tab, and are ignored inside `` `code` ``.
- `card.setMeta` edits only the token's value span (trimmed), removes a token together with one adjacent space, and appends new tokens at the end of the first line **before a trailing ` ^id`**, joined by spaces in this order: due, time, priority, tags (args order), assignees (args order), est, created, done. An existing token keeps its form (`[due:: …]` stays a Dataview field).
- **Stamps** (when `ctx.stamp`): `card.add`/`task.add` append `➕ today`; checking a card or task appends `✅ today`, unchecking removes it.
- **`^id`** is written only by `card.promote`, `sprint.plan`, `sprint.close` (carried cards), or by a client creating a cross-note link. `card.edit` and `task.edit` keep an existing `^id` unless the new text carries one.

### 5.5 Canvas

Nodes and edges are addressed by their JSON `id`. A missing id → `stale_address` with a fresh `canvas.read`.

## 6. Errors

| Code | HTTP (executor) | CLI exit | Meaning |
|---|---|---|---|
| `invalid_args` | 422 | 2 | Args do not match the schema, or are inconsistent (empty text, `after` and `heading` together) |
| `immutable_key` | 422 | 2 | `note.meta.set` on `id` / `created_at` |
| `wrong_kind` | 422 | 2 | The op does not apply to this note kind |
| `unknown_op` | 422 | 2 | Not in the registry |
| `stale_address` | 409 | 5 | The address no longer resolves. `details.fresh` holds a fresh read (`board.read`, `note.outline` or `canvas.read`) |
| `ambiguous` | 409 | 5 | The address resolves to several targets. `details.fresh` included |
| `conflict` | 409 | 5 | A create target exists, or a generated id collides |
| `unparseable` | 409 | 5 | The note text cannot be parsed for this op (invalid canvas JSON beyond the one tolerated missing comma) |
| `not_found` | 404 | 4 | A note named by the op does not exist |
| `lineage_changed` | 409 | 6 | `epoch` given and different from the note's `crdt_epoch` (protocol §12) |
| `forbidden` | 403 | 8 | A required capability is missing (role ∩ token scope ∩ AI ceiling) |
| `mirror_read_only` | 403 | 8 | The book is a one-way mirror |
| `sealed_client_only` | 409 | 8 | Sealed book: plan on the client (§10.7) |
| `needs_confirmation` | 409 | 9 | Destructive or tainted agent write without a confirm token |
| `idempotency_mismatch` | 422 | 2 | Same idempotency key, different request |
| `rate_limited` | 429 | 10 | `Retry-After` set |

The executor never retries with a guessed address. AI and CLI callers MAY re-resolve from `details.fresh` and retry **once**.

## 7. Op semantics

The vectors are normative for exact bytes. This section states the rules they encode.

### 7.1 Notes

- `note.read {lines?}` → `{text, kind, lines, length (UTF-16), hash (FNV-1a of the text), range?, meta?}`. `lines` is 1-based inclusive.
- `note.outline` → headings `{level, text, line}`, tasks `{addr, text, checked, line, depth, meta?}`, links `{target, kind: wiki|md, line}`, callouts `{kind, title, fold, line}`.
- `note.append {text, heading?}` appends a block at the end of the note or of the heading's section (up to the next heading of the same or higher level), separated by one blank line from the previous non-blank line.
- `note.edit {edits: [{old_text, new_text, occurrence?}]}`: each `old_text` must occur; when it occurs more than once, `occurrence` (1-based) is required (`ambiguous` otherwise). Each replacement is trimmed; the set must be disjoint. At most 50. This is the only free-text write; there is no replace-all.
- `note.meta.set {set?, unset?}` (§4.3).
- `note.create {path, text?, meta?}` (multi). `.md` is appended when missing.

### 7.2 Tasks

- `task.toggle {task, checked?}` replaces the checkbox character (one character). Without `checked` it flips.
- `task.add {text, after? | heading?, checked?}`: after a task (after its nested lines, same indentation and marker), at the end of a heading's section, or at the end of the note; a new list is separated from a preceding paragraph by a blank line.
- `task.edit {task, text}` replaces the text after the checkbox (trimmed; keeps `^id`).
- `task.delete {task}` removes the line and its nested lines (destructive).

### 7.3 Cards

Ported from `web-client/src/lib/kanban/kanban-edits.ts` (`planKanban`), with addressing added:
- `card.add {lane, text, index?, checked?}`: at `index` (clamped) or the end of the lane. In an empty lane the card goes after the heading's blank line and after a `**Complete**` flag. Multi-line text becomes continuation lines with the board's indent.
- `card.edit {card, text}`: replaces the card content (first line after the checkbox through the last continuation line), trimmed.
- `card.toggle {card, checked?}`: one-character checkbox edit; a card without a checkbox gets `[x] `.
- `card.move {card, to_lane?, to_index?}`: one delete plus one insert. `to_index` counts positions with the card removed. Moving into a `**Complete**` lane checks the card; moving out of one unchecks it (plus stamps). A move to the slot it already occupies is a no-op.
- `card.delete {card}`; a card on the last line without a line break also takes the preceding break.
- `card.archive {card}`: moves the card under `## Archive` after the `***` divider (Obsidian Kanban), creating `***` + `## Archive` before the settings block when absent.
- `card.setMeta {card, set?, tags?, assignees?}` (§5.4).
- `card.promote {board, card, title?, folder?, key?}` (multi): creates `<folder>/<KEY>-<n> <title>.md` (`folder` defaults to `<project>/notas`, `KEY` from the nearest `project.md`, `n` = the highest existing `<KEY>-<n>` + 1 from the book's paths). The note gets `title`, `status` (the lane), `due` and `assignee` from the tokens, and the card's continuation lines as its body. The card text becomes `[[<KEY>-<n> <title>]]` + its tokens + ` ^id`.

### 7.4 Lanes

- `lane.add {title, index?}`, `lane.rename {lane, title}` (trimmed; a WIP limit follows the rename), `lane.move {lane, to_index}` (one delete plus one insert of the lane block, normalised to end with a blank line), `lane.delete {lane}` (destructive, with its cards).
- `lane.setWip {lane, limit|null}` writes frontmatter `lumi-wip: {<lane>: n}`; the last limit cleared unsets the key. WIP limits warn and never block.

### 7.5 Boards, projects and sprints

- `board.create {path, lanes? = [A fazer, Fazendo, Feito], complete?}` writes the layout of `buildKanban` (`kanban.ts`) with `kanban-plugin: board`.
- `project.create {path, key, name?, owner?, cadence? = 2w, workflow?}` creates `project.md` (`lumi: project`, `key`, `status: active`, `cadence`, `title`, …; body `# <name>`) and `backlog.md` (lanes `Ideias | Pronto | Refinar`).
- `sprint.create {project, start? = today, end?, name?, goal?, capacity?, lanes?}` creates `<project>/sprints/<name>.md`, `name` defaulting to `AAAA-S<ISO week of start>` (two digits), `end` to `start + cadence − 1 day`. Lanes come from `project.md` `workflow:` or default to `A fazer | Fazendo | Revisão | Feito`; the last lane is `**Complete**`. Frontmatter: `lumi: sprint`, `start`, `end`, `status: active`, `goal?`, `capacity?`, `kanban-plugin: board`.
- `sprint.plan {sprint, cards[], backlog?, lane?}` (§4.4) appends the cards to the sprint's first lane (or `lane`).
- `sprint.close {sprint, carry = backlog|next, next?, backlog?}` carries every unchecked card outside `**Complete**` lanes to the first lane of the target, then sets `status: closed`. Closing a closed sprint is a no-op.
- `sprint.status` → per-lane counts and estimate sums, `total_est`, `done_est`, overdue cards (`due < today`, not done), `days_left`, and the **burndown**: for each day `d` in `[start, end]`, `remaining(d) = Σ est` of cards whose `➕` is absent or ≤ `d` and whose `✅` is absent or > `d`; finished cards without `✅` count as done from the start; a missing estimate counts 1.
- `project.list` and `project.status` are multi-note reads over the notes the executor supplies.

### 7.6 Canvas

A canvas commit is the exact port of `web-client/src/lib/canvas/canvas.ts` `commitCanvas` (CRDT protocol §13.1):
1. Parse the current text as JSON, tolerating exactly one kind of corruption: `}` whitespace `{` between two elements of an array, outside strings. Anything else is `unparseable`.
2. Apply the op to the raw objects, keeping every unknown key and the key order (`JSON.parse` semantics: a duplicate key keeps its first position and its last value).
3. Re-serialise in the file's own style (`compact`: Obsidian's one object per line with the detected indent; `pretty`: `JSON.stringify(top, null, indent)`; the trailing newline kept), with numbers and strings formatted exactly like JavaScript's `JSON.stringify`. An empty text uses the compact style with a tab.
4. Emit the multi-hunk line diff (`diffEdits`, Myers with the same tie-breaks, `maxD = 400`, each hunk trimmed). A heal of the tolerated missing comma is written by the next ordinary commit, never by a read.

Op rules:
- `canvas.node.add {type, text|file|url|label…, x?, y?, width?, height?, color?, id?, near?}`: key order `id, type, text | file, subpath | url | label, background, backgroundStyle, x, y, width, height, color`; geometry rounded with `round(v) = floor(v + 0.5)`; defaults 250×60 (text, group) or 400×400 (file, link). Without `x`/`y`: to the right of `near` (`near.x + near.width + 40`, `near.y`), else below the lowest non-group node (`min x`, `max(y + height) + 40`), else `(0, 0)`. Groups are inserted first (bottom of the z order), other nodes last.
- `canvas.node.update {id, set}`: keys keep their position, new keys are appended, `null` removes (geometry and a text node's `text` cannot be removed).
- `canvas.node.remove {ids}` also removes every edge touching them (destructive). `canvas.edge.add {from, to, from_side?, to_side?, to_end?, label?, color?, id?}`: omitted sides face each other (`autoSides` of `canvas-view.ts`); key order `id, fromNode, fromSide, toNode, toSide, toEnd, color, label`. `canvas.edge.remove {ids}`.
- `canvas.group {ids, label?, padding = 20, color?, id?}`: a group node over the bounding box plus padding.
- `canvas.layout {algo, root?, ids?, gap = 40}` changes only `x`/`y` of the targets (the listed ids, else every non-group node):
  - `grid`: `cols = ceil(√n)`, cells of `(max width + gap) × (max height + gap)` from the targets' top-left.
  - `tree`: BFS levels over edges between targets (file order; roots = `root`, then targets without incoming edges, then any unvisited target); level `d` at `x = minX + d·(maxW + 2·gap)`, row `k` at `y = minY + k·(maxH + gap)`.
  - `radial`: the first root stays; level-0 extra roots on a ring of radius `R/2`, level `d` on a ring of radius `d·R` (`R = max(maxW, maxH) + 2·gap`), evenly spaced from angle 0, centred on the root's centre. Implementations MUST use IEEE-754 double `cos`/`sin` and the rounding above.
- `canvas.create {path, nodes?, edges?}` (multi): the empty canvas is the multi-line `EMPTY_CANVAS` of protocol §13.1; nodes without coordinates are placed on a 4-column grid.

### 7.7 Outline (mind map)

Over the nested list of a markdown note (a mind map is a view: `lumi-view: mindmap`):
- `outline.add {text, after? | parent?}`: a sibling after an item's subtree, the last child of `parent` (one indent unit deeper), or a top-level item at the end.
- `outline.indent {item}` adds one indent unit to the item and its subtree (needs a previous sibling); `outline.outdent {item}` removes one (needs indentation). The unit is a tab when any item is tab-indented, else the smallest item indentation (default two spaces).
- `outline.move {item, dir}` swaps the item's subtree with the previous or next sibling's (one insert plus one delete). Moving the first item up, or the last down, is a no-op.

## 8. Conformance vectors

### 8.1 Format (`ops/vectors/vector.schema.json`)

- **Single-note:** `{name, op, args, ctx?, tags?, input, expect: {edits, inverse, output, result?, meta?, meta_inverse?} | {error: {code, has_fresh?}}}`.
- **Multi-note:** `{name, op, args, ctx?, notes?, paths?, expect: {steps, outputs, result} | {error}}`; `outputs` maps each touched note to its text after its step (a create starts from `""`).
- **Concurrency pair:** `{name, kind: "concurrent", input, ctx?, a: {op, args}, b: {op, args}, expect: {a_edits, b_edits, merged, check}}`.

### 8.2 How vectors are made

Each case is written by hand in `go/cmd/genvectors` with its **expected output text**. The generator runs the Go planner and refuses to write anything when the planner's output differs from the hand-written text or when the inverse does not round-trip; only then are the planner's edits, inverse and result recorded. Regenerate with `go -C go run ./cmd/genvectors ../ops/vectors`.

### 8.3 Runner obligations (Go, TS, Swift)

- Single-note: `edits`, `inverse`, `result`, `meta`, `meta_inverse` equal the vector (JSON-equal); applying `edits` to `input` gives `output`; applying `inverse` to `output` gives `input`. Error vectors: the same `code`, and `details.fresh` present when `has_fresh`.
- Multi-note: `steps` and `result` equal; every step's output equals `outputs`; no delete-only step precedes an insert step.
- Concurrency: both ops are planned on `input`; `a_edits`/`b_edits` equal; the edits are applied to **two Yjs docs with clientIDs 1 (A) and 2 (B)** that share `input`, then merged; the merged text equals `merged` and passes `check` (`board` lanes and card texts, `canvas` node and edge ids, or markdown `tasks`). The Go runner uses `MergeConcurrent` (deletions unioned; two inserts at the same gap ordered A then B, which is how Yjs integrates the lower clientID to the left).
- Vectors tagged `hazard` document a known merge hazard (an edit inside a card that a peer moved concurrently survives as an orphan fragment). They pin behaviour; they are not a guarantee of a clean merge.
- Floors (enforced by the Go runner): ≥ 120 vectors, ≥ 10 concurrency pairs, ≥ 5 non-BMP cases, every planner op covered, every vector's args valid against the registry.

### 8.4 Fuzzing

`go test -fuzz` targets in `go/ops/fuzz_test.go`: random board, markdown and canvas texts with random ops MUST yield ascending, disjoint edits on UTF-16 boundaries whose inverse restores the input; `DiffEdits` MUST reproduce its target; the fast path of `DiffRange` MUST equal the exact algorithm. TS (fast-check) and Swift ports SHOULD carry the same properties.

## 9. Budgets

- A planner takes ≤ 1 ms on a 500-card board and ≤ 3 ms on a 1,000-node canvas (M1). `go test -bench` tracks both (`go/ops/bench_test.go`).
- An op touches only bytes it owns: no edit outside the target card, task, lane, node line(s) and the separators next to them.
- Executor: p95 ≤ 15 ms with a warm room, ≤ 60 ms with a cold room load (doc ≤ 1 MB).

## 10. Executor: `POST /api/vaults/:vault/ops`

### 10.1 Request

```json
{
  "idempotency_key": "01JF8Z5V9Q3W8T6Y2N4M7K1H0C",
  "dry_run": false,
  "confirm_token": null,
  "ops": [
    {"op": "card.move", "note": "sprints/2026-S49", "epoch": "e7f1…",
     "args": {"card": {"lane": "A fazer", "h": "3f9a12c0", "i": 2}, "to_lane": "Feito"}},
    {"op": "task.toggle", "note": "inbox", "args": {"task": {"h": "9be1c2d0", "n": 0}, "checked": true}}
  ]
}
```

- `note` is a note id (or a path, resolved to the id); multi-note ops name their notes inside `args` and omit `note`.
- `epoch` (optional per op) is the `crdt_epoch` the caller read; a mismatch fails that op with `lineage_changed`.
- At most 100 ops per request; the body is at most 1 MiB.

### 10.2 Execution

1. Authenticate; the route needs `note.read` on the vault. Validate every op against the registry (`422 invalid_args`, nothing applied).
2. For each op, check its registry `caps` against the caller's effective capabilities = role ∩ `lpk_` token scope ∩ the book's AI ceiling (for `ai:*` origins). Mirrors → `403 mirror_read_only`. Sealed books → `409 sealed_client_only`.
3. Group consecutive ops by note, in request order. **Ops on one note are atomic**: under the room op lock, read the text, plan each op against the text left by the previous one, and apply all edits in **one yrs transaction** (`Room.applyPlanned`, WP 0.7). One failure → nothing applied on that note.
4. **Across notes, ops are not atomic.** They run in request order; multi-note ops run their steps in order (insert before delete). If a later note fails, earlier notes stay applied and the response is `207`.
5. Persist, broadcast (live peers see an ordinary remote update and the remote-edit flash) and schedule the disk mirror exactly like a WS update. Meta patches go through the PATCH meta path.
6. `dry_run: true` plans and validates everything and returns the edits without applying anything.

### 10.3 Response

```json
{
  "changeset_id": "cs_01JF8Z…",
  "results": [
    {"ok": true, "note": "sprints/2026-S49", "result": {"card": {"lane": "Feito", "h": "77ab01de", "i": 3}},
     "crdt_epoch": "e7f1…", "state_vector": "AQLN…"},
    {"ok": false, "note": "inbox", "error": {"code": "stale_address", "message_pt": "A tarefa mudou. Leia de novo.", "details": {"fresh": {…}}}}
  ]
}
```

- `200` when every op succeeded; `207` when some did; the status of the single error when the request failed as a whole (`409`, `403`, `422`, `429`).
- A whole-request error is flat, like every other route of the API: `{"error": "<code>", "message_pt": "…", "details": {…}, "results": […]}` (`results` is empty when the request was refused before running, and holds every op's outcome when it ran and nothing applied). A per-op error inside `results` is the object `{code, message_pt, details}`. Each result also echoes `op`; a multi-note op's result carries `steps: [{note, id, create?, kind?, crdt_epoch, edits?, inverse?, meta?, meta_inverse?}]`. An op of a failed note group that was not itself the failure carries the group's code with `details.aborted_by` = the failing op's index; a multi-note op that failed after some steps carries `details.applied_steps`.
- A replayed response (§10.4) carries the header `Idempotent-Replayed: true`.
- `edits` and `inverse` are included per op only for `dry_run` or when the caller sends `"include_edits": true`.

### 10.4 Idempotency

- `op_requests(user_id, idempotency_key)` is unique and stores `request_sha256` and the response for 24 h.
- Same key and same hash → the stored response is replayed (no second apply). Same key, different hash → `422 idempotency_mismatch`.
- The CLI and MCP mint a ULID per tool call, so retries are free. Generated ids derive from the key (§4.2), so a replay after a lost response gives the same ids.

### 10.5 Origins (server-derived)

| Credential | Origin |
|---|---|
| Web session (cookie-less Bearer from the web app) | `op:web` |
| TUI session (`tokens.yaml`) | `op:tui` |
| Apple session (Keychain) | `op:apple` |
| CLI verbs with a session token of their own (a sign-in that sends `client: "cli"` or nothing) | `op:cli` |
| `lpk_` agent token (`docs/SPEC-AI.md` §2) | `ai:<runtime>`: `ai:mcp`, `ai:mac`, `ai:tui`, `ai:server` (from the token's registered runtime) |
| Changeset revert | `<original origin>:revert` |

A session's client kind is declared once at sign-in: `client` (`web`, `tui`, `apple`, `cli`) in the body of `POST /api/auth/login`, `/register` or `/device-links/redeem`, stored in `sessions.client`; a sign-in that does not say is `cli`. The `lumi` binary is both the TUI and the CLI and keeps one session in `tokens.yaml`, so its sign-ins (`lumi login`, the device-link redeem) declare `tui` and its CLI verbs run as `op:tui`; `op:cli` is what a script that signs in by itself gets. The web sends `web` (login, register) and the Apple app `apple` (login, register, redeem). The origin is **never** read from the request body. A session can never produce `ai:*`; an `lpk_` token can never produce `op:*`. The `/diff` origin allowlist (`clientOriginAllowlist`) is unchanged and stays for `/diff`. `note_yjs_updates.origin_kind` records the origin and `note_yjs_updates.changeset_id` the changeset.

### 10.6 Audit, limits

- Audit action `note.op` with `{ops: ["card.move", …], count, changeset_id, origin}`: names and ids only, never text (LGPD).
- Rate limits: 120 ops/min per user, 600 per vault per minute, 60 writes/min per `lpk_` token; `429` with `Retry-After`.

### 10.7 Sealed and local books

The server cannot plan on ciphertext. For sealed books the executor answers `409 sealed_client_only` and callers plan on the client (web/Mac replica, or the CLI with local keys) with the same planners. Local-only books are planned by the CLI/TUI in-process with `go/ops` and written with flock + atomic rename (inline frontmatter mode).

### 10.8 Reads without Yjs

Headless callers never pull Yjs state. `GET /api/vaults/:vault/notes/:id/outline` (= `note.outline`) and `GET …/structure` (= `board.read` or `canvas.read`, ETag = state-vector hash) are served from the same planners; `POST /ops` with read ops works too.

## 11. Live clients

Live clients (web, Apple) run their own planners (TS, Swift) against `ytext.toString()` and apply the edits in **one** `ydoc.transact` with a tracked local origin (`lumi:op`), so `u` undoes an op as one step and only the user's own ops are undoable (protocol §8). They call the executor only when there is no live session (the reader's task toggle, the hover card, the explorer), which replaces the headless WS session of `editor-boot.ts`.

## 12. Changesets

- Every headless write (executor request, CLI, Siri, reader toggles) creates one changeset: `changesets(id, user_id, vault_id, origin, created_at, expires_at, ops jsonb (names + addresses + notes), inverse jsonb (per note: the inverse edits and meta_inverse))`.
- **Revert:** `POST /api/changesets/:id/revert` re-checks capabilities and applies the stored `inverse` per note, in reverse step order, after checking that the bytes each inverse edit removes are still exactly the bytes the forward edit inserted. Any drift → `409 stale_address` for that note, nothing applied there; the response is `207` when only some notes reverted. A revert is itself a changeset (origin `…:revert`).
- Retention 30 days (§5b), erased with the note and with the user (LGPD). One table powers AI undo, CLI `lumi undo`, `UndoableIntent` and the activity list.

## 13. CLI contract `lumi-cli/1`

### 13.1 Exit codes

| Code | Meaning | From op errors |
|---|---|---|
| 0 | ok | |
| 1 | internal error | anything unexpected |
| 2 | usage | `invalid_args`, `immutable_key`, `wrong_kind`, `unknown_op`, `idempotency_mismatch`, bad flags |
| 3 | auth | no session, expired or revoked token (`401`) |
| 4 | not found | `not_found`, unknown book or note (`404`) |
| 5 | conflict / stale reference | `stale_address`, `ambiguous`, `conflict`, `unparseable` |
| 6 | lineage changed | `lineage_changed` (protocol §12) |
| 7 | offline | the server is unreachable for a bound book (writes are not queued in 3.0) |
| 8 | forbidden | `forbidden`, `mirror_read_only`, `sealed_client_only` without local keys |
| 9 | needs confirmation | `needs_confirmation` (re-run with `--confirm <token>`) |
| 10 | rate limited | `429` |

`207` partial success exits with the code of the first failed op; `--json` shows every result.

### 13.2 `--json` envelope

Every verb takes `--json` and prints exactly one JSON document on stdout; human text goes to stderr.

```json
{"ok": true, "data": {"changeset_id": "cs_…", "results": [ … ]}}
{"ok": false, "error": {"code": "stale_address", "message_pt": "O cartão mudou desde a última leitura.", "details": {"fresh": { … }}}}
```

`code` is the §6 code (or `auth`, `offline`, `usage`, `internal` for CLI-side failures); `message_pt` is pt-BR for people and never parsed; `details` is machine-readable.

### 13.3 Verbs (WP 2.9)

`lumi op <name> --args '{…}' [--book B] [--dry-run] [--json]` runs any registry op; sugar verbs come from `aliases.cli` (`lumi card move`, `lumi task toggle`, `lumi append`, `lumi read`, `lumi outline`, `lumi board`, `lumi search`). Plus `lumi changes <book> [--after N]` and `lumi undo <changeset_id>`. Tokens are read from `tokens.yaml` (0600) or the OS keychain, never from argv.

## 14. Security and LGPD

- The executor is a new write surface: schema validation before planning, a per-op capability check intersected with the token ceiling, the same Origin/CSRF posture as REST, and a fuzzed decoder.
- `lpk_` tokens can never reach members, roles, invites, `vault.manage`, `vault.delete` or the admin API, whatever their scope (hard floor).
- Agent runs that are tainted (they read shared or external content) or that call a `destructive` op get `needs_confirmation`; the confirm token is single-use, valid 120 s, bound to the token and the request hash, and redeemable only after a person approved it from a `web`/`apple`/`tui` session — never by the `lpk_` itself (`docs/SPEC-AI.md` §6.3–§6.4).
- Effective capabilities of an `lpk_` = role ∩ token scope ∩ the book's `ai_policy` ceiling; outside the agent route allowlist everything is `403 agent_forbidden` (`docs/SPEC-AI.md` §3).
- Audit rows, metrics and logs carry op names and ids only, never note text.
- Changesets store removed text (the inverse); they are erased with the note and the user and expire after 30 days.

## 15. Known limitations (follow-ups)

- **Canvas trimming.** `diffEdits` falls back to one prefix/suffix span when the change forms one line hunk, so a node prepended at the top of `nodes` is inserted mid-line (`…{"id":"` + new + `…`). A concurrent deletion of the following node's line can then leave invalid JSON. The behaviour is ported exactly from the web so all clients agree; a line-granular trim for JSON-in-text is a candidate change to protocol §13.1.
- **Edit vs move.** An edit inside a card that a peer moves concurrently survives as an orphan fragment (vector `concurrency/board/hazard-edit-vs-move`). Headless callers see it as a `stale_address` on their next op.
- **TUI migration.** Done (WP 2.2, §16); no golden changed. Canonical differences from the old `tui-client/kanban` are pinned in its tests: a card appended to a lane at the end of a file without a final newline keeps the file unterminated (the break goes before the card); a toggle on a card without a checkbox inserts `[x] `; items without a checkbox are cards. Two `go/ops` gaps found while switching: `cardInsertion` lacks the orphan-indent fix of `kanban-edits.ts` (a card moved into an empty lane whose heading is followed by indented lines absorbs them; TUI test skipped until the planner gains it), and `ParseKanban` panics when a frontmatter-less text ends with a `%% kanban:settings` line (`text[lines[j].end:lines[k].start]` with `k == j`; the TUI and CLI recover, fuzz input kept in `tui-client/kanban/testdata/fuzz`).
- **Canvas planner speed.** The Go canvas commit re-parses and re-serialises the whole file: about 10 ms for a 1,000-node canvas on a loaded M2, above the 3 ms target. A cached parse per room is the next step.

## 16. Status

| Piece | State |
|---|---|
| Registry 1.0.0 + meta-schema | done (`lumi-spec` `ops/`) |
| Vectors (197: 14 concurrency, 9 non-BMP) | done (197 with `board/card.move/into-lane-with-orphan-indent`, lumi-spec `p3/ops-server`) |
| Go planners `go/ops` | done; vectors and fuzz green |
| Server `Doc.ApplyEdits` / `Room.applyPlanned` | done; plus `Doc.ApplyPlannedSeq` / `Hub.ApplyPlannedSeq` (one transaction per note group) and `note_yjs_updates.changeset_id` (server `p3/ops-server`, migration 0013) |
| Server executor, changesets, idempotency | done (server `p3/ops-server`, `server/docs/OPS.md`): `/ops`, revert, `outline`/`structure`, `sessions.client` origins, rate limits. Planners vendored from `lumi-spec` (`internal/specops`, `scripts/sync-spec.sh`). `search` runs in the executor (server `p3/ops-e2e`: a bounded scan of the book on disk with the CLI's local matching rules, `{hits: [{note, path, title, line?, text?}], truncated}`, until the WP 2.8 index). `lpk_` tokens done on `p3/w3-ai-tokens` (WP 3.1, `docs/SPEC-AI.md`): `ai:<runtime>` origin, role ∩ scope ∩ `ai_policy`, 60 writes/min per token, `needs_confirmation` with human-only approval, changesets carry the token and run, `ai.changeset` feed. Open: sealed books (hook only) |
| TS `lib/ops` (WP 2.4) | done (`lumi-web`): the port of `go/ops` (same addressing, UTF-16 offsets, inverse, multi-note steps, both frontmatter modes, §6 codes with the executor's `message_pt`; canvas JSON keeps insertion key order like Go). Registry embedded as `registry.gen.ts` by `scripts/gen-ops-registry.mjs` (drift test). All 197 vectors pass (concurrency pairs merged through two real Yjs docs, clientIDs 1 and 2), plus fast-check properties (§8.4). Lazy chunks (`markdown-ops` 11.6 KB gz, `run` 11.9 KB gz); shell +1.1 KB gz. Live (§11): Kanban (`planKanban` is an adapter to `card.*`/`lane.*`, cards pinned to their live offset), canvas commits (`canvas.node.*`/`canvas.edge.*` planned op after op, one `LiveText.applySeq` transaction) and Live Preview / split preview task toggles apply in one transaction with origin `lumi:op` (tracked by the session's UndoManager). Headless: the reader's task toggle (no live session) calls `POST /ops` (ULID key per action, retried with the same key; flat envelope; 207) and offers "Desfazer" via `POST /api/changesets/:id/revert`. Open: `patchEdge` stays on `commitCanvas` (no `canvas.edge.update` in `lumi-ops/1`); live boards plan without the note's frontmatter (no sprint stamps / WIP follow-rename from the web view; the executor does both); quoted tasks, servers without `/ops` and offline books keep the headless WS toggle; the hover card and explorer have no structured edit actions yet. |
| Swift `LumiKit/Ops` (WP 2.4) | done (`lumi-apple`): `LumiKit/Ops` ports `go/ops` line by line (byte offsets with Go string semantics, UTF-16 at the wire, ordered JSON with JS semantics, Go RE2 patterns translated to ICU, §6 codes with `message_pt`). Registry embedded byte for byte (`OpsRegistryData.swift`, `make ops-registry`, drift test). All 197 vectors pass (concurrency pairs merged through real Yjs replicas, 9 non-BMP) plus seeded §8.4 property runs. Live (§11): tracked origin `lumi:op` in `LumiCRDT` / `CollaborativeDocument.applyOp`; board ops, canvas writes and task toggles (Reading, split preview, Live Preview, pane readers) plan locally and apply as one transaction and one undo step. Headless: `OpsExecutorClient` (ULID key per action, retried with the same key, flat envelope, 207, revert) for reader task toggles without a live session, with a "Desfazer" toast. Open: edge label/colour (no registry op), external-mode meta patches and sprint stamps from the board view, hover card / explorer / App Intents (no surface yet). |
| TUI on `go/ops` (WP 2.2) | done on `lumi-tui` `p3/ops-cli`: `kanban/` is a view adapter over `ops.ParseKanban` + card/lane planners (content addresses); the reader's task toggle plans `task.toggle`; `canvas.EmptyJSON = ops.EmptyCanvas`. Depends on `github.com/ViniZap4/lumi-spec/go` by pseudo-version (cgo-free; `CGO_ENABLED=0` cross builds unchanged). No golden changed. |
| CLI `lumi-cli/1` (WP 2.9) | done on `lumi-tui` `p3/ops-cli`: `lumi op` for every op, `aliases.cli` sugar verbs, `lumi op --list` / `lumi help op` from the embedded registry (drift test against `spec/ops/registry.json`), schema validation before the network, §13.1 exit codes, §13.2 envelope, `lumi changes`, `lumi undo`. Bound books → `POST /ops` (ULID key per call, retried on transport/502–504); local books planned in-process (inline frontmatter, lock + atomic rename, local `lcs_…` changesets with the §12 drift check). Reads go through `POST /ops` read ops, not the `outline`/`structure` GETs. Tested against an httptest §10 emulator and end to end against the server executor (`lumi-server` `scripts/e2e-ops.sh`, `make e2e-ops`: 59 checks, a live WS peer included). The e2e run (`p3/ops-e2e` in server, TUI, web, Apple) fixed: the CLI dropped the flat envelope's `message_pt`; route-guard codes (`403 capability_missing`) exited 1 instead of 8 (now mapped by status, server code in `details.server_code`); multi-note args (`board`, `sprint`, `backlog`, `next`) are resolved to full `….md` paths before sending; every client declares its `client` kind at sign-in. |
