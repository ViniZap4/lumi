# lumi Phase 3: "papel que respira" (consolidated proposal)

- Author: PO / chief architect. Status: proposal for owner review, 2026-11-26. Discovery only; nothing is implemented.
- Inputs: the nine team reports in `docs/phase3/research/01..09-*.md`. Each claim below cites the report (`[01 §P3]`) or the code that report verified.
- Spot-checked again for this proposal:
  - the server uses golang-migrate (`server/cmd/lumi-server/main.go:30-32`);
  - the CSP has `img-src … https:` (`web-client/index.html:15`);
  - `.gitea/workflows/deploy.yml` has no test step;
  - the sealed-books spec plans `0013_user_keys`/`0014_sealed_books` (`docs/SPEC-ESPELHO-SELADO.md:1691,1738`);
  - the latest migration is `0012_publish`.

---

## 1. North star and principles

**North star.** Phase 3 makes lumi feel alive through *response*, not decoration. At rest it is a quiet page; the moment you act, it answers within one frame with physical, legible motion. People, sync and time appear as soft light at the edges. One keyboard grammar works the same on every surface (text, explorer, board, canvas, sprint, AI result) and in every client. Underneath sits one typed operations layer that every caller goes through: keys, mouse, palette, CLI, Claude Code, Siri and the in-app AI. Every caller produces the same minimal ranged CRDT ops, with the same capability checks and the same undo story. AI is one more collaborator on that layer: optional, visible, revertible, and never needed for the app to be complete, fast and beautiful.

**Principles.** They resolve the tensions the teams surfaced and are binding for every work package.

1. **Minimal at rest, vivid in response.** Chrome falls from 98 px to 28 px [01 §P1]. Nothing moves unless something happened. Ambient motion is capped at one element and stops after 60 s idle, giving 0 compositor frames [01 §P3]. *Resolves minimal vs alive:* the contrast between quiet writing and vivid navigation is what reads as alive.
2. **Life is state made visible.** Every new animation must map to a real signal: presence, sync, recency, a result, a key press. The attention budget allows ≤ 2 peripheral animations at once and ≤ 1 pulse per 4 s per source. Toasts are only for failures and actions the user must take [02 §1 P3-P5].
3. **Input is sacred; budgets are gates, not hopes.** Keystroke-to-paint p95 is ≤ 8.3 ms on a typical note and p99 ≤ 16 ms on a 200 KB note. No key handler awaits animation, network or AI. Every budget is enforced in CI, and any increase needs the owner's approval in the PR. *Resolves performance vs motion:* motion that cannot fit the budget is cut. The first candidate to cut is "ink settle" [01 §P5].
4. **One contract, many runtimes, shared vectors.** Ops, keymap, vim behaviour, the markdown dialect, sync glyph and rest states are each specified as data with conformance vectors. Every client's CI runs those vectors. Parity is proven by data, not by prose [02 P12, 08 P1, 09 Q2].
5. **The filesystem stays the source of truth; computed things are never written.** Writes come only from a user action or an explicit op, and are always minimal ranged edits. Query results, provenance, embeddings and indexes are derived and wiped with replicas. Opening, rendering or indexing a note produces zero CRDT updates [05 §d].
6. **AI is a peer, not a mode, and it is optional.** An agent edit arrives like a remote collaborator's: presence caret, remote flash, a changeset you can revert, a server-derived `ai:*` origin. Unconfigured AI leaves no empty space, upsell or disabled buttons [02 P8, P11].
7. **Security/LGPD first, by construction.**
   - Plaintext and the agent loop live together. Sealed books are client-only for ops, indexes and AI.
   - Shared books default to AI off.
   - Agents get scoped `lpk_` tokens, never full sessions.
   - Tainted runs must confirm their writes.
   - The zero-click image-exfiltration channel closes before any AI ships [04, 09 §d].
8. **Portable over novel.** lumi extends Obsidian-compatible markdown, Kanban and JSON Canvas instead of inventing formats. "Markdown on steroids" lives in the view and index layer, not in a new grammar [05 TL;DR].

---

## 2. Cross-team conflicts and resolutions

