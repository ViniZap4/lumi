# Phase 3 research 03: performance and computer science

Team: Performance and Computer Science. Status: discovery. Date: 2026-11-26.
Scope: what "extremely performant" means for every lumi client, measured against the code as it stands, plus the data structures Phase 3 features (AI, search, backlinks, the markdown dialect, kanban/sprints) will need.

How we measured: a `vite build` of `web-client` into a scratch directory (nothing committed), a throwaway vitest micro-benchmark (Node 26 + jsdom, Apple Silicon, deleted afterwards), and reading the source. Numbers marked *est.* are reasoned, not measured. The synthetic benchmark note is block-dense (a heading, a paragraph, two tasks and a callout about every 130 B), so it is a worst case for block counts.

---

## (a) Current state, with evidence

### a.1 Web bundle (measured, `vite build`, 2026-11-26)

| Path | Raw | gzip | Notes |
|---|---|---|---|
| Entry `index-*.js` | 30.7 KB | 12.3 KB | Dynamically imports `App` or `PublicReader` |
| App shell (entry + `App` + `theme.svelte` + `canvas-view`) | 641 KB | 215 KB | Needed before the first book paints |
| `App-*.js` alone | 456 KB | 147 KB | Holds `VaultHomeView` (3,435 lines), `VaultSettingsModal` (1,916 lines, imported eagerly at `views/VaultHomeView.svelte:65`) and `FloatingExplorer` (1,382 lines) |
| `theme.svelte-*.js` | 140 KB | 49 KB | marked + DOMPurify + theme tokens, all loaded before first paint |
| Editor open (`NoteEditor` plus everything it reaches) | 1,493 KB | 502 KB | About 850 KB raw / 287 KB gz more than the shell |
| CSS before first paint | 46.7 KB + 104.7 KB | n/a | `index-*.css` + `App-*.css` |
| All assets | 8.1 MB, 194 JS chunks | n/a | 93 chunks are CodeMirror legacy language modes |
| Service-worker precache at install | 148 files, 2.77 MB | n/a | Mermaid's 57 files (5.08 MB) are cached at runtime only (`vite.config.ts` plugin) |
| Largest lazy chunks | elk 1.51 MB, cynefin 654 KB, mermaid-render 641 KB, cytoscape 450 KB, katex 262 KB | n/a | All behind mermaid/math, which is fine |

Findings:
- The editor chunk loads `@codemirror/lang-html`, `lang-css` and `lang-javascript` eagerly, about 200 KB raw. `lang-markdown` imports HTML statically, and `components/NoteEditor.svelte:84,481` passes `codeLanguages: languages` (that part is lazy, as it should be).
- Yjs (88 KB) lands in the `editor-session` chain (`lib/editor-session.svelte.ts:45`). That is correct. It is not in the shell.
- The Vite >500 KB warning fires on every build, and CI (`web-client/.gitea/workflows/ci.yml`) ignores it. **No bundle budget exists.**

### a.2 Web editor hot paths (measured)

| Benchmark | 10 KB | 100 KB | 300 KB |
|---|---|---|---|
| Live Preview full rebuild (`computeLivePreview` + `specsToDecorations`) | 3.2 ms | **13.1 ms** | **37.5 ms** |
| Reader / split preview `renderBlocks` after a one-block change | 3 ms | **382 ms** | **1,099 ms** |
| Yjs `encodeStateAsUpdate` (1 MB doc, 2k edits) | n/a | n/a | 0.8 ms at 1 MB |
| Yjs `mergeUpdates` (2 × 1 MB) | n/a | n/a | 4.7 ms at 1 MB |

