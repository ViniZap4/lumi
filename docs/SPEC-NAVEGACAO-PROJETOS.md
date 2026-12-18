# Moving around a project (SPEC-NAVEGACAO-PROJETOS)

Status: **normative**, 2026-12-11 (wave N0 of [`PROPOSTA-NAVEGACAO-PROJETOS.md`](./PROPOSTA-NAVEGACAO-PROJETOS.md), accepted by the owner the same day with D1–D4 decided (a); the proposal stays as the rationale and the per-client audit). Applies to the v2 project view (`projects2`) on web, Apple (Mac first) and TUI. Fixes LUMI-140 (N1 + N2) and LUMI-141 (N1 + N3 + N4). Amended 2026-12-17 for N3 (owner adopted the recommended defaults): cycle points come from `cycle.summary` / `cycle.report` (registry 1.13.0, §6.1.1), `cycle.close` writes `carried`, and the N3 open items are settled (§6.2.1, §10).

It amends, and wins over where they disagree:
- [`SPEC-PROJECTS-V2.md`](./SPEC-PROJECTS-V2.md) §3.3 (navigating cycles) and §6 / §6.1 (the screen, views, Relatórios, navigation keys);
- [`SPEC-NAVEGACAO.md`](./SPEC-NAVEGACAO.md) §1.1 (a view change is no longer a push), §2 (the Issues tab and its displays are replaced by six views) and §4.1 / §4.2 (the panel is a window, it makes room in every issue view);
- [`SPEC-QUADRO-VIVO.md`](./SPEC-QUADRO-VIVO.md) §11 (the panel editor's `Ctrl-w h/j/k/l` leave spatially);
- [`SPEC-KEYMAP.md`](./SPEC-KEYMAP.md) §4.9 / §4.10 / §5 (E12 extended to `projects2`, new E19); the allocation is SPEC-KEYMAP §4.11.

Machine-readable copies in `lumi-spec`: `vectors/keymap` (rows and cases with `change: "PNAV"`) and `vectors/projnav` (views, history, the ruler, cycle jumps, the picker), with the Go reference `go/projnav`. Vectors win where they are more precise than this prose. Out of scope: inline issues (LUMI-142), the data model, ops.

Owner decisions applied (all (a), 2026-12-11): **D1** Backlog is a lens and the left column of Ciclo, not a view. **D2** a view change updates the current history entry. **D3** the docked panel is a window for `Ctrl-w h/l`. **D4** view digits stay immediate; a cycle by number is `:ciclo 42` or `g42⏎`.

Keywords MUST / SHOULD follow RFC 2119.

---

## 1. One bar, one body, one panel

A project pane is always four strips, top to bottom, plus the floating issue panel (§4):

1. **View bar** (never focusable): the project name, the six views (§2), one quiet count ("42 abertas") and `+ Nova`. Every control has a key and an `f` hint label. Visão geral is not a bar control: it is the seventh row of the view picker (`v`) and a palette entry (§8).
2. **Filter line** (a text field, focus only through `/`): the filter text, the lens chip, the grouping chip, the hit count.
3. **Body**: the current view. The keyboard lives here, and it always shows a cursor.
4. **Capture line** (a text field, only while `a` / `A` is open).

**Less on screen (owner: minimalist).** By default the bar shows only the name, the six view labels with their digits, one count and `+ Nova`; Regras, Nota and Adotar live in the palette and `Space ;` (§8). The filter line collapses to one line of height when the filter, lens and grouping are all at their defaults and shows only `/ filtrar`. The legend line shows at most the view's five most used keys plus `? teclas`:

| view | legend (five keys) |
|---|---|
| Quadro | `h l` coluna · `x` avançar · `Tab` painel · `a` nova · `/` filtrar |
| Lista | `j k` mover · `h l` dobrar · `Tab` painel · `a` nova · `/` filtrar |
| Árvore | `j k` mover · `h l` dobrar · `Tab` painel · `a` nova · `/` filtrar |
| Ciclo | `[c ]c` ciclo · `L H` planejar · `h l` coluna · `c` ciclos · `Tab` painel |
| Roadmap | `h l` tempo · `j k` barra · `Tab` painel · `+ −` zoom · `/` filtrar |
| Relatórios | `h l` gráfico · `t` tabela · `1–6` visões · `v` visões · `?` teclas |

Hidden by default, reachable by key, palette or `f`: Visão geral, Regras, Nota, Adotar nota, the grouping picker, saved filters, the cycle dates and the ruler axis. The ruler (§6) shows five labels and quiet ticks, no axis, no dates (dates are in the hover card and the picker). Empty columns, counts of zero and "em breve" placeholders never show chrome of their own.

## 2. The six views

| digit | id | label (pt-BR / en) | shows | source | cursor on |
|---|---|---|---|---|---|
| `1` | `board` | Quadro / Board (**default**) | one column per flow step (SPEC-QUADRO-VIVO §2.1), stacked stages | `issue.list` | an issue |
| `2` | `list` | Lista / List | rows grouped by status category, headers with counts, foldable; other groupings with `s g` | `issue.list` | an issue or a group header |
| `3` | `tree` | Árvore / Tree | the `parent` hierarchy with type icon in its tone, progress ring, depth guides | `issue.list {tree}` | an issue |
| `4` | `cycle` | Ciclo / Cycle | the sprint ruler (§6) over two columns: **Backlog** (rank order) │ **the viewed cycle** with its capacity bar and burndown strip | `issue.list` + `cycle.summary` (ruler, picker) + `cycle.report` (the viewed cycle) | an issue in either column |
| `5` | `roadmap` | Roadmap | releases, cycles, epics and dated issues on a timeline | `roadmap.read` | a bar |
| `6` | `reports` | Relatórios / Reports | burndown, velocity, cumulative flow, counts; each chart has a table (`t`) | `cycle.summary`, `cycle.report`, `project.status` | a chart |

- **Switching.** `1`–`6` switch at once in every view (E12: a count starts with `7`–`9`, later digits continue it). `v` opens the **view picker** (`project.views`: the six rows with their digit, then a seventh row "Visão geral" / "Overview" without a digit; context `picker`, §6.4 keys; the digit picks at once); it no longer cycles. `]v` / `[v` step the six with wrap. `Space P k/l/t/c/r/g` open the project at Quadro / Lista / Árvore / Ciclo / Roadmap / Relatórios, `Space P b` opens Ciclo (planning), `Space P v` the overview, `Space P p` the project picker, `Space P o` + a letter the same in a vsplit. **From every shell context** (reader, preview, explorer, boards, canvases, the editor, Início, Calendário) `Space P` follows the book's `projects.model`: a v2 book gets this tree (keymap state `projects_model: 2`), a v1 book keeps v1's `p b l s r i g` (`projects_model: 1`) until it migrates. A click on a view label switches too. Vectors: `projnav/views.json` `registry`, `step`.
- **Remembered** per project and per device (web `localStorage` `lumi:display:<book>:<project>`, Apple `UserDefaults`, TUI `config.yaml` `project_display`), one store per client: the pane-leaf store of the Mac goes away. Default **Quadro**; the overview defaults to **Lista**. Not in the project note, not synced. Stored values `list|board|tree|roadmap` keep their meaning; the web hash is `?view=board|list|tree|cycle|roadmap|reports` (plus `&cycle=<path>` in Ciclo: the cycle's canonical path, SPEC-PROJECTS-V2 §3.4, URL-encoded; the display name is only shown), and the old `view=issues&display=…` still parses (`projnav/views.json` `parse`).
- **Shared state, per pane.** Filter text, lens, grouping, the **cursor issue**, the selection and the open panel survive a view change. The cursor issue only changes when the person moves the cursor: a view that does not show it shows a fallback, and the next view that has it shows it again (`CursorIn`, `projnav/views.json` `cursor`): Roadmap falls back to the nearest ancestor it shows (an epic bar), else its first bar; Relatórios has no issue cursor; other views fall back to their first item. The move uses FLIP on **glide** (card → row → node → bar, ≤ 220 ms); Reduce Motion: in place.
- **Backlog is not a view (D1).** It is the lens `s b` in every view and the left column of Ciclo, where planning happens. v1's Backlog, Sprint and "Planejar sprint" map to Ciclo.
- **Filter scope.** The filter applies to Quadro, Lista, Árvore, both Ciclo columns and Roadmap bars. Relatórios ignores it and the filter line says so ("filtro não se aplica aos relatórios" / "the filter does not apply to reports").
- **Copy.** `h` at a Lista root refuses with "primeiro nível" / "top level"; `Esc` in the body with nothing to clear is consumed silently (`noop`: no shake, no notice).
- **Not built yet.** Until a client's N3 / N4 lands, Ciclo, Roadmap and Relatórios show a calm body in place ("Ciclo chega em breve" / "Cycle is coming soon", one line, centred, `ink3`), never a toast; the TUI's Roadmap is real already. The digit still switches and the history entry still updates.
- **Narrow** (< 640 px; TUI < 100 columns): the six labels collapse into one menu chip ("▾ Quadro") that opens the view picker; the keys do not change.

## 3. Focus zones and movement

### 3.1 Zones and landing

There are three zones: the **body**, the **panel** (§4) and the **text lines** (filter `/`, capture `a`). The view bar is not a zone.

- **Landing rule.** Entering the pane (open, split, `Ctrl-w` arrival, a history restore) MUST focus the body with the cursor on the remembered cursor issue, else the first item. Never the filter, never a bar button.
- **The bar is not a stop.** Bar controls are buttons with `tabindex=-1` (web) / outside the key-view loop (Mac) / not focusable (TUI); keys and `f` reach them. So `Tab` belongs to body ↔ panel.
- **The focused zone owns its keys.** A key the focused zone does not bind is **refused there** (one damped shake of the zone and a margin notice), never passed to the zone behind it: with the panel focused, `h`, `l`, `H`, `L`, `x`, `v` and the digits MUST NOT act on the board. Keymap cases say so with the expectation `"command": "refuse"` (consumed, shake + notice), distinct from `null` (passes through) and `"noop"` (consumed silently). A mouse click in the body moves focus to the body.
- **Prefixes belong to the shell.** A view never makes `Space` or `g` an owned prefix; an unknown second key drops the prefix and is handled alone (SPEC-KEYMAP §3), so `Space e` never runs `e`. Inside the comment composer every key is text (`Ctrl-o` included).

### 3.2 Moving between zones and windows (D3)

| from \ key | `j k h l` | `Tab` / `S-Tab` | `Ctrl-w h/j/k/l`, `Ctrl-h/j/k/l` | `/`, `a` | `Esc` |
|---|---|---|---|---|---|
| **body** | move inside the view; at an edge: refuse (shake) + margin notice; **never** change zone | open the panel on the cursor issue and focus it; if open, focus it | toward the panel when it is docked on that side (`panel.focus`), else the neighbour pane (`pane.focus`) | focus the field | the ladder (§3.3) |
| **panel** | its rows (SPEC-QUADRO-VIVO §11) | back to the body (the panel stays open) | toward the body when it lies on that side (`panel.focus`), else the neighbour pane beyond the panel | `/` focuses the body's filter; `a` is a panel row key | close the panel; focus returns to its card |
| **filter / capture** | text | label completion | text field: ignored | text | clear (the filter only when not empty) and back to the body; `Enter` applies and goes back |

- **The panel belongs to its pane.** It docks inside the pane that owns the project view, never to the window, so a split layout keeps one panel per pane. In two panes side by side with the panel docked right in the left pane, `Ctrl-w l` from the body reaches the panel, and `Ctrl-w l` from the panel reaches the right pane (`km.panel._3cC2dw3e_l.dockRight.twoPanes`). While the panel is full screen (`Ctrl-w z`, keymap state `zoom: true`) there is no window beside it: `Ctrl-w h/l` refuse.
- The docked panel counts as **the window on its docked side**: docked right, `Ctrl-w l` / `Ctrl-l` from the body reach it and `Ctrl-w h` / `Ctrl-h` from it come back; docked left, the mirror; as a bottom sheet (narrow), `Ctrl-w j` / `Ctrl-j` reach it and `Ctrl-w k` / `Ctrl-k` come back. Keys toward the other sides go to neighbour panes as before. The keymap state key `dock` (`left|right|bottom`) carries this.
- The view bar and the filter line are not windows: `Ctrl-w j/k` from the body go to neighbour panes.
- **Panel editor (amends SPEC-QUADRO-VIVO §11).** In the panel's live editor, `Esc` in idle Normal mode still hands the keyboard to the panel's body row; `Ctrl-w h/j/k/l` now leave **spatially** (to the board when it lies that way, else a pane) instead of meaning "back to the body row" (keymap: `editor.normal` with state `in_panel: true, dock`; docked right `Ctrl-w h` = `panel.focus`, `Ctrl-w l` / `j` = `pane.focus`). `Ctrl-w z` and `Ctrl-w P` are unchanged.
- **Edges.** `h`/`l` at the first / last column of the Quadro, `h` at a Lista root, `[c` at the first cycle and the like refuse with the shake and a 1.2 s margin notice ("primeira coluna" / "first column", "última coluna" / "last column", "primeiro ciclo" / "first cycle", "último ciclo" / "last cycle"); none under Reduce Motion except the notice.
- **Ciclo** is one body with two columns: `h` / `l` cross between Backlog and the cycle; `L` / `>` plan the cursor issue (or the visual selection) into the viewed cycle and `H` / `<` return it to the backlog (`cycle.plan {dir: in|out}` → the `cycle.plan` op, §6.2.1; one request, one changeset, `u` undoes); `J` / `K` reorder by rank. Edges: `L` on an issue already in the viewed cycle and `H` on a backlog issue refuse ("já está no ciclo" / "já está no backlog"); `L` into a closed cycle refuses ("ciclo encerrado" / "cycle closed").

### 3.3 The `Esc` ladder (body)

Picker, which-key or help (they are overlays and close first) → the visual selection (`mode.escape`) → the panel, when open (`panel.close`) → nothing (`noop`: consumed, no shake, no notice; `km.projects2._3cEsc3e_.nothing`). `Esc` never clears the filter from the body and never leaves the project (the dead-end rule of SPEC-PARTE2 §2.1 is for the empty backdrop only).

## 4. The issue panel in every view

Unchanged from SPEC-NAVEGACAO §4 and SPEC-QUADRO-VIVO §11 except:
- **It makes room in every issue view** (Quadro, Lista, Árvore, Ciclo, Roadmap), not only the Quadro: the panel insets the body by its width when the pane keeps at least 320 px (TUI 40 columns) for the body beside it (LUMI-250 generalised; the same rule as SPEC-NAVEGACAO §4.2, amended), else it overlays; under 640 px (TUI 100 columns) it is a bottom sheet / bottom region. The panel docks to its owning pane (§3.2). The focused row, card or bar scrolls into view (`nearest`).
- **Open keys:** `Tab`, `S-Tab`, `Ctrl-w P`, `Ctrl-w l/h/j` toward its side once open, a click with "Abrir no painel" on. `Enter` opens the issue full screen in the pane (a history entry), `o` in a split; in the panel `Ctrl-w z` is panel full screen.
- Roadmap: the panel shows the selected bar's issue, epic or release. Relatórios: `Tab` refuses (`refuse`) with "sem issue aqui" / "no issue here".

## 5. Pane history (D2; amends SPEC-NAVEGACAO §1.1)

- **An entry** is `{kind, target, view, lens, filter, group, cursor, cycle}`: `kind` is `project` | `overview` | `issue` | `note`, `target` the book-relative path of the project note (for `overview`, the overview's scope note: the book's projects index, `Projetos.md` by default), the issue or the note; `cycle` holds the viewed cycle's **path** (SPEC-PROJECTS-V2 §3.4), never its display name.
- **A view change updates the current entry** (its view, lens, filter, grouping, cursor issue and, in Ciclo, the viewed cycle), exactly as Reading ↔ Live updates `mode`. So do lens, filter and cursor changes and every sprint-ruler move (a drag-scrub is one update, not one per cycle passed). Flicking through views never fills the history.
- **Pushes:** opening the project, the overview (`Space P v`, Visão geral), a fullscreen issue (`Enter`), a different project, a note opened from a card link. Opening the project that is already shown (`Space P k` on it) is a dedupe: it is a **view change**, not a navigation, so it keeps the rest and the panel stays open; every push is a navigation and closes the panel.
- **Restore** re-applies view, lens, filter, grouping, cursor issue and cycle (an entry whose cycle path no longer exists restores the default cycle). **The panel is never restored** (it is an overlay); every navigation closes it.
- `Ctrl-o` after `Enter` on a card returns to the board with that card focused; `Ctrl-o` again leaves the project to where the person came from. The web's sentinel entry and the Mac's `⌘[` follow the same entries. The TUI's entry key is `project2:<path>` without the view.
- Vectors: `projnav/history.json` (`History.Apply`: `open_project`, `overview`, `open_issue`, `open_note`, `view`, `lens`, `filter`, `group`, `cursor`, `cycle`, `panel_open`, `back`, `forward`).

## 6. Ciclo and the sprint ruler

The owner approved the lab prototype (`lab/projetos/ruler.js`, picker in `lab/projetos/main.js`) as the Ciclo header: "do it like this, only more robust, beautiful and reactive". The prototype is the reference for layout and feel; this section is the contract. A book with no cycle notes has no ruler: Ciclo shows its empty state with one action, "Novo ciclo" (`C`) (SPEC-PROJECTS-V2 §3.3: no cycles, no cycle UI).

### 6.1 The ruler

**Identity and name.** A cycle is identified by its canonical path (SPEC-PROJECTS-V2 §3.4) in history entries, the web hash and every client store. Its **display name** is the note's `title`, else the file stem; `aliases` only help `:ciclo <name>` find it.

**Order.** Cycles sort by `start` ascending, then by display name in natural order (`S9` before `S10`); cycles without `start` come last, by name, and draw dotted (`Order`). Status reads tolerantly: `active`, `closed`, anything else is `planned`.

**Shape.** One row, full width, about 34 px tall (one line on the TUI). The **labelled window** shows `L` cycles centred on the **viewed** one, `L` = 5 from 520 px (TUI 60 columns), 3 from 360 px (TUI 40), else 1: the compact stepper "‹ S91 · ativo ›" with the same keys. Every other cycle is a **tick** in its time slot. With `n` cycles and the viewed index `v` (0-based), `h = (L − 1) / 2`: if `L ≥ n` every cycle is labelled; else the window centre is `clamp(v, h, n − 1 − h)` and the window is `centre ± h` (when `L ≥ n` the window is `0 … n − 1` and its centre is `v` itself), so at the ends the viewed cycle moves off centre instead of leaving empty slots (`Window`; `projnav/ruler.json` `window` covers 0, 1, 3, 5, 6, 100 and 200 cycles, both ends, 3 labels and the stepper).

**Positions.** The window takes 40 % of the track whatever `L` is (`40 / L` per label); the other `n − L` slots share the remaining 60 % equally. A slot that straddles the window's edge mixes both widths by its overlap, so every x is a continuous function of a **fractional** centre `c` (`Positions`): a glide is `c` moving on the spring, and labels slide and grow out of ticks instead of popping. Which cycles carry a label follows the target window at once; positions follow `c`.

**Labels.** The cycle's name on a 2 px underline in its state tone (dashed for planned). The viewed label gets the accent wash and a hairline accent ring. The active cycle carries a small `primary` dot before its name.

**Ticks** (`TickOf`, `projnav/ruler.json` `ticks`):
- height = the cycle's points over the book's largest (done or planned) points, floor 0.18 so an empty cycle stays visible, three decimals; planned cycles use planned points, the others done points (velocity, SPEC-PROJECTS-V2 §3.3);
- tone (theme tone names only, SPEC-CORES-TIPOS): the active cycle `primary` (and a slightly wider tick; when several claim `active` only the last in order is primary, the others `muted`; `Ticks`), a closed cycle that delivered **under 80 %** of its plan `warning`, every other `muted`;
- style: `outline` for planned (low contrast), `dotted` without a start, else `solid`;
- each tick's accessible name says it in words ("S84, encerrado, 14 de 20 pontos, abaixo do plano").

**Merging (200+ cycles).** When ticks would sit closer than 2 px (TUI: 1 column), adjacent ticks merge in groups of `m = ceil(minPitch / pitch)` counted outward from the window on each side, the outermost group possibly smaller (`GroupSize`, `Buckets`). A merged mark has the tallest member's height; its tone is `primary` when it holds the active cycle, else `warning` when any member is under plan, else `muted`; its style is the members' style only when every member has that same style, else `solid`. It is drawn as wide as one tick, at the mean x of its members. Its hover card lists the range ("S12–S14").

#### 6.1.1 Points (`cycle.summary`, registry 1.13.0)

The ticks, the picker's progress bars, the hover card and Relatórios' velocity chart read **one** batched op, `cycle.summary {project, after?, limit?}` (read, `note.read`, model 2 only). It returns every cycle the caller can see in ruler order, `{path, title?, aliases?, start?, end?, status, goal?, capacity?, planned, done, issues, done_issues, carried_out}`, plus `total`, `max_points`, `more` and `next?`. A row decodes as a `projnav.Cycle`. One request per book replaces one `cycle.report` per cycle (300 cycles: one pass over the rows, about 6 KB gzip).

- **Every cycle is listed, whether or not the project uses it.** Cycles are shared by every project (SPEC-PROJECTS-V2 §3.3) and the ruler is the book's timeline, so the order and `g42⏎` numbers are the same in every project. The heights are **the project's** points (`project`; the overview, `"all"`, uses every issue). A cycle the project never used draws at the floor height.
- **Definitions** (`est` = the issue's `est`, else 1; sums to 2 decimals):
  - `planned(C)` = Σ est of the project's issues whose `cycle` is C **or** whose `carried` holds C (each issue once).
  - `done(C)` = Σ est of the issues linking C in category `done`; for a **closed** cycle with an `end`, only those with `closed_at` ≤ `end` (the velocity of SPEC-PROJECTS-V2 §3.3).
  - `issues` / `done_issues` count the issues linking C; `carried_out` counts those whose `carried` holds C and that no longer link it.
  - Invariants (vectors and `TestCycleSummary_InvariantsAgainstProjectStatus`): the current cycle's `planned` / `done` equal `project.status.cycle.est` / `done_est`; each closed cycle's `done` equals its `project.status.velocity` points.
- **`max_points`** is `MaxPoints` over every visible cycle (the largest `done` or `planned`), not just the page. `TickOf`'s denominator, `Under` (`done < 0.8 · planned` on a closed cycle) and the hover card ("14/20 pts entregues" = `done`/`planned`) read these fields unchanged.
- **Paging.** `limit` defaults to and caps at 1000, so every real book is one page. The cursor is keyset (the last row's sort key, opaque base64url); a cursor that no longer decodes is `invalid_args` with `details.reason: bad_cursor`, and the client restarts. `total` and `max_points` are whole-set values on every page.
- **Restricted folders (SPEC-ENTERPRISE §8.5, §8.6).** The planner cannot see ACLs: the executor hands it the caller's **visible** notes only (the issue index's per-caller view). Hidden issues therefore count nowhere, a hidden cycle is not a row (references to it are broken and count nowhere), and `total`, `max_points`, `more` and the cursor are computed after filtering. Two people with different access see different points for the same cycle; that is the rule (as `project.status`). Nothing is written from one person's view and read by another's: the plan of a closed cycle lives on each issue (`carried`, SPEC-PROJECTS-V2 §3.3), never as a snapshot on the cycle note. A client that computes points from its local index (below) holds only rows `issue.list {since}` sent it, which are already filtered; a `vault.updated {fields: ["folders"]}` resyncs it. Server tests: `TestCycleSummary_HiddenIssuesNeverCount`, `TestCycleSummary_HiddenCycleAbsent`, `TestCycleSummary_PagesAfterFilter`.
- **Where it runs.** Server: the planner over the caller-filtered issue index. Web: the TS port over its `lumi-index` rows (no request), with the op as fallback while the index builds (ticks muted at the floor height, "calculando" / "calculating"). Apple: the op until its local index lands (SPEC-PROJECTS-V2 P3.1). TUI: the op on bound books, the Go planner in-process on local books.
- **Refresh.** While Ciclo, Relatórios or the picker is on screen, a client re-reads on `vault.head` and on `vault.updated {fields: ["settings" | "folders"]}`, at most once per 2 s per book, never while the window is hidden. The web recomputes on each index delta instead.

**`cycle.report {cycle, project}`** (read, `note.read`) is the viewed cycle in detail, for Ciclo's capacity bar and burndown strip and for Relatórios: `points {planned, done, open, carried_out}`, `issues {total, done, open, by_category}`, `load` (planned / capacity; absent without capacity), `burndown` (one point per day from `start` to `end`, weekly with `step: 7` past 92 days, the end always included; `remaining` = planned − Σ est of its issues done by that day, `null` after today; `ideal` linear from planned to 0; `[]` without dates) and `by_assignee` (planned descending, then name; unassigned last). A missing or hidden cycle is `not_found`.

**Relatórios over v2 data.** Velocity: bars from `cycle.summary` (closed cycles' `done`, `planned` as a ghost bar; the client averages the last 3, 6 or 12). Burndown: `cycle.report` of the viewed cycle. Burn-up and flow: two bands from `created_at` / `closed_at` per issue, computed by the client from its rows (per-stage cumulative flow from `trail` is N5 or later). Counts: `project.status`. Every chart has its table (`t`). No other op.

**TUI.** One line: the five labels and block characters for the ticks, eight levels `▁▂▃▄▅▆▇█` by height (`Glyph`), tone by colour, no scrubbing. A label wider than its slot keeps `width − 1` characters and ends in `…` (`Truncate`, `projnav/ruler.json` `truncate`); a one-column slot shows `…`. At narrow widths each of the `L` label cells gets `floor(0.4 × track_cols / L) − 1` columns (one-column gap) and the name is fitted to that minus one column for the active `•`. Truncation counts **display cells** (East Asian Wide / Fullwidth and emoji 2, combining marks 0, `…` 1; a wide character that would straddle the edge is dropped whole); the `ruler.json` cell-width cases follow with the N3 TUI work. Below 40 columns the stepper `‹ S91 · ativo ›` gives the name `cols − 12` cells. Planned ticks use the same block in `muted` with the theme's dim attribute; undated ticks are `┊`; merged buckets the tallest member's block.

At the row's end a quiet text button "todos os ciclos (N)" / "all cycles (N)" opens the picker (`c`).

### 6.2 Keys (body focus)

| keys | command | action |
|---|---|---|
| `[c` / `]c` | `cycle.prev` / `cycle.next` `{n: 1}` | previous / next cycle; a count multiplies (`7]c`; counts start with `7`–`9`, E12) |
| `[C` / `]C` | `cycle.prev` / `cycle.next` `{n: 6}` | six cycles back / forward (about a quarter of two-week cycles) |
| `g a` | `cycle.active` | the active cycle |
| `c` | `cycle.pick` | the cycle picker (§6.4) |
| count + `c` (`91c`) | `cycle.pick {n}` | the picker's jump: same as `cycle.goto {n}`, no sheet (§6.3); the id stays `cycle.pick` so a generic runner reads one command per key |
| `g` digits `Enter` (`g42⏎`) | `cycle.goto {n}` | cycle number n from any project view (D4); one pattern row `["g", "{n}", "<CR>"]` in `bindings.json` |
| `C` / `S` / `X` | `cycle.new` / `cycle.start` / `cycle.close` | Ciclo only (E19): new cycle, start, close (with the carry prompt) |

- Outside Ciclo, `[c` `]c` `[C` `]C` `g a` and `g42⏎` open Ciclo on the resulting cycle (from the viewed cycle, which defaults as below); `c` stays `issue.cycle` there.
- **The default cycle** (Ciclo with nothing viewed yet, and `g a`'s target): the active cycle (the last in order when several claim it), else the first **dated** planned cycle, else the last closed, else the first undated planned one (`DefaultIndex`).
- **Steps clamp** at the ends: a move that changes nothing refuses with the shake and "primeiro ciclo" / "último ciclo"; a move that only partly fits lands on the end (`StepCycle`, `projnav/ruler.json` `step`).
- Moving the viewed cycle keeps the two columns; the cycle column and its capacity / burndown strip re-render for the new cycle (crossfade ≤ 120 ms); the cursor stays in its column on the same row index, clamped. A move updates the history entry (§5).

#### 6.2.1 Key → op (settled for N3, 2026-12-17)

- **`S` (start)** = `cycle.set {cycle: <viewed>, field: "status", value: "active"}` (caps `note.edit`). It closes no other cycle. On an `active` cycle it does nothing, with "já está ativo" / "already active". On a `closed` cycle it refuses ("ciclo encerrado" / "cycle closed"); reopening is the properties field only. When another cycle is already active the start proceeds and a 3 s notice says "S90 continua ativo" / "S90 is still active" with the action "Encerrar S90" / "Close S90" (the `X` flow); the ruler's rule (only the last active in order is `primary`) handles the overlap.
- **`X` (close)** = `cycle.close {cycle, carry}` (destructive in the registry: an agent always waits for confirmation, a person never does), after **the carry prompt**, a two-row picker (keymap context `picker`): "Levar N abertas para S92" / "Carry N open to S92" (default; disabled with "crie o próximo ciclo (C)" / "create the next cycle (C)" when there is no next cycle) and "Devolver N ao backlog" / "Return N to the backlog". N is `cycle.report {cycle, project: "all"}.issues.open` (the close carries every open issue linking the cycle, from every project, since cycles are shared), the caller's **visible** open issues: hidden open issues are not carried (the planner cannot see them) and keep linking the closed cycle. Above 500 issues the client loops `next` and keeps the changesets, and "Desfazer" reverts them newest first as one gesture. Each issue moved out gets the closed cycle in its `carried` list (SPEC-PROJECTS-V2 §3.3).
- **`L` / `>` and `H` / `<`** = `cycle.plan {cycle: <viewed path>, issues: [<cursor or visual selection>], mode: "add" | "remove"}`: one request, one changeset, one `u`, whatever the selection size. `remove` clears only issues that still point at **that** cycle, so a peer who re-planned an issue meanwhile is not clobbered. The keymap command id stays `cycle.plan {dir}`; only the op mapping is pinned here.
- **Edges** refuse in the client before any request, with the shake: `L` on an issue already in the viewed cycle ("já está no ciclo" / "already in the cycle"), `H` on an issue with no `cycle` ("já está no backlog" / "already in the backlog"), `L` into a `closed` cycle ("ciclo encerrado" / "cycle closed"). The planner refuses the last case too (`cycle.plan {mode: add}` into a closed cycle is `invalid_args`, `details.reason: cycle_closed`), so the CLI and agents agree; `issue.set {cycle}` is deliberately not refused, so history can still be repaired.

### 6.3 Jumping by number or name (D4)

- **View digits stay immediate everywhere**, so `42c` cannot be typed (`4` switches to Ciclo). The numeric jump is `g` + digits + `Enter`, or the command line; counts that start with `7`–`9` still work with `c` (`91c`).
- **`g` digits** (`GotoKeys`, `projnav/jump.json` `keys`): after `g`, the first digit MUST be `1`–`9` and later digits extend the number (capped at 9999); digits after `g` never pick a view; `Enter` jumps; `Esc` drops the sequence; any other key drops it and is handled alone (`g4j` = `j`). While pending the legend shows "g42". `g` then `0` is not a number start.
- **`:ciclo`** (also `:cycle`; `ParseCommand`, `projnav/jump.json` `cmdline`; words split on any whitespace): no argument opens Ciclo; `ativo` / `atual` / `active` / `current` the active cycle; a number (`42`, `#42`) jumps by number; anything else is a name.
- **A cycle's number** (`Number`, `projnav/jump.json` `numbers`) is the run of ASCII digits that ends its display name when that run starts the name or follows a letter or a space (`S42`, `2026 sem 42`, `42`). A run after any other character belongs to a date or code and is no number (`Sprint 2026-12-07`, `v1.2`, `S_3`).
- **A number** reaches the cycle that carries it (the last in order when several do). Only when **no** cycle in the book carries a number does n mean the n-th cycle in order (1-based), so date-named books still jump. Otherwise it refuses with the shake and "ciclo 42 não existe (S1–S120)" / "cycle 42 does not exist (S1–S120)", naming the first and last cycles' display names; with no cycles "nenhum ciclo neste livro" / "no cycles in this book" (`ResolveNumber`, `Notice`).
- **From another view**, `g42⏎` to a cycle that does not exist stays in the current view with that notice (it does not open Ciclo).
- **A name** matches trimmed, case- and accent-insensitively against the display name, the file stem and each alias (the last in order when several do). No match opens the picker with the text as its query (`ResolveName`).

### 6.4 The cycle picker (`c`, the button)

A sheet over the view (a bottom sheet on narrow screens; on the TUI a bordered box), keyboard first (`PickerRows`, `projnav/picker.json`):
- Rows: the **active** cycle first (no heading); then "planejados · N" / "planned · N" and the planned cycles ascending; then "encerrados · N" / "closed · N" and the closed cycles descending, **grouped by the quarter of their start** ("2026 T4 · 6 ciclos" / "2026 Q4 · 6 cycles"; without a start: "sem data" / "no date", last). Without a query the most recent quarter and the viewed cycle's quarter are open; the others are folded.
- Each row: the name, the goal on one line (ellipsis), the dates `07 dez → 18 dez`, and a mini progress bar (done / planned, `warning` under 80 % on closed cycles; planned cycles show capacity as an outline).
- **Search** (`Matches`): every whitespace-separated token of the query, folded (case and accents), must be a substring of the cycle's text: name, goal, the start and end months in pt-BR and English (short and long) and years, and the state in both languages (`s42`, `sync`, `mar 2025`, `encerrado`). While a query is typed every group with a match is open, sections and groups without matches disappear, and matches are highlighted. The order never changes.
- **Keys** (keymap context `picker`, shared by the view, cycle and grouping pickers; state `query` and `row: group`; the prototype's rule):
  - while the query is **empty**, `j` / `k` move, `G` goes to the end, `h` / `l` fold / unfold the quarter under the cursor, `q` closes; with query text they are text (`/` first types them into an empty query);
  - `Ctrl-n` / `Ctrl-p`, `Ctrl-j` / `Ctrl-k` and `↓` / `↑` always move; `Backspace` edits the query;
  - the cursor stops on quarter headers (`row: group`), where `Enter` folds or unfolds, and skips the section labels ("planejados", "encerrados");
  - `Enter` on a cycle views it; `Esc` clears the query (`picker.clear`), then closes (`palette.close`).
- **Cursor** (`PickerCursor`): it opens on the viewed cycle; after a query change it goes to the first cycle whose display name equals the query, else the first match.
- Scale: rows have a fixed height and the list is virtualised, so 200+ cycles open in one frame.

### 6.5 Mouse and touch

- **Hover** a tick or label: a small card under it with the name and state, dates, goal and "14/20 pts entregues" / "14/20 pts delivered" (planned: "planejado: 14 pts" / "planned: 14 pts"). The hover snaps to the nearest cycle by x (a binary search over the positions), so thin ticks are easy to hit; the card never covers the ruler row.
- **Click**: view that cycle.
- **Drag to scrub**: hit-testing uses the positions frozen at pointer-down for the whole drag (only the drawing glides, so the cycle under the finger never jumps away); the viewed cycle follows the pointer and **the body follows live**, coalesced to one update per frame (the cycle column swaps without its enter animation while scrubbing). Release keeps the last cycle; `Esc` during a drag returns to the cycle viewed before it. One history update per scrub.
- Touch: the same gestures; a long press shows the card.

### 6.6 Motion (DESIGN-LANGUAGE §6)

When the viewed cycle changes the window **glides** (the `glide` spring) to its new centre: the fractional centre `c` is the spring's value. Successive presses retarget the same spring: nothing queues and input is never blocked. The cycle column crossfades (≤ 120 ms). **Reduce Motion** (system or app): positions jump, no crossfade.

### 6.7 Robust and reactive

- **Scale.** Layout is O(n) per frame with no DOM / view churn: the ticks are one drawing (canvas / SwiftUI `Canvas` / one absolutely positioned layer that is only re-positioned); the labels are `L` reused elements. Budget: a glide frame ≤ 2 ms with 300 cycles (PERF-BUDGETS interaction rows).
- **Reactive.** The ruler reads the same cycle index as the body. A cycle created, started or closed (`C` / `S` / `X`, a peer, the feed) updates ticks and tones in place; a changed `est` or `closed_at` re-heights only the affected tick; a renamed or deleted viewed cycle moves the view to its neighbour in order with a notice.
- **Accessibility.** The ruler is one `slider`-like control (`aria-valuetext` = "S91, ativo, 7 de 21 pontos" / "S91, active, 7 of 21 points"; Apple `accessibilityValue`); arrow keys work while it holds focus. Hint mode `f` labels the visible cycles and the picker button.

## 7. Filter and grouping

- One grammar (SPEC-PROJECTS-V2 §6.1, unchanged), one filter line per pane, shared by the views. `/` focuses it; `n` / `N` move through hits in the body; collapsed groups or columns with hits open while the filter has text (LUMI-166).
- Lenses `s b/c/m/o/n/a` stay; the active lens is a chip in the filter line (`×` removes it, `s a` too).
- `s g` opens a small **grouping picker** (`categoria · nenhum · projeto · tipo · ciclo · pai`) instead of cycling. It applies to Lista; on the Quadro it says "agrupar: só na Lista" / "grouping: List only" (swimlanes are a later wave).
- `s s` saves the current filter as the project's default (one `note.meta.set` of the project note's `filter`; needs `note.write`).
- In Lista `h` / `l` fold / unfold the group under the cursor (as in Árvore).

## 8. Bar actions and their keys

| control | key | note |
|---|---|---|
| views | `1`–`6`, `v` | an `f` label on each |
| Visão geral | `Space P v`, the `v` picker's seventh row, the palette | not a bar control (§1); a push entry |
| + Nova | `a` / `A` | the capture line |
| Regras, Nota (source), Adotar nota | `:regras` / `:rules` (`project.rules`), `Space v s` or `:nota` / `:note` (`project.note`), `:adotar` / `:adopt` (`project.adopt`); palette entries "Regras do projeto", "Nota do projeto (fonte)", "Adotar nota como issue" | hidden from the bar by default (`ParseCommand`, `projnav/jump.json` `cmdline`) |
| Ciclo: Novo / Iniciar / Fechar | `C` / `S` / `X` | in Ciclo's bar only; the dialogs keep `Tab` between fields |

The full allocation, with the transition notices (`v`: "v agora abre as visões; 1–6 vão direto"; `R`: "R agora é 6 · Relatórios", one release each), is SPEC-KEYMAP §4.11. The `v` notice fires once per device on the first `v` press after the update and replaces the old cycling at once (it is not a transitional alias); `R` is transitional: it still works, with its notice, for one release.

## 9. Conformance

- `vectors/keymap`: 101 rows and 144 cases with `change: "PNAV"` (`changes_for` = all three clients until each gates them; runners skip or report them while they list themselves), plus the 67 v1 `Space P` shell cases now stating `projects_model: 1`. Two special expectations: `refuse` and `noop` (SPEC-KEYMAP §4.11).
- `vectors/projnav` (Go reference `go/projnav`, `go test ./projnav`):

| file | sections (cases) |
|---|---|
| `views.json` | registry (6), default (2), step (7), parse (11), cursor (8) |
| `history.json` | cases (21) |
| `ruler.json` | labels (11), window (26), positions (9), ticks (7), group (9), buckets (4), step (13), glyph (7), truncate (7) |
| `jump.json` | cmdline (27), keys (18), numbers (12), number (19), name (10) |
| `picker.json` | match (26), rows (9, each with its `cursor`) |

- `vectors/projects2/ops.json` (registry 1.13.0, Go reference `go/ops`): `cycle.summary` (14 cases: empty book, overview and per-project points, undated last and natural order, missing `est`, late `closed_at`, `carried` including a legacy wikilink form and broken references, goal / capacity / aliases, two pages and a stale cursor, model 1, and three restricted-folder cases: the same book seen by an insider and an outsider and a hidden cycle), `cycle.report` (6), `cycle.close` v2 `carried` (dedupe, the 8-entry bound, plus the existing cases) and `cycle.plan` v2 (closed-cycle refusal, remove still allowed). Go tests: `TestCycleSummary_InvariantsAgainstProjectStatus`, `TestCycleSummary_HiddenIssuesNeverCount`, `TestCycleSummary_PagesPartition`.

Each client ports the pure functions (web `lib/projects2/nav/`, Apple `LumiKit/Projects2/Nav/`, TUI `ui/p2nav/` or equivalent) and runs the files in its test suite; the keymap runner already reads `vectors/keymap`.

## 10. Waves and the N1 brief per client

| wave | content | web | Mac | TUI |
|---|---|---|---|---|
| **N1** switcher + focus | §1, §2 (six-view bar, Quadro default, `v` picker, immediate digits, `R` alias, `Space P` letters, "em breve" bodies), §3.1 landing and zone ownership, §3.3 `Esc` ladder, edge notices, `g`-digit parsing, §5 history | M | M | S |
| **N2** panel as window | §3.2 `Ctrl-w` / `Ctrl-hjkl` over the panel, `S-Tab`, §4 inset in Lista / Árvore, the panel editor's `Ctrl-w` | S | M | S |
| **N3** Ciclo + Relatórios (**built on web, TUI and Apple, server executor done; shipping 2026-12-18**) | §6 (ruler, picker, jumps, `C S X`, `cycle.plan`; points from `cycle.summary`, §6.1.1; key → op §6.2.1), Relatórios as a view (`cycle.summary`, `cycle.report`, `project.status`; port the v1 charts to v2 data) | L | L (needs LUMI-125 planners) | M |
| **N4** Roadmap v2 | Roadmap over `roadmap.read` with the shared cursor | M | M | S (exists) |
| **N5** polish | §7 grouping picker, `s s`, Lista `h`/`l` folds, the narrow menu chip, the one-release notices for `v`, `R` | S | S | S |

**Lab vs spec.** `lab/projetos` opens the panel on `Enter`; the spec opens the issue **full screen** on `Enter` and the panel on `Tab` (§4). The spec wins.

**Settled for N3 (2026-12-17, owner adopted the recommended defaults).** The points source is `cycle.summary` (batched, one pass) plus `cycle.report` (one cycle), registry 1.13.0 (§6.1.1); a closed cycle's plan comes from `carried` on the issues `cycle.close` moved out (SPEC-PROJECTS-V2 §3.3); ruler heights are per project over every cycle of the book; `S`, `X`, `L`, `H` map to ops as §6.2.1 and the planner refuses planning into a closed cycle; the merged bucket sits at the mean x of its members (§6.1); TUI labels truncate by display cells (§6.1). Still to land with the N3 client work: the `projnav` cell-width `Truncate`, `Bucket.X`, the `tui_labels` and `ops.json` (key → op) vector sections, and the PERF-BUDGETS row "Ciclo opens with 300 cycles: ruler painted ≤ 1 frame after the summary arrives; local recompute ≤ 15 ms off the main thread at 50 000 rows".

Order: N1 on the three clients in parallel → N2 → N3 / N4 after the projects-ux W1 vectors → N5. Gates per wave: the keymap cases of that wave gate (the client removes itself from `changes_for`), a keyboard-only audit per view (visible cursor on load, no focus loss, `f` covers every control, `?` and the legend list the view's keys), TUI goldens, Reduce Motion off-path tests, the web `shell.js` chunk unchanged (every view lazy).

**N1 vectors (all clients).**
- `projnav/views.json` (all sections) and `projnav/history.json`, through a ported `StepView` / `Parse` / `CursorIn` / `History`.
- `projnav/jump.json` `keys` (the `g`-digit machine; the jump itself may answer "em breve" until N3).
- Keymap cases: `km.projects2.1`–`.6`, `km.projects2.3.board`, `.2j`, `.4j`, `.7j`, `.71j`, `.99999j`, `km.projects2.board.7l`; `km.projects2.v.tab*` (six); `km.projects2.R`; `km.projects2._Space_Pb`, `_Space_Pc`, `_Space_Pg`, `_Space_Pob`, `_Space_Poc`, `_Space_Pog`; `km.projects2._3cEsc3e_.selection`, `.selectionPanel`, `.panel`; `km.projects2.g42`, `.g4_3cEsc3e_j`, `.g4j`, `.g_3cCR3e_`, `.g0`; `km.projects2._5d_` (pending `]`); the shell's v2 `Space P` cases (`km.*._3cSpace3e_P*.v2`, `km.reader._3cSpace3e_Pb.v1`); `km.projects2._3cEsc3e_.nothing` (`noop`), `km.projects2._3cTab3e_.reports` (`refuse`); the panel refusals `km.panel.h`, `.l`, `.H`, `.L`, `.v`, `.1`, `.6`, `._5d_c`, `.ga.comment`; `km.projects2._3cSpace3e_vs`.
- N2 adds `km.panel._3cC2dw3e_*.zoom`, `.dockRight.twoPanes` and `km.editor.normal._3cC2dw3e_*.inPanel.*`; the `picker` cases (`km.picker.*`) gate with the first picker a client ships (the `v` picker in N1).

**Web** (`components/projects2/ProjectPaneView2.svelte`, `lib/projects2/keys.ts`, `views/vault/nav.svelte.ts`):
- one bar of six in the fixed order, Quadro default (`rememberedDisplay`), no `Issues | Roadmap` tabs and no segmented control;
- digits immediate (drop the 600 ms wait), counts from `7`; `v` opens the view picker; `R` aliases `6` with its notice; the Roadmap / Relatórios toasts become "em breve" bodies;
- `Space P c/g/b` per §2;
- the history entry key drops the tab: a view change is `replace`, not `push` (§5); restoring an entry restores view, lens, filter, cursor; the panel closes on navigation;
- bar buttons `tabindex=-1`, landing focus on the body with a visible cursor, the `Esc` ladder, edge refuse + notices in Quadro / Lista;
- the `g`-digit machine before any digit handling.

**Mac** (`LumiKit/Projects2/`, `LumiUI/Projects2/`, `App/AppState+Nav.swift`, `LeaderTree.swift`):
- one bar of six, Quadro default, one remembered-view store per project and device (drop the pane-leaf store; `s g` no longer forces Quadro → Lista);
- digits immediate (drop the 800 ms wait), counts from `7`; `v` picker; `R` alias; "em breve" bodies instead of the disabled Roadmap tab;
- the shell's `Space P …` becomes the v2 tree (`k l t c r g b v p o`), and `navigateToProject` honours v2 panes;
- the leader bug: a view never owns `Space` or `g`; a missed second key is dropped, not replayed (§3.1);
- history entries hold the project view state (view, lens, filter, cursor) and update on a view change; back from a fullscreen issue restores cursor and query;
- the focused zone owns its keys (no `h l H L x` leak from the panel to the board; a list click clears `panelFocused`); `Esc` with the panel open from the list closes it;
- landing focus on the body; the bar out of the key-view loop.

**TUI** (`ui/p2_*.go`):
- one bar of six (Roadmap stays real), Quadro default in `project_display` (stored values keep their meaning);
- digits `1`–`6` per §2, counts from `7`; `v` picker; `R` alias; `]v` / `[v` work on every view;
- history: the entry key is `project2:<path>`; view and display changes update it, lens and query too (they already do);
- the panel's unbound keys refuse instead of falling to the list; `Ctrl-o` is text in the composer; the `Esc` ladder (selection → panel; never leaves — `q` keeps leaving);
- edge notices; the `g`-digit machine;
- goldens for the bar (wide and < 100 columns) and the "em breve" bodies; new copy through `i18n` (pt-BR + en) and the lint allowlist.

## 11. Copy (pt-BR source, English)

| key | pt-BR | en |
|---|---|---|
| views | Quadro · Lista · Árvore · Ciclo · Roadmap · Relatórios | Board · List · Tree · Cycle · Roadmap · Reports |
| view picker title | visões · digite o número | views · type the number |
| soon body | {view} chega em breve | {view} is coming soon |
| `v` notice | v agora abre as visões; 1–6 vão direto | v now opens the views; 1–6 go straight there |
| `R` notice | R agora é 6 · Relatórios | R is now 6 · Reports |
| edges | primeira coluna · última coluna · primeiro ciclo · último ciclo | first column · last column · first cycle · last cycle |
| jump refused | ciclo {n} não existe ({first}–{last}) | cycle {n} does not exist ({first}–{last}) |
| edge (Lista root) | primeiro nível | top level |
| plan refused | já está no ciclo · já está no backlog · ciclo encerrado | already in the cycle · already in the backlog · cycle closed |
| full-screen panel | sem janela ao lado | no window beside it |
| bar verbs (palette) | Regras do projeto · Nota do projeto (fonte) · Adotar nota como issue | Project rules · Project note (source) · Adopt note as issue |
| view picker row 7 | Visão geral | Overview |
| no cycles | nenhum ciclo neste livro · C cria um | no cycles in this book · C creates one |
| picker | todos os ciclos ({n}) · planejados · encerrados · sem data · {y} T{q} · {n} ciclos | all cycles ({n}) · planned · closed · no date · {y} Q{q} · {n} cycles |
| hover | {done}/{planned} pts entregues · planejado: {n} pts | {done}/{planned} pts delivered · planned: {n} pts |
| filter scope | filtro não se aplica aos relatórios | the filter does not apply to reports |
| grouping | agrupar: só na Lista | grouping: List only |
| panel refuse | sem issue aqui | no issue here |

The `{name}` of a refused number is the typed number with the prefix of the last cycle's name when it has one ("S42"), else the number.