| # | Conflict | Positions | Resolution |
|---|---|---|---|
| C1 | **Migration numbering** | 04: reserve 0013–0019 for sealed books, AI from 0020. 08: golang-migrate skips lower numbers added later, so reserving breaks prod | **08 is right**: golang-migrate is verified in `main.go:30`. Number by merge order, with no gaps and a CI check that fails when a new number is ≤ max on `main`. Sealed books renumber at merge, which their spec already allows. Ratified in §5b, not asked. |
| C2 | **Card hash** | 04 `sha1-8`; 06/08 FNV-1a-32 | **FNV-1a 32-bit hex** over the raw card lines without EOL, plus an index hint `i`. No crypto import is needed in the planners, and collisions are resolved by the hint or return `409 ambiguous`. |
| C3 | **Name and home of the contract** | 04 `lumi-tools/1`; 05 "Lumi Ops"; 06 `SPEC-OPS` + `docs/phase3/vectors`; 08 `lumi-spec` submodule; 09 umbrella `conformance/`; 02 fixtures in web | **One registry, `lumi-ops/1`**, with one spec, `docs/SPEC-OPS.md`. The MCP tools, CLI verbs, palette/ex commands, App Intents and the server validator are all *generated* from it. 04's `lumi_board_move_card` becomes the MCP alias of `card.move`. Read ops (`note.read`, `board.read`, `outline`, `search`) are in the registry too. Location: owner question Q1. |
| C4 | **Ops implementation** | 05: Rust `lumi-core` everywhere. 08: native Go/TS/Swift planners plus vectors | **Native planners for ops.** Ops are about 1.5k lines of string surgery, and they sit on the AI/CLI critical path. Go lives in one cgo-free package shared by server and TUI, which takes us from 4 implementations to 3. Rust `lumi-core` is considered **only for the query evaluator**, decided by a spike at the start of wave 4 (Q14). |
| C5 | **Executor endpoint shape** | 06 `POST /notes/:id/ops`; 08 `POST /vaults/:vault/ops` | **`POST /api/vaults/:vault/ops`**, with `note` given per op. One request can batch ops across notes. Ops on one note are atomic (one yrs txn). Cross-note ops are insert-before-delete under one idempotency key and return `207` on partial failure. |
| C6 | **Changesets** | 04 `ai_changesets`; 08 generic `changesets` with stored inverse | **Generic `changesets`** for every headless op (AI, CLI, Siri, reader toggles). The planner returns `inverse` edits, so revert does not depend on yrs undo state. One table powers AI undo, CLI undo, `UndoableIntent` and the activity list. |
| C7 | **Origin tagging** | 04/09: add `ai-mcp`, `ai-mac`… to the allowlist. 06: `lumi:op:<user>`. 08: server-derived `op:*`/`ai:*` | **Origins are derived on the server from the credential and never read from a body**: `op:web|tui|apple|cli` and `ai:<runtime>`. An `lpk_` token can never claim `web`, and a session can never claim `ai:*`. The `/diff` allowlist stays as is. |
| C8 | **CLI exit codes** | 04 and 08 publish different tables | **One table (`lumi-cli/1`)**: 0 ok · 1 internal · 2 usage · 3 auth · 4 not_found · 5 conflict/stale_ref · 6 lineage_changed · 7 offline · 8 forbidden · 9 needs_confirmation · 10 rate_limited. The `--json` envelope is `{ok, data \| error:{code, message_pt, details}}`. |
| C9 | **"JS before first paint" budget** | 01 ≤ 140; 03 ≤ 120 hard / 90 goal; 08 ≤ 140 then ≤ 110; 09 ≤ 180 | 03 measured the honest metric: shell JS before the first book paints is **215 KB gz** today. The 206 KB figure is a stale entry chunk. **Gate: ≤ 180 KB at the end of wave 0, ≤ 140 KB at wave 1, ≤ 110 KB at the end of Phase 3.** Entry CSS ≤ 18 KB gz. The AI panel is ≤ 25 KB gz and is never loaded when AI is off. |
| C10 | **Keystroke budget** | 01 p95 ≤ 8 ms; 02/09 p95 ≤ 16 ms; 03 p99 ≤ 16 ms at 200 KB; 07 Mac ≤ 8.3 ms | **`docs/PERF-BUDGETS.md`**: p95 ≤ 8.3 ms on a 20 KB note (one 120 Hz frame), p99 ≤ 16 ms on a 200 KB note, on web and Mac. Today Live Preview alone costs 13.1 ms at 100 KB [03 a.2], so WP0.5 is a prerequisite for this gate. |
| C11 | **In-app AI writes** | 02: stream to a ghost layer, commit on accept under the user's undo. 04: auto-apply additive writes with an 8 s ghost diff and a separate AI undo | **Split by who started the change.** *User-invoked transforms* (`ga{motion}`, `:ai` on a range) are proposals: they stream to a ghost layer and commit once on accept, under the **user's** undo, because the user accepted them. *Agent-initiated writes* (conversation pane, MCP, Siri, server agent) apply live as a peer with an `ai:*` origin, a changeset and a separate "Desfazer alteração da IA". Destructive or tainted writes always confirm. Q15 confirms the default. |
| C12 | **Sprint file format** | 04: `sprints/<slug>.md` + `lumi-sprint:{…}`. 05: `type: sprint` + query boards. 06: folder + `project.md` + kanban sprint notes + `lumi: sprint` | **06's model**: a sprint is an Obsidian Kanban note. The frontmatter key is **`lumi: sprint`/`lumi: project`**, because `type:` collides with users' existing Obsidian keys. 05's query-board view arrives in wave 4 as an extra *view* over the same files. |
| C13 | **Task/card metadata syntax** | 05: Dataview `[due:: date]` canonical. 06: `@{date}` (Kanban-native) for due, `[est:: n]` for estimate | Readers accept every form (`@{d}`, `[due:: d]`, `📅 d`) and normalise to `due`. Only the *written* form is the owner's choice (Q11). Assignee is `@user` in either case. |
| C14 | **Reduce Motion** | 01: reduzido kills fades. 02: reduzido = ≤ 100 ms opacity dissolves. 09 test: "zero animations > 1 frame" | **02's definition wins.** Reduzido means no transforms, but opacity dissolves ≤ 100 ms are allowed, because feedback must stay perceivable. 09's motion test becomes "0 transforms, opacity only, ≤ 100 ms". |
| C15 | **Theatrical v2 moments** | 01: remove the book swing, parallax, double ring and working-view wordmark rotation. 02: cap them (swing −12°, none in suave) | Included in Q6. Recommendation: remove them. |
| C16 | **Recency signal** | 01: 0–2 px warmth bar. 02: 4 px static dot, accent for others' edits, ink-3 for your own | **One primitive: 02's static dot with 01's 24 h linear decay.** No motion; the life comes from the data changing. |
| C17 | **Key collisions inside Phase 3 proposals** | `gs` = sync/activity (02), lumi-widget source (05), swimlanes (06). `m` = vim marks (02) vs board meta keys (06). `x` = board toggle vs canvas cut | SPEC-KEYMAP allocates. `gs` = sync details plus agent activity (global). Swimlanes move to `gw`. In a lumi widget, jumping to the source fence moves to `gc`. Board-Edit `m*` = meta is a listed exception: marks exist only in text buffers. Board `x` = toggle (Q7), canvas `x` = cut, `gt` = toggle everywhere. |
| C18 | **Server agent (R4) timing** | 04: opt-in (P8). 08: only after `lpk_`. 09: web AI only via R4 | Ships **last in wave 3 (3b)**, off by default, only after `lpk_`, `ai_policy` and the eval suite are green (Q12). |
| C19 | **Embeddings** | 03: local opt-in in v1. 04: lexical now, local opt-in later. 08: defer to 3.2 | **Defer.** Lexical search (FTS + trigram + backlinks) ships in wave 2. Embeddings are decided on measured `ask` quality, are local-only, and are never cloud by default. See §6. |
| C20 | **Where vectors live today** | `bookstatus.cases.json` is copied by hand into 4 places; `wave1/vectors.mjs` is cited by the protocol but does not exist [09 §a] | Wave 0 recovers the CRDT V1–V10 vectors and moves every shared fixture into the single home chosen in Q1. The copies are deleted. |

