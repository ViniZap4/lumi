# Proposal: one way to move around a project (LUMI-140, LUMI-141)

Status: **promoted to [`SPEC-NAVEGACAO-PROJETOS.md`](./SPEC-NAVEGACAO-PROJETOS.md) on 2026-12-11** (wave N0: the spec, SPEC-KEYMAP §4.11, `vectors/keymap` `PNAV` cases, `vectors/projnav`). Accepted 2026-12-11: the owner adopted D1–D4 as recommended (§7) and approved the sprint ruler concept. This document stays as the rationale and the per-client audit (§1); the spec wins where they differ (`3]c` became `7]c`, since counts start with `7`–`9`). It amends SPEC-PROJECTS-V2 §6/§6.1, SPEC-NAVEGACAO §1.1/§2/§4, SPEC-QUADRO-VIVO §11 and SPEC-KEYMAP §4.9/§4.10/§5 together with `spec/vectors/keymap`. Out of scope: inline issues (LUMI-142) and the data model. Inputs: the briefs `docs/briefs/projects-ux.md` (W0 item 3, D1/D2/D6/D9) and `docs/briefs/navigation-interaction.md` (wave F), and today's code on all three clients (§1).

## Resumo (pt-BR)

Hoje o projeto tem **dois níveis de abas** (Issues | Roadmap, e dentro de Issues o seletor Lista · Quadro · Árvore), um `v` que gira de um em um, dígitos que no Quadro esperam 600 ms para decidir se são contagem ou aba, Roadmap e Relatórios que só mostram "em breve" (web e Mac), e um painel que só se alcança com `Tab`, enquanto `Ctrl-w h/l` pula para outro painel de nota. O foco some em botões do cabeçalho e o `Esc` faz coisas diferentes em cada cliente.

A proposta: **uma barra de visões, um corpo, um painel.**
- Seis visões diretas, sempre na mesma ordem: **`1` Quadro · `2` Lista · `3` Árvore · `4` Ciclo · `5` Roadmap · `6` Relatórios**. O Quadro é o padrão. `v` abre um seletor com as seis (não gira mais). O Backlog deixa de ser visão: é a lente `s b` em qualquer visão e a coluna esquerda do Ciclo (planejar).
- **Três zonas de foco**: o corpo (sempre o ponto de partida, com cursor visível), o painel da issue e as linhas de texto (filtro `/`, captura `a`). `Tab` alterna corpo ↔ painel; `Ctrl-w h/l` também (o painel conta como uma janela do lado onde está encaixado); `hjkl` nunca sai do corpo. O cabeçalho não recebe foco: cada botão tem tecla e dica `f`.
- Filtro, lente, agrupamento e a issue sob o cursor **valem para todas as visões** do mesmo painel.
- Trocar de visão **atualiza** a entrada do histórico (como Leitura ↔ Edição); `Ctrl-o` volta para onde você estava antes do projeto, e abrir uma issue em tela cheia continua sendo uma entrada.

- **Régua de ciclos** no topo da visão Ciclo (conceito aprovado, §2.6): uma linha, cinco ciclos com nome em volta do que você vê, os demais como traços (altura = pontos entregues, tom pelo estado, alerta abaixo de 80 % do plano). `[c`/`]c` ±1, `[C`/`]C` ±6, `g a` o ativo, `c` o seletor (por trimestre, busca aproximada, barrinha de progresso); passar o mouse mostra o cartão, clicar abre, arrastar percorre com o corpo acompanhando.

Decisões para o dono (§7): Backlog como lente e não visão; troca de visão sem nova entrada de histórico; o painel como janela para `Ctrl-w h/l`. **Aceitas pelo dono em 2026-12-11 (sim nas três).** **D4** (aceita): pular para o ciclo 42 com `:ciclo 42` / `g42⏎`; os dígitos `1`–`6` continuam imediatos.

---

## 1. Today, per client

### 1.1 Web (`web-client/src/components/projects2/ProjectPaneView2.svelte`, `lib/projects2/keys.ts`)

