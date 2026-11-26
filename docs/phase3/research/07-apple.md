# Phase 3 research 07: Apple platform (Apple Intelligence, Siri, SwiftUI)

Team: Apple platform (App Intents, Siri, Spotlight, Writing Tools, Foundation Models, SwiftUI/TextKit 2 performance).
Status: discovery, 2026-11-26. No code changed. Companion reports: `01-design.md` (motion v3, Liquid Glass),
`04-ai-harness.md` (tool contract `lumi-tools/1`, provider routing), `05-language.md` (`^id` anchors, sprint
conventions), `06-structured-work.md`.

**Thesis.** The Mac app should be the most "alive" lumi client because the OS does half of the work for free:
Spotlight, Siri, Shortcuts, Writing Tools, widgets and an on-device model. Build that integration as a thin adapter
over **one Swift executor of `lumi-tools/1`** in LumiKit, so that App Intents, the in-app AI panel, Foundation
Models tools and the CLI all run the same audited code path. Nothing here needs AI to be configured: Spotlight,
App Shortcuts, quick capture, widgets and the motion work make the app feel alive with AI switched off. Two things
block a large part of this, and neither is code. The app is unsigned and unsandboxed (no Team ID), and the
deployment target is macOS 15.

Legend: **[verify]** means an API or behaviour we are not certain exists in that exact form or on macOS. Confirm it
against the Xcode 27.2 SDK on the owner's Mac (`xcodebuild -version` → Xcode 27.2, host macOS 27.2.1) before a spec
depends on it. Anything announced at WWDC26 (June 2026) is likely incomplete in our knowledge, so the SDK diff is the
first task of the slice.

---

## (a) Current state, with evidence

### Size and shape

| Item | Evidence |
|---|---|
| 83,174 Swift lines across `Sources/`, `App/`, `Tests/`; 1,033 `@Test` cases in 103 test files | `find … \| xargs wc -l`; `grep -rho "@Test" Tests` |
| App target: 13,596 lines, one `@Observable final class AppState` with 58 stored vars, read by 29 views via `@Environment(AppState.self)` | `App/Sources/AppState.swift:13-15` |
| Deployment targets: macOS 15, iOS 18, visionOS 2; Swift 6 strict concurrency | `Package.swift:6-9`, `project.yml:5-8,15-16` |
| visionOS links no CRDT (yswift has no visionOS slice), so it falls back to text-diff saves | `Package.swift:27-37` |
| iOS/visionOS: compiles, with 24 files carrying `os(iOS)` branches and a UIKit document view (`MarkdownDocumentView+UIKit.swift`). Not shipped: releases are a macOS DMG only (CLAUDE.md, Releases) | grep |
| Entitlements file is an **empty dict**: no App Sandbox, no App Groups, no Keychain access groups | `App/Resources/Lumi.entitlements` |
| Signing: `DEVELOPMENT_TEAM: ""`, DMG ad-hoc signed and not notarized | `project.yml:20`, CLAUDE.md |
| Info.plist: `lumi://` scheme and one exported UTType `com.vinizap.lumi.note-ref`. No `NSServices`, no document types | `App/Info.plist` |
| Scenes: one `WindowGroup`, menus via `.commands`, no `MenuBarExtra`, no `Settings` scene | `App/Sources/LumiApp.swift:31-104` |

### Apple Intelligence / system integration today

| Capability | State | Evidence |
|---|---|---|
| App Intents / App Entities / App Shortcuts | **none** | grep `AppIntent\|AppEntity` returns nothing |
| CoreSpotlight | **none**. Search is in-process only (`VaultSearch`, `FuzzyMatch`) | `Sources/LumiKit/Search/VaultSearch.swift` |
| NSUserActivity / Handoff / on-screen entity | **none** | grep |
| Widgets, controls, Live Activities | **none** (no extension targets in `project.yml`) | `project.yml:23-` |
| Foundation Models | **none**, and it cannot be: the macOS 15 target is below the macOS 26 floor | `Package.swift:8` |
| Writing Tools | **enabled** (`writingToolsBehavior = .default`, gated on macOS 15.2) in the vim editor and the plain editor | `Sources/LumiUI/Editor/VimTextViewBridge.swift:112-114`, `PlainTextEditor.swift:34` |
| Writing Tools → CRDT | Its edits go through `shouldChangeText` → `pendingExternalEdit` → `didChangeText` → `VimController.applyExternalEdit`, which commits **the whole replaced range as one op** without diffing | `VimTextViewBridge.swift:659-684`, `Sources/LumiUI/Editor/VimController.swift:439-460` |
| A minimal-diff helper already exists and is not used on that path | `RangedEdits.diff` / `diffEdits(maxD: 400)` | `Sources/LumiKit/Structured/RangedEdits.swift:37,93` |
| Writing Tools protected ranges (frontmatter, code, anchors) | not implemented | grep `writingTools` returns only the two setters |
| Writing Tools vs live remote edits | no handling of `isWritingToolsActive`; remote CRDT updates keep mutating the storage during a rewrite session | grep |

