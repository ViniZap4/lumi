# Phase 3 research 08: platform engineering (Go server, TUI/CLI, Svelte web)

Team: Platform Engineering (senior Go + Svelte 5). Status: discovery, 2026-11-26. No code or existing file changed.
Reads with: 04 (AI harness), 05 (language), 06 (structured work), 01 (design). Where this report disagrees with them, it says so and why.

TL;DR. Phase 3 lives or dies on one seam: a **typed operations layer** (`card.move`, `task.toggle`, `note.append`…) that compiles intents into minimal ranged edits. Recommendation:
1. **One spec, three implementations, one executor per place.** The spec is JSON Schema plus conformance vectors in a new nested submodule, `lumi-spec`. There are three planner implementations: Go (shared by server **and** TUI, one cgo-free package), TS (web) and Swift (Apple). Live clients plan locally against their Y.Doc, with zero round trips and offline support. Headless callers (CLI, MCP, AI, Siri when there is no live doc, reader toggles) call a new server executor, `POST /api/vaults/:vault/ops`. It plans under the room lock against the authoritative text and applies **one yrs transaction**. The WS protocol is unchanged.
2. **Search and backlinks go in Postgres** (FTS + `pg_trgm` + `unaccent`) for non-sealed books, fed by the existing CRDT→FS mirror hook. Sealed and local books get a client index. Embeddings come later and are opt-in.
3. **The TUI binary is the Claude Code host**: `lumi <verb> --json` plus `lumi mcp` (stdio), reusing `tokens.yaml` and the REST path.
4. **Pay seven debts first.** The biggest are: the server has no ranged-edit primitive, migration numbering is broken by design for "reserved blocks", and `VaultHomeView.svelte` is 3,435 lines.

---

## (a) Current state, with evidence

### A1. Server write paths (what an op executor can build on)

| Fact | Evidence |
|---|---|
| The only text-level CRDT writes are **whole-text in, diff out**: `Doc.ApplyTextDiff(newText)` runs Myers over lines, trims hunks, applies right-to-left in one write txn | `server/internal/crdt/crdt.go:397-466`, `diff.go:23-101` |
| A 3-way merge for opaque editors restores the base doc, diffs it, and emits only the delta | `server/internal/crdt/threeway.go:28-60` |
| Hub entry points are `ApplyUpdate`, `ApplyText` (LWW where unseen) and `View`. There is **no "plan against current text under the lock, then apply ranges" primitive** | `server/internal/wsync/hub.go:598-634` |
| yrs runs with `Y_OFFSET_UTF16`. Go planners (TUI) use **byte** offsets | `crdt.go:86-91`; `tui-client/kanban/kanban.go:51-54` |
| REST routes for notes are list/create/get/content/patch/delete/snapshot/state-vector/diff/changes, each guarded by `capguard.RequireCapability` at route level | `server/internal/notes/notes.go:1138-1186` |
| Origins are a hard-coded allowlist of client strings (`tui-diff, apple-diff, web, web-diff, tui, apple`) | `notes.go:1584-1606` |
| The audit action `note.edit` carries `{note_id, path, source, bytes}`. There is no op vocabulary and no idempotency anywhere in the server (grep `idempot` → none in handlers) | `notes.go:1029-1036`; `server/internal/domain/types.go:178-223` |
| **Frontmatter is outside the CRDT.** Y.Text is the body. The mirror rewrites `updated_at` and preserves the other keys. PATCH accepts only `Title, Body, Path, Tags, Publish` | `notes.go:1064-1091`, `notes.go:314-327` |
| CRDT→FS mirror: debounced 500 ms for live edits, synchronous for REST (the natural hook for indexing) | `hub.go:36`, `notes.go:1064` |
| Sessions have no scope column. `lpa_` is admin-only | `server/migrations/0001_init.up.sql:16-22` |
| Capabilities are 12 dotted caps + wildcards. Nothing for AI or tokens | `server/internal/domain/capability.go:13-34` |
| Size: `notes.go` 1,774 lines, `hub.go` 985, `relay.go` 1,354. Server tests: 82 `_test.go` files | `wc -l` |

### A2. Search and index

- The `notes` table holds only `id, path, title, timestamps` (`0001_init.up.sql:78-88`). `SPEC.md:532` mentions a `body_cache` trigram placeholder that **does not exist** in any migration.
- **The web has no cross-note full-text search.** The only `search` import is CodeMirror's in-buffer search (`web-client/src/components/NoteEditor.svelte:82`).
- **TUI search walks the whole vault from disk on every keystroke** (`filepath.Walk` + `ReadNote` + `strings.Contains`, `tui-client/ui/commands.go:114-150`). It is O(notes × bytes) per character.
- Postgres is `16-alpine` (`docker-compose.yml:17`, `deploy/compose.prod.yaml:52`). The official image includes contrib (`pg_trgm`, `unaccent`) but **not pgvector**.