| aspect | today |
|---|---|
| views | header tabs `Issues | Roadmap`; under Issues a segmented `Lista · Quadro · Árvore` (`DISPLAYS`, l.60). Default **Lista** (`rememberedDisplay`, l.62). |
| switching | `1`–`4` (`project.tab`), `]v`/`[v` step Lista→Quadro→Árvore only, `v` cycles (l.1008), `Space P l/b/k/t/r/v`. On the Quadro a lone digit **waits 600 ms** for a motion (`3l`) before switching (l.1117): the key feels dead. |
| stubs | Roadmap: toast `roadmapSoon` (l.332, 1071). Relatórios `R`: toast `reportsSoon` (l.1063). v1 has full Roadmap/Reports/Sprint/Backlog views (`components/projects/`) for model-1 books only. No Ciclo planning screen. |
| zones | root `div` (body), filter `<input>` (`/`; Enter or Esc returns; Esc also clears), capture line (`a`), side panel (`lib/panel.svelte.ts`), header buttons (Visão geral, Regras, Nota, Adotar, + Nova) reachable only by mouse, browser `Tab`-order or `f`. |
| between zones | `Tab` opens the panel, then swaps focus (`panel.swapFocus`); `Ctrl-w h/l` and `Ctrl-h/l` go to the **neighbour note pane**, skipping the panel; inside the panel's editor `Ctrl-w h/j/k/l` mean "back to the body row" (QV §11). |
| edges | `h`/`l` on the Quadro stop silently at the first/last step (`flow-nav.ts` `horizontal`); in Lista `h`/`l` do nothing; in Árvore they fold. |
| Esc | closes help, then clears a visual anchor; otherwise falls through to the shell. |
| history | the pane entry key includes the tab (`views/vault/nav.svelte.ts` l.234), so every display change, including each `v` press, is an entry. |

### 1.2 Mac (`apple-client/Sources/LumiKit/Projects2/`, `Sources/LumiUI/Projects2/`)

| aspect | today |
|---|---|
| views | header `Issues | Roadmap`; Roadmap is a disabled stub (`P2View.swift:117`). Lista · Quadro · Árvore in the filter bar; `R` toggles a reports overlay. Default **Lista** (`P2ViewModel.swift:145`). |
| switching | `1`–`3`, `4` = "roadmap_soon" toast, `v` cycles, `]v`/`[v`. On the Quadro a digit waits **800 ms** (counts start at `5`, not `7` as E12 says). The shell's `Space P …` is still the **v1 leader tree** (`LeaderTree.swift:45`: `k`, `t`, `v` missing) and `navigateToProject` ignores v2 panes. |
| memory | two stores that disagree: per project (`lumi:display:…`) and per pane leaf (`lumi.p2view.…`); `s g` forces Quadro → Lista without updating either. |
| zones | list/board, panel, filter and capture `TextField`s, pickers, composer, body editor. Header and segmented control are mouse-only. |
| between zones | `Tab` opens / swaps; `Ctrl-w P` toggles (shell). `Ctrl-w h/l` go to a neighbour pane or are swallowed. **`Ctrl-w z` never zooms the panel** (the shell takes every `Ctrl-w`); the legend still shows it. |
| leaks | with the panel focused, `h`/`l`, `H`/`L` (moves the issue!) and `x` act on the board; a list click leaves `panelFocused` true. With the panel open and focus on the list, `Esc` does not close it. |
| leader bug | `Space t c/r` make `Space` an owned prefix on Lista/Quadro, so a missed second key is replayed alone: `Space e` opens the item, `Space n i` runs `n`, `Space P l` swallows `l`; `g h`, `g p` the same. |
| edges | `h`/`l` clamp silently and are consumed; in Lista they do nothing. `n`/`N` are `j`/`k`. |
| Esc | selection → clears the query → shell. |
| history | entries hold note + mode only (`AppState+Nav.swift:23`): views, lens, cursor are not entries; back from a fullscreen issue remounts and likely loses cursor and query. |

### 1.3 TUI (`tui-client/ui/p2_*.go`)

| aspect | today |
|---|---|
| views | `Issues | Roadmap`, Lista/Quadro/Árvore; `R` = reports drawer above the list; Roadmap is real. Default Lista, remembered in `config.yaml` `project_display` (Issues only). |
| switching | `1`–`4` (counts from `5`), `v` cycles, `]v`/`[v` (dead on Roadmap though the legend shows them), `:display`, `Space P …` (overrides the remembered display without saving it). |
| zones | cursor, panel, one modal prompt line (filter, add, edit, `:`). |
| between zones | `Tab` list ↔ panel; `Ctrl-w h/j/k/l` panes only; **`Ctrl-w P/L/H/z` unbound**; panel always right, no narrow fallback (≈19 cols at 40). |
| leaks | keys the panel ignores (`h l v 1–4 /`) go to the list while the panel looks focused; panel `Enter` only expands threads; `q` labelled "nota". `Ctrl-o` while composing navigates away. |
| Roadmap | `gg` moves the Issues cursor, `R` reloads, `t` is not "today", `f`/`s`/`u`/`:` fall through. |
| Esc | selection → query → panel; never leaves (`q` does). |
| history | display and tab changes push (`project2:<path>:<tab>.<display>`); lens/query update the entry; forward is `Space ]` only (Tab = panel). |

### 1.4 What the owner feels (LUMI-140/141) and why