Verdict: lumi is invisible to the OS today. You can't find a note from Spotlight, ask Siri for one, run an action
from Shortcuts, or capture a thought without opening the window.

### Data model readiness for entities

- **Books** have stable ids in `BooksRegistry` (`Sources/LumiKit/Books/BooksRegistry.swift:73-75`), which is good.
  The registry is a non-actor `final class` (`:13`) that the app owns. Intents need a concurrency-safe entry point.
- **Notes** have frontmatter ids or paths. Bound notes have `crdt_epoch`, which is good.
- **Kanban cards and tasks have no stable identity.** `KanbanCard` is addressed by `index`/`lane` and UTF-16
  offsets (`Sources/LumiKit/Structured/Kanban/Kanban.swift:20-41`). An `AppEntity` id must survive reorders and
  concurrent edits. Use the harness's content-addressed refs (`card_ref = lane/idx/sha1-8`, `04-ai-harness.md:85`)
  and prefer the `^id` anchors from `05-language.md` P4 when present. Siri sees an entity that went stale as
  "Não encontrei esse cartão", and never as a silent edit to the wrong card.
- **Sprints don't exist** as a model yet (`06-structured-work.md` item 4; `05-language.md` P8 proposes
  `type: sprint`). The `SprintEntity` below depends on that convention.
- **Sealed books don't exist yet** (grep for `sealed` finds only a Kotlin keyword list in `CodeHighlighter.swift:89`).
  Design for them now (SPEC-ESPELHO-SELADO §B).
- Replicas already handle LGPD well on Apple: `isExcludedFromBackup` and
  `.completeFileProtectionUntilFirstUserAuthentication` (`Sources/LumiKit/Offline/ReplicaStore.swift:463,574-578`).
  The Spotlight index must reach the same bar.

### Performance and motion evidence

| Finding | Evidence | Cost |
|---|---|---|
| Ambient loops are **SwiftUI `repeatForever` animations**, which SwiftUI evaluates in-process every display frame (120 Hz on ProMotion) for the life of the view: `LivingGradient` (48 s and 61 s drifts), `Breathing`, the command-line cursor, a note-pane sweep, the sync dot | `Sources/LumiUI/Design/Moments.swift:198,373,376`; `VimCommandLineOverlay.swift:45`; `App/Sources/Shell/NotePanes.swift:138`; `App/Sources/BookStatusViews.swift:42` | Steady wakeups and frame commits on an idle book home. This is the opposite of "fast and calm". Not yet measured: needs an Instruments run (see P9) |
| Reduce Motion is honoured: there is a 3-level `LumiMotion` policy (`reduced/gentle/full`, `ambient` only at `full`) plus a deterministic test clock | `Sources/LumiUI/Design/LumiSpring.swift:117-118,160-166` | good foundation |
| **Full-document TextKit 2 layout** for split-preview scroll sync: `ensureLayout(for: tcm.documentRange)` | `Sources/LumiUI/Markdown/Document/MarkdownDocumentInteraction.swift:76` (called from `:205`, `MarkdownReading.swift:114`) | Defeats viewport layout; O(document) on every sync recompute. A 5k-line note pays it all at once |
| `frame(of:)` lays out from the document start up to the target | `MarkdownDocumentInteraction.swift:95` | O(position) |
| Syntax highlighting is incremental (dirty range only) | `VimTextViewBridge.swift:679-681` | good |
| Highlights use TextKit 2 rendering attributes, not storage edits | `VimTextViewBridge.swift:708+` | good |
| No signposts and no performance tests anywhere | grep `OSSignposter\|os_signpost\|measure(` in Swift returns nothing | budgets are unenforceable today |
| Spring tables differ between Mac and web/TUI | `LumiSpring.swift:18-34` vs `01-design.md` §1.5 | owned by the design team (P5 there) |

---

## (b) Proposals, ranked by impact/effort

