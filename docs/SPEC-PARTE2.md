# Part 2: shared UX and format contract

Status: draft, 2026-11-24. Applies to web, Apple (macOS first) and TUI. The owner asked for all of this in part 2. Every client implements the same keys and formats; a deliberate difference must be listed in §9.

**Keys (Phase 3, 2026-11-26):** [`docs/SPEC-KEYMAP.md`](./SPEC-KEYMAP.md) is the single key allocation table for every surface and client, with its conformance vectors in `spec/vectors/keymap` and `spec/vectors/vim`. The key lists below describe each surface's behaviour; where one disagrees with SPEC-KEYMAP, SPEC-KEYMAP wins, and deliberate key differences are its §5 exceptions. **Look and motion:** [`docs/DESIGN-LANGUAGE.md`](./DESIGN-LANGUAGE.md) v3 (zero-chrome shell, rest states, zen mode).

## 1. Look and motion

- **Look:** modern, calm and dense where it helps. Use the theme tokens only. One prose system for rendered markdown (reader, split preview, live preview, hover preview, kanban cards, canvas text nodes).
- **Motion:**
  - Transitions run 120–220 ms on GPU-friendly properties: view changes (explorer ↔ reader ↔ editor), opening and closing a split, the floating explorer scale/fade in, the hover preview fade, kanban card moves and canvas pan/zoom easing.
  - Reduce Motion is the system setting plus an app setting. When it is on, there are no transforms; state changes stay perceivable as opacity dissolves of at most 100 ms or static highlights (DESIGN-LANGUAGE v3 §7.4).
- **Shell (Phase 3):** a 28 px margin line plus a mouse-only corner dock replace the top bar, note bar and status line; the interface auto-hides while writing (rest states awake/writing/idle) and zen mode hides everything but the page (DESIGN-LANGUAGE §8–§9).
- **"The app should feel alive"** (owner, 2026-11-24): spring-based motion (not linear), with these touches:
  - shared-element transitions: an explorer row grows into the opened note, and a link morphs into its hover card;
  - list items stagger in when the explorer opens;
  - hover lift and press scale on interactive elements;
  - a smooth cursor and caret, plus smooth scrolling;
  - a sync dot that breathes while syncing and pulses on a remote change;
  - a gentle flash on remotely edited ranges;
  - skeleton shimmer while loading;
  - panes and overlays that settle with a slight spring;
  - the mode pill morphing between vim modes;
  - toasts sliding and stacking.
- **Limits:** keep it fast, never blocking input (keys typed during an animation apply immediately), and stay under 220 ms for anything on the typing path.

## 2. Floating explorer (yazi-in-nvim) — the only navigation