1. **Two tab levels.** "Issues" is a tab whose content is another switcher; Roadmap lives one level up. Nobody can say which key reaches which view.
2. **`v` cycles** ("o app parece morto"): three presses to reach a view, three history entries on the web.
3. **Dead views.** Roadmap and Relatórios are toasts on web and Mac; Backlog/Sprint vanished in v2 (they became lenses nobody sees).
4. **Digits are ambiguous** on the Quadro (count or view), so the first keypress after landing sometimes does nothing visible.
5. **Focus is not where the eye is.** The panel is a second focus owner that `Ctrl-w` ignores; on Mac and TUI keys leak from a focused panel to the board (Mac `H`/`L` even move the issue); header controls take browser focus; `Esc` differs per client (web: help/anchor; Mac: selection, query; TUI: selection, query, panel).
7. **Three clients, three key sets.** Counts start at `5` (Mac, TUI) or digits wait 600/800 ms (web, Mac); Mac's `Space P` is still v1; `Ctrl-w P/L/H/z` are dead on the TUI and `Ctrl-w z` on the Mac; the display is remembered in one place (web), two (Mac) or partly (TUI).
6. **Edges are silent.** `l` at the last column, `h` in Lista: nothing happens, no notice.

## 2. The model: one bar, one body, one panel

A project pane is always the same four strips, top to bottom:

1. **View bar** (not focusable): project name · the six views · counts · actions (Visão geral, Regras, Nota, + Nova). Every control has a key (§5) and an `f` label.
2. **Filter line** (a text field, focus only via `/`): the filter text, the lens chip, the grouping chip, the hit count.
3. **Body**: the current view. Always the home of the keyboard; it always shows a cursor.
4. **Capture line** (a text field, only while `a`/`A` is open).

Plus the **issue panel** (§4), a floating card beside the body.

### 2.1 The six views

| # | view | shows | source | cursor |
|---|---|---|---|---|
| `1` | **Quadro** (default) | one column per flow step (QV §2.1), stacked stages | `issue.list` | issue |
| `2` | **Lista** | rows grouped by status category ("Lista por categoria", headers with counts, foldable) or by `s g` | `issue.list` | issue / group header |
| `3` | **Árvore** | the `parent` hierarchy, rich (type icon in tone, progress ring, depth guides) | `issue.list {tree}` | issue |
| `4` | **Ciclo** | two columns: **Backlog** (rank order) │ **the cycle** (current, else next), capacity bar, burndown strip; create / start / close in its bar | `issue.list` + `cycle.report` | issue (either column) |
| `5` | **Roadmap** | releases, cycles, epics and dated issues on a timeline | `roadmap.read` | bar |
| `6` | **Relatórios** | burndown, velocity, cumulative flow, counts; each chart has a table toggle `t` | `cycle.report`, `project.status` | chart |

- **Shared state, per pane:** filter text, lens, grouping, the **issue under the cursor**, the selection and the open panel survive a view change. Switching keeps the cursor issue selected when it exists in the target view (card → row → node → bar, FLIP on glide ≤ 220 ms; instant under Reduce Motion). In Roadmap an issue without dates falls back to its epic, else the first bar; Relatórios has no issue cursor and restores it on the way out.
- **Remembered** per project and device (as today), default **Quadro** for a project with no stored view; the overview defaults to Lista.
- **Backlog is not a view.** It is the lens `s b` (any view) and the left column of Ciclo, where planning happens (decision D1). `Space P b` opens Ciclo; v1's "Sprint" maps to Ciclo too.
- The filter applies to every view where it means something (Quadro, Lista, Árvore, both Ciclo columns, Roadmap bars); Relatórios ignores it and says so in the filter line ("filtro não se aplica aos relatórios").

### 2.2 Focus zones and movement

| from \ key | `j k h l` | `Tab` / `S-Tab` | `Ctrl-w h/l`, `Ctrl-h/l` | `Ctrl-w j/k` | `/`, `a` | `Esc` |
|---|---|---|---|---|---|---|
| **body** | move inside the view; at an edge: refuse shake + margin notice "primeira coluna" / "última coluna"; **never** change zone | open the panel on the cursor issue (focus moves in); if open, focus moves in | toward the panel when it is docked on that side, else to the neighbour pane | neighbour pane (the bar and filter are not windows) | focus the field | ladder below |
| **panel** | rows (QV §11) | back to the body (the panel stays) | toward the body when it lies on that side, else the neighbour pane beyond it | neighbour pane | `/` focuses the body's filter; `a` is a panel row key | close the panel, focus back on its card |
| **filter / capture** | text | text completion (labels) | ignored (text field) | ignored | text | clear (filter: only if not empty) and back to the body; `Enter` applies and back to the body |