- **Live Preview is O(document) on every keystroke.** `lib/live-preview.ts:487-497` is a single `StateField`. It runs `build(tr.state)` on every `docChanged`, on every tree change and on every move to another line, and `build` walks the whole syntax tree (`:152`, `syntaxTree(state).iterate` without `from/to`). At about 130 KB it uses up a 16.7 ms frame by itself. The reason it is a StateField is that block widgets (tables) must be (`:15-16`). Only the tables need that.
- **The preview's block cache stops working on large notes.** `lib/markdown.ts:330-344` is an LRU with `CACHE_MAX = 800`. A render touches every block in order, so once a note has more than 800 top-level blocks the hit rate drops to 0% (sequential scan over an LRU smaller than the working set). That is why a one-block change costs as much as a cold render at 100 KB. Even with cache hits, `markedInstance.lexer` (`:367`) lexes the whole source on every render, which is about 150 ms/MB measured. Real prose has fewer blocks (*est.* one per 300 to 600 B), so the cliff starts around 250 to 500 KB for real notes. Block-dense notes (task lists, kanban sources) hit it much sooner.
- The split preview re-renders 120 ms after typing stops (`components/SourceSplit.svelte:78`, `lib/scroll-sync.ts:133`) and calls `ytext.toString()` each time.
- Replica persistence is cheap per write (encode under 1 ms, merge under 5 ms at 1 MB), but it runs every 250 ms while typing (`lib/replica.ts:31,212-240`), and each run clones the full state into IndexedDB (*est.* 2 to 6 ms of main-thread structured clone per MB). The LRU limits are sound: 50 MB / 400 replicas (`lib/offline-store.ts:51,53`).
- Kanban and canvas render every card through the full `renderMarkdown` on each change (`components/kanban/KanbanBoard.svelte:87`, `components/canvas/CanvasView.svelte:427,905`). Small cards hit the cache.

### a.3 Web idle and motion

- 14 `infinite` CSS animations exist (for example `components/SyncDot.svelte:84`, `components/PaneTree.svelte:180` pane-breathe and `app.css:422` wordmark 60 s). They animate opacity and transform only, and they pause in hidden tabs (DESIGN-LANGUAGE §7.5). Acceptable.
- `lib/motion.ts` runs one shared rAF engine. DESIGN-LANGUAGE §7.7 sets p95 frame time ≤ 17.5 ms, and `web-client/scripts/perf/` has 1,375 lines of harness (`motion-perf.mjs`, `canvas-perf.mjs`, `canvas-pan-perf.mjs`, `mock-server.mjs`). **None of it runs in CI.**

### a.4 Server hot paths (code reading, not benchmarked)

Each live keystroke update goes through `wsync/hub.go:745-770` `commitLocked`, which holds the room's `opMu`:
1. `registry.PersistChange` (`crdt/registry.go:255-279`) does an `INSERT` into `note_yjs_updates` **and then** `CountUpdates`, which is `SELECT COUNT(*), SUM(OCTET_LENGTH(update_blob))` over up to 200 rows (`storage/pg/note_yjs.go:216`). That is two Postgres round trips per keystroke, both before the broadcast (persist-before-broadcast is a deliberate safety rule).
2. `resultLocked` (`hub.go:772-779`) **always** computes `doc.Text()` and `StateVectorV1()` (a cgo call plus a full string copy) even on the live WS path, which throws the result away.
3. A broadcast, then the debounced FS mirror (500 ms, `hub.go:36`) and the content bump (at most once per second per note, `wsync/coalesce.go`).

*Est.* p50 append→broadcast is 1 to 3 ms on loopback Postgres, but it grows with pool contention because `opMu` serialises the room. Compaction runs at 200 updates or 1 MiB (`crdt/registry.go:19-22`) and is inline too.

Also:
- The notes list uses limit/offset pagination at 200 per page (`notes/notes.go:1301`, `web-client/src/lib/notes.svelte.ts:34,184-196`). It is fine up to about 5k notes; offset scans get worse after that.
- fswatch debounces at 100 ms with a 750 ms suppression window (`fswatch/fswatch.go:66,71`).
- There is **no search, no backlink index and no full-text index** anywhere (no `tsvector` or `pg_trgm` in `migrations/`). Client fuzzy matching covers titles and paths only (`web-client/src/lib/links.ts:31`).
- The body cap is 4 MiB (`domain/notepath.go:13`, `cmd/lumi-server/main.go:728`).
- **Zero `func Benchmark` in the server.** CI (`server/.gitea/workflows/ci.yml`) runs gofmt, vet and tests only.

