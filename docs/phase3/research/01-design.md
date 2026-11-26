# Phase 3 research 01: visual design and motion

Team: Visual Design & Motion. Status: discovery, 2026-11-26. No code or existing files were changed.
Scope: the Phase 3 visual language, "extremely minimalist" and "extremely alive" at the same time, on web, Mac and TUI, and fully alive **without AI**.

---

## 0. Thesis in one paragraph

Today lumi is alive through **decoration**: 20 choreographies, 16 % overshoot, three drifting blooms, a 3D book swing, glass on 18 surfaces and a rainbow prose palette. Phase 3 should be alive through **response**. Remove almost every piece of chrome. Then put the life in four places only: **light** (one focus light that follows what you act on), **physics** (fewer, truer springs on every key response), **presence** (people, sync and time shown as soft light in the margins), and **rest** (the app grows quieter as you write and wakes up the instant you move). Working name for the language: **"papel que respira"** (paper that breathes). Minimal at rest, vivid in response. Nothing moves unless something happened, except one ambient element that you have to look for to see.

---

## 1. Current state (evidence)

### 1.1 Sources of truth that already exist (good foundation, keep them)

| piece | where | notes |
|---|---|---|
| Token layers (inputs, oklch ramps, depth, type, motion) | `web-client/src/styles/tokens.css:1-197` | Clean: components use derived ramps, and only 1 raw 6-digit hex was found in `components/` and `views/`. |
| Spring engine + CSS `linear()` sync test | `web-client/src/lib/motion.ts:146-152` (726 lines), `motion.test.ts`, `motion-physics.test.ts` | Real integrator, interruptible, velocity kept. Strong asset. |
| Ambient + hidden-tab pause | `web-client/src/lib/ambient.ts:1-54` | One passive listener, one write per frame. |
| Prose palette with contrast floors | `web-client/src/lib/prose-palette.ts` (208 lines), `contrast.test.ts` | Contrast-checked per theme. |
| Perf harness | `web-client/scripts/perf/{motion-perf,canvas-perf,canvas-pan-perf,motion-frames}.mjs` | Headless Chromium p95 frame time. Reuse it as the Phase 3 gate. |
| Mac tokens/motion | `apple-client/Sources/LumiUI/Design/{LumiTokens,LumiSpring,Moments}.swift` (202/182/505 lines), `Theme/OKLab.swift` | Ramp is cached per theme (`LumiTokens.swift:86-93`). `Moments.swift` already has `LivingGradient`, `FocusLight`, `Breathing`, `ModeEdge`, `RevealByBlocks`. |
| TUI theme + motion | `tui-client/theme/builtin.go` (12 themes), `tui-client/ui/motion.go`, `ui/chrome.go` | Harmonica springs. Ticks only while something animates (DESIGN-LANGUAGE §9). |

### 1.2 Chrome inventory today (web, single note, editing)

From `web-client/src/views/VaultHomeView.svelte`:

| bar | height | contents | line |
|---|---|---|---|
| top bar | 38 px | wordmark (60 s turning conic light), sync dot, book name, caret, breadcrumb, Explorer button + `-`, sync popover, New note, Search + ⌘K, Settings | `:2179-2214` |
| note bar | 36 px | conn dot **with its status text**, crumbs (repeated), title, peers, Reading/Live/Source segment, split button, editor settings (a 2nd settings icon), zoom, read-only chip, Done | `:2591-2640` |
| pane header (splits) | 32 px | per pane | `components/NotePane.svelte:293,403-409` |
| status line | 24 px | mode pill, zoomed, path (3rd repeat of location), counts, words, Ln/Col, "Live Preview" (2nd repeat of mode), legend, "Saved live" | `:2327-2360` |
| banners | variable | offline, orphan conflicts, book banners | `:2216-2236` |

- **Single-pane edit chrome = 98 px.** With splits it is 130 px. Many items appear twice or three times: location 3×, view mode 2×, sync 3× (dot, conn dot with text, "Saved live"), settings 2×.
- The top bar has 7 interactive targets and the note bar up to 9, while every one of them already has a key.
- **UI copy is mixed English/pt-BR** ("Explore", "New note", "Recent", "Done", "Reading", "Saved live", "Pending sync…", "zoomed", "notes"): 9+ English labels in `.svelte` files. This breaks the CLAUDE.md convention that UI copy is pt-BR.

### 1.3 Visual weight today (measured by grep over `web-client/src`)

