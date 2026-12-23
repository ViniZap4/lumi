# lumi design language

Status: **v3 "papel que respira"**, 2026-11-26 (Phase 3, WP 1.1 spec part). v2 (motion v2, rich prose palette, space pass, Livros shelf) and v1 (2026-11-25) are superseded; §13 lists what changed. This applies to every lumi client: web (reference implementation), Apple (macOS first) and TUI. It refines SPEC-PARTE2 §1 ("look and motion") and keeps its limits.

Inputs: `docs/phase3/PHASE3-PROPOSAL.md` (§1 principles, C14–C17, Q5, Q6 and §7 owner decisions, all accepted) and the research reports `docs/phase3/research/01-design.md` and `02-ux-vim-psychology.md`. Keys are allocated in `docs/SPEC-KEYMAP.md`; performance budgets live in `docs/PERF-BUDGETS.md` (WP 0.4).

Source of truth in the web client (unchanged locations, new numbers):

- `src/styles/tokens.css`: every colour, depth, type, space, shape and motion token.
- `src/lib/motion.ts`: the spring numbers (with a test that keeps the CSS `linear()` strings in sync), the integrator, the shared rAF engine and the motion level.
- `src/lib/motion-actions.ts`: the choreographies built on it.
- `src/lib/prose-palette.ts`: the prose palette, calm and rich, contrast-checked per theme.
- `src/lib/ambient.ts`: the page glow and the pause while the tab is hidden.
- `src/lib/rest.ts` (new, WP 1.3): the rest-state machine (§8.3).

Machine-readable contracts in `lumi-spec` (`spec/` in every repo):

| Family | What it pins | Section |
|---|---|---|
| `vectors/motion/springs.json` | the canonical spring table | §6.1 |
| `vectors/rest/rest.cases.json` | rest states, auto-hide and the zen reveal timing | §8.3, §9 |
| `vectors/syncglyph/syncglyph.cases.json` | sync glyph per book status and event | §8.5 |
| `vectors/keymap/`, `vectors/vim/` | keys (owned by SPEC-KEYMAP) | — |

A client conforms when its CI runs these vectors and passes them. Prose below explains the vectors; when they disagree, fix whichever is wrong in the same PR.

---

## 0. Papel que respira (principles)

The owner's brief for Phase 3: *"extremamente minimalista"* and *"extremamente vivo"* at the same time, alive without AI. lumi stops being alive through decoration and becomes alive through **response**. At rest it is a quiet page. The moment you act, it answers within one frame with physical, legible motion. People, sync and time appear as soft light at the edges.

1. **The text is the interface.** At rest, everything that is not the user's words sits at `ink-4` or is gone. Single-pane edit chrome is 28 px (v2: 98 px).
2. **Minimal at rest, vivid in response.** Every key gets a visible answer within one frame, and nothing answers a key that was not pressed. Nothing moves unless something happened. The contrast between quiet writing and vivid navigation is what reads as alive.
3. **Life is state made visible.** Every animation maps to a real signal: presence, sync, recency, a result, a key press. Decorative ambient motion is capped at one element, and it stops (§8.3).
4. **One light.** The accent is one entity, the *lamp* (§8.4). It sits where focus is and travels when focus moves. If two things glow, one of them is wrong.
5. **Quiet scales with intent.** Writing makes the app quieter, navigating makes it louder, idling lets it breathe and then still.
6. **Presence is light at the edges.** Collaborators, sync and time are faint light in the margins, never badges in the middle (calm technology: the reading area is the centre and gets no unsolicited motion except remote-edit flashes in the visible range).
7. **Input is sacred.** No key handler awaits an animation, network or AI. Motion that cannot fit the budget (`PERF-BUDGETS.md`) is cut; the first candidate is ink settle (§6.10).
8. **No AI dependency.** Every rule here holds with AI off. An AI agent is one more presence (a peer with a name, colour and caret); it needs no new primitive (§6.12).
9. **Parity of meaning, not of pixels.** Web is the reference. The Mac goes richer (materials, haptics). The TUI conveys the same states in glyphs and colour. Parity is proven by the shared vectors.

Test for any new piece of motion: *which real signal does it show, and does it fit the attention budget (§6.11)?* If neither has an answer, it goes.

---

## 1. Personality: alive, calm, precise

| | means | never |
|---|---|---|
| **Alive** | Things respond. The lamp travels, the cursor glides, a remote edit glows once, the sync glyph exhales when your work is safe. | Gimmicks, perpetual motion, confetti, typing particles or sounds. |
| **Calm** | At rest the screen is a page. Ambient light is one element and stops after a while. Hue carries meaning only. | Flashing, bouncing for its own sake, rainbow text, badges and counters that nag. |
| **Precise** | Every movement explains a change of state: where something came from, where it went, what has focus. | Decorative motion that hides state, anything on the typing path that blocks input. |

---

## 2. Colour

### 2.1 Inputs

Each theme provides 15 colours (background, overlay, selected, text, text-dim, muted, border, separator, primary, secondary, accent, success, warning, error, info) plus six logo colours. [`SPEC-THEMES.md`](./SPEC-THEMES.md) §4 defines them, for lumi's themes and for a person's theme file alike. Components never use these raw.

**Catalogue.** `spec/themes/catalog.json` is the only source: 73 themes in the families *lumi · acessibilidade · orgulho · clássicos* (SPEC-THEMES §8.0). The default pair is **Lumi Noite** (warm graphite paper, one desaturated blue lamp) and **Lumi Dia** (warm off-white paper, the same lamp), under **"Seguir o sistema"**; a theme someone already chose stays. Typeface: system faces only for 3.0.

### 2.2 Derived ramps (oklch)

All ramps are `color-mix(in oklch, …)` of the inputs, so every theme, light or dark, gets the same structure.

| token | recipe | use |
|---|---|---|
| `--surface-sunk` | overlayBg 55% + background | wells, inputs |
| `--surface-0` | background | the page, the reader |
| `--surface-1` | text 3.5% over background | raised rows, kanban cards |
| `--surface-2` | text 6% | active segment, keycaps |
| `--surface-3` | text 9% | switch track |
| `--ink-1` | text | body, titles |
| `--ink-2` | text 78% | secondary text |
| `--ink-3` | text 58% (66% light) | metadata and labels a person must read |
| `--ink-4` | text 36%, then pulled to 2.2:1 (SPEC-THEMES §5.2) | decoration only: the margin line at rest, separators, counts |
| `--accent` | primary | the lamp, carets, links |
| `--accent-ink` | primary 82% + text | accent text |
| `--accent-wash` / `-soft` / `-line` / `-glow` | primary at 9 / 16 / 45 / 34 % alpha | lamp wash, selected fills, rings, light |
| `--hairline-soft` / `--hairline` / `--hairline-strong` | border at 36 / 62 / 90 % | dividers, by importance |
| `--mode-normal/insert/visual/replace` | primary / accent / secondary / error | vim mode colour (§6.7) |

### 2.3 Hue carries meaning

**Rule: hue carries meaning; hierarchy is carried by weight, size and space.** The accent is light, not paint: thin lines (the 2 px lamp edge, the caret), washes (≤ 16 % alpha) and glows under the thing that has focus or is being moved. A solid accent fill is allowed only on the one primary button of a view.

Chrome uses **no hue** except the mode pill, the lamp and status exceptions (error, warning). Budget: ≤ 2 hues visible in any 600 × 400 region of reading text, code blocks excluded. Kind icons (explorer, internal link icons, issue type marks) are exempt from the hue budget: their tone is meaning, and the icon shape carries the kind on its own (amended by SPEC-CORES-TIPOS §4, §8).

