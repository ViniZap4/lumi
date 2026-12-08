# Performance budgets and gates

- Status: **normative**, adopted 2026-11-26 (Phase 3 WP 0.4; owner decision Q3 accepted as recommended).
- Sources: `docs/phase3/PHASE3-PROPOSAL.md` §1 principle 3, §2 C9/C10, §4 wave 0, §7 Q3; `docs/phase3/research/03-performance.md` §b.1/§b.3.
- Scope: every client (web, Mac, TUI) and the server. `DESIGN-LANGUAGE.md` §7.8 keeps the motion details and defers to the numbers here.

Principle 3 of Phase 3 applies: **input is sacred; budgets are gates, not hopes.** Every budget below is enforced by a harness, and any increase needs the owner's approval in the pull request that causes it. Motion that cannot fit the budget is cut, not the budget.

---

## 1. Reference hardware

| Surface | Reference | Notes |
|---|---|---|
| Web | M1 MacBook Air, Chromium, plus the same run at **4× CPU throttle** (CDP `Emulation.setCPUThrottlingRate`) | The 4× run stands in for a mid-range laptop |
| Mac | M1 MacBook Air, macOS release build | 120 Hz ProMotion targets apply on ProMotion displays |
| TUI | M1 MacBook Air, a GPU terminal (iTerm2/Ghostty/kitty) | |
| Server | The production Zima host, Postgres on the same host | |

CI runners are not reference hardware. Gates on CI compare a change against a baseline measured on the *same* runner (§5), never against these absolute numbers. The absolute numbers are checked on the reference machines before each release and by the nightly run.

## 2. Supported sizes

| Object | Supported | Behaviour past it |
|---|---|---|
| Note | **4 MiB hard** (server body cap, `domain/notepath.go`) | Rejected (`413`) |
| Note, soft tier | **1 MiB**: Live Preview turns off, the note opens in Source with *"Nota grande: Live Preview desativado para manter a digitação fluida."* | Every other budget still holds |
| Book | **20k notes / 500 MB** | Best effort, no budget |
| "Large note" in budgets | 200 KB | |
| "Large book" in budgets | 10k notes / 200 MB | |

## 3. Budgets

Tier: **block** = CI fails the PR; **warn** = CI/nightly reports, becomes block after two weeks of stable baselines; **release** = checked on reference hardware before a release.

### 3.1 Typing and frames (all clients)

| Metric | Budget | Clients | Tier | Measured by |
|---|---|---|---|---|
| Keystroke to paint, 20 KB note | **p95 ≤ 8.3 ms** (one 120 Hz frame) | web, Mac | warn (e2e), block (microbench regressions) | web `scripts/perf/motion-perf.mjs` typing; Mac `keystroke.layout` signpost; microbenches §6 |
| Keystroke to paint, 200 KB note | **p99 ≤ 16 ms** | web, Mac | same | same |
| Live Preview work per transaction | O(changed lines + viewport), never O(document) | web, Mac | block via microbench | `live-preview.bench.ts`, `testLivePreviewScanAndPlan200KB` |
| Motion frames | p95 ≤ 8.3 ms at 120 Hz (Mac), ≤ 16.7 ms at 60 Hz; headless Chromium ≤ 17.5 ms (DESIGN-LANGUAGE §7.8); 0 long tasks > 50 ms caused by motion | all | warn | `motion-perf.mjs` (nightly, 1× and 4×) |
| Idle | **0 frames once idle begins** (60 s without input; no idle glow, DESIGN-LANGUAGE §8.3) (no compositor work, no rAF, no CA transaction); web < 1 % of one core, Mac < 0.5 %, TUI 0 wakeups/s | all | release (idle-frame e2e lands with WP 1.3) | nightly `canvas-perf.mjs` idle windows; `xctrace`; TUI tick scheduler |
| Reduce Motion | 0 transforms; opacity dissolves ≤ 100 ms only | all | block in the motion tests | DESIGN-LANGUAGE v3 |