| metric | count | Phase 3 target |
|---|---|---|
| `@keyframes` | 56 | ≤ 20 |
| `infinite` animations | 14 sites (wordmark 60 s, skeleton, 3 blooms, pane breathe 5.2 s, sync ×3, presence, spinners ×2, edge march, login pulse) | ≤ 3 that can run at once, **0 while idle > 60 s** |
| `backdrop-filter` | 18 | ≤ 2 (explorer, palette) |
| `box-shadow` declarations | 132 | ≤ 30 (via 3 elevation tokens) |
| inline `<svg>` icons | 33, drawn ad hoc per component | 1 sprite module of ≤ 24 icons |
| `<style>` blocks | 35 components | unchanged; tokens only |
| CSS custom properties referenced | 232 distinct | ≤ 120 (cut legacy aliases `--dur-1..3`, `--shadow-1`, `--tint-*`, `tokens.css:63-68,107-110,177-183`) |
| UI type sizes | 8 (`--text-2xs`…`--text-3xl`) | 4 |
| radii | 6 + pill | 3 + pill |
| themes | 12 (web `themes.ts`, TUI `builtin.go`, Mac `LumiTheme.swift`: 12 `ThemeTokens(`) | see §3.3 |

### 1.4 Weight on the wire (last local build, `web-client/dist`, 2026-11-24, may be a few commits stale)

- Entry `index-BEBse_D9.js`: **622 KB raw / 206 KB gzip**. Entry CSS `index-DAyTKVRz.css`: 154 KB raw / 28 KB gzip.
- Lazy chunks are correctly split: mermaid render 640 KB, elk 1.5 MB, cytoscape 450 KB, katex 262 KB, CanvasView 28 KB. Total `dist/assets` is 8.0 MB, almost all of it lazy.
- "Extremely performant" therefore means **entry diet + idle CPU + typing latency**, not the lazy diagram libraries.

### 1.5 Motion state and known debt

- Motion v2 (DESIGN-LANGUAGE §6.10) defines 20 choreographies. The owner's v1 verdict was "not perceived". There is no owner verdict on v2 yet.
- **Open spring mismatch.** Mac `LumiSpring.swift:18-34` uses 820/50, 600/40, 420/36, 620/30, 220/28, while web `motion.ts:146-152` and the TUI use 700/38, 380/26, 260/28, 400/20, 150/22. This is unresolved since 2026-11-25.
- Prose palette v2 colours h1, h2, h3, bold, italic, strike, links, code, quotes, tags and tables, each in a different hue (DESIGN-LANGUAGE §2.5). That was a direct answer to "está só com uma cor", and it is also the single biggest source of visual noise in the reading view.
- CSP allows `font-src 'self' data:` (`web-client/index.html:15`), so self-hosted fonts are possible. Today everything uses system stacks (`tokens.css:117-120`).
- The Mac deployment target is macOS 15 (`apple-client/project.yml:6`). 0 uses of `glassEffect` today, 1 use of material/mesh.

---

## 2. Design principles for Phase 3

1. **The text is the interface.** At rest, everything that is not the user's words sits at `ink-4` or is gone. Target: ≥ 92 % of a 1440×900 window is the page while typing (today ≈ 89 % of height before margins; after the change, 97 %).
2. **Every key gets a visible answer within one frame**, and nothing answers a key that was not pressed. "Alive" means the app *reacts*, not that it *performs*.
3. **One light.** The accent is a single entity, the *lamp*. It sits where focus is (caret line, cursor row, focused pane, dragged card) and travels when focus moves. If two things glow, one of them is wrong.
4. **Quiet scales with intent.** Writing makes the app quieter (chrome fades, ambient stops). Navigating makes it louder (the explorer, the palette and travel motion are vivid). Idling lets it breathe.
5. **Presence is light at the edges.** Collaborators, sync and time show up as faint light in the margins and the status line, never as badges in the middle.
6. **No AI dependency.** Every principle holds with AI off. When AI exists, it is just another *presence* (a peer with its own colour and caret, flashed like any remote edit), so the language needs no new primitives for it.
7. **Parity of meaning, not of pixels.** Web is the reference. The Mac goes richer (materials, haptics). The TUI conveys the same states in glyphs and colour.

---

## 3. Proposals

Ranked by impact/effort. Effort: S ≤ 2 days, M ≤ 1 week, L ≤ 3 weeks, per client.

| # | proposal | impact | effort | clients |
|---|---|---|---|---|
| P1 | Zero-chrome shell: one margin line replaces 4 bars | high | M web, M Mac, S TUI | all |
| P2 | Calm-by-default prose and colour: hue only where it means something | high | S | all |
| P3 | Rest states: chrome fades while typing, app breathes when idle, 0 % CPU after 60 s | high | S–M | all |
| P4 | The lamp: unify focus light, cursor slab, pane comet and caret glow into one travelling light | high | M | web, Mac (TUI: colour) |
| P5 | Motion v3: fewer, truer springs; one canonical table (fix the Mac mismatch) | high | S | all |
| P6 | Presence in the margins (peers, sync heartbeat, recency warmth) | medium-high | M | all |
| P7 | Writable empty states (the empty book is a page you can type into) | medium-high | S | all |
| P8 | Type system v3 + optional signature face | medium | S–M | web, Mac |
| P9 | Theme strategy: two native lumi themes as default, catalogue kept | medium | S | all |
| P10 | Icon diet: 24-icon sprite, keys as iconography | medium | S | web, Mac |
| P11 | Performance budget gates in CI (entry, idle CPU, typing latency, 120 Hz frames) | high (enabler) | M | web, Mac |
| P12 | Mac materiality: Liquid Glass on macOS 26+, trackpad haptics | medium | M | Mac |

