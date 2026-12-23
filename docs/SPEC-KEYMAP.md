# Keymap contract (SPEC-KEYMAP)

Status: **normative**, 2026-11-26 (Phase 3, WP 1.2 spec part). Applies to web, Apple (macOS first), the TUI and the desktop app for Linux and Windows (§4.17). It replaces the scattered key lists of SPEC-PARTE2 §2–§6 as the single allocation table: SPEC-PARTE2 keeps the behaviour of each surface and points here for keys.

Inputs: `docs/phase3/PHASE3-PROPOSAL.md` Q7 (accepted: Space leader with `Space Space` = palette, `f` = hint mode everywhere, `Ctrl-f` page down, board `x` = toggle plus `gt` everywhere, `ga{motion}` = AI operator, TUI accounts `ga` → `gb`, canvas `dd`/`x`, `hjkl` spatial focus with a selection, first-run profile, one-release transition) and C17 (`gs`, `gw`, `gc`, board `m*`); research `02-ux-vim-psychology.md` §2.2, §3.A–E.

Machine-readable copies in `lumi-spec`:
- `spec/vectors/keymap/bindings.json`: this table as data. The `?` help, the legend, the which-key popup and the palette "teclas" column are generated from it on every client (WP 1.2 DoD).
- `spec/vectors/keymap/keymap.cases.json`: conformance cases `context + key sequence → expected command`.
- `spec/vectors/vim/vim.cases.json`: what the vim engines do to a buffer (§8).

**Rule.** A PR that changes a key changes `bindings.json`, `keymap.cases.json` and this file together; CI on every client fails until each passes. A key means the same thing in every context where it exists, or it is listed in §5 as a deliberate exception.

---

## 1. Notation

- Keys are written in Vim notation: a single character is itself (`j`, `G`, `:`), named keys are `<Space> <CR> <Esc> <Tab> <S-Tab> <BS> <Del> <Up> <Down> <Left> <Right> <PageUp> <PageDown> <Home> <End>`, modifiers are `C-` (Ctrl), `S-` (Shift), `A-` (Alt/Option) and `D-` (⌘): `<C-w>`, `<C-D-1>`, `<D-k>`.
- A sequence is a list of keys: `g b`, `Space Space`, `<C-w> v`.
- `<wait:N>` in a case means N ms pass with no key (timing behaviour).
- `<leader>` is `Space` (§3). Tables write the expanded `Space`.
- In tables, the TUI's `ctrl+w` style and the web's `KeyboardEvent.key` both map to this notation; each client's runner converts.

## 2. Contexts

| id | short | surface |
|---|---|---|
| `reader` | R | a markdown note in Reading, and the empty book home |
| `preview` | P | the split preview with keyboard focus |
| `explorer` | X | the floating explorer at the files level |
| ~~`books`~~ | ~~Bk~~ | removed 2026-12-10 (LUMI-144): the book switcher dropdown is gone, books are switched on Início (`home`); its cases left the vectors |
| `editor.normal` / `editor.visual` | N / V | the vim editor (Source, Live); only **lumi-owned** keys are listed here, the rest is the vim engine (§8) |
| `editor.insert` | I | the text editor while it takes text: Insert mode, or a modeless editor. Only chords can have a row here; every other key is text (desktop, §4.17) |
| `board.read` / `board.edit` | BR / BE | a Kanban note in Reading / Edit |
| `canvas.read` / `canvas.edit` | CR / CE | a canvas in Reading / Edit |
| `home` | Hm | Início, the launch view (SPEC-PARTE2 §2.1) |
| `project` | Pj | the project note view (`project.md` in Reading, SPEC-PROJECTS §4.0); `state.tab` = `home` \| `backlog` \| `sprint` \| `roadmap` \| `issues` \| `reports` (web, Apple, TUI) |
| `projects2` | Pj2 | the v2 project view (SPEC-PROJECTS-V2 §6, [`SPEC-NAVEGACAO-PROJETOS.md`](./SPEC-NAVEGACAO-PROJETOS.md)); `state.tab` = `board` \| `list` \| `tree` \| `cycle` \| `roadmap` \| `reports` (web, Apple, TUI) |
| `calendar` | Cal | the Calendário / Agenda pane (month, week, day, agenda list; owner 2026-12-03 calendar redesign; web, Apple, TUI) |
| `admin.list` / `admin.detail` / `admin.audit` | AdL / AdD / AdA | the admin panel (`web-client/admin`, SPEC-ADMIN §6): a list page, a detail page, the audit log. Admin client only (`clients: ["admin"]`) |
| `books.overview` | BkO | the full-screen "Livros e servidores" list (SPEC-LIVROS-SERVIDORES §7; web and Apple, the TUI later); `j/k`, `Enter`, `Esc` mean cursor, open and back (as the removed `books` context did); `p` and, on Apple since L2 (2026-12-06), `m`/`.` (the per-book menu) are the keys added so far. Inside the open menu `j/k`, `Enter` and each entry's own letter act (`o` open, `u` link, `p` people, `r` rename, `s` switch server, `x` unlink/remove with an inline confirm: `Enter`/`y` confirms, anything else cancels); `Esc` backs out one level (confirm, menu, screen). `s` (servers), the direct `u`/`x` keys and the `gs` landing come later |
| `settings` | Se | the settings screen (SPEC-SETTINGS §7; all clients, wave S2); `state.stepper` = the inline number stepper is open |
| `reading` | Rd | a reading mode is open (assisted reading, SPEC-LEITURA §6; all clients, wave R0); the leader is suspended there (E13) |
| `panel` | Pn | the floating issue/card panel while it has keyboard focus (SPEC-NAVEGACAO §4; all clients) |
| `comments` | Cm | the conversation sheet of a note while it has keyboard focus, in the panel or a whole note (SPEC-QUADRO-VIVO §10.5; all clients); `state.composer` = the composer has focus |
| `folderstyle` | Fs | the folder style picker opened with `s` on an explorer folder (SPEC-CORES-TIPOS §7; keys `h l j k Enter Esc x i`; amended by SPEC-CORES-TIPOS §12 A6; all clients) |
| `hover` | H | the hover card |
| `palette` | Pal | the command palette |
| `picker` | Pk | a list picker over a view (the view, cycle and grouping pickers of SPEC-NAVEGACAO-PROJETOS, and the account switcher, §4.15; `state.query`, `state.row: group` \| `account`) |
| `ai.proposal` | AI | an AI proposal streaming or waiting for accept (wave 3) |

A case may add a `state` (`display` = `list` \| `board` \| `tree` in the Issues view, `panel: true` while the floating panel is open, `jumps: true` while the vim jumplist has an older/newer entry in the buffer, `selection: true|false` on canvas, `whichkey: false` when the popup is turned off, `table: true` inside a GFM table, `task: true` with the cursor on a task line or a task marker focused, `tab` in the project view, `book: true` in a book's page of the settings screen (§4.7), `project: true` on a project board: a project's backlog or sprint, `dock` = `left` \| `right` \| `bottom` where the open issue panel is docked, bottom being the narrow-screen sheet: SPEC-NAVEGACAO-PROJETOS §3.2).

## 3. Leader, which-key, chords