### 3.2 Open and navigate

| Metric | Budget | Tier | Measured by |
|---|---|---|---|
| Cold start to interactive book home (warm SW cache, 4× throttle) | web ≤ 800 ms p75; Mac ≤ 400 ms; TUI ≤ 150 ms | release | nightly / manual |
| Note open (explorer `Enter` to editable, replica present) | ≤ 120 ms p75 web/Mac; ≤ 50 ms TUI reader | warn | `motion-perf.mjs` note-open; Mac `note.open` signpost; TUI `BenchmarkNoteOpen` |
| Explorer open (`-`), 10k entries | first frame ≤ 16 ms, settled ≤ 220 ms | warn | `motion-perf.mjs` explorer-open; Mac `explorer.open` signpost; TUI `BenchmarkExplorerView` |
| Memory per open note | web heap ≤ 3 × body + 2 MB; Mac ≤ 4 × body + 3 MB | release | heap snapshots, `XCTMemoryMetric` |

### 3.3 Web bundle (gzip -9, 1 KB = 1024 B)

| Metric | Budget | Tier |
|---|---|---|
| Shell JS before the first book paints (entry + App chunk + their static imports) | **≤ 180 KB at the end of wave 0**, ≤ 140 KB at the end of wave 1, **≤ 110 KB at the end of Phase 3** | warn until WP 0.8 lands, then block |
| Entry CSS (blocks first paint) | **≤ 18 KB** | block |
| Editor chunk increment over the shell | ≤ 220 KB | warn until WP 0.5 drops the eager html/css/js grammars, then block |
| AI panel | ≤ 25 KB, never loaded when AI is off | block once it exists (W3b) |
| Any metric or chunk | **no growth > 10 %** (and ≥ 1 KiB) over the committed baseline | block |

### 3.4 Server

| Metric | Budget | Tier | Measured by |
|---|---|---|---|
| WS update apply → broadcast | p50 ≤ 2 ms, p99 ≤ 10 ms | release (load test, `make test-integration`) | `BenchmarkRoomCommitLive` is the CPU floor |
| Storage round trips per live update | ≤ 1 after WP 0.5 (2.0 today: `INSERT` + `COUNT`) | block (deterministic counter `repo-calls/op`) | `BenchmarkRoomCommitLive`, `BenchmarkHubApplyText` |
| REST p99 | list ≤ 30 ms (200 rows), `/changes` ≤ 20 ms, `/diff` ≤ 40 ms, search ≤ 60 ms | release | handler benches + load test |
| Any benchmark | no regression > 10 % that benchstat calls significant (p < 0.05) in `sec/op`, `allocs/op` or `repo-calls/op` | block | `scripts/bench-gate.sh` |

### 3.5 TUI

| Metric | Budget | Tier |
|---|---|---|
| Reader note open | ≤ 50 ms | warn (2026-12-04: 9.5 ms at 20 KB, 38 ms at 200 KB) |
| Idle | 0 ticks scheduled when nothing moves (`ui/motion.go`) | release (an idle-frame test lands with WP 0.10) |
| Any benchmark | no significant regression > 10 % in `sec/op` or `allocs/op` | block (`scripts/bench-gate.sh`) |

### 3.6 Projects v2 (SPEC-PROJECTS-V2 §11)

| Metric | Budget | Clients | Tier |
|---|---|---|---|
| Open a project view, 5 000 issues | first paint ≤ 100 ms from the first index page (virtualised rows), 60 fps scroll | web, Mac | warn |
| Filter keystroke to repaint, 5 000 issues | ≤ 50 ms | web, Mac | warn |
| `issue.move` | optimistic paint ≤ 16 ms; durable ≤ 300 ms p95 on the executor | web, Mac / server | warn / release |
| Server read op over 5 000 rows (`issue.list`, `project.status`, `roadmap.read`) | ≤ 150 ms p95 | server | release |
| Issue index update after a note change | ≤ 5 ms | server | block (bench) |
| TUI project screen, first render at 5 000 issues | ≤ 150 ms | TUI | warn |
| Web bundle | no new eager weight; the view is one lazy chunk ≤ 25 KB gz, plus ≤ 8 kB gz for the flow view (amended by SPEC-QUADRO-VIVO §13, §18) | web | block |