### a.5 Apple client (code reading)

- **The vim buffer is a Swift `String` with grapheme offsets.** In `Sources/LumiKit/Vim/TextBuffer.swift:51-57,121-128`, `text.index(startIndex, offsetBy:)` and `text.count` are O(n) grapheme walks, and the UTF-16 conversion is another O(n) walk.
- `Sources/LumiUI/Editor/VimController.swift:310-326` compares `buffer.text != old.text`, can re-apply the edits to `old.text` to verify them, and falls back to a `TextDiff`. That is several O(n) passes plus a copy-on-write copy of the whole string per keystroke. *Est.* 3 to 10 ms per key at 100 KB on M1, worse with emoji or CJK.
- Good: Live Preview plans per line with line-relative ranges and restyles only the lines that changed (`Sources/LumiKit/Markdown/LivePreview.swift` header, `Sources/LumiUI/Editor/LivePreviewStyler.swift:336`). Syntax highlighting restyles only a dirty range (`VimTextViewBridge.swift:58-70`). Full `restyleAll` runs only on presentation or theme changes (`:311-340,459`).
- State uses `@Observable` (21 uses, no `ObservableObject` or `@Published`), so SwiftUI invalidation is already fine-grained.
- 6 `repeatForever` animations (`Sources/LumiUI/Design/Moments.swift:198,373,376`, `App/Sources/BookStatusViews.swift:42`, `VimCommandLineOverlay.swift:45`). Each keeps a CA transaction alive and needs an idle-CPU check.
- There are no XCTest `measure {}` performance tests.

### a.6 TUI (code reading)

- It schedules zero ticks when idle (`tui-client/ui/motion.go:262-273`), integrates springs at 60 Hz only while something moves, and runs the spinner at 12.5 fps.
- Rendered prose is cached (`ui/model.go:190`) and kinds are cached by mtime and size (`ui/kinds.go:73`).
- This is the healthiest client. The gap is that nobody measures `View()` time on large trees.

---

## (b) Proposals, ranked

### b.1 Hard budgets (proposed contract, all clients)

Reference hardware: M1 MacBook Air (web on Chromium, also run at 4× CPU throttle), and the production Zima host for the server. "Large note" means 200 KB. "Large book" means 10k notes / 200 MB.

| Metric | Budget | Today |
|---|---|---|
| Web shell JS before first paint | ≤ 120 KB gz (hard), ≤ 90 KB gz (goal) | 215 KB gz |
| Web CSS before first paint | ≤ 30 KB gz | about 151 KB raw (*est.* 28 KB gz) |
| Web editor chunk increment | ≤ 220 KB gz | about 287 KB gz |
| Cold start to interactive book home (warm SW cache, 4× throttle) | ≤ 800 ms p75; Mac ≤ 400 ms; TUI ≤ 150 ms | not measured |
| Note open (explorer `Enter` to editable, replica present) | ≤ 120 ms p75 web/Mac, ≤ 50 ms TUI reader | not measured |
| Keystroke to paint | p99 ≤ 16 ms at 200 KB; p99 ≤ 8 ms at 20 KB | about 13 ms of Live Preview alone at 100 KB |
| Explorer open (`-`) | first frame ≤ 16 ms, settled ≤ 220 ms, 10k entries | not measured |
| Motion | p95 frame ≤ 8.3 ms on 120 Hz (Mac ProMotion), ≤ 16.7 ms on 60 Hz; 0 long tasks > 50 ms | §7.7 sets ≤ 17.5 ms but nothing enforces it |
| Idle CPU (book open, nothing happening) | web < 1% of one core, Mac < 0.5%, TUI 0 wakeups/s | not measured |
| Memory per open note | ≤ 3 × body + 2 MB (web heap), ≤ 4 × body + 3 MB (Mac) | not measured |
| Server WS update apply→broadcast | p50 ≤ 2 ms, p99 ≤ 10 ms | not measured |
| Server REST p99 | list ≤ 30 ms (200 rows), `/changes` ≤ 20 ms, `/diff` ≤ 40 ms, search ≤ 60 ms | not measured |
| Max note size | 4 MiB hard (exists); soft warning at 1 MiB, where Live Preview turns off | no soft tier |
| Max book size | 20k notes, 500 MB supported; over that is best effort | undefined |

