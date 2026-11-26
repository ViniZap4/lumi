# Phase 3 research 02: UX, interaction (vim) and psychology

Status: discovery, 2026-11-26. Team: UX/interaction designers, a vim engine specialist, HCI/cognitive psychologists. Nothing here is implemented. It feeds the Phase 3 plan and sets the **interaction principles every other team must follow** (§1).

Owner brief, condensed: Phase 3 makes lumi *extremely alive*, minimal and fast. The vim grammar gets better. AI fits in (API, Claude Code, Apple Intelligence/Siri) but stays optional: without AI, lumi still has to be alive and beautiful.

Our thesis is that **"alive" is a feeling of responsiveness and awareness, not an amount of animation.** People read software as alive when it (1) answers every action within one frame, (2) shows real state changes (presence, sync, recency, results) on the edge of vision, and (3) lets them build fluent habits through a grammar they can predict. Motion v2 has already delivered a lot of (1)-style decoration. The biggest gains left are in (2) and (3): one grammar that behaves the same everywhere, and "life" driven by real data.

---

## 1. Principles (binding for all Phase 3 teams)

| # | Principle | Testable rule |
|---|---|---|
| P1 | **Input is sacred** | keydown → painted result ≤ 16 ms p95 (60 Hz), ≤ 8.3 ms on ProMotion. No key handler awaits an animation, a network call or an AI call. Keys typed mid-animation apply at once (already DESIGN-LANGUAGE §7.3; this extends it to AI and structured views). |
| P2 | **One grammar, every surface** | Every surface (text, explorer, board, canvas, sprint, AI result) answers to `verb [count] object`. A key means the same thing in every context where it exists, or it is listed as a deliberate exception in the keymap contract (§4.1). |
| P3 | **Life = state made visible** | Each new piece of ambient motion must map to a real signal (presence, sync, recency, a result). Decorative ambient motion is capped at what already ships (home blooms, wordmark); nothing new is added. |
| P4 | **Centre vs periphery** (calm technology) | The reading/typing area is the centre and gets **zero** unsolicited motion except remote-edit flashes in the visible range. Everything else (sync, presence, AI progress, notifications) lives in the periphery: status line, pane edge, legend. |
| P5 | **Attention budget** | At most 2 peripheral signals animate at once. A source pulses at most once per 4 s; extra events coalesce into that one pulse. Toasts are for failures and for things the user must act on only. Successes get inline micro-feedback (check pop, card land), never a toast. |
| P6 | **No anxiety mechanics** | No unread badges, red dots, streaks, counters of "things you haven't done" or nags in the book area. Sprint/kanban progress is shown when you look, never pushed. |
| P7 | **Reversible by default** | Any mutation reached by a single key or an AI action is undoable with `u` as one unit. Destructive single-key actions need a doubled key (`dd`) or an inline confirm. |
| P8 | **AI is a peer, not a modal** | AI shows up through the same channels as a human collaborator: presence caret, remote flash, proposals in the document. It never steals focus, cursor, scroll or selection. AI streams into a ghost layer, and the document changes once, on accept, as minimal ranged ops. |
| P9 | **Discoverable, never in the way** | Experts never see help they didn't ask for. Hesitating after a prefix for 400 ms shows the which-key popup. Pressing `?` always shows context help. |
| P10 | **Reduce Motion keeps the meaning** | Under Reduce Motion, every state change stays perceivable (a ≤ 100 ms opacity dissolve or a static highlight) with no transforms, parallax or rotation. "Off" does not mean "no feedback". |
| P11 | **Without AI, nothing is missing** | No surface shows AI-shaped empty space, upsell or disabled buttons when AI is unconfigured. AI keys show one calm legend line once per session. |
| P12 | **Parity by data, not by prose** | Keymaps and vim behaviour are checked by shared conformance vectors (like `bookstatus.cases.json` and the CRDT vectors), not by re-reading specs. |

---

## 2. Current state (evidence)

### 2.1 Three vim engines, three shell keymaps