## 4. Corpora

Every harness measures the same deterministic text, generated rather than committed:

- PRNG: **mulberry32**. Seeds: `0x101` prose, `0x202` dense, `0x303` kanban, `0x404` canvas.
- A fixed 64-word pt-BR/English list.
- `prose`: real-note shape, about one top-level block per 400 B: headings every ninth block, paragraphs with bold/italic/code/wikilinks/links/marks, lists, tasks, quotes, `> [!note]` callouts, fenced code, tables and footnotes.
- `dense`: the worst case for block counts (one block per ~130 B: heading, paragraph, two tasks, a callout).
- The generator stops at the first block boundary at or past the requested size.

Implementations, byte-identical (FNV-1a 32 of `prose(20 KB)` = `47f87eb1`, pinned by a test in each):

| Repo | File |
|---|---|
| web | `src/bench/corpus.ts` (+ kanban and canvas corpora) |
| server | `internal/perfcorpus/corpus.go` |
| TUI | `internal/perfcorpus/corpus.go` (copy; moves to lumi-spec with WP 0.3) |
| Mac | `Tests/LumiPerfTests/PerfCorpus.swift` |

Changing the recipe changes every baseline: update all four and their hash tests in one change.

## 5. Gate policy

1. **Bundle size and microbenchmarks block** a PR at > 10 % regression. **End-to-end frame metrics warn**, and turn blocking after two weeks of stable nightly baselines (owner Q3 / research 03 §e5).
2. Gates compare against a baseline from the same kind of machine:
   - web bundle: deterministic byte counts against `scripts/perf/size-baseline.json`;
   - web microbenchmarks: medians normalised by a calibration workload measured in the same run, against `src/bench/baseline.json`. The strict 10 % gate applies when the baseline was recorded on the same CPU model; otherwise the gate warns from 10 % and blocks only above 2× (algorithmic cliffs), because the calibration does not transfer reliably across architectures. **Record the baseline on the CI runner** to get the strict gate;
   - Go (server, TUI): the PR and `origin/main` are built and run **interleaved** on the same runner, then compared with `benchstat` (10 rounds server, 8 rounds TUI). No committed baseline, so no drift.
3. Deterministic counters gate before wall time wherever possible: bundle bytes, `allocs/op`, `repo-calls/op`.
4. A regression that is intended (a feature that costs something) needs the **owner's approval in the PR**, and the PR updates the baseline (`npm run perf:size -- --update`, `npm run bench:baseline`). Shrinking is never an error; the gates suggest locking a gain in.
5. Absolute budgets in `web-client/scripts/perf/size-budgets.json` carry `enforce`: the PR that meets a budget flips it to `true` (WP 0.8 for the shell, WP 0.5 for the editor), and each wave exit tightens `maxGz` (180 → 140 → 110 KB).
6. Every new animation or ambient loop declares its cost in the DESIGN-LANGUAGE porting table; one that breaks §3.1 is cut.

## 6. Harness per client

### Web (`web-client`)

| What | Command | Files |
|---|---|---|
| Bundle gate | `npm run perf:size` (build with `--manifest` + gate); CI: `npm run build -- --manifest` then `npm run perf:size:check` | `scripts/perf/size-gate.mjs`, `size-budgets.json`, `size-baseline.json` |
| Microbenchmarks | `npm run bench` (report), `npm run bench:gate` (CI gate), `npm run bench:baseline` (rewrite baseline) | `src/bench/*.bench.ts`, `src/bench/baseline.json`, `scripts/perf/bench-gate.mjs` |
| Nightly e2e | `.gitea/workflows/perf-nightly.yml` → `node scripts/perf/nightly.mjs` (mock server + `motion-perf` 1×/4×, `canvas-perf`, `canvas-pan-perf` 4×) | warn only |