### 2.4 Light and dark

Same tokens in both. Light themes (`[data-theme='light']`): shadows use an ink-tinted colour (`rgb(40 48 80)`) at about 45 % of the dark strength, glass is denser (78–90 % over overlayBg), surfaces derive from overlayBg.

**Contrast floors** (checked for every built-in theme; the method is SPEC-THEMES §5): 4.5:1 for body text (`ink-1`, `ink-2`); 3:1 for UI text and icons (`ink-3`); `ink-4` ≥ 2.2:1 and is **never** the only carrier of meaning. The margin line at rest sits at `ink-4`, so every exception it shows (§8.5) is also carried by text or tone.

### 2.5 Prose palette: calm (default) and rica

Setting **"Cor do texto": calma (padrão) · rica**, on all three clients. `lib/prose-palette.ts` derives both per theme and pulls each colour toward the theme's ink until it clears its floor on the surface it sits on.

**Calma** (default):

| element | treatment | floor |
|---|---|---|
| h1 / h2 / h3 / h4 | `ink-1` at weights 680 / 620 / 600 / 600; scale 1.25 (2.0 / 1.5 / 1.25 / 1.0 em, h4 small caps); one 1 px `hairline-soft` under h1 only; no coloured bars or rules | 4.5 |
| bold / italic / strike | weight only / style only / ink at 62 % with an ink line; never a hue | 4.5 / 4.5 / 3 |
| link | accent; resting 1 px line at 40 %, solid line draws in on hover (glide) | 4.5 |
| inline code, code block | one syntax palette (as v2), on a neutral `surface-1` pill / block | 4.5 (comment 3) |
| callouts | the kind colour in the title line only, body in ink, 3 % tint | 4.5 on the tint |
| ==mark== | warning tint (≤ 38 %) | 4.5 on the tint |
| task boxes | ink-3 outline; accent fill when done (check snap, §6.10) | 3 |
| #tags | hash hue (FNV-1a(name) mod 5), chip **outline** only, no fill | 4.5 |
| quote | 2 px `ink-4` bar, italic, no wash | 4.5 |
| tables | header weight 600 on `surface-1`; no zebra | 4.5 |
| list markers, hr, footnote refs | ink-3 | 3 |

On a typical note this drops the colour roles from about 11 to 5. The 2026-11-26 complaint *"está só com uma cor"* is still answered: links, code, callouts, tags and marks keep their hue.