- **Landing rule.** Entering the pane (open, split, `Ctrl-w` arrival, history restore) focuses the **body** with the cursor on the remembered issue, else the first one. Never the filter, never a header button.
- **The bar is not a stop.** Header controls are buttons with `tabindex=-1` (web) / no key-view loop (Mac); keys and `f` reach them. This removes the browser's `Tab` walk through the header, so `Tab` can own body ↔ panel.
- **Esc ladder (body):** picker or help → visual selection → panel (if open, closes it) → nothing. `Esc` never clears the filter from the body and never leaves the project (dead-end rule of SPEC-PARTE2 §2.1 is for the empty backdrop only).
- **The focused zone owns its keys.** A key the panel does not bind is refused there (shake + notice), never passed to the board behind it; `Esc` closes the panel from the body too (ladder). `Space` and `g` prefixes always belong to the shell: a view never makes `Space` an owned prefix, and a missed second key is dropped, not replayed (fixes the Mac leader bug). `Ctrl-o` is text inside the composer.
- **Panel editor (QV §11 amended):** `Esc` in idle Normal mode hands the keyboard back to the panel's body row (unchanged); `Ctrl-w h/j/k/l` now leave the panel spatially (to the board, or a pane), like everywhere else. This removes the one place where `Ctrl-w` meant something else.
- **Ciclo** is one body with two columns: `h`/`l` cross between Backlog and the cycle; `H`/`L` (or `>`/`<`) move the issue across (`cycle.plan`, one changeset, `u`).

### 2.3 Where the issue panel lives

- **One panel per window**, floating, docked right by default (`panel.dock`), following the body's cursor (NAVEGACAO §4.1, unchanged).
- **It makes room in every issue view**, not only the Quadro: wide panes (≥ 1 100 px / 140 cols) inset the body by the panel's width (LUMI-250 generalised); narrower panes overlay; < 640 px (TUI < 100 cols) it is a bottom sheet / bottom region. The focused row or card scrolls into view (`nearest`).
- **Open keys:** `Tab`, `Ctrl-w P`, click with "Abrir no painel" on. `Enter` = the issue full screen in the pane (a history entry); `o` = in a split; in the panel, `Ctrl-w z` = panel full screen (unchanged).
- Roadmap and Relatórios: the panel shows the selected bar's issue/epic/release (Roadmap) or stays closed (Relatórios: `Tab` shows "sem issue aqui").

### 2.4 Filter and grouping

- **One grammar** (SPEC-PROJECTS-V2 §6.1, unchanged), one filter line per pane, shared by the views. `/` focuses it; `n`/`N` move through hits in the body; collapsed groups/columns with hits auto-expand while the filter has text (LUMI-166 rule).
- **Lenses** `s b/c/m/o/n/a` stay; the active lens shows as a chip in the filter line (`× ` removes it; `s a` too).
- **Grouping** `s g` opens a small picker (`categoria · nenhum · projeto · tipo · ciclo · pai`) instead of cycling (same complaint as `v`). It applies to Lista; on the Quadro it is reserved for swimlanes (later wave) and says "agrupar: só na Lista" for now.
- **Saved filter**: the project note's `filter` stays the default; `s s` saves the current filter as the project default (one `note.meta.set`, `vault.manage` not needed, `note.write` is).

### 2.5 Pane history (`Ctrl-o` / `Ctrl-i`)

- **A view change updates the current entry** (its `target.project.tab`, filter and cursor), exactly as Reading ↔ Live updates `mode` (NAVEGACAO §1.1); it is no longer a push (decision D2). Flicking through views never fills the history.
- **Entries that stay pushes:** opening the project, the overview (`Space P v`, Visão geral), a fullscreen issue (`Enter`), a different project, a note opened from a card link.
- **Restoring** a project entry restores view, lens, filter, grouping and the cursor issue; the panel is never restored (it is an overlay).
- `Ctrl-o` after `Enter` on a card returns to the board with that card focused; `Ctrl-o` again leaves the project to where you came from. The web's sentinel and Mac's `⌘[` follow the same entries.

### 2.6 Ciclo header: the sprint ruler (owner-approved concept, 2026-12-11)

The owner approved the lab prototype (`lab/projetos/ruler.js`, with the picker and count handling in `lab/projetos/main.js`) as the Ciclo view's header: "do it like this, only more robust, beautiful and reactive when implemented". The prototype is the reference for layout and feel. This section is the contract the clients build to. It amends SPEC-PROJECTS-V2 §3.3 / §6.1 when N3 lands.