### P1. Zero-chrome shell (what disappears)

Replace the top bar, the note bar and (in single-pane mode) the pane header with **one 28 px margin line** at the bottom, plus a mouse-only **corner dock** that appears on hover.

| today | Phase 3 |
|---|---|
| Top bar: wordmark, book switcher, crumbs | Left of the margin line: `livro / pasta / nota`. A click on the book opens `gb`, a click on a crumb opens the explorer there. The wordmark disappears from the working view and lives on the home and login screens only. |
| Explorer / New / Search / Settings buttons | **Corner dock**, top-right: 4 icon-only buttons at `ink-4`, opacity 0 until the pointer comes within 120 px of the corner or a pane is empty. Keyboard users never see it. It satisfies SPEC-PARTE2 §2 "a visible explorer button (mouse)" via the dock plus the margin-line crumbs. |
| Note bar title | Gone. The note's title is its first heading or the frontmatter title, rendered as the page's h1. Rename stays on `r` and a click on the crumb. |
| Reading / Live / Source segment | One mode token in the margin line (`ler · ao vivo · fonte`). A click cycles; `⌘E` / `⌘⇧E` stay. |
| Split, zoom, editor settings, Done | Keys and palette only (`<leader>p`, `⌃w z`, `,`, `Esc`/`:q`). Zoom remains as a margin-line token while zoomed. |
| Conn dot with status text + "Saved live" + sync dot | **One** sync glyph in the margin line, whose states are carried by light (P6). Text appears only for exceptions: `pendente 3`, `offline`, `conflito`. |
| Mode pill + Live Preview label | The mode pill stays, and it is the only coloured object in the line. |
| Path, counts, Ln/Col, words | Shown on demand: while `g⌃g` is held, on hover over the margin line, or with the setting "Mostrar detalhes". |
| Banners (3 kinds) | One inline message slot in the margin line plus an action in the palette. A real blocker (revoked, needs login) becomes the page itself, as it already is (`:2238-2246`). |
| Pane headers in splits | 22 px, title only, at `ink-3`. The focused pane's title goes `ink-1`, the lamp sits on its top edge, and the actions move to hover. |
| Legend (which-key) | It stays (it is part of the keyboard contract), but it lives **inside** the margin line on the right, and it fades to `ink-4` after 1.5 s without a pending key. A pending key (`g`, `<leader>`, `⌃w`) brings it back at full ink. |

Result: edit chrome goes from **98 px to 28 px** (single pane) and from 130 to 50 px with splits. Interactive targets visible at rest go from about 16 to 1 (the crumbs).

### P2. Calm-by-default colour

The rule: **hue carries meaning; hierarchy is carried by weight, size and space.**

- Headings: `ink-1` at weights 680/620/600, with size steps of 1.25. No coloured h1 bar and no coloured h2 rule. A single 1 px `hairline-soft` sits under h1 only.
- Bold is weight only; italic is style only; strike stays in ink. These three never get a hue.
- Hue stays where it means something: **links** (accent), **inline and block code** (one syntax palette), **callouts** (their kind colour, in the title line only, with a 3 % tint), **==mark==** (warning tint), **task checks** (accent when done), **#tags** (hash hue, chip outline only, no fill).
- Keep the v2 "rich" palette as a setting, **Cor do texto: calma (padrão) · rica**. The 11-26 complaint is addressed by code, callouts, tags and links already carrying colour (see question Q1).
- Chrome uses **no hue at all** except the mode pill, the lamp and status exceptions (error, warning).

Measured effect: on a typical note the coloured runs drop from about 11 hue roles to 5. Budget: ≤ 2 hues visible in any 600×400 region of reading text, excluding code blocks.

### P3. Rest states (the core of "alive without noise")

Three states, one state machine shared by all clients (`rest.ts` / `RestState.swift` / `rest.go`):