---

## 3. Architecture (one picture)

```
 Callers          keys/mouse   palette/ex   lumi CLI   Claude Code    Siri/Shortcuts/    in-app AI      server agent
                  (web/Mac/TUI)             --json     (lumi mcp)     Spotlight/widgets  (Mac/TUI)      (R4, opt-in)
                       │            │          │           │               │                │               │
                       └────────────┴──────────┴─────┬─────┴───────────────┴────────────────┴───────────────┘
                                                     ▼
                     lumi-ops/1 registry (JSON Schema: name, args, cap, destructive, idempotent, kinds)
                     + conformance vectors (op→UTF-16 edits, inverse, concurrency pairs, non-BMP)
                                                     │
          ┌──────────────────────────────────────────┼──────────────────────────────────────────┐
          ▼                                          ▼                                          ▼
  Live clients plan locally                 Headless executor                          Local / sealed books
  TS lib/ops · Swift LumiKit/Ops            POST /api/vaults/:v/ops                    planned on the client
  one ydoc txn, local tracked origin        Go planner under room lock,                (TUI flock+rename; Mac/web
  0 RTT, works offline                      one yrs txn, idempotency key,              replica), never the server
                                            changeset+inverse, audit (names only)      (409 sealed_client_only)
          └──────────────────────────────────────────┼──────────────────────────────────────────┘
                                                     ▼
                         Y.Text (minimal ranged ops) → FS mirror → derived indexes
                         (note_search FTS+trgm, note_links, derived index ?after=N;
                          client index for sealed/local; Spotlight domain per vault)
```

- **Typed operations layer.**
  - The planner shape is the same everywhere: `plan(text, args) → {edits[] (UTF-16, ascending, disjoint), inverse[], result}`.
  - The MVP is 34 ops [06 §P1] plus the read ops [04 §P1], with ≥ 120 vectors including ≥ 10 concurrency pairs and ≥ 5 non-BMP cases [08 §P1].
  - Addressing:
    - cards by `{lane, h: fnv1a, i}`;
    - tasks by `^id` when present, otherwise by `(line text hash, occurrence)`;
    - canvas nodes by their `id`.
  - A stale address returns `409 stale_address` with a fresh read; the executor never guesses.
  - `^id` is written only when a card is promoted, put in a sprint or cross-linked.
  - Server prerequisite: a ranged-edit primitive `Doc.ApplyEdits` plus `Room.applyPlanned` [08 D1]. Today only whole-text diff exists (`crdt.go:397`).
- **Headless reads** use cheap GETs: `outline`, `structure` (ETag = SV hash), `search`, `backlinks`, `index?after=N`. Agents never pull Yjs state.
- **Frontmatter stays outside the CRDT.** `PATCH …/notes/:id {meta:{set,unset}}` takes allow-listed keys with per-key LWW and is also exposed as op `note.meta.set` [06 C3, 08 D5].
- **AI harness placement.** The rule is that the executor runs where the plaintext and the CRDT live, and the agent loop runs next to it [04 §P-arch].

  | Runtime | Order | Model access | Books | Notes |
  |---|---|---|---|---|
  | R1 `lumi mcp` (stdio) + `lumi` CLI | first (W3a) | the user's own Claude Code, on their own subscription | local + bound (token scope) | lumi never handles a model credential. Installed with `claude mcp add lumi -- lumi mcp`. Writes go through `/ops` or the local planner |
  | R2 Mac in-app | W3a | Foundation Models (on device), BYO Anthropic key in the Keychain, Ollama | all; sealed books local-only unless the per-book override is set | a `LumiToolExecutor` actor is shared with App Intents, the AI panel and the FM Tool bridge [07 §P1] |
  | R3 TUI `lumi ai` | W3a | BYO key, Ollama | local + bound | same Go executor as MCP |
  | R4 server agent → web panel | W3b, opt-in | admin-provided key, per-user budgets | non-sealed with `ai_policy=allowed` | no keys in the browser, ever (the CSP `connect-src https:` makes them exfiltratable) |

  - Model defaults:
    - `claude-opus-5-5` (adaptive thinking, effort medium) for agentic runs;
    - `claude-haiku-5-5` for titles, tags, summaries and re-ranking;
    - ≤ 20 tool calls per run;
    - prompt caching on a byte-stable tool list.
  - **lumi will not offer Claude.ai consumer-subscription OAuth for in-app inference** [04 §P4]. The owner's "OAuth de assinatura do Claude Code" request is met by R1: the subscription pays for the user's Claude Code, which drives lumi.
- **Trust and safety layer.**
  - Effective capabilities = `role ∩ lpk_ scope ∩ book ai_policy ceiling`.
  - Taint: once a run has read shared or external content, every later write must confirm and new remote URLs are blocked.
  - Consent is recorded per provider and per book in the `ai_consents` ledger.
  - Hard floor: `lpk_` can never touch members, roles, invites, `vault.manage`, `vault.delete` or admin [09 (c)4].
  - The CSP drops `img-src https:`; remote images become click-to-load, with an opt-in server image proxy [09 (c)3].