**Shape: one row, full width, ≈ 34 px tall.**
- **Five labelled cycles** centred on the **viewed** cycle (two neighbours each side; at the ends of the list the window clamps, so the viewed cycle moves off centre instead of showing empty slots). Together they take ≈ 40 % of the width. Each label is the cycle's name on a 2 px underline in its state tone (dashed for planned). The viewed label gets the accent wash and a hairline accent ring. The **active** cycle carries a small `primary` dot before its name.
- **Every other cycle is a tick** in time order, compressed into the remaining width on each side. Tick height = **done points** relative to the book's largest cycle (planned cycles: planned points, drawn as an outline). A floor keeps empty cycles visible.
- **Tone by state** (tone names only, SPEC-CORES-TIPOS): closed `muted`, active `primary` (a slightly wider tick), planned `muted` outline at low contrast. A closed cycle that delivered **under 80 % of its plan** takes `warning`. A text equivalent goes into each tick's accessible name ("S84, encerrado, 14 de 20 pontos, abaixo do plano").
- At the row's end a quiet button **"todos os ciclos (N)"** opens the picker (`c`).
- No cycle notes in the book: no ruler (Ciclo shows its empty state, SPEC-PROJECTS-V2 §3.3: "a book with no cycle notes has no cycle UI").

**Keyboard (body focus, Ciclo view).**

| keys | action |
|---|---|
| `[c` / `]c` | previous / next cycle (±1; a count multiplies: `3]c`) |
| `[C` / `]C` | 6 cycles back / forward (about one quarter at two-week cycles), clamped at the ends |
| `g a` | the active cycle (from Ciclo; from the other project views it opens Ciclo on the active cycle) |
| `c` | the **cycle picker** |
| count + `c` (`42c`) | jump to cycle number 42 (the cycle whose name ends in that number, else the 42nd by start date); an unknown number refuses with a notice "S42 não existe (S1–S120)" |
| `:ciclo 42`, `:ciclo S42`, `:ciclo ativo` | the same from lumi's command line (recommended primary path, see the digit trade-off below) |

Moving the viewed cycle keeps the body's two columns (Backlog │ the cycle). The cycle column and its capacity/burndown strip re-render for the new cycle. The cursor stays in its column on the same row index, clamped. A move updates the current history entry (decision D2): it is not a push.

**The cycle picker (`c`, the button).** A sheet over the view (a bottom sheet on narrow screens), keyboard first:
- Rows top to bottom: the **active** cycle, then **planned** cycles ascending, then **closed** cycles descending, **grouped by quarter** ("2026 T4 · 6 ciclos"). Groups fold, and the most recent quarter starts open.
- Each row shows the name, the goal (one line, ellipsis), the dates `07 dez → 18 dez`, and a **mini progress bar** (done / planned points, `warning` under 80 % on closed cycles; planned cycles show capacity as an outline).
- **Fuzzy search** on name, goal and dates (month names in pt and en, year, `s42`, `sync`, `mar 2025`), accent- and case-insensitive. While a query is typed every group is open, and matches are highlighted.
- Keys: typing filters; `j`/`k` or `↓`/`↑` move; `h`/`l` fold / unfold a quarter; `Enter` views that cycle; `Esc` clears the query, then closes. The opening cursor is on the viewed cycle.
- Scale: the list is virtualised (rows are fixed height), so 200+ cycles open in one frame.

**Mouse.**
- **Hover** a tick or label: a small card under it with the name and state, dates, goal, and `done/planned pts entregues` (planned: `planejado: N pts`). The hover snaps to the nearest cycle by x, so thin ticks are easy to hit. The card never covers the ruler row.
- **Click**: view that cycle.
- **Drag to scrub**: press and move along the track. The viewed cycle follows the pointer, and **the body follows live** (coalesced to one update per frame; the cycle column swaps without its enter animation while scrubbing). Release keeps the last cycle. `Esc` during a drag returns to the cycle viewed before it started. A scrub is one history update, not one per cycle passed.
- Touch: the same gestures (long-press shows the card).