| Client | Editor vim | Size | Shell keymap |
|---|---|---|---|
| Web | `@replit/codemirror-vim` ^6.3.0 plus lumi glue: `lib/vim-config.ts` (215 lines), `lib/vimrc.ts` (513), `lib/editor-keys.ts` (35), ex commands in `editor-boot`/`editor-undo` | engine is third-party | `lib/shell-keymap.ts` (229), `lib/preview-keys.ts` (221), `kanban/kanban-keys.ts`, `canvas/canvas-keys.ts` |
| Apple | own engine `Sources/LumiKit/Vim/` (19 files, **7,147 lines**: parser, motions, text objects, registers, macros `q`/`@` at `VimParser.swift:370-376`, dot, ex with `:s :g :norm :sort :marks :reg` at `VimEx.swift:86-233`) | own | `LumiKit/Explorer/ShellKeymap.swift` (352) |
| TUI | own engine `tui-client/vim/` (12 files, **6,038 lines**: marks `m`, macros `q`/`@`, dot at `normal.go:475-596`) | own | `ui/keymap.go` (718) + `keys_*.go` (1,925) |

That is three hand-maintained vim implementations with **no shared behaviour vectors**. The only shared fixtures today are `web-client/src/test/fixtures/{bookstatus.cases.json,kanban/,canvas/}`, and none of them covers keys. Divergence is guaranteed over time.

Text objects match across the clients (`w W s p " ' \` ( ) b { } B [ ] < > t`, `VimTextObject.swift:24-33`, `tui-client/vim/textobj.go:12-26`), and **none of them is markdown-aware**: there is no heading section, list item, task, code fence, link or table cell object. That is the biggest vim gap for a markdown app.

There is no cross-note jumplist (no `jumplist` anywhere in the Apple or TUI engines). The web's `NoteHistory` (`lib/book-home.ts:85`) runs on `H`/`L` (`VaultHomeView.svelte:632`) and is separate from vim's in-buffer `Ctrl-o`/`Ctrl-i`. Uppercase marks don't jump across notes in any client.

