# Brief: navigation and interaction fixes

Owner requests of 2026-12-07. Written by the PO for the implementation agents (Sonnet, parallel). Specs: `SPEC-NAVEGACAO.md` (§1 history, §3 hints, §4 panel), `SPEC-PARTE2.md` (§2 book chip/switcher, §3 links, §4 hover), `SPEC-KEYMAP.md` (§4.10), `SPEC-LFM.md` (links), `DESIGN-LANGUAGE.md`, `SPEC-LEITURA.md`. Tracking book `lumi (projeto)`: [[LUMI-175 Cartão de prévia (hover) lógica confiável e visual novo|LUMI-175]] (epic), 176, 177, 178, 179, 180, 144, 145, 137, 129, 130, 133, 140, 138, and Leitura [[LUMI-4 Leitura|LUMI-4]], 38, 41, 42, 43.

## 1. Goal and the owner's words

1. Hover card: "às vezes eu clico um link e ele aparece e fica mesmo na nova tela, às vezes buga e fica lá, às vezes estou com mouse em outro e ele está no antigo e novo, às vezes fica por um tempo mesmo eu já rolando". Also: better look and options.
2. Book switcher: remove the dropdown (books by account, Novo livro, Ligar livro de um servidor, Contas e servidores) and reuse Início.
3. `f` hint mode: Vimium-style interaction labels in every note in reading/visualization mode.
4. Relative links inside tables (code span as text, folder target like `./apps/erp/`) look like links but do not open; one row renders raw markdown.
5. Mac explorer maybe shows an empty middle Miller column; Mac and TUI navigation gaps.
6. Reading (Focus-inspired): "isso já está pronto?" Answer: no, see §2.6.

## 2. Current state (confirmed by grep)

### 2.1 Hover card
- Web: timing class `HoverIntent` + `inSafeZone` in `web-client/src/lib/hover-preview.ts` (350 ms show, 300 ms grace, injectable timers); controller `HoverController` in `web-client/src/views/vault/hover.svelte.ts` (`current`, `lastEl`, `quiet()`); card `web-client/src/components/HoverCard.svelte` (crumbs, Open, Open beside, ambiguous/convert); wired from `views/VaultHomeView.svelte`. Tests: `lib/hover-preview.test.ts`.
- Root causes to verify (hypotheses): the controller has one `current` but there is no rule that *navigation, scroll, keydown, pane/note change, window blur* hide it, and `intent.shownKey` can desync from `current` (the `onHide` only nulls `current`; a `show()` that bails calls `intent.hide()`). A click on the link runs link-open while the pending/shown card stays. Two cards: a `K` card (keyboard) and a pointer card are different paths with no single owner. Scroll: no `scroll` listener (capture) closes it.
- Mac: `apple-client/App/Sources/Shell/AppState+Links.swift` (`hoverCard`, `hoverLinkLeft`, `closeHoverCard`, corridor at ~l.300-500, keys ~l.590), view `App/Sources/Shell/HoverCardOverlay.swift`; tests `Tests/LumiKitTests/Explorer/HoverAnchoredTests.swift`, `PanesPart2Tests.swift`. Same symptoms reported ([[LUMI-176 Cartão de prévia não fecha ao clicar no link e fica na tela nova|LUMI-176]]..178 tag web and apple).
- TUI: `K` card in `tui-client/ui/detail_card.go` (`m.hover`, `CtxHover` in `chrome.go`); no timing, so only audit that it closes on navigation and `Esc`.
- Spec: SPEC-PARTE2 §4 has timing and keys but no lifecycle rules ([[LUMI-179 Regras do ciclo de vida do cartão um só por janela, fecha ao navegar, rolar,|LUMI-179]]).