### b.2 Top 10 optimizations (ranked by impact ÷ effort)

1. **Viewport-incremental Live Preview (web).** Effort S–M, impact high.
   - Split `livePreviewField` into a `ViewPlugin` over `view.visibleRanges` for inline marks and line classes. Keep a small `StateField` only for the table block widgets, rebuilt only when the changed range touches a table node. Map decorations through changes (`decos.map(tr.changes)`) and recompute only the changed lines plus the old and new active lines.
   - Expected: about 13 ms becomes under 1 ms at 100 KB, flat with size.
2. **Fix the preview cache cliff and the full lex (web).** Effort S, impact high.
   - Replace the global 800-entry LRU with a per-document, two-generation cache (the previous render's `Map<raw,html>` becomes this render's lookup table, so its size tracks the note).
   - Then lex incrementally: keep the previous token boundaries and re-lex only from the block before the first changed line to the first boundary where the source realigns.
   - Expected: about 382 ms becomes under 10 ms at 100 KB. This also speeds up kanban and canvas.
3. **Remove two Postgres round trips per keystroke (server).** Effort S, impact high under collaboration.
   - Keep `logCount`/`logBytes` in the `Room`. Seed them from one `CountUpdates` at load, increment them after each append, and call `CountUpdates` only to verify before a compaction.
   - Make `resultLocked`'s `Text()` and `StateVector` lazy (an `ApplyOptions.WantText` flag like the existing `WantState`).
   - Move compaction off `opMu`: snapshot the encoded state under the lock, write it in a goroutine, and serialise compactions per note.
4. **Group commit for WS updates (server).** Effort M, impact high when several people type at once.
   - Inside `commitLocked`, coalesce updates that arrive within an adaptive window (0 ms when idle, up to 4 ms under load) into one `INSERT ... VALUES (...),(...)` or one yrs-merged update. Broadcast after the batch commits.
   - Persist-before-broadcast stays.
5. **Shell diet (web).** Effort M, impact high on cold start.
   - Lazy-load `VaultSettingsModal` (1,916 lines), the settings panes and every modal.
   - Move marked + DOMPurify out of `theme.svelte` into the reader chunk, so the shell paints the book home from cached JSON.
   - Split `App.svelte` by route (login, shelf, book).
   - Target: 215 KB gz becomes ≤ 120 KB gz.
6. **Drop the eager HTML/CSS/JS grammars from the editor (web).** Effort S, impact medium (about 200 KB raw / about 65 KB gz).
   - Build the markdown language from `@lezer/markdown` with our own extension set. HTML blocks get a lazily loaded nested parser through `codeLanguages`-style `LanguageDescription`.
   - Stop precaching the 93 legacy language modes in the SW (runtime-cache them like mermaid). The install payload drops from 2.77 MB to *est.* 1.6 MB.
7. **Rope-backed vim buffer on Mac.** Effort M–L, impact high for Mac large notes.
   - Replace `TextBuffer.text: String` plus grapheme offsets with a UTF-16-indexed rope (a B-tree of chunks of 1 to 4 KB with line-count and grapheme summaries). This is the CodeMirror `Text` / xi-rope design.
   - Offsets become UTF-16 everywhere (Yjs, NSTextStorage and CodeMirror all agree), and grapheme boundaries are computed locally around the cursor.
   - Delete the whole-string compare in `VimController.swift:310`, because the engine's `edits` are already authoritative. Verify only in DEBUG builds.