Any WP may add `src/**/*.bench.ts`; the gate reports new benchmarks and never blocks on them until they are in the baseline. Baseline benchmarks today: markdown render (one-block edit and unchanged, 10/100 KB prose, 100 KB dense), Live Preview (full rebuild and EditorView keystroke at 20/100/200 KB prose and 100 KB dense), kanban parse (80/480 cards), canvas parse (100/1000 nodes).

### Server (`server`)

- `GOTOOLCHAIN=go1.26.11 go test -run '^$' -bench . -benchmem ./internal/crdt ./internal/wsync ./internal/notes`
- Benchmarks: `DocApplyUpdate`, `DocTextAndStateVector`, `ApplyTextDiff` (char/paragraph), `ThreeWayUpdate`, `DiffHunks` (20/200 KB); `RoomCommitLive` and `HubApplyText` with `repo-calls/op`; `ListNotes` (200 rows) and `Changes` (1000 rows).
- Gate: `scripts/bench-gate.sh [base-ref]`, run by CI on pull requests with a pinned `benchstat`.

### TUI (`tui-client`)

- `go test ./ui -run '^$' -bench . -benchmem`
- Benchmarks: `ProseRender`, `NoteOpen` (20/200 KB), `ReaderView` (80×24, 240×70), `ReaderScroll`, `ExplorerView` and `ExplorerCursor` on a 10k-entry folder.
- Gate: `scripts/bench-gate.sh`, same as the server's.

### Mac (`apple-client`)

- Signposts: `LumiKit/Perf/LumiSignposts.swift`, subsystem `com.vinizap.lumi`, category `perf`, with intervals `note.open`, `keystroke.layout` and `explorer.open`. Record with Instruments or `xctrace record --template 'Logging'`. No path or content is attached (LGPD).
- XCTest performance: `swift test --filter LumiPerfTests` covers vim typing at 200 KB, the Live Preview scan and plan at 200 KB, reader parse at 200 KB, attributed build at 20 KB, the explorer tree at 10k and the signpost overhead.
- Gate: `.xcbaseline` baselines in Xcode on a Mac. CI runs them only if a Gitea runner is a Mac; otherwise they run locally before a release.

## 7. Where we stand (2026-11-26)

Measured on an M2 shared with other build jobs, so treat wall times as ±20 %. These are the starting baselines.

| Item | Today | Budget |
|---|---|---|
| Web shell JS | 209.4 KB gz | ≤ 180 (wave 0) |
| Web entry CSS / shell CSS | 10.0 / 28.5 KB gz | ≤ 18 / n.a. |
| Web editor increment | 279.6 KB gz | ≤ 220 |
| Live Preview full rebuild, 100 KB dense | 4.4 ms (keystroke dispatch 6.3 ms) | < 1 ms after WP 0.5 |
| Preview one-block edit, 100 KB dense | 342 ms | < 10 ms after WP 0.5 |
| Server live commit, 200 KB (CPU floor) | 45 µs, 2.0 repo calls/update | ≤ 1 call after WP 0.5 |
| Server eager `Text()+SV` per commit, 200 KB | 32 µs | removed by WP 0.5 |
| TUI note open, 200 KB | ≈ 350 ms (2026-12-04: 38 ms) | ≤ 50 ms |
| TUI explorer frame, 10k entries | 1.6 ms (80×24), 3 MB allocated per frame (2026-12-04: 0.32 ms, 139 KB) | first frame ≤ 16 ms |
| Mac (debug build) vim typing at 200 KB | ≈ 2 ms/key in the engine alone | p99 ≤ 16 ms whole path |

The first nightly e2e run (local, loaded machine) warned on explorer-open/folder-travel frame p95, typing p95 17.1 ms at 1×, and long tasks in the big-canvas scenarios (one of 2.9 s in "split: big | big Source (same Y.Doc)"), which is input for WP 0.5 and the canvas work.
