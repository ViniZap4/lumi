# Navigation, hints, panel, windows, icons, loose files (SPEC-NAVEGACAO)

Status: **normative**, 2026-12-06 (owner UI requests of 2026-12-06). Applies to web, Apple (Mac first) and TUI unless an item says otherwise. Keys live in [`SPEC-KEYMAP.md`](./SPEC-KEYMAP.md) (§4.10 is the allocation of this spec) and `spec/vectors/keymap`; this file owns the behaviour. Visuals and motion follow [`DESIGN-LANGUAGE.md`](./DESIGN-LANGUAGE.md); panes, hover and Kanban stay as in [`SPEC-PARTE2.md`](./SPEC-PARTE2.md); the projects screen is [`SPEC-PROJECTS-V2.md`](./SPEC-PROJECTS-V2.md) §6.

Owner rule applied: for every open question the recommended option is adopted. Only two hard-to-reverse choices are surfaced (§9).

| § | item | summary |
|---|---|---|
| 1 | Back/forward history | pane-local, browser-like, `Ctrl-o`/`Ctrl-i`, `⌘[`/`⌘]`, `Alt-←/→`, mouse buttons, toolbar |
| 2 | Issues: lista, quadro, árvore in one tab | one "Issues" view with a display toggle (`v`), remembered per project |
| 3 | Hint mode everywhere | `f`/`F` everywhere but the vim editor; `Space h`/`Space H` there |
| 4 | Floating side panel | issue/card peek, docked right or left, `Tab`, `Ctrl-w P`, `Ctrl-w L/H` |
| 5 | Independent windows | calm start, own layout and history; web = new browser tab |
| 6 | Per-type icons | one registry: SF Symbol, web path, TUI glyph |
| 7 | Loose files and folders | Mac `⌘O`, Finder "Abrir com", `lumi open <path>`; no implicit book |
| 8 | Rollout, tests, vectors | |
| 9 | Owner decisions | two |

---

## 1. Back/forward navigation history (p1)

**Model.** Every **pane** owns a history: a list of entries and a cursor, like a browser tab. Going back or forward re-renders **that pane only**; other panes, the layout and the explorer are untouched. It is also the vim jumplist, widened across notes: `Ctrl-o` goes to the previous place, `Ctrl-i` to the next.

### 1.1 What navigates (pushes an entry)

A navigation that **replaces what the pane shows** pushes one entry; the pane then shows the new target:

- opening a note from the explorer, a link (`gf`, `Enter`, click), a wikilink, a heading/block link to another note, `Space g h` Início, a search result, a deep link opened in this pane;
- opening a canvas, a Kanban board, a `lumi-view: table` note, the calendar/agenda pane, the project view (a **view change updates** the entry instead, decision D2 of [`SPEC-NAVEGACAO-PROJETOS.md`](./SPEC-NAVEGACAO-PROJETOS.md) §5, amended 2026-12-11), a fullscreen issue (the issue note opened from a board/list), the settings view, the book home, the books overview, Início;
- a heading or block link **inside the same note** that moves more than one viewport (`gf` on `[[#Título]]`, `Space y h` results, outline jumps).