### A3. Structured planners: three implementations today, none on the server

| Client | Planner | Evidence |
|---|---|---|
| Web | `planKanban(board, op) → TextEdit[]`, `diffEdits`, `editCost`, canvas parse/heal | `web-client/src/lib/kanban/kanban-edits.ts:113`, `kanban.ts` (388), `text-diff.ts:28-145`, `canvas/canvas.ts` (360) |
| TUI | `Toggle/SetText/Delete/Insert/Move/AddColumn → []Edit` (bytes) | `tui-client/kanban/kanban.go` (310), `canvas/canvas.go` (298) |
| Apple | `RangedEdits.swift`, `Kanban/`, `Canvas/` | `apple-client/Sources/LumiKit/Structured/` |
| Server | none (validation only, `notes/canvas_test.go`) | — |

Shared fixtures exist but are **copied per repo**. `bookstatus.cases.json` is byte-identical in web, Apple and TUI today (md5 `332014f5…`), but no check enforces that. Kanban and canvas fixtures exist in web (`src/test/fixtures/{kanban,canvas}`) and Apple (`Tests/Fixtures/{kanban,canvas}`) only.

**The cost of having no executor.** Toggling a task from the reader **opens a full live session**: it mints a ticket, joins the WS, polls every 80 ms for up to 8 s until SyncStep2, applies one character, polls until the change is sent, and tears down (`web-client/src/lib/editor-boot.ts:177-219`). That is ~3 RTTs + a Yjs load to flip one byte, for every headless edit. An AI or CLI caller would need the same, or the TUI's 3-way path. The 3-way path cannot detect that "the card moved".

### A4. TUI as a CLI

- Verbs: `login, accounts, books|livros, vaults, vault, open` (`tui-client/main.go:48-66`). **No `--json` output anywhere** (grep). No exit-code contract.
- REST push with base + 3-way already exists (`account/push.go:93 PushEdit`, `feed/push.go`, `feed/base.go`). The local book copy lives on disk, so reads are free.
- The binary is 20 MB, built with `CGO_ENABLED=0`, `go 1.24` (`tui-client/go.mod:3`). The server is `go 1.25` (`server/go.mod:3`), and the two module paths are unrelated (`github.com/vinizap/lumi/tui-client` vs `github.com/ViniZap4/lumi-server`).
- Tests: 72 `_test.go` files. Goldens are in `ui/testdata/golden`.

### A5. Web client

| Metric | Value | Evidence |
|---|---|---|
| Entry chunk | **623 KB raw / 206 KB gz** (marked + DOMPurify + whole shell). Yjs/CodeMirror are already lazy. | `dist/assets/index-BEBse_D9.js` (build of 2026-11-24) |
| Global CSS | **154 KB raw / 28 KB gz** | `dist/assets/index-DAyTKVRz.css` |
| Largest lazy | mermaid `elk` 1.5 MB, `mermaid-render` 641 KB, cytoscape 450 KB, katex 262 KB | `dist/assets` |
| God component | `VaultHomeView.svelte` **3,435 lines, 72 imports, ~97 rune sites, 20 `$effect`s** | `wc`, grep |
| Other giants | `VaultSettingsModal` 1,916, `FloatingExplorer` 1,382, `CanvasView` 1,317, `KanbanBoard` 1,034, `SettingsView` 981 | `wc` |
| Code size | 17.4k lines of `.svelte`, 21.8k lines of non-test `.ts`, 95 test files | `wc` |
| State | Runes only (no `svelte/store`). Module singletons (`books.svelte.ts`, `uistate.svelte.ts`) | grep |
| Dead weight | `lib/legacy-session.ts` says "Remove one release after wave 2" and is still imported by `accounts.svelte.ts` | `legacy-session.ts:1` |
| Perf harness | headless Chromium p95 frame scripts + mock server | `web-client/scripts/perf/*.mjs` |

### A6. Migrations

The latest is `0012_publish`. Sealed books plan `0013_user_keys` and `0014_sealed_books` (`docs/SPEC-ESPELHO-SELADO.md` §B16, which already says "renumber again if another migration lands first"). The server uses **golang-migrate** (`server/cmd/lumi-server/main.go:30-32`). It stores **a single current version**, and `up` applies only versions greater than it. So **a migration added later with a lower number is silently skipped** on every database that has already migrated past it. Report 04's proposal ("reserve 0013–0019, AI starts at 0020") would break prod the day sealed books land. See Q1.