- **Leader = `Space` in every context** (Q7). `Space Space` opens the palette everywhere, so the palette is always one hesitation away; ⌘K (web, Mac) stays the single-chord path. In `editor.normal`/`editor.visual` the leader is handled before the vim engine; a vimrc `let mapleader` still wins.
- **`:` belongs to vim only** (owner decision, 2026-12-01). lumi's own command line is `Space ;` in every context, the editor included; outside the editor `:` is unbound, inside it is vim's ex line (which keeps lumi's ex aliases: `:explore`, `:zen`, `:vsplit`, `:settings`, and `:lumi` opens the command line). Until the Space leader lands, clients reach `Space ;` through the palette (a leading `;` turns it into the command line), the split preview's Space-then-`;` pair, and the editor's `<Space>;` / `<leader>;` maps (a Space followed by any other key, or the map timeout, still moves right).
- **Transition (one release):** a lone `Space` that gets no second key within 1000 ms still opens the palette, with the notice *"Space Space abre comandos"* (for `Space` only, this overrides the popup's no-timeout rule below); the old `\` leader keeps working as a second leader unless a vimrc sets one. Both go away in the following release.
- **Which-key popup:** after a prefix (`Space`, `g`, `z`, `<C-w>`, `[`, `]`, `ga`, canvas `a`, `d` where it is a prefix), if no key arrives within **400 ms**, a grouped popup shows the continuations: at most 4 groups of at most 8 items, every item clickable, generated from `bindings.json`. Experts typing within 400 ms never see it.
- **Chord timeout:** while the popup is open the chord never times out; `Esc` closes the popup and drops the prefix. With the popup turned off (setting "Mostrar teclas pendentes": desligado) a prefix expires after **800 ms**.
- **Unknown second key** (amended 2026-12-22): it does nothing. The sequence is dropped, count included, and the key is used up: `g j` does not move, `d x` on a board neither deletes nor advances, `g 4 j` goes nowhere. The next key starts afresh. The same holds after the leader. It used to run alone outside the leader; the clients that still do that are in `changes_for` of the `CHORD` cases, or gate `km.projects2.g4j` and `.g_3cCR3e_`. In the editor a sequence that lumi does not know goes to vim whole (`g` `j` is vim's).
- **A key with no row in the panel does nothing** (2026-12-22): it moves nothing and never reaches the board or the page behind. The board's own keys (`h l H L v`, `1`-`6`, `[c`, `]c`, `g a`) are refused instead, with the shake and the notice (§4.11), because a person who presses them expected the board.
- **Held keys** (2026-12-22, every client). The automatic repeat of a held key runs **only the commands of `held.repeats` in `bindings.json`**: they move the cursor or the view and change nothing. It is an allow list. A command that is not there does not repeat, and neither does one added later, until somebody writes it there.
  - A repeat never begins a sequence and never adds to a count. It completes a sequence only when what the sequence runs is on the list (`] c`, `g g`). So a held `d` never becomes `d d`. What was unfinished stays as it was.
  - A repeat that may not run is used up in silence. A held `Enter` or `Space` never presses a button, confirms a question or sends a comment, and a key held while the place changes does nothing in the new one.
  - **Inside vim** motions, `x`, `X` and Insert mode repeat. A repeat never completes an operator (`d d`, `g U U`) and never runs `p`, `P`, `.`, `u`, `<C-r>` or a macro. In a text field every key repeats as usual.
  - **Who breaks it today** (`change: HELD`, `held.changes_for`): web, Apple, TUI and the admin panel. The web and the panel look at the repeat only in a few places (the palette, a password form), and the Mac's shell and vim never do; its boards ignore every repeat, motions included, which is allowed. A terminal reports a repeat only with the extended keyboard protocol; where it cannot, the TUI keeps the behaviour and asks before it deletes a file.
- **Counts:** digits before a command (`5j`, `2L`, `3l`); `0` alone is not a count; counts cap at 9999. Counts now apply on boards and canvases too (items grammar).

### 3.1 Leader tree (defaults, user-overridable)

| keys | command | notes |
|---|---|---|
| `Space Space` | palette | |
| `Space e` | explorer | (exists as `<leader>e`) |
| `Space ;` | lumi's command line | `:` is vim only (owner 2026-12-01) |
| `Space z` | zen mode toggle | DESIGN-LANGUAGE §9 |
| `Space u` | switch account (`accounts.switch`): the account switcher, cursor on the previously used account | §4.15, LUMI-363; a one-letter leaf, with the palette rule of §4.15 |
| `Space b` | settings of the open book (`books.settings`) | §4.16, LUMI-362; a one-letter leaf, same palette rule |
| `Space f f` / `f g` / `f b` / `f t` | find note / grep / book / tag | palette scopes |
| `Space n n` / `n c` / `n k` / `n s` / `n d` / `n t` | new note / canvas / board / sprint / daily / from a template | sprint in wave 2; `n d` = `daily.open` today (SPEC-DATES §3.3), same as `Space d h`; `n t` = **Nova nota a partir de modelo** (`template.new`: picker with preview + name; `note.create {path, template}`, the folder rule names the file; SPEC-TEMPLATES §6.2, 2026-12-03) |
| `Space n p` / `n m` / `n e` / `n i` | new project / milestone / epic / issue | SPEC-PROJECTS §4 (owner 2026-12-03); `n s` (new sprint) lands with them. Each opens a small create prompt (Enter confirms, Tab between fields) |
| `Space P p` / `P b` / `P l` / `P s` / `P r` / `P i` / `P g` | **v1 books** (`projects_model: 1`; v2 books: `Space P p k l t c r g b v` + `o`, SPEC-NAVEGACAO-PROJETOS §2, §4.11) open the book's project note at Projeto / Backlog / Planejar sprint (backlog plan mode) / Sprint / Roadmap / Issues / Relatórios **in the current pane** (several projects: a quick picker) | SPEC-PROJECTS §4.0 (projects v2, owner 2026-12-03: navigation, no sheet). Capital `P` because `Space p` is the split preview; also `:projeto`, `:backlog`, `:sprint`, `:roadmap`, `:issues`, `:relatorios` and the palette |
| `Space P o` + `p`/`b`/`s`/`r`/`i`/`g` | the same view in a vsplit | projects v2 |
| `Space d a` / `d c` / `d h` | Agenda / Calendário / today's daily note (`daily.today`) | SPEC-DATES, owner 2026-12-02; also `:agenda`, `:calendario`, `:hoje` and the palette. `Space a` stays AI |
| `Space g h` | Início (`home.open`) | owner 2026-12-03 (SPEC-PARTE2 §2.1); also `:inicio` and palette "Início". `Space g` is a leader group ("ir para") |
| `Space t c` / `t r` | cancel the task under the caret / edit its recurrence | `task.cancel` / `task.recurrence.edit` (amended by SPEC-QUADRO-VIVO §9.2, §12; also on `N`, `R`, `BR`, `Pj2`, `Pn` where a task is focused) |
| `Space t t` / `t l` / `t n` | toggle task / list open tasks of the book / the task under the caret becomes a note | `t n` = **Transformar tarefa em nota** (`task.promote`, editor NORMAL; SPEC-TEMPLATES §4.5, §6.2) |
| `Space i t` | insert a template at the caret | **Inserir modelo** (`template.insert`, editor NORMAL, one undo step; SPEC-TEMPLATES §4.3, §6.2). `Space i` is a leader group ("inserir") |
| `Space \|` … | table: rows, columns, alignment, sort, format | only while the cursor is inside a GFM table (§4.2); owner 2026-12-01 |
| `Space y h` / `y b` | copy a markdown link to the caret's heading / block (`[Título](<nota.md#Título>)`, `[Nota](<nota.md#^id>)`; lumi never writes wikilinks, owner 2026-12-08) | editor NORMAL, web and Mac; SPEC-PARTE2 §14; owner 2026-12-01 |
| `Space w …` | aliases of `<C-w> …` | |
| `Space a a` / `a s` / `a d` / `a c` / `a k` / `a r` | AI: ask / summarize / document / canvas from selection / cards from selection / review | wave 3; hidden when AI is off. Mac (R2, 2026-12-03): `a a` (`ai.ask`), `a s` (`ai.summarize`: the panel asked for a summary of the note), `a k` (`ai.cards`: the selection, else the caret's paragraph, becomes task lines after it, one undo step); Mac (2026-12-03): `a d` (`ai.document`: the selection, else the whole note, reorganised as a structured document, shown as a `ga` proposal to accept), `a c` (`ai.canvas`: the selection, else the caret's paragraph, else the note in the reader, becomes a new `<nota> (mapa).canvas` beside the note through `canvas.create`, opened in a vsplit), `a r` (`ai.review`: the panel asked for a review, read tools only; the note is not changed) |
| `Space s` | sync and share (opens `gs`) | |
| `Space l` | link helper | exists |
| `Space p` | split preview | exists |
| `Space v r` | ler com foco: opens the reading mode (`reading.enter`, last mode) | `reader`, `preview`, `editor.normal`; SPEC-LEITURA §6; `v` is the "ver" group shared with SPEC-SLIDES `Space v f`; also `:ler`, `:read` and the palette. Inside the mode `1` to `4` pick Foco, RSVP, Voz, Ritmo |
| `Space v p` | ver propriedades (`issue.props.toggle`): open / close the properties grid in place of the quiet line, one meaning in every context (amended 2026-12-11, `change: NOTA`; it used to fold in the panel and hide the rail in panes) | `panel`, `reader`, `editor.normal` on a note with properties (web, Apple, TUI); SPEC-QUADRO-VIVO §11.1, SPEC-PROPRIEDADES §7 |
| `Space v c` | ver conversas (`comment.sheet.toggle`): open / close the conversation sheet | `panel`, `reader`, `preview`, `editor.normal`, `comments` (all clients, `change: NOTA`); SPEC-QUADRO-VIVO §10.5 |
| `Space ?` | searchable keymap | |
| `Space [` / `Space ]` | back / forward in the pane's history (`nav.back`, `nav.forward`) | SPEC-NAVEGACAO §1; the TUI's forward key (a terminal sends `Tab` for `Ctrl-i`) |
| `Space h` / `Space H` | hint mode / hint mode opening in a split (`hints.start`) | **editor Normal/Visual only**, where `f`/`F` are vim's; SPEC-NAVEGACAO §3.1. Elsewhere `f`/`F` |
| `Space w N` / `Space w T` | new window / open this note in a new window | aliases of `<C-w> N` / `<C-w> T`; web (new tab) and Mac; SPEC-NAVEGACAO §5 |

AI entries never show when AI is unconfigured (no upsell, no disabled items); `ga`, `gA` and `Space a` then show the legend line *"IA não configurada · :settings ia"* once per session and do nothing else.

## 4. Allocation table

Status column: **QV** (SPEC-QUADRO-VIVO §12) and **CT** (SPEC-CORES-TIPOS §12 A6) are the markers of those packages, like **HOME3**; **Q7** = the keyboard package changes this (at least one client changes; `changes_for` in the data says which); **parity** = one client catches up with behaviour the others already have; empty = current behaviour on every listed client. "clients: all" means web, apple, tui and desktop; where a row names web, it means desktop too, except for `D-` chords (§4.17). Where a table shows one direction or one number, `bindings.json` has a row for each.

### Global layer

| keys | contexts | command | label | clients | status |
|---|---|---|---|---|---|
| `Space` `Space` | R P X BR BE CR CE | `palette.open` | comandos | all | Q7 |
| `Space` `Space` | N V | `palette.open` | comandos | all | Q7 |
| `<D-k>` | R P X BR BE CR CE N | `palette.open` | comandos | web, apple |  |
| `Space` `;` | R P X BR BE CR CE N V Hm | `cmdline.open` | linha de comando | all | Q7 · owner 2026-12-01 (`:` is vim only) |
| `?` | R P X BR BE CR CE | `help.open` | ajuda | all |  |
| `,` | R P X BR CR | `settings.open` | ajustes | all |  |
| `-` | R P BR BE CR CE | `explorer.open` | explorar | all |  |
| `-` | N | `explorer.open` | explorar | all |  |
| `Space` `e` | R P N BR BE CR CE | `explorer.open` | explorar | all | Q7 |
| `g` `b` | R P N BR BE CR CE | `books.open` | livros (Início; LUMI-144) | all |  |
| `g` `b` | X | `books.open` | livros (Início; LUMI-144) | all |  |
| `p` | BkO | `books.people` | pessoas e acesso | web apple | `change: L2`, `changes_for: [tui]` · 2026-12-06 · opens the book's settings on Pessoas (Apple L2 landed 2026-12-06) |
| `m` | BkO | `menu.open` | menu de contexto | apple | 2026-12-06 · the per-book action menu (SPEC-LIVROS-SERVIDORES §7) |
| `j` / `k` | BkO | `cursor.down` / `cursor.up` | descer / subir | web apple | |
| `<CR>` / `<Esc>` | BkO | `explorer.enter` / `explorer.back` | abrir / voltar | web apple | |
| `.` | BkO | `menu.open` | menu de contexto | apple | 2026-12-06 · same as `m` |
| `[` | R X | `books.prev` | livro anterior | all |  |
| `]` | R X | `books.next` | próximo livro | all |  |
| `g` `1` | X | `books.goto` n=1 | ir ao livro | all |  |
| `g` `2` … `g` `9` | X | `books.goto` n=2 … 9 | ir ao livro | all |  |
| `<C-D-1>` | R X | `books.goto` n=1 | ir ao livro | web, apple |  |
| `g` `s` | R P N BR BE CR CE X | `sync.details` | sincronização e atividade | all | Q7 |
| `Space` `z` | R P N BR BE CR CE X | `zen.toggle` | modo zen | all | Q7 |
| `Space` `u` | R P N V X BR BE CR CE Hm Pj Pj2 | `accounts.switch` | trocar de conta | all | `change: LUMI-363`, `changes_for: [apple, tui]` · 2026-12-21 · §4.15 |
| `Space` `b` | R P N V X BR BE CR CE Pj Pj2 Cal | `books.settings` | configurações do livro | all | `change: LUMI-362`, `changes_for: [apple, tui]` · 2026-12-21 · §4.16 |
| `<C-D-z>` | R P X BR BE CR CE | `zen.toggle` | modo zen | apple | Q7 |
| `Space` `g` `h` | R P X BR BE CR CE N Hm | `home.open` | início | all | parity (apple) · TUI 2026-12-03 · owner 2026-12-03 |
| `Space` `P` `p` | R P X BR BE CR CE N Hm | `project.open` view=home | projeto | all | parity (apple) · TUI 2026-12-03 · owner 2026-12-03 |
| `Space` `P` `b` | R P X BR BE CR CE N Hm | `project.open` view=backlog | backlog | all | parity (apple) · TUI 2026-12-03 |
| `Space` `P` `l` | R P X BR BE CR CE N Hm | `project.open` view=backlog plan=true | planejar sprint | all | parity (apple) · TUI 2026-12-03 |
| `Space` `P` `s` | R P X BR BE CR CE N Hm | `project.open` view=sprint | sprint | all | parity (apple) · TUI 2026-12-03 |
| `Space` `P` `r` | R P X BR BE CR CE N Hm | `project.open` view=roadmap | roadmap | all | parity (apple) · TUI 2026-12-03 |
| `Space` `P` `i` | R P X BR BE CR CE N Hm | `project.open` view=issues | issues | all | parity (apple) · TUI 2026-12-03 |
| `Space` `P` `g` | R P X BR BE CR CE N Hm | `project.open` view=reports | relatórios | all | parity (apple) · TUI 2026-12-03 |
| `Space` `P` `o` `p`…`g` | R P X BR BE CR CE N Hm | `project.open` view=… split=vertical | … (ao lado) | all | Q7 · projects v2 (the view in a vsplit) |
| `Space` `n` `p` | R P X BR BE CR CE N Hm | `project.new` | novo projeto | all | parity (apple) · TUI 2026-12-03 |
| `Space` `n` `s` | R P X BR BE CR CE N Hm | `sprint.new` | novo sprint | all | parity (apple) · TUI 2026-12-03 |
| `Space` `n` `m` | R P X BR BE CR CE N Hm | `milestone.new` | novo marco | all | parity (apple) · TUI 2026-12-03 |
| `Space` `n` `e` | R P X BR BE CR CE N Hm | `epic.new` | novo épico | all | parity (apple) · TUI 2026-12-03 |
| `Space` `n` `i` | R P X BR BE CR CE N Hm | `issue.new` | nova issue | all | parity (apple) · TUI 2026-12-03 |

### Hint mode

| keys | contexts | command | label | clients | status |
|---|---|---|---|---|---|
| `f` | X P | `hints.start` | dicas | all | Q7 |
| `f` | R BR CR | `hints.start` | dicas | all | Q7 |
| `F` | R P X BR CR | `hints.start` | dicas | all |  |
| `f` | CE | `hints.start` | dicas | all | Q7 |
| `f` | BE | `hints.start` | dicas | all | Q7 |

### Reading (reader, split preview)

| keys | contexts | command | label | clients | status |
|---|---|---|---|---|---|
| `j` | R P | `scroll.line` n=1 | rolar linha | all |  |
| `k` | R P | `scroll.line` n=-1 | rolar linha | all |  |
| `3` `j` | R P | `scroll.line` n=3 | rolar linha | all |  |
| `<Down>` / `<Up>` | R P | `scroll.line` n=1 / n=-1 | rolar linha | all |  |
| `g` `g` | R P | `cursor.top` | início | all |  |
| `G` | R P | `cursor.bottom` | fim | all |  |
| `<C-d>` | R P | `scroll.half` n=1 | meia página | all |  |
| `<C-u>` | R P | `scroll.half` n=-1 | meia página | all |  |
| `d` | R P | `scroll.half` n=1 | meia página | all |  |
| `u` | R P | `scroll.half` n=-1 | meia página | all |  |
| `<C-f>` | R P | `scroll.page` n=1 | página | all | Q7 |
| `<C-b>` | R P | `scroll.page` n=-1 | página | all | Q7 |
| `<PageDown>` | R P | `scroll.page` n=1 | página | all |  |
| `<PageUp>` | R P | `scroll.page` n=-1 | página | all |  |
| `b` | R P | `scroll.page` n=-1 | página | web, apple | the TUI keeps vim's `b` (E3) |
| `K` | R P | `hover.open` | prévia do link | all |  |
| `g` `f` | R P | `link.follow` split=none | seguir link | all |  |
| `g` `a` | R P (state selection) | `ai.operator` motion=selection | IA no trecho | all | Q7 · the selected rendered text; the client places it in the note source when it occurs there exactly once, else the proposal stays read-only (copy, no apply). Mac 2026-12-03 |
| `g` `A` | R P | `ai.ask` | perguntar à IA | all | Q7 · the conversation about the open note |
| `<CR>` | R P | `link.follow` split=none | seguir link | all |  |
| `y` | R P | `note.yank` | copiar nota | web, apple |  |
| `q` | R | `note.close` | fechar painel | all |  |
| `H` | R | `note.history.back` | nota anterior | web, apple |  |
| `L` | R | `note.history.forward` | nota seguinte | web, apple |  |
| `i` | R | `note.edit` | editar | all |  |
| `e` | R | `note.edit` | editar | all |  |
| `r` | R | `file.rename` | renomear | web, apple |  |
| `a` | R | `file.create` | nova nota | web, apple |  |
| `/` | P | `find.open` | buscar na nota | all |  |
| `n` | P | `find.next` | próxima ocorrência | all |  |
| `N` | P | `find.prev` | ocorrência anterior | all |  |
| `q` | P | `mode.escape` | cancelar | all |  |
| `<Esc>` | P | `mode.escape` | cancelar | all |  |
| `]` `]` | P | `heading.next` n=1 | próximo título | all |  |
| `[` `[` | P | `heading.prev` n=1 | título anterior | all |  |
| `}` | P | `heading.next` n=1 | próximo título | web, apple |  |
| `Space` | P | `leader.tree` | líder | all | Q7 |

### Floating explorer

| keys | contexts | command | label | clients | status |
|---|---|---|---|---|---|
| `j` | X | `cursor.down` n=1 | descer | all |  |
| `k` | X | `cursor.up` n=1 | subir | all |  |
| `5` `j` | X | `cursor.down` n=5 | descer | all |  |
| `1` `2` `k` | X | `cursor.up` n=12 | subir | all |  |
| `<Down>` | X | `cursor.down` n=1 | descer | all |  |
| `<Up>` | X | `cursor.up` n=1 | subir | all |  |
| `<C-n>` | X | `cursor.down` n=1 | descer | web, apple |  |
| `<C-p>` | X | `cursor.up` n=1 | subir | web, apple |  |
| `g` `g` | X | `cursor.top` | início | all |  |
| `G` | X | `cursor.bottom` | fim | all |  |
| `g` `e` | X | `cursor.bottom` | fim | all |  |
| `<C-d>` | X | `scroll.half` n=1 | meia página | all |  |
| `<C-u>` | X | `scroll.half` n=-1 | meia página | all |  |
| `<C-f>` | X | `scroll.page` n=1 | página | all | Q7 |
| `h` | X | `explorer.parent` | pasta acima | all |  |
| `<Left>` | X | `explorer.parent` | pasta acima | all |  |
| `<BS>` | X | `explorer.parent` | pasta acima | all |  |
| `-` | X | `explorer.parent` | pasta acima | all | parity: tui |
| `l` | X | `explorer.enter` | abrir | all |  |
| `<CR>` | X | `explorer.enter` | abrir | all |  |
| `<Right>` | X | `explorer.enter` | abrir | all |  |
| `<C-v>` | X | `explorer.open.split` dir=vertical | abrir em divisão | all |  |
| `<C-s>` | X | `explorer.open.split` dir=horizontal | abrir em divisão | all |  |
| `H` | X | `explorer.history.back` | pasta anterior | all |  |
| `L` | X | `explorer.history.forward` | pasta seguinte | all |  |
| `~` | X | `explorer.root` | raiz do livro | all |  |
| `g` `h` | X | `explorer.root` | raiz do livro | all |  |
| `z` `h` | X | `explorer.root` | raiz do livro | all |  |
| `/` | X | `explorer.filter` | filtrar | all |  |
| `n` | X | `explorer.match.next` | próximo resultado | all |  |
| `N` | X | `explorer.match.prev` | resultado anterior | all |  |
| `a` | X | `file.create` | nova nota | all |  |
| `r` | X | `file.rename` | renomear | all |  |
| `d` | X | `file.delete` | apagar | all |  |
| `y` | X | `file.duplicate` | duplicar | all |  |
| `s` | X (folder) | `folder.style` | estilo da pasta | all | CT · SPEC-CORES-TIPOS §7, A6 (cases carry `change: "CT"`) |
| `p` | X | `file.paste` | colar | all |  |
| `.` | X | `explorer.hidden.toggle` | mostrar ocultos | all |  |
| `z` `p` | X | `explorer.preview.toggle` | prévia | all |  |
| `R` | X | `explorer.refresh` | atualizar | all |  |
| `i` | X | `note.edit` | editar | all |  |
| `e` | X | `note.edit` | editar | all |  |
| `q` | X | `explorer.back` | voltar / fechar | all |  |
| `<S-F10>` | R X | `menu.open` | menu de contexto | web |  |
| `<Esc>` | X | `explorer.back` | voltar / fechar | all |  |
| `g` `a` | X | `accounts.open` | contas | tui | Q7, transition |

### Book switcher (removed)

Owner 2026-12-07, specified 2026-12-10 (LUMI-144, SPEC-PARTE2 §2 "Books"): the dropdown book switcher under the shell's book chip is removed from every client, with its context `books` (the `Bk` rows that stood here and their 19 vector cases). Switching books happens on Início. Command ids are unchanged: `gb` stays `books.open` in every context and now opens **Início** with the cursor on the open book's row and the filter empty (from Início it clears the filter and returns the cursor there); a click on the book chip, palette "Livros" / "Trocar de livro" and `h` at the explorer's book root do the same. `[`/`]` (`books.prev`/`books.next`) keep cycling books directly from anywhere (decision 2026-12-10, the fast path), and `g1`–`g9` keep opening a book by its stable number. The switcher's action rows became Início keys: `a` novo livro, `u` ligar livro de um servidor, `s` contas e servidores (table below).

### Início

Owner decision 2026-12-03 (SPEC-PARTE2 §2.1). Web implements it; Apple and TUI catch up (`change: parity`, `changes_for: [apple, tui]`). HOME2 (same day): Início moves like the explorer (counts, `gg`/`G`, `Ctrl-d`/`Ctrl-u`, `/` `n` `N`, `h`/`l`, `o`) and `b` narrows Recentes to one book (`f` stays hint mode, Q7). On the empty book (context `reader`, no note open) `<Esc>`/`q` go back to Início and a motion opens the explorer.

Keyboard pass (owner 2026-12-03, "controle só com o keyboard"; web and Apple; the TUI caught up the same day: hint labels on every row, the row menu (with `n` abrir nota and `t` transformar em nota since the same evening), the status picker). Início is one cursor over Hoje → Recentes → Livros → **Ações** (the quick actions are the last section; `⏎`/`l` runs one). The cursor is always visible and holds keyboard focus; it stays on the first row until the user moves it (Hoje arriving late does not push it into Recentes), then follows its item, and Início remembers it for the session (`Space g h` comes back to the same row; sign-out forgets it). Nothing on Início needs the mouse: `f`/`F` label every clickable thing (rows, actions, section links, a toast's "Desfazer"); `m` (and the menu key, `<S-F10>`) opens the cursor row's menu under it, with one letter per action (Hoje: `⏎` abrir, `o` ao lado, `n` abrir nota, `x` concluir, `s` mudar status, `h` reagendar para hoje when overdue, `a` amanhã, `w` próxima semana, `t` transformar em nota; Recentes/Livros: `⏎`, `o`, `b` recentes do livro; `j`/`k`/`Tab` move, `Esc`/`q` close; right click opens the same actions); `g S` opens the status picker of a Hoje task or card (`task.setStatus`/`card.setStatus`, one op). `<Esc>` with nothing left to clear goes back to the open book (none open: Início stays). `?` opens on the Início section; the legend follows the cursor's section.

| keys | contexts | command | label | clients | status |
|---|---|---|---|---|---|
| `j` | Hm | `cursor.down` n=1 | descer | all | parity |
| `k` | Hm | `cursor.up` n=1 | subir | all | parity |
| `g` `g` | Hm | `cursor.top` | início | all | parity |
| `G` | Hm | `cursor.bottom` | fim | all | parity |
| `3` `j` | Hm | `cursor.down` n=3 | descer | all | parity |
| `<C-d>` | Hm | `scroll.half` n=1 | meia página | all | parity |
| `<C-u>` | Hm | `scroll.half` n=-1 | meia página | all | parity |
| ~~`<Tab>`~~ | Hm | — | removed by HOME3 (SPEC-PARTE2 §2.1) | all | `change: HOME3`, `changes_for: [web, apple, tui]` · 2026-12-06 |
| ~~`<S-Tab>`~~ | Hm | — | removed by HOME3 (SPEC-PARTE2 §2.1) | all | `change: HOME3`, `changes_for: [web, apple, tui]` · 2026-12-06 |
| `<CR>` | Hm | `home.item.open` | abrir | all | parity |
| `l` | Hm | `home.item.open` | abrir | all | parity |
| `o` | Hm | `explorer.open.split` dir=vertical | abrir em divisão (nota de Hoje / Recentes) | all | parity |
| `h` | Hm | `explorer.parent` | voltar (limpa o filtro, depois o livro de Recentes) | all | parity |
| `<Esc>` | Hm | `explorer.back` | voltar (limpa o filtro, depois o livro de Recentes, depois volta ao livro aberto) | all | parity |
| `q` | Hm | `explorer.back` | voltar (como Esc) | web, apple | keyboard pass 2026-12-03 |
| `q` | Hm | `app.quit` | sair (nada a limpar) | tui | owner 2026-12-04: Início is the top of the terminal app, so `q` climbs note → explorer → book → Início and quits there (after saving; a filter or the Recentes book is cleared first). `Esc` still goes back to the book. `Ctrl-c` quits from any view and `:sair`/`:qa` from the command line. |
| `e` / `i` | Hm | `home.item.open` | abrir | all | keyboard pass 2026-12-03 (TUI landed) |
| `f` / `F` | Hm | `hints.start` | dicas (tudo o que dá para clicar no Início) | all | keyboard pass 2026-12-03 (TUI landed) |
| `m` | Hm | `menu.open` | menu do item (letras executam) | all | keyboard pass 2026-12-03 (TUI landed) |
| `<S-F10>` | Hm | `menu.open` | menu do item | web apple | keyboard pass 2026-12-03 |
| ~~`g` `S`~~ | Hm | — | removed by HOME3 (SPEC-PARTE2 §2.1) | all | `change: HOME3`, `changes_for: [web, apple, tui]` · 2026-12-06 |
| `t` | Hm | `agenda.open` | agenda (tarefas de hoje) | all | `change: HOME3`, `changes_for: [apple]` · 2026-12-06 |
| `a` | Hm | `books.create` | novo livro | all | `change: HOME3`, `changes_for: [web, apple, tui]` · 2026-12-06 |
| `[` / `]` | Hm | `books.prev` / `books.next` | livro anterior / próximo | all | keyboard pass 2026-12-03 (TUI landed) |
| `/` | Hm | `explorer.filter` | filtrar (livros e notas recentes; HOME3) | all | parity |
| `n` | Hm | `explorer.match.next` | próximo resultado | all | parity |
| `N` | Hm | `explorer.match.prev` | resultado anterior | all | parity |
| ~~`b`~~ | Hm | — | removed by HOME3 (SPEC-PARTE2 §2.1) | all | `change: HOME3`, `changes_for: [web, apple, tui]` · 2026-12-06 |
| ~~`x`~~ | Hm | — | removed by HOME3 (SPEC-PARTE2 §2.1) | all | `change: HOME3`, `changes_for: [web, apple, tui]` · 2026-12-06 |
| `g` `b` | Hm | `books.open` | livros (cursor no livro aberto, limpa o filtro) | all | parity |
| `u` | Hm | `books.link` | ligar livro de um servidor | all | `change: LUMI-144`, `changes_for: [web, apple, tui]` · 2026-12-10 |
| `s` | Hm | `accounts.open` | contas e servidores (Configurações) | all | `change: LUMI-144`, `changes_for: [web, apple, tui]` · 2026-12-10 |
| `J` / `K` | Hm | `books.move` dir=down / up | mover livro (dentro da conta) | all | `change: LUMI-144`, `changes_for: [web, apple]` · 2026-12-10: the reorder of the removed switcher moves to Início rows (TUI landed) · 2026-12-11 LUMI-292: one rule, Início lists the manual order and `J`/`K` move within it, never `last_opened_at` (SPEC-PARTE2 §2.1, `spec/vectors/home`) |
| `g` `1` … `g` `9` | Hm | `books.goto` n=1 … 9 | ir ao livro | all | parity |
| `r` | Hm | `explorer.refresh` | atualizar | all | parity |
| `Space` `Space` | Hm | `palette.open` | comandos | all | parity |
| `Space` `d` `h` / `d` `a` | Hm | `daily.today` / `agenda.open` | nota de hoje / agenda (livro padrão) | all | parity |
| `,` | Hm | `settings.open` | ajustes | all | parity |
| `?` | Hm | `help.open` | ajuda | all | parity |
| ~~`u`~~ | Hm | — | removed by HOME3 (SPEC-PARTE2 §2.1) | all | `change: HOME3`, `changes_for: [web, apple, tui]` · 2026-12-06 |
| ~~`.`~~ | Hm | — | removed by HOME3 (SPEC-PARTE2 §2.1) | all | `change: HOME3`, `changes_for: [web, apple, tui]` · 2026-12-06 |

### Panes and links

| keys | contexts | command | label | clients | status |
|---|---|---|---|---|---|
| `<C-w>` `v` | R P N BR BE CR CE | `pane.split` dir=vertical | dividir | all |  |
| `<C-w>` `s` | R P N BR BE CR CE | `pane.split` dir=horizontal | dividir | all |  |
| `<C-w>` `q` | R P N BR BE CR CE | `pane.close` | fechar painel | all |  |
| `<C-w>` `o` | R P N BR BE CR CE | `pane.only` | só este painel | all |  |
| `<C-w>` `=` | R P N BR BE CR CE | `pane.equalize` | igualar painéis | all |  |
| `<C-w>` `z` | R P N BR BE CR CE | `pane.zoom` | zoom do painel | all |  |
| `<C-w>` `w` | R P N BR BE CR CE | `pane.next` | próximo painel | all |  |
| `<C-w>` `p` | R P N BR BE CR CE | `pane.prev` | painel anterior | all |  |
| `<C-w>` `h` | R P N BR BE CR CE | `pane.focus` dir=left | ir ao painel | all |  |
| `<C-w>` `l` | R P N BR BE CR CE | `pane.focus` dir=right | ir ao painel | all |  |
| `<C-w>` `j` / `k` | R P N BR BE CR CE | `pane.focus` dir=down / up | ir ao painel | all |  |
| `<C-h>` | R P N BR BE CR CE | `pane.focus` dir=left | ir ao painel | all |  |
| `<C-j>` | R P N BR BE CR CE | `pane.focus` dir=down | ir ao painel | all |  |
| `<C-k>` | R P N BR BE CR CE | `pane.focus` dir=up | ir ao painel | all |  |
| `<C-l>` | R P N BR BE CR CE | `pane.focus` dir=right | ir ao painel | all |  |
| `<C-w>` `f` | R P N | `link.follow` split=vertical | seguir link | all |  |
| `<C-w>` `<CR>` | R P N | `link.follow` split=vertical | seguir link | all |  |
| `<C-w>` `F` | R P N | `link.follow` split=horizontal | seguir link | all |  |

### Text editor (lumi-owned keys only)

| keys | contexts | command | label | clients | status |
|---|---|---|---|---|---|
| `K` | N | `hover.open` | prévia do link | all |  |
| `g` `f` | N | `link.follow` split=none | seguir link | all |  |
| `g` `t` | N | `task.toggle` | marcar tarefa | all | Q7 |
| `g` `a` `i` `w` | N | `ai.operator` motion=iw | IA no trecho | all | Q7 |
| `g` `a` `i` + `W` / `s` / `p` | N | `ai.operator` motion=iW / is / ip | IA no trecho | all | Q7 |
| `g` `a` `a` | N | `ai.operator` motion=line | IA no trecho | all | Q7 |
| `g` `a` | V | `ai.operator` motion=selection | IA no trecho | all | Q7 |
| `g` `A` | N | `ai.ask` | perguntar à IA | all | Q7 |
| `Space` `a` `a` | N | `ai.ask` | perguntar à IA | all | Q7 |
| `Space` `a` `s` | N | `ai.summarize` | resumir com IA | all | Q7 · Mac 2026-12-03 |
| `Space` `a` `k` | N | `ai.cards` | cartões com IA | all | Q7 · Mac 2026-12-03 |
| `g` `c` | N | `widget.source` | ir ao bloco lumi | all | Q7 |
| `Space` `f` `f` | N | `palette.open` scope=notes | comandos | all | Q7 |
| `Space` `t` `t` | N | `task.toggle` | marcar tarefa | all | Q7 |
| `g` `t` | N (state task) | `task.toggle` | marcar tarefa | all | parity (tui) · SPEC-PROJECTS §2.3: on a task line; keeps the compound modifier |
| `g` `S` | N R P (state task) | `task.status.pick` | status da tarefa | all | parity (tui: N only; R P landed 2026-12-03) · SPEC-PROJECTS §2.3 (lead 2026-12-03): a task line in the editor, a focused marker in the reader / split preview; `g s` stays `sync.details` |
| `Space` `p` | N | `pane.split` dir=vertical kind=preview | dividir | all |  |
| `Space` `y` `h` | N | `link.copy.heading` | copiar link do título | web, apple |  |
| `Space` `y` `b` | N | `link.copy.block` | copiar link do bloco | web, apple |  |

**Suggestion popup** (web and Mac editors, INSERT or vim off; SPEC-PARTE2 §13). These keys act only while the popup is open; with it closed, vim's `Ctrl-n`/`Ctrl-p`/`Ctrl-y`, `Tab` and `Esc` are untouched:

| key | popup open |
|---|---|
| `<C-n>` / `<Down>` | next item |
| `<C-p>` / `<Up>` | previous item |
| `<Tab>`, `<C-y>` | accept |
| `<CR>` | accept, except a **soft** item (word, closer): then it closes the popup and makes the new line |
| `<Esc>` | close the popup and stay in INSERT (a second `Esc` leaves). On a soft item, it closes the popup and leaves INSERT in one press, and that word or opener stays closed until the cursor leaves it |

### Kanban (Reading / Edit)

| keys | contexts | command | label | clients | status |
|---|---|---|---|---|---|
| `j` | BR | `cursor.down` n=1 | descer | all |  |
| `k` | BR | `cursor.up` n=1 | subir | all |  |
| `<Tab>` | BR | `panel.toggle` / `panel.focus` | painel | all | QV · changed: was a `cursor.down` alias (`j` stays); amended by SPEC-QUADRO-VIVO §12 |
| `K` | BR | `hover.open` | prévia do link | all | QV · E17: when a writable card is focused `K` moves it up (`board.card.move` dir=up); hover otherwise, `g h` always (SPEC-QUADRO-VIVO §12) |
| `<CR>` | BR | `link.follow` split=none | seguir link | all |  |
| `o` | BR | `link.follow` split=vertical | abrir ao lado | all | Q7 · projects v2 (on a project board: the issue note in a split) |
| `g` `p` | BR BE (project) | `project.open` view=home | abrir projeto | all | Q7 · projects v2; `state.project`, nothing elsewhere |
| `<CR>` | BE (project) | `link.follow` split=none | abrir a issue | all | Q7 · projects v2: every project card is an issue; `i` still edits the card text |
| `i` | BR | `note.edit` | editar | all |  |
| `e` | BR | `note.edit` | editar | all |  |
| `x` | BR | `board.card.toggle` | concluir | all | parity: apple, tui · owner 2026-12-02 (Reading toggles and moves cards, SPEC-PARTE2 §5a) |
| `g` `t` | BR | `board.card.toggle` | concluir | all | parity: apple, tui (TUI landed 2026-12-04) |
| `g` `S` | BR BE | `task.status.pick` | status da tarefa | all | the focused card's status picker (SPEC-PROJECTS §2.3); TUI 2026-12-03 |
| `H` | BR | `board.card.move` dir=left | mover cartão | all | parity: apple, tui (TUI landed 2026-12-04) |
| `L` | BR | `board.card.move` dir=right | mover cartão | all | parity: apple, tui (TUI landed 2026-12-04) |
| `J` | BR | `board.card.move` dir=down | mover cartão | all | parity: apple, tui (TUI landed 2026-12-04) |
| `u` / `<C-r>` | BR | `history.undo` / `history.redo` | desfazer / refazer | all | `u`: QV · E8 |
| `<S-Left>` `<S-Right>` `<S-Down>` `<S-Up>` | BR BE | `board.card.move` dir=… | mover cartão | all | parity: apple, tui (`K` is `hover.open` in BR unless a writable card is focused, then it moves up, E17; amended by SPEC-QUADRO-VIVO §12) |
| `h` | BE | `cursor.left` | coluna à esquerda | all |  |
| `l` | BE | `cursor.right` | coluna à direita | all |  |
| `j` | BE | `cursor.down` n=1 | descer | all |  |
| `k` | BE | `cursor.up` n=1 | subir | all |  |
| `3` `j` | BE | `cursor.down` n=3 | descer | all | Q7 |
| `G` | BE | `cursor.bottom` | fim | all | parity: tui (landed 2026-12-04) |
| `g` `g` | BE | `cursor.top` | início | all | parity: tui (landed 2026-12-04) |
| `H` | BE | `board.card.move` dir=left | mover cartão | all |  |
| `L` | BE | `board.card.move` dir=right | mover cartão | all |  |
| `J` | BE | `board.card.move` dir=down | mover cartão | all |  |
| `K` | BE | `board.card.move` dir=up | mover cartão | all |  |
| `g` `h` | BE | `hover.open` | prévia do link | all | Q7 |
| `a` | BE | `board.card.new` where=end | novo cartão | all |  |
| `o` | BE | `board.card.new` where=below | novo cartão | all |  |
| `O` | BE | `board.card.new` where=above | novo cartão | all | parity: tui (landed 2026-12-04) |
| `A` | BE | `board.lane.new` | nova coluna | all |  |
| `<CR>` | BE | `board.card.edit` | editar cartão | all |  |
| `i` | BE | `board.card.edit` | editar cartão | all |  |
| `x` | BE | `board.card.toggle` | concluir | all |  |
| `g` `t` | BE | `board.card.toggle` | concluir | all | Q7 |
| `d` `d` | BE | `board.card.delete` | apagar cartão | all |  |
| `/` | BE | `board.filter` | filtrar quadro | all |  |
| `r` | BE | `board.lane.rename` | renomear coluna | all | parity: tui (landed 2026-12-04) |
| `<` | BE | `board.lane.move` dir=left | mover coluna | all | parity: tui (landed 2026-12-04) |
| `>` | BE | `board.lane.move` dir=right | mover coluna | all | parity: tui (landed 2026-12-04) |
| `z` `a` | BR BE | `board.lane.fold` | dobrar coluna | tui | TUI 2026-12-04: the focused lane folds to a narrow strip (view only, nothing is written) |
| `u` | BE | `history.undo` | desfazer | all |  |
| `<C-r>` | BE | `history.redo` | refazer | all | parity: tui (landed 2026-12-04) |
| `.` | BE | `history.repeat` | repetir (a última mudança — `H`/`L`/`J`/`K`, `x`/`g t`, `d d`, `<`/`>` — no cartão sob o cursor) | all | `change: Q7`, `changes_for: [apple, tui]` · 2026-12-03 |
| `<Esc>` | BE | `mode.reading` | voltar à leitura | all |  |
| `g` `w` | BE | `board.swimlanes` | raias | all | Q7 |
| `m` `d` | BE | `board.card.meta` key=due | metadados do cartão | all | Q7 |
| `Space` | BE | `leader.tree` | líder | tui | Q7 |

### Canvas (Reading / Edit)

| keys | contexts | command | label | clients | status |
|---|---|---|---|---|---|
| `<Tab>` | CR CE | `canvas.cycle` dir=1 | próximo nó | all |  |
| `<S-Tab>` | CR CE | `canvas.cycle` dir=-1 | próximo nó | all |  |
| `g` `f` | CR CE | `canvas.file.open` split=none | abrir arquivo do nó | all |  |
| `<C-w>` `f` | CR CE | `canvas.file.open` split=vertical | abrir arquivo do nó | all | TUI 2026-12-04 (drawn canvas) |
| `+` | CR CE | `canvas.zoom` dir=in | zoom | all | TUI 2026-12-04 (drawn canvas) |
| `_` | CR CE | `canvas.zoom` dir=out | zoom | all | TUI 2026-12-04 (drawn canvas) |
| `z` `i` | CR CE | `canvas.zoom` dir=in | zoom | all | TUI 2026-12-04 (drawn canvas) |
| `z` `o` | CR CE | `canvas.zoom` dir=out | zoom | all | TUI 2026-12-04 (drawn canvas) |
| `0` | CR CE | `canvas.fit` | enquadrar | all | TUI 2026-12-04 (drawn canvas) |
| `z` `f` | CR CE | `canvas.fit` | enquadrar | all | TUI 2026-12-04 (drawn canvas) |
| `<Left>` | CR CE | `canvas.pan` dir=left | mover a vista | all | TUI 2026-12-04 (drawn canvas) |
| `<Down>` / `<Up>` / `<Right>` | CR CE | `canvas.pan` dir=down / up / right (with a selection too) | mover a vista | all |  |
| `h` | CR CE | `canvas.pan` dir=left (selection: false) | mover a vista | all | TUI 2026-12-04 (drawn canvas) |
| `j` / `k` | CR CE | `canvas.pan` dir=down / up (selection: false) | mover a vista | all |  |
| `l` | CR CE | `canvas.pan` dir=right (selection: false) | mover a vista | all | TUI 2026-12-04 (drawn canvas) |
| `h` | CR CE | `canvas.focus` dir=left (selection: true) | ir ao nó | all | Q7 · TUI landed 2026-12-04 (`changes_for: [web, apple]`) |
| `j` | CR CE | `canvas.focus` dir=down (selection: true) | ir ao nó | all | Q7 · TUI landed 2026-12-04 (`changes_for: [web, apple]`) |
| `k` / `l` | CR CE | `canvas.focus` dir=up / right (selection: true) | ir ao nó | all | Q7 · `changes_for: [web, apple]` |
| `K` | CR | `hover.open` | prévia do link | all | Q7 |
| `z` `z` | CR | `canvas.center` (selection: true) | centralizar nó | tui | TUI 2026-12-04 |
| `g` `O` | CR | `canvas.outline` | contorno | tui | TUI 2026-12-04: the drawing ↔ the outline (groups → nodes, edges); panes too small to draw in show the outline |
| `i` | CR | `note.edit` | editar | web, apple |  |
| `H` | CE | `canvas.nudge` dir=left (selection: true) | empurrar nó | web, apple |  |
| `J` / `K` / `L` | CE | `canvas.nudge` dir=down / up / right (selection: true) | empurrar nó | web, apple |  |
| `<S-Left>` | CE | `canvas.nudge` dir=left (selection: true) | empurrar nó | web, apple |  |
| `<S-Down>` / `<S-Up>` / `<S-Right>` | CE | `canvas.nudge` dir=down / up / right (selection: true) | empurrar nó | web, apple |  |
| `a` `t` | CE | `canvas.node.add` kind=text | novo nó | web, apple | Q7 |
| `a` `f` | CE | `canvas.node.add` kind=file | novo nó | web, apple | Q7 |
| `a` `l` | CE | `canvas.node.add` kind=link | novo nó | web, apple | Q7 |
| `a` `g` | CE | `canvas.node.add` kind=group | novo nó | web, apple | Q7 |
| `d` `d` | CE | `canvas.node.delete` (selection: true) | apagar nó | web, apple | Q7 |
| `x` | CE | `canvas.node.cut` (selection: true) | recortar nó | web, apple | Q7 |
| `<Del>` | CE | `canvas.node.delete` (selection: true) | apagar nó | web, apple |  |
| `<BS>` | CE | `canvas.node.delete` (selection: true) | apagar nó | web, apple |  |
| `c` `1` … `c` `6` | CE | `canvas.node.color` color=1 … 6 (selection: true) | cor do nó | web, apple |  |
| `<CR>` | CE | `canvas.node.activate` (selection: true) | editar / abrir nó | web, apple |  |
| `u` | CE | `history.undo` | desfazer | web, apple |  |
| `<C-r>` | CE | `history.redo` | refazer | web, apple |  |
| `.` | CE | `history.repeat` | repetir (empurrar, apagar, cor) na seleção | web, apple | `change: Q7`, `changes_for: [apple]` · 2026-12-03 |
| `<Esc>` | CE | `mode.escape` | cancelar | web, apple |  |

### Hover card, palette, AI proposal

Hover card lifecycle (LUMI-179, 2026-12-10): the `H` keys below are the card's own keys; any other keydown closes the card at once and then runs normally, and `Esc` is consumed by the card (SPEC-PARTE2 §4.1, vectors `spec/vectors/hover/lifecycle.cases.json`).

| keys | contexts | command | label | clients | status |
|---|---|---|---|---|---|
| `j` | H | `hover.scroll` n=1 | rolar prévia | all |  |
| `k` | H | `hover.scroll` n=-1 | rolar prévia | all |  |
| `<CR>` | H | `link.follow` split=none | seguir link | all |  |
| `<C-w>` `f` | H | `link.follow` split=vertical | seguir link | all |  |
| `<Esc>` | H | `hover.close` | fechar prévia | all |  |
| `<C-n>` | Pal | `palette.next` | próximo | all |  |
| `<C-p>` | Pal | `palette.prev` | anterior | all |  |
| `<Up>` | Pal | `palette.prev` | anterior | all |  |
| `<Down>` | Pal | `palette.next` | próximo | all |  |
| `<CR>` | Pal | `palette.run` | executar | all |  |
| `<Esc>` | Pal | `palette.close` | fechar | all |  |
| `<CR>` | AI | `proposal.accept` | aceitar tudo | all | Q7 |
| `a` | AI | `proposal.accept` | aceitar tudo | all | Q7 |
| `s` | AI | `proposal.hunk.accept` | aceitar trecho | all | Q7 |
| `X` | AI | `proposal.hunk.reject` | rejeitar trecho | all | Q7 |
| `]` `h` | AI | `proposal.hunk.next` | próximo trecho | all | Q7 |
| `[` `h` | AI | `proposal.hunk.prev` | trecho anterior | all | Q7 |
| `r` | AI | `proposal.retry` | tentar de novo | all | Q7 |
| `e` | AI | `proposal.edit` | editar instrução | all | Q7 |
| `<Esc>` | AI | `proposal.reject` | rejeitar tudo | all | Q7 |

**The `ga` menu** (after `ga` / `gaa` / `gai{w,W,s,p}` / reader `ga`, before the proposal; part of the `ai.proposal` context). The action is picked by its letter or its position; the menu never edits by itself:

| key | action | proposal |
|---|---|---|
| `s` / `1` | resumir | a `> [!summary]` callout inserted after the selection |
| `r` / `2` | reescrever | replaces the selection (diff) |
| `t` / `3` | traduzir (pt ⇄ en; `e` names another language) | replaces the selection (diff) |
| `c` / `4` | continuar | inserted after the selection |
| `e` / `5` | explicar | an answer to read; "Inserir abaixo" on request |
| `o` / `6` | corrigir (ortografia e gramática) | replaces the selection (diff) |
| `<Esc>` | close the menu | — |

Accepting (`<CR>`, `a`) or a hunk (`s`) is ONE minimal ranged edit list in one transaction (local origin `ai:mac`), one undo step; when the note moved under the proposal the client re-locates the original text once (unique match) or refuses, never guesses. Normal-mode `ga` objects on the Mac: `gaa` (line), `gaiw`, `gaiW`, `gais`, `gaip`; `ga` followed by anything else is dropped. Vim's own `ga` (print the character code) is not offered.

### Folder style picker

Context `folderstyle` (SPEC-CORES-TIPOS §7, §12 A6; group `explorer`, all clients, `change: CT`).

| keys | contexts | command | label | clients | status |
|---|---|---|---|---|---|
| `h` / `l` / `j` / `k` | Fs | `cursor.left` / `.right` / `.down` / `.up` | mover | all | `changes_for: [apple]` |
| `<CR>` / `<Esc>` | Fs | `folder.style.apply` / `folder.style.cancel` | aplicar / cancelar | all | |
| `x` / `i` | Fs | `folder.style.clear` / `folder.style.inherit` | sem estilo / herdar da pasta acima | all | |

### 4.1 Ex commands and palette entries added

| ex | palette (pt-BR) | command |
|---|---|---|
| `:zen` | Modo zen | `zen.toggle` |
| `:sync` | Sincronização e atividade | `sync.details` |
| `:keys` | Teclas | `help.open` (searchable keymap) |
| `:ai <instrução>` (with ranges) | IA: … (hidden when AI is off) | `ai.operator` |
| `:imgsize <400\|640x360\|50%\|s\|m\|l\|full\|orig>` (vim ex, editor only) | — | resize the embed on the cursor line (SPEC-LFM §3.14); writes only its `\|size` field |
| `:imgalign <left\|center\|right\|none>` (vim ex, editor only) | — | align the embed on the cursor line (SPEC-LFM §3.14); writes only its `\|align` field |
| `:agenda` | Agenda | `agenda.open` (SPEC-DATES; `Space d a`) |
| `:calendario` (`:calendário`) | Calendário | `calendar.open` (`Space d c`) |
| `:vcalendario` / `:vagenda` | Calendário / Agenda ao lado | `calendar.open` / `agenda.open` split=vertical (2026-12-03; web and Apple) |
| `:hoje` | Hoje (nota do dia) | `daily.today` (`Space d h`, `Space n d`) |
| `:inicio` (`:início`, `:home`) | Início | `home.open` (`Space g h`; owner 2026-12-03) |
| `:projeto` (`:project`) | Projeto | `project.open` view=home (`Space P p`; SPEC-PROJECTS §4) |
| `:backlog` | Projeto: Backlog | `project.open` view=backlog (`Space P b`) |
| — | Projeto: Planejar sprint | `project.open` view=backlog plan=true (`Space P l`) |
| `:sprint` | Projeto: Sprint atual | `project.open` view=sprint (`Space P s`) |
| `:roadmap` | Projeto: Roadmap | `project.open` view=roadmap (`Space P r`) |
| `:issues` | Projeto: Issues | `project.open` view=issues (`Space P i`) |
| `:relatorios` (`:relatórios`, `:reports`) | Projeto: Relatórios | `project.open` view=reports (`Space P g`) |
| `:sprint close`, `:issue new <título>`, `:plan`, `:roadmap months\|weeks` (project view) | Fechar sprint / Nova issue / Planejar sprint / Roadmap: meses\|semanas | the project view's commands (§4.4, E11) |
| — | Converter cartões em issues | project boards: one `card.promote` per card that links no note, one changeset (SPEC-PROJECTS §3.3) |
| — | Novo projeto… / Novo sprint… / Novo marco… / Novo épico… / Nova issue… | `project.new` / `sprint.new` / `milestone.new` / `epic.new` / `issue.new` (`Space n p/s/m/e/i`) |
| — | Status da tarefa… | `task.status.pick` (`gS`) |
| — | Marcações de tarefa (status do livro) | book settings → Tarefas (SPEC-PROJECTS §2.1) |
| — | Ajustes do calendário (nota do dia, assinaturas) | book settings → Calendário |
| — | Copiar link para este título | `link.copy.heading` (SPEC-PARTE2 §14) |
| — | Copiar link para este bloco | `link.copy.block`; adds the `^id` as one ranged edit when the block has none |
| — | Nova nota a partir de modelo… | `template.new` (`Space n t`; SPEC-TEMPLATES §6.2) |
| — | Inserir modelo… | `template.insert` (`Space i t`, editor) |
| — | Transformar tarefa em nota | `task.promote` (`Space t n`, editor; the agenda, Início and calendar item menus say "Transformar em nota") |
| — | Issue: vincular link externo | `link.item.add` on the issue in the panel or pane (SPEC-PROJECTS §3.4); palette only, no default key outside the `links` row. |
| — | Pastas e modelos (regras de pasta) | book settings → Pastas (SPEC-TEMPLATES §3) |
| — | Aprovar login de dispositivo (Mac only) | `device.approve`: palette-only, no default key (Apple palette entry `device-approve`; also the deep link `lumi://device?code=<user_code>[&server=<url>]`). Opens the approval sheet of SPEC-ENTERPRISE §11.7: focus starts on Recusar, `Return` acts on the focused button only, Aprovar is never the default action. In `bindings.json` `commands` with no row |

The two embed commands add no key: the pointer path is the embed toolbar and resize handle (hover, reachable by hint mode `f`), so neither `bindings.json` nor the keymap cases change.

### 4.2 Tables (owner decision, 2026-12-01)

The table group lives under **`Space |`**: the pipe is the table glyph (as in the `i|`/`a|` text objects), and `Space t` stays tasks. It exists only in `editor.normal` while the cursor is inside a GFM table (`state: {"table": true}` in the vectors); outside a table the group is empty, so `Space |` followed by any key does nothing. The keys reuse vim meanings: `o`/`O` open a row below/above, `d` deletes, `y` duplicates, `j`/`k` and `h`/`l` move, `a`/`i` add a column after/before, `<`/`=`/`>` align, `s`/`S` sort.

| keys | contexts | command | label | clients | status |
|---|---|---|---|---|---|
| `Space` `\|` `o` | N (table) | `table.row.add` where=below | linha abaixo | web, apple | Q7 |
| `Space` `\|` `O` | N (table) | `table.row.add` where=above | linha acima | web, apple | Q7 |
| `Space` `\|` `d` | N (table) | `table.row.delete` | apagar linha | web, apple | Q7 |
| `Space` `\|` `y` | N (table) | `table.row.duplicate` | duplicar linha | web, apple | Q7 |
| `Space` `\|` `j` | N (table) | `table.row.move` dir=down | mover linha | web, apple | Q7 |
| `Space` `\|` `k` | N (table) | `table.row.move` dir=up | mover linha | web, apple | Q7 |
| `Space` `\|` `a` | N (table) | `table.col.add` where=right | coluna à direita | web, apple | Q7 |
| `Space` `\|` `i` | N (table) | `table.col.add` where=left | coluna à esquerda | web, apple | Q7 |
| `Space` `\|` `D` | N (table) | `table.col.delete` | apagar coluna | web, apple | Q7 |
| `Space` `\|` `l` | N (table) | `table.col.move` dir=right | mover coluna | web, apple | Q7 |
| `Space` `\|` `h` | N (table) | `table.col.move` dir=left | mover coluna | web, apple | Q7 |
| `Space` `\|` `<` | N (table) | `table.align` align=left | alinhar coluna | web, apple | Q7 |
| `Space` `\|` `=` | N (table) | `table.align` align=center | alinhar coluna | web, apple | Q7 |
| `Space` `\|` `>` | N (table) | `table.align` align=right | alinhar coluna | web, apple | Q7 |
| `Space` `\|` `s` | N (table) | `table.sort` order=asc | ordenar pela coluna | web, apple | Q7 |
| `Space` `\|` `S` | N (table) | `table.sort` order=desc | ordenar pela coluna | web, apple | Q7 |
| `Space` `\|` `f` | N (table) | `table.format` | formatar tabela | web, apple | Q7 |
| `Space` `\|` `/` | N (sheet) | filter (view only) | filtrar | web, apple, tui | `change: SHEETS`, `changes_for: [web, apple, tui]` · 2026-12-06 |
| `Space` `\|` `r` | N (sheet) | re-evaluate (`sheet.recalc` in local and sealed books) | reavaliar | web, apple, tui | `change: SHEETS`, `changes_for: [web, apple, tui]` · 2026-12-06 |
| `Space` `\|` `p` | N (sheet) | `sheet.pivot.set` dialog | tabela dinâmica | web, apple, tui | `change: SHEETS`, `changes_for: [web, apple, tui]` · 2026-12-06 |
| `Space` `\|` `e` | N (sheet) | `sheet.export` | exportar | web, apple, tui | `change: SHEETS`, `changes_for: [web, apple, tui]` · 2026-12-06 |

The row commands act on the cursor's row and the column commands on the cursor's column; a count is ignored. On the header row, `table.row.delete` and `table.row.move` do nothing (the header is not a body row; moving the first body row up stops there), and `table.row.add` where=above inserts the new first body row. `table.col.delete` on the last remaining column does nothing. Sorting is stable, keeps the header, sorts empty cells last in both orders, compares numbers numerically when both cells parse as numbers (`1.500` = 1500, `1,234.5`, `3,14`, `3.14`) and otherwise uses pt-BR collation. `table.align` rewrites only that column's delimiter-row cell. What the editors write (canonical lines, widths, trailing padding, number rules) is SPEC-LFM §3.15, with shared vectors in `spec/vectors/tables`.

**Insert mode and the modeless editor** (no context row in the data: these are the editor's own keys, and they act only while the cursor is inside a table, otherwise the key does what it always does):

| key | inside a table |
|---|---|
| `<Tab>` | next cell; in the last cell it appends a row and moves to its first cell |
| `<S-Tab>` | previous cell (stays put in the first header cell) |
| `<CR>` | the cell below in the same column; on the last row it appends a row |

Each move re-aligns the table (pipes padded to the column's display width, CJK and emoji counted as two columns) in the same transaction, as one minimal multi-hunk edit: only lines whose text changes are touched, and inside a line only the changed span. Normal-mode `Tab`/`Enter` are not taken.

**The grid (Live and Reading, web and Mac, only when the user can write):** a click on a cell, or `Enter` on a focused cell, opens an inline editor for that cell's inline markdown. Inside it `<Tab>`/`<S-Tab>` go to the next/previous cell (Tab on the last cell appends a row), `<CR>` goes to the cell below (appending a row on the last one), `<Up>`/`<Down>` move between rows, `<Left>`/`<Right>` at the start/end of the text cross into the neighbouring cell, and `<Esc>` leaves the grid editor (the edit is already in the document). A small row/column menu (hover, or the context menu) offers the commands of the table above. Tables nested in a list or a blockquote render as before and open the source instead of the grid editor. In Live every input is a ranged edit of that cell (one undo step per cell visit; ⌘Z inside a cell runs the editor's undo); in Reading the cell is written when the caret leaves it (Tab, Enter, an arrow across a cell, Esc or blur), through the open pane's live session or a headless one. Read-only books (viewer, mirror) get no grid: Live keeps click-to-source, Reading stays read-only.

**Web implementation (2026-12-01):** `web-client/src/lib/table-ops.ts` (pure planner: parse, format, moves, rows, columns, align, sort → minimal multi-hunk edits + inverse), `table-commands.ts` (this table as data), `table-keys.ts` (eager and tiny: lezer decides what is a table; the rest loads on first use), `table-editor.ts` (CodeMirror commands), `table-grid.ts` + `table-live.ts` (the grid, Live), `table-reader.ts` (reader re-location). With the default `\` leader the vim maps are `\|o` …; `Space |` reaches the same commands through the editor's Space chord until the Space leader lands. Outside a table that chord replays `Space` and `|` to vim (the transition rule for `Space ;`).

### 4.3 Task statuses and project boards (SPEC-PROJECTS, owner 2026-12-03)

**Status markers** (SPEC-PROJECTS §2.3). A click or tap on a marker advances to its `next` (one ranged edit, one undo step); right-click or a 500 ms long-press opens the **status picker**, and so does `gS` (`task.status.pick`): on a task line in the editor, on a focused marker in the reader and split preview, on the focused card of a board. `g s` stays `sync.details`. `x`, `g t` and `Space t t` keep toggling done and keep the modifier. On a NON_TASK bullet a click opens the picker (there is nothing to toggle).

The picker is a small popover, not a context of its own (no vectors): `j`/`k`/`Down`/`Up` move, `CR` picks, `Esc`/`q` close, a status symbol typed picks that status, `!` `?` `*` toggle the modifier (they win over statuses with the same symbol, still reachable with `j`/`k`), `0` clears the modifier.

**Project boards** (SPEC-PROJECTS §4.1): a project's backlog and sprints keep the Kanban keys; `a`/`o`/`O` add an issue (`issue.create` at that position), `H J K L` and Shift-arrows run `issue.move` (the status follows the lane), `Enter` opens the issue note (`i` edits the card), `o` (Reading) opens it in a split, `g p` opens the project note.

### 4.4 The project note view (projects v2, owner 2026-12-03)

Context `project` (web, Apple, TUI; `change: Q7`, `changes_for: [web, apple]`; the TUI joined on 2026-12-03, see below). The global layer (palette, `Space ;`, `?`, `,`, `-`, `Space e`, `g b`, `g s`, `Space z`, `f`/`F`, `<C-w> …`, `Ctrl-h/j/k/l`, `Space P …`, `Space n …`, `Space d …`, `Space g h`) applies too. Rows with a `tab` win over the plain row on that tab.

| keys | tab | command | label |
|---|---|---|---|
| `1` … `6` | any | `project.tab` view=home/backlog/sprint/roadmap/issues/reports | projeto … relatórios |
| `]` `v` / `[` `v` | any | `project.tab.next` / `project.tab.prev` | próxima / anterior aba |
| `j` `k` (`7j`, `71j`) | any | `cursor.down` / `cursor.up` n | descer / subir |
| `g` `g` / `G` / `<C-d>` `<C-u>` | any | `cursor.top` / `cursor.bottom` / `scroll.half` ±1 | início / fim / meia página |
| `h` / `l` | any | `cursor.left` / `cursor.right` | coluna / voltar |
| `/` `n` `N` | any | `explorer.filter`, `explorer.match.next/prev` | filtrar |
| `<CR>` / `o` | any | `project.item.open` split=none / vertical | abrir / ao lado |
| `x` | any | `project.item.toggle` | concluir (issue: `issue.move` to the Complete lane, or back) |
| `e` | any | `project.item.edit` | editar campo |
| `a` | any | `project.item.add` | adicionar (issue, sprint, marco… by tab) |
| `d` `d` | any | `project.item.delete` | arquivar / apagar (inline `y`/`n`) |
| `V` / `y` `y` | any | `project.select` / `project.item.yank` | selecionar / copiar link |
| `u` / `<C-r>` / `.` | any | `history.undo` / `history.redo` / `history.repeat` | desfazer / refazer / repetir |
| `:` | any | `cmdline.open` | linha de comando (E11: `:sprint close`, `:issue new <título>`, `:plan`, `:roadmap months\|weeks`) |
| `g` `S` | any | `task.status.pick` | status |
| `p` / `P` | backlog | `project.plan` target=active / next | planejar no sprint ativo / próximo |
| `H` `L` `J` `K` | backlog, sprint | `board.card.move` dir=… | mover cartão (`issue.move`) |
| `h` / `l` (`3l`) | roadmap | `project.date.shift` edge=both n=∓1 | mover datas (a week in the weeks zoom) |
| `H` / `L` | roadmap | `project.date.shift` edge=end n=∓1 | mover fim |
| `J` / `K` | roadmap | `cursor.down` / `cursor.up` | linhas |
| `+` / `-` / `t` | roadmap | `project.zoom` in/out / `project.today` | zoom / hoje |
| `<CR>` `e` | issues | `project.item.edit` | editar célula (Enter commits one `issue.set`, Esc cancels) |
| `s` / `S` | issues | `project.sort` asc / desc | ordenar pela coluna |
| `g` `r` | issues | `project.group` | agrupar pela coluna (a bare `g` is the `gg` prefix) |
| `h` / `l` / `t` | reports | `project.chart.prev` / `next` / `project.chart.table` | gráfico / tabela |

`gt`/`gT` are not tab keys (`gt` is the task toggle everywhere). In Backlog plan mode `x` selects a card (Space stays the leader). The legend line shows the current tab's keys; `?` lists them.

**TUI (2026-12-03).** project.md in Reading shows the view in its pane (`q`, `zv` or `:reader` show the note; it then stays the note until `Space P …`). Every row above applies (hint mode `f`/`F` included, on list rows and lane cards) except `Space z` and `Space e` (the TUI's leader runs through the palette, which has no one-letter sequences; `<leader>z`/`<leader>e` and `:zen`/`:explore` stay). Writes plan with the shared go/ops planners over the project folder like the TUI's project boards; `u`/`<C-r>` restore the files the verb wrote and refuse when a note changed since. `dd` archives a board card (`card.archive`) and gives an issue the status Arquivada. The roadmap has two zooms: months (a cell is a week, `h`/`l` move a day) and weeks (a cell is a day, `h`/`l` move a week).

### 4.5 The calendar and agenda pane (owner 2026-12-03, calendar redesign)

Context `calendar` (web, Apple, TUI; `change: Q7`). `Space d c` / `:calendario` and `Space d a` / `:agenda` open Calendário / Agenda **in the current pane** like the project view (the view is remembered per pane); no modal. The global layer applies, except `-` (here −15 min; the explorer stays on `Space e`).

| keys | command | label |
|---|---|---|
| `h` / `l` (`3l`) | `calendar.move` unit=day n=∓1 | dia anterior / próximo |
| `j` / `k` | `calendar.move` unit=row n=±1 | semana (mês) / hora (semana, dia) |
| `H` / `L` | `calendar.move` unit=page n=∓1 | mês / semana anterior / próximo |
| `t` | `calendar.today` | hoje |
| `m` / `w` / `d` | `calendar.view` view=month / week / day | mês / semana / dia |
| `<CR>` / `o` | `calendar.item.open` split=none / vertical | abrir dia ou item / ao lado |
| `a` | `calendar.add` | adicionar no dia / hora do cursor |
| `x` | `task.toggle` | concluir |
| `>` / `<` (`2>`) | `calendar.item.shift` unit=day n=±1 (× count) | remarcar ±1 dia |
| `+` / `-` | `calendar.item.shift` unit=minute n=±15 | ±15 min |
| `/` | `calendar.filter` | filtrar (tipo, tag, pessoa, livro) |
| `<Tab>` / `<S-Tab>` | `calendar.item.cycle` dir=±1 | próximo / anterior item do dia (the focused item `<CR>`, `o`, `x`, `>`, `+` act on) |
| `z` | `calendar.hours.toggle` | 24 h (week / day hour grid; default 07–22 widened to the items) |
| `b` | `calendar.books.toggle` | todos os livros (every book on this device, like Início's Hoje; the `/` filters gain a book chip) |
| `q` | `pane.view.close` | fechar a vista: the pane shows its note again (the book's home when it had none) |
| `f` / `?` | `hints.start` / `help.open` | dicas / teclas |
| `u` | `history.undo` | desfazer (a última escrita feita aqui: `x`, `>`/`<`, `+`/`-`, adicionar, redimensionar; um movimento de dia e hora é um passo) |
| `.` | `history.repeat` | repetir `x` / `>` `<` / `+` `-` no item focado (uma contagem substitui a anterior) |

`<Tab>`, `z`, `b` and `q` arrived on 2026-12-03 (projects v2b) on the web and the Mac; the TUI has the whole table since the same day, hint mode (`f`/`F`) included: the calendar opens in the focused pane, or on its own when no note is open (then `q` goes back where it was opened from, Início included), and Início's Agenda / Calendário actions open it. Space is the leader here as in every pane view (canvas, board, project, calendar, agenda): it never clicks the focused row button. `:` stays unbound here. The focus ring follows the cursor day or item; the legend shows these keys.

`u` and `.` (2026-12-03, `change: Q7`, `changes_for: [apple]`) also apply in the Agenda (`x`, `r`, drags; `.` on the cursor row). **Undo across executor writes:** a verb that writes through the operations executor (a changeset) and one that writes the note's CRDT are undone by the same `u`, newest first: on a project board an issue move across lanes (`issue.move`) is reverted in order with the board's own steps; a write applied to a live session is undone only while it is still that session's newest step (else a toast says to undo it in the editor). **`.` in the project view** (§4.4) also repeats the tab's own last change at its cursor: a roadmap date move (`h`/`l`/`H`/`L`, a drag) by the same days, an Issues cell edit with the same value (never a title); sprint plans and closes are undoable but not repeatable.

### 4.6 The admin panel (SPEC-ADMIN §6, wave A1, 2026-12-06)

Contexts `admin.list`, `admin.detail` and `admin.audit` (a list page, a detail page such as `/usuarios/:id`, the audit log). The vectors carry `group: admin` and `clients: ["admin"]`: web, Apple and the TUI skip them; the panel runs them in `web-client/admin/src/lib/keys/keymap.vectors.test.ts`. Keys never fire inside inputs, selects or an open dialog; `Enter` on a focused link or button keeps its native meaning. Space is the leader as everywhere (`Space Space` palette, `Space ;` the same palette; `:` stays unbound).

| keys | contexts | command | notes |
|---|---|---|---|
| `j` / `k` (counts) | all | `cursor.down` / `cursor.up` | row cursor; with no rows the page scrolls |
| `gg` / `G` | all | `cursor.top` / `cursor.bottom` | |
| `<C-f>` / `<C-b>` | all | `scroll.page` n=1 / n=-1 | |
| `/` | list, audit | `explorer.filter` | focuses the page's search field when it has one, else a local row filter (`Enter` keeps it, `Esc` clears) |
| `n` / `N` | list, audit | `explorer.match.next` / `explorer.match.prev` | |
| `<CR>` | all | `admin.row.open` | opens the cursor row's link |
| `<Esc>` | all | `admin.back` | clears the filter, then goes to the parent list, then drops the cursor |
| `h` / `l` | all | `admin.rail.focus` / `admin.content.focus` | |
| `b` | all | `admin.rail.toggle` | opens or collapses the menu at the side, like its own button; the choice is kept. Where that button is not on screen (a phone) it does nothing but say so |
| `Space Space`, `Space ;` | all | `palette.open`, `cmdline.open` | |
| `Space o` | all | `admin.org.switch` | opens the organization switcher. Only when the server has two or more organizations (state `several_orgs`); with one the key does nothing. It changes nothing on the server. `change: ENT`, `changes_for: [admin]` · 2026-12-22 |
| `f` / `F` | all | `hints.start` | `f` clicks, `F` only focuses |
| `?` / `,` | all | `help.open` / `settings.open` | `,` focuses the theme/language pickers |
| `g d u s b i f t l` | all | `admin.goto` section = overview, users, sessions, vaults, invites, federations, tokens, audit | owner decision 9 of SPEC-ADMIN; `g a`, `g h`, `g p`, `g r` are reserved for AI, health, policies and LGPD (waves A3-A5); `g o`, `g m`, `g x`, `g v` are the enterprise pages (§4.14) |
| `d` | all | `admin.row.delete` | disable, delete or revoke the cursor row; the page's main action only when no row has the cursor |
| `r` / `e` / `u` | all | `admin.row.reset` / `admin.row.enable` / `admin.row.unlock` | what `r` does depends on the control: on a person in a book, a book of a person, a group's grant or a member of the organization it **changes the role** (or gives one); on a federation it resyncs; on a person's page with no cursor row it resets the password |
| `[` / `]` | all | `admin.tab.prev` / `admin.tab.next` | previous / next tab of the current area; rules below |
| `a` | all | `admin.page.add` | the page's add button |
| `m` | all | `admin.page.more` | the page's "Mais" list |
| `y` | all | `admin.row.copy` | copies the row id (or the id in a detail page's path) |
| `x` | audit | `admin.audit.export` | CSV with the current filters |

**A row key never falls through to the page (LUMI-361).** With the cursor on a row, `d`, `r`, `e` and `u` act on that row or do nothing but say so; they reach a page control only when no row has the cursor, or when that control is marked `data-safe` (it changes nothing destructive). Lists open with the cursor on the first row, detail pages open without one. When the cursor row disappears, the cursor moves only to a neighbour of the same kind (a person to a person, never to a group's grant); with none, there is no cursor and `d`, `r`, `e` and `u` do nothing until the person moves (`j`/`k`, `gg`/`G`), so a repeated key never reaches something else.

**No action runs on one key.** `d`, `r`, `e`, `u` only find a control the page marked and either open the page's own confirm dialog or ask in the inline confirm first (`y` confirms, `n` and `Esc` cancel, focus trapped; a dangerous prompt opens on Cancel and one that needs the typed name ignores `y` and `Enter` until the exact text is typed). Hint mode on such a control goes through the same confirm.

**Page keys (LUMI-361, 2026-12-21).** Tabs are the pages of one entry of the rail.

- **`[` / `]`** wrap around, skip the pages the rail hides (a feature the server lacks), and count from the lit tab on a detail page. In an area with one page they do nothing but say so.
- **`a` and `m` belong to the page, not to the row.** They look only at controls outside table rows, wherever the row cursor is. No row action may be named `a` or `m`; if a page marks one, the page key wins and the row control is ignored. Without a control on the page the key shows the usual notice.
- **Neither changes anything by itself:** `a` opens a form or a create page, `m` opens a list whose items keep their own confirm.
- **Collisions checked** against every admin row of this section and §4.14: the four keys had no row, and no page marks a control `a` or `m`. `g m` (groups) keeps winning inside the `g` chord. `g a` stays reserved for AI; until it has a row it does nothing (§3), and neither does `g r`.
- **`Space o`** had no row in the panel. Outside it `Space o` is not a leaf (`Space P o` is another sequence).

### 4.7 The settings screen (SPEC-SETTINGS §7, wave S2, 2026-12-06)

Context `settings` (group `settings`, all three clients; cases carry `change: "parity"`, report-only until each client's S2 lands). Section list on the left, options on the right; no global key is added or changed. Keys never fire inside a text field or an open dialog.

| keys | state | command | notes |
|---|---|---|---|
| `j` / `k` (counts), `<Down>` / `<Up>` | all | `cursor.down` / `cursor.up` | moves the focus in the list that has it (sections or options) |
| `gg` / `G` | all | `cursor.top` / `cursor.bottom` | |
| `<C-d>` / `<C-u>` | all | `scroll.half` n=1 / n=-1 | |
| `h` / `<Left>` | stepper closed | `settings.sections.focus` | options to the section list; on the section list it does nothing |
| `l` / `<Right>` / `<CR>` | stepper closed | `settings.change` | section list: enter the section. Option: toggles a bool, cycles an enum, opens the stepper for a number, edits a string, runs an action |
| `h` `l` / `<Left>` `<Right>` / `-` `+` | stepper open | `settings.step` n=-1 / +1 | |
| `H` / `L` | stepper open | `settings.step` n=-10 / +10 | the big step; unbound otherwise (`-` is not the explorer key here) |
| `/` | all | `explorer.filter` | search across all sections (SPEC-SETTINGS §7.1) |
| `n` / `N` | all | `explorer.match.next` / `explorer.match.prev` | steps through the matches in display order |
| `u` / `<C-r>` | all | `settings.undo` / `settings.redo` | session-long stack of changes, cleared on close; an import is one unit |
| `R` | all | `settings.reset` | the focused option to its default; on a section header, the section (inline confirm that names the count; actions and lists are not reset) |
| `<Tab>` / `<S-Tab>` | all | `settings.scope` n=1 / n=-1 | cycles the scope the focused value is written to and shown from (device, account, book), over the scopes the row allows |
| `[` / `]` | `book: true` | `settings.tab.prev` / `settings.tab.next` | previous / next tab of the book, wrapping; `change: LUMI-362`, `changes_for: [apple, tui]` |
| `1` - `9` | `book: true` | `settings.tab` {n} | the tab with that number, at once; same marker |
| `<Tab>` / `<S-Tab>` | `book: true` | none (`null`: moves the focus) | a book's pages are forms and have no scope to cycle; same marker |
| `<Esc>` | all | `settings.back` | closes the stepper or the confirm, then clears the search, then leaves the screen |
| `Space Space`, `Space ;`, `?` | all | `palette.open`, `cmdline.open`, `help.open` | as everywhere |

`R` is `explorer.refresh` only in the explorer; `u` is undo here and in the editor's lumi keys. `d`, `a`, `y`, `p`, `q` and `i` are unbound: the screen never deletes, and a reset always asks first. The legend for the focused row is generated from these rows: `l alterar · u desfazer · R padrão · / buscar · Tab escopo`.

**Inside a book's settings (LUMI-362, 2026-12-21).** A client that shows a book's settings in this screen (web first, SPEC-SETTINGS §2) uses the three rows above. `book: true` means that the focus is in the book's page, its tab strip included; on the list at the left it is false.

- **A digit is a tab, not a count.** With `book: true` counts do not exist: `3j` opens the third tab and moves one row. On the list and in every other section counts work as before.
- A digit past the last tab does nothing. A tenth tab has no digit; `]` reaches it.
- `h` goes back to the list, from the tab strip too. The arrow keys on a focused tab keep the tab pattern of the browser (previous / next tab).
- `Space [` and `Space ]` stay `nav.back` / `nav.forward`.
- `q` closed the old book settings window; it stays unbound here (`Esc` leaves).

### 4.8 Assisted reading (SPEC-LEITURA §6, wave R0, 2026-12-06)

Context `reading` (group `readmode`, all three clients; cases carry `change: "parity"`, report-only until each client's R1 lands). Active while a reading mode is open; `Esc` leaves it. Keys not listed fall through to the context the note was in (`reader` or `preview`), except the ones E13 suspends.

| keys | command | notes |
|---|---|---|
| `<Space>` | `reading.toggle` | pausar / retomar; the leader is suspended (E13), `Space Space` is not bound here |
| `<Esc>`, `q` | `reading.exit` | sair |
| `j` / `<Down>`, `l` / `<Right>` | `reading.sentence` n=1 | next sentence (Paced: guided scroll by line; RSVP: next word) |
| `k` / `<Up>`, `h` / `<Left>` | `reading.sentence` n=-1 | previous |
| `]` `]` / `[` `[` | `reading.section` n=1 / n=-1 | headings |
| `}` / `{` | `reading.paragraph` n=1 / n=-1 | |
| `+`, `=` / `-` | `reading.wpm` d=25 / d=-25 | `-` is explorer.open in `reader`/`preview`; here it is slower (E13) |
| `1` `2` `3` `4` | `reading.mode` mode=focus / rsvp / follow / paced | there are no counts in this context |
| `s` | `reading.tts.toggle` | voz (TUI only with `reading.tts.command`) |
| `b` | `reading.bionic.toggle` | web, apple |
| `r` | `reading.ramp.toggle` | |
| `g` `g` / `G` | `reading.seek` to=start / end | |
| `<CR>` | `reading.open` | follow the link, open the code or table unit, or show the context |
| `a` `s` | `reading.ai.summary` | only with AI on; legend line *"IA não configurada · :settings ia"* otherwise |
| `f` | `hints.start` | links in the overlay |
| `?` | `help.open` | |

Entry: `Space v r` (`reading.enter`, args mode=last) in `reader`, `preview` and `editor.normal`, `:ler` / `:read`, the palette ("Ler com foco") and the toolbar. Ex commands: `:ler [focus|rsvp|follow|paced]`, `:ppm N` (wpm, 60 to 900). The legend line is `espaço pausa · h/l frase · +/- ppm · s voz · esc sair`.

### 4.9 The v2 project view (SPEC-PROJECTS-V2 §6, wave P0, 2026-12-06)

**Amended 2026-12-11 by §4.11** (project navigation, `change: PNAV`): the views are `1`–`6` Quadro, Lista, Árvore, Ciclo, Roadmap, Relatórios, `v` opens the view picker, `R` aliases `6`, `s g` opens the grouping picker, `Space P b` opens Ciclo; where this table disagrees, §4.11 wins. Context `projects2` (web, Apple, TUI; group `project`; `change: parity` on every row and case, `changes_for: [web, apple, tui]`, so each client runs them report-only until its project view lands: TUI P1, web P2, Apple P3). `state.tab` is the view: `list`, `board`, `tree` or `roadmap`. The global layer (palette, `Space ;`, `?`, `,`, `-`, `Space e`, `g b`, `g s`, `Space n p/i`, hint mode) is shared with `project`. v1's `project` rows stay valid for model-1 books and go away at P4; outside the project view `Space P …` follows the book's `projects.model`.

| keys | tab | command | label |
|---|---|---|---|
| `1` … `4` | any | `project.tab` view=list/board/tree/roadmap | lista … roadmap |
| `]` `v` / `[` `v` | any | `project.tab.next` / `project.tab.prev` | próxima / anterior visão |
| `Space P p` | any | `project.open` pick | escolher projeto |
| `Space P l/b/k/t/r/v` | any | `project.open` view=list / list+lens backlog / board / tree / roadmap / list scope=all | lista, backlog, quadro, árvore, roadmap, visão geral |
| `Space P o l/b/k/t/r/v` | any | the same with split=vertical | ao lado |
| `s` `b/c/m/o/n/a` | any | `project.lens` backlog/cycle/mine/open/none/all | lentes |
| `s` `g` | any | `project.group` by=next | agrupar |
| `j k` `gg` `G` `C-d` `C-u` `h` `l` `/` `n` `N` | any | the `project` meanings | |
| `<CR>` / `o` | any | `project.item.open` split=none / vertical | abrir / ao lado |
| `H` `L` | list, board | `board.card.move` dir=left/right | status anterior / próximo |
| `J` `K` | list, board | `board.card.move` dir=down/up | descer / subir na ordem (`issue.move`) |
| `x` | any | `project.item.toggle` (on a card with tasks: `card.advance`, E16; in the panel row-scoped, E18) | concluir / reabrir (amended by SPEC-QUADRO-VIVO §12) |
| `m`, `g` `S` | any | `task.status.pick` | status |
| `t` | list, board, tree | `issue.type` | tipo |
| `p` | any | `issue.projects` | projetos (multi) |
| `>` / `<` | any | `issue.parent` action=set / clear | pai |
| `c` / `r` | any | `issue.cycle` / `issue.release` | ciclo / release (unchanged on fields; `C` comments and `r` replies on comment rows, E18; SPEC-QUADRO-VIVO §12) |
| `V` / `d` `d` / `y` `y` | any | `project.select` / `project.item.delete` (cancel, inline confirm) / `project.item.yank` | |
| `e` / `a` / `A` | any | `project.item.edit` / `project.item.add` (capture) / `project.item.add` child | |
| `R` | any | `project.reports` | relatórios (drawer) |
| `z` `o/c/a` | tree | `project.fold` open/close/toggle | dobrar |
| `u` `C-r` `:` | any | `history.undo/redo`, `cmdline.open` | |
| `t` `h` `l` `H` `L` `J` `K` `+` `-` | roadmap | `project.today`, `project.date.shift`, `cursor.down/up`, `project.zoom` | v1's roadmap meanings |

`s` is a prefix here (the v1 sort lived only on the removed Issues tab); `g` keeps `gg`, `gS` and `gp`; `m`, `c`, `p` are edit hands only. Eight command ids join the table: `issue.type`, `issue.projects`, `issue.parent`, `issue.cycle`, `issue.release`, `project.fold`, `project.lens`, `project.reports`.

### 4.10 Navigation, hints, panel, windows, files (SPEC-NAVEGACAO, owner 2026-12-06)

All rows are `change: parity` in the data (`changes_for` = the clients that have not landed them). Behaviour is in [`SPEC-NAVEGACAO.md`](./SPEC-NAVEGACAO.md).

| keys | contexts | command | label | clients |
|---|---|---|---|---|
| `<C-o>` | R P BR BE CR CE Hm Pj Pj2 Cal Se BkO | `nav.back` | voltar | all |
| `<C-i>` | the same | `nav.forward` | avançar | web, apple (TUI: R P Pj Pj2 only; `Tab` elsewhere) |
| `<C-o>` / `<C-i>` | N with `jumps: false` | `nav.back` / `nav.forward` | voltar / avançar | web, apple (with `jumps: true` they are vim's) |
| `Space` `[` / `Space` `]` | the above + N V | `nav.back` / `nav.forward` | voltar / avançar | all |
| `<D-[>` / `<D-]>` | the above + N V | `nav.back` / `nav.forward` | voltar / avançar | web, apple |
| `<A-Left>` / `<A-Right>` | the above + N V | `nav.back` / `nav.forward` | voltar / avançar | web |
| mouse buttons 4/5, pane-header `‹ ›` | | `nav.back` / `nav.forward` | | web, apple (TUI: mouse reports 4/5 where the terminal sends them) |
| `v` | Pj2 (every view) | `project.views` (the view picker; amended 2026-12-11, §4.11; was `project.display` mode=next) | visões | all |
| `f` / `F` | BkO Se Pn; TUI: Pj Pj2 Cal | `hints.start` (`F`: `split: true`) | dicas | all |
| `Space` `h` / `Space` `H` | N V | `hints.start` (`H`: `split: true`) | dicas | web, apple |
| `<C-S-h>` / `<D-S-h>` | N V | `hints.start` | dicas | web / apple (works in insert and in a modeless editor too) |
| `<Tab>` | Pj2 | `panel.toggle` (panel closed) / `panel.focus` (open: focus to the panel and back) | painel lateral | all |
| `<C-w>` `P` | Pj2 Pj BR BE Pn | `panel.toggle` | painel lateral | all |
| `<C-w>` `L` / `<C-w>` `H` | Pj2 BR BE Pn with `panel: true` | `panel.dock` side=right / left | painel à direita / esquerda | all (unbound without a panel) |
| `<C-w>` `z` | Pn | `panel.zoom` (toggle; SPEC-QUADRO-VIVO §11, LUMI-291) | tela cheia | web, apple |
| `<Esc>`, `q` | Pn | `panel.close` (in full screen `Esc` leaves full screen first) | fechar painel | all |
| `<Tab>`, `j`, `k`, `<CR>`, `e` | Pn | `panel.focus`, `cursor.down/up`, `project.item.open`, `project.item.edit` | | all |
| `<CR>` / `e` (row `field`) | Pn | `prop.edit` (= `project.item.edit` on a field row): opens the row's typed editor; a checkbox toggles (SPEC-PROPRIEDADES §9) | editar propriedade | all (`change: PROPS`) |
| `a` (row `field`) | Pn | `prop.add`: key box with suggestions, then that key's typed editor | nova propriedade | all (`change: PROPS`) |
| `d` `d` (row `field`) | Pn | `prop.remove`: unset at once, "Desfazer" toast (`u`); `title`, `type`, `status`, `projects` refuse | remover propriedade | all (`change: PROPS`) |
| `a` (row `link`) | Pn | `link.item.add`: the one-line paste box `<url> [title]`, `Enter` runs `issue.link.add` (SPEC-PROJECTS §3.4) | vincular link | all |
| `<CR>` (row `link`) | Pn | `link.item.open`: the canonical URL in the system browser, no referrer (on the `+ link` row: `link.item.add`) | abrir link | all |
| `y` (row `link`) | Pn | `link.item.copy`: copy the canonical URL | copiar link | all |
| `e` (row `link`) | Pn | `link.item.retitle`: edit the title (`issue.link.add` with `title`) | editar título do link | all |
| `d` `d` (row `link`) | Pn | `link.item.remove`: `issue.link.remove`, "Desfazer" toast (`u`) | remover link | all |
| `<Down>` / `<Up>`, `<C-n>` / `<C-p>` | PE (`editor: combobox`) | `prop.suggest.next` / `prop.suggest.prev` | sugestões | all (`change: PROPS`) |
| `<Tab>` | PE (`combobox`) | `prop.accept`; with `multi: true` `prop.chip.add` (adds the chip, the editor stays open) | aceitar / adicionar valor | all (`change: PROPS`) |
| `<CR>` | PE (`text`, `combobox`, `date`) | `prop.accept` (accepts and commits: one write) | aceitar | all (`change: PROPS`) |
| `<BS>` | PE (`combobox`, `multi: true`, `empty: true`) | `prop.chip.remove` (with text in the box it is text) | remover último valor | all (`change: PROPS`) |
| `<Esc>` | PE (any) | `prop.cancel` (nothing is written; a second `Esc` is the panel's) | cancelar | all (`change: PROPS`) |
| `<Down>`; `<Tab>` on an empty box | PE (`date`) | `prop.date.grid` (the keyboard moves into the grid) | ir ao calendário | all (`change: PROPS`) |
| `h` / `l`, `j` / `k`, `H` / `L` | PE (`grid`) | `prop.date.move` `{unit: day\|week\|month, by: ±1}` | mover data | all (`change: PROPS`) |
| `t`, `x`, `<CR>`, `i` / `/` | PE (`grid`) | `prop.date.today`, `prop.date.clear`, `prop.date.pick`, `prop.date.box` | hoje, limpar, escolher, voltar à caixa | all (`change: PROPS`) |
| `<C-w>` `N` / `Space w N` | R P N BR BE CR CE Hm Pj2 | `window.new` | nova janela | web (tab), apple |
| `<C-w>` `T` / `Space w T` | R P N BR BE CR CE | `window.open.note` | abrir em nova janela | web (tab), apple |
| `<D-S-n>` | the above + X | `window.new` | nova janela | apple |
| `<D-o>` | the above + X | `file.open` | abrir arquivo | apple |

Pj = `project`, Pj2 = `projects2`, Cal = `calendar`, Se = `settings`, BkO = `books.overview`, Pn = `panel` (`row: link` = an issue link row or the `+ link` row, SPEC-PROJECTS §3.4), PE = `prop.editor` (an open property editor; `state.editor` = `text` | `combobox` | `date` | `grid`, plus `multi` and `empty`). Inside a box (`text`, `combobox`, `date`) every other printable key is text: the panel's keys never leak into an editor. In `projects2` the digits are permanent view keys `1`–`6` (SPEC-NAVEGACAO-PROJETOS §2, §4.11; amends SPEC-NAVEGACAO §2's one-release aliases); the reader's `H`/`L` stay `note.history.*` aliases of `nav.back`/`nav.forward`.

### 4.11 Project navigation (SPEC-NAVEGACAO-PROJETOS, owner 2026-12-11)

Every row and case is `change: PNAV` with all three clients in `changes_for` until each client's wave gates it (N1: views, digits, `v`, `R`, `Space P`, `Esc`, `g`-digit parsing; N2: `S-Tab`, the panel as a window; N3: Ciclo and the ruler, Relatórios keys; N5: `s g`, `s s`, Lista folds). Behaviour is in [`SPEC-NAVEGACAO-PROJETOS.md`](./SPEC-NAVEGACAO-PROJETOS.md); the computable parts are in `vectors/projnav`. Rows with a `state` win over the plain row.

| keys | context / state | command | label | wave |
|---|---|---|---|---|
| `1` … `6` | Pj2 | `project.tab` view=board / list / tree / cycle / roadmap / reports, immediate in every view (E12) | quadro … relatórios | N1 |
| `7`–`9` then digits | Pj2 | a count (`7j`, `71j`, `7]c`, `91c`); `1`–`6` never start one | | N1 |
| `v` | Pj2 | `project.views` (the view picker; notice once per device for one release) | visões | N1 |
| `]` `v` / `[` `v` | Pj2 | `project.tab.next` / `.prev`, the six with wrap | próxima / anterior visão | N1 |
| `R` | Pj2 | `project.tab` view=reports (transitional, notice *R agora é 6 · Relatórios*) | relatórios | N1 |
| `Space P k/l/t/c/r/g` | Pj2 | `project.open` view=board / list / tree / cycle / roadmap / reports | quadro … relatórios | N1 |
| `Space P b` | Pj2 | `project.open` view=cycle (D1: planning lives in Ciclo) | ciclo (planejar) | N1 |
| `Space P v` / `P p` / `P o` + letter | Pj2 | unchanged (overview, picker, vsplit) | | |
| `Space P` `p k l t c r g b v`, `Space P o` + letter | R P X BR BE CR CE N Hm Cal, `projects_model: 2` | the same tree from every shell context in a v2 book; v1 books keep `p b l s r i g` (`projects_model: 1`) | | N1 |
| `Space v s` | Pj2 | `project.note` (the project note's source; also `:nota` / `:note`); `:regras` / `:rules` = `project.rules`, `:adotar` / `:adopt` = `project.adopt` (command line and palette only) | nota do projeto (fonte) | N1 |
| `<Esc>` | Pj2 `selection: false, panel: false` | `noop` (consumed silently; never leaves the project) | | N1 |
| `<Tab>` | Pj2 `tab: reports` | `refuse` ("sem issue aqui") | | N1 |
| `h l H L v`, `1`-`6`, `[c`, `]c`, `g a` | Pn | `refuse` (the board's keys: they never reach it) | tecla do quadro | N1 |
| any other key without a row | Pn | nothing (`null`), and it never reaches the board either (§3) | | |
| `<C-w> h` / `l` | Pn `zoom: true` | `refuse` (full screen: no window beside it) | | N2 |
| `<C-w> h/j/k/l` | N `in_panel: true` + `dock` | toward the board's side `panel.focus`, else `pane.focus` (SPEC-QUADRO-VIVO §11 amended) | voltar ao quadro | N2 |
| `j k G q h l` / `<C-n> <C-p> <C-j> <C-k>` `↓ ↑` / `<CR>` / `<Esc>` | Pk (`picker`; `query`, `row: group`) | move, end, close, fold only with an empty query (text otherwise) / always move / run, or fold on a quarter header / `picker.clear` with a query, else `palette.close` | | N1 (`v` picker), N3 (cycle picker; gating on all three, 2026-12-18), N5 (grouping) |
| `<Esc>` | Pj2 `selection: true` / `panel: true` | `mode.escape` / `panel.close` (the ladder; never leaves the project) | limpar seleção / fechar painel | N1 |
| `g` digits `<CR>` | Pj2 | `cycle.goto` {n} (D4; one pattern row `["g", "{n}", "<CR>"]`, `{n}` = a digit `1`–`9` then digits; `g 4 2` is pending `g42`, never a which-key prefix of its own; `Esc` or another key drops it) | ir ao ciclo | N1 (parse), N3 (jump; gating on all three, 2026-12-18) |
| `<S-Tab>` | Pj2, Pn | as `<Tab>`: `panel.toggle` / `panel.focus` | painel lateral | N2 |
| `<C-w> l`, `<C-l>` | Pj2 `panel: true, dock: right` | `panel.focus` (D3: the panel is the window on its side) | ir ao painel | N2 |
| `<C-w> h`, `<C-h>` | Pj2 `panel: true, dock: left` | `panel.focus` | ir ao painel | N2 |
| `<C-w> j`, `<C-j>` | Pj2 `panel: true, dock: bottom` | `panel.focus` | ir ao painel | N2 |
| `<C-w> h/j/k/l`, `<C-h/j/k/l>` | Pn | `pane.focus` dir; toward the body's side (`dock`) `panel.focus` | janela / voltar ao quadro | N2 |
| `[` `c` / `]` `c` | Pj2 (outside Ciclo they open it) | `cycle.prev` / `cycle.next` {n: 1}; a count multiplies | ciclo anterior / próximo | N3 (gating on all three, 2026-12-18) |
| `[` `C` / `]` `C` | Pj2 | `cycle.prev` / `cycle.next` {n: 6} | 6 ciclos | N3 (gating on all three, 2026-12-18) |
| `g` `a` | Pj2 | `cycle.active` | ciclo ativo | N3 (gating on all three, 2026-12-18) |
| `c` / count + `c` | Pj2 `tab: cycle` | `cycle.pick` / `cycle.pick` {n} (= `cycle.goto` {n} without the sheet; E19; elsewhere `c` stays `issue.cycle`) | todos os ciclos | N3 (gating on all three, 2026-12-18) |
| `C` / `S` / `X` | Pj2 `tab: cycle` | `cycle.new` / `cycle.start` / `cycle.close` (E19) | novo / iniciar / fechar ciclo | N3 (gating on all three, 2026-12-18) |
| `L` `>` / `H` `<` | Pj2 `tab: cycle` | `cycle.plan` dir=in / out | planejar / devolver | N3 (gating on all three, 2026-12-18) |
| `J` `K` `x` `t` | Pj2 `tab: cycle` | `board.card.move` down / up, `card.advance`, `issue.type` | | N3 (gating on all three, 2026-12-18) |
| `h` / `l` / `t` | Pj2 `tab: reports` | `project.chart.prev` / `.next` / `project.chart.table` | gráfico / tabela | N3 (gating on all three, 2026-12-18) |
| `s` `g` | Pj2 | `project.group` {pick: true} (the grouping picker) | agrupar… | N5 (gating on all three, 2026-12-17) |
| `s` `s` | Pj2 | `project.filter.save` | salvar filtro como padrão | N5 (gating on all three, 2026-12-17) |
| `h` / `l` | Pj2 `tab: list` | `project.fold` close / open | dobrar / abrir grupo | N5 (gating on all three, 2026-12-17) |

New command ids: `project.views`, `project.filter.save`, `project.note`, `project.rules`, `project.adopt`, `picker.clear`, `cycle.new`, `cycle.start`, `cycle.close`, `cycle.plan`, `cycle.prev`, `cycle.next`, `cycle.active`, `cycle.pick`, `cycle.goto`. New expectations: `refuse` (consumed, shake + notice) and `noop` (consumed silently). New context: `picker` (Pk). New state: `tab: cycle`, `dock`, `projects_model`, `zoom`, `in_panel`, `query`, `row: group`.

**Legend per view** (the five keys the legend line shows, SPEC-NAVEGACAO-PROJETOS §1): Quadro `h l` · `x` · `Tab` · `a` · `/`; Lista and Árvore `j k` · `h l` · `Tab` · `a` · `/`; Ciclo `[c ]c` · `L H` · `h l` · `c` · `Tab`; Roadmap `h l` · `j k` · `Tab` · `+ −` · `/` (`project.zoom`; no client binds `z` there); Relatórios `h l` · `t` · `1–6` · `v` · `?`. `project.display` and `project.reports` keep their ids but no `projects2` row uses them. Collisions checked: `[` / `]` were already prefixes in Pj2 (`[v`, `]v`) and have no single-key meaning there; `g a` and `[c` / `]c` had no Pj2 meaning (the AI operator `ga` and the callout motions live in text contexts; the meaning change is E19); `g` + digit is free in Pj2 (`g1`–`g9` = `books.goto` exist only in the explorer and Início); `c`, `C`, `S`, `X`, `H`, `L`, `>`, `<` change only on the Ciclo view (E19); `S` was unbound in Pj2.

### 4.12 The quiet note (SPEC-QUADRO-VIVO §10.5, §11.1; owner 2026-12-11)

Every row and case is `change: NOTA` with all three clients in `changes_for` until each client's wave gates it (M1 web, M2 Apple, M3 TUI). Data: `spec/vectors/keymap` (33 cases); what the lines compute is in `spec/vectors/notaline`.

| keys | context / state | command | label |
|---|---|---|---|
| `Space v p` | Pn, R, N (TUI: Pn) | `issue.props.toggle`: open / close the properties grid | propriedades |
| `Space v c` | Pn, R, P, N, Cm | `comment.sheet.toggle` | conversas |
| `C` | R (new; Pn, Pj2, BR unchanged) | `comment.new`: the sheet opens with the composer | comentar |
| `C` | N | unbound for lumi: vim's change-to-end stays (`Space v c` then `C`) | |
| `j` / `k`, `g g` / `G` | Cm | `cursor.down` / `cursor.up`, `cursor.top` / `cursor.bottom` (threads in the list; the next / previous thread in a thread) | |
| `<CR>`, `l` | Cm | `comment.expand`: open the thread (or show / hide the resolved ones on that row) | abrir conversa |
| `h`, `<BS>` | Cm | `comment.back`: from a thread to the list | voltar às conversas |
| `x` / `r` / `C` | Cm | `comment.resolve.toggle` / `comment.reply` / `comment.new` | resolver / responder / comentar |
| `u` | Cm | `history.undo` (the last comment changeset) | desfazer |
| `f`, `?` | Cm | `hints.start`, `help.open` | dicas, ajuda |
| `<Esc>` | Cm | `comment.sheet.close`: focus returns where the sheet was opened from | fechar conversas |
| `<D-CR>` (web on macOS, Apple), `<C-CR>` (web), `<C-s>` (TUI) | Cm `composer: true` | `comment.send` | enviar |
| `<Esc>` | Cm `composer: true` | `comment.compose.leave`: the draft stays; a second `Esc` closes the sheet | sair e guardar o rascunho |
| any other key | Cm `composer: true` | text (the leader too; `Enter` is a new line; `@` opens the mention list, whose `↓ ↑ Ctrl-n Ctrl-p Tab Enter Esc` act on the list only) | |

New command ids: `comment.sheet.toggle`, `comment.sheet.close`, `comment.back`, `comment.compose.leave`. `z a` in `panel` (fold the secondary properties) is retired with the chips; the panel's `composer: true` rows of §4.10 / QV stay until each client moves its composer into the sheet, then they retire.

### 4.13 The panel body reads first (SPEC-QUADRO-VIVO §11 "Reading first"; owner 2026-12-12)

The panel's body opens in Reading; the editor mounts only on an explicit entry. Every row and case is `change: PANELREAD`; `changes_for` lists the clients that have not gated it (web and apple gate it since 2026-12-12; tui remains, its panel has no body editor). New state value: `row: body` (the panel cursor is on the body). New command id: `panel.body.read`.

| keys | context / state | command | label |
|---|---|---|---|
| `e`, `<CR>` | Pn `row: body` | `project.item.edit`: the editor, vim Normal, caret at the remembered spot or the last character of the first paragraph | editar |
| `i` / `a` | Pn `row: body` | `project.item.edit` `mode: insert` / `append`: the editor in Insert, before / after a remembered caret; at the default landing both write just after the first paragraph | inserir / acrescentar |
| `j` / `k` | Pn `row: body` | `cursor.down` / `cursor.up` (unchanged: the body is one row) | |
| `<Esc>` | N `in_panel: true` (idle Normal) | `panel.body.read`: back to Reading, the panel cursor on the body row | voltar à leitura |
| `<Esc>` | N (a pane's editor) | unbound for lumi (vim's) | |
| double click | Pn body | the editor in Normal at the clicked spot | |
| click on a link / a task box | Pn body (Reading) | follow / cycle, without entering the editor | |

`a` on a `field` row stays `prop.add` (§4.10). Read-only bodies refuse the entry keys with the read-only notice.

### 4.14 Enterprise pages of the admin panel (SPEC-ENTERPRISE §15.3, SPEC-ADMIN §2.10; 2026-12-14)

Five section jumps for the panel pages of the enterprise waves, same contexts and rules as §4.6 (`group: admin`, `clients: ["admin"]`). The allocation below is normative. The rows and cases landed with wave E3 (2026-12-14) under `change: ENT` and gated in the same change; `admin` being their only client, the marker went with it (§8.1). `g p` (policies) was reserved in §4.6 with this meaning; its page is the enterprise `politicas` page (it also hosts SPEC-ADMIN A5's settings). `g a`, `g h`, `g r` stay reserved.

| keys | contexts | command | page | notes |
|---|---|---|---|---|
| `g o` | admin.list, admin.detail, admin.audit | `admin.goto` section = `org` | `organizacao` | |
| `g m` | same | `admin.goto` section = `groups` | `grupos` | "membros e grupos"; `g g` is `gg` (`cursor.top`), so groups cannot be `g g` |
| `g x` | same | `admin.goto` section = `access` | `acesso` | the users × books matrix |
| `g v` | same | `admin.goto` section = `providers` | `provedores` | "pro**v**edores"; `g s` is sessions, `g p` is policies |
| `g p` | same | `admin.goto` section = `policies` | `politicas` | reserved since §4.6 |

Collisions checked against §4.6 (`g d u s b i f t l`, reserved `g a h r`) and the row keys (`d r e u y x`): none. The apps never see these contexts. Row actions on the new pages reuse §4.6 (`d` remove or revoke with the inline confirm, `y` copy the id, `Enter` open); privilege actions always go through the step-up confirm (SPEC-ADMIN §7.3), never a single key.

### 4.15 Account switcher (LUMI-363, 2026-12-21)

`Space u` opens the account switcher: the signed-in accounts grouped by server, with the cursor on the previously used account, so `Space u Enter` goes back and forth between two accounts. It is a list picker (context `picker`), not a context of its own.

| keys | contexts | command | label | clients | status |
|---|---|---|---|---|---|
| `Space u` | R P N V X BR BE CR CE Hm Pj Pj2 | `accounts.switch` | trocar de conta | all | `change: LUMI-363`, `changes_for: [apple, tui]` |
| `x` | Pk `query: false`, `row: account` | `accounts.signout` | sair da conta | all | same |
| `x` | Pk `query: true` | none (`null`: text) | | all | same |

- **`x` only asks.** `accounts.signout` opens the confirmation, with the cursor on Cancelar; no key signs out in one step.
- **`x` needs `row: account`.** `row: account` is true only while the cursor of the account switcher is on an account. On its "Adicionar conta" row, and in the view, cycle and grouping pickers, `x` keeps having no command. Every other `picker` key is unchanged.
- **One-letter leaf in the palette.** While a lone `Space` still opens the palette (§3, transition), a one-letter query is a search. `u` is the exception: it runs `accounts.switch` when it is the first key typed into an empty palette that the leader opened. A palette opened by ⌘K, by a click or by `Space Space` keeps `u` as search text, and so does a query that already has text.
- **Not pinned:** `settings` and `calendar` have no `Space u` row. In `reading` the leader stays suspended (E13).

Collisions checked: `Space u` had no row, no case and no entry in §3.1, and no client uses it as a leader key; `u` alone keeps its meanings (undo, half page, `books.link` on Início). `picker` had no `x` row. `g a` was not reused: it is the TUI's transitional accounts key (§6) and `cycle.active` in `projects2`. `s` on Início stays `accounts.open` (Configurações).

New command ids: `accounts.switch`, `accounts.signout`. New state value: `row: account`.

### 4.16 Settings of the open book (LUMI-362, 2026-12-21)

| keys | contexts | command | label | clients | status |
|---|---|---|---|---|---|
| `Space b` | R P N V X BR BE CR CE Pj Pj2 Cal | `books.settings` | configurações do livro | all | `change: LUMI-362`, `changes_for: [apple, tui]` |

- It opens the settings screen on the page of the focused pane's book, with the focus in the page, on the tab used last for that book, else the first. `,` opens the same screen (SPEC-SETTINGS §2). `Esc` returns to where it was pressed.
- It never needs a permission: without `vault.manage` the values are read-only.
- **One-letter leaf:** the palette rule of §4.15 applies to `b` as to `u`. `u` and `b` are the only two; a new one needs a row here.
- **No row:** Início and `books.overview` (no book is open; `p` there is `books.people`), `settings` (already open), `panel` and `comments` (the focused zone owns its keys). In `reading` the leader stays suspended (E13).

Collisions checked: `Space b` had no row, no case and no entry in §3.1, and no client uses it as a leader key (SPEC-LIVROS-SERVIDORES lists it only as an alternative that was not adopted). `b` alone keeps its meanings (page up, word back). `[`, `]` and the digits had no meaning in `settings` other than counts and `Space [` / `Space ]`. Tabs in the panel's admin (§4.6) use the same `[` / `]`.

New command ids: `books.settings`, `settings.tab`, `settings.tab.prev`, `settings.tab.next`. New state key: `book`.

### 4.17 The desktop app (Linux and Windows, 2026-12-22)

`desktop` is a client like the others. It has every row that the web has, except the `D-` chords and the transitional `R` of `projects2`. It also has Apple's `m` / `.` in `books.overview`. `window.new` and `window.open.note` open a real window. It has no old users, so it shows no transition notice (§6) and skips what is `transitional`.

| keys | contexts | command | label | stands for |
|---|---|---|---|---|
| `<C-S-p>` | R P X N V I BR BE CR CE Hm Pj Pj2 Cal Se BkO Pn Cm Rd | `palette.open` | comandos | `⌘K`; `Ctrl-k` is the pane above |
| `<C-S-n>` | R P X N I BR BE CR CE Hm Pj2 | `window.new` | nova janela | `⌘⇧N` |
| `<C-S-o>` | the same | `file.open` | abrir arquivo | `⌘O`; `Ctrl-o` is back |
| `<A-1>` … `<A-9>` | R X | `books.goto` n=1 … 9 | ir ao livro | `⌃⌘1` … `⌃⌘9` |
| `<C-S-h>` | I | `hints.start` | dicas | the web's, in Insert too |

- `⌃⌘Z` has no counterpart: `Space z` is zen.
- **Collisions checked:** none of these had a row on another client except `<C-S-h>`, with the same meaning. No row of any table uses Ctrl and Alt together, and none may (AltGr, below).

**Reading the keyboard.** What the person sees on the key cap is what counts.

- **Dead keys.** Outside text a dead key acts at once as its own character and does not join the next letter: on a Brazilian ABNT2 keyboard `´`, `` ` ``, `~`, `^` and `¨` are dead. `'` and `"` are dead only on US-International. In text, and while vim waits for a character (`r`, `f`, `t`), composing is left to the system, so `r` `´` `a` writes `á`.
- **AltGr.** Windows reports AltGr as Ctrl and Alt. When Ctrl and Alt together wrote a character that the plain key does not write, it is that character and not a chord: on ABNT2, AltGr+Q is `/` and AltGr+W is `?`, and both work as the lumi keys they are.
- **Chords** use the letter of the active layout. On a layout without Latin letters they use the key's position on a US keyboard.
- **Caps Lock** changes a letter (`j` to `J`), never a chord.
- **Input methods.** While an input method composes, every key is its own.

## 5. Deliberate exceptions

| id | exception | why |
|---|---|---|
| E1 | In `board.edit` and `canvas.edit` the capitals `H J K L` move the card / nudge the node; hover there is `gh` (elsewhere `K` is hover, except board Reading with a writable card focused, E17). | Vim lets a key change meaning by mode; it is documented, never silent. |
| E2 | In `board.edit`, `m*` is card metadata (`md` due, …; wave 2.5). Marks (`m{a-z}`) exist only in text buffers. | C17. |
| E3 | The TUI reader and split preview are read-only **vim buffers**: vim motions apply there (`j/k` move a cursor line, `w b e`, `H M L`, `y` yanks), and lumi-owned keys override them (`f F K gf - q Space gs gb <C-w>`, `Enter` on a link, `d/u` half page). Web and Mac readers scroll instead of moving a cursor, keep `b` = page up and `H/L` = note history. | The TUI has no pointer-free scrolling model other than a cursor. |
| E4 | The TUI canvas has no Edit mode (canvas.edit runs as canvas.read): it draws the canvas (pan, zoom, fit, `Tab` and spatial `hjkl` focus, `Enter`/`gf` open, `K` cards) and `g O` shows the outline; node edits stay on web and Mac. A selection exists from the start (the first node in reading order); `Esc` clears it, then `hjkl` pan. | SPEC-PARTE2 §6. |
| E5 | In the explorer, `y`/`p` duplicate and paste files (yazi), not yank text. | yazi convention. |
| E6 | `[` and `]` cycle books in the reader and explorer, but are motion prefixes in the preview and editor (`]]`, `]t`, `]l`, `]c`). | Books cycling predates the motions and is single-key where no motion exists. |
| E7 | Board `x` toggles done (Obsidian habit); canvas `x` cuts the node. `gt` toggles everywhere. | Q7. |
| E8 | `d`/`u` are half-page scrolls in reading contexts (less-style), operators/undo elsewhere; **amended** (SPEC-QUADRO-VIVO §12): board Reading (`BR`) writes cards, so `u` / `<C-r>` are undo / redo there. | Reading contexts have no text to operate on; board Reading does, and needs undo. |
| E9 | ⌘ chords (`⌘K`, `⌃⌘1–9`, `⌃⌘Z`) exist on web and Mac only. The desktop app has `<C-S-p>`, `<C-S-n>`, `<C-S-o>` and `<A-1>` … `<A-9>` instead (§4.17). | Terminals have no ⌘, and neither do Linux and Windows. `Ctrl-k`, `Ctrl-n` and `Ctrl-o` already have a meaning. |
| E10 | On web outside macOS, `Ctrl-f`/`Ctrl-b` are taken in reading contexts and the explorer only; browser find stays on the browser menu / F3, and in the editor `Ctrl-f` is vim's. | Q7 `Ctrl-f` page down. |
| E11 | In the project view (`project`) `:` opens lumi's command line (`cmdline.open`), as `Space ;` does. | The view has no vim buffer, and the owner asked for `:` ex commands there (projects v2, 2026-12-03); elsewhere outside the editor `:` stays unbound. |
| E12 | In the project view (`project`, and `projects2` since 2026-12-11) `1`–`6` pick the tab or view at once; a count starts with `7`–`9` and later digits continue it (`7j`, `71j`, `7]c`, `91c`). After `g`, digits are a cycle number and never pick a view (`g42⏎`). | Tab keys (owner, projects v2); counts keep working for long lists; no delayed key anywhere (D4, SPEC-NAVEGACAO-PROJETOS §6.3). |
| E13 | While a reading mode is open (`reading`) the leader is suspended: `Space` pauses and resumes, `Space Space` is unbound (the palette is ⌘K on web and Mac, or `Esc` then `Space Space`), digits `1`-`4` pick the mode (no counts), `-` is wpm down (not `explorer.open`), `r` is the ramp and `s`/`a s` are voice and summary. The leader and every reader key return on `Esc`. | A pacer needs one key that stops it at once (SPEC-LEITURA §6). |
| E14 | In the editor's Normal/Visual modes `f`/`F` stay vim's find-character; hint mode there is `Space h` / `Space H` (and `Ctrl-Shift-h` / `⌘⇧H` anywhere, insert included). `Ctrl-o`/`Ctrl-i` keep vim's jumplist inside the buffer and cross to the previous/next note only when the jumplist is exhausted (`state.jumps: false`). | A vim engine cannot lose `f{char}` or the jumplist; owner decision 1 in SPEC-NAVEGACAO §9. |
| E15 | A terminal sends `Tab` for `Ctrl-i`, so the TUI binds `nav.forward` to `Ctrl-i` only where `Tab` is free (reader, preview, project view); `Space ]` is its universal forward key. | Terminal key encoding. |
| E16 | On cards (`projects2` list and board, board Reading and Edit) `x`/`gt` advance the card's next task (`card.advance`) and fall back to concluir/reabrir only on a card with no task; in text contexts `x`/`gt` keep toggling done (amended by SPEC-QUADRO-VIVO §12). | A card's checklist is what moves its work (owner-validated prototype). |
| E17 | In board Reading `K` moves the focused writable card up, else it is hover; `g h` is always hover (LUMI-259; SPEC-QUADRO-VIVO §12). | `J` without `K` was a trap. |
| E18 | In the panel (`panel`) `x` and `r` are row-scoped by `state.row` = `field` \| `task` \| `comment`: `x` cycles the task / resolves the comment / concludes the field, `r` replies on a comment row and is `issue.release` on a field row; `C` writes a comment (SPEC-QUADRO-VIVO §12). | One list of rows, one "answer what is under the cursor" meaning. |
| E19 | In the Ciclo view (`projects2`, `tab: cycle`) `C` / `S` / `X` are `cycle.new` / `cycle.start` / `cycle.close`, `c` is the cycle picker (`cycle.pick`; a count + `c` is `cycle.goto`), `L` / `>` and `H` / `<` plan the issue into the cycle or back (`cycle.plan`); elsewhere `C` comments, `X` cancels a task, `c` is `issue.cycle`, `>` / `<` set / clear the parent, `H` / `L` move along the flow. In every `projects2` view `[c` / `]c` / `[C` / `]C` step the sprint ruler and `g a` is the active cycle (in text contexts `[c` / `]c` are the callout motions of §8.3 and `ga` the AI operator; the project view has no text to move over or operate on). | Ciclo plans by moving issues between its two columns and has its own verbs; comments stay `Space c` and the panel (SPEC-NAVEGACAO-PROJETOS §6.2, 2026-12-11). |

## 6. Transition (one release)

Old keys keep working for one release where they do not collide with a new meaning. Where they collide, the new meaning wins at once and the margin line's message slot shows a notice **once per key per device** the first time the key is pressed (never in zen). The release after removes the old behaviour and the notices.

| context | key | before | after | notice (pt-BR) |
|---|---|---|---|---|
| reader | `f` | page down | hint mode | *f agora é dicas · Ctrl-f desce* |
| preview | `Space` | page down | leader | *Space agora é líder · Ctrl-f desce* |
| reader, explorer, boards, canvas | lone `Space` | palette | leader (lone Space + 1000 ms still opens the palette) | *Space Space abre comandos* |
| editor | `\` leader | leader | `Space` (both work) | — |
| canvas.edit | `f` | add file node | hint mode (`af` adds a file) | *f agora é dicas · af adiciona arquivo* |
| canvas.edit | `a` | add text node | prefix `at af al ag` (the which-key popup lists them; double-click on empty space still adds text in Edit, and in Reading switches to Edit when the user may write — SPEC-PARTE2 §5a) | *at texto · af arquivo · al link · ag grupo* |
| canvas.edit | `d` | delete node | prefix: `dd` deletes, `x` cuts | *dd apaga · x recorta* |
| canvas (both) | `hjkl` with a node selected | pan | spatial focus (arrows still pan) | — |
| TUI explorer, reader | `ga` | accounts | accounts stay one release; then unbound (accounts are Início's group headers and `s` there, LUMI-144) | *contas agora em gb* |
| TUI board.edit | `Space` | toggle done | leader (`x` toggles) | *x conclui · Space é líder* |
| web, Mac | `gs` | — | sync details + agent activity | — |
| projects2 | `v` | next display (cycles) | the view picker (`1`–`6` go straight to a view) | *v agora abre as visões; 1–6 vão direto* |
| projects2 | `R` | reports drawer | alias of `6` (Relatórios), then free | *R agora é 6 · Relatórios* |

## 7. First-run keyboard profile

Asked once on first run (skippable; skipping means **Vim**), on web and Mac; the TUI is Vim only. A calm card: *"Como você gosta de escrever?"*

| profile | editor | shell | extras |
|---|---|---|---|
| **Vim** | modal (vim on) | full keymap | — |
| **Teclado padrão** | modeless (vim off) | `j/k`, `-`, `Space Space` still work; ⌘/Ctrl shortcuts are shown in the legend and menus | — |
| **Me ensine** | vim on | full keymap | the 90 s "Primeiro livro" tour (`-` → `j/k` → `Enter` → `i` and type → `Esc` → `Space Space` → `?`) and, for 7 days, the normal-mode safety hint: 4+ letters within 1.5 s that form no command show *"Você está no modo Normal · i para escrever"* once per session |

The profile is a per-device preference, changeable in Ajustes → Teclado.

### 7.1 The person's own key file

`~/.config/lumi/keys`, on the machine only: it is not synced, and no book can bring one. A client that supports it (desktop first) follows this format; one that does not ignores the file. UTF-8, at most 64 KiB (a larger file is not read at all), one change per line:

```
# a comment; so is a line that starts with "
leader ,
map reader,preview <leader>x zen.toggle
map * <A-j> cursor.down n=5
unmap reader q
```

- **`leader <key>`** sets the leader: one printable key that is not a digit and that no sequence begins with. It applies to the whole file, wherever the line is.
- **`map <contexts> <keys> <command> [argument=value …]`** gives the keys that command. The contexts are ids of §2 separated by commas, or `*`: every one except `editor.insert`, `palette` and `prop.editor`. Keys are written as in §1, without blanks between them; `<leader>` stands for the leader. The command is an id of `bindings.json`, with arguments that its rows use.
- **`unmap <contexts> <keys>`** takes the keys away.
- **Order.** A later line wins. A `map` also removes, in its contexts, the rows its keys begin and the rows that begin them, so that no key waits.
- **A bad line costs only itself.** The client lists, by line: an unknown context, key or command, a wrong argument, a printable key in a context that takes text, an `unmap` of nothing, a line that replaces an earlier one, and which keys a `map` hides.
- **Nobody locks themselves out:** `<C-S-p>` (desktop) always opens the palette and cannot be mapped.
- **Nothing in the file is run.** It names commands of the table and no program, path or text to type. Each command keeps its confirmation and its permission, and the rule on held keys (§3).

## 8. Conformance vectors

### 8.1 `keymap.cases.json`

```json
{ "id": "km.reader.f", "context": "reader", "keys": ["f"],
  "expect": { "command": "hints.start", "notice": "f agora é dicas · Ctrl-f desce" },
  "change": "Q7", "changes_for": ["web", "apple", "tui"] }
```

- `expect.command` is a command id from `bindings.json`'s command list, `"refuse"` (consumed: the focused zone shakes and shows a margin notice), `"noop"` (consumed silently), `"pending"` (the sequence is an unfinished prefix; `expect.pending` is what the legend shows, e.g. `"3g"`), or `null` (not bound: the key passes through to the browser, app or vim engine; in `panel`, and after a prefix outside the editor, it does nothing).
- `expect.args` must match exactly when present.
- `clients` limits a case to some clients (absent = web, Apple, TUI and desktop; never the admin panel). `desktop` is never in `changes_for`, a `change` without `changes_for` does not include it, and it skips `transitional: true` and every `notice`. `state` sets context state before the keys.
- `change: "Q7"` marks behaviour this package introduces; `change: "parity"` marks a client catching up. On the clients in `changes_for` (all listed clients when absent) runners run `change` cases **report-only** until the WP that implements them lands; that WP makes them gating in the same PR. A pass is not a reason to drop the marker (a no-op case already passes); the marker goes once every client gates on the case.
- `transitional: true` cases are deleted in the release after the transition.
- Each client maps its own action names to command ids in one table in its runner (web `ShellAction`, Apple `ShellKeymap` actions, TUI handlers).

### 8.2 `vim.cases.json`

```json
{ "id": "vim.textobject.127", "group": "textobject", "name": "daw takes the trailing space",
  "buffer": "alpha beta gamma", "cursor": { "line": 0, "col": 7 }, "keys": "daw",
  "expect": { "buffer": "alpha gamma", "cursor": { "line": 0, "col": 6 }, "mode": "normal",
              "register": { "text": "beta ", "linewise": false } },
  "source": "vim-9.1" }
```

- Lines and columns are 0-based; columns count UTF-16 code units. In insert mode the cursor is the insertion point.
- Engine options: `shiftwidth=4 tabstop=4 expandtab autoindent startofline nojoinspaces`, no clipboard mirroring, the unnamed register empty at start.
- `register` is the unnamed register after the keys, as Vim's `getreg('"')` (linewise text ends with `\n`).
- `source: "vim-9.1"` cases were generated by running real Vim 9.1 and checked against the TUI engine and replit-vim; `source: "lumi"` cases are lumi additions (markdown text objects `ih il ic ik iq i|` `if` and their `a` forms, motions `]] [[ ]1–]6 ]t [t ]x ]l [l ]c [c`, `g>`/`g<`, `gt`, `ga`) with hand-written expectations, all marked `change: "Q7"`.
- `xfail` lists clients known to diverge at authoring time (a real engine gap, not intended behaviour). Runners skip those for the listed clients and fail on an unexpected pass.

### 8.3 Markdown text objects and motions (normative)

| keys | inner | around |
|---|---|---|
| `ih` / `ah` | the lines under the heading up to the next heading of the same or higher level (subsections included); from the heading line or any line of the body | inner plus the heading line |
| `il` / `al` | the item's text after its marker (task box included in the marker) | the item lines with marker and nested children |
| `ic` / `ac` | the code lines of a backtick or tilde fence | the fence lines included |
| `ik` / `ak` | a link's label (the target when there is no label; the alias of `[[a\|b]]`) | the whole `[..](..)` / `[[..]]` / bare URL, never surrounding whitespace |
| `iq` / `aq` | the body lines of a callout (title line kept) or every line of a plain blockquote | including the `> [!kind]` line |
| `i\|` / `a\|` | the trimmed text of a table cell | the cell's leading pipe and padded content |
| `if` / `af` | the YAML body of the frontmatter, from anywhere in the note | including the `---` lines |

`ih ic iq if` and `ah al ac aq af` are linewise; `il`, `ik`, `ak`, `i|` and `a|` are charwise. `#` lines inside code fences are never headings. Outside a matching block every object is a no-op.

Motions: `]]`/`[[` next/previous heading (any level), `]1`…`]6` next heading of that level, `]t`/`[t` next/previous open task (lands on the task text), `]x` next done task, `]l`/`[l` next/previous link (wiki, markdown or bare URL), `]c`/`[c` next/previous callout. As operator targets `]]` is linewise exclusive. Operators: `g>`/`g<` demote/promote a heading (one `#`, levels 1–6) or indent/outdent a list item with its children by `shiftwidth`, with a count and `.`; `gt` toggles the task box on the line as a one-character ranged edit (a count toggles that many lines, skipping non-task lines); `ga{motion}` is the AI operator. Each object resolves in < 1 ms on a 5 000-line note (WP 1.5 DoD).