### 2.2 Book switcher
- Web: `components/books/BookSwitcher.svelte`, `lib/book-switcher.ts` (`SWITCHER_ACTIONS` new/link/accounts), `lib/books-nav.ts`, `lib/shell-keymap.ts` (`gb`, `[`/`]`, `g1-9`), `views/vault/explorer.svelte.ts`, home in `lib/book-home.ts` + `VaultHomeView.svelte`, `lib/empty-book.ts`. Mac: `Sources/LumiUI/Shell/BookSwitcherView.swift`, `BooksShelfView.swift`, `InicioView.swift`. TUI: `ui/switcher.go`, `ui/books.go`, `ui/view_home.go`, `ui/keys_home.go`.
- Início exists on all three (recents, books overview). It lacks the three actions and "all books by account".

### 2.3 Hint mode
- Web: `lib/hints.ts` (labels, `collectHintTargets`, `HINT_SELECTOR`), `components/HintOverlay.svelte`. Uses a DOM selector so reader links, task inputs (`input[data-task]`, `span.md-task`) and table cells are candidates; no test proves a reader task toggle or a link open via a label.
- Mac: apple `8b2318f` (f in reader, boards, canvases, project views) in `Sources/LumiUI/Shell/LumiHints.swift`; verify vectors `spec/vectors/hints/labels.json` and activation of links, task checkboxes, folder links.
- TUI: `ui/hints_pane.go` (`paneHints`: pane-level hints, calendar and project hints). [[LUMI-133 TUI navegação, lacunas painel lateral, dicas fora da tela de projetos, Space h|LUMI-133]]: hints outside projects (reader links and tasks) are missing.

### 2.4 Relative links in tables ([[LUMI-145 Links relativos dentro de tabela (code span como texto do link, para pasta .|LUMI-145]], bug)
- Pipeline: `web-client/src/lib/markdown.ts` (table renderer ~l.431), resolution `lib/link-open.ts` `classifyLink` (`findNoteByHref`, `resolveLinkDetail` in `lib/link-resolve.ts`; resolves notes only, a folder target has no note so it classifies as missing/none and the click is ignored), reader click routing in `components/MarkdownView.svelte`. Likely causes: (a) the parse of `[\`code\`](./apps/erp/)` (code span as link text, table cell escaping of `|` or `<...>` destination) ; (b) a folder href is not a note; (c) the raw-markdown row is a row where the cell parse fails (pipe inside code span or an unescaped `|`). Reproduce with the owner's table first, add it as an LFM vector.
- Mac: `apple-client/Sources/LumiUI/Markdown` reader + `AppState+Links.swift`; TUI: glamour preview links (read-only; check `K`/Enter).
- Spec gap: SPEC-LFM links section has no folder-link rule.