---

## (b) Proposals, ranked by impact / effort

| # | Proposal | Impact | Effort | Blocks |
|---|---|---|---|---|
| P0 | Pay the debts D1–D7 (below) | high | M | everything |
| P1 | `lumi-spec`: op registry (JSON Schema) + vectors, nested submodule in every repo | high | M | P2–P6 |
| P2 | Go reference planners `lumi-spec/go/ops` (cgo-free, zero deps); TUI and server import them | high | M | P3, P5 |
| P3 | Server executor `POST /api/vaults/:vault/ops` + idempotency + changesets + audit (migration A) | high | M | P5, P6, AI R4 |
| P4 | Web `lib/ops` registry; rewire Kanban, canvas, reader toggle, palette and ex commands onto it | high | M | redesign |
| P5 | CLI verbs `--json` + `lumi mcp` (stdio) in the TUI binary | high | M | Claude Code |
| P6 | Search + backlinks + derived index in Postgres (migration B); TUI and web consume it | high | M | AI `ask`, palette, queries |
| P7 | Scoped agent tokens `lpk_` + capability intersection in `capguard` (migration C) | high | S-M | remote MCP, server agent |
| P8 | Web shell v3: decompose the god view, controllers as `.svelte.ts` classes, chunk budgets, a strangler flag | high | L | design team's work |
| P9 | Programmable blocks runtime host (block registry, sandboxed evaluator slot) | medium | M | 05's language |
| P10 | Embeddings (opt-in pgvector, or on-device) | low-med | M | after P6 |

### P0. Debts that must be paid first

- **D1 Server ranged-edit primitive.** Add `crdt.Doc.ApplyEdits(edits []Edit, origin string) ([]byte, error)`. It is a near-copy of the loop in `ApplyTextDiff` (`crdt.go:437-449`) with a byte→UTF-16 conversion at the boundary (`utf16Len` exists). Add `Room.applyPlanned(plan func(text string) (Plan, error), opts)`, which reads the text, plans and applies under the room op lock in one yrs txn, then persists, broadcasts and mirrors like `applyUpdate`. About 150 lines + tests, including a non-BMP vector (emoji in a card).
- **D2 Migration numbering policy.** Number by merge order and never reserve gaps. Add a CI check that fails when a new migration number is ≤ the max on `main`. Sealed books renumber at merge time (their spec already allows it).
- **D3 Single source for vectors.** Create the new repo `ViniZap4/lumi-spec` and add it as a nested submodule at `spec/` in server, tui, web and apple, the same pattern as `server/third_party/y-crdt`. Move the `bookstatus`, kanban and canvas fixtures into it. Client test runners read `spec/vectors/**` directly, and the copies are deleted.
- **D4 Decompose `VaultHomeView.svelte`** before the redesign touches it (see P8). The 95 existing test files are the safety net. Target: no `.svelte` file over 600 lines and no component with more than 6 `$effect`s.
- **D5 Frontmatter field patch.** Sprints, projects, `type:` and 05's fields need arbitrary keys. Add `PATCH .../notes/:id` with `{"meta":{"set":{},"unset":[]}}`. Keys are LWW, `id` and `created_at` are immutable, values are scalars or string lists, at most 64 keys and 4 KB in total. It is also exposed as op `note.meta.set`. It stays outside the CRDT, which is the existing design. Don't move frontmatter into Y.Text in Phase 3: that changes the mirror, federation `noteMeta2` and every client.
- **D6 CLI output contract.** Add `--json` to every verb and stable exit codes: 0 ok, 2 usage, 3 auth, 4 not_found, 5 conflict/stale, 6 offline, 7 forbidden, 8 rate_limited. Today, scripts and Claude Code would have to scrape pt-BR prose.
- **D7 Remove the legacy code.** `legacy-session.ts` (its removal date has passed). The reader's headless-session toggle is replaced by P3. Audit `VaultsView.svelte` (525 lines, still mounted from `App.svelte`) against the "floating explorer only" decision. Delete the duplicated chrome once 01 lands. Rule: every Phase 3 PR that adds UI deletes at least the same amount of legacy UI until the entry chunk budget is met.

### P1. `lumi-spec`: the op contract

```
lumi-spec/
  ops/v1/<name>.schema.json     # args, result, required cap, destructive, idempotent, kinds
  vectors/ops/<name>/*.json     # {input_text, op, args, expect:{text, edits_utf16, edit_cost, result} | error}
  vectors/ops/concurrency/*.json# two ops, one base, merged via Yjs → expected parse invariants
  vectors/{bookstatus,kanban,canvas,index,search-query}/...
  go/ops/                       # reference planners, go.mod (go 1.24, zero deps)
```