| state | entered by | what happens | exit |
|---|---|---|---|
| **awake** | any pointer move, navigation key, or overlay open | chrome at full ink, legend visible | after 1.2 s of typing → writing |
| **writing** | ≥ 3 inserting keystrokes within 1.2 s, in insert mode or Live | margin line drops to `ink-4`, legend and dock hide, the lamp shrinks to the caret line, non-focused panes veil to 28 %. **Transitions:** soft, 520 ms out; **in: instant** | any pointer move, `Esc`, or a navigation key: back to awake in **0 ms** (no fade-in on the way back) |
| **idle** | 60 s without input while the window is focused | every CSS animation pauses, including breathing. One ambient element remains: the *page glow* (§4.2) at 0.6 Hz for 30 s, then it also stops. **CPU target 0 %.** | any input |

- A hidden window or tab means everything is paused (as today).
- Why it works: the *contrast* between writing-quiet and navigating-vivid is what reads as alive. Constant motion reads as noise.

### P4. The lamp

Today there are four unrelated lights: the cursor slab (§6.10 #5), the pane focus comet (`focus-comet`, `VaultHomeView.svelte:2287`), the breathing top edge (`PaneTree.svelte:180`), and `.glow` pointer light (`ambient.ts`). Phase 3 merges them into **one lamp object** per window:

- It is an absolutely positioned, compositor-only element: a 2 px line plus a 90 px soft wash. It has three shapes: **row** (explorer cursor, palette selection, kanban card), **edge** (focused pane top edge), **line** (caret line in the editor, a 6 % wash at most).
- It travels between targets on **glide**, keeping velocity, and stretches along its travel direction (the existing slab maths, generalised).
- It is never duplicated. Overlays borrow it (the explorer opens and the lamp flies from the pane edge to the cursor row; on close it flies back).
- Pointer proximity light (`.glow`) is kept on hoverable lists only. It is the lamp's *shadow*: same hue, 40 % strength.
- TUI: the lamp is the accent colour on the focused element's border or gutter, and moving it is the existing 1–2 frame shift.

### P5. Motion v3: fewer, truer

- Keep the 5 names (they are referenced everywhere), but give them **one canonical table** for web, Mac and TUI. Proposed v3 numbers sit between web v2 and Mac today: lower bounce, same rise.

| name | k / c | ζ | overshoot | use (narrowed) |
|---|---|---|---|---|
| snappy | 700 / 42 | 0.79 | ~1.8 % | press, pills, small UI |
| glide | 420 / 30 | 0.73 | ~3.5 % | the lamp, panes, carousel, carets |
| gentle | 260 / 30 | 0.93 | 0 | content, views |
| bouncy | 420 / 26 | 0.63 | ~8 % | **only** things that pop *into existence by user command*: overlays, new canvas nodes, the kanban drop |
| soft | 150 / 22 | 0.90 | 0 | veils, rest-state fades |

- **Cut** from the §6.10 set: #19 (book cover swing; too theatrical for minimal, so a gentle scope change replaces it), #18 the pointer-parallax blooms (replaced by the page glow), #12 the double ring (one ring), and the 60 s wordmark rotation outside home and login.
- **Keep**, as the signature set: explorer grow-from-origin (#1), row → title shared element (#3), carousel momentum (#4), the lamp (#5/#8), pane unfold (#7), mode sweep (#10, shortened to 320 ms), kanban lean and drop (#16), canvas pop and edge draw (#17), toasts (#13).
- **New**, typing-adjacent and still off the input path:
  - *Ink settle*: the last typed word gets `ink-2 → ink-1` over 140 ms via a single CodeMirror mark decoration, replaced on every keystroke. **Gate:** it ships only if the typing p95 regresses by < 0.5 ms; otherwise it is cut.
  - *Check snap*: a task tick is a 1-character ranged edit (CLAUDE.md), and the box fills on snappy with a 1 px strike drawing over the line in 180 ms.
  - *Save breath*: when the local replica persists, the sync glyph exhales once (scale 1 → 0.85 → 1, soft). This is the only "your work is safe" signal, and it replaces the "Saved live" text.
- Budget: an entrance reaches 90 % in ≤ 160 ms, an exit takes ≤ 140 ms, and the motion tied to the typing path is the caret glide (≤ 80 ms) plus ink settle only.

### P6. Presence in the margins

- **Peers**: a 3 px tick in the right gutter at the peer's scroll position, in their colour (a scroll minimap of people), plus a glide caret with its name tag (exists). In the margin line, initials circles (max 3, then `+n`). The 22 px avatars move out of the old note bar.
- **Sync heartbeat**: a single glyph with 7 states (SPEC-LIVROS) expressed as light: `synced` = static `ink-4` dot; `syncing` = breathes at 1.6 s (only while bytes are in flight, never more than 10 s); remote change = one ring; `pending` = warning ring plus count; `offline` = hollow dot; `conflict` = error dot plus text. No text when everything is fine.
- **Recency warmth** (alive without AI or people): explorer rows and recents notes changed in the last 24 h carry a warmth bar (0–2 px, accent, alpha decaying linearly over 24 h). A book that someone else just edited visibly "glows" in the books level. This is computed from `updated_at`, with zero extra network.
- **AI later**: an AI agent edit arrives as a peer (its own name and colour, "lumi IA"). The remote flash and caret already cover it, so no new visual primitive is needed. On sealed books the AI presence never appears (no server-side model can read them).

### P7. Empty and idle states

- **Empty book**: the page itself, with a blinking caret on a blank line and one ghost line at `ink-4`: *"Comece a escrever — a primeira linha vira o título."* The first key creates `sem-titulo.md` (an optimistic create, then the CRDT join rule: create on the server, join empty, apply the typed buffer as ranged inserts after SyncStep2). Below, at `ink-4`: `-  explorar · gb  livros · space  comandos`.
- **Empty folder** (explorer): *"Pasta vazia. `a` cria uma nota aqui."*
- **Empty search**: *"Nada com "{q}". `Enter` cria uma nota com esse nome."*
- **No books**: the wordmark lit on the page glow, with two actions: "Criar um livro local" and "Entrar num servidor".
- **Kanban, empty column**: a dashed slot that breathes only while a drag is in progress, plus *"Solte aqui ou `o` para um cartão novo"*.
- No illustrations anywhere (unchanged rule). The life comes from the caret and the page glow.

### P8. Typography v3

- **UI**: 4 sizes, 11 / 13 / 15 / 28 px (meta, base, title, display). The 12, 14, 16, 20 and 40 sizes merge into these. Weights 450 / 560 / 680. Tabular numbers in the margin line.
- **Prose**: default 17 px sans (from 16), line-height 1.62, measure 72ch, a modular scale of 1.25 (h1 2.0 em, h2 1.5, h3 1.25, h4 1.0 caps-small). The serif and mono faces remain.
- **Signature face (optional, Q4)**: one self-hosted variable woff2 for prose, ≤ 60 KB Latin subset, `font-display: optional`, lazy after first paint, never in the entry. CSP already allows it. The Mac bundles it; the TUI is unaffected.
- **Mono** only for keys, paths in tooltips and code. The margin line becomes proportional sans with tabular numbers, a calmer look than today's mono status line.

### P9. Themes

- **Keep the 12-theme catalogue.** It is a shared contract across 3 clients and includes deliberate identity themes (lgbt, trans, transfem, transmasc); cutting it costs trust and parity for little gain.
- **Add 2 first-party themes as the new default**, designed for this language: **lumi-noite** (warm graphite `#121214`-ish paper, one desaturated blue lamp) and **lumi-dia** (warm off-white paper, ink near `#1d1d1f`, the same lamp). Add **"Seguir o sistema"** pairing noite/dia as the default theme setting.
- All derived ramps stay formulaic (oklch), so every theme gets P1–P6 for free. Each theme must pass a stricter contrast floor for the margin line at rest (`ink-4` ≥ 2.2:1 is decoration-only, so no meaning may hang on it) and `ink-3` ≥ 3:1. Add to `contrast.test.ts`.
- Theme picker: live preview on hover/cursor (exists in `ThemePickerModal.svelte`). Phase 3 groups it as *lumi · clássicos · identidade*.

### P10. Icons

- One `icons.ts` sprite of ≤ 24 glyphs on a 16-unit grid, 1.25 px stroke, round caps, `currentColor`. It replaces 33 ad hoc inline SVGs, and the identical settings icon drawn twice (`VaultHomeView.svelte:2208,2627`).
- At rest, the only icons on screen are the note-kind glyph in the explorer and the sync glyph. Keys (`kbd`) are the primary iconography.
- Mac: SF Symbols mapped 1:1 from the same names. TUI: a Nerd-Font-free glyph set (`● ◦ ▎ ┃ │ ⠋`) as today.

### P11. Performance budgets (gates, not hopes)

| budget | today | Phase 3 gate | where measured |
|---|---|---|---|
| entry JS (gzip) | 206 KB | **≤ 140 KB** (editor, Yjs and settings stay lazy) | build-size check in CI |
| entry CSS (gzip) | 28 KB | ≤ 18 KB | same |
| keydown → next paint, p95 (typing, Live mode, 5k-word note) | not gated (rule: "unchanged") | **≤ 8 ms** (one 120 Hz frame) | `scripts/perf` + new `typing-perf.mjs` |
| motion p95 frame time | ≤ 17.5 ms | **≤ 8.3 ms** for the lamp, explorer, palette, carousel and kanban drag at 120 Hz; 16.7 ms elsewhere | `motion-perf.mjs` |
| idle CPU (focused, 60 s idle) | not measured; 14 infinite animations exist | **0 compositor frames per second** after idle entry | CDP `Performance.getMetrics` frame count |
| cold open to first editable line (local, warm cache) | not gated | ≤ 400 ms; replica open ≤ 150 ms | Playwright trace |
| CLS | < 0.01 | < 0.01 | unchanged |
| Mac: typing in 5k-word note, main-thread hitch | not gated | 0 hitches > 8 ms in a 30 s Instruments run | XCTest metrics |
| TUI: idle ticks | 0 (good) | 0 | existing tests |

### P12. Mac materiality

- On macOS 26+, use `glassEffect` for the floating explorer, the palette and the hover card only. On macOS 15, keep the current material plus tint. Never use glass on the page.
- Trackpad haptics (`NSHapticFeedbackManager`, `.alignment` / `.levelChange`): kanban drop, canvas snap, split divider detent. Off with Reduce Motion, and behind a setting "Tato".
- Siri and Apple Intelligence surfaces belong to another team. Visually they must use the same lamp and presence language. Writing Tools results arrive as a peer-style flash, not a modal.

---

## 4. Key screens: before and after

### 4.1 Editing a note (web, 1440 px, single pane)

Before (98 px chrome, location ×3, sync ×3):
```
┌──────────────────────────────────────────────────────────────────────────┐
│ ◉ ● Trabalho ▾  projetos / lumi / Fase 3        [▭ Explorer -] ● [+] [⌕ Search ⌘K] [⚙] │ 38
├──────────────────────────────────────────────────────────────────────────┤
│ ● connected  projetos / lumi /  Fase 3   (M)(A)   [Reading|Live|Source] ▯ ⚙ │ Done │ 36
│▎                                                                         │
│▎  # Fase 3                     ← h1 primary + gradient bar               │
│▎  ## Objetivo                  ← h2 secondary + coloured rule            │
│▎  Texto **negrito laranja** e *itálico roxo* ...                         │
├──────────────────────────────────────────────────────────────────────────┤
│ NORMAL  projetos/lumi/fase-3.md  412 words  Ln 4, Col 2  Live Preview  j k gg … Saved live │ 24
└──────────────────────────────────────────────────────────────────────────┘
```
After (28 px, awake state; in the writing state the line drops to ink-4 and the legend hides):
```
┌──────────────────────────────────────────────────────────────────────────┐
│                                                                   · · · ·│ ← dock, opacity 0 until hover
│                                                                          │
│            Fase 3                                                        │
│            ──────                                                        │
│            Objetivo                                                      │
│            Texto **negrito** e *itálico*, um [[link]] em accent.         │
│ ▔▔▔▔▔▔▔▔▔▔ lamp: 6 % wash on the caret line ▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔│
│            - [x] tarefa feita  (box filled, strike drew in 180 ms)       │▌M  ← peer tick in gutter
│                                                                          │
│ NORMAL  Trabalho / lumi / Fase 3      ao vivo      (M)(A)  ●       g… gf gb │ 28
└──────────────────────────────────────────────────────────────────────────┘
```

### 4.2 Book home / empty book

Before: eyebrow "book", 40 px title, a meta line, 3 buttons (Explore primary, New note, Switch book), "Recent" list, 3 drifting blooms with pointer parallax and grain (`VaultHomeView.svelte:2440-2480`).

After: the home is a quiet page with the *page glow* (one bloom behind the measure, 0.6 Hz breathing for 30 s after arrival, then still).
```
            Trabalho                                   ← 28 px, ink-1
            ● sincronizado · 214 notas                 ← ink-3, one line

            Recentes
            ▎Fase 3                       há 2 min     ← warmth bar (recency)
             Reunião 25/11                ontem
             Ideias de canvas             3 dias

            -  explorar    a  nova nota    gb  livros  ← ink-4, keys only
```
Empty book: the same page, but the list is replaced by a blinking caret and the ghost line *"Comece a escrever — a primeira linha vira o título."*

### 4.3 Floating explorer

Before: glass panel at 90 %×86 %, a 3-column Miller layout, preview, an embedded legend, the scrim vignette, bouncy grow at 16 % overshoot, columns dealt in 55 ms apart.

After: same structure and keys (the navigation contract does not change), with less material:
```
  ┌─ Trabalho / projetos ─────────────────────────────────────────┐
  │  arquivo          │ lumi            ▸ │  # Fase 3              │
  │  projetos       ▸ │ porvia          ▸ │  Objetivo…             │
  │ ▌pessoal          │▌fase-3.md   ●2min │  (prose preview,       │
  │                   │ notas.md          │   calm palette)        │
  │                                                                │
  │  /filtro      a nova  r renomear  d apagar     ⌃v ⌃s split     │ ← ink-4 until a key
  └────────────────────────────────────────────────────────────────┘
```
- Glass with **no** vignette. The lamp flies in from the pane edge and becomes the row slab. Bouncy at 8 %. Columns 35 ms apart.
- Recency warmth (`●2min`) on rows. Close collapses toward the origin (exists).

### 4.4 Kanban board

Before: lanes on `surface-1`, cards at elevation 1 with a hairline ring, a 1.06 lift with up to 9° lean, and the column glows with a 32 px accent glow on drop.

After: lanes have no fill, only a column title (13 px, 560) and a count at `ink-4`. Cards are paper on paper: `surface-1`, no ring, elevation 1 only while hovered.
```
  A fazer · 4            Fazendo · 2             Feito · 9
  ┌──────────────┐       ┌──────────────┐        ┌──────────────┐
  │ Spec rest    │       │▌Lamp v1      │ ← lamp │ Tokens v3  ✓ │ ← ink-3
  │ #design  M   │       │ (M) 2/5      │        └──────────────┘
  └──────────────┘       └──────────────┘
         ╭───────────╮  ← dragged: 1.04 lift, lean ≤ 6°, haptic on Mac
         │ Ícones    │
         ╰───────────╯
  ┆ solte aqui ┆      ← slot breathes only during drag
```
- On drop: bouncy 8 %, the card settles and the lane count ticks (a digit roll on snappy). On Mac, `.alignment` haptic.
- Done cards drop to `ink-3`, and the check uses the same snap as tasks. Sprint and project additions (another team) inherit the card and lane primitives.

---

## 5. Per-client port

| element | web (reference) | Mac (SwiftUI, macOS 15+, 26+ extras) | TUI (Bubbletea) |
|---|---|---|---|
| Margin line | 28 px footer, tokens | `safeAreaInset(edge: .bottom)` bar, same items | the existing status row (`ui/chrome.go:225`), legend merged, 1 row total |
| Corner dock | hover-revealed 4 icons | toolbar hidden (`.toolbar(removing:)`) with the titlebar transparent; dock in the same corner | none (keys only) |
| Rest states | `rest.ts`, `data-rest` attribute on `<html>` | `@Observable RestState`, `.animation(nil)` on wake | writing: legend hidden; idle: no ticks (already) |
| Lamp | one absolutely positioned element plus the spring engine | one overlay with `matchedGeometryEffect` across targets | accent border or gutter on the focused element |
| Springs v3 | `motion.ts` `SPRING` plus regenerated `linear()` strings | `LumiSpring` constants replaced (fixes the mismatch) | `springParams` ω0/ζ |
| Calm prose | `prose-palette.ts` gets a `calm` mode | `MarkdownPalette` same algorithm | lipgloss: headings bold in ink, link/code/callout colours only |
| Presence ticks | right gutter, 3 px | `RemoteCaretsOverlay` plus a gutter `Canvas` | `▌` in the right column in the peer colour |
| Recency warmth | row `::before` with alpha from `updated_at` | `opacity(recency)` bar | `•` in accent for < 24 h, dim for older |
| Page glow | one radial gradient, transform-only | `MeshGradient` in `TimelineView(.animation(paused:))` | none |
| Glass | ≤ 2 surfaces | `glassEffect` (26+) / material (15) | box border |
| Haptics | none | `NSHapticFeedbackManager`, setting "Tato" | none |
| Signature font | lazy woff2, `font-display: optional` | bundled | n/a |

---

## 6. Contract and spec deltas

1. **`docs/DESIGN-LANGUAGE.md` → v3.**
   - Add §0 "papel que respira" (principles §2 of this report).
   - §2.5 gains a calm mode and makes it the default.
   - §4 UI scale goes to 4 sizes.
   - §5 radii go to 4 / 8 / 14 + pill.
   - §6.1 gets the canonical v3 table, and the "open mismatch" block is deleted.
   - §6.10 marks rows 12, 18 and 19 as removed, and adds the lamp, rest states, ink settle (gated), check snap and save breath.
   - §7 takes the P11 budget table.
2. **`docs/SPEC-PARTE2.md` §1 and §2.**
   - Replace "a visible explorer button in the top bar" with "the corner dock and the margin-line crumbs (mouse)".
   - Add the rest-state contract (thresholds 3 keys / 1.2 s, 60 s idle, 0 ms wake), which is shared by all clients.
   - Add the margin-line item list and order.
   - §9 lists the Mac haptics and glass as deliberate differences.
3. **`docs/SPEC-LIVROS.md` sync status.** Add a visual mapping table (7 states → glyph and light, no text when synced), shared by the 3 clients. It sits next to `bookstatus.cases.json`, with a new fixture `syncglyph.cases.json`.
4. **New shared fixture `rest.cases.json`.** Input event sequences → expected state, used by vitest, swift test and go test, the same way `bookstatus.cases.json` is.
5. **Settings (all clients).**
   - Add "Cor do texto" (calma/rica), "Esconder interface ao escrever" (on by default), "Tato" (Mac only), and a theme default of "Seguir o sistema".
   - Remove nothing. Keep Movimento completo/suave/reduzido: reduzido kills the rest-state fades too, and the state changes still happen.
6. **UI copy.** Every English label in web views and components (§1.2) moves to pt-BR in the same pass.
7. **Tests.**
   - `contrast.test.ts` adds the margin-line floors and the 2 new themes.
   - The TUI goldens get regenerated (`go test ./ui -update`).
   - e2e selectors on `topbar` and `note-bar` testids are migrated, keeping `data-testid` names where possible.

---

## 7. Risks

| risk | likelihood | mitigation |
|---|---|---|
| Owner reads minimal as "less alive" again (v1 trauma: "não aconteceu") | high | Ship the lamp, rest states and calm palette behind one flag ("Lumi 3"), and record before/after frame captures with `motion-frames.mjs` for the owner to judge in motion, not in stills. |
| Mouse users lose discoverability without the top bar | medium | Corner dock, clickable crumbs, right-click menus (exist), and a one-time margin hint *"space abre comandos"* on the first 3 sessions. |
| Ink settle or caret-line lamp regress typing latency | medium | Both are gated by `typing-perf.mjs` (p95 ≤ 8 ms, Δ < 0.5 ms); ink settle is the first thing cut. |
| Three-client parity cost (springs, rest states, lamp) | high | Shared JSON fixtures, web first, then Mac, then TUI. The TUI port is colour and glyphs only (S). |
| Calm palette re-triggers the "só uma cor" complaint | medium | Code, links, callouts, tags and marks keep hue; "rica" is one setting away (Q1). |
| Liquid Glass changes between macOS releases | low | Behind `#available`, on 3 surfaces only. |
| Signature font hurts first paint | low | `font-display: optional`, lazy, never in the entry; the fallback is the system face. |
| Removing the note-bar "Done" confuses people who don't use vim | medium | `Esc` plus the mode token; in Live mode for non-vim users, clicking outside the page or pressing `⌘E` returns to Reading. The help overlay lists it. |
| Visual QA without launching GUI apps (CLAUDE.md) | — | Headless Playwright with the mock API (`scripts/perf/mock-server.mjs`), Mac offscreen renders, TUI goldens. |

---

## 8. Questions for the owner

**Q1. Prose colour by default.** v2 gave every element its own hue after "está só com uma cor". Phase 3 asks for "extremamente minimalista".
- (a) Calm by default (hue only on links, code, callouts, tags, marks), rich as a setting.
- (b) Rich by default, calm as a setting.
- (c) Calm only.
- **Recommended: (a).**

**Q2. Top chrome.**
- (a) Zero chrome: the margin line plus a hover corner dock; the top bar is removed.
- (b) Slim top bar of 28 px with the book and crumbs only, everything else moves to the dock.
- (c) Keep the current top bar, merge the note bar into it.
- **Recommended: (a).**

**Q3. Auto-hiding interface while writing.**
- (a) On by default: chrome fades to ink-4, legend hides, and it returns instantly on any move.
- (b) Off by default (opt-in).
- (c) Only in a separate "foco" mode toggled by a key.
- **Recommended: (a).**

**Q4. Signature typeface.**
- (a) Self-host one variable prose face (≤ 60 KB, lazy) as the default.
- (b) System faces only (zero bytes).
- (c) Offer it as an optional download in settings.
- **Recommended: (b) for v3.0, then revisit (a) after measuring.** Performance pillar first.

**Q5. Canonical spring table** (the open mismatch since 2026-11-25).
- (a) Adopt the v3 table in §P5 on all clients: lower bounce than web v2, faster than v1.
- (b) Keep web v2 and fix the Mac to match.
- (c) Make the Mac's stiffer set canonical.
- **Recommended: (a).**

**Q6. Themes.**
- (a) Keep all 12 and add lumi-noite/lumi-dia as the default with "Seguir o sistema".
- (b) Keep the 12 with no new themes.
- (c) Cut to a curated 6.
- **Recommended: (a).** The identity themes stay in every option.

**Q7. Theatrical motions from v2** (book cover swing, pointer-parallax blooms, double sync ring, rotating wordmark in the working view).
- (a) Remove them in v3.
- (b) Keep them only on "Movimento: completo" and make the new default "suave".
- (c) Keep them as is.
- **Recommended: (a).**

**Q8. Mac haptics and Liquid Glass.**
- (a) Both, behind settings: haptics on by default; glass on macOS 26+ for the explorer, palette and hover card.
- (b) Glass only.
- (c) Neither.
- **Recommended: (a).**