8. **Move replica writes off the main thread and make them incremental (web, Apple).** Effort M, impact medium.
   - Append the Yjs updates themselves (`doc.on('update')`) to an IndexedDB `replica_log` store, and fold them into the full state every 64 updates or 256 KB, or on pagehide. Do this in a worker on the web and on a background actor on Mac.
   - Per keystroke: about 100 B written instead of the full doc every 250 ms.
9. **Keyset pagination plus a list cache (server, all clients).** Effort S, impact medium on large books.
   - `GET /notes?after=<path>&limit=500`, ordered by `(vault_id, path)` with an index.
   - Clients persist the list (books cache) and rely on `/changes?after=N` only, so a warm open makes zero list calls.
10. **Perf regression harness in CI (all clients).** Effort M, impact high over time. Details in b.3. This item is what keeps the other nine from regressing.

Honourable mentions:
- Web: render presence carets and the remote flash on a single overlay layer.
- Mac: audit the `repeatForever` animations for idle CPU, and gate them on window key or occlusion state.
- TUI: memoise `View()` sections by model generation.

### b.3 Perf regression harness (per client)

| Client | Harness | Gate |
|---|---|---|
| Web | (1) `size-limit`-style script over the Vite manifest that checks the b.1 budgets. (2) vitest `bench` microbenchmarks (Live Preview, renderBlocks, replica merge, text-diff, kanban parse) on fixed 10/100/500 KB corpora committed under `src/test/fixtures/perf/`. (3) The existing `scripts/perf/*.mjs` headless Playwright runs against `mock-server.mjs`, run nightly and reporting long tasks, INP and frame p95 | Bundle and microbench block merges at > 10% over baseline; Playwright metrics warn first and block after 2 weeks of stable baselines |
| Server | `go test -bench` for `PersistChange`, `applyUpdate` with a fake repo, `ApplyTextDiff`, frontmatter parse and `/changes` serialisation, plus a testcontainers load test (k6 or a Go client: 50 sockets × 5 notes × 10 updates/s) in `make test-integration` | `benchstat` over 10 runs, block at p < 0.05 and > 10% regression |
| Mac | XCTest `measure` (CPU, memory, clock metrics) for `TextBuffer` ops, `LivePreview.plan`, `MarkdownParser` and `MarkdownAttributedBuilder` on the same shared corpora; signposts (`os_signpost`) around keystroke→layout | Baselines in the `.xcbaseline`; CI runs on the Gitea runner only if it is a Mac, otherwise locally before release |
| TUI | `go test -bench` for `View()` at 80×24 and 240×70 on 10k-entry trees, and for glamour render; `teatest` for frame counts while idle (must be 0) | Same `benchstat` gate |

The corpora are shared across clients, following the conformance-vector pattern (`docs/CRDT-CLIENT-PROTOCOL.md`).

### b.4 Data structures for Phase 3 features