- **Language decision: LFM, not a new language** [05].
  - LFM = CommonMark 0.31 + GFM + the Obsidian conventions lumi already renders, pinned by ≥ 150 render-tree vectors.
  - On top of that: inline fields `key:: value`, anchors `^id`, and one programmable point, a ` ```lumi ` fence plus inline `` `= expr` ``.
  - Both are total and declarative: queries, expressions and templates, with no JS and no I/O.
  - Results are never written. Buttons, when they come, only call non-destructive `lumi-ops`, show a preview and run with the clicker's capabilities.
- **Structured work formats.**
  - Kanban stays Obsidian Kanban, with metadata as inline tokens shown as chips.
  - A project is a folder: `project.md` + `backlog.md` + `sprints/AAAA-S<ISOweek>.md`.
  - Burndown is derived from `✅`/`➕` stamps and estimates, with no history store.
  - A mind map is a *view* over a markdown outline.
  - Canvas stays JSON Canvas 1.0, adding spatial focus and `canvas.layout`.
  - Freehand ink is decided now (`.svg` notes, one stroke per line, `<img>`-only rendering) and built after Phase 3 [06 §P9].
- **Apple Intelligence.**
  - App Intents, Entities and App Shortcuts (14 intents) are thin adapters over `LumiToolExecutor`. They need no AI and no entitlement.
  - CoreSpotlight uses one domain per vault, so a wipe takes one call. Sealed books are never indexed.
  - Writing Tools edits are lowered through `RangedEdits.diffEdits`. Today a rewrite is a whole-range replace (`VimController.swift:439`), which breaks the minimal-ops rule.
  - Foundation Models is the free on-device provider, using typed `@Generable` drafts that are lowered to ops. Destructive tools are never given to the model.
  - Quick capture: MenuBarExtra, a global hotkey and a Services entry.
  - Personal-context Siri and Assistant schemas are optional extra metadata. No UX depends on them [07 §P2].

---

## 4. Roadmap

Sizes are in engineer-weeks (ew), rough: S ≤ 1, M 1–3, L 3–6. Teams: DES design/motion · UX ux/vim/psych · PERF perf/CS · AI ai-eng · LANG language · PM structured-work product · APL apple · GO go/server+TUI · WEB svelte · QA quality/security.

Each wave lands behind a flag (strangler [08 Q6]) and must meet the universal Definition of Done [09 §DoD]:
- the spec delta lands first;
- three-client parity, or a written exemption;
- the shared vectors pass;
- budgets do not regress;
- pt-BR copy;
- **the feature is complete with AI off.**

### Wave 0: Foundations, debt and gates (about 4 calendar weeks, ~14 ew, all in parallel)

| WP | Work | Owner | Deps | DoD | Size |
|---|---|---|---|---|---|
| 0.1 | Deploy refuses unless the submodule CI is green on the pinned SHAs | QA | — | a red submodule blocks `deploy.yml` (tested with a forced failure) | S |
| 0.2 | Migration policy and CI check; update SPEC-ESPELHO-SELADO §B16 | GO | — | a PR adding a migration ≤ max fails | S |
| 0.3 | Shared spec home (Q1): move bookstatus/kanban/canvas fixtures; recover CRDT V1–V9, add V10 (Writing Tools) and V17-ext (zero updates on open, render or index) | QA+GO | Q1 | all 4 repos read from the one source, the copies are deleted, the protocol §9 link is fixed | M |
| 0.4 | `PERF-BUDGETS.md` + size gate over the Vite manifest; vitest bench; `go test -bench` + benchstat; Mac `OSSignposter` + `LumiPerfTests`; nightly Playwright (`scripts/perf`) | PERF | Q3 | bundle and microbenchmarks block at > 10 %, e2e warns | M |
| 0.5 | Measured hot-path fixes: viewport-incremental Live Preview (13.1 → < 1 ms at 100 KB); per-document preview cache (382 → < 10 ms); drop the per-keystroke `COUNT` and eager `Text()/SV` in `commitLocked`; Kanban card memo and canvas culling; drop eager html/css/js grammars | PERF+WEB+GO | 0.4 | the benchmarks show the targets [03 b.2 #1-3,6; 06 P3] | M |
| 0.6 | Security quick wins: CSP `img-src` without `https:` (click-to-load), `connect-src` narrowed; `govulncheck` and `npm audit --audit-level=high` blocking; Writing Tools minimal-diff lowering | QA+WEB+APL | Q2 | an injection render makes 0 outbound requests; vector V10 passes on the Mac | S–M |
| 0.7 | Server ranged-edit primitive `Doc.ApplyEdits` + `Room.applyPlanned` (UTF-16 boundary, fuzzed) | GO | — | non-BMP vectors pass under `-race` | S |
| 0.8 | Web decomposition: split `VaultHomeView` (3,435 lines, 20 `$effect`s) into a shell plus `.svelte.ts` controllers; lazy `VaultSettingsModal` and modals; move marked/DOMPurify out of the shell; delete `legacy-session.ts` | WEB | 0.4 | no `.svelte` file over 600 lines; shell ≤ 180 KB gz; 95 test files green | L |
| 0.9 | Apple prerequisites (Q4): Team ID, Developer ID, notarization; macOS 26 target; SDK `[verify]` diff; ambient `repeatForever` → Core Animation ≤ 30 fps, paused when occluded; start splitting `AppState` | APL | Q4 | idle CPU ≤ 1 % focused, 0 % occluded (`xctrace`) | M |
| 0.10 | Headless quality harness: Playwright with the mock API (visual, motion, axe), Mac offscreen snapshots, Go fuzz and fast-check for the kanban/canvas/frontmatter/3-way parsers | QA | 0.4 | 2-theme smoke on PRs; full matrix nightly; fuzz 30 min clean | M |

**Exit criteria for wave 0:**
- every gate blocks in CI;
- shell JS ≤ 180 KB gz;
- the keystroke and Live Preview budgets are met on the corpora;
- no user-visible feature change except speed.

### Wave 1: Design system v3 and the interaction grammar, alive without AI (~6 calendar weeks, ~22 ew)

| WP | Work | Owner | Deps | DoD | Size |
|---|---|---|---|---|---|
| 1.1 | `DESIGN-LANGUAGE.md` v3: principles, the canonical spring table on all 3 clients (fixes the Mac mismatch), theatrical cuts (Q6), attention budget §6.11, Reduce Motion v2 (dissolves), vestibular caps | DES | Q5, Q6 | `LumiSpring`, `motion.ts` and `springParams` match a shared table test | S |
| 1.2 | `SPEC-KEYMAP.md` + `keymap.cases.json` (~250) + `vim.cases.json` (~300), run by all 3 CIs; fix `f`/`Space`/`K`/canvas `d`/canvas `hjkl`/TUI `ga`; allocate the C17 keys; one-release transition with a legend notice | UX+WEB+APL+GO | Q7 | the vectors are green on all 3; help, legend and palette are generated from the table | M |
| 1.3 | Zero-chrome shell (28 px margin line + corner dock), rest states (`rest.cases.json`), the lamp, the sync glyph (`syncglyph.cases.json`), presence ticks, recency dots, writable empty states | DES+WEB, then APL, GO | 0.8, 1.1, Q5 | 0 idle frames after 60 s; chrome ≤ 28 px; motion captures from `motion-frames.mjs` reviewed by the owner | L |
| 1.4 | Calm prose (rich as a setting), type v3 (4 sizes), 24-icon sprite, themes `lumi-noite`/`lumi-dia` with "Seguir o sistema", pt-BR copy pass (9+ English labels) | DES+WEB+APL+GO | Q5 | contrast tests cover 14 themes; 0 English UI labels | M |
| 1.5 | Space leader + which-key popup (400 ms), markdown text objects (`ih il ic ik iq i\| if`), motions (`]] ]t ]l`), `g>`/`g<`, `gt` | UX+3 clients | 1.2, Q7 | vim vectors pass; object resolution < 1 ms on a 5k-line note | M |
| 1.6 | Onboarding: three keyboard profiles and a 90 s "Primeiro livro" tour; normal-mode safety hint | UX+WEB+APL | Q7 | test with AI off and vim off | M |
| 1.7 | Accessibility: boards and canvas as grid/rotor with live announcements; Mac accessibility pass | UX+WEB+APL | 1.1 | axe 0 serious; VoiceOver labels unit-tested | M |
| 1.8 | LFM 1.0 render-tree vectors (≥ 150), pinning soft breaks | LANG+3 clients | 0.3, Q8 | all 3 renderers map to the tree | M |
| 1.9 | Mac: rope-backed UTF-16 vim buffer behind a flag; split-preview layout limited to the viewport; quick capture (MenuBarExtra, ⌃⌥Space, Services) | APL | 0.9 | keystroke p95 ≤ 8.3 ms at 100 KB; capture ≤ 100 ms | L |

**Exit criteria for wave 1:**
- the owner's verdict on motion captures, judged in motion and not from stills;
- shell ≤ 140 KB gz;
- the v3 flag becomes the default and v2 is scheduled for deletion.

### Wave 2: Operations layer and structured work (~7 calendar weeks, ~26 ew)

| WP | Work | Owner | Deps | DoD | Size |
|---|---|---|---|---|---|
| 2.1 | `SPEC-OPS.md` + the `lumi-ops/1` registry (34 write ops + read ops) + ≥ 120 vectors; CRDT protocol §14 "Operations" | PM+GO | 0.3 | the registry generates TS/Swift types and the MCP/CLI/ex surfaces | M |
| 2.2 | Go planners in the shared cgo-free package; the TUI deletes its `kanban/` and `canvas/` copies | GO | 2.1, 0.7 | vectors green; TUI goldens unchanged | M |
| 2.3 | Server `/ops` executor, idempotency, `changesets` (migration A), `outline`/`structure` GETs, PATCH meta, server-derived origins, `note.op` audit | GO | 2.2 | p95 ≤ 15 ms warm / ≤ 60 ms cold; revert vectors with a concurrent human edit | M |
| 2.4 | Web `lib/ops` and Swift `LumiKit/Ops`; rewire kanban, canvas, palette and ex; the reader toggle uses `/ops` (deletes the 8 s headless WS session in `editor-boot.ts:177-219`) | WEB+APL | 2.1, 2.3 | a local op takes ≤ 4 ms at 500 cards; `u` reverts it as one step | M |
| 2.5 | Card metadata tokens + chips, the `m*` keys, filter grammar (shared vectors) | PM+3 clients | 2.4, Q11 | filter ≤ 2 ms per keystroke at 500 cards | M |
| 2.6 | Projects, sprints and backlog (`sprint.create/plan/close`, burndown, WIP warning, `card.promote`) | PM+3 clients | 2.5, Q10 | burndown computed identically on 3 clients from one fixture | L |
| 2.7 | Structured views as vim buffers (counts, `.`, `yy/p`, `dd`, `V` later), canvas spatial focus, `ge` connect, `canvas.layout`, mind-map view | UX+PM+3 clients | 1.2, 2.4 | spatial-nav vectors; 60 fps at 1k nodes | L |
| 2.8 | Search + backlinks: Postgres FTS + trgm + unaccent (migration B), indexer off the typing path; client index for local and sealed books; the TUI stops walking the FS per keystroke; web palette search | GO+WEB+PERF | Q9 | search p95 ≤ 30 ms at 10k notes; index lag ≤ 2 s | M |
| 2.9 | CLI `lumi-cli/1`: `read/search/outline/board/op/task/card/append/changes/undo --json`, exit codes per C8 | GO | 2.3 | contract tests; no pt-BR prose to scrape | M |
| 2.10 | Apple App Intents, Entities and App Shortcuts over `LumiToolExecutor`; Spotlight with the LGPD policy (Q13); cross-note jumplist and global marks (all 3) | APL+UX | 2.4, Q13 | intent ≤ 300 ms local; one wipe call per vault, tested | L |

**Exit criteria for wave 2:**
- every structured mutation, in every client and the CLI, goes through `lumi-ops`;
- the planners pass the shared vectors in 3 languages;
- sprints work end to end with AI off.

### Wave 3: AI (3a ~6 weeks / ~20 ew; 3b ~3 weeks / ~8 ew)

| WP | Work | Owner | Deps | DoD | Size |
|---|---|---|---|---|---|
| 3.1 | `SPEC-AI.md`: harness skills (`summarize`, `ask` with `[[book/note#Lx-Ly]]` citations, `document`, `brainstorm`, `plan_sprint`, `write`), taint rule, consent copy; `lpk_` tokens with capguard intersection (migration C); `ai_policy` + `ai_consents` (migration D); feed `ai.changeset` | AI+GO+QA | 2.3, Q12, Q13 | the hard-floor denials are tested | M |
| 3.2 | `lumi mcp` (stdio, official Go SDK), with tools, prompts and resources generated from the registry; `--read-only`/`--book`; a Claude Code skill | AI+GO | 2.9 | start ≤ 50 ms; read ≤ 80 ms local; binary +≤ 3 MB | M |
| 3.3 | AI eval suite: executor vectors, 60 recorded model goldens, an injection corpus of ≥ 150 cases (must pass 100 %), a sealed-book egress proxy test | QA+AI | 3.1 | 100 % on safety tasks, both recorded and live | M |
| 3.4 | In-app AI grammar on Mac and TUI: `ga{motion}`, `gA` conversation pane, `:ai`, the proposal state, AI presence peer, the activity list in `gs`, changeset revert, a session-only provenance trace | UX+APL+GO | 3.1, 1.2, Q15 | ack ≤ 100 ms; 0 main-thread work; ≤ 4 updates/s | L |
| 3.5 | Mac providers: Foundation Models Tool bridge, BYO Anthropic key (Keychain), Ollama; Writing Tools protected ranges and live-peer deferral; Summarize/Ask intents; `NSUserActivity` | APL+AI | 3.4, Q12 | FM first token ≤ 250 ms; honest declines | L |
| 3.6 (3b) | Opt-in server agent R4 + lazy web AI panel (≤ 25 KB gz) + image proxy (per-book opt-in) | GO+WEB+AI | 3.3 green, Q12 | `409 sealed`; per-user budgets; two-user canary test | L |

**Exit criteria for wave 3:**
- Claude Code can perform every verb the owner listed (write, summarize, ask, create a canvas, tick a check, create a sprint, move a card, document, read) through `lumi mcp`, with minimal ops, attribution and revert;
- the app with AI off is byte-identical in bundle size and behaviour.

### Wave 4: LFM programmable layer (~6 calendar weeks, ~16 ew)

| WP | Work | Owner | Deps | DoD | Size |
|---|---|---|---|---|---|
| 4.0 | Evaluator spike: Rust `lumi-core` (WASM / staticlib / wazero) against a TS core with JSC/goja; decide using measured size, parity and team cost (Q14) | LANG+PERF | 1.8, 2.8 | WASM ≤ 120 KB gz, or the fallback is chosen | S |
| 4.1 | Derived book index (extraction vectors) served by `GET /index?after=N` and built on the client for sealed and local books; wiped with replicas | LANG+GO | 4.0, 2.8 | cold build ≤ 1.5 s at 10k notes in a worker | M |
| 4.2 | ` ```lumi ` read-only views (list, tasks, table, count, board), toggles from results through `task.toggle` | LANG+3 clients | 4.1 | query p95 ≤ 8 ms; 0 CRDT updates on render | L |
| 4.3 | `` `= expr` ``, templates (`{{date}}`, `{{prompt}}`), `:freeze`, a read-only Dataview subset, sprint chart views | LANG | 4.2 | determinism vectors (dates, collation, f64) pass on 3 clients | M |

Buttons bound to non-destructive ops come after Phase 3 (3.3 in 05's numbering). They are listed in §6.

**Critical path:** 0.3 → 2.1 → 2.2 → 2.3 → 2.9 → 3.2. Claude Code can drive lumi with real ops about 13 calendar weeks in. Waves 1 and 2 overlap: 2.1 and 2.2 start when 1.2 lands. Total: roughly 106 ew, about 6 months for a 4–5 agent team in parallel.

---

## 5. Consolidated owner questions

### 5a. Decisions that need you (ordered by what they block)

**Q1 · Where do the shared contracts and vectors live? (blocks W0)**
- (a) A new repo `ViniZap4/lumi-spec`, nested as a submodule at `spec/` in server, tui, web and apple. It follows the `third_party/y-crdt` precedent, and the Go planners live there.
- (b) The canonical copy in the umbrella `conformance/`, vendored into each repo with a checksum check.
- (c) Inside `lumi-server`.
- **Recommended: (a).** It keeps the TUI free of server dependencies and gives one place to bump. It means one more repo on both remotes.

**Q2 · Remote images and the CSP (blocks W0 security)**
- (a) Keep `img-src https:`.
- (b) Block remote images by default (click-to-load), with an opt-in server image proxy per book.
- (c) Block only on books with AI enabled.
- **Recommended: (b).** It closes a zero-click exfiltration channel that exists today, for humans and AI alike.

**Q3 · Performance contract (blocks W0 gates)**
- Reference hardware: M1 MacBook Air + the Zima host + a 4× CPU-throttled Chromium run.
- Supported sizes: notes up to 4 MiB hard, with Live Preview off above 1 MiB; books up to 20k notes / 500 MB.
- Gates: block on bundle size and microbenchmarks, warn on e2e frame metrics.
- Options: (a) accept as stated; (b) stricter (also a 2018 Intel Mac, or block on e2e); (c) looser (report only).
- **Recommended: (a).**

**Q4 · Apple platform posture (blocks W0.9 and most Apple work)**
- (a) Raise the minimum to macOS 26 and join the Apple Developer Program (US$ 99/yr) for Developer ID and notarization. The main app stays unsandboxed outside the Mac App Store; only the extensions are sandboxed.
- (b) Raise to macOS 26 without the program: no widgets, App Groups or notarization.
- (c) Stay on macOS 15 with about 40 `#available` gates.
- (d) (a) plus a Mac App Store build, which forces a sandboxed main app and breaks the shared `~/.config/lumi` login.
- **Recommended: (a).** Foundation Models, Spotlight-run intents, Liquid Glass and Mac controls all need macOS 26.

**Q5 · Chrome and colour of "Lumi 3" (blocks W1)**
- (a) Zero chrome (a 28 px margin line plus a hover corner dock), calm prose by default with "rica" as a setting, and interface auto-hide while writing on by default.
- (b) A slim 28 px top bar with the book and crumbs, calm prose, auto-hide opt-in.
- (c) Keep the top bar (merged with the note bar) and the rich prose.
- **Recommended: (a)**, shipped behind a flag and judged from motion captures.

**Q6 · Motion v3 (blocks W1)**
- (a) Adopt the new canonical spring table on all clients (overshoot ≤ 8 %). Remove the theatrical v2 moments: book swing, pointer parallax, double sync ring, wordmark rotation in the working view. Reduce Motion becomes ≤ 100 ms dissolves.
- (b) Keep web v2, fix the Mac to match, and cap the theatrical moments (swing −12°, none in suave).
- (c) Keep v2 as is.
- **Recommended: (a).**

**Q7 · Keyboard changes package (blocks W1)**
- Space becomes the vim leader (`Space Space` = palette).
- `f` = hint mode everywhere (page down moves to `Ctrl-f`).
- Board `x` stays "toggle done", with `gt` as the universal alias.
- `ga{motion}` becomes the AI operator (TUI accounts `ga` moves to `gb`).
- Canvas: `dd`/`x` delete and cut, `hjkl` moves spatial focus when a node is selected.
- First run asks for a profile (Vim / Teclado padrão / Me ensine), defaulting to Vim if skipped.
- Old keys keep working for one release.
- Options: (a) accept the package; (b) accept but keep `\` as the leader and `f` = page down in the reader; (c) no breaking key changes.
- **Recommended: (a).**

**Q8 · Soft line breaks in LFM 1.0 (blocks W1.8 vectors)**
- (a) Obsidian-like `breaks: true`, which is today's web behaviour. Pin it on Mac and TUI.
- (b) Strict CommonMark, where a soft break is a space (GitHub-like).
- (c) A per-book setting.
- **Recommended: (a).** Notes on Mac and TUI will reflow once.

**Q9 · Search and retrieval (blocks W2.8)**
- (a) Postgres FTS + trigram, on by default, for non-sealed books, with an env opt-out. A client index for local and sealed books. Embeddings deferred: decided later from measured `ask` quality, local-only, never cloud by default.
- (b) Same, but server indexing is opt-in per server.
- (c) Client-only indexes everywhere.
- **Recommended: (a).** The server already holds this plaintext.

**Q10 · Unit of work and project layout (blocks W2.6)**
- (a) Cards by default, promoted to a note on demand.
  - A project = a folder with `project.md` (`lumi: project`), `backlog.md` and `sprints/`, paths overridable.
  - Sprints last 2 weeks and are named `AAAA-S<ISO week>`.
  - `^id` is written only for promoted, sprint or cross-linked cards.
  - WIP limits warn and never block.
- (b) Every task is a note with frontmatter, and boards are queries.
- (c) Cards only, with a single `project.md` holding sprints as sections.
- **Recommended: (a).**

**Q11 · Written form of task and card metadata (blocks W2.5)**
- Readers accept all forms in every option.
- (a) An ecosystem mix: due `@{AAAA-MM-DD}` (Kanban-native), `@user`, `#tag`/`#p1`, `[est:: n]`, `✅ date`, `➕ date`.
- (b) Dataview fields for everything (`[due:: …]`, `[owner:: …]`), with `@{}` read as an alias.
- (c) Obsidian Tasks emoji everywhere.
- **Recommended: (a).** It renders natively in Obsidian Kanban, which is our board format, and the future LFM index reads it as-is.

**Q12 · Claude and provider strategy (blocks W3)**
- (a) Claude Code drives lumi through `lumi mcp`/CLI on the user's own subscription, plus BYO Anthropic key, Foundation Models and Ollama in-app on Mac and TUI. No consumer-subscription OAuth for in-app inference. No API key in the browser, ever. The web gets AI only through an opt-in server agent (off by default) in W3b.
- (b) Like (a), but without the server agent: no web AI in Phase 3.
- (c) Like (a), plus reading the user's `ant auth login` Console profile once policy is verified.
- **Recommended: (a),** with (c) added after you and legal verify Anthropic's current terms.

**Q13 · Data-egress policy for AI and system indexes (blocks W2.10 and W3.1)**
- Shared books: `ai_policy=off` until a book admin enables it, with a banner visible to members.
- Personal books: allowed after per-provider consent ("Sempre neste livro / Só desta vez / Não").
- Sealed books: on-device models only. Cloud requires a per-book override with a double confirm. Writing Tools is off by default. Never indexed by Spotlight.
- Spotlight on other books: titles + tags + the first 2 KB for books you own and local books, titles only for books others own, plus a per-book opt-out.
- Options: (a) accept; (b) stricter (sealed books never use cloud; Spotlight titles only); (c) looser (shared books allowed by default).
- **Recommended: (a).**

**Q14 · Programmable language scope and evaluator (blocks W4)**
- (a) LFM: no new language, one ` ```lumi ` fence plus `` `= expr` ``. Read-only queries in Phase 3, non-destructive buttons after it, op hooks deferred. Evaluator chosen by the W4.0 spike, with Rust `lumi-core` preferred.
- (b) Same scope, but commit now to a TS core (JSC on Mac, goja in Go) and avoid Rust authoring.
- (c) A new `.lumi` syntax (Markdoc/Typst-like).
- (d) No programmable layer, only conventions and UI.
- **Recommended: (a).**

**Q15 · How agent and AI edits land (blocks W3.4)**
- (a) Per-book setting, default "live peer":
  - agent writes (Claude Code, Siri, the conversation pane) apply live with presence, an activity list and per-change revert;
  - in-editor `ga`/`:ai` transforms are proposals you accept;
  - destructive or tainted writes always confirm, Siri included;
  - provenance is a session-only margin trace, never stored in files.
- (b) Every AI write is a proposal accepted in-app.
- (c) Auto-apply everything with undo.
- **Recommended: (a).**

### 5b. Decisions I am taking unless you object

- **Migrations:** numbered by merge order, with a CI check. Sealed books renumber when they merge (the alternative silently skips migrations in prod).
- **Ops:** native Go/TS/Swift planners plus vectors, not Rust. Hash is FNV-1a. Endpoint is `POST /api/vaults/:vault/ops`. Generic changesets kept for 30 days.
- **Vim:** three engines held together by conformance vectors. Replacing replit-vim gets revisited only if the vectors show divergence.
- **Themes:** keep all 12 (including the identity themes) and add `lumi-noite`/`lumi-dia` as the default, following the system.
- **Typeface:** system faces only for 3.0.
- **Mac extras:** haptics ("Tato") and Liquid Glass on 3 floating surfaces, both behind settings.
- **Web rollout:** strangler: a flag, then default after one release, v2 deleted after two.
- **Deploy gate:** checks the submodule CI commit statuses (falls back to running the tests if Gitea's status API is unreliable).
- **Apple CI:** stays GitHub-only, documented (disk is scarce).
- **CLI/MCP offline:** writes to bound books fail with exit 7 in 3.0 and are queued in 3.1. Remote HTTP MCP is deferred to 3.1.
- **AI identity:** a delegated user plus a scoped `lpk_` token, never a separate member.
- **AI evals:** nightly live runs capped at about 1M tokens.
- **Visual matrix:** full 12 themes × 3 widths × 2 schemes nightly, 2 themes on PRs.
- **Mermaid:** drop the `elk` and `cytoscape` layouts (−2 MB runtime cache).
- **Server:** adaptive group commit (≤ 4 ms under load).
- **Quick capture:** ⌃⌥Space, writing to `Inbox.md` per book (configurable), with parity through `lumi capture` and the web palette "Captura".
- **Siri and Shortcuts:** destructive intents allowed only with a confirmation dialog and `UndoableIntent`.
- **iOS/iPadOS/visionOS:** keep compiling; nothing ships in Phase 3.

---

## 6. Cut or deferred, and why

| Item | Decision | Why |
|---|---|---|
| A new markup language / `.lumi` extension, MDX components, Templater/DataviewJS-style JS | **Cut** | Portability (it prints as noise in Obsidian and GitHub), security (code inside federated notes) and the cost of three renderers [05]. |
| Claude.ai consumer-subscription OAuth for in-app inference | **Cut** | Not permitted for third-party apps [04 §P4]. Claude Code driving lumi through MCP serves the subscription case. |
| A BYO model key in the browser | **Cut** | Any XSS plus `connect-src https:` turns it into a billing and data incident [09 T6]. |
| Rust for the ops layer; unifying the three markdown parsers on `lumi-core` | **Cut for Phase 3** | Ops are on the critical path and small. Parser unification gets revisited after the LFM vectors measure the drift. |
| Moving frontmatter into the CRDT | **Cut for Phase 3** | It would change the mirror, federation `noteMeta2` and every client. Per-key LWW PATCH meta is enough. |
| Op hooks / automations; buttons on destructive ops; blocks that write automatically | **Deferred / never** | Observer-triggered writes duplicate on a CRDT (N clients make N writes). Buttons come after Phase 3, non-destructive only. |
| Freehand ink (`.svg` notes) | **Deferred to 3.1** | The format is decided now. The work comes after the op layer, and it needs a strict `<img>`-only renderer for XSS safety. |
| Capture wall, kanban multi-select `V`, swimlanes, velocity, Gantt, dependencies, time tracking, roadmaps | **Deferred** (the last four cut) | Scope creep toward Jira. They are views or ops that can come later without format changes. |
| Embeddings (any kind); cloud embeddings by default | **Deferred; cloud never by default** | Lexical search plus backlinks first. Embeddings leak content (inversion attacks), which raises LGPD issues. |
| Remote HTTP MCP with OAuth 2.1 | **Deferred to 3.1** | stdio covers Claude Code on the same Mac. Remote MCP needs its own threat review [09 T5]. |
| CLI/MCP offline write queue | **Deferred to 3.1** | It needs the base and epoch rules; a clean failure (exit 7) is safer for 3.0. |
| Live query evaluation on publish mirrors | **Deferred** | The public reader renders a code fallback; live evaluation costs bundle size. |
| Shipping on iOS/iPadOS/visionOS; Image Playground, Visual Intelligence, Live Activities; a Mac App Store build | **Deferred** | They don't ship today, and they would add a sandboxed main app or binary assets the text CRDT can't sync. LumiKit-first design keeps iOS cheap later. |
| A signature typeface; typing particles or sounds; new decorative ambient loops | **Cut (font revisited after measuring)** | Performance pillar and the attention budget. |
| Cutting the theme catalogue | **Rejected** | It is a shared contract across 3 clients and includes the identity themes. |
| Personal-context Siri and Assistant schemas as a dependency | **Not depended on** | They have shipped unevenly on macOS. They are adopted as extra metadata only; plain App Shortcuts must stand alone. |

---

## 7. Owner decisions (2026-11-26)

- **All recommended defaults in §5a (Q1–Q15) and every §5b decision are accepted.**
  - Q4 → **(b), revised by the owner the same day: macOS 26 without the Apple Developer Program.** Builds stay ad-hoc signed and are not notarized (first launch needs right-click → Abrir, as today). Out of Phase 3: widgets, App Groups and anything else that needs a provisioned entitlement (interactive widgets, Control Center controls, shared containers). Kept, because they need no paid program: App Intents / App Shortcuts / Siri, CoreSpotlight, Foundation Models, Writing Tools, MenuBarExtra quick capture, Services, Liquid Glass. Every App Intents and Spotlight WP must be verified on an ad-hoc-signed build; if an OS feature refuses ad-hoc builds, it is reported, not worked around.
  - Q12: in-app OAuth means the Anthropic Console OAuth profile, added once the terms are verified. Claude.ai subscription use goes through Claude Code driving `lumi mcp` / CLI.
- **The calendar is compressed.** The waves are dependency order, not calendar time. Every work package without a hard dependency runs in parallel with agent teams, and specs for later waves (keymap, design v3, ops, LFM vectors) are written during wave 0.
- **New: Zen mode ("Modo zen")**, on all three clients.
  - Extremely minimal: no bar, legend, status line or dock. On the Mac even the window's traffic lights are hidden, like iTerm2's hidden title bar.
  - Moving the pointer into the top-left corner reveals the traffic lights and the corner dock. They hide again after the pointer leaves (≈600 ms).
  - Toggle: `:zen`, the palette ("Modo zen"), `<leader>z`, and on the Mac the View menu (⌃⌘Z).
  - The setting persists per device. Reduce Motion makes the reveal a ≤ 100 ms dissolve.
  - The TUI hides the legend and status line, and shows them while a key prefix is pending or on `?`.