Not entries: scrolling, the cursor moving, switching Reading ↔ Live ↔ Source (it **updates** the current entry's `mode`), opening a split (the new pane starts its own history, see §1.5), opening a floating panel (§4), the explorer, palette, hover card, hint mode and modals (they are overlays; `Esc` closes them), filter text, selection.

### 1.2 What an entry stores

```
{ book,                      // vault id + account key (server_url, username) or local book path
  target,                    // one of: note{id, path} | project{note, tab, display, filter} | calendar{mode, date}
                             //        | home | settings{section, scope} | books.overview | issue{note} | loose{path}
  mode,                      // reader | live | source | board | canvas | table | project-view
  scroll,                    // {anchor: heading slug or block id or null, offset: fraction 0..1}
  cursor,                    // {line, col} (text modes), {card} (board), {node} (canvas), {row} (lists)
  at }                       // monotonic clock, for debugging only; never shown
```

Restoring an entry reopens the target in the pane's last mode for it (`mode` as stored), scrolls to `scroll`, puts the cursor on `cursor` and **never steals focus from the pane** (it stays focused). Text content is not stored: entries are addresses, so a note edited meanwhile restores to the nearest anchor, then the nearest line.

### 1.3 Rules

- **Dedupe.** Pushing an entry equal to the current one (same book, target, mode class) **replaces** it (it updates `scroll`/`cursor`); it never stacks duplicates. An entry equal to the immediately previous one is dropped when going forward over it.
- **Truncate.** A push from the middle of the history discards the entries ahead (the browser rule).
- **Limit 100** entries per pane; the oldest is dropped. A cross-book entry counts the same.
- **Stale entries.** A deleted or no-longer-readable target (note removed, access revoked, book unlinked, loose file gone) is **skipped** while moving, with one toast "Nota removida" / "Sem acesso" per move; moving past all of them stays where it was (no wrap).
- **Cross-book panes** (SPEC-PARTE2 §3.1) keep their book in the entry; going back to another book's note opens it as a cross-book pane, never switching the window's book chip.
- **Session only.** Memory only: no disk, no IndexedDB, no sync, no replica store (LGPD: a history is a reading log). The web keeps it in `sessionStorage` per tab so a reload survives; closing the tab or quitting the app drops it. Sign-out and `vault.revoked` drop the entries of that account at once.
- **Edge feedback.** At the oldest/newest entry the key does nothing and the margin line shows "início do histórico" / "fim do histórico" (a 1.2 s notice, no toast, no motion beyond the shake the design language already uses for a refused key; none under Reduce Motion).

### 1.4 Keys and gestures

| gesture | back | forward | where |
|---|---|---|---|
| vim | `Ctrl-o` | `Ctrl-i` | every pane context outside text insert: reader, preview, board, canvas, Início, project view, calendar, settings, books overview |
| vim in the editor (Normal/Visual) | `Ctrl-o` | `Ctrl-i` | **keep vim's jumplist inside the buffer**; when the jumplist has nothing older/newer (`jumps: false`) the key falls through to `nav.back`/`nav.forward`. So repeated `Ctrl-o` keeps going: jumps inside the note first, then the previous note (owner decision 1, §9) |
| leader | `Space [` | `Space ]` | everywhere the leader works; **the TUI's forward** (a terminal sends `Tab` for `Ctrl-i`, so the TUI binds `Ctrl-i` only where `Tab` is free: reader, preview, project view, Início) |
| Mac | `⌘[` | `⌘]` | all contexts, the editor included (also the menu items Go ▸ Voltar / Avançar) |
| web | `Alt-←` | `Alt-→` | all contexts but a focused text field in insert (there they are word motion); `⌘[`/`⌘]` also on macOS |
| mouse | button 4 (back) | button 5 (forward) | over a pane: that pane; elsewhere: the focused pane. The web catches them (`auxclick`/`mouseup` button 3/4, `preventDefault`) and keeps one **sentinel** browser-history entry so the browser's own Back/Forward (and trackpad swipe) become `nav.back`/`nav.forward` instead of leaving the app; the hash route is updated with `replaceState`, never `pushState` |
| toolbar | `‹` | `›` | in each **pane header** (the pane's own history); disabled (dimmed, not hidden) at the ends; long-press or right-click lists the entries (title + kind icon) to jump to one |
| existing | `H` / `L` in the reader (web, Apple) | | stay as aliases of `nav.back`/`nav.forward` for the reader (they were note history, `note.history.*`; SPEC-KEYMAP E3 keeps the TUI's vim `H L`) |

`explorer.history.*` (`H`/`L` inside the explorer) is the explorer's own folder history and does not change.

### 1.5 Splits, panes and deep links

- A **new split** (`Ctrl-w v/s`, link in a split) starts with a **copy** of the source pane's history truncated to its current entry, plus the new target (like duplicating a tab), so `Ctrl-o` in the new pane returns to the note it was split from. The other pane is unaffected.
- `Ctrl-w q` discards the pane's history. `Ctrl-w o`/`z` keep every history. Moving a pane (drag) moves its history with it.
- Restoring a saved layout (SPEC-PARTE2 §3, per book per device) opens each pane with a **one-entry** history.
- A deep link or `lumi://open` into a window that is already open behaves like following a link in the **focused pane** (pushes an entry); into a new window it makes the first entry (§5).
- Layout actions (split, close, zoom, equalize) are never entries; `nav.back` never reopens a closed pane.

### 1.6 Alive

The restored pane uses the shared-axis slide on the swift spring, travelling toward the side of the move (back = from the left, forward = from the right), at most 220 ms, interruptible by the next key; instant under Reduce Motion (DESIGN-LANGUAGE §7, "back"). Never blocks input.

---

## 2. Issues: lista, quadro and árvore in one tab (SPEC-PROJECTS-V2 §6)

> **Superseded 2026-12-11** by [`SPEC-NAVEGACAO-PROJETOS.md`](./SPEC-NAVEGACAO-PROJETOS.md) §2: one bar of six views (`1` Quadro · `2` Lista · `3` Árvore · `4` Ciclo · `5` Roadmap · `6` Relatórios), Quadro by default, `v` opens a view picker, a view change updates the history entry. Kept below as the P0 history.

The project view's header becomes **`Issues` | `Roadmap`**. Lista, Quadro and Árvore are three **displays** of the one Issues view, chosen with a segmented control `Lista · Quadro · Árvore` at the right of the filter bar. Same filter, same lens, same grouping, **same cursor row/card/node** (the issue under the cursor stays selected when the display changes) and same open panel (§4); only the arrangement changes. Roadmap stays its own tab (a different data source, `roadmap.read`).

| key | command | meaning |
|---|---|---|
| `v` | `project.display` mode=next | cycles Lista → Quadro → Árvore → Lista (Issues only; in Roadmap `v` does nothing) |
| `Space P l` / `Space P k` / `Space P t` | `project.open` | open the project in that display (v2's keys, unchanged) |
| `1` `2` `3` `4` | `project.tab` view=list / board / tree / roadmap | **aliases for one release**: `1`-`3` set the display, `4` goes to Roadmap (SPEC-KEYMAP E12 unchanged); the release after, `1` = Issues, `2` = Roadmap and `3`/`4` start counts |
| `]v` / `[v` | `project.tab.next` / `.prev` | one release: next/previous of the four, as before; after it they step Issues → Roadmap and back |

- **Remembered per project**, per device (web `localStorage` `lumi:display:<book>:<project>`; Apple `UserDefaults`; TUI `config.yaml` `project_display`). Default Lista. Not in the project note (it is a view preference, not data) and not synced. A pane's `?view=` hash (web) carries `issues|roadmap` plus `&display=list|board|tree`; the old values `view=list|board|tree` still parse.
- Keys inside each display do not change (the SPEC-KEYMAP §4.9 table): `H L J K x m t p > < c r V dd yy e a A`, `z o/c/a` in Árvore, `s b/c/m/o/n/a`, `s g`.
- Changing display is a history entry (§1.1) and uses the shared-axis spring on the rows/cards (≤ 220 ms; FLIP so a card moves from its row to its column), off under Reduce Motion.
- The pane header, status line and `?` legend name the display ("Issues · Quadro").

Cross-refs: SPEC-PROJECTS-V2 §6 mock and §6.1 table, SPEC-KEYMAP §4.9.

---

## 3. Hint mode `f` everywhere (Vimium-style)

### 3.1 Which key

`f` starts hint mode and `F` starts it in "open elsewhere" mode **in every context except the vim editor's Normal/Visual modes and text inputs**. This is a *completion* of the Q7 decision (hint mode is `f` everywhere): the contexts below gain it.

| context | `f`/`F` before | now |
|---|---|---|
| `reader`, `preview`, `explorer`, `board.*`, `canvas.*`, `home` | yes | unchanged |
| ~~`books` (switcher)~~ (removed 2026-12-10, LUMI-144), `books.overview`, `settings`, `panel`, `projects2`/`project`/`calendar` on the **TUI**, the empty book home | partly | **yes** |
| `editor.normal` / `editor.visual` | vim `f{char}` | **stays vim's `f`/`F`** (find char). Hint mode is **`Space h`** (`hints.start`) and **`Space h` + `Shift`: `Space H`** (`F`). `Space f` is taken (finders), `Space h` was free |
| any context, including the editor in insert and a modeless editor | none | `Ctrl-Shift-h` (web) / `⌘⇧H` (Mac): `hints.start`, so a keyboard user who is typing can still reach the chrome |

`Esc` leaves the editor's insert mode first, then `Space h`; hint mode never swallows keys typed into a text field. In a text input (filter, quick capture, palette query) `f` types the letter as it always has.

### 3.2 What gets a label

Everything a pointer could click or a person could Tab to, **inside the visible viewport**, in the active layer:

links and wikilinks (reader, preview, Live widgets), note tabs and pane headers (history buttons, zoom, close, the `Issues|Roadmap` tabs, the display segments, view tabs), toolbar and status-line buttons and chips (book chip, sync dot, filter chip, the "Pendente" chip), buttons and menu items, Kanban cards and lanes, canvas nodes, project/issue list rows and tree rows, calendar items, explorer rows (the floating explorer is its own layer), switcher rows, settings rows and sections, Início rows, checkboxes/task markers, callout fold toggles, toasts' actions ("Desfazer"), table grid cells' actions, the floating panel's fields and close button, and focusable text fields (activating one focuses it; the next key types).

Disabled controls get no label. Offscreen targets get none (scroll first). At most **196** targets; beyond that the ones farthest from the cursor/focus are dropped.

### 3.3 Scope and layers

Hints are computed for the **topmost layer** only: an open modal, sheet, palette, hover card, floating explorer or the floating panel (the book switcher layer is gone since LUMI-144; the hover card's own lifecycle is SPEC-PARTE2 §4.1) when it has focus. With no overlay open the layer is **the whole window**: the focused pane first, then the other panes, then the shell chrome (book chip, toolbar, status line). So `f` always reaches the chrome and the other panes without moving focus first. Labels of the focused pane's content get the shortest labels.

### 3.4 Alphabet, order and labels

- Alphabet (14 letters, home row first, none of them a navigation/hand key a person would type by mistake): **`s a d f j k l e w c m p g h`**. Letters are typed case-insensitively and shown uppercase on web/Mac, as typed in the TUI.
- Order: layer, then the focused pane in **reading order** (top to bottom, then left to right; rows before their inline actions), then other panes in pane order, then chrome left to right. The first targets get the first labels.
- Labels are **prefix-free** and as short as possible: with `n` targets, `n ≤ 14` use single letters; otherwise let `p = ceil((n - 14) / 13)`; the **last `p` letters** of the alphabet become two-letter prefixes (each followed by any of the 14 letters, in alphabet order) and the first `14 - p` letters stay single labels, given to the first targets. At most `14 + 13·14 = 196`. Vectors: `spec/vectors/hints/labels.json`.
- Typing a prefix dims the labels that no longer match; `Backspace` removes a character; `Esc` cancels; any other key cancels and is **swallowed** once (never executed as a command). A label completes the instant it is unique.
- `Enter` after a unique-prefix does nothing special (no ambiguity exists); there is no "select by text" search in this wave.

### 3.5 Actions

- `f` + label **activates** the target as a click would: opens a note/link/row in the pane, toggles a checkbox, presses a button, focuses a field, opens a menu.
- `F` + label opens in **another pane**: notes, links, files, issues, cards and project rows open in a **vertical split** (`Ctrl-w f` semantics; SPEC-PARTE2 §3); a canvas file node opens its file; for targets with no "other place" (buttons, tabs, fields) it behaves like `f`. `Space H`/`Ctrl-Shift-h` + `Shift` likewise.
- The hint overlay never changes what a key means outside the mode; the legend shows `f dicas · Esc cancela`. The action runs through the same code path as the click so history (§1), the panel (§4) and undo stay correct.

### 3.6 Alive

Labels fade/slide in with a 12 ms stagger (≤ 120 ms total) on the swift spring and disappear instantly on selection; none under Reduce Motion. A label is a rounded chip using the theme's accent, readable on any background, not covering the target's text more than one character.

---

## 4. The floating side panel for a card or issue

A **panel** shows a card (Kanban note) or an issue (Lista/Quadro/Árvore, §2; the project calendar items too) **without leaving the board**: a rounded floating card, not a pane, that floats above the layout and does not resize or reflow it. Content: the issue's properties header (SPEC-PROJECTS-V2 §6.1 "Issue detail is the note") and its note body, editable in place for people who can write (the issue note is the same live session as a pane's, so nothing is saved twice); a card panel shows the card's text, checklist, due date and tags.

### 4.1 Opening, following, closing

- **Open:** `Tab` in the Issues view (Lista/Quadro/Árvore) on the issue under the cursor; `Ctrl-w P` on a card or issue in any context that has one; a click on a card/row while the setting "Abrir no painel" is on; the context menu and the palette ("Abrir no painel"). `F` in hint mode stays "open in a split".
- **Follow the cursor:** with the panel open and the focus on the board/list, moving the cursor to another card/row **replaces the panel's content** in place (a short crossfade), so the panel previews the selection. Pinned panels are not in this wave.
- **The panel is a window** (amended 2026-12-11, [`SPEC-NAVEGACAO-PROJETOS.md`](./SPEC-NAVEGACAO-PROJETOS.md) §3.2, D3): `Ctrl-w h/j/k/l` and `Ctrl-h/j/k/l` reach it on its docked side and come back from it; `S-Tab` works as `Tab`; a key the focused panel does not bind is refused, never passed to the board; it makes room in every issue view (§4 there).
- **Focus:** opening moves focus **into the panel**; `Tab` toggles focus between the board and the panel while it stays open; `Esc` in the panel closes it and returns focus to the card it came from; `q` closes as well; `Enter`/`o` in the panel open the issue **fullscreen** in the pane (a navigation, §1: back returns to the board). While the panel has focus it is a hint layer (§3.3) and the which-key popup, `?` and the palette work as everywhere.
- Hands inside the panel are the SPEC-PROJECTS-V2 hands on **its** issue: `x m t p > < c r e dd yy` and `j/k` between fields, `e`/`Enter` edits a field; plus task and comment rows, where `x`, `X` and `r` are row-scoped (amended by SPEC-QUADRO-VIVO §11, E18). The board keeps its own hands while it has the focus.
- Only one panel exists per window; opening another replaces it. The panel is not a history entry and not part of the saved layout; it closes on a note/view change in its pane, sign-out or the issue's deletion (a toast says so).

### 4.2 Docking

- Docked **right** by default, or **left**. Setting: Ajustes → Aparência → "Painel lateral" (`panel.dock`: `right` | `left`, default `right`; per device; web, Apple, TUI `config.yaml`). Live toggle: `Ctrl-w L` docks right, `Ctrl-w H` docks left (the vim "move window far right/left" keys; only while a panel is open, otherwise they stay unbound), and the panel header has a flip button. Mouse: drag the panel's header across the window's midline.
- Width: 38 % of the window, min 360 px / 44 columns, max 560 px / 72 columns; the pane area keeps at least 320 px / 40 columns (below it the panel overlays the pane instead of shrinking it). The width is resizable by dragging the inner edge and remembered per device.
- It overlays, with a soft shadow and 12 px radius; it does **not** push content (no reflow while editing), except in project issue views (Quadro, Lista, Árvore, Ciclo, Roadmap), where it insets the body when the pane keeps at least 320 px (TUI 40 columns) beside it (LUMI-250; amended by SPEC-QUADRO-VIVO §11 and SPEC-NAVEGACAO-PROJETOS §4, 2026-12-11). It docks to its owning pane, not to the window. The panel never covers the explorer's layer or the which-key popup.
- **Narrow screens** (< 640 px, or TUI < 100 columns) turn it into a **bottom sheet** (web/Apple) / a full-width bottom region (TUI, 60 % of the height), same keys; `Ctrl-w L/H` do nothing there.

### 4.3 TUI

A bordered box (rounded border glyphs, ASCII `+-|` with `icons: ascii`) drawn over the right/left third; same keys. No animation.

### 4.4 Alive

Opens by sliding from its docked edge with a 6 px overshoot on the settle spring (≤ 220 ms) and a 4 % scale on the card; closing reverses it faster (≤ 160 ms); content changes crossfade in 120 ms; the board's focused card keeps its focus ring while the panel is open. All of it is instant under Reduce Motion (system or app). Nothing blocks input; the typing path never waits for the panel.

---

## 5. Independent windows (Mac; web = new browser tab; TUI n/a)

A window is a self-contained workspace: its own **layout, pane histories (§1), open panel, explorer, which book is current, zoom, and hint/leader state**. What is shared is the process-wide state: accounts, sessions, preferences, the sync engine, replicas, the CRDT sessions (two windows on the same note share one doc, as two panes do), vim registers and macros.

### 5.1 A new window starts calm

A new window does **not** mirror the window it was made from: it ignores the book's saved layout and last-opened note and starts at **Início** (no book yet picked) or, when made from a book, at **that book's calm home with the explorer auto-opened** (SPEC-PARTE2 §2.1). Exception: "open in new window" for a note or book (below) opens that target directly.

### 5.2 Ways to open one

| gesture | command | opens |
|---|---|---|
| Mac `⌘⇧N`; menu Janela ▸ Nova janela | `window.new` | calm start (above), current book |
| `Ctrl-w N` (vim "new window"; alias `Space w N`) | `window.new` | same (web: new tab) |
| `Ctrl-w T` (vim "to new tab"; `Space w T`) | `window.open.note` | the current pane's note/view in a new window (the source pane stays; it is a copy, not a move) |
| Context menu "Abrir em nova janela" on a note/folder row, a book on Início or in the overview, a link, a tab/pane header | `window.open.note` / `window.open.book` | the note, or the book's calm home |
| Palette "Nova janela", "Abrir nota em nova janela", "Abrir livro em nova janela" | same | |
| Mac drag a pane header out of the window | | the pane's note in a new window (the source pane stays) |

### 5.3 Web

A window is a **browser tab**: `window.new` runs `window.open(<origin>/#/home?window=new)` and `window.open.note` uses `#/b/<vault>/n/<note>?window=new`; both are plain deep links (SPEC-PARTE2 §8). A tab with `window=new` (or an `window=<id>` it was given) **skips the saved layout** and never writes it: only the **primary** window (the one without `window=`, i.e. the first tab) persists the per-book layout, so a second tab cannot clobber it; secondary windows keep layout in `sessionStorage` per tab. Sessions, offline replicas and settings are shared through the usual storage; a `BroadcastChannel("lumi-windows")` carries sign-out, `vault.revoked`, setting changes and the single-writer lock of a replica (the first window to open a note's replica owns writes; others read it through the live session). The web cannot get an OS window; the palette entry says "Nova aba".

### 5.4 Mac

`WindowGroup` with one scene model per window id: a `WindowState` holds layout, pane histories, panel, current book and explorer; state restoration may restore **only the primary window** (the first), as it does today, others come back calm. Cross-window drag of a note row onto another window's pane edge opens it in a split there. Closing a window closes only its panes' sessions that no other window holds. `⌘W` closes the window only when it has one pane, else the pane (as today). `⌘`` cycles windows (system).

### 5.5 TUI

Not applicable: the TUI is one terminal; run it in another terminal or tmux window. `lumi open` is unchanged.

### 5.6 Dragging a note link (Mac, web; owner v0.4.1)

Dragging is an extra path; the keyboard keeps `Ctrl-w f` / `Ctrl-w F` / `Ctrl-w T` and no key is added.

- **Sources.** An internal note link in the reader, the Live editor, explorer rows, backlinks, board cards and panel links. A press becomes a drag after **4 px** of travel; a shorter press stays a click (follow) or selection. External links are not lumi drags: they keep the system's / browser's default.
- **Payload.** One in-app note reference: Mac `com.vinizap.lumi.note-ref` with `lumi-note:<book-relative path>` (the explorer row's type, so every pane target takes both); web `application/x-lumi-link` JSON `{vault, path}` plus `text/uri-list` with the deep link `#/b/<vault>/n/<note>` (SPEC-PARTE2 §8).
- **Drop on a pane** (the explorer's drop zones, SPEC-PARTE2 §3): the nearest edge within **30 %** of the pane's width/height opens the note in a split on that side (left/right = vertical, top/bottom = horizontal, the new pane on the dropped side); the centre opens it in that pane. While a lumi link is over a pane, a calm overlay shows the half (or the whole pane) it will take, in theme tones (`accent` at low alpha, never hex).
- **Drop outside the window.** Mac: a drop no target took, outside every window of the app, opens the note in a **new independent window** (§5.1 exception: the note directly). Web: the browser's default for the deep link (a new tab or window). A refused or missed drop inside a window does nothing.
- **Alive.** The drop-zone highlight moves on the `snappy` spring; under Reduce Motion it switches without animation.

---

## 6. Per-type icons

One registry maps a **type id** to an icon on each client. The ids are the contract; the drawing is per platform.

| id | means | SF Symbol (Mac) | web | TUI Nerd Font (`nf-fa`) | TUI ASCII |
|---|---|---|---|---|---|
| `note` | markdown note | `doc.text` | `markdown` (exists) | `f0f6` | `#` |
| `note.daily` | daily note | `calendar` | `daily` | `f274` | `d` |
| `note.template` | file in `Modelos/` | `doc.on.doc` | `template` | `f0c5` | `t` |
| `folder` | folder | `folder` | `folder` (exists) | `f07b` | `/` |
| `book` | book (local) | `books.vertical` | `book` | `f02d` | `B` |
| `book.bound` | book bound to a server | `books.vertical.fill` | `book` + sync corner | `f02d` + `f0c2` | `B*` |
| `book.mirror` | one-way mirror / publish | `rectangle.on.rectangle` | `book` + mirror corner | `f02d` + `f0c1` | `B~` |
| `project` | project | `square.stack.3d.up` | `project` | `f135` | `P` |
| `project.overview` | overview project ("visão geral") | `square.grid.2x2` | `project-overview` | `f009` | `O` |
| `issue.epic` | issue type epic | `flag` | `issue-epic` | `f024` | `E` |
| `issue.feature` | feature | `sparkles` | `issue-feature` | `f005` | `F` |
| `issue.task` | task | `checkmark.circle` | `issue-task` | `f0ae` | `T` |
| `issue.bug` | bug | `ladybug` | `issue-bug` | `f188` | `!` |
| `issue.chore` | chore | `wrench.and.screwdriver` | `issue-chore` | `f0ad` | `c` |
| `issue.unknown` | an unregistered type id | `circle.dashed` | `issue-unknown` | `f128` | `?` |
| `cycle` | cycle / sprint | `arrow.triangle.2.circlepath` | `cycle` | `f021` | `@` |
| `release` | release / milestone | `tag` | `release` | `f02b` | `r` |
| `canvas` | `.canvas` | `rectangle.connected.to.line.below` | `canvas` (exists) | `f0e8` | `%` |
| `board` | Kanban note | `rectangle.split.3x1` | `kanban` (exists) | `f0db` | `K` |
| `view.table` | `lumi-view: table` | `tablecells` | `table` | `f0ce` | `=` |
| `view.calendar` | agenda / calendar pane | `calendar.day.timeline.left` | `calendar` | `f073` | `C` |
| `sheet` | sheet note (SPEC-SHEETS) | `tablecells.badge.ellipsis` | `sheet` | `f1c3` | `S` |
| `slides` | slides note (SPEC-SLIDES) | `rectangle.on.rectangle.angled` | `slides` | `f1c4` | `s` |
| `attachment.image` | png jpg gif webp svg | `photo` | `attach-image` | `f1c5` | `i` |
| `attachment.pdf` | pdf | `doc.richtext` | `attach-pdf` | `f1c1` | `p` |
| `attachment.audio` | mp3 m4a wav ogg | `waveform` | `attach-audio` | `f1c7` | `a` |
| `attachment.video` | mp4 mov webm | `film` | `attach-video` | `f1c8` | `v` |
| `attachment.archive` | zip tar gz | `archivebox` | `attach-archive` | `f1c6` | `z` |
| `attachment.other` | any other file | `paperclip` | `attach` | `f016` | `.` |
| `link.external` | http(s) link | `arrow.up.right.square` | `link-external` | `f08e` | `^` |
| `link.note` | wikilink / note link | `link` | `link` | `f0c1` | `[` |
| `link.commit` | issue link to a commit (SPEC-PROJECTS §3.4; the icon id ships now, the links themselves are accepted, not yet in the registry (lands with 1.12.0)) | `smallcircle.filled.circle` | `link-commit` | `f10c` | `*` |
| `link.pr` | issue link to a pull / merge request | `arrow.triangle.merge` | `link-pr` | `f126` | `>` |
| `link.repo` | issue link to a repository | `books.vertical` | `link-repo` | `f1c0` | `R` |

- **Source of the type.** Notes: by `path` suffix and frontmatter (`note-kind.ts` today: markdown, canvas, kanban) plus `lumi: project`, `lumi-view: table`, issues (`type:` frontmatter resolved through the book's `issue_types`), daily-note folder rule, `Modelos/` folder. Attachments: by extension, case-insensitive; an unknown extension is `attachment.other`. Books: bound/mirror from the book status. A registry entry `issue_types[].icon` (SPEC-PROJECTS-V2 §4.2) names one of the ids above (or any id of this table); otherwise the default of its `id` row applies.
- **Web:** the registry lives in one module (`lib/icons.ts`, extending `lib/note-icons.ts`' 16×16 stroke paths, `currentColor`, `stroke-width 1.2`, same drawing style: no new icon library is added); status icons (`task-status-icons.ts`) and date icons stay as they are. A test checks that every id has a path and a label.
- **Mac:** the registry is one Swift enum `LumiIcon` with `symbolName`; rendering with `Image(systemName:)`, `.symbolRenderingMode(.monochrome)`; the fill variants where the table names them. Size follows the text style (13 pt in rows).
- **TUI:** setting "Ícones" in Ajustes → Aparência: `auto | nerd | ascii`; `auto` = `nerd` only when `LUMI_NERD_FONT=1` or the config says so (a terminal cannot be probed reliably), else `ascii`. Each icon occupies **2 cells** (glyph + space) in every mode so columns do not shift. The `nf-fa` codepoints above are in the Private Use Area of Nerd Fonts' Font Awesome set.
- **Color.** Icons use the row's text color; **tones follow SPEC-CORES-TIPOS §4/§5** (amended by SPEC-CORES-TIPOS §12 A1: every kind but `note` is toned; issue types from the registry's `tone`, SPEC-PROJECTS-V2 §4.2; rows `issue.hotfix`, `issue.test`, `issue.docs` and the folder icons of SPEC-CORES-TIPOS §7.2 join this table, and `spec/vectors/icons/icons.json` the same ids), always with the icon shape differing between types so colour is never the only carrier. Each icon has an accessible label (the type's name).
- **Where they show** (all clients, each shows it where the surface exists): explorer rows (floating explorer; folders and attachments too), pane headers and the tab/breadcrumb line, Início rows (recents, books), the command palette results (type icon before the title), the book switcher and books overview (book/bound/mirror), the hover card header, search results and the grep/find lists, link-helper suggestions, the project view rows/cards/tree rows (issue type), the history-entry list (§1.4), the panel header (§4), hint labels do not (they would clash with the label).
- Vectors: `spec/vectors/icons/icons.json` (ids, SF symbol names, TUI glyph codepoints + ASCII, extension → attachment kind map); each client's test asserts its registry covers exactly the ids and maps the extensions the same.

---

## 7. Opening a loose file or folder (Mac + CLI)

### 7.1 Mac

- **`⌘O` "Abrir arquivo…"** (File menu, also palette "Abrir arquivo…", `file.open`): the system open panel (files and folders); a chosen file opens as a loose file (below); a chosen folder opens as a loose folder.
- **Finder "Abrir com ▸ Lumi", drag a file or folder onto the Dock icon or the app icon, `open -a Lumi <path>`**: handled as `application(_:open:)`. The app declares document types for `net.daringfireball.markdown` (`md`, `markdown`, `mdown`) and `public.plain-text` (`txt`) with `LSHandlerRank = Alternate`, **never Owner**, so Lumi appears in "Abrir com" and never steals the default editor; folders are accepted as `public.folder`.
- A **loose file** opens in a **bookless window** (§5): title = file name; a chip "Arquivo solto" with the folder; Reading | Live | Source and vim work as in a book; there is **no explorer** (`-` shows "Arquivo solto: sem livro" with the action "Adicionar a um livro…"), no sync dot, no AI (AI is per book), no wikilink resolution; a relative markdown link to a `.md`/`.txt` **inside the file's folder tree** opens as another loose file in the same window (a history entry, §1); everything else (wikilinks, absolute paths, `..` out of the tree, other types) is inert with a one-line notice.
- **Saving:** local, no CRDT: debounced atomic write (temp file in the same directory + `rename`), preserving the file's bytes outside the edited range, line endings, BOM and its (non-)frontmatter; never adds `id`/`title`/timestamps. A file change on disk while open: reload silently when the buffer is clean, else the "mudou no disco" bar with *Recarregar* / *Manter minha versão* (3-way is not attempted). Read-only files open read-only with a lock chip.
- **Limits and safety:** `.md .markdown .mdown .txt` only (others are refused with a notice); ≤ 5 MB; symlinks are resolved and the **real path** shown; a path that is a registered book's note opens in that book (path match against `books.yaml`, else loose); no directory listing is read for a file; no write happens until the user edits. **Recent loose files** keep paths only (Início "Recentes", `Ajustes ▸ Privacidade ▸ Limpar recentes`); never synced, never logged. Sandboxed builds use security-scoped bookmarks.
- A **loose folder** opens as an **ephemeral local-only book** (bookless window with the explorer on that folder): `id = local:<hash(path)>`, nothing is written into it (no `.lumi/`, no frontmatter injected on open), no entry in `books.yaml`, no replicas, no saved layout; an action "Adicionar aos livros" in the book chip registers it explicitly (it then follows the local-book flow). A folder that is already a registered book opens that book. Hidden directories (`.git`, `.obsidian`) are skipped in the tree.
- **No implicit book registration, ever.** Opening, dropping or linking never edits `books.yaml`/`accounts.yaml` and never adds accounts or servers.

### 7.2 CLI

- `lumi open <path>` (TUI binary): when the argument starts with `/`, `./`, `../` or `~/`, **or** exists on disk and ends in `.md/.markdown/.txt`, **or** is given as `--path`, it is a path; `--book` forces the old `book[/note]` meaning. On macOS it runs `open -a Lumi <abs path>` (the document-open route, not a URL: a web page cannot trigger it); elsewhere it opens the TUI viewer/explorer for that path (as `lumi arquivo.md` already does). Missing path: exit 2 with a message; a directory opens the loose folder.
- `lumi://open?file=<pct-encoded abs path>` and `lumi://open?dir=<…>` are **accepted but always confirmed**: the app shows "Abrir arquivo local? <path>  [Abrir] [Cancelar]" before reading anything, because a `lumi://` link can come from a web page; `lumi://open?path=` (registered local books) is unchanged and still strictly validated.
- The web has no equivalent (the File System Access API is not used); the web palette offers no loose-file entry.

---

## 8. Rollout, tests and vectors

Waves (each client lands a wave behind its own `change: parity` cases, then flips them to enforced in the same PR):

| wave | content | web | Apple | TUI |
|---|---|---|---|---|
| N1 | history (§1) + `Ctrl-o/i`, `Space [ ]`, mouse buttons, header buttons | N1 | N1 | N1 |
| N2 | hints everywhere (§3) | N2 | N2 | N2 |
| N3 | Issues display toggle (§2) | with P2/P3/P1 | | |
| N4 | panel (§4) | N4 | N4 | N4 |
| N5 | icons (§6) | N5 | N5 | N5 |
| N6 | windows (§5) | N6 | N6 | n/a |
| N7 | loose files (§7) | n/a | N7 | N7 (`lumi open <path>`) |

**Keymap.** The rows of SPEC-KEYMAP §4.10 are in `spec/vectors/keymap` with `change: parity` and `changes_for` listing the clients that have not landed them; the client agent removes itself from `changes_for` when its case gates. The contexts `panel` is new; `state.display`, `state.panel` and `state.jumps` are new keys.

**New vectors.**
- `spec/vectors/nav/history.cases.json`: sequences of `push / back / forward / replace / split` over a pane history (limit, dedupe, truncate, stale skip, split copy): each case lists operations and the expected entry titles and cursor.
- `spec/vectors/hints/labels.json`: `n → labels` for n = 1, 5, 14, 15, 30, 100, 196 (the algorithm of §3.4) and the alphabet.
- `spec/vectors/icons/icons.json`: §6.

**Client tests.** Web (vitest): history reducer on the vectors, sentinel/popstate test, hint labels and layer scoping, display persistence, panel focus rules, icon coverage, window deep link skipping the saved layout. Apple (`swift test`): `NavHistoryTests`, `HintLabelTests`, `LumiIconTests`, loose-file safety (extension/size/symlink, no `books.yaml` write, URL confirm), window state isolation. TUI (`go test`): history, labels, ASCII/Nerd widths (always 2 cells), golden renders of the panel and the Issues display; `ui/i18n_lint_test.go` allowlist for new copy. Every new user-facing string goes through each client's i18n catalogs (pt-BR source plus English).

**Budgets.** `nav.back`/`nav.forward` ≤ 1 frame to start the transition; hint overlay ≤ 1 frame on a window of 196 targets (PERF-BUDGETS: keystroke → paint); no layout shift when the panel opens.

---

## 9. Owner decisions

Everything else above is decided with the recommended default. Two items are hard to reverse once people have the habit:

1. **`Ctrl-o`/`Ctrl-i` in the vim editor cross notes.** *Recommended (adopted):* inside a buffer they stay vim's jumplist; when the jumplist is exhausted they go to the previous/next **note** in the pane's history. *Alternative:* keep them vim-only in the editor and use only `⌘[` / `Alt-←` / `Space [` for note history there.
2. **A loose folder is an ephemeral book, never registered unless asked.** *Recommended (adopted):* opens a bookless explorer window, writes nothing into the folder, and offers "Adicionar aos livros". *Alternative:* open it by creating a local book at once (adds `books.yaml` and a `.lumi/` marker in the user's folder).