| Need | Recommendation | Why |
|---|---|---|
| Full-text search (server, non-sealed books) | Postgres: a `note_search(vault_id, note_id, tsv tsvector, title_trgm)` table with a GIN index, `to_tsvector('simple', unaccent(body))` plus `pg_trgm` on title and path. It is written by the existing debounced mirror (`hub.go:781`, 500 ms) and the fswatch path | Covers pt-BR and English without a stemmer (stemming lowers precision on short notes). The index stays derived and rebuildable from disk, so the filesystem remains the source of truth |
| Search (client, offline and sealed) | A per-book inverted index in a Web Worker / Swift actor: a term → postings (`note_id`, positions) dictionary using a compressed trie or FST, persisted in IndexedDB and `Application Support`. It is updated incrementally from replicas and `/changes` | Sealed books must never send plaintext to the server (SPEC-ESPELHO-SELADO). Budget: under 30 ms query for 10k notes, index ≤ 15% of corpus size |
| Backlinks and graph | A server `note_links(vault_id, src_note_id, dst_path, kind, line)` table updated in the mirror flush by an O(changed note) link extraction. The client keeps the same structure in memory: an adjacency map plus a reverse map | Lets AI tools ("who references X") and the hover card answer in O(degree) |
| AI retrieval / embeddings | Opt-in only. Chunk by heading (≤ 512 tokens), store **int8-quantised** vectors (384 to 768 dims, so 0.4 to 0.8 KB per chunk) keyed by `(note_id, crdt_epoch, chunk_hash)`. Use brute-force cosine up to 100k chunks: 50k × 384 int8 is about 19 MB, *est.* 10 to 25 ms per scan in a worker with WASM SIMD. Use HNSW only above 100k | Exact search is simpler, deterministic and fast enough at book scale. The content hash makes re-embedding incremental. An epoch change invalidates the note's chunks |
| Incremental parsing for the new dialect | Express the dialect as a `@lezer/markdown` extension set on the web (already incremental through tree fragments). Parse the **same grammar** on Go and Swift from a shared spec plus a conformance corpus. Do not use one parser compiled three ways | tree-sitter would unify parsers but adds a WASM runtime of *est.* about 200 KB gz on the web and cgo in the TUI. The web already pays for Lezer |
| Programmable blocks (dialect) | Evaluate them in a sandboxed worker / JavaScriptCore context with a step and memory budget (≤ 50 ms and ≤ 16 MB per block per evaluation). Results are memoised by `(block_hash, inputs_hash)` and **never** written back into Y.Text automatically | Keeps the typing path and the CRDT clean (ranged ops only, no replace-all) |
| Kanban and sprints at scale | Parse the board once into a column → card index with stable keys, and apply a card move as a two-hunk ranged edit (an existing pattern, `lib/text-diff.ts`). Sprint rollups are a derived index over task markers (`lib/markdown.ts:162 taskMarkers`) | O(changed card) instead of re-rendering the board |
| AI write path | Every AI mutation is a ranged-op diff against the current Y.Text, applied through the Hub (`ApplyText` with `expectSV`, `hub.go:709-735`) so it can be undone and attributed | Same rule as humans; the stale-base check comes for free |

---

## (c) Contract and spec deltas

1. **New `docs/PERF-BUDGETS.md`** (normative): the b.1 table, the reference hardware, the corpora, and the gate policy. DESIGN-LANGUAGE §7.7 links to it instead of holding its own number. Raise motion to 120 Hz on the Mac (8.3 ms).
2. **SPEC-PARTE2 (Live Preview):** "Live Preview work per transaction is O(changed lines + viewport), never O(document)." Above 1 MiB a note opens in Source with a pt-BR notice: *"Nota grande: Live Preview desativado para manter a digitação fluida."*
3. **CRDT-CLIENT-PROTOCOL (new §14, replica persistence):** clients MAY persist the update log incrementally; a replica is `state + log tail` folded at least every 256 KB. This is equivalent to today's full-state merge, so the conformance vectors are unchanged.
4. **SPEC.md, Persistence:** the server keeps the log counters in memory and may group-commit updates within ≤ 4 ms. The persist-before-broadcast ordering is kept and stated explicitly.
5. **SPEC.md, API:**
   - `GET /api/vaults/:vault/notes?after=<path>&limit≤1000` (keyset pagination). `offset` stays deprecated for one release.
   - `GET /api/vaults/:vault/search?q=&limit=` (capability `note.read`, filtered by role scope). It returns `409 sealed` for sealed books.
   - `GET /api/vaults/:vault/notes/:id/backlinks`.
6. **Migrations 0013+ ordering:** `note_search` and `note_links` must not collide with sealed books (the plan says 0013). Coordinate the numbers with the sealed-books owner.
7. **SPEC-ESPELHO-SELADO:** search and embedding indexes for sealed books are client-only, encrypted at rest under the book key, and never synced. Indexes are wiped together with the replicas (LGPD).
8. **CI contract:** each submodule's `.gitea/workflows/ci.yml` gains a `perf` job (bundle plus microbench on every PR; Playwright motion nightly).