### 2.5 Mac and TUI navigation gaps
- [[LUMI-137 Explorador do Mac colunas Miller desalinhadas (coluna do meio vazia, filhos|LUMI-137]] Mac Miller columns misaligned / empty middle column (unreproduced; `dfe1a6d` added `.id(dir)`; find in `Sources/LumiKit/Explorer` and the explorer view; write a layout test with nested shards before touching). [[LUMI-129 Kanban de nota e Quadro de projeto descer com j não rola a coluna quando o card|LUMI-129]] (board down-key) is in review. [[LUMI-130 Navegação no Mac, lacunas painel do card no Kanban de nota, ajuste Painel|LUMI-130]]: Kanban card panel, "Painel lateral" setting (`appearance`? see SPEC-NAVEGACAO §4.2 and SPEC-SETTINGS), ManageBooksSheet keys, search icons. [[LUMI-133 TUI navegação, lacunas painel lateral, dicas fora da tela de projetos, Space h|LUMI-133]] TUI: panel, hints outside projects, `Space h`, icons `auto = ascii`. [[LUMI-140 Navegação dentro de projetos confusa revisar foco, colunas, painel e teclas com|LUMI-140]] project navigation review (Mac+spec) and [[LUMI-138 Painel lateral da issue mostra o markdown cru ( título) em vez de renderizar|LUMI-138]] (panel body raw markdown, fixed in `2a314aa`: verify only).

### 2.6 Reading
- Spec `SPEC-LEITURA.md` written. Web R0 (tokenizer, Paced) is built under `web-client/src/lib/reading/` (`session.svelte.ts`, `entry.svelte.ts`), gated by the hidden setting `appearance.reading.enabled` (device scope; web/apple/tui in `spec/settings/registry.yaml`; excluded from the settings UI, see `lib/settings/ui.vectors.test.ts`). Mac R0 ([[LUMI-41 Modelo puro no Mac|LUMI-41]]) and TUI ([[LUMI-42 Modelo puro e comando no terminal|LUMI-42]]) not started; R1 Focus and RSVP ([[LUMI-43 R1 Focus e RSVP|LUMI-43]]) not started; [[LUMI-38 R0 Spec, vetores e modo Paced|LUMI-38]] doing, due 09/12.

## 3. Waves

### Wave A - hover card lifecycle (p1, [[LUMI-179 Regras do ciclo de vida do cartão um só por janela, fecha ao navegar, rolar,|LUMI-179]], 176, 177, 178)
- **Spec first** (SPEC-PARTE2 §4 and SPEC-NAVEGACAO §1.1 overlay list): single-owner rule. At most ONE hover card per window, owned by one controller (web `HoverController`, Mac `AppState`). A new request (pointer or `K`) replaces the old without a second render. States: `idle -> pending(link) -> shown(link) -> closing(grace)`. Close immediately (no grace, no animation longer than 80 ms) on: click/Enter/gf on any link, navigation or history entry, pane or note switch, scroll of any ancestor of the anchor or of the card's pane (capture listener, threshold 4 px), keydown that is not the card's own (`j k Enter Ctrl-w f Esc`), window blur or visibilitychange, link element disconnected (re-render), explorer/palette/modal opening, Reduce Motion irrelevant. Close after grace when the pointer leaves both link and card (safe triangle kept). Pointer moving to another link while shown: replace after the normal 350 ms (or at once when within 150 ms of the last close, Vimium-like handoff), never two. A card that was opened by `K` ignores pointer leave and closes only on `Esc`, navigation, scroll or `K`. Add TUI rule: closes on any navigation and on `Esc`.
- **Web**: refactor `HoverController` so `show` first closes the current, `current` and `intent.shownKey` cannot diverge (derive one from the other), add capture listeners (scroll, pointerdown, keydown, blur), link click calls `close()` before routing. Tests (vitest, fake timers): the five symptoms as regression tests plus a state-machine table test.
- **Mac**: same rules in `AppState+Links.swift` (`hoverLinkLeft`, `closeHoverCard`), scroll via the reader's scroll notification, click via link activation path; `swift test` cases in `HoverAnchoredTests`.
- **TUI**: audit `detail_card.go`; test closing on navigation.
- Shared vectors: `spec/vectors/hover/lifecycle.json` (event sequences -> visible card id or none), consumed by all three. Opus review: no.

### Wave B - hover card look and options (p2, [[LUMI-180 Visual e ações do cartão tipo e ícone, propriedades da issue ou do projeto,|LUMI-180]]; after A and after the type-icon table of SPEC-NAVEGACAO §6)
- Spec: card header with per-type icon and type label, properties (tags, updated, folder, issue key/status/assignee for issues), actions row (Abrir, Abrir ao lado, Copiar link, Fixar), pin keeps the card until `Esc`/click outside (still one per window; a pinned card is replaced only by another pin). Settings: delay (150-1000 ms) and size (compact/normal/large), added to `spec/settings/registry.yaml` next to `editor.hover-preview` (web+apple). Registry change needs vectors + the generated `registry.gen.ts`.
- Web `HoverCard.svelte`, Mac `HoverCardOverlay.swift`, TUI `K` card shows type and properties lines. Keys: `j/k` scroll, `Enter` open, `Ctrl-w f` split, `y` copy link, `p` pin (SPEC-KEYMAP update with vectors, all clients, `change: parity`).
- Motion: spring fade <= 150 ms, none under Reduce Motion. Budget: show <= 1 frame after the timer, no layout shift.

### Wave C - drop the book switcher, Início takes over (p2, [[LUMI-144 Tirar a troca de livros em menu e reaproveitar a Início; Início ganha New book,|LUMI-144]])
- Spec first: SPEC-PARTE2 §2 (chip + switcher), SPEC-NAVEGACAO §3.3 (the switcher layer disappears), SPEC-KEYMAP (`gb` -> `home.open`, `[`/`]` stay as quick cycle: recommended, `g1-9` stay), SPEC-LIVROS where the switcher is named. Início gains "Novo livro", "Ligar livro de um servidor", "Contas e servidores" as commands (rows and palette entries `book.new`, `book.link`, `accounts.open`) and the books-by-account list with filter; the chip click and `gb` open Início in the focused pane. The chip keeps the sync dot and name.
- Web: delete `BookSwitcher.svelte`, `book-switcher.ts` (+tests), keep reusable `books-nav.ts`; extend `book-home.ts` + home view; update `VaultHomeView.nav.test.ts`, `home-en.test.ts`. Mac: remove `BookSwitcherView.swift`, extend `InicioView.swift`. TUI: `switcher.go` folds into `view_home.go`; goldens `go test ./ui -update`.
- Acceptance: no dropdown anywhere; `gb`, chip click, palette "Livros" land on Início with the filter focused; New/Link/Accounts reachable by `f` hints and the keyboard; pt-BR/en; narrow screens use the same Início; `[`/`]` still cycle with the toast.
- Opus review: no (UI only). Depends on nothing; touches the same files as other briefs that touch Início (settings/books briefs: coordinate with the books and servers brief).

### Wave D - hint mode parity and reading interaction (p1)
- Spec (SPEC-NAVEGACAO §3.2 add): in Reading/visualization every link (note, folder, external, wikilink), task checkbox, callout fold toggle, footnote ref, heading `#` anchor and table cell link gets a label, in reading order, also inside tables, callouts and transclusions. Activation goes through the same path as a click.
- Web: verify `HINT_SELECTOR` covers `span.md-task[data-task]`, links in `.md-table`, `summary`; add tests: `f` label on a reader task toggles it through `ontoggletask`/headless `ops()` path; `f` label on a link opens it; `F` opens in vsplit; hidden/offscreen not labelled; max 196. Mac: tests for `LumiHints` on the same cases (no GUI launch; offscreen render). TUI ([[LUMI-133 TUI navegação, lacunas painel lateral, dicas fora da tela de projetos, Space h|LUMI-133]]): extend `ui/hints_pane.go` to the reader preview (links, tasks) and to non-project screens (settings, books, explorer rows) plus `Space h`; goldens.
- Shared vectors: `spec/vectors/hints/targets.json` (rendered fixture -> expected target kinds), alongside `labels.json`.

### Wave E - links in tables and folder links (p2, [[LUMI-145 Links relativos dentro de tabela (code span como texto do link, para pasta .|LUMI-145]]; spec first)
- Spec (SPEC-LFM links, SPEC-PARTE2 §3): a link whose resolved target is a **folder** (trailing `/`, or an existing directory in the book) opens that folder in the floating explorer (focus on it); `.md` opens the note; a link with a code span as its text is a normal link; both kinds are `f` targets and hover cards (folder card: item count). Table cells use the same inline parser; a row is rendered raw only if the GFM table rule rejects it, and a cell containing `|` inside a code span must be written `\|` (document, and make the renderer tolerant if marked allows).
- Vectors: `spec/vectors/lfm/` cases for the owner's table (code-span text, `./apps/erp/`, `.md`, mixed row). Web: `markdown.ts` + `link-open.ts` (new `kind: 'folder'`) + explorer reveal; Mac: reader link path + `AppState+Links.swift`; TUI: Enter/hint on a folder link opens the explorer there.
- Acceptance: the owner's table renders as a table, every link in it opens by click, `Enter`/`gf`, `f` label; missing target shows the "criar" affordance, never a silent no-op.

### Wave F - Mac/TUI navigation gaps (p3, [[LUMI-137 Explorador do Mac colunas Miller desalinhadas (coluna do meio vazia, filhos|LUMI-137]], 130, 133, 140)
- Mac: reproduce [[LUMI-137 Explorador do Mac colunas Miller desalinhadas (coluna do meio vazia, filhos|LUMI-137]] in a layout test first (`Sources/LumiKit/Explorer`, three-column stack with a file selected and with a nested shard); fix; then [[LUMI-130 Navegação no Mac, lacunas painel do card no Kanban de nota, ajuste Painel|LUMI-130]] items (Kanban card panel per SPEC-NAVEGACAO §4, "Painel lateral" setting in `Preferences` + SPEC-SETTINGS registry row, ManageBooksSheet keys, search icons per §6). TUI [[LUMI-133 TUI navegação, lacunas painel lateral, dicas fora da tela de projetos, Space h|LUMI-133]]: panel, `Space h`, icons `auto = ascii`, hints outside projects (shared with D).
- Opus review: no.

### Wave G - Reading (p2; [[LUMI-4 Leitura|LUMI-4]], 38, 41, 42, 43)
- Answer to the owner: **not finished**. R0 exists on web only, behind a hidden setting. Order: (G1) finish [[LUMI-38 R0 Spec, vetores e modo Paced|LUMI-38]] R0: remove `appearance.reading.enabled` from the hidden list in `settings/ui.vectors.test.ts`, expose it under Aparência -> Leitura in web/Mac/TUI (SPEC-SETTINGS + registry already defines every `appearance.reading.*` row); `Space v r` and `:ler` per SPEC-LEITURA §6; (G2) [[LUMI-41 Modelo puro no Mac|LUMI-41]] Mac pure model in `LumiKit` against `spec/vectors/reading/*` plus Paced view; [[LUMI-42 Modelo puro e comando no terminal|LUMI-42]] TUI model + `:ler`; (G3) [[LUMI-43 R1 Focus e RSVP|LUMI-43]] R1 Focus and RSVP on web and Mac (TUI RSVP line later), per SPEC-LEITURA §2-§8 including Reduce Motion (dissolves only), ORP, zen reuse, resume position per note/device.
- Spec: SPEC-LEITURA §14 needs the "gate removed" note and a status table; no data-model change. Perf: reading frame loop within PERF-BUDGETS idle-frame budget; lazy chunk (web shell.js <= 180.4 KB).

Dependencies: A -> B; E -> D (folder targets are hint targets); C and A independent; G independent (touches settings rows: coordinate with the settings brief). Other briefs: type icons ([[LUMI-181 Cores e estilos por tipo issues, arquivos e pastas|LUMI-181]]..185) feed wave B; books/servers brief for Início.

## 4. Decisions (recommended defaults; adopted unless the owner objects)
1. `gb`/chip -> Início; `[`/`]` and `g1-9` stay (recommended).
2. Folder link opens the folder in the explorer (not a folder note).
3. Pinned card = still one per window; hover delay default stays 350 ms, range 150-1000.
4. `K` card ignores pointer leave. 
5. Reading gate removed once G1 lands (reading stays opt-in per note via `Space v r`).
6. **owner**: none hard to reverse here; surface only if the owner wants `[`/`]` removed (habit).

## 5. Risks and gotchas
- Mac: KeyRouter vs `.onKeyPress` double handling (apple `7eb6b4a`): any new key (`y`, `p` in the card, `Space h`) goes through KeyRouter only.
- Web bundle: `shell.js <= 180.4 KB`; hover card, home additions and reading stay in lazy chunks. CSP in `index.html` and `nginx.conf` identical.
- Keymap change = SPEC-KEYMAP + `spec/vectors/keymap` together; remove the client from `changes_for` only when its case gates.
- Hover timers must be injectable; no real timers in tests.
- Submodules: commit in the submodule, push to origin AND gitea; umbrella bump to origin only. Commit hours via `/private/tmp/claude-501/s/054369440633/scratchpad/safe-commit.sh`. Never Co-Authored-By.
- Never launch GUI apps (no `open`, osascript); Apple visuals via offscreen renders; delete DerivedData, `.build`, generated xcodeproj afterwards; disk is low.
- `go test ./ui -update` only after reviewing golden diffs; TUI tests must not touch real `~/.config/lumi`.
- Deleting the switcher breaks tests that import it (`BookSwitcher.test.ts`, `VaultHomeView.nav.test.ts`, explorer.svelte.ts): grep before removing.

## 6. Agent prompts

Common header (paste first): "Repo /Users/vinizap/Projects/personal/lumi, read CLAUDE.md and docs/briefs/navigation-interaction.md. Work only in your submodule on `main`. Conventional commits `type(scope, area): ...`, via `/private/tmp/claude-501/s/054369440633/scratchpad/safe-commit.sh -m`, never Co-Authored-By or Claude attribution, push to origin and gitea after each commit (umbrella bumps are done by the manager). Never launch GUI apps; clean DerivedData/.build afterwards. Report: commits, tests run and results, files, deviations, open questions (under 150 words)."

**P-spec (do first, Waves A, B, C, D, E).** "Amend docs only (no code): SPEC-PARTE2 §4 hover lifecycle (single owner per window, states idle/pending/shown/closing, the close-immediately list and the K-card rule, brief section Wave A), then the Wave B card content and actions; SPEC-PARTE2 §2 + SPEC-NAVEGACAO §3.3 + SPEC-KEYMAP rows and `spec/vectors/keymap` for removing the book switcher (`gb` -> home, `[`/`]` kept); SPEC-NAVEGACAO §3.2 reader hint targets; SPEC-LFM folder links and table-cell link rule. Add vectors `spec/vectors/hover/lifecycle.json`, `spec/vectors/hints/targets.json`, LFM cases for the owner's table, with `change: parity`. Repo spec/ (lumi-spec) plus umbrella docs. Update `docs/BACKLOG.md` lines only if they now mislead."

**P-web.** "Implement Waves A, C, D, E for web-client after the spec agent lands: HoverController single owner and listeners (`views/vault/hover.svelte.ts`, `lib/hover-preview.ts`), remove BookSwitcher and extend Início (`lib/book-home.ts`, `VaultHomeView.svelte`), hint selector and reader task/link tests (`lib/hints.ts`), folder links (`lib/markdown.ts`, `lib/link-open.ts`, explorer reveal). Regression tests for each owner symptom with fake timers; vitest, `npx svelte-check`, `npm run build` and check `shell.js <= 180.4 KB`. pt-BR and en catalogs (parity tests). Then Wave B card UI and settings rows, then Wave G1/G3 reading."

**P-mac.** "Implement the same for apple-client: `AppState+Links.swift` hover lifecycle (scroll, click, blur), `HoverCardOverlay.swift`, replace `BookSwitcherView` with Início commands (`InicioView.swift`), verify `LumiHints.swift` reader cases with tests, folder links in the reader, then Wave F ([[LUMI-137 Explorador do Mac colunas Miller desalinhadas (coluna do meio vazia, filhos|LUMI-137]] test-first, 130) and Wave G2 ([[LUMI-41 Modelo puro no Mac|LUMI-41]]) and G3. Use KeyRouter only. `swift test`, offscreen renders, remove `.build`/DerivedData."

**P-tui.** "Implement for tui-client: `K` card closing rules (`ui/detail_card.go`), fold `switcher.go` into Início (`view_home.go`, `keys_home.go`), hints in reader preview and non-project screens (`ui/hints_pane.go`, `Space h`), folder links via Enter and hint, [[LUMI-133 TUI navegação, lacunas painel lateral, dicas fora da tela de projetos, Space h|LUMI-133]] (panel, icons auto=ascii), [[LUMI-42 Modelo puro e comando no terminal|LUMI-42]] `:ler`. `go test ./... && go vet ./...`, review golden diffs before `-update`, pt-BR/en with `ui/i18n_lint_test.go`."

## 7. Sizes
A: M (spec S, web M, Mac M, TUI S). B: M. C: M (web M, Mac S, TUI S). D: M. E: M. F: M. G: L (G1 S, G2 M, G3 L). Total about 3 agent-days per client in parallel; critical path: spec agent (S) then A and C.

> **Owner decisions (2026-12-07):** every recommended default in this brief is adopted.