**Motion (DESIGN-LANGUAGE §6).** When the viewed cycle changes, the window **glides** (the `glide` spring) to its new centre: tick and label positions are a continuous function of a fractional centre (the prototype's `centre(n, c)` integrates slot widths), so labels slide and grow out of ticks instead of popping. Successive key presses retarget the same spring: nothing queues, and input is never blocked. The body's cycle column crossfades (≤ 120 ms). **Reduce Motion** (system or app): positions jump, with no crossfade.

**Robustness (the "more robust, beautiful and reactive" part).**
- **Scale: 200+ cycles.** Layout is O(N) per frame with no DOM/view churn: the ticks are one canvas/`Canvas`-style drawing (or one absolutely positioned layer that is only re-positioned). Labels are five reused elements. Hit-testing is a binary search over the tick x positions. Budget: a glide frame ≤ 2 ms on 300 cycles (PERF-BUDGETS idle/interaction rows). When N is so large that ticks would be closer than 2 px, adjacent ticks merge into one (height = the max of the merged cycles, tone = the worst state); the hover card then lists the range.
- **Reactive:** the ruler reads the same cycle index the body uses. A cycle created, started or closed (`C`/`S`/`X`, a peer, the feed) updates ticks and tones in place. A changed `est` or `closed_at` re-heights only the affected tick. Ordering is by `start`, then name; cycles without `start` sort last and render as dotted ticks.
- **Sizes:** below ≈ 520 px of width, three labels instead of five; below ≈ 360 px, the ruler becomes a compact "‹ S91 · ativo ›" stepper that keeps the same keys. TUI: one line of block characters (`▁▂▃▅▇`) with the five labels, the same keys, and no scrubbing.
- **Accessibility:** the ruler is one `slider`-like control (`aria-valuetext` = "S91, ativo, 7 de 21 pontos"). Arrow keys work while it holds focus. Hint mode `f` labels the five visible cycles and the picker button.

**The digit trade-off (decided D4 (a)).** Views own `1`–`6` immediately in every project view (exception E12: a count starts with `7`–`9`). `42c` therefore cannot be typed directly: `4` switches to Ciclo at once. The prototype resolved it by making digits in Ciclo wait ≈ 700 ms for a `c` before switching views, which brings back the very delay this proposal removes from the Quadro (§1, "dígitos que esperam 600 ms"). Options:
- (a) **recommended:** keep view digits immediate everywhere. Jump to a cycle by number with `:ciclo 42` or `g` + digits + `Enter` (`g42⏎`: after `g`, digits never pick a view; `Esc` cancels). Counts that start with `7`–`9` still work with `c` (`91c`), as for any count.
- (b) in Ciclo only, digits wait ≈ 700 ms for `c` (`42c`, the prototype), so view digits are delayed in that one view.
- (c) in Ciclo only, digits are always a count (`4c`), and the views are reached with `v` / `]v` from there.

## 3. Wireframes

Wide (≥ 1 100 px, panel open, docked right, Quadro):

```
┌ ‹ › lumi-web ─ 1 Quadro  2 Lista  3 Árvore  4 Ciclo  5 Roadmap  6 Relatórios ── 42 abertas · ciclo S50 ─ Visão geral  + Nova ┐
│ / type:bug #sync                                        [lente: ciclo atual ×]  [agrupar: categoria]   7 resultados      │
├───────────────────────────────────────────────────────────────────────────┬──────────────────────────────────────────────┤
│ A fazer 3        Fazendo 2         Revisão 1         Feito 1              │ ◆ LUMI-41  [Fazendo]  S3 Escopo de conta     │
│ ┌──────────┐    ┏━━━━━━━━━━━┓      ┌──────────┐      ┌──────────┐         │ ▰▰▱ 1/3 · 1 fazendo                          │
│ │LUMI-42   │    ┃LUMI-41    ┃◀cur  │LUMI-38   │      │LUMI-30   │         │ status Fazendo  tipo feature  p1  @vinizap +2 │
│ │Cache ícon│    ┃Escopo cont┃      └──────────┘      └──────────┘         │ ───────────────────────────────────────────  │
│ └──────────┘    ┗━━━━━━━━━━━┛                                             │ (corpo da nota, editor vivo)                 │
│ ┌──────────┐    ┌──────────┐                                              │ ● moveu para Fazendo · há 2 h                │
│ │LUMI-44   │    │LUMI-45   │                                              │ ○ @ana · comentar…                           │
├───────────────────────────────────────────────────────────────────────────┴──────────────────────────────────────────────┤
│ Quadro · hjkl mover  H/L fluxo  Tab painel  Enter abrir  / filtro  1–6 visões  v visões  ? teclas                         │
└──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────┘
```

Wide, Ciclo (no panel):

```
┌ lumi-web ─ 1 Quadro 2 Lista 3 Árvore [4 Ciclo] 5 Roadmap 6 Relatórios ─ S50 · dia 3 de 10 ─ Novo ciclo  Iniciar  Fechar ┐
│ / #sync                                                                                       12 resultados         │
├───────────────────────────────────────────────┬────────────────────────────────────────────────────────────────────────┤
│ Backlog  (rank)                       Σ 21    │ S50 · meta "sync estável"     capacidade ▰▰▰▰▰▰▱▱ 16/20             │
│ ▸ LUMI-50  Sessões offline          5         │ ◐ LUMI-41  Escopo de conta            5                               │
│   LUMI-51  Ícones por tipo          2         │ ○ LUMI-42  Cache de ícones            3                               │
│   LUMI-52  Prévia de ciclo          3         │ burndown ▁▂▃▄▅▅▆  ideal ╲                                              │
├───────────────────────────────────────────────┴────────────────────────────────────────────────────────────────────────┤
│ Ciclo · h/l colunas  L/> planejar  H/< devolver  V selecionar  C novo  S iniciar  X fechar  u desfazer                 │
```

Narrow (< 640 px; TUI < 100 cols), Lista with the panel as a bottom sheet:

```
┌ lumi-web          ▾ Quadro ┐   ← the six views collapse into one menu chip (v, 1–6 still work)
│ / #sync        7 · cat ▾   │
├────────────────────────────┤
│ Fazendo 2                  │
│ ▸◐ LUMI-41 Escopo de conta │
│  ◐ LUMI-45 Ícones          │
│ A fazer 3                  │
├────────────────────────────┤   ← sheet: 60 % height, drag or Tab to focus
│ ◆ LUMI-41  Fazendo  p1     │
│ ▰▰▱ 1/3   (corpo…)         │
└ Tab painel · Esc fechar ───┘
```

## 4. Keymap delta against SPEC-KEYMAP (contexts `projects2`, `panel`)

| keys | context | before | after |
|---|---|---|---|
| `1` … `6` | Pj2 | `1`–`4` list/board/tree/roadmap, aliases "for one release"; Quadro waits 600 ms | **permanent**: Quadro, Lista, Árvore, Ciclo, Roadmap, Relatórios, immediate in every view (counts start with `7`–`9`, E12 extended to Pj2) |
| `v` | Pj2 | `project.display` next (cycles) | `project.views` opens the view picker (six rows with their digit; `j/k Enter`, the digit, `Esc`) |
| `]v` / `[v` | Pj2 | step the four | step the six (wrap) |
| `Space P k/l/t/c/r/g` | global | `k/l/t/r` (+ `b` = Lista+backlog) | `k` Quadro, `l` Lista, `t` Árvore, **`c` Ciclo**, `r` Roadmap, **`g` Relatórios**; `b` = Ciclo (planning); `o` prefix = vsplit, unchanged |
| `R` | Pj2 | reports drawer (stub) | alias of `6` for one release, then free |
| `<Tab>` | Pj2 | panel toggle/focus (not Roadmap) | unchanged, in **all six** views (Relatórios: notice) |
| `<S-Tab>` | Pj2, Pn | unbound | same as `Tab` (reverse direction of the same two-zone loop) |
| `<C-w> h/l`, `<C-h>/<C-l>` | Pj2, Pn | neighbour pane; in the panel editor "back to body row" | **spatial over the panel**: body ↔ panel on the docked side, then panes (D3) |
| `h` / `l` | Pj2 list | nothing | fold / unfold the group under the cursor (as Árvore) |
| `h` / `l` at an edge | Pj2 board, list, ciclo | silent | refuse shake + margin notice |
| `H L` / `>` `<` | Pj2 ciclo | — | move the issue into / out of the cycle (`cycle.plan`) |
| `C` / `S` / `X` | Pj2 ciclo | `C` = comment | in Ciclo only: `C` new cycle, `S` start, `X` close (carry prompt); `C` stays comment elsewhere (exception E19) |
| `[c` / `]c` | Pj2 | — | previous / next cycle on the sprint ruler (§2.6), a count multiplies; outside Ciclo they open Ciclo on that cycle |
| `[C` / `]C` | Pj2 | — | 6 cycles back / forward, clamped (outside Ciclo: opens it) |
| `g a` | Pj2 | — | the active cycle (opens Ciclo on it) |
| `c` | Pj2 ciclo | `issue.cycle` (set the issue's cycle) | `cycle.pick`: the cycle picker (quarters, fuzzy search, mini progress). In Ciclo an issue's cycle changes with `H L` / `>` `<` (`cycle.plan`), so `c` is free there (E19 extended); `c` stays `issue.cycle` in the other views |
| count + `c` | Pj2 ciclo | — | jump to cycle N (`91c`); counts starting with `1`–`6` do not apply (D4 (a): view digits stay immediate) |
| `g` + digits + `Enter` | Pj2 | — | jump to cycle N from any project view (opens Ciclo); D4 (a) |
| `:ciclo <n>` / `:ciclo ativo` | lumi command line | `:ciclo` (open Ciclo) | with an argument: view that cycle |
| `s g` | Pj2 | grouping cycles | grouping picker |
| `s s` | Pj2 | — | save the filter as the project default |
| `t` | Pj2 reports | — | chart ↔ table |
| `Esc` | Pj2 | help / anchor, then the shell | the ladder of §2.2; never leaves the project |
| `g p` | BR/BE (project board) | open `project.md` | unchanged |

New command ids: `project.views`, `project.filter.save`, `cycle.new`, `cycle.start`, `cycle.close`, `project.chart.table` (exists in v1), and for the sprint ruler (§2.6) `cycle.prev`, `cycle.next`, `cycle.back6`, `cycle.forward6`, `cycle.active`, `cycle.pick`, `cycle.goto` (`{n}`). New exception **E19**: in the Ciclo view `C`/`S`/`X` are cycle verbs and `c` is the cycle picker (the view has its own selection-level verbs; comments are `Space c` or the panel). Every row ships in `bindings.json` + `keymap.cases.json` with `change: "PNAV"`, `changes_for` = all three clients.

## 5. Header actions and their keys

| control | key | note |
|---|---|---|
| view tabs | `1`–`6`, `v` | `f` labels on each tab |
| Visão geral | `Space P v` | push entry |
| Regras | `Space ;` `regras` | palette entry |
| Nota (source) | `Space v s` / mode switch | as any note view |
| Adotar nota | `Space ;` `adotar` | |
| + Nova | `a` / `A` | capture line |
| Ciclo: Novo / Iniciar / Fechar | `C` / `S` / `X` (Ciclo only) | dialogs keep Tab between fields |

## 6. What it does not change

Data, ops, the filter grammar, the panel's contents and rows (QV §11), the flow moves (`H L J K`, `m`, `x`), the v1 `project` context for model-1 books (removed at P4 as planned), note boards (BR/BE).

## 7. Decisions for the owner

D1, D2, D3 and D4: **decided (a)** by the owner on 2026-12-11.

| # | question | options | recommended |
|---|---|---|---|
| **D1** | Is Backlog a view? | (a) no: lens `s b` everywhere + the left column of Ciclo, six views; (b) a seventh view `Backlog` (Lista with the lens) | **(a)**: one planning place, digits stay 1–6, no duplicate list |
| **D2** | Is a view change a history entry? | (a) it updates the current entry (like Reading ↔ Live); (b) it pushes (NAVEGACAO §1.1 today) | **(a)**: `Ctrl-o` leaves the project instead of replaying tab clicks; fullscreen issue and overview stay pushes |
| **D3** | Does `Ctrl-w h/l` reach the panel? | (a) yes, the panel is a window on its docked side, and the panel editor's `Ctrl-w` leaves spatially; (b) only `Tab` reaches it | **(a)**: one vim habit for every "window"; `Tab` still works |
| **D4** | Jumping to a cycle by number on the sprint ruler (§2.6) when `1`–`6` are view keys | (a) view digits stay immediate; `:ciclo 42` and `g42⏎` jump, `c` with counts from `7`; (b) in Ciclo digits wait ≈ 700 ms for `c` (the prototype); (c) in Ciclo digits are always a count | **(a)**: no delayed keys anywhere, which is the point of N1; the command line and `g` cover the rare numeric jump, and the ruler, `[c`/`]c`, `g a` and the picker cover the common moves |

Adopted defaults (not surfaced): the sprint ruler of §2.6 (owner-approved concept), Quadro default, `v` picker, permanent `1`–`6`, Relatórios as a view (not a drawer), grouping picker, panel insets every issue view when wide.

## 8. Migration and waves

| wave | what | web | Mac | TUI |
|---|---|---|---|---|
| **N0 spec** (S) | amend SPEC-PROJECTS-V2 §6/6.1, NAVEGACAO §1.1/§2/§4, QV §11, KEYMAP §4.9/4.10/§5 (E12 to Pj2, E19), `bindings.json` + cases; DESIGN-LANGUAGE rows (view morph, edge refuse) | — | — | — |
| **N1 switcher + focus** (M each) | one bar of six (Ciclo/Roadmap/Relatórios behind "em breve" bodies, not toasts, until N2/N3), Quadro default, `v` picker, immediate digits, landing rule, Esc ladder, edge notices, header not focusable, view change updates the entry | M | M | S |
| **N2 panel as window** (S–M) | `Ctrl-w h/l` spatial over the panel, `S-Tab`, inset in Lista/Árvore, panel editor `Ctrl-w` change | S | M | S |
| **N3 Ciclo + Relatórios** (L) | Ciclo view with the sprint ruler and cycle picker (§2.6; needs `cycle.report`, brief projects-ux W0/W1), reports as a view; port v1 charts to v2 data | L | L (needs LUMI-125 planners) | M |
| **N4 Roadmap v2** (M) | real Roadmap over `roadmap.read` with the shared cursor | M | M | S (exists) |
| **N5 polish** | grouping picker, `s s`, Lista fold with `h/l`, narrow menu chip, one-release notices for `v`, `R`, `]v` | S | S | S |

- **Transition:** for one release `v` shows the picker with a once-per-device notice "v agora abre as visões; 1–6 vão direto"; `R` jumps to Relatórios with a notice; stored displays `list|board|tree|roadmap` keep their meaning, old web hashes `view=issues|list|board|tree|roadmap` still parse.
- **Order:** N0 → N1 on all three in parallel → N2 → N3/N4 after the projects-ux W1 vectors land. N1+N2 fix LUMI-140; N1+N3+N4 close LUMI-141.
- **Gates:** keymap vectors per client; a keyboard-only audit per view (visible cursor on load, no focus loss, `f` covers every control, `?` and the legend list the view's keys); goldens on the TUI; Reduce Motion off-path tests; `shell.js` unchanged (all views lazy).