---

## (d) Risks

- **Viewport Live Preview regressions.** Line-class decorations that depend on multi-line context (callouts, fenced code, tables) can flicker at viewport edges. Mitigation: extend the visible ranges to their enclosing block nodes, and add golden decoration tests per block type.
- **Incremental lexing correctness.** Markdown is context-sensitive (lazy continuation, reference definitions, footnotes). Mitigation: fall back to a full lex whenever the realignment check fails, and differential-test incremental against full output over a fuzz corpus.
- **Group commit vs. latency.** A badly tuned window adds visible delay to remote carets. Keep it adaptive (0 ms when idle) and set the window max to 4 ms.
- **Mac rope migration.** The vim engine (1,230 + 1,071 lines) assumes `String` semantics, and grapheme vs. UTF-16 off-by-ones can corrupt CRDT ops. Mitigation: property tests that check rope and String give the same results over the existing `VimTableTests` (797 lines), and land behind a flag.
- **Indexes vs. source of truth.** A stale search or backlink index produces wrong AI answers. Every index row carries `(crdt_epoch, content_hash)`, and a daily integrity pass (like the mirror one) rebuilds drifted rows.
- **Embeddings and LGPD.** Vectors leak content (inversion attacks are practical). They are opt-in per book, local by default, wiped with replicas, and never stored for sealed books server-side.
- **CI flakiness.** Shared Gitea runners are noisy. Gate on deterministic counters (bundle bytes, op counts, allocations) and on statistical tests (`benchstat`), not on single wall-clock runs.
- **"More alive" vs. budgets.** New ambient motion from the design team can break idle-CPU and frame budgets. Every new loop must declare its cost in the porting table, and Reduce Motion must still mean zero frames.

---

## (e) Questions for the owner

1. **Supported limits.** How large may a note and a book officially be?
   - Options: (a) note 1 MiB / book 10k notes; (b) note 4 MiB hard with Live Preview off above 1 MiB, book 20k notes / 500 MB; (c) unlimited, best effort.
   - Recommended: **(b)**.
2. **Reference hardware for budgets.** What is the slowest machine lumi must feel instant on?
   - Options: (a) M1 Air and the Zima host; (b) also a 2018 Intel Mac / mid-range Android; (c) only the owner's current machines.
   - Recommended: **(a)**, plus a 4× CPU-throttled Chromium run for web.
3. **Where does search live?**
   - Options: (a) server Postgres FTS only; (b) client index only; (c) both: server for normal books, client for offline and sealed.
   - Recommended: **(c)**.
4. **Embeddings for AI retrieval.**
   - Options: (a) never, keyword search plus backlinks only; (b) local-only, opt-in per book; (c) server-side optional for non-sealed books, local for sealed.
   - Recommended: **(b)** for v1, revisit (c) once the AI harness ships.
5. **Perf CI gating strictness.**
   - Options: (a) report only; (b) block on bundle and microbench, warn on e2e; (c) block on everything.
   - Recommended: **(b)**.
6. **Mermaid footprint.** It is 5 MB lazy, and elk alone is 1.5 MB.
   - Options: (a) keep everything; (b) drop the elk and cytoscape layouts (rarely used diagram types); (c) render diagrams server-side for publish mirrors only.
   - Recommended: **(b)**. Saves about 2 MB of runtime cache.
7. **Mac editor rewrite priority.** The rope buffer (proposal 7) is the largest Mac item.
   - Options: (a) do it early in Phase 3, before new Mac editor features; (b) after the AI/Siri work; (c) only if a measured budget is breached.
   - Recommended: **(a)**. Every Phase 3 feature (AI edits, the dialect, kanban) touches the buffer.
8. **Group commit.** It trades up to 4 ms of latency under load for lower Postgres write volume.
   - Options: (a) yes, adaptive; (b) no, keep one insert per update.
   - Recommended: **(a)**.