**Rica** is the v2 palette, unchanged (h1 primary with the primary→secondary bar, h2 secondary rule, warm bold, secondary italic, primary list markers, tinted tables and quotes; the full table is in git history at v2 of this file). Mac computes both palettes once per theme. TUI maps calma to terminal cells (owner request 2026-12-04, "hard to see and understand"; `tui-client/ui/prose_*.go` draws goldmark's tree directly, no glamour):
- **headings:** a terminal has one type size, so hierarchy is weight, colour and rules: H1 bold primary over a heavy rule (`━`) across the measure; H2 bold primary with a light rule (`─`) to the measure's end; H3 bold ink; H4 bold secondary; H5 bold ink-3; H6 italic ink-3. Two blank rows above H1/H2, one above H3+; one row below H1/H2 and none below H3+, so a heading binds to its section;
- **inline code:** no padding; accent on a `surface-1` (`SelectedBg`) tint at 256 colours and up, accent only on 16 colours, backticks under `NO_COLOR`; it never breaks while it fits the measure, and its background never ends on a blank cell;
- **code blocks:** a full-measure `surface-1` box (256 colours and up) or a `│` gutter, chroma highlighting (text and punctuation keep the terminal's foreground), the language dimmed on the first row's right, long lines wrapped with `↪`/`┆`;
- **lists, quotes, callouts, footnotes:** hanging indents (wrapped lines continue under the text, not the marker); list markers ink-3, task boxes ink-3 / accent when done (done text ink-3); quotes a `│` ink-3 bar, italic; callouts a `┃` bar in the kind's colour, icon + bold title, `▾`/`▸` when foldable (the body always shows: the reader is a searchable buffer);
- **tables:** columns sized to their content (each column gets its longest word, the rest goes to the columns with the most text), cells wrap, alignment within the column, `│`/`─`/`┼` in the border colour, header bold; ASCII `|`/`-`/`+`;
- **links:** accent underline; an external link's host follows, ink-3 (`texto (example.com)`); wikilinks show the alias, else `nota › Título`;
- **==mark==** a 32 % warning tint (reverse video under `NO_COLOR`); **#tags** in one of five hues by FNV-1a(name);
- **embeds** the terminal cannot draw: a one-line chip at the margin, `▣ foto.png  imagem · 480px · centro` (icon accent, meta ink-3); alignment is told, not drawn. Drawn images keep their alignment;
- **measure:** 88 columns, centred in a wide pane.

Rica maps the heading ramp 1:1 as before.

### 2.6 Prose ornaments: calm by default (Personalização de tema)

Owner decision 2026-12-01: every prose ornament ships in its calm, minimal variant; the decorative variant is an opt-in. Each ornament is one **theme-level token**, so the reader, the split preview and Live Preview always agree. The options live together under **Personalização de tema**, in the Appearance section of settings.

**Divisor** (`---`), the first ornament:

| value (pt-BR) | look | token |
|---|---|---|
| **Linha** (default) | a plain 1 px hairline in `hairline-strong` (theme border at 90 %), generous vertical space (2.4 em above and below), no gradient, no glow | web `--md-hr: linear-gradient(var(--hairline-strong), var(--hairline-strong))` |
| **Gradiente** | the v2 look: a primary → secondary line at 55 %, fading in and out at the ends | web `:root[data-hr='gradient']` redefines `--md-hr` |

- **Web:** the `hrStyle` setting (`line` · `gradient`) sets `data-hr="gradient"` on `<html>`, or removes it. `.md-body hr` and the Live Preview `.cm-lp-hr` line both paint `var(--md-hr)`. The anonymous public reader always uses Linha.
- **Mac:** `LumiPreferences.hrStyle` (`hr_style` in `apple.yaml`) reaches the renderers through `MarkdownRenderStyle.hrStyle` (part of the fragment-cache key), `LivePreviewOptions.hrStyle` and the `\.markdownHrStyle` environment entry (hosted roots forward it like `\.theme`).
- **TUI:** a plain rule in the separator colour; no option.

Future ornaments join the same umbrella, each with a calm default and a decorative opt-in: the H2 underline, callout chrome, and glows.

---

## 3. Depth: elevation, glass, light

Elevation is layered shadows (contact + ambient + hairline ring), **three** tokens:

| token | used by |
|---|---|
| `--elev-1` | a hovered kanban card, raised rows on hover |
| `--elev-2` | canvas nodes, menus, toasts, the drop label |
| `--elev-3` | floating explorer, palette, hover card, the dragged kanban card |

`box-shadow` declarations go through these tokens only (target ≤ 30 in the web build). Kanban cards are paper on paper: `surface-1`, no ring, elevation only while hovered or dragged.

- **Glass** is only for surfaces that float over content. Web: **≤ 2 surfaces** (explorer, palette); the hover card and menus are solid `surface-1` with `--elev-2`. Mac: Liquid Glass (`glassEffect`, macOS 26) on the explorer, palette and hover card, behind a setting; never on the page. Never stack two glass layers.
- **Scrim.** A plain tint. No blur, no vignette (v2's vignette is cut).
- **Edge light.** A 1 px inset highlight on the top edge of glass panels only.

---

## 4. Typography

Two systems that never mix. System faces only (Q4 of report 01: no signature face in 3.0).

**UI (chrome).** Four sizes, proportional sans, tabular numbers in the margin line:

| token | px | use |
|---|---|---|
| `--text-meta` | 11 | margin line, legend, counts, pane titles in splits |
| `--text-base` | 13 | rows, buttons, crumbs, menus |
| `--text-title` | 15 | dialog and panel titles, explorer preview title |
| `--text-display` | 28 | the book home title, login |

Weights 450 / 560 / 680. Mono only for keys (`kbd`), paths in tooltips and code. The v2 sizes 12, 14, 16, 20 and 40 merge into these (WP 1.4).

**Prose (`.lumi-prose`).** One system for the reader, split preview, Live Preview, hover card, explorer preview, kanban cards and canvas text. Default 17 px sans (v2: 16), line-height 1.62, modular scale 1.25, measure from the "Largura de leitura" setting (estreita 68ch · média 84ch, default · larga 110ch · total). Serif and mono faces remain as options.

---

## 5. Space, radius, hairlines, icons

- **Grid.** 4 px (`--sp-1` … `--sp-7` = 4 8 12 16 24 32 48).
- **Radii.** 4 (keycaps, chips) · 8 (rows, buttons, cards) · 14 (floating panels, canvas nodes) · pill.
- **Hairlines.** 1 px, from the three hairline tokens. A 2 px line always means focus or mode.
- **Icons.** One sprite of **≤ 24 glyphs** (`note-icons.ts`, `LvIcon.svelte`, `date-icons.ts`), 16-unit grid, 1.25 px stroke, round caps, `currentColor`. At rest the only icons on screen are the note-kind glyph in the explorer (toned by kind), the kind icon before internal links (when on) and the sync glyph (amended by SPEC-CORES-TIPOS §6, §8); keys (`kbd`) are the primary iconography. Mac maps the same names 1:1 to SF Symbols. TUI keeps its Nerd-Font-free glyphs (`● ◦ ▎ ┃ │ ⠋`).
- **Dates icon set** (`date-icons.ts`, `DateIcon.svelte`; Apple `DateIcon`). One small line family for every chip that shows a date, a time, a recurrence or a reminder (Kanban cards and card detail, agenda, calendar, canvas node chips, Início's Hoje, the reminder toast). Same grid and stroke as above (1.25 px, non-scaling, round caps, `currentColor`), drawn for 11–14 px. Emoji never appear in chrome; the note text keeps its tokens (`📅 🔁 🔔 ⏳ 🛫 ✅ ➕`), which are source, not presentation.

  | name | meaning | SF Symbol |
  |---|---|---|
  | `calendar` | due / a day | `calendar` |
  | `overdue` | past due (with the error tone) | `calendar.badge.exclamationmark` |
  | `clock` | a time of day | `clock` |
  | `repeat` | recurrence | `arrow.triangle.2.circlepath` |
  | `bell` | reminder | `bell` |
  | `scheduled` | scheduled (⏳) | `hourglass` |
  | `start` | start (🛫) | `flag` |
  | `done` | done (✅) | `checkmark.circle` |
  | `created` | created (➕) | `plus.circle` |
  | `cancelled` | cancelled (❌) | `xmark.circle` |
  | `globe` | an external link without a site icon | `globe` |

  The icon leads the chip label with a 3–4 px gap and takes the chip's colour (tone included). An icon-only chip (recurrence in the agenda) carries an `aria-label`.
- **Site icons before external links.** 14 px, radius 3 px, 4 px before the text, on the baseline, the underline starting after it; it replaces the `↗` marker. Fallback is the `globe` glyph at the link colour, 72 % opacity. Images come only from the account's server (SPEC.md "Site icons"), never from the site.
- **Density.** "Densidade": confortável 30 px · compacto 24 px rows (unchanged).

---

## 6. Motion language

### 6.1 Springs (v3, canonical on all clients)

**One table for web, Mac and TUI** (Q6 accepted). It closes the 2026-11-25 mismatch: the Mac's stiffer `LumiSpring` constants (820/50, 600/40, 420/36, 620/30, 220/28) are replaced by these. Overshoot is **≤ 8 %** on every spring. Mass is 1. The machine-readable copy is `spec/vectors/motion/springs.json`; `motion.ts` `SPRING` (`motion.springs.test.ts`, which also checks the CSS durations), `LumiSpring.swift` (`MotionTokensTests`) and the TUI `springParams` (`design_port_test.go`) each assert it in a unit test. **Implemented on all three clients on 2026-12-01:** the mismatch is closed. CSS durations are `settle_ms` rounded up to 10 ms (snappy 320, glide 480, gentle 430, bouncy 510, soft 690); the Mac's AppKit approximations use the same numbers (`LumiSpring.settleDuration`).

| name | stiffness k | damping c | ζ | ω0 | 90 % rise | settle (±0.1 %) | overshoot | SwiftUI `.spring(response:, dampingFraction:)` | use |
|---|---|---|---|---|---|---|---|---|---|
| **snappy** | 700 | 42 | 0.794 | 26.46 | 112 ms | 318 ms | 1.7 % | (0.237, 0.794) | press, pills, small UI |
| **glide** | 420 | 30 | 0.732 | 20.49 | 133 ms | 480 ms | 3.4 % | (0.307, 0.732) | things that travel: the lamp, carets, panes, the folder carousel, landing |
| **gentle** | 260 | 30 | 0.930 | 16.12 | 220 ms | 430 ms | 0.03 % | (0.390, 0.930) | content and views arriving |
| **bouncy** | 420 | 26 | 0.634 | 20.49 | 119 ms | 503 ms | 7.6 % | (0.307, 0.634) | **only** things that pop into existence by user command: overlays opening, new canvas nodes, the kanban drop |
| **soft** | 150 | 22 | 0.898 | 12.25 | 277 ms | 687 ms | 0.16 % | (0.513, 0.898) | veils, rest-state fades |

Exact equivalents: SwiftUI `.interpolatingSpring(mass: 1, stiffness: k, damping: c)` (preferred; the `response`/`dampingFraction` pair is the same spring); TUI harmonica `NewSpring(FPS(60), ω0, ζ)`; web CSS `linear()` sampled from the same integrator (`--spring-*`, paired with `--spring-*-ms` = the settle time rounded up to 10 ms). The 90 % rise and settle columns come from integrating a unit step; they are what the shared table test checks (±2 ms).

Toasts and badges move from bouncy to glide (they are not created by a user command). Nothing uses bouncy on the typing path.

**Motion level** ("Movimento", Settings → Aparência; palette "Movimento: …"):

| level | meaning |
|---|---|
| **completo** (default) | everything in this document |
| **suave** | same choreography; travel × 0.4; no overshoot (every spring's ζ raised to ≥ 0.95, so CSS `--spring-snappy/glide/bouncy` take gentle's curve); **no rotation, parallax, 3D or scale beyond ±4 %** (vestibular caps) |
| **reduzido** | Reduce Motion v2 (§7.4): no transforms at all; state changes are opacity dissolves ≤ 100 ms or static highlights. The OS *prefers-reduced-motion* / `accessibilityReduceMotion` always maps here. |

Durations that are not springs:

| token | ms | use |
|---|---|---|
| tap | 90 | press feedback, hover tints |
| fade | 140 | colour and opacity changes |
| exit | 120 | every exit; always faster than its entrance |
| dissolve | 100 | the reduzido replacement for any motion |
| flash | 700 | remote-change flash; one sync ring 900 ms |
| breath | 1600 | the syncing glyph while bytes are in flight (≤ 10 s) |
| glow | 1667 (0.6 Hz) | the page glow, ≤ 30 s after arrival or idle entry |

### 6.2 Choreography rules

1. **Enter on a spring, exit quick but visible.** Exits are never instant in completo: an exit ghost plays on snappy while the real DOM is already final, so the key path never waits.
2. **Interruptible, never queued.** Every JS-driven motion is an integrated spring; a new target mid-flight keeps position and velocity.
3. **Origin is truth.** Things come from where they were: a row grows into the note title, a link into its hover card, a split from the side it was asked for.
4. **Stagger is a ripple, not a queue.** 16–35 ms steps, ≤ 240 ms total, ≤ 14 items, interactive from frame 0.
5. **Follow-through.** Mass shows as glide's small overshoot or a lean with velocity (kanban card ≤ 6° in completo, ≤ 0° in suave). Canvas pans coast with exponential friction (τ ≈ 260 ms).
6. **Anticipation is press.** A press scales to 0.96–0.985 at tap speed and springs back on snappy.
7. **One thing leads.** The element the user acted on moves first; context follows 40–70 ms later.
8. **Sequential, not ghosted.** Never cross-fade two different texts at 50 %.

Budget: an entrance on snappy, glide or bouncy reaches 90 % in ≤ 160 ms; an exit takes ≤ 140 ms; the only motion tied to the typing path is the caret glide (≤ 80 ms) and, if it passes its gate, ink settle.

### 6.3 Focus between panes

Focus is shown by the **lamp's edge shape** (§8.4) on the focused pane's top edge, plus a 1 px accent-line ring. Resting panes sit under an 18 % veil (28 % in the writing rest state). The v2 breathing top edge and the separate focus comet are merged into the lamp. Zoomed panes have no ring and no veil. Focus is never colour alone: ring + edge.

### 6.4 Ambient life

Exactly **one** ambient element may animate, and only on the home or an empty pane: the **page glow**, one radial bloom behind the measure, transform-only, breathing at 0.6 Hz for 30 s after arrival, then still. Arrival is the event it answers. It never plays in the idle rest state (§8.3; owner decision 2026-12-01): idle renders 0 frames from the moment it begins.

Cut from v2: the three drifting blooms with pointer parallax, the grain overlay, the 60 s turning wordmark outside home and login (the wordmark keeps its turning light on the home and login screens only, where it is the ambient element), and breathing on the focused pane edge and presence dots. Every ambient effect pauses while the window is hidden (`:root[data-hidden]`) and stops under reduzido.

**Pointer light** (`.glow`) stays on hoverable lists only, as the lamp's shadow: same hue, 40 % strength.

### 6.5 Feedback micro-interactions

| moment | motion |
|---|---|
| hover | 0.5–2 px lift (snappy) + tint (tap) |
| press | scale 0.96 (buttons) / 0.985 (rows, cards), tap; release on snappy |
| success | inline micro-feedback only (check snap, card land); never a toast |
| error | one damped shake of the thing that failed (360 ms, 5 → 4 → 2.5 → 1 px) + a pt-BR message in the margin line slot |
| undo | the restored element re-enters from where it went (FLIP), gentle |
| drag lift | scale 1.04, `--elev-3`, accent rim, lean with velocity (≤ 6°) |
| drop target | the receiving lane's title takes the lamp; an empty slot breathes only while a drag is in progress |
| landing | from the drop point into the slot on bouncy (7.6 % reads as weight); the lane count rolls its digit on snappy |
| canvas | new nodes pop on bouncy (scale 0.92 → 1); edges draw from their source (dash offset, soft) |

### 6.6 Presence

- **Peers in the margin line:** initials discs (≤ 3, then `+n`) in each collaborator's colour, 18 px, static. The 22 px note-bar avatars and their breathing dots are gone.
- **Presence ticks:** a 3 px tick in the **right gutter** at each peer's scroll position, in their colour: a scroll minimap of people. Ticks move only when the peer scrolls, and then on glide; they never breathe.
- **Remote carets:** the caret keeps the collaborator's editing mode (awareness `mode`, CRDT protocol §4.5). It's a block over the character in vim NORMAL/VISUAL (the character re-drawn in dark ink, the visual range tinted), an underline in REPLACE, and a 2 px line with a head dot in INSERT or without vim, all in their colour. The name tag pops on glide when the caret moves, types or changes mode, holds 1.5 s, then fades. The fade is timer-driven, so it also hides under Reduce Motion. The tag floats in its own layer over the text, always whole inside the pane (ellipsis past 240 px, pushed in from the sides). It sits above the caret, and below it on the first visible line or when it would cover the line being typed on or another tag; with neither side free, or under app chrome, it hides. It sits above editor text and decorations, below the local cursor and every overlay. The person's own other window has a quieter caret (70 %) with no name; hovering it says "Você, em outro lugar" / "You, somewhere else". An idle caret dims to 45 % over 12 s.
- **Remote caret glide** (web, Mac): a moved caret springs to its new place on glide, capped at 220 ms (web lands on its first pass through the target after ≥ 100 ms or at 220 ms; Mac caps the `CASpringAnimation`). Document changes shift carets instantly. Off under reduzido. Web `lib/remote-caret-glide.ts`, Mac `RemoteCaretsOverlay.swift` (now on the canonical glide).
- **Canvas, kanban and projects** (awareness `at`, CRDT protocol §4.5; web first, Apple and desktop later): the same language as in notes. A pointer on the canvas and an outline on the card, block or issue, in the person's colour, with the dark ink name tag that hides 1.5 s after the last movement; dimmed to 45 % after 12 s; the person's own other window at 70 % with "Você, em outro lugar" / "You, somewhere else". Movement glides on glide, capped at 220 ms, off under reduzido. A peer's drag or resize is a ghost in their colour at the target, and it goes without a jump when the real edit arrives. A connection they are drawing is a line in their colour from the block to their pointer. Two people on one item: both outlines show, and nothing is locked. The view's header has the initials discs of who is there (≤ 3, then `+n`). None of it takes pointer events, changes the layout, or moves the local person's focus or scroll. A person on an issue this account cannot see is only a disc in the header: no card, column or hint.
- **Remote edits:** the changed range flashes the accent once (700 ms) if it is in the visible range; the sync glyph rings once (§8.5), subject to the attention budget.
- **Recency:** §8.6.
- **AI agents:** §6.12.

### 6.7 Mode changes (vim)

The editing pane's left edge (2 px, fading downward) and the mode pill take the mode colour: normal = primary, insert = accent, visual = secondary, replace = error. The colour eases over 320 ms; the pill's width glides and its label cross-fades. The caret blink eases instead of switching hard; the caret glides ≤ 80 ms. The v2 mode **sweep** stays, shortened to **320 ms**, and the pill kick drops from 1.18 to 1.08 on snappy.

### 6.8 Loading → content

Skeletons have one compositor sweep (1.4 s). Content resolves out of the skeleton with opacity and a 3 px rise on gentle (the v2 2 px blur is cut). Skeletons reserve final metrics (CLS < 0.01).

### 6.9 Empty states (writable)

No illustrations. The life comes from the caret and the page glow.

- **Empty book:** the page itself, a blinking caret on a blank line and one ghost line at `ink-4`: *"Comece a escrever — a primeira linha vira o título."* The first key creates `sem-titulo.md` optimistically, then follows the CRDT join rule (create on the server, join empty, apply the typed buffer as ranged inserts after SyncStep2). Below, at `ink-4`: `-  explorar · gb  livros · Space Space  comandos`.
- **Empty folder** (explorer): *"Pasta vazia. `a` cria uma nota aqui."*
- **Empty search:** *"Nada com "{q}". `Enter` cria uma nota com esse nome."*
- **No books:** the wordmark lit on the page glow and two actions: "Criar um livro local", "Entrar num servidor".
- **Empty kanban lane:** a dashed slot that breathes only during a drag, and *"Solte aqui ou `o` para um cartão novo"*.

### 6.10 Choreography v3 (what you should see)

Engine unchanged from v2: `Spring` (semi-implicit Euler, ≤ 4 ms sub-steps, frame-rate independent), one shared rAF loop writing only `transform` and `opacity`, stopping when everything rests; `exitGhost()`; frame capture via `window.__lumiMotion`.

| # | moment | v3 | springs / timing | Mac | TUI |
|---|---|---|---|---|---|
| 1 | Explorer open | the panel grows from its trigger (scale 0.86 → 1, bouncy 7.6 %); columns dealt in 35 ms apart; the lamp flies from the pane edge and becomes the row slab | bouncy · glide | `.scaleEffect(anchor:)` + glass (26) | box draws at once |
| 2 | Explorer close | ghost collapses toward the trigger; the lamp flies back | snappy · glide | `.transition(.scale(0.86, anchor:))` | instant |
| 3 | Open note from explorer | row name flies to the page h1 (shared element); the old page leaves (110 ms); the new page's blocks rise | snappy · glide · gentle | `matchedGeometryEffect` | title accent for one 150 ms beat |
| 4 | Folder travel (l/h) | carousel with momentum (repeated presses add) | glide | velocity-preserving offset | instant |
| 5 | Cursor travel (j/k) | the lamp's row shape stretches along its travel with speed (scaleY ≤ 1.55) | glide | `scaleEffect(y:)` | highlight moves |
| 6 | Note opens (content) | first 10 visible blocks rise (y 18 → 0), 26 ms apart, only when a different note arrives | gentle | per-paragraph offset | instant |
| 7 | Pane split | the new pane unfolds from the divider; neighbours spring to size (FLIP) | glide | scale from the shared edge | instant |
| 8 | Pane focus | the lamp's edge travels from the old pane's top edge to the new one | glide | one `matchedGeometryEffect` lamp | border colour moves |
| 9 | Pane zoom | the pane expands from its box; the others recede (0.9, fade) | glide | `matchedGeometryEffect` | instant + badge |
| 10 | Vim mode change | colour sweep down the edge (320 ms); pill kick 1.08 | snappy · ease | sweep + pill scale | gutter colour |
| 11 | Presence | name tag pops (0.55 → 1); a peer's caret arrives with a short grow | glide | overlay label | "● Maya" in status line |
| 12 | Sync / remote change | **one** ring (to 2.6×, 900 ms); the glyph takes a 1.3 → 1 hit on snappy | snappy · 900 ms | `Circle().stroke` | dot accent for one 400 ms beat |
| 13 | Toasts (failures only) | spring up from the margin line (y 32, scale 0.9) | glide | `.move(edge: .bottom)` | status message |
| 14 | Palette | opens from just above (scale 0.94, y −12); results ripple (first 10, 18 ms); the lamp is the selection | bouncy · glide | `.scaleEffect(anchor: .top)` | instant |
| 15 | Hover card | grows out of the link (scale 0.3 × 0.2 from the link's x) | bouncy | popover from link point | box draws |
| 16 | Kanban | lift 1.04, lean ≤ 6° by velocity; neighbours make room on glide; the drop lands on bouncy | bouncy · glide | `.rotationEffect` from velocity + haptic | reverse video |
| 17 | Canvas | nodes pop from 0.6 + 14 px, 28 ms apart (≤ 14); edges draw after; pan coasts | bouncy · soft | `trim(from:to:)` | instant |
| 18 | ~~Home blooms with pointer parallax~~ | **removed** (Q6): replaced by the page glow (§6.4) | — | — | — |
| 19 | ~~Book switch cover swing~~ | **removed** (Q6): a gentle scope change (row 20) instead | — | — | — |
| 20 | Books ⇄ files, book switch | scope change: content arrives from another depth (1.06 / 0.94), opacity on gentle | gentle | `.scaleEffect` + opacity | instant |
| 21 | **Lamp** (new) | one light travels between targets, shapes row · edge · line (§8.4) | glide | one overlay | accent border/gutter |
| 22 | **Rest states** (new) | writing: chrome to `ink-4` on soft 520 ms; waking: **instant** (§8.3) | soft · 0 ms | `.animation(nil)` on wake | legend hides |
| 23 | **Check snap** (new) | a task tick fills the box on snappy and draws a 1 px strike over the line in 180 ms | snappy | same | `[x]` + dim |
| 24 | **Save breath** (new) | when the local replica persists, the sync glyph exhales once (scale 1 → 0.85 → 1, soft) | soft | same | none (the glyph stays static) |
| 25 | **Ink settle** (new, gated) | the last typed word eases `ink-2 → ink-1` over 140 ms via one CodeMirror mark decoration replaced per keystroke. **Ships only if typing p95 regresses < 0.5 ms**; otherwise cut | linear 140 | TextKit attribute | none |
| 26 | **Zen reveal** (new) | traffic lights and corner dock fade in at once on corner entry; hide ~600 ms after the pointer leaves (§9) | fade 140 / exit 120 | `NSWindow` buttons alpha | legend on prefix |

The v2 double ring (row 12) and the working-view wordmark rotation are also removed (Q6).

### 6.11 Attention budget

Binding for every Phase 3 work package and checked in review (and by `motion-frames.mjs` captures):

1. **≤ 2 peripheral animations at once.** Peripheral = anything outside the reading/typing centre: sync glyph, presence ticks, legend, toasts, which-key, AI progress.
2. **≤ 1 pulse per 4 s per source.** Further events from the same source coalesce into that pulse (the sync glyph shows the newest state statically; `syncglyph.cases.json` pins it).
3. **The centre gets no unsolicited motion** except a remote-edit flash in the visible range.
4. **Toasts only for failures and actions the user must take.** Successes get inline micro-feedback. At most 3 toasts stacked.
5. **No anxiety mechanics.** No unread badges, red dots, streaks or counters of things not done. Progress shows when you look.
6. **More than 3 active peers** collapse into one disc stack with a count.
7. **Idle stops everything** (§8.3): 0 compositor frames after the idle grace.

### 6.12 AI motion

AI uses the presence language (principle 8):
- an agent edit arrives as a peer: its own name (*"Claude (CLI)"*, *"Siri"*, *"lumi IA"*), colour and caret, the remote flash and a coalesced sync ring;
- an in-editor transform (`ga{motion}`, `:ai`) streams into a ghost layer (insertions in accent at 70 %, deletions dimmed to `ink-4` with a strike) with no CRDT traffic until accept;
- visual acknowledgement within 100 ms of `Enter` (the ghost caret appears); progress lives only in the mode pill (`IA` with a breathing dot, the one allowed breath while a run is live) and the legend (`Esc cancelar`); no spinner in the centre;
- the session-only provenance trace is a faint 2 px `ink-4` left-margin line, never a background.
Sealed books never show an AI presence that a server-side model could have produced.

---

## 7. Performance and accessibility rules (hard)

1. **Compositor only** for anything that repeats or runs over 140 ms: `transform` and `opacity`. One element at a time may use `clip-path`, a box-shadow or colour transition on hover/focus, or SVG `stroke-dashoffset` for ≤ 320 ms. `backdrop-filter` only on the ≤ 2 glass surfaces.
2. **60/120 fps.** No layout reads inside animation loops; FLIP reads once, before the change. `will-change: transform` only on large animated layers.
3. **Input never waits.** No `await` on an animation in a key handler; the DOM is final at once. Keys typed mid-animation apply immediately.
4. **Reduce Motion v2** (reduzido; the OS setting plus the app setting → `data-motion="reduce"`), replacing v2's "everything off" (C14):
   - **no transforms** of any kind: no translate, scale, rotation, parallax or 3D;
   - every state change stays perceivable through an **opacity dissolve ≤ 100 ms** or a static highlight: the remote flash becomes a static tint held 600 ms and removed with a dissolve; a sync ring becomes a dissolve; breathing becomes a solid glyph; the zen reveal is a ≤ 100 ms dissolve;
   - JS helpers return early (`motionAllowed()`), View Transitions are skipped, canvas inertia is off, the lamp jumps instead of travelling;
   - QA rule (09): a reduzido capture shows **0 transforms, opacity only, each ≤ 100 ms**.
5. **Vestibular caps** in suave (§6.1) and completo: no rotation larger than 6°, no parallax, no 3D, no zoom of the whole viewport.
6. **Hidden window/tab:** every animation is paused.
7. **Contrast:** §2.4 floors; focus is never shown by colour alone.
8. **Budgets** (normative numbers and gate policy: [`PERF-BUDGETS.md`](./PERF-BUDGETS.md), which wins on conflict; CI gates, not hopes; web motion measured in headless Chromium, 1440 px, `scripts/perf/motion-perf.mjs`, nightly via `scripts/perf/nightly.mjs`). The ones motion must respect: keystroke → paint p95 ≤ 8.3 ms (20 KB note) and p99 ≤ 16 ms (200 KB); lamp, explorer, palette, carousel and kanban drag p95 frame time ≤ 8.3 ms at 120 Hz (16.7 ms at 60 Hz; ≤ 17.5 ms in headless Chromium); no long task over 50 ms caused by motion; **0 frames after the 60 s idle grace**; CLS < 0.01; idle CPU per PERF-BUDGETS §3.1 (Mac < 0.5 % focused, 0 % occluded).

---

## 8. The shell: zero chrome, rest, lamp, sync, presence, recency

Q5 accepted: zero chrome (a 28 px margin line plus a hover corner dock), calm prose by default with "rica" as a setting, interface auto-hide while writing on by default. It ships behind the "Lumi 3" flag (strangler, §5b) and becomes the default after the owner judges motion captures. SPEC-PARTE2 §1–§2 point here.

### 8.1 Margin line (28 px)

One line at the bottom of the window replaces the v2 top bar (38 px), note bar (36 px), single-pane pane header (32 px) and status line (24 px). Proportional sans, `--text-meta`, tabular numbers, `ink-3` when awake and `ink-4` while writing. Items, left to right:

| # | item | rules |
|---|---|---|
| 1 | **mode pill** | `NORMAL`, `INSERIR`, `VISUAL`, `SUBSTITUIR`, `IA`; the only coloured object in the line |
| 2 | **crumbs** `livro / pasta / nota` | a click on the book opens Início (`gb`, LUMI-144); a click on a crumb opens the explorer there; a click on the note crumb renames (`r`) |
| 3 | **message slot** | one inline message at a time: errors, required actions, transition notices from SPEC-KEYMAP §6; banners (offline, orphan conflicts, book banners) become this slot plus a palette action |
| 4 | **view token** | `ler · ao vivo · fonte` (or `ler · editar · fonte` for boards/canvas); a click cycles; ⌘E / ⌘⇧E stay |
| 5 | **zoom token** | only while a pane is zoomed |
| 6 | **peers** | ≤ 3 initials discs, then `+n` (§6.6) |
| 7 | **sync glyph** | §8.5; text only for exceptions |
| 8 | **legend** (which-key line) | right-aligned; fades to `ink-4` 1.5 s after the last pending key; a pending prefix brings it back at full ink |

**On demand only:** path, counts, words, Ln/Col: while `g Ctrl-g` is pressed (vim's file info), on hover over the margin line, or with the setting "Mostrar detalhes".

**Splits:** each pane gets a 22 px title strip at `ink-3`; the focused pane's title is `ink-1` with the lamp on its top edge; pane actions appear on hover only. Chrome with splits: 50 px (v2: 130 px).

A real blocker (book revoked, needs login) is still the page itself, not a line.

### 8.2 Corner dock (mouse)

Four icon-only buttons in the **top-right** corner at `ink-4`: explorar, nova nota, comandos, ajustes. Opacity 0 until the pointer comes within 120 px of the corner, or while a pane is empty. Keyboard users never see it. It satisfies SPEC-PARTE2 §2 "a visible explorer button (mouse)" together with the clickable crumbs. Reveal: fade 140 ms; hide: exit 120 ms after the pointer leaves the 120 px zone. Mac: the toolbar is removed (`.toolbar(removing:)`), the titlebar is transparent with full-size content, and the dock sits in the same corner; the traffic lights stay visible outside zen. TUI: none (keys only).

A one-time hint *"Space Space abre comandos"* shows in the message slot during the first 3 sessions.

### 8.3 Rest states (awake, writing, idle)

One state machine on every client (`rest.ts` / `RestState.swift` / `rest.go`), pinned by `spec/vectors/rest/rest.cases.json`.

| state | entered by | what happens | exit |
|---|---|---|---|
| **awake** | start; any pointer move, navigation key, Esc, overlay open, window focus or becoming visible | chrome at full ink, legend visible, the page glow may run where it exists | ≥ 3 inserting keys within 1.2 s → writing; 60 s focused without input → idle |
| **writing** | the 3rd **inserting** keystroke inside a sliding window `(t − 1200 ms, t]`, in insert mode or Live, with "Esconder interface ao escrever" on | margin line to `ink-4`, legend and dock hidden, the lamp shrinks to the caret line, non-focused panes veil to 28 %, ambient stops. **Out: soft, 520 ms. In: instant.** Slow typing never leaves writing | any pointer move, Esc, navigation key or overlay open: awake in **0 ms** (no fade-in on the way back); the insert window is cleared |
| **idle** | 60 s of **focused, visible** time without input | every animation stops at once, breathing and the page glow included; chrome keeps the level it had (nothing comes back on its own): **0 frames, 0 % CPU** | any input → awake (an inserting key also starts a new writing window) |

- Constants: 3 keys, 1200 ms window, 60 000 ms idle. Exactly 1200 ms apart is outside the window. There is no idle glow (owner decision 2026-12-01: life is response, so nothing animates once idle begins).
- Inserting keys = keys that insert or delete text in insert mode or Live (not motions, not commands). Navigation keys and Esc never count.
- Window blur freezes the idle clock; focus is a wake event. A hidden window/tab sets `paused` (no frames at all) and its time never counts; becoming visible wakes.
- "Esconder interface ao escrever" off: writing is never entered.
- Zen (§9) is orthogonal: the machine runs the same, and chrome stays hidden unless revealed.
- reduzido: same states and timings; the writing fade becomes a ≤ 100 ms dissolve.
- TUI: writing hides the legend; idle schedules no ticks (as today).

Vector outputs per checkpoint: `state` (awake · writing · idle), `chrome` (full · quiet · hidden · revealed), `ambient` (may the one ambient element animate), `paused`.

### 8.4 The lamp

Today's four unrelated lights (cursor slab, pane focus comet, breathing top edge, pointer `.glow`) become **one lamp object per window**: an absolutely positioned, compositor-only element (a 2 px line plus a ≤ 90 px soft wash at `--accent-wash`) with three shapes:

| shape | where | look |
|---|---|---|
| **row** | explorer cursor, palette selection, focused kanban card, books row | 2 px left line + wash across the row |
| **edge** | the focused pane's top edge | 2 px top line + wash fading down 90 px |
| **line** | the caret line in the editor | wash ≤ 6 % across the line; no line in writing |

- It travels between targets on **glide**, keeping velocity, and stretches along its travel direction (the v2 slab maths, generalised).
- It is never duplicated. Overlays borrow it: the explorer opens and the lamp flies from the pane edge to the cursor row; on close it flies back.
- reduzido: it jumps (one ≤ 100 ms dissolve), never travels.
- Mac: one overlay with `matchedGeometryEffect` across targets. TUI: the accent colour on the focused element's border or gutter (`▎`, `┃`).

### 8.5 Sync glyph

One glyph in the margin line (and in each books-level row) expresses the seven book states of SPEC-LIVROS §4.1 as light. **No text when everything is fine.** Pinned by `spec/vectors/syncglyph/syncglyph.cases.json`, which takes the `bookstatus` reducer's output as input.

| status (SPEC-LIVROS) | glyph | tone | text | motion | TUI |
|---|---|---|---|---|---|
| `up_to_date` | dot | `ink-4` | — | none | `●` dim |
| `syncing` | dot | `ink-3` | — | breathes at 1.6 s **only while bytes are in flight, never longer than 10 s**; otherwise static | `↻` |
| `read_only` | lock | `ink-4` | — | none | `⊘` |
| `offline` | hollow dot | `ink-3` | `offline` (`offline · pendente N` with unsent edits) | none | `◌` |
| `needs_login` | dot | warning | `entrar` | none | `●` warning |
| `error` | dot | error | `erro` (reason in `gs`) | none | `●` error |
| `not_bound` (local) | none in the margin line; folder icon in rows | — | — | — | — |

Overlays on the calm states (`syncing`, `read_only`, `up_to_date`):
- **pending** unsent edits: warning **ring** + `pendente N` (`○` in the TUI); beats breathing;
- **conflict** (a *"(conflito offline)"* copy was created, CRDT protocol §12): error dot + `conflito`; beats pending; on offline it reads `offline · conflito`. `error` and `needs_login` beat both.

Events:
- **remote change:** one ring (§6.10 #12);
- **saved** (the local replica persisted): one exhale (save breath, #24), the only "your work is safe" signal; it replaces "Saved live";
- a second pulse within 4 s of the last one is coalesced (no motion; §6.11);
- in the idle rest state every change lands statically;
- reduzido: rings and exhales become dissolves, breathing becomes a solid dot.

In zen (§9) the glyph is hidden unless it carries text: exceptions always stay visible, as a lone glyph in the bottom-right corner.

`gs` opens the sync details panel (server, account, role, state, last sync, cursor/head, the last 5 errors, the agent activity list with per-change revert, and [Tentar agora] [Entrar] [Trocar servidor…] [Desligar]). It replaces the v2 sync popover.

### 8.6 Recency dot (C16)

One primitive, static: a **4 px dot** before the name of explorer rows, recents and books-level rows changed in the last 24 h.
- Colour: accent when someone else made the last change; `ink-3` when it was you.
- Opacity decays **linearly from 1.0 at 0 h to 0.2 at 24 h**, then the dot disappears.
- Computed from `updated_at` (and the last editor where known), zero extra network.
- No motion: the life comes from the data changing. A book someone else just edited visibly glows in the books level.
- TUI: `•` in accent (others) or ink-3 (you) for < 24 h, `·` dim beyond 12 h.

---

## 9. Zen mode ("Modo zen")

Owner decision (2026-11-26, PHASE3-PROPOSAL §7), on all three clients. An extremely minimal state for writing and reading: **only the page**.

### 9.1 What hides

| element | zen |
|---|---|
| margin line (mode pill, crumbs, view token, peers, legend) | hidden |
| corner dock | hidden; revealed with the traffic lights (§9.2) |
| pane title strips in splits | hidden; focus shows only as the lamp's edge |
| Mac traffic lights and title bar | **hidden**, like iTerm2's hidden title bar: no bar at all |
| sync glyph | hidden in calm states; exceptions (`offline`, `pendente N`, `conflito`, `erro`, `entrar`) show as a lone glyph + text in the bottom-right corner |
| message slot | errors and required actions still appear, bottom-left, then fade after 4 s; transition notices are suppressed |
| which-key popup, explorer, palette, hover card, help | unchanged: they are on demand |
| remote carets, presence ticks, remote flash | unchanged (they are the document, not chrome) |

Keys do not change in zen. Every surface keeps its keymap.

### 9.2 Reveal

- Moving the pointer into the **top-left hot corner** reveals the traffic lights (Mac) and the corner dock, which in zen is anchored top-left (after the traffic lights on the Mac, at the corner on the web).
- Hot zone: the rectangle from the window's top-left corner to 72 × 40 pt (covers the traffic lights), extended to cover the revealed dock while it is shown.
- Reveal is immediate (fade 140 ms). Leaving the zone starts a **600 ms** hide timer (exit 120 ms); re-entering within it cancels the hide; further moves outside do not extend it. Pinned in `rest.cases.json` (`zen:` cases).
- The window stays draggable from the revealed strip (Mac).
- reduzido: the reveal and hide are ≤ 100 ms dissolves.
- Keyboard users never need the reveal: every dock action has a key.

### 9.3 Toggles and persistence

- `:zen` (ex), palette **"Modo zen"**, `<leader>z` (`Space z`; SPEC-KEYMAP), and on the Mac the View menu item "Modo zen" with **⌃⌘Z**.
- The same toggles leave zen. `Esc` never leaves zen (it is vim's key).
- **Persisted per device**, never synced: web `localStorage` (`lumi.zen`, wrapped in try/catch, default off), Mac `Preferences` (`UserDefaults`), TUI its per-device settings file. Opening a book restores it.
- Zen and macOS full screen combine; zen does not enter full screen by itself.

### 9.4 Per client

| | web | Mac | TUI |
|---|---|---|---|
| hide | `data-zen` on `<html>`: margin line, dock and pane strips `display: none` (no layout cost while writing) | `window.titleVisibility = .hidden`, `titlebarAppearsTransparent = true`, `.fullSizeContentView`; the traffic lights fade to `alphaValue = 0` and are disabled (never `isHidden`: AppKit would lay the toolbar out under them); the toolbar items are removed (§8.2). The page runs up under the title bar with no strip: no top margin, `titlebarSeparatorStyle = .none`, and no scroll edge effect (macOS 26's scroll pocket would draw a band over the first line); the reveal overlays the page | hides the legend and the status line; pane dividers stay as thin `│` |
| reveal | a 72 × 40 px hot zone `pointermove` listener (passive) | `NSTrackingArea` on the top-left zone; buttons' `alphaValue` animates | the legend and status line show **while a key prefix is pending** or on `?`, then hide again |
| exceptions | bottom-right glyph | same | a one-cell glyph at the bottom-right of the last pane row |

The browser's own chrome is out of reach on the web; zen does not request the Fullscreen API.

---

## 10. Event → motion porting table

Where a row overlaps §6.10, §6.10 wins. Token numbers are §6.1's.

| # | UI event | web | token | Mac (SwiftUI) | TUI |
|---|---|---|---|---|---|
| 1 | Explorer opens | panel grows from trigger, glass | bouncy | `.scaleEffect(anchor:)`, glass (26) | draws at once |
| 2 | Explorer rows enter | `stagger()` 18 ms, ≤ 14 rows | gentle | `.delay(i*0.018)` | all rows at once |
| 3 | Cursor moves (any list) | the lamp, row shape | glide | lamp overlay | highlight moves at once |
| 4 | Folder in/out (l/h) | carousel | glide | velocity-preserving offset | instant |
| 5 | Note opens from explorer | row → h1 shared element | snappy · glide | `matchedGeometryEffect` | title accent for one 150 ms beat |
| 6 | Pane split opens | unfold from divider | glide | scale from edge | instant |
| 7 | Pane focus moves | the lamp, edge shape | glide | lamp overlay | border colour → accent; others `ink-4` |
| 8 | Pane zoom / unzoom | expand from box / FLIP back | glide | `matchedGeometryEffect` | instant + badge |
| 9 | Hover card | grows from the link | bouncy | popover from link point | box draws |
| 10 | Palette / sheets | opens from above | bouncy | `.scaleEffect(anchor: .top)` | instant |
| 11 | Toast (failure) | up from the margin line | glide | `.move(edge: .bottom)` | status message, 2.4 s |
| 12 | Error | shake 360 ms | shake | `.modifier(Shake)` | error colour |
| 13 | Press | scale 0.96 / 0.985 | tap → snappy | `ButtonStyle` | none |
| 14 | Hover | lift + tint; `.glow` on lists | snappy · tap | `.onHover` | none |
| 15 | Vim mode change | edge sweep 320 ms, pill | snappy · ease | edge + pill | gutter colour |
| 16 | Caret | 80 ms glide; eased blink | ease | TextKit caret glide | terminal caret |
| 17 | Remote caret | caret + tag; glide ≤ 220 ms | glide | `CASpringAnimation` ≤ 220 ms | coloured block + name in status line |
| 18 | Remote edit | range flash 700 ms; one sync ring | flash | highlight fade | accent gutter mark 700 ms |
| 19 | Presence arrives / leaves | disc pop / fade (static after) | glide | scale/opacity | "● Maya" in status line, static |
| 20 | Sync in flight | glyph breathes 1.6 s (≤ 10 s) | breath | Core Animation ≤ 30 fps | `↻` static |
| 21 | Saved | glyph exhales once | soft | same | none |
| 22 | Kanban drag / drop | lift, lean, land | bouncy · glide | rotation from velocity + haptic | reverse video |
| 23 | Canvas pan release | coast τ 260 ms | friction | predicted end + decay | none |
| 24 | Canvas node / edge | pop / draw | bouncy · soft | scale + `trim` | instant |
| 25 | Loading → content | sweep → resolve-in | gentle | `.redacted` → opacity | "…" then content |
| 26 | Home ambient | page glow 0.6 Hz ≤ 30 s | glow | `TimelineView(.animation(paused:))` | none |
| 27 | Rest: writing / wake | soft 520 ms out / instant in | soft | `.animation(nil)` on wake | legend hides / shows |
| 28 | Zen reveal / hide | fade 140 / exit 120 after 600 ms | fade · exit | button `alphaValue` | legend on prefix |
| 29 | Explorer drag-out to split | overlay steps aside, edge ghost glides | gentle · glide | drop delegate | n/a (keys) |
| 30 | Reduce Motion | §7.4 dissolves | dissolve | `accessibilityReduceMotion` | `--reduce-motion`: no beats, a static `…` for waits |

---

## 11. Porting notes

**Mac (SwiftUI).**
1. Replace the `LumiSpring` constants with §6.1 (`.interpolatingSpring(mass: 1, stiffness:, damping:)`) and add a test that reads `spec/vectors/motion/springs.json`. `RemoteCaretsOverlay` follows automatically.
2. Ambient `repeatForever` animations move to Core Animation at ≤ 30 fps and pause when occluded (`NSWindow.occlusionState`); idle CPU ≤ 1 % focused, 0 % occluded.
3. `@Observable RestState` drives `.animation(nil)` on wake; zen and the corner dock per §8.2 and §9.4.
4. Glass: `glassEffect` (macOS 26) on the explorer, palette and hover card, behind a setting. Haptics ("Tato", on by default, off under reduzido): `.alignment` on kanban drop and canvas snap, `.levelChange` on the split divider detent.
5. One `motionAllowed` helper honours `accessibilityReduceMotion` and the app setting.

**TUI (Bubbletea), calm (owner 2026-12-04: "less exaggerated animations").** A terminal redraws whole cells, so multi-frame slides, growing boxes and staggered rows read as flicker, not life. Every state change draws at once (explorer, splits, zoom, toasts, the mode pill, the hover card, rows); there is no frame loop.
- what stays is one timer per event: an opened note's title in accent for 150 ms, the sync dot in accent for 400 ms after a remote change, remote edits' accent gutter mark for 700 ms;
- the sync glyph is static in every state (`↻` while syncing, §8.5), never a spinner;
- a braille spinner only for a real wait (clone, sign-in, server check), shown after 300 ms, at 10 fps, stopping with the wait;
- the spring table (§6.1) stays pinned in `ui/motion.go` for parity (`design_port_test.go`); the TUI animates none of it;
- the lamp is the accent on the focused element's border or gutter; mode colour on the pill and the cursor line's `▎`;
- the margin line is the single status row (`ui/chrome.go`) with the legend merged in; zen per §9.4; rest: writing hides the legend;
- terminal-native: lumi draws on the terminal's own background and foreground (setting `background: auto|terminal|theme`; a theme may ask to fill), colours follow the terminal's profile (truecolor, 256, 16) and `NO_COLOR` keeps attributes only (selection in reverse video);
- idle schedules nothing (0 wakeups/s); `lumi --reduce-motion` (also `REDUCE_MOTION` or the setting) drops the beats and spinner frames too.

**Web.** `rest.ts` sets `data-rest="awake|writing|idle"` on `<html>`; CSS keys every chrome fade off it, so the typing path does no JS work on a state change beyond one attribute write.

---

## 12. Settings added (all clients)

| setting (pt-BR) | values | default |
|---|---|---|
| Cor do texto | calma · rica | calma |
| Esconder interface ao escrever | ligado · desligado | ligado |
| Modo zen | ligado · desligado (per device) | desligado |
| Mostrar detalhes (margin line) | ligado · desligado | desligado |
| Tema | Seguir o sistema · (the catalogue, and themes by file) | Seguir o sistema |
| Tato (Mac only) | ligado · desligado | ligado |
| Vidro (Mac only, macOS 26) | ligado · desligado | ligado |
| Movimento | completo · suave · reduzido | completo |
| Divisor (Personalização de tema, §2.6) | Linha · Gradiente | Linha |

Nothing is removed.

---

## 13. Changes from v2

| area | v2 | v3 |
|---|---|---|
| springs | web/TUI 700/38, 380/26, 260/28, 400/20, 150/22; Mac 820/50, 600/40, 420/36, 620/30, 220/28 (mismatch) | one table, §6.1; overshoot ≤ 8 %; shipped on web, Mac and TUI 2026-12-01 |
| theatrical moments | book cover swing (−24°), pointer-parallax blooms, double sync ring, working-view wordmark rotation | **removed** (Q6) |
| Reduce Motion | everything off | no transforms; ≤ 100 ms dissolves keep feedback (C14) |
| chrome | 98 px (130 with splits), location ×3, sync ×3 | 28 px margin line + corner dock (50 with splits) |
| prose colour | rich by default | calma by default, rica as a setting |
| elevation, radii, UI sizes | 5 / 6 + pill / 8 | 3 / 3 + pill / 4 |
| glass | 18 surfaces | ≤ 2 web, 3 Mac (macOS 26) |
| lights | slab, comet, breathing edge, pointer glow | one lamp |
| ambient | 3 blooms, grain, wordmark, breathing everywhere | one page glow, stops; idle = 0 frames |
| sync | dot with text, "Saved live", popover | one glyph, text only for exceptions, `gs` panel |
| new | — | rest states, recency dot, presence ticks, check snap, save breath, ink settle (gated), attention budget, zen mode |