- **One planner shape everywhere.** It is pure and deterministic: `plan(text, args) → {edits[], inverse[], result}`. The `inverse` edits allow revert without yrs undo state (server rooms evict, and yrs GC drops deleted content). Edits are ascending and disjoint. Offsets in vectors are **UTF-16** (the yrs and JS unit). The Go planner works in bytes and converts once.
- **Addressing.** Report 06 already specifies it: `{lane, card:{h:fnv1a8, i}}`, canvas `id`, `task_ref = line/hash`. Platform adds one rule: the 04 (`sha1-8`) and 06 (`FNV-1a-8`) hash proposals must converge. **Pick FNV-1a 32-bit hex.** It is cheaper, needs no crypto import in the planners, and collisions are resolved by the `i` hint.
- **Registry metadata** consumed by every runtime:
  ```json
  {"name":"card.move","version":1,"cap":"note.edit","destructive":false,
   "kinds":["board"],"idempotent":true,"args":{"$ref":"#/defs/cardMove"}}
  ```
  The MCP tool list, the palette/ex commands, CLI `--help` and server validation are **generated from this registry**. Nobody hand-writes a tool list. That keeps the 34 ops in 06 and the ~30 tools in 04 as one surface: 04's `lumi_board_move_card` becomes a thin MCP alias of `card.move`.