**Owner decision (2026-11-24): the floating explorer is the main and only navigation.** The full-screen explorer column layout and the books sidebar are removed from every client.
- **Opening a book** (owner decision 2026-12-03, replaces "shows its last opened note"): setting **"Ao abrir um livro"** (per device, global; web Configurações → Geral, Mac Preferences → Geral, TUI `config.yaml` `on_book_open: root|last_folder|last_note`):
  - **Navegação na raiz do livro** (`root`, default): the floating explorer open at the book root, cursor on the first row, over a **quiet backdrop** (owner decision 2026-12-03, HOME2: the per-book home with its big title and recent list is **no longer a destination** — a book's recents live in Início, §2.1). The backdrop shows only the book's name, sync dot and note count, and a line of ways out (`-` explorador · `Esc` início · `gb` livros · `Space` comandos · `?` atalhos); an empty book says so (`a` cria uma nota).
  - **Navegação na pasta da última nota** (`last_folder`): the same, with the explorer in the folder of the book's last opened note (per book, per device) and that note's row selected; the root when there is no last note or it is gone.
  - **Última nota, no mesmo estado** (`last_note`): the full restore — the saved split layout with every pane's note and view mode (Reading/Live/Source/Board/Canvas) and the reader scroll positions; else the last note; else root navigation.
  - It applies however the book is opened: from Início (also reached with `gb` and the book chip), `[`/`]`, `g1`–`g9` or the palette. Deep links (§8) still open their exact target, and Início's Agenda / Calendário / Hoje / Nova nota open their surface instead of the explorer.
  - **No dead ends** (HOME2): with no note open, `Esc` (or `q`) on the backdrop goes back to **Início**; `Esc` inside the explorer still just closes the explorer (first `Esc` closes the overlay, the second leaves the book). A motion on the backdrop (`j`, `k`, `gg`, `G`, `Ctrl-d`/`Ctrl-u`, `l`, `Enter`) opens the explorer, the book's list. Closing the last note or pane (`q`, `Ctrl-w q`, `:q`) opens the explorer on that note's row over the backdrop, and so does any path that leaves the book with no note in view (a gone last note, a deep link to the book alone, a closed agenda, a server book's list finishing to load); only `Esc` on the explorer leaves the bare backdrop, which shows the book name, sync state, note count and the ways out (Mac 2026-12-03; web and TUI follow).
  - Web keeps the primary reader's scroll per note (`lumi.scroll.v1:<vault>`, local only, last 40 notes); secondary panes restore their note and view mode, not their scroll.

### 2.1 Início (launch view, owner decision 2026-12-03)

- **Launch:** a plain launch (web load of `/`, Mac app start, TUI `lumi` with no args) opens **Início**, not a note. Setting **"Ao abrir o lumi"**: **Início** (default) | **Última nota aberta** (the active book, fully restored as `last_note` above, whatever "Ao abrir um livro" says). Deep links (`#/b/<vault>/n/<note>`, `lumi://open?…`, `lumi open book/note`) always open their target. On the web Início clears the URL hash, so a reload stays on Início; a reload of a book URL is a deep link.
- **Content (HOME3, owner decision 2026-12-06: "muito poluído", make it minimal like the book backdrop).** Início reads like the quiet book backdrop (§2 "Navegação na raiz do livro"), with the same backdrop, type scale, spacing and motion, and nothing under Reduce Motion:
  1. **Title** "Início", in the big title style of the book backdrop. No greeting and no long date.
  2. **One status line**, in the backdrop's small monospace: an overall sync dot (the most urgent state over every account) and pt-BR label · `N livros` · `N tarefas hoje` (today plus overdue, not done). The tasks segment is shown only when N > 0. It is clickable and `t` opens the agenda (`agenda.open`, default book). The count comes from the same bounded, cached `agenda.read` reads as before (web: 3 in flight; cache reused while the feed head has not moved, ≤ 10 min, 2 min with no head). The page paints at once, and the count fills in later.
  3. **One list: the books**, in the device's **manual order** (LUMI-292, 2026-12-11: books.yaml order on Apple and the TUI, the persisted `sort` order on the web; never last opened). Each row is name · a badge only when it says something (*aberto*, the read-only seal, or a state other than up to date) · the access level when it is not full (§2.2) · last opened (relative, pt-BR) · `g<n>` (the book's stable number, same as `g1`–`g9`, not its position in this list), with the metadata right-aligned in monospace and the cursor row a soft accent block. **Grouping (LUMI-165, §2.2):** with one account (and no server groups) there are no headers. With more than one account the books are grouped under account headers (`user@server`, "Este aparelho" for local books; headers are not rows, the cursor skips them), the groups come in the order of their first book in the manual order, and each keeps the manual order inside. An empty device shows one line, "Nenhum livro ainda", with `a` cria um livro and "Ligar um livro de um servidor".
  - **Book actions (LUMI-144, owner 2026-12-07).** Under the list, one quiet line of three actions, in the same small monospace as the ways-out line: `a` Novo livro · `u` Ligar livro de um servidor · `s` Contas e servidores. They are not cursor rows (the list stays books only); each is clickable, labelled by hint mode (`f`) and runs from its key in context `home` and from the palette ("Novo livro" `books.create`, "Ligar livro de um servidor" `books.link`, "Contas e servidores" `accounts.open`). `books.link` opens the client's existing link flow (SPEC-LIVROS-SERVIDORES; the web, which cannot link a local folder, opens "Ligar livro" for a server book); `accounts.open` opens Configurações → Contas e servidores (SPEC-SETTINGS §2 section `accounts`). The filter never hides this line.
  - **Order and reorder (LUMI-144, one rule for every client since LUMI-292, 2026-12-11).** `J` / `K` (`books.move`) trade the book under the cursor with the previous / next book **of the same account group** (and server group, §2.2, when the server reports one) in the manual order (books of other accounts in between do not count; at the group's edge nothing happens), and the cursor stays on the book. The order is per device (books.yaml order, byte-identical between Apple and the TUI; the web keeps its own `sort`) and `g1`–`g9` keep their stable numbers from it. A move never reads or writes `last_opened_at`: last opened is shown on the row and never reorders it. While the `/` filter is active, `J` / `K` do nothing (a client may say so in a toast). A "recent" section, if a client shows one, is separate and read-only: it never takes `J` / `K`. Vectors: `spec/vectors/home/books-order.cases.json`.
  4. **Recents are not a section.** They live in the filter: `/` matches books and the last ~12 notes opened on this device, and note rows appear under the books, indented, showing kind icon · title · book. Storage and LGPD rules are unchanged (per device and account, never synced, cleared on sign-out).
  5. **One line of ways out** at the bottom, the same component as the backdrop's: `-` explorador · `Space` comandos · `/` buscar · `?` atalhos (`gb` is dropped here: it already is Início).
  - Removed from HOME2: the Hoje list with inline checkboxes, the Recentes section and its per-book filter, the large focused-book column and the quick-actions row. Each of those stays reachable through the palette and its own keys (`Space d a`, `Space d c`, `Space d h`, `Space Space`).
  - **Início is the only place to switch books** (LUMI-144, owner 2026-12-07): the dropdown book switcher under the chip is removed (§2 "Books"). `gb`, a click on the book chip, palette "Livros" / "Trocar de livro" and `h` at the explorer's book root open Início with the cursor on the open book's row (`books.open`).
- **Keys** (context `home`, SPEC-KEYMAP; HOME3): the **same motions as the explorer** over the single list: `j`/`k` with counts, `gg`/`G`, `Ctrl-d`/`Ctrl-u`. `Enter`/`l`/`e`/`i` open the book (following "Ao abrir um livro") or the note under a filter. `o` opens the book's last note in a split (a note of another book joins the current book as a cross-book pane, §3.1). `/` filters books and recent notes (case- and accent-insensitive; `Enter` keeps the filter, `n`/`N` walk matches, `Esc` clears). `h`/`Esc`/`q` clear the filter, then go back to the open book; the TUI keeps `q` = quit. `t` opens the agenda, `a` creates a book, `u` links a book from a server, `s` opens Contas e servidores, `m` opens the row menu, `f`/`F` start hint mode, `gb` puts the cursor back on the open book's row (clearing the filter), `g1`–`g9` open a book by its stable number (the same everywhere; the row's `g<n>` hint shows that number, not the row's position in this list), `[`/`]` cycle, `r` refreshes, `Space` is the leader as everywhere. HOME3 drops `Tab`/`Shift-Tab` (there is one section), `b` (no Recentes section) and the Hoje-item keys `x`, `gS`, `u`, `.`. **Back to Início** from anywhere: `Space g h`, palette "Início", `:inicio`, and `Esc` on an empty book.
- **Language:** every string on Início, the book chip and the empty book is pt-BR (English under the language setting) ("atualizado", "agora", "há 2 min", "Recentes", "explorador", "livros", "atalhos"); relative times use one shared formatter (agora · há N min · há N h · ontem · há N dias · `12 nov`).
- The full-screen books manager stays as "Livros e servidores" (SPEC-LIVROS-SERVIDORES §7, formerly "Gerenciar livros": accounts, sign-out, federation join), reachable from Início's row menu (`m`) and the palette; closing it returns to where it was opened from.
- **Opening the explorer:** `-` (editor normal mode, reader, empty home, boards and canvases in any mode), `<leader>e` (`Space e`), `:explore`, the corner dock and the margin-line crumbs (mouse; DESIGN-LANGUAGE §8.1–§8.2), and the palette.
- **Books** (owner decision 2026-12-04, replaces the explorer's books level: "a seleção de livros está ruim e estranha, talvez possa ficar em cima"). The explorer only navigates notes inside the book; the book chip at the top of the shell names the open book, and books are chosen on Início (§2.1; LUMI-144, 2026-12-07).
  - **Book chip.** The shell always shows the current book at its top edge (web: top of the shell, left; Mac: the window's toolbar/title area, leading; TUI: the first row): the book name, a dimmed `user@server` (or "este aparelho" for a local book), the read-only seal when the book is read-only for this account (§2.2) and the sync dot (the 7-state reducer). With no book open it says "Livros". It is one compact line, never a sidebar; clickable, with a hover state on web and Mac. **A click on the chip opens Início** (`books.open`), with the cursor on the open book's row.
  - **No book switcher** (LUMI-144, owner 2026-12-07; replaces the 2026-12-04 dropdown). There is no dropdown, top sheet or other menu of books anywhere. Switching books happens on Início (§2.1), which lists the books and carries the three book actions (Novo livro, Ligar livro de um servidor, Contas e servidores).
    - `gb` (`books.open`, every context that had it), the chip click, palette "Livros" / "Trocar de livro" and `h` at the explorer's book root all open **Início in the focused window** with the cursor on the open book's row and the filter empty (not focused: Início's letter keys stay commands; `/` filters). From Início itself `gb` clears the filter and returns the cursor to that row.
    - `[`/`]` keep cycling books directly from anywhere, without passing through Início (decision 2026-12-10: they are the fast path and the owner's habit), with the existing toast naming the new book. `g1`–`g9` keep opening a book by its stable number.
    - Opening a book from Início follows "Ao abrir um livro" (§2); `Esc` on Início goes back to the open book as before, so `gb` then `Esc` is a no-op round trip.
    - Hint mode (`f`/`F`) labels the chip as a shell target; activating it is the chip click.
    - Narrow screens use the same full-screen Início (no top sheet).
  - `[`/`]` still cycle books from anywhere.
- **Narrow screens** (phone, narrow window, small terminal): the overlay becomes a full-height sheet.
- **Overlay:** a centred overlay (about 80% × 80%) with yazi Miller columns and a preview, starting at the current note's folder.
- Keys inside it:
  - the usual explorer keymap (j/k/h/l, /, a, r, d, y/p, …);
  - `Enter` opens the note in the current pane;
  - `Ctrl-v` opens it in a vertical split and `Ctrl-s` in a horizontal split;
  - `Esc`/`q` closes it.
- Mouse: click selects, double-click opens, click outside closes.
- TUI: rendered as a bordered overlay box with the same keys.
- **Rename / move updates links (2026-12-02).** `r` (a new path or folder, or a plain note's new title, which renames its file) and every move (drag in the explorer, `m` in the TUI) run the `note.move` op (SPEC-OPS §7.8): the note moves and every link to it in the book (markdown links, wikilinks, embeds, canvas file nodes) plus its own relative links are rewritten in **one changeset**, undone together. When links change, a preview asks *"Atualizar N links em M notas"*, on by default with a checkbox to skip the rewrites (TUI: `y` move and update · `s` move only · `n` cancel). Attachments never move; heading renames do not rewrite links yet.

### 2.2 Access level, read-only seal and book groups (LUMI-165, 2026-12-10)

Every client shows, for each server book, what the signed-in account may do in it. Local books (`kind: local`) are always full access and show nothing.

- **Source.** `GET /api/vaults` (`role`, `can_edit`, `mirror`, `federation`), the feed's `hello` and `vault.access` (`role`, `can_edit`; SPEC-LIVROS §3.5). A `vault.access` event updates the row, the chip and every open pane of that book live (a pane that becomes read-only switches its sockets to read tickets, CRDT protocol). Nothing is cached beyond the book record the client already keeps; sign-out wipes it with the rest.
- **Access level** (one word, derived in this order; the first match wins):

  | condition | level (pt-BR / en) | shown on the Início row |
  |---|---|---|
  | `mirror: true` | `espelho` / `mirror` | the seal, with "espelho" |
  | `can_edit: false` and `role` = `Commenter` | `comentários` / `comments` | the seal + "comentários" |
  | `can_edit: false` | `leitura` / `read` | the seal |
  | `role` = `Admin` (or the book's owner) | `admin` | nothing (full access) |
  | otherwise | `edição` / `edit` | "edição" |

  The custom role's own name (`role`) is shown in the row menu (`m`) and in the book's Pessoas tab, never instead of the level word, so custom roles never leak odd labels into the list. A role the client does not recognise falls back on `can_edit`.
- **Read-only seal.** A lock glyph (SF Symbol `lock.fill`, web `lock` path, TUI `🔒` or `RO` under the ASCII glyph set) in the `ink-3` tone, with the accessible label "Somente leitura" / "Read-only" (mirror: "Espelho de <home> · somente leitura"). It appears on the Início row, on the book chip (§2 "Books"), in the pane header of a cross-book pane of that book (§3.1) and in the explorer's root crumb. It is the same component everywhere. Writing keys in a read-only book are not hidden: they answer with the existing read-only toast.
- **Groups.** Início groups books under headers only when there is more than one group to show (§2.1 item 3):
  1. by **account** (`user@server`; "Este aparelho" for local books) when the device has more than one account;
  2. inside an account, by **book group** when the server reports one (`group: {"kind":"personal"|"group"|"org","name"}` on the vault, organization model LUMI-155/159, not served yet): "Pessoais", the group's name, "Organização", in that order. Until the server sends `group`, no second level is drawn; clients MUST ignore an unknown `kind` (treated as no group).
  Headers are not cursor rows; `j`/`k` skip them, hint mode does not label them, the filter matches the header text too (a match shows the whole group). The TUI draws the same headers as dimmed lines.
- **Keys.** None new: `m` on a row shows "Acesso: <level> (<role>)" as a read-only line at the top of the menu.

## 3. Splits (multiple notes)

- The note area is a tree of panes, each holding a note (reader or editor) or a preview.
- **Commands:**
  - `:vsplit [note]`, `:split [note]`, `Ctrl-w v` and `Ctrl-w s` split the current note;
  - `Ctrl-w q` / `:q` closes the pane (the last pane closes the note);
  - `Ctrl-w o` keeps only the current pane;
  - `Ctrl-w =` equalises;
  - `Ctrl-h/j/k/l` and `Ctrl-w h/j/k/l/w/p` move between panes (already shipped).
- The source+preview split shipped earlier is one kind of pane pair.
- **History, panel, windows** (owner 2026-12-06, [`SPEC-NAVEGACAO.md`](./SPEC-NAVEGACAO.md)): every pane has its own back/forward history (`Ctrl-o`/`Ctrl-i`, `⌘[`/`⌘]`, `Alt-←/→`, mouse buttons; a new split starts with a copy of its source pane's history); a floating side panel previews a card or issue; new windows start calm with their own layout.
- **Following links:**
  - `gf` or `Enter` on a link opens it in the current pane;
  - `Ctrl-w f` or `Ctrl-w Enter` open it in a vertical split;
  - `Ctrl-w F` opens it in a horizontal split;
  - mouse: Cmd/Ctrl-click opens in a vertical split and Shift-Cmd/Ctrl-click in a horizontal split.
- Each pane has its own live session. Two panes on the same note share one session/doc.
- The layout is remembered per book, per device.
- **Zoom (tmux-style focus/unfocus)** (owner, 2026-11-25):
  - `Ctrl-w z` (and `:zoom`) toggles the focused pane between filling the whole note area and returning to the exact previous layout. The mouse does the same with a zoom button in the pane header, or a double-click on the header.
  - While zoomed, the other panes are hidden (not closed). A "zoomed" badge shows in the pane header and the status line.
  - Moving to another pane (`Ctrl-h/j/k/l`, `Ctrl-w w`) or opening a split unzooms first.
  - The zoom state is not persisted.
  - The zoom animates (shared-element grow/shrink) and is instant under Reduce Motion.
- **Click-to-focus:** the first click or tap anywhere in a pane focuses it and also performs the click (no "first click only focuses" dead clicks). On macOS this means accepting first mouse in pane content views.
- **Opening in a split from the explorer by mouse** (owner, 2026-11-25), besides `Enter` / `Ctrl-v` / `Ctrl-s`:
  - each hovered or selected row shows small inline actions: Open, Open right, Open below;
  - the right-click menu has the same three items;
  - dragging a note row onto the left, right, top or bottom edge of a pane drops it into a new split on that side, with an edge highlight while dragging;
  - the footer hints are clickable.

### 3.1 Cross-book panes (owner, 2026-12-03)

A pane can hold a note of **another book** the user can open (any account on this device). The open book does not change.

- **Opening one:** "beside" on another book's note — `o`, `Ctrl-v` / `Ctrl-s`, Cmd/Ctrl-click — on Início (Hoje, Recentes) and in the calendar's *Todos os livros* mode (`b`) opens it in a split next to the current pane. `Enter` / `O` / a plain click keep opening that book (the app moves there). From Início the "current pane" is the current book's opening (§2.1 `o`); with nothing to sit beside (no saved layout, no last note) the other book opens instead.
- **Chip:** the pane header shows a small chip with the other book's name (book icon + name, accent hairline), so it is never mistaken for a note of the open book.
- **The pane's own book:** everything inside the pane uses the pane's book, never the open one — the live session and presence (sessions are keyed by `(vault, note)`; the account is the one that holds that book), the read-only rule (viewer/mirror books), link resolution (`gf`, `Enter`, clicks, `Ctrl-w f/F`, `:vsplit name`), the hover card, transclusions, task statuses and the project/issue views. Following a link inside the pane keeps the pane in its book; a split made from it (`Ctrl-w v`) is a cross-book pane of the same book. Opening a note of the open book into it (explorer `Enter` with the pane focused) turns it back into an ordinary pane.
- **Primary pane:** the open book's note always fills the primary pane; a cross-book pane is never promoted. Closing the primary when only cross-book panes are left, `Ctrl-w o` on a cross-book pane, or opening another book's note "here" in the primary pane opens that note in its own book (as `Enter` would).
- **Persistence:** the saved layout (§3, per book, per device) stores the pane's vault (web: `PaneLeaf.vault`, absent for the open book). On restore a cross-book pane stays while its book is still on this device; it closes once its note is known to be gone (that book's list loaded) or the book leaves the device (revoked, unlinked, signed out). Other books' note lists are loaded only while a pane needs them, kept in memory only and dropped with the pane (LGPD).
- Commands that act on "the book" (new note, templates, projects `Space P`, the explorer) keep acting on the open book.
- TUI: not applicable (no panes).


## 4. Hover link preview

- Hovering a note link (internal markdown link or `[[...]]`, if supported) for about 350 ms shows a floating card: the rendered note (first ~40 lines, scrollable), title, folder and updated time.
- Actions on the card: open, open in split, close.
- Keyboard: `K` on a link (vim's "hover") opens the same card. `j/k` scroll it, `Enter` opens, `Ctrl-w f` opens in a split, `Esc` closes. In board and canvas Edit the capitals move things, so hover there is `gh` (SPEC-KEYMAP E1).
- External links show a URL card only, with no fetch.
- Content always goes through the shared sanitizer.

### 4.1 Hover card lifecycle (normative, LUMI-179, 2026-12-10)

Owner reports (2026-12-07): the card stayed on the new screen after a click, stuck after scrolling, and two cards (old and new link) showed at once. These rules close every one of those paths. Vectors: `spec/vectors/hover/lifecycle.cases.json` (event sequence → the visible card or none), consumed by web (vitest, fake timers), Apple (`swift test`) and the TUI (the `K` subset).

- **One owner, one card.** Each window has exactly one hover controller (web `HoverController`, Mac `AppState`, TUI the model's `hover`), and it holds at most **one** card. Every path that shows a card (pointer intent, `K`, `gh` on boards and canvases, hint activation of a link with `K`) goes through it. Showing a card for link B while A's card is shown or pending **replaces** A in the same frame: there is never a frame with two cards, and A's pending timer is cancelled. The shown card and the controller's "shown link" are one value (derive one from the other; never two fields that can drift).
- **States:** `idle → pending(link) → shown(link) → closing(grace) → idle`. `pending` starts when the pointer enters a link (timer: the hover delay, default 350 ms); leaving the link while `pending` returns to `idle` (no card). `shown` → `closing` when the pointer leaves both the link and the card; `closing` lasts the **grace** (300 ms) and returns to `shown` if the pointer re-enters the link or the card. A **safe triangle** from the pointer to the card's near edge counts as "inside" while moving towards the card.
- **Close at once** (no grace; any exit animation ≤ 80 ms, none under Reduce Motion) on any of:
  1. activation of **any** link or card action: click, `Enter`, `gf`, Cmd/Ctrl-click, `Ctrl-w f`/`F`, the card's own Abrir / Abrir ao lado (close first, then route);
  2. navigation: note or book change, history back/forward, pane switch or close, view-mode change, Início, deep link;
  3. **scroll** of the anchor's scroll container or of any ancestor of it, or of the pane holding the card (capture listener; a move of more than 4 px). Scrolling **inside** the card (`j`/`k`, wheel over the card) is not a close;
  4. a **keydown** that is not one of the card's keys (`j`, `k`, `Enter`, `Ctrl-w f`, `Ctrl-w F`, `Esc`; modifiers alone are ignored), which then runs normally; typing in the editor always closes;
  5. `Esc` (consumed: it closes only the card);
  6. pointer down anywhere outside the card (the click then does what it would);
  7. window blur, `visibilitychange` to hidden, app deactivation;
  8. the anchor element leaving the DOM/view tree (re-render, live remote edit that removes the link) or moving offscreen;
  9. another layer opening: explorer, palette, command line, modal, sheet, settings, hint mode, the floating panel taking focus.
- **Pointer moving to another link** while a card is shown: the new link starts its own `pending`; when it fires, the card is **replaced** (rule 1). If the previous card closed less than **150 ms** ago (handoff window), the new card shows at once instead of waiting the delay. The old card never lingers while the new one waits: leaving the old link and its card starts `closing` as usual.
- **Keyboard-opened card** (`K`, `gh`): ignores pointer leave and the grace; it closes only on the close-at-once list above, on `Esc` and on a second `K`/`gh` (toggle). The pointer entering another link does not replace it (no pointer intent starts while a keyboard card is shown).
- **Focus.** The card never takes keyboard focus from the editor or reader: its keys (`j`, `k`, `Enter`, `Ctrl-w f/F`, `Esc`) are routed to it while it is shown, everything else follows rule 4. Assistive tech: the card is announced as a non-modal tooltip (`role="tooltip"`, `aria-describedby` on the link) and its actions are reachable by hint mode while it is the topmost layer (SPEC-NAVEGACAO §3).
- **Timers** are injectable on every client (tests never use real time); the delay comes from `editor.hover-preview` (on/off) and, once Wave B lands, the delay setting (150–1000 ms, default 350).
- **TUI:** there is no pointer intent; the `K` card follows the keyboard-card rule and closes on every navigation, view switch, scroll of the reader and `Esc`.

## 5b. Key rule: `-` always opens the explorer (owner, 2026-11-24)

`-` opens the floating explorer everywhere, including a focused canvas or board in any mode. Canvas zoom moves off `-`:
- zoom in: `+`, `=`, `zi`, ⌘/Ctrl-`+`;
- zoom out: `_`, `zo`, ⌘/Ctrl-`-`;
- fit: `0` or `zf`;
- pinch and ⌘/Ctrl-wheel are unchanged.

## 5a. Modes for structured notes (owner, 2026-11-24)

Kanban and canvas notes have three modes, like markdown notes: **Reading | Edit | Source**.
- **Reading is the default** when a note opens.
  - Text never changes in Reading: you can navigate, pan/zoom, scroll, follow links (`Enter`/`gf`, `Ctrl-w f`), use `K` hover cards and hint mode `f`, and focus cards/nodes with `Tab`/`j/k`. On a canvas with a node focused, `hjkl` move spatial focus to the nearest node in that direction; with nothing focused they pan (arrows always pan). On a canvas there is no drag, no move, no delete.
  - **Kanban exception (owner, 2026-12-02):** moving a card and toggling its checkbox are explicit gestures, so a board allows them in Reading too: drag a card between or within columns, `H`/`L`/`J` and Shift-arrows move the focused card (`K` is the hover card in Reading unless a writable card is focused, where it moves the card up; `g h` is always hover; amended by SPEC-QUADRO-VIVO §12, E17), and `x`/`gt` or a click on the checkbox (when the board shows it, §5) toggle it. Each is one card op and one undo step (`u` in Edit, or the pane's undo). Editing text, adding, deleting and archiving cards, and lane changes stay in Edit. "Nothing changes by accident" now reads: nothing changes without an explicit gesture.
- **Edit** is today's interactive Board / Canvas. Enter it with `i`/`e`, ⌘/Ctrl-E or the switch (on a canvas the user may write, also a double-click on empty space, the gesture that creates a card in Edit); `Esc`/`q` (with nothing selected) returns to Reading.
- **Source** is the raw markdown/JSON in the vim editor.
- The mode switch uses the same segmented control and keys as markdown (Reading | Live | Source ↔ Reading | Edit | Source). The last mode per note kind is remembered per device, but opening always starts in Reading unless the user changed the "open notes in" setting. A note just created from the explorer (`a name.canvas`) opens in Edit (owner report, 2026-12-01): an empty canvas has nothing to read.

## 5. Kanban (Obsidian Kanban compatible)

- A note whose frontmatter has `kanban-plugin: board` (or `basic`) is a board. lumi adds no frontmatter to boards, except the optional `lumi-flow` key of a flow board (amended by SPEC-QUADRO-VIVO §2.2; invisible to Obsidian Kanban's columns). Each `## Heading` is a column, and each list item `- [ ] card text` / `- [x] …` under it is a card. Nested lines belong to the card.
- Keep the plugin's trailing `%% kanban:settings ... %%` block untouched, except for the allow-listed keys `board.settings.set` writes (one key at a time, the other keys byte for byte; SPEC-OPS §7.5). Unknown content is preserved byte for byte.
- **Done is the lane (owner, 2026-12-03).** Cards hide their checkbox by default on every client (web, Mac, TUI board view): moving a card into the `**Complete**` lane checks it and moving it out unchecks it (`card.move`). Checked cards keep the dim + strike style either way.
  - Per board, **"Mostrar caixa de concluir"** (toolbar ⋯; a menu checkbox) shows the checkbox again. It is stored in the settings block as the plugin's own `"show-checkboxes": true`, so Obsidian honours it too; absent or `false` = hidden. Turning it on is one `board.settings.set` op and one undo step (an explicit gesture, so Reading allows it like moves); turning it off writes `false`, and a board that never had the key stays untouched.
  - The keys stay: `x`/`gt` toggle the focused card's done state even while the checkbox is hidden (Reading too). The card detail panel has **Concluir** / **Reabrir** in its header (the Mac's "Concluir" header); the round check beside the title follows the setting.
  - The TUI board view draws `•` before each card and `☐`/`☑` only with the setting on (`lumi board settings set <book>/<note> show-checkboxes true|false`).
- **Views:** a Board view (default for kanban notes) and Source (the markdown). A toggle switches between them.
- **Board keys:**
  - `h/l` column, `j/k` card;
  - `H/L` move the card to the previous/next column, `J/K` move it down/up;
  - `a`/`o`/`O` new card (quick add: `Enter` adds and keeps the field open, `Shift-Enter` new line, `Esc` closes), `A` new column, `Enter` (or a click) opens the card detail panel (Concluir/Reabrir, title, due/time, priority, tags, people, estimate, body, subtasks, arquivar, excluir; every field change is one card op, one undo step), `i` edits the card text inline, `x` toggle done (`gt` is the same everywhere; works with the checkbox hidden), `dd` delete (inline confirm);
  - `/` filter, `r` rename column, `<`/`>` move column, `u`/`Ctrl-r` undo/redo;
  - counts (`3j`, `2L`), `gh` hover, `m*` card metadata (wave 2.5), `gw` swimlanes (allocated, deferred). Full list: SPEC-KEYMAP §4.
- **Mouse:** drag cards between and within columns (Reading and Edit, §5a), and drag columns (Edit); a click (or Enter) opens the card details in Edit, `i` edits the card text inline.
- **Dates (SPEC-DATES, 2026-12-02):** card chips show the due date (and time), ⏳ scheduled, 🛫 start, 🔔 reminder, 🔁 recurrence and priority; the raw tokens stay in the text. The detail panel edits Prazo (date + time), **Repetir** (a Tasks rule, `date.set recurrence`) and **Lembrete** (date + time, `date.set remind`, written `(@YYYY-MM-DD HH:MM)`); the first reminder a user sets asks for notification permission. Concluding a recurring card inserts its next occurrence above it in the same op. The toolbar adds **Vencendo** (due today … +7 days, not done) and **Atrasados** (past due, not done) filters, and **Calendário** shows the board's cards on the shared month/week calendar (tinted by lane; a drop on another day or hour is `date.set` on the card, a move gesture, so Reading allows it).
- Every change is a minimal ranged edit of the markdown text (CRDT-safe). A move is a delete plus an insert in one transaction.
- **TUI:** board view with columns side by side and the same keys. Lanes show their card count (and `n/limit` with a WIP limit, flagged when over), cards their status glyph, a title wrapped to three lines, dim chips (due with overdue/soon tone, scheduled, start, reminder, recurrence, priority, tags, estimate, assignees) and a subtask count; lanes that do not fit scroll sideways with `‹ ›`, `za` folds a lane (view only), the archive count shows in the footer. `Enter`/`K` on a card without a link open its detail card (`x` concludes, `i` edits); a click focuses a card and a drag to another lane moves it.

## 6. Canvas (JSON Canvas 1.0)

- Files ending in `.canvas` follow the open JSON Canvas 1.0 spec (jsoncanvas.org), as used by Obsidian. They hold nodes (`text`, `file`, `link`, `group`) with x/y/width/height/color, and edges with from/to node+side, label and color.
- **Server:**
  - Books may hold `.canvas` files next to `.md` notes, with the same id/path rules. The `path` may end in `.md` or `.canvas`.
  - Canvas files have no frontmatter. They sync through the same CRDT (Y.Text holding the JSON), so the protocol rules (ranged ops, epoch) apply.
  - Clients rewrite only the changed JSON span when they can. Otherwise they replace the minimal differing range (common-prefix/suffix diff), never the whole text when only part changed.
- **View (web, macOS):**
  - Infinite board with pan (space+drag, trackpad scroll, arrows, or `hjkl` with nothing selected; in Edit a drag on empty space draws a marquee selection, in Reading it pans) and zoom (pinch, Ctrl/Cmd+wheel, `+`/`=`/`zi`, `_`/`zo`, `0`/`zf` fit; `-` always opens the explorer, §5b). Nodes render as cards: text nodes get the shared prose renderer, file nodes embed the note preview, link nodes show a URL card, groups are labelled frames. Edges are curved with arrows and labels.
  - Edit: move/resize nodes, add nodes with the `a` prefix (`at` text, `af` file, `al` link, `ag` group) or a double-click on empty space, add a file node from the floating explorer, connect edges by dragging from a side handle (dropped on empty space it creates a text node there plus the edge, one transaction), a floating add bar (Texto, Nota…, Link, Grupo, Imagem) and a selected-node bar (cor, editar, abrir, excluir), moves and resizes snap to a 20-unit grid (Alt frees them), node content is clipped to the node's box and scrolls inside a selected node, a text edit commits once on Esc / click-out, `dd` deletes and `x` cuts the selected node (Backspace/Delete delete at once; `u` restores), edit text inline, colors via `c1`–`c6`/`c0` or a palette.
  - Empty canvas (no node, valid JSON): a calm centred message, pt-BR, same copy on web and macOS. Reading on a canvas the user may write: **Canvas vazio** · *Aperte `e` ou dê um duplo clique para editar* and an **Editar** button. Edit: **Canvas vazio** · *`a` ou duplo clique cria um cartão · `f` adiciona uma nota*. Read-only (Viewer, mirror, not live yet): **Canvas vazio** only. Only the button takes the pointer.
  - Legend: in Reading the line starts with `e` edit; in Edit with `a` new card.
  - Dates (SPEC-DATES §3.5): a text node with a date token (or a file node pointing at a daily note) shows a small date chip on its top edge (overdue in red, done struck through). Edit's add bar has **Linha do tempo**: `canvas.layout {algo: "timeline"}` over the selection (2+ nodes) or the whole canvas, columns by date, rows by colour, one undo step.
  - Keys: `Tab`/`Shift-Tab` cycle nodes, `hjkl` move spatial focus while a node is selected, `H/J/K/L` or Shift-arrows nudge it, `Enter` edit or open, `gf` opens a file node, `Ctrl-w f` opens it in a split, `f` is hint mode.
- **TUI (2026-12-04):** the canvas is drawn in the terminal, read-only. Nodes are boxes at their scaled positions (text nodes show a wrapped markdown snippet, file nodes the note's title and first lines, link nodes the host and URL, groups dashed frames with their label), edges are box-drawing elbows with arrowheads and labels, colours follow the node and edge colours (presets and hex, degraded to 256 / 16 colours, none under NO_COLOR; the selection is a heavy border, so it reads without colour). Pan: arrows, `hjkl` with nothing selected, `Ctrl-d`/`Ctrl-u`, a mouse drag on empty space, the wheel (Shift: sideways). Zoom: `+`/`=`/`zi`, `_`/`zo`, Ctrl-wheel; `0`/`zf` fit, `zz` centres the selection. `Tab`/`Shift-Tab` cycle in reading order and `hjkl` move the selection spatially; `Esc` clears it. `Enter` opens a file node (`Ctrl-w f` in a split) or a link, frames a group, or shows a text node's card; `K` shows the note's hover card, the URL card or the node's own card; a click selects, a double-click opens. An info line shows the selection, the nodes off screen per direction and the zoom. `g O` toggles the outline (groups → nodes, edges listed), also shown when the pane is too small to draw in. Editing stays on web and Mac (`i` says so; `zv` shows the JSON).

## 7. Rendered markdown

- One prose system (web `app.css` is the reference), refined further: typography, spacing rhythm, code, tables, callouts, tasks, footnotes, images, embeds.
- Kanban card text and canvas text nodes use the same system.

## 8. Opening the GUI from the terminal

- `lumi open [<book>[/<note-path>]]` (TUI CLI):
  - On macOS it opens the Lumi app through the URL scheme `lumi://open?server=<url>&account=<user>&vault=<uuid>&note=<id>` (or `lumi://open?path=<local book path>&note=<rel path>`). It falls back to the web URL when the app is missing.
  - On Linux and Windows it opens the web client URL for the book/note in the default browser.
  - `lumi open --web` forces the web.
- **The Apple app registers `lumi://`.** It validates every parameter (known account and book only, no path traversal; unknown ⇒ shows an error, never auto-adds accounts or servers) and opens the book/note.
- **Loose files** (owner 2026-12-06, SPEC-NAVEGACAO §7): `lumi open <path>` takes a file or folder path (`./`, `/`, `../`, `~/`, or an existing `.md`), `--book` forces the old meaning; on macOS it uses `open -a Lumi <path>`, and `lumi://open?file=`/`dir=` are always confirmed. A loose file opens in a bookless window and never registers a book.
- **Web:** routes `/#/b/<vault>/n/<note-id>` (or the existing router's equivalent) deep-link to a note.

## 9. TUI parity

The TUI gets, terminal-natively:
- the floating explorer;
- splits (vertical/horizontal panes of notes);
- a built-in editor with the same vim engine semantics as far as practical (modes, motions, operators, text objects, registers, `.`, undo), with `$EDITOR` still available via `:edit!` or a setting;
- a reader and a source+preview split;
- the hover-card equivalent via `K`;
- the kanban board and the canvas (drawn, read-only; the outline on `g O`);
- in-TUI account management: login form, account list, sign-out, server add/remove;
- a books screen with the sync status;
- `lumi open`;
- zen mode (the legend and status line hide and return while a key prefix is pending or on `?`).

Key-level differences (the TUI reader as a read-only vim buffer, the read-only drawn canvas) are SPEC-KEYMAP §5 exceptions E3 and E4.

The TUI sync remains REST 3-way `/diff` with epoch checks (no live WS) unless a later wave adds it.

## 10. Admin login with a user account

- Server admins are regular users flagged `server_admin` (migration 0009). The flag is granted with the CLI `lumi-server admin grant|revoke <username>`. The first-boot bootstrap admin gets it.
- **Panel login** offers username + password (default tab) and a token tab (`lpa_`).
  - Username + password goes to `POST /admin/v1/session` with `{username, password}`. It is verified with the same bcrypt, lockout and failed-login accounting as the public login, requires `server_admin`, and is audited (`admin.session.create` / `admin.login_failed`).
  - It returns a short-lived admin session token (`lps_…`, stored hashed, TTL ≤ 12 h, revocable, listed with tokens).
- The BFF still holds the token server-side; the browser gets only the `__Host-` cookie.
- Rate limiting and lockout apply per IP and per user. Generic errors never reveal whether the user exists.
- A locked account answers `423 {"error":"account_locked","retry_after"}` with `Retry-After` only to a server admin who gave the right password. Everyone else (wrong password during the lock, non-admin, disabled, unknown) gets `401 invalid_credentials` (SPEC.md "Auth & sessions").

## 11. Zen mode (Phase 3, owner 2026-11-26)

"Modo zen" on all three clients: no bar, legend, status line or dock; on the Mac even the traffic lights hide (like iTerm2's hidden title bar). The top-left hot corner reveals the traffic lights and the corner dock, which hide again about 600 ms after the pointer leaves. Toggles: `:zen`, palette "Modo zen", `<leader>z`, Mac View menu ⌃⌘Z; persisted per device. Contract: DESIGN-LANGUAGE §9; timing vectors in `spec/vectors/rest`.

## 12. Later in part 2 (not in the first batch)

- One-way mirror between servers (follow a book read-only for backup/publishing).
- Sealed (end-to-end encrypted) books.
- Apple: auto-logout on 4401/expired session; remote cursors (yswift relative positions).

## 13. Sugestões no editor (Phase 3, owner 2026-12-01)

"Intellisense" in the note editor: a small popup of completions while typing. Web first; the Mac mirrors this contract. The TUI edits in `$EDITOR` and has no equivalent.

**When it opens.** Only while text is being typed: vim INSERT (or vim off), in Source or Live, on an editable session. Never on a read-only session (Viewer, mirror), never from NORMAL/VISUAL keys, never inside fenced or inline code (except the fence's own info string). Two per-device settings gate it, both on by default: **"Sugestões no Source"** and **"Sugestões no Live"**; the one for the current mode applies. With the setting off nothing opens by itself, but an explicit request (⌘K / `:link`, `Ctrl-Space`) still opens the link picker. Under them, three sub-toggles (also per device, on by default) switch the v2 providers below: **"Palavras usadas"**, **"Snippets (/)"** and **"Fechar marcações"**. Off means that provider never opens. Web keys: `suggestWords`, `suggestSnippets`, `suggestClosers`. Mac keys: `suggest_words`, `suggest_snippets`, `suggest_closers`.

**Providers.** Each is a pure function `(text before/after the cursor on the line, a few structural flags, book index) → {from, to, items}`; `from…to` is the span the item replaces.

| Trigger (text before the cursor) | Items | Accepting inserts |
|---|---|---|
| `[[query` (no `]`, `#`, `\|` in the query) | notes of the book, fuzzy on title and path; with an empty query the most recently updated first | the link in the user's `link_format` (LFM §3.7) over `[[query` (and a `]]` right after it): markdown `[Title](<relative/path.md>)` (default) or the shortest unambiguous `[[path]]` (`[[` is a trigger) |
| `[label](query` | notes | the relative destination + `)` (unchanged) |
| `[[target#query`, `![[target#query` | headings of `target` (resolved like a followed wikilink: path, title, file name), matched on the text and its slug (LFM §3.16) | `link_format: markdown`: the whole `[[target#query` becomes `[Heading](<relative/path.md#Heading>)`; `wiki`: the heading text, then `]]` unless already there. `![[target#query` stays a transclusion, written with the target's full path |
| `[[target#^query` | block ids (`^id` at the end of a line) of `target`, if any | the id, then `]]` |
| `![[query` | notes and media files (images, video, audio, PDF) known in the book | the target's full book path (without `.md` for notes, `path/file.ext` for media), then `]]` unless already there. Embeds stay wikilinks (LFM §3.7) |
| `#query` (≥ 1 character) at an LFM §3.8 tag boundary: line start, after whitespace or `(` | tags used in the book, with the number of notes using each | the tag name |
| `> [!query` (any quote depth) as the first marker of the quote line | the 11 callout kinds, pt-BR label + canonical keyword (`Dica · tip`); matches the label, the keyword and the aliases; the section header hints `]+` / `]-` (dobrável) | the canonical keyword + `]` (an existing `]` is reused) |
| ```` ```query ```` or `~~~query` (≥ 1 character) on an opening fence | languages the renderer highlights, plus `mermaid` and `math` | the language name |
| inside the leading `---` frontmatter, a key at column 0 | keys used across the book (always `title`, `tags`, `aliases`) with counts | `key: ` (the `: ` only when no colon follows) |
| frontmatter `tags:` list item (`- query`) or inline list (`tags: [a, query`) | the book's tags | the tag name |

Ranking is fuzzy on the listed fields, except tags and frontmatter keys: those must contain the query as typed, because `Enter` accepts and a loose match (`#pro` → `#personal`) would turn a new tag into a wrong one. Triggers that would fire on a bare marker followed by `Enter` (`#`, a fence, a frontmatter key or list item) need at least one character, so `Enter` there still makes a new line.

**Suggestions v2 (owner, 2026-12-01): snippets, closers, words.** These three run only when none of the providers above (nor the `[[` / `[label](` note pickers) claims the caret, in this order: snippets, closers, words. The first that has items wins. The rules are pinned, with an algorithm and conformance cases, in `spec/vectors/suggest` (README + `cases.json`). Both clients run those cases.

| Provider | Trigger (text before the cursor) | Items | Accepting inserts |
|---|---|---|---|
| Snippets | `/` (a bare `/` lists every item; letters after it filter), at line start (after optional indentation, quote markers, a list marker and a task box) or after whitespace. Never inside a word or path (`a/b`, `http://`), never with a letter right after the cursor | the built-in table in the vectors (table, callout, code, task, headings 1–3, quote, divider, link, wikilink, image, date, time, now, math, mermaid, footnote): pt-BR label + keyword, matched on label, keyword and aliases (accent-insensitive: prefix, then substring, then subsequence, then table order). Block items (table, callout, code, task, headings, quote, divider, math, mermaid) only at line start | the body over `/query`: `$0` is the caret, `{{date}}`/`{{time}}` the local clock. Lines 2… repeat the line's indentation and quote markers, with spaces where the list marker was (trailing spaces trimmed on an otherwise empty line). The table is the LFM §3.15 canonical 2×1. `task` after a bare list marker inserts only `[ ] `, and is not offered after a task box. `wikilink`/`image` insert `[[` / `![[` and reopen the popup for that provider |
| Closers | the innermost inline opener left open on the line, with ≥ 1 non-space character after it: `**` `__` `*` `_` (`_` only at a word boundary, so `snake_case` never triggers) `==` `~~`, an inline code run (the scan ends there), `$` math (not `$5`, `R$ 5`, `$$`), a link label `[` / `![`, a destination `](`, a footnote `[^`. Escapes, closed code spans, URLs, `<…>` and closed pairs are skipped; `[[` belongs to the note picker. Not when the next character is the closer's first, or while the closer is being typed by hand (`**bold*`), nor on a fence line | one row "Fechar **" with the opener's name (negrito, itálico, marcado, riscado, código, matemática, link, nota de rodapé) | the closer at the cursor. A label gets `]()` with the cursor between the parentheses, so the `[label](` note picker opens there (the "link na mão" flow) |
| Words | a word of ≥ 3 characters ends at the cursor (letters, marks, digits, `-` `_` inside), not after `#` `/` `\` `@` `:` `.`, not in a URL token | words of ≥ prefix + 2 characters that start with the prefix (case- and accent-insensitive), from the open note and the book index bodies, skipping frontmatter, fenced code, code spans, URLs, link destinations and `<…>`. Ranked by count in the open note, then in the book, then shorter. At most 8; the detail is the book count (`12×`) | the word in its most-used spelling over the prefix; an uppercase first letter typed stays uppercase |

Words come from the same idle crawl as tags (no disk), skip the line being typed, keep 5–40-character words only and stop at 20 000 distinct words per book. The word table is rebuilt at idle priority after the open note is rescanned or the crawl finishes, never on a keystroke. A query reads the last built table, so it can be one scan stale.

Emoji shortcodes (`:sm`) are **not** provided: a shortcode table costs tens of KB in the editor path for little gain.

**Book index.** Tags, frontmatter keys, headings, block ids and media targets come from an in-memory index per book: the open note's text (re-scanned off the typing path) plus the other notes' bodies, fetched in the background at idle priority (one at a time, skipped when their `updated_at` has not changed, capped at 500 notes) and refreshed from the notes list the feed already keeps. The index never touches disk and is dropped when the book closes (LGPD: nothing new is persisted). Building it never runs on a keystroke.

**UI.** One popup at the caret, theme tokens, at most 8 rows visible: a kind icon, the label, a dim detail (folder, count, keyword).

| Key (popup open) | Action |
|---|---|
| `Ctrl-n` / `↓` | next item |
| `Ctrl-p` / `↑` | previous item |
| `Tab` / `Enter` | accept (`Enter` only for items that are not soft, see below) |
| `Ctrl-y` | accept (vim's completion key; any item) |
| `Esc` | close the popup and **stay in INSERT**; a second `Esc` leaves INSERT |

With the popup closed none of these keys is touched (vim's own `Ctrl-n`/`Ctrl-p`/`Ctrl-y`, `Tab` indent and `Esc` behave as usual). A query still being computed never swallows `Esc`.

**Soft items (prose safety).** Words and closers open while ordinary prose is typed, so they are soft:
- Only `Tab` and `Ctrl-y` accept them.
- `Enter` closes the popup and makes the new line as usual.
- `Esc` closes the popup and also reaches vim, so it leaves INSERT in one press: a passive popup must not cost a second `Esc`.
- After `Esc`, the popup stays closed for that word or opener until the cursor leaves it: before its start, onto another line, or, for a word, past a non-word character.
- When a soft row shares the popup with notes (`[label](dest` lists notes and "Fechar )"), the soft row sorts last.

Every other item (links, tags, headings, snippets, callouts, fences, frontmatter) keeps `Tab`/`Enter` and the two-step `Esc`.

**Edits.** Accepting is ONE ranged change over the smallest span that differs (common prefix and suffix with the replaced text trimmed), so the CRDT sees a minimal Y.Text delete+insert. A multi-line snippet is still that one change, and then the cursor moves to its `$0`. Without vim it is its own undo step; with vim it belongs to the INSERT session like any typed text (vim's undo unit). The editor never replaces the line or the document.

**Performance.** The query is debounced ≤ 30 ms; the trigger test is a regex over the current line (v2 adds `/letter`, an opener character on the line and a 3-character word at the cursor, each tested only when its sub-toggle is on, and never while an `[[` is open). Providers live in a lazily imported chunk loaded at the first trigger, so the editor chunk only grows by the glue. Keystroke → paint stays within PERF-BUDGETS.

## 14. Links para títulos e blocos, e transclusão (Phase 3, owner 2026-12-01)

Owner: *"quero que seja possível de fácil linkar títulos e subtítulos, e componentização de conteúdo, como colocar ! na frente de um link interno, ou até de uma seção, reusando aquela parte, funcionando inclusive com o kanban e o canvas."* The format and rendering rules are SPEC-LFM 1.2 §3.16 (fragments, block ids, depth 3, cycles, 20 per note, missing chips, publish rule); vectors in `spec/vectors/transclusion` and `spec/vectors/lfm/refs.json`. This section is the UX.

**Linking to a heading or a block.** `[[nota#Título]]`, `[[#Título]]`, `[[nota#A#B]]`, `[[nota#^id]]` and the markdown form `[Texto](nota.md#titulo-slug)` open the note (current pane, split by the usual modifiers, §3) and scroll to that heading or block with a brief highlight (the `settle` spring, DESIGN-LANGUAGE; none under Reduce Motion). Reading, Live, Source and the split preview all honour it; a missing heading or block opens the note at the top. Hover cards (§4) of such links show the fragment instead of the note's first lines.

**Copying a link (editors and readers).**
- Every heading in Reading and Live shows, on hover, a small `#` at its left. Click copies the heading link as a markdown link (`[Título](<nota.md#Título>)`, whatever `link_format`: lumi never writes wikilinks, owner decision 2026-12-08); Alt/Option-click copies `![[caminho/nota#Título]]` (a transclusion, full path). Toast *"Link copiado"*.
- `Space y h` (editor NORMAL) and the palette entry **"Copiar link para este título"** copy the link of the heading on the caret's line, else the nearest heading above it.
- `Space y b` and **"Copiar link para este bloco"** copy the block link as a markdown link (`[Nota](<nota.md#^id>)`) for the caret's block (paragraph, list item, quote / callout, table, fenced code; SPEC-LFM §3.16). A block without an id first gets one: ` ^` + 6 lowercase base36 characters, unique in the note, appended at the end of the block's last line (a table or a fenced code block gets it on a new line after a blank line, as Obsidian writes it) as **one** minimal ranged edit and its own undo step. On a read-only session (Viewer, mirror) only an existing id is copied; otherwise the toast says *"Este livro é somente leitura: não dá para criar o ^id do bloco."*
- Paths in the markdown form are relative to the note that will hold the link (for the clipboard: the note it was copied from). Transclusions always carry the full path (§13).

**Transclusion surfaces.**
- *Reading, split preview, hover card, publish reader:* the fragment, framed (hairline left rule, a header `nota › Título` that opens the source at that heading), read-only.
- *Live:* the same frame as a widget; moving the cursor onto the line shows the raw `![[…]]`. Clicking the header opens the source; clicking the body puts the cursor on the line.
- *Kanban* (§5): a card whose whole text is `![[nota#x]]` renders the fragment inside the card, compact (max height with a fade, plus *abrir*). A card with `[[nota#x]]` is a heading link like anywhere else.
- *Canvas* (§6): a file node with `"subpath": "#Título"` or `"#^id"` (JSON Canvas 1.0) shows that fragment, and opening it goes to that heading or block. Text nodes render `![[…]]` like any prose. A file node created from a heading (the explorer's heading rows, where a client offers them) writes `subpath`.
- *TUI:* the Glamour preview draws the fragment inline behind a left `│` gutter with a dim header line; the same depth, cycle and limit rules.

**Suggestions** (§13): `[[nota#` and `![[nota#` list the target's headings, `#^` its block ids; heading items also match by slug (`![[plano#titulo-x`).

**Keys.** `Space y` is the link-copy group (SPEC-KEYMAP §3.1): `Space y h` heading, `Space y b` block, in `editor.normal`, web and Mac. The TUI edits in `$EDITOR` and has neither.

**Web implementation (2026-12-01):** `web-client/src/lib/transclusion/`: `fragment.ts` (pure, vector-tested), `expand.ts` (the walk's budget), `transclude.ts` (lazy DOM pass over the `div.md-embed-note` cards `markdown.ts` renders), `host.svelte.ts` (the book host in Svelte context: live session text, else the note-content cache by `updated_at`), `reveal.ts` (scroll and flash), `block-link.ts` + `copy-link.ts` (`Space y h` / `y b`, `:copylink heading|block`), `action.ts` (Kanban cards, canvas nodes). Live uses the `liveTransclusion` facet of `live-preview.ts`; the publish reader sets its own host, which resolves published notes only.

## 15. Links: format setting and converter (owner, 2026-12-02)

Owner: *"minha ideia é ele aceitar o Obsidian mas não ter esse comportamento como padrão, inclusive ter um helper para transformar wikilinks em markdown"*. Format rules: SPEC-LFM §3.7; ops: SPEC-OPS §7.8.

- **Setting** "Formato dos links" (Configurações → Editor): *Markdown — caminho explícito (recomendado)* (default) / *Wikilink — estilo Obsidian*. Web key `linkFormat`, Mac `link_format`, TUI/CLI `config.yaml` `link_format` (`--link-format` per call). Everything lumi writes uses it (LFM §3.7).
- **Ambiguous wikilinks** render with a dotted underline and the hover line *"Ambíguo: 2 notas com este nome — converter em link explícito"*; the hover card says which note it opened and offers **"Converter em link markdown"** (`links.convert` with `targets: [{line, col}]`). The context menu of a wikilink has the same action.
- **Converter:** palette **"Converter wikilinks em links markdown (nota)"** and **"(livro todo)"** show a preview (N links in M notes, plus the skipped list: ambíguo / não encontrado) before applying `links.convert` as one changeset (one undo). Ex: `:links convert [book]`. CLI: `lumi links convert <book>[/<note>] [--to markdown|wiki] [--dry-run]`. MCP: `lumi_links_convert`.
- **Moves:** §2 (rename / move updates links). CLI `lumi note move <book>/<from> <to>`; MCP `lumi_move_note`.

## 16. Modelos, regras de pasta e tarefa → nota (owner, 2026-12-03)

Contract: SPEC-TEMPLATES (ops, renderer, settings). The UX every client follows:

- **Nova nota a partir de modelo** (`Space n t`, palette): a picker with a name field, the folder (the open note's, editable), the template list of the book's templates folder (`template.list`) and a live preview with the placeholders rendered (today's date, the typed title). The first row, *Sem modelo (regra da pasta)*, creates without a template so the folder's rule decides. Under the name, the final path the folder's rule gives (`→ Projetos/2026-12-03 Kickoff.md · regra da pasta Projetos`). Enter creates through `note.create {path, template}`; the note opens in the editor with the caret at `{{cursor}}`.
- **Inserir modelo** (`Space i t`, palette; editor only): the same picker without a name; Enter plans `template.insert` at the caret on the live text and applies it as one transaction (one undo step); frontmatter keys the note lacks are written through the meta path; the caret lands on `{{cursor}}`.
- **Transformar tarefa em nota** (`Space t n`, palette; editor): `task.promote` for the task on the caret's line. The agenda (`m`, right click or the row's `⋯`), the calendar (right click) and Início's Hoje (right click) have an item menu with *Abrir*, *Abrir ao lado* and **Transformar em nota** (tasks through `task.promote`, cards through `card.promote`). The kanban card detail's **Promover a nota** first asks for a template (*Padrão da pasta* = the rule). A toast *"Virou nota: <caminho>"* offers *Abrir* and, for a headless write, *Desfazer*.
- **Folder rules apply on every create path:** the explorer's `a` (a fresh note in a folder with a rule goes through `note.create`; copies never do), the palette, and a link to a missing note (the toast *"nenhuma nota em X"* offers **Criar nota**; a bare wikilink name lands beside the note it was written in).
- **Configurações do livro → Pastas:** the templates folder (with its template count) and the rules list: folder (picker of the book's folders, empty = the whole book), template (picker), file-name pattern (with a live example, `ex.: 2026-12-03 Minha nota.md`), kind (*do modelo* / nota / quadro / canvas) and *tarefas viram nota aqui* (at most one). The shared normaliser refuses locally, inline on the rule; a server 422 lands on the rule it names. Book admins only.
- **Modelos de exemplo:** when the templates folder is empty, the picker and the Pastas tab offer **Criar modelos de exemplo** (Diário, Reunião, Projeto, Issue).
- **Web (2026-12-03):** `web-client/src/lib/ops/template-render.ts` + `templates.ts` (the TS port, vector-tested), `lib/templates/` (executor calls, the insert plan, example templates, the chooser hook), `components/TemplateDialog.svelte`, `components/vault-settings/FoldersTab.svelte`, `components/dates/ItemMenu.svelte`, `views/vault/templates.svelte.ts` (+ the lazy `templates-actions.ts`).