**Leader:** the default is `\` (`vimrc.ts:71`). `Space` already means "palette" in the shell (`shell-keymap.ts:177`), so the most ergonomic leader is taken. The web needs a private `<F35>` token hack to make leader maps work (`vim-config.ts:28-31`).

**Which-key:** a one-line command legend with pending-chord completions already exists (`lib/legend.ts:1-11`, 506 lines; Apple `CommandLegend.swift`, 440). It is a strong base, but it is one line: there is no grouped popup and no fuzzy search.

### 2.2 Keymap inconsistencies (verified in code)

| Key | Meaning by context | Evidence | Verdict |
|---|---|---|---|
| `f` | web reader: page down; explorer: hints; split preview: hints; canvas Edit: add file node; TUI pane: follow link in vsplit | `shell-keymap.ts:213,198`, `preview-keys.ts:122`, `canvas-keys.ts:164`, `tui ui/keys_pane.go:562` | **Broken.** CLAUDE.md says "`f`/`F` hint mode". Five meanings. |
| `Space` | reader/explorer: palette; split preview: page down | `shell-keymap.ts:177` vs `preview-keys.ts:114` | Inconsistent between two reading surfaces. |
| `K` | hover card everywhere; board Edit: move card up | `shell-keymap.ts:216`, `kanban-keys.ts:103` | Mode-dependent and undocumented in SPEC-PARTE2 §5. |
| `d` | explorer: delete (confirm); reader: half page; board: `dd` delete; canvas: **single** `d`/`x`/Backspace deletes | `canvas-keys.ts:166-170` vs `kanban-keys.ts:119` | Canvas breaks P7. |
| `hjkl` on canvas | **pan** (web) vs move between nodes (TUI outline) vs "focus nodes with j/k" (SPEC-PARTE2 §5a) | `canvas-keys.ts:130-137`, `tui keys_board.go:417-420` | The spec and the web disagree. |
| `ga` | TUI: accounts; free in the vim engines (replit has `g?`=rot13 but no `ga`) | `tui ui/keymap.go:186` | Needed for the AI operator (§3.G). |
| `y` | explorer: duplicate (yazi); reader: yank note | `shell-keymap.ts:205,218` | Acceptable (yazi convention), but should be listed. |
| counts | explorer: yes; board: **no** (`3j`, `2L` ignored); canvas: no | `kanban-keys.ts:60-136` has no count state | Gap. |
| `.` repeat | editor: yes; board/canvas: no | same | Gap. |

### 2.3 Discoverability and onboarding

- `vim: true` is the **default** (`editor-settings.ts:103`). A non-vim user who presses `i`/`e` and types lands in normal mode, where typing `dw...` is destructive. There is no first-run flow: the Apple empty state shows a tagline only (`ShellEmptyState.swift:18`).
- `?` help and the palette exist on all three clients. The palette is the only safety net for non-vim users.

### 2.4 Motion and attention

- Motion v2 is rich: 20 choreographies (DESIGN-LANGUAGE §6.10), 16 % overshoot on explorer/toasts, a 9° kanban lean, a 3D book swing (`rotateY −24°`, row 19) and pointer parallax on the home (row 18).
- Psychology concern: **rotation, parallax and large-scale zoom are the classic vestibular triggers** (WCAG 2.3.3). Today they are only removed at `reduzido`; `suave` keeps them.
- Reduce Motion today means "every animation and transition is off" (§7.4). That removes the *feedback* too, against P10. Apple HIG and WCAG favour replacing motion with dissolves.
- Toasts are capped at 3 (`toasts.svelte.ts:14`), which is good. Remote flash is 600-700 ms, which is fine. Presence pulses and sync pings have **no coalescing rule**, so a busy shared book can strobe the periphery.
- The Mac spring constants differ from web/TUI (DESIGN-LANGUAGE §6.1, "open mismatch"), so the same action feels different per client.
- Accessibility: the web has 368 `aria-*` attributes and 20 live regions. Apple has 52 accessibility modifiers in the whole app. Boards and canvases have no evidence of VoiceOver navigation. Apple Intents/Siri: none yet.

### 2.5 Cost context (relevant to "extremely performant")

The web build has 195 assets. The largest chunks are lazy (mermaid/elk 1.5 MB raw / 463 KB gz, katex 78 KB gz). The biggest non-diagram chunk is `index-*.js` at 623 KB / 206 KB gz. Interaction work must not grow the boot path: every proposal below is lazy or lives in pure modules of under 10 KB.

---

## 3. Proposals (ranked by impact ÷ effort)

| Rank | Proposal | Impact | Effort | Clients |
|---|---|---|---|---|
| A | Keymap contract as data plus shared key/vim conformance vectors | high | M | all |
| B | Fix the inconsistencies in §2.2 (`f`, `Space`, `K`, canvas `d`, canvas `hjkl`, TUI `ga`) | high | S | all |
| C | Space leader plus a which-key popup (400 ms hesitation) | high | M | all |
| D | Markdown-aware text objects and motions | high | M | all |
| E | Structured views as vim buffers (counts, `dd/yy/p`, `.`, visual select, `:` commands) | high | L | all (TUI board) |
| F | Cross-note jumplist (`Ctrl-o`/`Ctrl-i`) and global marks | medium | M | all |
| G | AI in the grammar: `ga{motion}` operator, `gA`, `:ai`, proposals | high | L | all (with the AI team) |
| H | Command line v2: fuzzy `:e`, `:b`, completion, history, ranges on structured views | medium | M | all |
| I | Onboarding: three keyboard profiles plus a 90-second interactive "first book" | high | M | web, Mac (TUI: vim only) |
| J | Data-driven life: recency traces, presence coalescing, the attention budget | high | M | all |
| K | Reduce Motion v2 (dissolve, not delete) plus vestibular-safe `suave`, and accessibility for boards/canvas | high | S–M | all |

### A. Keymap contract as data (foundation)

- Add `docs/SPEC-KEYMAP.md` plus `web-client/src/test/fixtures/keymap.cases.json`, consumed by the web (vitest), Apple (`swift test`) and TUI (`go test`) the same way `bookstatus.cases.json` is.
  - Each case is `{context, mode, keys, expect: {action, args}}`. Contexts: `explorer, books, reader, preview, normal, visual, insert, board.read, board.edit, canvas.read, canvas.edit, sprint, hover, ai.proposal`.
  - Start with about 250 cases covering every key in SPEC-PARTE2.
- Add `vim.cases.json`: `{buffer, cursor, keys, expect:{buffer, cursor, register?}}`. Seed it with about 300 vectors, including the markdown objects from D.
  - The web case runs against replit-vim plus lumi glue, which also catches upstream regressions.
  - Apple and TUI run their own engines.
- Generate the `?` help, the legend and the palette "keys" column from the same table, so there are three consumers and one source.
- **Why first:** every other proposal adds keys. Without vectors, each one widens the drift between three engines (7.1k + 6.0k lines plus the replit glue).

### B. Consistency fixes (small, do in Wave 1)

- **`f`/`F`:** hint mode on every reading surface (explorer, reader, preview, board/canvas Reading). Page down in the reader moves to `Ctrl-f`/`PageDown`/`Space`-free alternatives. less-style `f` survives only in the TUI pager if the owner wants it (Q2).
  - Canvas Edit "add file node" moves to `af` ("add file"), next to `a`/`at` for text. Canvas `a` becomes a prefix: `at` text, `af` file, `al` link, `ag` group (with which-key).
  - TUI pane `f`/`F` follow moves to `gf` / `Ctrl-w f`, as in SPEC-PARTE2 §3.
- **`Space`:** the palette everywhere outside the text editor. In the split preview, page down goes to `Ctrl-f`/`PageDown`/`d`.
- **`K`:** always hover. In board/canvas Edit, moving uses `H/J/K/L`, as today, **but** the contract documents that in Edit mode the capitals mean "move the selected thing" and hover is `gh`. A key changing meaning by mode is acceptable (vim does it); doing it silently is not.
- **Canvas destructive keys:** `dd` deletes the node (P7). `x` cuts it to a register, undoable. Backspace/Delete keep deleting immediately (mouse users expect it), and every delete gets the "undo" re-entry motion.
- **Canvas `hjkl`:** with a node selected (or in Reading with focus), `hjkl` = **spatial focus** to the nearest node in that direction, scored by angle and distance like Vimium/Ctrl-w nav. With nothing selected, `hjkl` pans. Arrows always pan, `Shift-HJKL` nudges and `Tab` cycles in document order. This matches SPEC-PARTE2 §5a and the TUI outline.
- **TUI `ga` accounts:** drop it (the `gb` books level already starts at accounts) and free `ga` for AI.

### C. Leader and which-key

- **Default leader `<Space>`** in editor normal/visual mode.
  - `<Space><Space>` = palette, so the palette stays one hesitation away in every context (outside the editor, `Space` alone is the palette, as today).
  - Users with a vimrc `let mapleader` keep theirs. The web `<F35>` interception (`vim-config.ts:155-170`) already supports a leader that is itself a command.
- **Which-key popup:** after a prefix (`<leader>`, `g`, `z`, `Ctrl-w`, `[`, `]`, `a` on canvas, `ga`), if no second key arrives within **400 ms**, show a grouped popup. Experts typing within 400 ms never see it (P9).
  - The popup has at most 4 groups of at most 8 items each (Hick's law: keep each scan short). Every item is clickable (mouse parity).
  - Chord timeout stays at 800 ms (`shell-keymap.ts:62`, `ShellKeymap.swift:117`). While the popup is open, the chord does not time out.
- **Default leader tree** (all lazy, user-overridable):
  - `<leader>f` find (`ff` note, `fg` grep, `fb` book, `ft` tag);
  - `<leader>e` explorer (already exists);
  - `<leader>n` new (`nn` note, `nc` canvas, `nk` board, `ns` sprint, `nd` daily);
  - `<leader>t` tasks (`tt` toggle, `tl` list open tasks of the book);
  - `<leader>w` window (aliases of `Ctrl-w`);
  - `<leader>a` AI (§G);
  - `<leader>s` sync/share;
  - `<leader>l` link (already exists);
  - `<leader>p` preview (already exists);
  - `<leader>?` searchable keymap.

### D. Markdown-aware vim

New text objects (same letters on all three engines, checked by `vim.cases.json`):

| Object | Inner | Around |
|---|---|---|
| `ih`/`ah` heading section | body under the heading up to the next heading of the same or higher level | including the heading line |
| `il`/`al` list item (with nested children) | item text | item with marker and children |
| `ic`/`ac` code fence | code | fence lines included |
| `ik`/`ak` link | link text | the whole `[..](..)` / `[[..]]` |
| `iq`/`aq` callout or blockquote | body | including `> [!kind]` |
| `i|`/`a|` table cell | cell text | cell with its pipe |
| `if`/`af` frontmatter | YAML body | including `---` |

> Conflict check: `ib/ab/iB/it/is/ip` stay vim-standard. `ik` is used instead of `il` for links because `il` = list item.

New motions:
- `]]`/`[[` next/previous heading (any level), `]1`…`]6` heading of level n;
- `]t`/`[t` next/previous open task, `]x` next done task;
- `]l`/`[l` next/previous link, `]c`/`[c` next/previous callout;
- `gx` opens the URL (the TUI already has it).

New operators/commands:
- `g>`/`g<` promote/demote a heading or list item (with a count);
- `gt` (on a task line) toggles the checkbox as a single-character ranged edit, which is already the CRDT rule;
- `:toc` jumps by heading in a picker.

Budget: each object is resolved from the markdown parse that Live Preview already holds (web) or with a line-scan fallback in under 1 ms for a 5,000-line note.

### E. Structured views as vim buffers

Kanban, canvas and the new sprint/project views share one **"items" grammar**, so the user learns it once:

| Grammar | Board (Edit) | Canvas (Edit) | Sprint / project list |
|---|---|---|---|
| `j/k` `h/l` | card / column | spatial focus | item / group |
| `[count]` | `3j`, `2L` | `3l` | `5j` |
| `dd` / `x` | delete / cut card | delete / cut node | remove from sprint (not delete) |
| `yy` / `p` / `P` | copy / paste card below/above (registers shared with text, card serialized as its markdown line) | copy / paste node offset +24 px | duplicate |
| `H/J/K/L` | move card | nudge node | move between groups / reorder |
| `>` `<` | move column (already exists) | — | indent as subtask |
| `V` + motion | select several cards, then `L` moves them all in one transaction | select nodes (rubber band by keys) | select items |
| `.` | repeats the last change (`L.` = move two columns) | repeats | repeats |
| `x` → `gt` | toggle done uses `gt` (same as text, §D); `x` becomes cut for vim consistency | — | `gt` done |
| `ga` | AI on the card/node/selection (§G) | same | same |
| `:` | `:move Doing`, `:sort due`, `:archive done` | `:align`, `:layout grid` | `:sprint new "Sprint 12" 2w`, `:sprint close` |
| `u` / `Ctrl-r` | undo/redo (already exists) | already exists | same |

Note: `x` = toggle today (`kanban-keys.ts:117`, TUI `x`/space). Changing it is a breaking habit change, so it is **Q3**. Our recommendation keeps `x` as toggle on boards (Obsidian users expect it) and adds `gt` as the universal alias. Only the canvas uses `x` = cut.

Motion: a multi-card move uses the existing land choreography with a 26 ms stagger (≤ 14 items, DESIGN-LANGUAGE §6.2.3).

### F. Cross-note jumplist and global marks

- **Jumplist:** each pane has a jumplist of `(note, epoch, cursor)` entries with at most 100. Every jump that leaves the note (`gf`, explorer open, link click, `:e`, a search hit, AI "go to source") pushes an entry.
  - `Ctrl-o`/`Ctrl-i` walk it, crossing notes. In-note jumps (`G`, `/`, `%`) stay in vim's own list, and the two lists merge so that `Ctrl-o` is one stack.
  - `H`/`L` (`NoteHistory`) become aliases at note level.
  - Entries hold Yjs relative positions where available (web/Apple), so they survive remote edits. An epoch change drops the entry (lineage rule).
- **Global marks `A`–`Z`:** `mA` stores `(book, note, relpos)` per device, and `'A` opens the note in the current pane and jumps there. They are listed in `:marks`. They live in local preferences, never synced (they would leak note IDs across devices and books).

### G. AI in the keyboard grammar (with the AI team)

- **Operator `ga{motion}`** (free in all three engines, see §2.2): `gaip`, `gaih` (a section), `gaa` (the line, by vim's doubling rule), visual `ga`.
  - It opens an inline prompt anchored under the range (the same component as the ex line, label `ia›`), with verb completions in pt-BR: *resumir, reescrever, continuar, traduzir, explicar, revisar, transformar em tarefas, transformar em canvas*.
  - `Tab` cycles the verbs and `Enter` runs one. Typing free text is an ad-hoc instruction.
- **`gA`:** ask about the note or book. It opens a **conversation pane** that is a regular split pane (it participates in `Ctrl-w`, zoom and `:q`), never a floating chat bubble.
- **`:ai <instruction>`** with ranges: `:'<,'>ai resuma em 3 bullets`, `:%ai crie sprint a partir das tarefas`.
- **`<leader>a` tree:** `aa` ask, `as` summarize the note, `ad` document (generate docs from the selection), `ac` canvas from the selection, `ak` cards from the selection, `ar` review.
- **Proposal state (the `ai.proposal` context)** when the result changes text:
  - The result streams into a ghost layer beside or over the range: green insertions and dimmed deletions, with **no CRDT traffic while streaming**.
  - Keys: `Enter`/`a` accept all, `]h`/`[h` move between hunks, `s` accept the hunk, `X` reject the hunk, `r` retry, `e` edit the instruction, `Esc` reject all.
  - Accepting commits **one** transaction of minimal ranged ops (CRDT rule), under the user's undo origin, so a single `u` reverts it.
- **Atomic structured actions** (tick a task, move a card, create a sprint) invoked by the user apply immediately, play the usual feedback motion and are undoable with `u`. A preview step would be friction for one-character edits.
- **Agent edits from outside** (Claude Code CLI, MCP, Siri/App Intents) arrive as a **peer with presence**: caret colour plus a name tag like "Claude (CLI)", "Siri", the remote flash and the coalesced sync ping.
  - They never move the local cursor, scroll or selection.
  - A per-book "atividade de agentes" list in `gs` (sync details) shows what changed, with per-change revert. This is the psychological safety net for delegating to an agent.
- **Provenance:** AI-written ranges keep a faint left-margin trace (ink-4, 2 px) for the session, toggled with `:set aitrace`. Provenance is a trust signal, not a shame signal, so it is never a coloured background.
- **AI progress** lives in the periphery only: the mode pill shows `IA` with a breathing dot, and the legend shows `Esc cancelar`. Visual acknowledgement comes within 100 ms of `Enter` (the ghost caret appears), and streaming starts whenever the model answers. No spinners in the centre.
- **Unconfigured AI:** `ga`/`gA`/`<leader>a` show the legend line *"IA não configurada · :settings ia"* once per session and do nothing else (P11). The palette hides AI commands until AI is configured.
- **Sealed books:** AI keys show *"IA desativada neste livro selado"* unless the AI team ships a local-only path. The rule is to never send content off-device without a per-book consent sheet the first time (Security/LGPD pillar first).

### H. Command line v2

- **Fuzzy note completion** for `:e`, `:vs`, `:sp` and `:b`, with frecency ranking (Mozilla-style: decayed visit count). The completion list is a ≤ 8-row popup above the line.
- `:b <n|name>` switches between notes open in panes. `:ls` lists them.
- **History:** `q:` / up and down arrows, persisted per device with at most 200 entries. History must never include `:ai` instruction text if the book is sealed.
- Ranges and `:g` on structured views: `:g/urgente/move Doing` on boards.
- Error feedback: one damped shake of the command line, plus the message in pt-BR. No toast.

### I. Onboarding for non-vim users

- **Profile choice on first run (once, skippable).** A three-option calm card: *"Como você gosta de escrever?"*
  - **Vim:** full grammar, modal editor.
  - **Teclado padrão:** the editor is modeless (vim off), the shell keeps `j/k`/`-`/`Space`, and ⌘/Ctrl shortcuts are shown.
  - **Me ensine:** vim on, plus guided practice.
- **"Primeiro livro" interactive tour** (90 s, 7 steps). It is a real sample book, not an overlay of arrows. Each step asks for one action and confirms it with the normal motion, which is a learning loop built on the app's own feedback:
  - `-` explorer → `j/k` → `Enter` → `i` and type → `Esc` → `Space` palette → `?` help.
  - The legend highlights the next expected key. Leaving the tour leaves a normal book.
- **Mode safety net** for the first 7 days in the "Me ensine" profile: if a user in normal mode types 4 or more letters within 1.5 s that form no valid command, the legend shows *"Você está no modo Normal · i para escrever"*. It shows at most once per session and is never modal.
- **Habit formation:** no badges, streaks or scores (P6). Mastery shows through the which-key popup appearing less often as the user gets faster, which is intrinsic and invisible. An optional "dica do dia" in the legend: one key per day, opt-in, off by default.

### J. Data-driven "alive" (works with no AI at all)

These make the book feel inhabited, using signals lumi already has:
- **Recency in the explorer:** rows changed in the last 24 h carry a 4 px dot whose opacity decays linearly (1.0 → 0.2 over 24 h). It is accent for others' edits and ink-3 for your own. The dot is static: life comes from the data changing, not from motion.
- **"While you were away" traces:** on note open, ranges edited by others since your last visit get a 2 px margin trace (not a background) that fades over 8 s. It is driven by `/changes` and the epoch, and needs no new server data if the client keeps `last_seen_seq` per note.
- **Presence coalescing (P5):** presence and sync pulses merge into at most 1 per 4 s per source. More than 3 active peers collapse into one avatar stack with a count.
- **Typing-path life stays as shipped** (an 80 ms caret glide and a breathing blink). We explicitly reject typing particles and sounds (distracting, P4).
- **Ambient budget:** the home keeps its blooms. The **book switch swing (rotateY −24°) and pointer parallax are capped in `suave`** at 0° rotation and no parallax (vestibular). In `completo` they stay, but the swing drops to −12° (the owner already judged v1 too subtle; −12° is still clearly felt).
- **Feedback loops with closure:** finishing the last open task of a board column or a sprint gives one quiet completion beat (the column header's check pops on bouncy and nothing else). This uses the Zeigarnik effect for closure without pushing reminders.

### K. Reduce Motion v2 and accessibility

- **Three levels, redefined:**
  - **completo:** as shipped, with the vestibular caps from J.
  - **suave:** the same choreography with ≤ 40 % travel, no overshoot above 4 %, no rotation, no parallax and no 3D.
  - **reduzido:** no transforms. State changes use **≤ 100 ms opacity dissolves** or a static 600 ms highlight (remote flash becomes a static tint that fades without movement). Breathing effects stop, leaving solid dots.
  - This revises DESIGN-LANGUAGE §7.4, where "every animation and transition is off" removes feedback and fails P10.
- **Screen readers:**
  - Board and canvas become navigable lists: VoiceOver rotor/`accessibilityChildren` on the Mac, and `role="grid"` with `aria-rowindex` plus a live region announcing moves (*"Cartão movido para Fazendo, posição 2"*) on the web.
  - Mode changes are announced politely (`aria-live="polite"`, at most 1 per 500 ms).
  - Apple currently has 52 accessibility modifiers app-wide, so this is real work (M).
- **Focus visibility:** focus is always shown by ring plus edge, never colour only (already §7.6). Contrast floors are unchanged.
- **Hint mode `f`** (unified in B) is also the motor-accessibility path: every clickable thing is reachable in 2-3 keys.

---

## 4. Contract and spec deltas

### 4.1 New `docs/SPEC-KEYMAP.md` (normative)

- The context × mode table from §3.A, the deliberate exceptions list (replacing SPEC-PARTE2 §9's prose role for keys) and the conformance vector format.
- Rule: a PR that changes a key updates `keymap.cases.json`, and CI on all three clients fails until each one passes.

### 4.2 SPEC-PARTE2

- **§4:** `K` is hover in every context, and in board/canvas Edit hover is `gh` (the capitals move). Document this.
- **§5:**
  - add counts, `yy/p/P`, `.`, `V` multi-select and `gt`;
  - `dd` is the confirmed delete;
  - `:move/:sort/:archive`.
- **§5a:** in Reading, `hjkl` = spatial focus between nodes/cards when something is focused, pan otherwise. This matches the TUI outline.
- **§6:**
  - canvas `a` becomes a prefix (`at/af/al/ag`);
  - `dd` deletes, `x` cuts;
  - `f` = hints, not add-file.
- **New §12 Sprints/projects view:** it uses the items grammar from §3.E. The format itself belongs to the PM/format team.
- **New §13 AI interaction:**
  - `ga`, `gA`, `:ai`, `<leader>a`;
  - the proposal context keys;
  - agents as presence peers;
  - provenance trace;
  - the unconfigured and sealed-book behaviour.

### 4.3 DESIGN-LANGUAGE

- **§6.10 row 19:** cap the swing at −12° (completo) and 0° (suave).
- **Row 18:** no parallax in suave.
- **§6.10 row 16:** cap the kanban lean at 5° in suave.
- **§7.4:** replace it with the reduzido definition from §3.K.
- **New §6.11 Attention budget:** P4/P5 numbers (≤ 2 peripheral animations at once, ≤ 1 pulse per 4 s per source, toasts only for failures and required actions).
- **New §6.12 AI motion:** a ghost layer, ≤ 100 ms acknowledgement, a breathing `IA` pill, no centre spinners.
- **Close the §6.1 Mac spring mismatch** before Phase 3 motion work. Otherwise "alive" feels different per client.

### 4.4 CRDT-CLIENT-PROTOCOL

- AI proposals commit as one transaction of minimal ranged ops with a local undo origin. This is a clarification and stays inside the current rules.
- Agent peers carry an awareness field `agent: {kind: "cli"|"siri"|"api", label}` so clients can render them. This is additive and must be ignored by older clients.

---

## 5. Risks

1. **Three-engine drift.** About 13k lines of hand-written vim in Swift and Go plus replit glue. Every Phase 3 key multiplies it by 3. Mitigation: A comes before anything else. Longer term, see Q6.
2. **Habit breakage.** Changing `f`, `Space` in preview, canvas `d` and possibly board `x` breaks existing muscle memory (the owner's own). Mitigation: one release with old keys still working plus a single legend notice (*"f agora é dicas · Ctrl-f desce"*), then removal.
3. **"More alive" read as "more animation".** Without the attention budget, Phase 3 teams will each add motion and the sum will become noise and motion sickness. Mitigation: P3-P5 and P10 as review gates, plus the perf budgets in DESIGN-LANGUAGE §7.7.
4. **AI trust.** Silent agent edits feel like being haunted. Mitigation: presence, the provenance trace, the activity list in `gs` and one-key revert (P8).
5. **Leader change.** Moving the default leader from `\` to `Space` changes behaviour for users with no vimrc. Low risk (few users today), but it is a decision (Q1).
6. **Spatial canvas navigation quality.** A poor nearest-node algorithm feels random. Mitigation: vectors with fixture canvases (`fixtures/canvas/*.canvas` already exist) covering ties and diagonals.
7. **Accessibility debt on the Mac** blocks the Siri/App Intents work too, since intents and VoiceOver share the same semantic model.

---

## 6. Questions for the owner

1. **Default vim leader:** (a) keep `\`; (b) `Space`, with `Space Space` = palette; (c) `,`. **Recommended: (b).**
2. **`f` in the reader** (today page down, less-style): (a) hint mode everywhere, page down on `Ctrl-f`/`Space`-free keys; (b) keep `f` = page down in the reader only, as a listed exception. **Recommended: (a).**
3. **Board `x`:** (a) keep `x` = toggle done (Obsidian habit) and add `gt` as the universal alias; (b) `x` = cut card, `gt` = toggle (pure vim). **Recommended: (a).**
4. **First-run profile choice** (vim/padrão/me ensine), and with it the default for new installs: (a) ask once and default to Vim if skipped; (b) default "Teclado padrão" (vim off) for new users; (c) no onboarding. **Recommended: (a).** lumi's identity is vim-first, and the safety net covers newcomers.
5. **AI operator key:** (a) `ga{motion}` (free in all engines; the TUI `ga` accounts key moves to `gb`); (b) `<leader>a{motion}` only; (c) `g?` (overrides vim rot13). **Recommended: (a), plus (b) as the discoverable alias.**
6. **Long-term engine strategy:** (a) keep three engines, held together by conformance vectors; (b) port the Apple Swift engine's semantics to a single spec and replace replit-vim on the web with a lumi engine (big, but one behaviour); (c) compile one engine to WASM for web and TUI. **Recommended: (a) for Phase 3, and revisit (b) after the vectors show where replit diverges.**
7. **Vestibular caps on motion v2** (book swing −24° → −12°, no parallax or rotation in `suave`): (a) accept; (b) keep v2 exactly as is. **Recommended: (a).** It is still clearly felt, and it is safer.
8. **Agent edits from Claude Code CLI / Siri:** (a) apply live as a presence peer, with an activity list and revert; (b) always land as a proposal that the user accepts in-app; (c) a per-book setting with (a) as default. **Recommended: (c).**
9. **Provenance trace for AI-written text:** (a) session-only margin trace; (b) persisted in frontmatter/metadata (affects the on-disk format); (c) none. **Recommended: (a).** It keeps the files clean, which honours "the filesystem is the source of truth".