| # | Proposal | Impact | Effort | Min OS | Needs AI? |
|---|---|---|---|---|---|
| P0 | **Platform prerequisites**: Apple Developer Team ID, Developer ID signing + notarization, hardened runtime; decide the sandbox posture; raise the target to macOS 26 or gate with `#available` | enabler | S (money + config) | — | no |
| P1 | **`LumiToolExecutor` actor in LumiKit** (Swift runtime of `lumi-tools/1`) that intents, the AI panel and Foundation Models tools all call | high | M | 15 | no |
| P2 | **App Intents + App Entities + App Shortcuts** (Siri, Shortcuts, Spotlight actions, Action button) | high | M | 15 (base), 26 (Spotlight actions, snippets) | no |
| P3 | **CoreSpotlight indexing** with an LGPD-aware policy, `IndexedEntity` linkage, wiped on revoke | high | M | 15 | no |
| P4 | **Writing Tools done right**: minimal ranged ops, protected ranges, coexistence with live peers, sealed-book policy | high | S | 15.1 | Apple Intelligence |
| P5 | **Quick capture**: `MenuBarExtra` + global hotkey + Services menu ("Enviar para o Lumi") | high | S | 13 | no |
| P6 | **Foundation Models provider** for the harness: on-device, free, private, offline | high | M | 26 | yes (local) |
| P7 | **Interactive widgets + Control Center controls** (today's tasks, sprint ring, quick capture) | medium | M (L if sandbox work is needed) | 14 / 26 | no |
| P8 | **On-screen awareness**: `NSUserActivity` + `appEntityIdentifier` for the focused note, so "resume isto" acts on what you're reading | medium | S | 15.x **[verify]** | Siri |
| P9 | **Performance gates**: signposts, `XCTOSSignpostMetric` tests, idle-CPU and typing-latency budgets in CI | high (enabler) | S–M | — | no |
| P10 | **Ambient motion off the main thread**: Core Animation / Metal with explicit `CAFrameRateRange`; remove steady-state `repeatForever` | high | M | 15 | no |
| P11 | **Liquid Glass + ProMotion materiality** (owned with design P12) | medium | M | 26 | no |
| P12 | Image Playground (canvas node illustration), Visual Intelligence, Live Activities | low | — | — | — (defer, see below) |

Delivery order: P0 → P9 → P1 → (P3, P5, P4) → P2 → P10 → P6 → P8 → P7 → P11. P9 comes first so that every
later slice is measured.

### P0. Platform prerequisites (blocks P2 partially, P7 fully, notarization always)

- **Team ID.** App Groups on macOS are prefixed with the Team ID, and widget/control extensions must be sandboxed
  and share data through an App Group container. Keychain sharing between the app and an extension needs a
  `keychain-access-groups` entitlement. None of this works with ad-hoc signing **[verify for local-only widgets]**.
  App Intents, App Shortcuts, Spotlight, Writing Tools and Foundation Models need **no** entitlement. They work
  today on an ad-hoc build, so P1–P6 are not blocked.
- **Sandbox posture.** The main app is not sandboxed. It reads `~/.config/lumi/{accounts,books}.yaml` and arbitrary
  book folders, which the shared Mac login with the TUI depends on (CLAUDE.md, Auth). Recommendation: **keep the
  main app unsandboxed** (Developer ID, outside the Mac App Store), and sandbox only the extensions. The app writes
  a small **widget snapshot** (`group.<TEAM>.lumi/snapshot.json`, titles/counts only, no bodies, ≤ 64 KB) that
  extensions read. Extensions never get tokens. A widget button runs an `AppIntent` that executes **in the app
  process** (`openAppWhenRun = false`; the app is launched hidden if needed) **[verify macOS behaviour]**.
- **Deployment target.** Recommendation: **move the Mac to macOS 26** in Phase 3 and keep iOS/visionOS where they
  are. Reasons: Foundation Models, Spotlight-run App Intents, `NSWritingToolsCoordinator`, `glassEffect` and
  `ControlWidget` on Mac all need 26, and the owner is the main user on 27.2. The alternative is ~40 `#available`
  gates and two UI paths to QA. This is a real owner decision (Q1).

### P1. One executor, many front doors

```
Siri / Shortcuts / Spotlight / widgets ─┐
In-app AI panel (any provider) ─────────┼─▶ LumiToolExecutor (actor, LumiKit) ─▶ local FS  | bound: SessionPool/NoteSyncSession
Foundation Models Tool bridge ──────────┤        lumi-tools/1 vectors (shared)           | sealed: only when unlocked
lumi:// and `lumi open` ────────────────┘
```

- `actor LumiToolExecutor` exposes typed Swift functions that mirror `lumi-tools/1`: `toggleTask(book:note:taskRef:checked:)`,
  `moveCard(...)`, `createNote(...)`, `append(...)`, `readNote(...)`, `search(...)`, `createSprint(...)`, `canvasAdd(...)`.
  It returns `{changesetID, diffSummary, newBase}` or a typed error (`staleRef`, `lineageChanged`, `forbidden`,
  `sealedLocked`, `offlineQueued`).
- **Write path for bound books.** If a live session for that note is in `SessionPool`, apply there (ranged ops,
  one undo group, visible remote-edit flash for peers). Otherwise open an ephemeral `NoteSyncSession`: join empty,
  wait for SyncStep2 (CRDT protocol join rules), apply, wait for the state-vector ack (≤ 3 s), then close. Offline,
  write to the replica and surface "Pendente". **Never** fall back to replace-all `/content` writes.
- **Capability check before every write**, mirroring the server: a Viewer token yields `forbidden` locally and
  never reaches the socket's `4403`.
- **Conformance**: run the shared `lumi-tools/1` vectors in `LumiKitTests`, the way the `bookstatus` fixture is
  shared today.
- AppState stops being the only path to data. It becomes a client of the executor too, which keeps intents and UI
  consistent.

### P2. App Intents, App Entities, App Shortcuts

**Entities** (all `Sendable` structs, display text in pt-BR):

| Entity | Id | Query | Indexed | Notes |
|---|---|---|---|---|
| `BookEntity` | registry book id | `EntityStringQuery` + suggested (recent) | yes | Sealed books are listed only while unlocked; their title appears as "Livro selado" otherwise |
| `NoteEntity` | `book/noteID` (+ epoch in a property) | `EntityStringQuery` over `VaultSearch`; `EntityPropertyQuery` (tag, folder, updated) | yes (`IndexedEntity`, macOS 15) | `Transferable` as `.plainText` / `.utf8PlainText` and the lumi note-ref UTType |
| `TaskEntity` | `task_ref` (anchor if present) | `EntityQuery` scoped to a note or "hoje" | no (volatile) | `checked` is a `@Property` |
| `CardEntity` | `card_ref` (anchor if present) | scoped to a board | no | `lane` is a `@Property` with a dynamic `LaneEntity` options provider |
| `LaneEntity` | `board/laneIndex/title-hash` | `DynamicOptionsProvider` | no | |
| `SprintEntity` | sprint note id | open sprints | yes | Depends on `05-language.md` P8 |
| `CanvasEntity` | note id of a `.canvas` | string query | yes | |

**Intents** (v1, 14). Each one is a few lines over P1:

`CreateNoteIntent`, `AppendToNoteIntent` (the quick-capture core), `OpenNoteIntent` (`openAppWhenRun`),
`SearchNotesIntent` (returns `[NoteEntity]`), `ReadNoteIntent` (returns text; blocked on sealed books unless
unlocked), `ToggleTaskIntent`, `ListTasksIntent` (open/today), `AddCardIntent`, `MoveCardIntent`,
`CreateSprintIntent`, `SprintStatusIntent`, `CreateCanvasIntent` (from a list of strings → auto-layout nodes),
`SummarizeNoteIntent` and `AskBookIntent` (both only when an AI provider is configured; they are hidden from
`AppShortcutsProvider` otherwise, through a parameterized `isDiscoverable` or by registering the shortcut
conditionally **[verify]**).

- **Destructive or wide** intents (delete note, move many cards, close sprint) set `requestConfirmation` with a
  dialog that shows the exact effect ("Vai mover 4 cartões para Feito"). This is the same rule as the language
  team's button preview (`05-language.md` §P8).
- **Undo.** Every write returns a changeset id. Add `UndoableIntent` **[verify, macOS 26]** so that "desfazer"
  in Shortcuts or Siri reverts exactly that changeset as an inverse ranged op, scoped to the local user's origin.
- **App Shortcuts** (`AppShortcutsProvider`, max 10). Phrases in pt-BR and en, with `\(.applicationName)`:
  "Anotar no \(.applicationName)", "Minhas tarefas de hoje no \(.applicationName)", "Abrir \(\.$note) no
  \(.applicationName)", "Mover \(\.$card) para \(\.$lane)", "Como está a sprint no \(.applicationName)".
- **Spotlight actions (macOS 26).** App Intents are runnable from Spotlight with parameters. This is the
  biggest keyboard-first win: ⌘Space → "anotar compra de café" without opening lumi. Requires shipping entities
  and App Shortcuts; no extra API. **[verify that parameter entry and the "quick keys" behaviour are in the
  27.2 SDK]**.
- **Interactive snippets** (`SnippetIntent`, 26) **[verify]** for `SprintStatusIntent` and `ListTasksIntent`:
  a small SwiftUI card with tick buttons that run `ToggleTaskIntent`. Only render it when the result has ≤ 7 rows.
- **Assistant schemas** (`@AssistantIntent(schema:)`, `@AssistantEntity(schema:)`). The domains Apple announced
  include `.wordProcessor`, `.whiteboard`, `.journal`, `.files`, `.reader` **[verify which domains exist on
  macOS and their exact schema names]**. Map `NoteEntity` → word-processor document, `CanvasEntity` →
  whiteboard board, and quick capture → journal entry, only where the shape matches. Personal-context Siri
  (in-app actions, on-screen awareness) has shipped late and unevenly across OS versions. **Do not make any UX
  depend on it.** Schemas are cheap metadata, so adopt them, but the plain App Shortcuts must work on their own.
- **Packaging.** Put intents and entities in a new `LumiIntents` target that depends on LumiKit and register it
  with `AppIntentsPackage` so a future extension can reuse it. App Intents metadata extraction from SwiftPM/static
  libraries was only added in recent Xcode **[verify on Xcode 27.2]**. If it is not supported, the intents
  live in the app target and the entities in LumiKit.
- **Budgets**: an intent that touches a local book returns in ≤ 300 ms p95; a bound book with a warm session in
  ≤ 500 ms; a cold ephemeral session in ≤ 1.5 s. Spotlight entity queries take ≤ 50 ms (in-memory index, no disk
  scan).

### P3. CoreSpotlight with an LGPD policy

- `CSSearchableIndex(name: "lumi")`. `domainIdentifier = "<server>|<user>|<vault>"` (or `local|<bookID>`), so
  revoking access costs **one** `deleteSearchableItems(withDomainIdentifiers:)` call. `uniqueIdentifier =
  "<domain>|<noteID>"`. Link entities with `IndexedEntity` / `CSSearchableItemAttributeSet(…)` +
  `associateAppEntity` **[verify exact API name]** so a Spotlight hit opens the note through `OpenNoteIntent`
  and gets the semantic-index benefit.
- **Incremental**: batch with `beginIndexBatch` / `endIndexBatch(expectedClientState:newClientState:)` storing
  the feed `head` (local books: an FS change token). Catch-up drives reindexing: `vault.head` → `/changes?after=N`
  → reindex only the changed notes. Budget: initial index of 10k notes in under 60 s at `.utility` QoS, idle CPU
  return to 0 within 2 s, and ≤ 30 MB resident during indexing.
- **What gets indexed, by default** (owner decision Q3):

| Book kind | Title | Tags/folder | Body | Notes |
|---|---|---|---|---|
| Local | yes | yes | first 2 KB plain text | the user's own disk |
| Bound plaintext (owner or member) | yes | yes | **first 2 KB plain text** | co-members' text lands in an Apple-system index on this device |
| Mirror (read-only) / publish | yes | yes | yes | |
| **Sealed** | **no** | **no** | **no** | not even titles, until a per-book opt-in that allows titles only |

- **Wipe** on sign-out, `session.ended`, `vault.revoked`, book unlink and the "Apagar dados deste Mac" action. These
  are the same triggers as the replica wipe (CLAUDE.md, Offline). Covered by tests that use a fake index protocol.
- In-app search can later use `CSUserQuery` (macOS 15) for semantic results over the same index **[verify on
  macOS]**. That would give "busca por significado" with no AI provider configured and no embeddings of our own.

### P4. Writing Tools, done right (S effort, visible quality)

1. **Minimal ops.** In `VimController.applyExternalEdit` (`:439`), when `edit.length + edit.replacementLength >
   64`, lower the edit through `RangedEdits.diffEdits(old, new, maxD: 400)` before `commitLocal`. A paragraph
   rewrite that changes 3 words then sends 3 small ops instead of one paragraph-sized replace. That follows the
   CRDT rule "minimal ranged ops" and keeps a peer's concurrent typing in that paragraph from being clobbered. Add
   a test vector for it.
2. **Protected ranges.** Implement the `NSTextViewDelegate` Writing Tools ignored-ranges callback (macOS 15.1)
   **[verify exact selector]** to exclude frontmatter, fenced code, math, `^id` anchors, `key:: value` fields and
   wiki-link targets. A rewrite must never "fix" `[[Sprint 12]]` into prose.
3. **Live peers.** Between `textViewWritingToolsWillBegin` and `…DidEnd` (`isWritingToolsActive`), integrate remote
   updates into the CRDT but defer them on the text surface for up to 10 s, then rebase the surface. If a remote
   op touches the range being rewritten, end the session in panel mode with "O texto mudou enquanto a IA
   reescrevia". When peers are present, set `writingToolsBehavior = .limited` (panel, no inline replacement).
4. **Structured views.** Kanban and canvas render custom SwiftUI, not an `NSTextView`. They get Writing Tools
   only through `NSWritingToolsCoordinator` (macOS 26) **[verify]**. Defer this: rewriting cards is better
   done with `lumi_board_update_card` from the harness.
5. **Sealed books**: `writingToolsBehavior = .none` by default, because some Writing Tools features can use
   Private Cloud Compute and optional third-party extensions. Owner decision Q4.
6. Vim: Writing Tools is reachable from the context menu and the Edit menu. Add `:rewrite` / `:proofread` ex
   commands that call `showWritingTools(_:)` on the current visual selection **[verify the AppKit API name]**,
   for keyboard parity.

### P5. Quick capture: the cheapest "alive"

- A `MenuBarExtra("Lumi", systemImage: …)` window with one text field: Enter appends to the inbox note of the
  default book through `AppendToNoteIntent`, and ⌘Enter opens the book picker. It shows today's open tasks
  (≤ 5) with tick boxes. **The menu-bar icon breathes once when a synced change arrives**, through one Core
  Animation opacity animation; under Reduce Motion it uses the static dot.
- A global hotkey through Carbon `RegisterEventHotKey`, which needs no Accessibility permission. Default
  ⌃⌥Space (Q5). The panel opens in ≤ 100 ms (pre-warmed `NSPanel`, `.nonactivatingPanel` so focus returns to
  the previous app).
- **Services**: an `NSServices` entry "Enviar para o Lumi" (selected text from any app → append with a source
  link). This works only for an unsandboxed app, which fits P0.
- Share extension: defer. It needs a sandboxed extension, so it waits for P0.

### P6. Foundation Models as the free local provider

- `import FoundationModels`, gated on `#available(macOS 26, iOS 26, visionOS 26)` and
  `SystemLanguageModel.default.availability == .available`. The unavailable reasons (`deviceNotEligible`,
  `appleIntelligenceNotEnabled`, `modelNotReady`) map to the pt-BR copy in settings, for example "Ative a Apple
  Intelligence nos Ajustes do Sistema".
- **Tool bridge**: one `struct` per read-only or additive `lumi-tools/1` tool, conforming to `Tool` with
  `@Generable` arguments (`@Guide` for enums such as lanes). `call(arguments:)` calls `LumiToolExecutor`.
  **Destructive tools are never handed to the on-device model.** Keep ≤ 8 tools per session: tool schemas count
  against the context.
- **Context is small**, roughly 4k tokens **[verify the current limit; check `contextSize` if exposed]**.
  Route only these to it: summarize ≤ 1 note (with chunk-and-merge for longer notes), titles/tags
  (`SystemLanguageModel(useCase: .contentTagging)`), "turn this list into a board", "make a sprint from these
  tasks", and Q&A over ≤ 3 retrieved notes. Anything bigger goes to the configured cloud provider only with
  consent, or is declined with a clear message (`04-ai-harness.md` §229, §261).
- `@Generable` output types (`SprintPlan`, `BoardDraft`, `CanvasDraft{nodes, edges}`) give typed, schema-valid
  structures. The executor then lowers them to ranged ops, so the model never emits raw JSON Canvas text.
- **Streaming** with `streamResponse` goes into a **ghost layer** and never into the CRDT. Commit per paragraph on
  accept (≤ 4 updates/s, `04-ai-harness.md` §205). Call `session.prewarm()` when the AI panel opens. Budget:
  first token ≤ 250 ms p50 on M1, and zero work on the main thread.
- **Sealed books**: allowed by default, because the inference runs on device and no bytes leave the Mac.
- Handle `exceededContextWindowSize` and guardrail errors as normal UX states, never as crashes.

### P7. Widgets and Control Center

- WidgetKit (macOS 14 interactive): **Hoje** (open tasks with tick buttons → `ToggleTaskIntent`), **Sprint**
  (ring of done/total plus days left), **Captura** (button → opens the P5 panel). Timelines are reloaded by the
  app (`WidgetCenter.reloadTimelines`) on feed `vault.head`, coalesced to ≤ 1 per 30 s. Widgets read only the
  App Group snapshot, never tokens or bodies. Sealed books are excluded.
- `ControlWidget` (Control Center / menu bar on macOS 26 **[verify Mac support]**): "Nova nota" and "Captura".
- **Live Activities: no.** They are iPhone-first (ActivityKit is iOS); on macOS 26 they only mirror from an iPhone.
  Revisit when iOS ships.

### P8. On-screen awareness and continuity

- The focused note publishes an `NSUserActivity` (`com.vinizap.lumi.note`) with `appEntityIdentifier` set to the
  `NoteEntity` id **[verify availability on macOS]**, `isEligibleForSearch = false` (Spotlight comes from P3) and
  `isEligibleForHandoff` only for bound books (local paths don't exist on other devices). Sealed books publish no
  activity. Siri, Shortcuts ("Resumir a nota atual") and future system features can then target "this note".

### P9. Performance gates (do first)

- `OSSignposter` intervals: `keystroke→surface`, `remote update→surface`, `pane open`, `explorer open`,
  `spotlight batch`, `intent execute`. Add `XCTOSSignpostMetric` / `XCTCPUMetric` tests in a new `LumiPerfTests`
  target, run on a fixed 5k-line fixture note.
- **Budgets (Apple Silicon M1 baseline, 120 Hz panel)**:

| Metric | Budget |
|---|---|
| keystroke → glyph on screen | ≤ 8.3 ms p95 (one 120 Hz frame); never > 16 ms |
| remote op → surface | ≤ 16 ms p95 for ≤ 1 KB ops |
| frame time during spring transitions | ≤ 8.3 ms, 0 hitches > 2 frames per transition |
| idle CPU, window focused, book home with ambient on | ≤ 1 % of one core |
| idle CPU, window unfocused or occluded | 0 % (ambient paused via `NSWindow.occlusionState` / `controlActiveState`) |
| cold launch → last note editable | ≤ 600 ms |
| resident memory, 1 book open, 3 panes | ≤ 250 MB |
| split-preview scroll-sync recompute on a 5k-line note | ≤ 4 ms (fix `MarkdownDocumentInteraction.swift:76`: compute block tops lazily for the viewport ± 1 screen, and cache by fragment) |

- SwiftUI invalidation: split `AppState` reads behind small `@Observable` sub-models (`ShellUIState`,
  `PaneState`, `BookSessionState`) so typing never invalidates the explorer, legend or chrome. Verify with the
  SwiftUI instrument ("view body updates"): **0 body updates outside the editor view per keystroke**.

### P10. Ambient motion off the main thread

- Replace steady-state SwiftUI `repeatForever` loops (`Moments.swift:198,373,376`, `NotePanes.swift:138`,
  `BookStatusViews.swift:42`, `VimCommandLineOverlay.swift:45`) with **Core Animation layer animations**
  (`CABasicAnimation`/`CAKeyframeAnimation` on an `NSView`-hosted `CALayer`). These run in the render server
  with zero per-frame app CPU. Wrap them in a tiny `AmbientLayerView: NSViewRepresentable`.
- The living light (design P4 "the lamp") and the book-home field go on a `CAMetalLayer` or `MTKView` with an
  explicit **`CAFrameRateRange(minimum: 10, maximum: 30, preferred: 24)`** for ambient fields. Only
  interaction-driven motion asks for 120 Hz (`preferredFrameRateRange` max 120 on the display link). On
  macOS 14+ use `NSView.displayLink(target:selector:)` rather than `CVDisplayLink`. Shader budget: ≤ 0.5 ms GPU
  per frame at 5K.
- **Gating**: `LumiMotion.ambient` (exists), plus pausing when the window is occluded, on Low Power Mode
  (`ProcessInfo.isLowPowerModeEnabled`), and on thermal state ≥ `.serious`. Reduce Motion (system or app) turns
  it off entirely, as today.
- Keep the deterministic `lumiMotionClock` for offscreen frame tests. The CA path needs a "render at t" hook
  (`layer.timeOffset` with `speed = 0`) so the golden renders stay deterministic.

### P11. Liquid Glass / materiality (with design P12)

- On macOS 26: `glassEffect` only for floating surfaces (floating explorer, palette, hover card, capture panel),
  and **never behind body text**. Use `GlassEffectContainer` so neighbouring glass morphs as one shape during the
  explorer's shared-element transitions. Under Reduce Transparency, fall back to opaque surfaces.
- Trackpad haptics (`NSHapticFeedbackManager`, `.alignment`) when a kanban card lands and when a task is ticked.
  This is one more "alive" channel that costs no pixels.

### P12. Deliberately deferred

- **Image Playground** (`ImagePlaygroundSheet`, macOS 15.2+; `ImageCreator`, 26 **[verify]**): it could fill a
  canvas image node, but it is gimmicky against "extremely minimalist" and produces binary assets that don't sync
  through the text CRDT. Low value. Revisit only if the canvas team adds an image node with blob storage.
- **Visual Intelligence** (`IntentValueQuery`, iOS 26): iPhone camera and screenshots only. Revisit with iOS.
- **iOS / iPadOS / visionOS**: they compile today but don't ship. Recommendation: keep the code compiling (CI build
  only) and make no Phase 3 UX promises there. P1–P3 live in LumiKit and port for free when iOS ships. visionOS
  stays without CRDT until yswift gets a slice (`Package.swift:27-37`).

---

## (c) Contract / spec deltas

1. **`docs/SPEC-PARTE2.md` (new § "Integração com o sistema / OS integration")**: the entity id formats
   (`book`, `book/note`, `card_ref`, `task_ref`, anchors preferred), the rule that intents are adapters over
   `lumi-tools/1` (no Apple-only semantics), and that a stale ref is an error and never a guess. These ids are
   shared with the CLI `lumi open` / `lumi://` so a Shortcut can hand off to the TUI.
2. **`lumi-tools/1` (`04-ai-harness.md` P1)**: add `changeset_id` → `undo_changeset` (powers `UndoableIntent` and
   the in-app undo), and an `origin` field (`siri`, `shortcuts`, `spotlight`, `widget`, `ai:<provider>`, `cli`).
   The origin is recorded in the local activity log and shown on the remote-edit flash ("via Siri").
3. **`docs/CRDT-CLIENT-PROTOCOL.md`**: add a normative rule that **system text services** (Writing Tools,
   dictation, autocorrect, paste) are lowered through the minimal-diff helper when the replaced span is > 64 UTF-16
   units, plus a conformance vector "paragraph rewrite with 3 changed words → 3 ops". Add "ephemeral sessions"
   (join, apply, ack, close) for background writers, with an ack timeout of 3 s, after which the op stays in the
   replica as Pendente.
4. **`docs/SPEC-ESPELHO-SELADO.md` §B (decisions)**: sealed books are never indexed by Spotlight, never exposed in
   widget snapshots, publish no `NSUserActivity`, and Writing Tools is off by default. App Intents on a sealed book
   require the book to be unlocked in this session plus `authenticationPolicy = .requiresLocalDeviceAuthentication`.
   Foundation Models is allowed (on device); cloud providers need the per-book override from `04-ai-harness.md` Q3.
5. **`docs/SPEC-LIVROS.md` (LGPD wipe list)**: add "the Spotlight domain of the account/vault, and the widget
   snapshot" to the wipe triggers (sign-out, `session.ended`, `vault.revoked`, unlink).
6. **`docs/DESIGN-LANGUAGE.md`**: ambient motion is render-server/GPU driven, ≤ 30 fps, and paused when
   occluded, in Low Power Mode or under serious thermal state. Interaction motion runs at the display's max rate. A
   steady-state main-thread animation loop counts as a bug.
7. **`CLAUDE.md` (Apple client)**: deployment target macOS 26 (if Q1 = yes), Developer ID signing and
   notarization, the new targets `LumiIntents` / `LumiWidgets` / `LumiPerfTests`, and the App Group id.

---

## (d) Risks

| Risk | Likelihood | Mitigation |
|---|---|---|
| Writes from Siri or widgets race with a live editing session and diverge | medium | Single executor; reuse the `SessionPool` session when one is open; content-addressed refs; a test that runs an intent and an edit concurrently |
| Spotlight index leaks co-members' text after revocation or account removal | medium | Domain-per-vault deletion on every wipe trigger; a test with a fake index; a "Apagar dados deste Mac" audit |
| Personal-context Siri or Assistant schemas behave differently or not at all on the owner's OS | high | Plain App Shortcuts must stand alone; schemas are additive metadata only; verify against the 27.2 SDK |
| App Intents metadata not extracted from a SwiftPM target | medium | Fall back to intents in the app target (an hour of work, no design change) |
| Ad-hoc signing blocks widgets and Keychain sharing | high (certain without a Team ID) | Q2; ship P1–P6 first, since they need no entitlement |
| Foundation Models quality is too low for Q&A over a book | high | Route by task size; retrieval to ≤ 3 notes; decline honestly; never present it as the "smart" default |
| Writing Tools rewrites clobber concurrent peer edits | medium | Minimal-diff lowering, surface deferral during the session, `.limited` with peers present |
| Moving to macOS 26 drops users on 15 | low (owner-centric, self-hosted) | Q1; keep the macOS 15 DMG on the v0.x line for a release |
| Ambient GPU effects drain battery and look gaudy | medium | ≤ 30 fps, occlusion/Low Power/thermal pause, budget test; design owns the restraint |
| `AppState` refactor regresses keyboard parity | medium | Do it behind the existing 1,033-test suite plus golden offscreen renders; one sub-model per PR |

---

## (e) Questions for the owner

1. **Raise the Mac deployment target to macOS 26 for Phase 3?** Options: (a) macOS 26 minimum; (b) stay on 15 with
   `#available` gates and two UI paths; (c) 26 for the new features only, with a frozen 15 build. **Recommended:
   (a).** Foundation Models, Spotlight actions, Liquid Glass and Mac controls all need 26, and gating doubles QA.
2. **Join the Apple Developer Program (US$ 99/year) for a Team ID, Developer ID signing and notarization?** Options:
   (a) yes, Developer ID outside the App Store; (b) yes, plus a Mac App Store build (forces a sandboxed main app
   and breaks the shared `~/.config/lumi` login with the TUI); (c) no, so no widgets, controls, App Groups or
   notarization. **Recommended: (a).**
3. **What may Spotlight index from bound (shared) books by default?** Options: (a) titles only; (b) titles + tags
   + first 2 KB of body; (c) nothing until enabled per book. **Recommended: (b) for books you own and local
   books, (a) for books others own, sealed never.** LGPD: co-members' text enters an on-device Apple index, and a
   per-book toggle "Mostrar no Spotlight" lets members opt out.
4. **Writing Tools in sealed books?** Options: (a) off by default, per-book toggle; (b) on (Apple's privacy
   model, possible Private Cloud Compute); (c) never. **Recommended: (a).** Sealed means plaintext stays on the
   device by default.
5. **Global quick-capture hotkey default?** Options: (a) ⌃⌥Space; (b) ⌥⌘N; (c) none until set in Ajustes.
   **Recommended: (a)**, editable. It must also exist in the TUI (`lumi capture`) and on the web (the palette
   "Captura") for parity of meaning.
6. **Where do captures land?** Options: (a) an `Inbox.md` note per book (created on first use); (b) a daily note
   `Diário/AAAA-MM-DD.md`; (c) the user picks. **Recommended: (a) with (c) in settings.** Daily notes belong to
   the language/structured-work team's conventions.
7. **Should Siri and Shortcuts be able to perform destructive actions** (delete a note, close a sprint, move many
   cards)? Options: (a) yes with a confirmation dialog; (b) never, in-app only. **Recommended: (a)**, plus
   `UndoableIntent` and an origin badge "via Siri".
8. **Ship iOS/iPadOS in Phase 3?** Options: (a) no, keep it compiling; (b) an iPad beta with the same intents.
   **Recommended: (a).** Phase 3 is already large, and LumiKit-first design makes iOS cheap later.

---

### Appendix: API checklist with minimum OS (verify column = confirm against the Xcode 27.2 SDK)

| API | Min macOS | Verify |
|---|---|---|
| `AppIntent`, `AppEntity`, `EntityQuery`, `EntityStringQuery`, `EntityPropertyQuery`, `AppShortcutsProvider` | 13 | — |
| `AppIntentsPackage` (multi-target intents) | 14 | SwiftPM/static support |
| Interactive widgets (`Button(intent:)`, `Toggle(isOn:intent:)`) | 14 | — |
| `IndexedEntity`, `CSUserQuery`, `@AssistantIntent/@AssistantEntity` | 15 | schema domains on macOS |
| `NSTextView.writingToolsBehavior`, `isWritingToolsActive`, Writing Tools delegate callbacks, ignored ranges | 15.1 (code gates 15.2) | exact selectors |
| `ImagePlaygroundSheet` | 15.2 | (deferred) |
| `NSUserActivity.appEntityIdentifier` | 15.x | macOS availability |
| `FoundationModels` (`SystemLanguageModel`, `LanguageModelSession`, `@Generable`, `@Guide`, `Tool`, `streamResponse`, `prewarm`) | 26 | context size |
| Spotlight-run App Intents, `SnippetIntent`, `UndoableIntent`, `ControlWidget` on Mac, `glassEffect`, `GlassEffectContainer`, `NSWritingToolsCoordinator` | 26 | all |
| `NSView.displayLink(target:selector:)`, `CAFrameRateRange` | 14 | — |
| `MenuBarExtra` | 13 | — |