- **Size target at MVP:** 34 ops and ≥ 120 vectors (06's number), including ≥ 10 concurrency pairs and ≥ 5 non-BMP cases.

### P2. Where the code lives (the core decision)

| Option | Offline | Typing-path latency | Parity | Verdict |
|---|---|---|---|---|
| Server-only executor | breaks offline edits | +1 RTT per key action | perfect | rejected: violates local-first |
| Client-only (CLI uses local plan + 3-way `/diff`) | yes | 0 | vectors | rejected for headless use: a 3-way merge of a card move against a concurrently edited card leaves fragments, and there is no stale detection, no op-level audit and no idempotency |
| Rust `lumi-core` everywhere (05) | yes | 0 | by construction | not for ops. Ops are ~1.5k lines of string surgery. Making them depend on a WASM toolchain, wazero in a 20 MB CGO-free TUI, and a staticlib in Apple delays the most important WP by a quarter. Revisit only for 05's query evaluator, where numeric and collation parity really are hard. |
| **Spec + Go (server+TUI) + TS + Swift, server executor for headless** | yes | 0 for live | vectors (3 impls, down from 4) | **recommended** |

The Go package lives in `lumi-spec/go/ops`, not `server/pkg`. Importing the server module from the TUI would drag Fiber/pgx into the TUI's `go.sum` and force go 1.25. The TUI moves to go 1.25 anyway, to stay on one toolchain. Port `tui-client/kanban` and `canvas` there, and the TUI deletes its copies.

### P3. Server executor

`POST /api/vaults/:vault/ops`:
```json
{"idempotency_key":"01JF…(ULID)","dry_run":false,
 "ops":[{"op":"card.move","note":"sprint-12","epoch":"e7…",
         "args":{"card":{"lane":"A fazer","h":"3f9a12c0","i":2},"to_lane":"Feito","to_index":0}}]}
```
Response 200: `{"results":[{"ok":true,"result":{…},"state_vector":"…","crdt_epoch":"…"}],"changeset_id":"…"}`.

- **Atomicity.** All ops on one note run in **one** yrs txn under the room lock. Across notes, ops run in request order and are not atomic. Planners order cross-note ops as insert-before-delete, so a crash duplicates and never loses data (06 P4). A partial failure returns `207` with per-op results.
- **Errors.** `409 stale_address` (body includes a fresh read), `409 ambiguous`, `409 lineage_changed` (epoch mismatch), `409 sealed_client_only`, `403 mirror_read_only`, `422 invalid_op` (schema), `429`.
- **Capabilities.** The route needs `note.read`. Each op is then checked against its registry `cap` through the existing resolver, intersected with the token ceiling (P7). The executor reuses `notes.Service.isMirror` (`notes.go:112`).
- **Idempotency.** `op_requests(user_id, key)` is unique. It stores `request_sha256` and the response for 24 h. Same key with the same hash → replay the stored response. Same key with a different hash → `422 idempotency_mismatch`. The CLI and MCP mint a ULID per tool call, so retries are free.
- **Origin and attribution.** Origins are derived server-side from the credential, never from the body: `op:web`, `op:tui`, `op:apple`, `op:cli`, `ai:<runtime>`. `note_yjs_updates.changeset_id` is stamped. `clientOriginAllowlist` stays for `/diff`.
- **Changesets.** `changesets(id, user_id, vault_id, origin, created_at, ops jsonb (names+addresses), inverse jsonb, expires_at)`. This generalizes 04's `ai_changesets` to every headless op. One table serves AI undo, CLI undo and the activity feed. `POST /api/changesets/:id/revert` applies `inverse` through the same address checks, so it fails cleanly if the content drifted. Retention defaults to 30 days (Q4). Erasure follows the note and the user (LGPD).
- **Audit.** Action `note.op`, payload `{ops:["card.move"], count, changeset_id, origin}`. It never includes text.
- **Rate limits.** 120 ops/min/user, 600 per vault per minute, and a smaller limit for `ai:*` origins.
- **Reads** use cheap GETs, so CLI, MCP and AI never pull a Yjs state: `GET /notes/:id/outline` returns headings, tasks with refs, links and callouts. `GET /notes/:id/structure` returns a board or canvas with addresses. Both are served from the planner parsers.
- **Budgets.** p95 ≤ 15 ms with a warm room. With a cold room load (doc ≤ 1 MB) p95 is ≤ 60 ms. The planner takes ≤ 1 ms at 500 cards. Live peers see a normal remote update, so the remote-edit flash fires and no new WS frame type is needed.
- **Federation.** No change. An op on a follower is just a CRDT update relayed home, and home's per-link capability ceiling still applies. Mirrors reject it.

### P4. Web: one ops registry, used by keys, mouse, palette, ex and AI panel

- `web-client/src/lib/ops/`: `registry.ts` (generated types from `spec/ops/v1`), `planners/*.ts` (move `kanban-edits.ts` and the canvas commit code here), and `run.ts`.
  - `run(op, args, ctx)` plans against `session.ytext.toString()` and applies `edits` in one `ydoc.transact(…, ORIGIN_LOCAL_OP)`. It records `inverse` for "desfazer" toasts and returns the result.
  - When there is no live session (reader, hover card, explorer), it calls `POST /ops`. That replaces `toggleTaskHeadless`.
- **Vim integration.** `.` repeats the last op. Counts multiply (`3J`). Ex commands (`:card move Feito`) are generated from the registry. Undo stays local-origin-only. Op transactions use a tracked local origin, so `u` reverts a card move as one step.
- **Budget.** Local op ≤ 4 ms main thread at 500 cards, including re-parse. Parse results are kept in `$state.raw` and updated incrementally.

### P5. TUI binary as the Claude Code host

```
lumi read  <book>/<note> [--lines 10:40] [--json]
lumi search "<q>" [--book b|*] [--json]          # server FTS for bound books, local index for local books
lumi outline|backlinks|tasks|board <book>/<note> --json
lumi op <name> --args '{…}' [--dry-run] [--json]  # generic, registry-validated
lumi task toggle <book>/<note> <task_ref> | lumi card move … | lumi append …   # sugar over `op`
lumi changes <book> [--after N] --json ; lumi undo <changeset_id>
lumi mcp                                          # stdio MCP server, same executor
```
- **Executor routing.** A bound book goes to the server `/ops`. A local-only book is planned in-process with `lumi-spec/go/ops`, then written with flock + atomic rename (the TUI already has `account/lock_unix.go` and an atomic `fileio.go`). An offline bound book exits 6, with no queue in 3.0 (Q5).
- **MCP.** Use the official Go SDK (`github.com/modelcontextprotocol/go-sdk`, cgo-free). Tools and prompts are generated from the registry, with MCP `destructiveHint` set from `destructive`. Dispatch happens in `main.go` **before** any Bubbletea or theme init. Budgets: start ≤ 50 ms, read tool ≤ 80 ms on a local book and ≤ 250 ms bound, binary growth ≤ 3 MB. Setup is `claude mcp add lumi -- lumi mcp`. Credentials come from the existing `tokens.yaml` (0600), so lumi never sees an Anthropic key (04 R1).
- **TUI search** moves to the same index (P6). That removes the per-keystroke FS walk. Target: ≤ 20 ms per keystroke at 5k notes.

### P6. Search, backlinks, derived index

**Decision: server-side Postgres for non-sealed bound books, client-side for sealed and local books, one extraction spec with vectors.**

- **Migration B:**
  ```sql
  CREATE EXTENSION IF NOT EXISTS pg_trgm; CREATE EXTENSION IF NOT EXISTS unaccent;
  CREATE TABLE note_search (vault_id uuid, note_id text, title text, body text,
    tsv tsvector, tags text[], kind text, change_seq bigint, PRIMARY KEY (vault_id, note_id));
  CREATE INDEX ON note_search USING gin (tsv); CREATE INDEX ON note_search USING gin (title gin_trgm_ops);
  CREATE TABLE note_links (vault_id uuid, src text, dst text, dst_raw text, line int);
  CREATE INDEX ON note_links (vault_id, dst);
  ```
  Use the `simple` config + `unaccent` (pt-BR and English mixed; no stemming surprises), weighted title A, headings B, body C.
- **Feeding it.** An async indexer goroutine is fed from `WriteBodyFromCRDT` (`notes.go:1064`), fswatch, create, delete and federation apply. It coalesces per note (≤ 1 per 2 s, the same pattern as `BumpContent`). It does not run on the typing path.
- **Lifecycle.** A missing row triggers a backfill job on boot (`lumi-server index rebuild [vault]`). `body` is the plaintext the server already holds as Yjs state and files, so it adds no new data class. It is dropped with the note and excluded for sealed vaults by construction.
- **API.**
  - `GET /api/search?q=&vault=&limit=20` (cross-vault, filtered by `note.read` membership).
  - `GET /api/vaults/:v/notes/:id/backlinks`.
  - `GET /api/vaults/:v/index?after=N`, which serves 05's derived index driven by the `/changes` seq.
- **Budgets at 10k notes per vault.** Search p95 ≤ 30 ms. Index lag ≤ 2 s after the last edit. Rebuild ≤ 60 s.
- **Client index** for sealed and local books: a Web Worker + IndexedDB `lumi-index` on the web. The TUI uses `<UserCacheDir>/lumi/books/<id>.index` in a gob or bbolt-free format (plain files, no new dep). It is wiped with the replicas (LGPD), and the same query grammar is covered by vectors.
- **Embeddings (P10)** are deferred. If adopted, they are opt-in through `LUMI_EMBEDDINGS=pgvector` with an image swap, or on-device on the Mac. They never apply to sealed books.

### P7. Scoped agent tokens

- **Migration C:** `agent_tokens(id, user_id, hash, prefix 'lpk_', vaults uuid[], caps text[], expires_at, last_used_at, revoked_at)`.
- **`capguard` change.** Effective caps = role caps ∩ token caps. That is one function in `capguard.go` plus resolver plumbing. Mint and revoke through `POST /api/agent-tokens` with a session only (never an `lpk_`), and list them in settings ("Tokens de agente").
- **Use.** This is required before the remote MCP and the server agent (04 P7/P8). Local `lumi mcp` can ship first on the user's session, because the agent there runs under the user's own OS account.

### P8. Web architecture for the redesign

- **Shell.**
  - `App.svelte` is the auth gate and mounts `Shell.svelte` (≤ 200 lines).
  - The shell holds `BookWorkspace.svelte`, which handles layout only (≤ 400 lines) and composes `PaneTree`, `FloatingExplorer`, `CommandLayer` (palette + legend + hints + ex) and `Presence`.
  - Logic moves out of components into controller classes in `.svelte.ts`: `WorkspaceController` (panes, active note, restore), `CommandBus` (keys/palette/ex → ops or navigation), `SyncController`, `ChromeState` (rest/wake per 01), `OpsRunner`.
  - Per-workspace controllers are provided with typed `setContext` keys. Only app-global state (accounts, books, theme) stays a module singleton.
- **Rune rules (a lint checklist in review):**
  - `$derived` for anything computable; `$effect` only for real side effects (DOM, network, timers).
  - `$state.raw` for parsed boards, canvases, note lists and search results (no deep proxies over 10k objects).
  - Keyed `{#each}`, and virtualization above 200 rows.
  - No `$effect` that writes `$state` it reads.
  - The 20 effects in `VaultHomeView` get audited against these rules during D4.
- **Chunks and budgets (CI-enforced with a size script):**

  | Chunk | Today | Budget |
  |---|---|---|
  | entry JS | 206 KB gz | **≤ 140 KB gz** (3.0), ≤ 110 KB (3.1) |
  | global CSS | 28 KB gz | ≤ 18 KB gz (01's chrome cut + per-component CSS) |
  | editor (CM + vim + Yjs) | lazy | ≤ 180 KB gz, preloaded on explorer hover |
  | structured views (board, canvas, mind map, drawing) | lazy | ≤ 40 KB gz each |
  | AI panel | n/a | ≤ 40 KB gz, never loaded when AI is off |
  | search/index worker | n/a | ≤ 30 KB gz |

  Interaction budgets: keypress→paint p95 ≤ 16 ms, local op ≤ 4 ms, cold load to an interactive explorer ≤ 1.2 s at 4× CPU throttle with a mock API.
- **Gates.** The existing `scripts/perf/*.mjs` p95 frame harness becomes required in CI, failing on any long task > 50 ms during scripted typing, pan and filter (06 P3).
- **Migration path.** Strangler, not big-bang (Q6). The v3 shell sits behind `?shell=v3`, then a setting, then becomes the default, then v2 is deleted, within two releases. Keyboard parity tests (`shell-keymap.test.ts`, `modals.keyboard.test.ts`) run against both shells.

### P9. Programmable blocks: the platform slot, not the language

Whatever 05 lands on, the platform provides:
- a **block registry** (`lumi` fence → renderer component, lazy);
- an evaluator slot, which runs in a Worker on the web, in-process on Mac and TUI, and **never** on the server for sealed books;
- actions that are **only** registry ops (05 P9 buttons → `OpsRunner`, clicker's capabilities, preview sheet);
- inputs from the derived index (P6).

Budget: a block evaluates in ≤ 8 ms p95 and renders in ≤ 1 frame below 200 rows. There are no observer-triggered writes (05's CRDT-duplication trap): the platform enforces that block code has no write API except user-initiated ops.

---

## (c) Contract and spec deltas

1. **New repo `lumi-spec`**, a nested submodule at `spec/` in server, tui, web and apple: `ops/v1/*.schema.json`, `vectors/**`, `go/ops`. The umbrella CLAUDE.md submodule table gains one row.
2. **`docs/CRDT-CLIENT-PROTOCOL.md` new §14 "Operations".**
   - §14.1 Planner contract (pure; UTF-16 edits; inverse; disjoint and ascending).
   - §14.2 Addressing (FNV-1a hash + index hint; `^block-id` persistent).
   - §14.3 Live clients plan locally in one transaction with a local tracked origin.
   - §14.4 Headless callers MUST use `/ops`, not `/diff`, for structured edits.
   - §14.5 Sealed books are client-only.
   - §14.6 Conformance vectors are required in all three implementations.
3. **`SPEC.md` API surface.**
   - `POST /api/vaults/:vault/ops`, `GET .../notes/:id/{outline,structure,backlinks}`, `GET /api/search`, `GET /api/vaults/:v/index?after=N`, `POST /api/changesets/:id/revert`, `POST|GET|DELETE /api/agent-tokens`.
   - PATCH notes gains `meta.set/unset`.
   - Replace the stale `body_cache` paragraph (`SPEC.md:532`).
4. **Capabilities.** No new note caps: ops map to existing ones. Add `ai.use` (per vault, seed: Admin/Editor yes, Viewer no) to gate in-app AI on shared books, owned by 04/LGPD. Token ceilings use the same vocabulary.
5. **Origins.** Document the server-derived origins `op:*` and `ai:*`. `note_yjs_updates.origin_kind` gains them. They are never accepted from a request body.
6. **Audit.** Add `note.op`, `changeset.revert`, `agent_token.create|revoke`, `note.meta_update`.
7. **Migrations (ship order; see Q1).** A = `op_requests` + `changesets` + `note_yjs_updates.changeset_id`. B = `note_search` + `note_links` + extensions. C = `agent_tokens`. Sealed `user_keys` / `sealed_books` take the next free numbers when they merge. If Phase 3 merges first, that is likely A=0013, B=0014, C=0015, sealed 0016–0017. Update SPEC-ESPELHO-SELADO §B16 then.
8. **CLI contract `lumi-cli/1`.** `--json` envelope `{ok, data|error:{code,message_pt,details}}`, exit codes per D6, in `docs/SPEC-PARTE2.md` §CLI.
9. **SPEC-PARTE2 keymap.** Ex commands and `.` repeat over ops, the same on web, Mac and TUI (06's grammar table).
10. **CLAUDE.md.** Add the migration policy (ship order, no gaps, CI check), `lumi-spec`, the web chunk budgets and the rune rules.

---

## (d) Risks

| Risk | Likelihood | Mitigation |
|---|---|---|
| Three planner implementations drift | med | vectors are the gate in every CI. Registry-generated types. Each op lands in all three in the same release, or is flagged `experimental` and hidden |
| Byte vs UTF-16 offset bugs corrupt text near emoji or accents | high without tests | vectors assert `edits_utf16`. One conversion function in Go, fuzzed (`go test -fuzz`) against `utf16Len` |
| Cross-note ops are non-atomic (`sprint.plan`) | med | insert-before-delete, idempotency key, a "card duplicado" resolve UX. Never delete-first |
| A cold room load per headless op loads PG (AI loops can issue many) | med | rate limits. Room linger after headless ops (existing `release(room, linger)`). Batch per note. Metric `lumi_ops_cold_load_seconds` |
| The indexer adds write amplification on hot notes | low-med | coalesce ≤ 1 per 2 s per note, off the typing path. The GIN `fastupdate` default. Measure in the testcontainers suite |
| Search returns notes a member lost access to | low | the query joins live membership on every request. `vault.revoked` purges client indexes |
| The new write surface (`/ops`) is an escalation path | med | per-op cap check plus token intersection, schema validation before planning, a fuzzed decoder, the same Origin/CSRF posture as REST |
| Renumbering migrations confuses the sealed-books work in flight | med | policy + CI check now. The sealed spec already anticipates renumbering |
| The god-component refactor regresses keyboard or offline behaviour | med | D4 before the redesign. 95 test files + Playwright smoke with the mock API. Strangler flag |
| The entry-chunk budget is missed because new "alive" features land in the shell | high | a CI size gate, not a guideline. Motion and presence are lazy after first paint |
| MCP stdio exposes the user's full session to any local agent | inherent | documented. `lumi mcp --book x --read-only` flags. Move to `lpk_` once P7 lands |
| Frontmatter LWW loses a concurrent sprint-date edit | low | per-key LWW (not whole-map), plus an audit trail. Acceptable for metadata |

---

## Work-package dependency graph

```
D2 migration policy ─────────────┐
D3 lumi-spec repo ──► WP1 op spec v1 + vectors ──► WP2 Go planners (lumi-spec/go/ops)
                                   │                     │            │
D1 Doc.ApplyEdits ─────────────────┼─────────────────────┼──► WP3 server /ops + idempotency
D5 meta patch ─────────────────────┘                     │     + changesets (mig A)
                                                         │            │
                                   WP4 TUI on shared ops ◄┘            │
D6 CLI --json ──► WP5 CLI verbs ◄── WP4, WP3 ─────────────────────────┤
                    └──► WP6 `lumi mcp` ──► (Claude Code users: first AI value)
D4 VaultHomeView split ──► WP7 web lib/ops (needs WP1 vectors, WP3 for headless) ──► WP9 shell v3 (needs 01 design)
                                                                              └──► D7 legacy removal
WP8 search/index (mig B), independent ──► TUI/web search, AI `ask`, 05 queries (WP11)
WP10 agent tokens (mig C) ──► remote MCP, server agent (04 P7/P8)
WP11 programmable blocks ◄── WP7 + WP8 + language decision (05)
WP12 embeddings ◄── WP8 (optional)
```

Critical path: D3 → WP1 → WP2 → WP3 → WP5/WP6. That is about 5–6 engineer-weeks to Claude Code driving lumi end-to-end with real ops. WP8 and D4 run in parallel from day one.

---

## (e) Questions for the owner

1. **Migration numbering.** golang-migrate skips lower-numbered migrations added later. (a) Number by merge order, sealed renumbers when it merges, plus a CI check. (b) Reserve 0013–0019 for sealed books (unsafe: whichever ships second never runs on prod). (c) Switch to timestamp versions (still skips out-of-order ones). **Recommended: (a).**
2. **Where the op contract lives.** (a) A new `lumi-spec` repo as a nested submodule in each component. (b) Canonical copy in the umbrella, copied into each repo with a checksum check. (c) Inside `lumi-server`. **Recommended: (a).** It follows the `y-crdt` precedent and keeps the TUI free of server deps.
3. **Server-side full-text index of note content (non-sealed books).** (a) Yes, default on, with an env flag to disable. (b) Opt-in per server. (c) Client-only indexes everywhere. **Recommended: (a).** The server already holds this plaintext as Yjs state and files. Sealed books are excluded by construction.
4. **Changeset retention.** Revert needs the removed text stored as `inverse`. (a) 30 days. (b) 7 days. (c) Until the note is deleted. **Recommended: (a)**, erased with the note and the user.
5. **CLI/MCP writes to a bound book while offline.** (a) Fail with exit 6 in 3.0. (b) Queue locally and push on the next sync (needs the base and epoch rules, like the TUI editor). **Recommended: (a) for 3.0, (b) in 3.1.**
6. **Web redesign rollout.** (a) Strangler: v3 shell behind a flag, default after one release, v2 deleted after two. (b) Big-bang branch. **Recommended: (a).**
7. **Ops implementation strategy vs report 05's Rust `lumi-core`.** (a) Native planners (Go/TS/Swift) + vectors now; Rust only if 05's query evaluator needs it. (b) Wait for `lumi-core` and build ops there. **Recommended: (a).** Ops are small and on the critical path for AI and CLI.
8. **Embeddings.** (a) Defer to 3.2 and decide on measured `ask` quality with FTS. (b) pgvector opt-in in 3.1 (image swap in prod compose). (c) On-device only (Mac). **Recommended: (a).**
