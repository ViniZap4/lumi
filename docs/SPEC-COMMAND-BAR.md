# The smart command bar (SPEC-COMMAND-BAR)

Status: **normative**, 2026-12-07 (issue LUMI-208, epic LUMI-207; also fixes LUMI-212). Applies to web, Apple (Mac first) and TUI. "The bar" is what `Space Space`, `⌘K` (web, Mac) and `Space ;` open today: the palette (`web-client/src/lib/palette.ts` + `components/CommandPalette.svelte`, `apple-client/App/Sources/Shell/CommandPalette.swift`, `tui-client/ui/palette.go`). Keys live in [`SPEC-KEYMAP.md`](./SPEC-KEYMAP.md) (§9 here is the diff); visuals and motion follow [`DESIGN-LANGUAGE.md`](./DESIGN-LANGUAGE.md); numbers follow [`PERF-BUDGETS.md`](./PERF-BUDGETS.md); the agenda/ops it calls are [`SPEC-OPS.md`](./SPEC-OPS.md).

Owner rule applied: every open question (§14) takes the recommended default. Owner decisions of 2026-12-07 are fixed and quoted as "decided".

## 1. Principles

1. **Nothing typed = today.** No prefix keeps the current palette: commands and notes, recents first. Nothing a person does today changes.
2. **One leading character picks the meaning.** The first character of the query is the *prefix* (§2). It shows as a chip at the left of the input; the footer lists the prefixes so they are discoverable without memorising.
3. **Same grammar on web, Mac and TUI**, shared vectors (§12). Only the layout adapts (§5).
4. **Keyboard first, mouse friendly.** Every prefix is one key; every state is reachable and leavable by keyboard (Backspace on an empty input leaves a chip, `Esc` closes).
5. **Typing never waits.** Results for the visible list come from memory; previews and full-text load lazily and are cancelled by the next keystroke (§8).

## 2. Grammar

The query is parsed on every keystroke by one pure function `parseBar(raw, ctx) -> {prefix, scope?, term, path?}` (vectors §12). Only the first character of the raw input counts, and only when the input has no chip yet.

| Typed | Mode | Lists | Layout | Enter |
|---|---|---|---|---|
| (empty) | `all` | recents first: commands, notes, books, themes | compact | run / open |
| `text` | `all` | fuzzy over commands + notes + books + themes (today) | compact | run / open |
| `:` | `scopes` | the scope registry (§3), one row per scope | compact | enter the scope |
| `:name` / `:name␣` | `scopes` → `scope` | `:pro` filters the scope list; `:projeto␣` or Tab/Enter on a row enters it | compact | enter the scope |
| (chip) `projeto` + `term` | `scope` | only that scope's commands and items (§3), fuzzy on `term` | compact for commands, split for items | run / open |
| `/` | `path` | folders and notes of the open book as paths | split | open (Tab completes a folder) |
| `"term` | `text` | full-text hits in every note of the book (§7) | split | open note at the line |
| `#tag` | `tag` | notes and issues carrying the tag | split | open |
| `@person` | `person` | issues whose assignee is the person | split | open the issue |
| `;` (first) | `cmdline` | lumi's command line (`Space ;`, SPEC-KEYMAP §2); unchanged, no chip change | compact | run |

Rules:

- **Chip.** A recognised prefix becomes a chip on the left and is removed from the input text: `:projeto` shows chip `projeto` (scope chip, glyph `:`), `/` shows chip `/`, `"` chip `"`, `#` chip `#`, `@` chip `@`. The input then holds only `term`.
- **Entering a scope** (decided): from `:` mode, Tab or Enter on the highlighted scope, or typing `:name` followed by a space, replaces the scope list with that scope's content and sets the scope chip. A typed `:name` with a single unambiguous match enters on Space.
- **Leaving** (decided): Backspace on an empty input removes the chip (scope or prefix) and returns to `scopes` for a scope chip (the list the person came from), to `all` for any other chip. A second Backspace on the empty `scopes` state returns to `all`. `Esc` always closes the whole bar (it never leaves a chip first).
- **`:` on an empty or fresh bar** (LUMI-212): the bar switches to `scopes` mode and lists every scope at once, never an empty list. The empty-result state is also never blank: an unknown `:xyz` shows "Nenhum escopo «xyz»" / "No scope «xyz»" plus the whole scope list below it. Today web and Mac treat a lone `:` as plain text with no match; that is the bug, the TUI's `:` handling is replaced by this grammar. `:` inside the vim editor stays vim's ex line (SPEC-KEYMAP §2); the bar's `:` only exists once the bar has focus.
- **Escaping.** To search commands/notes whose name starts with a prefix character, type a space first (` /etc`): a leading space turns the query back into `all` mode (the space is trimmed). Prefix characters inside the term (`a/b`, `c#`, `e@x`) are ordinary text.
- **Leader sequences** (`Space n k`, SPEC-KEYMAP §3.1) keep working: a fresh query that is exactly a leader sequence runs the command. The check runs only in `all` mode and never fires for a prefix character.
- **Case and accents.** Matching is case-insensitive and accent-insensitive (NFD, strip combining marks) in every mode; the `"` mode follows the server (§7).
- **Mixed modes do not exist.** One prefix at a time; a second prefix character is literal text (`"a:b` searches `a:b`).

### 2.1 `/` paths

- Term is a slash path relative to the book root: `/`, `/Projetos/`, `/Projetos/lu`. Rows are folders (trailing `/`, folder glyph) and notes (the per-type icon of SPEC-NAVEGACAO §6, the note title, the path in dim text).
- The segment after the last `/` fuzzy-filters that folder's children; folders first, then notes, each by name with recents boosting (§4). With no `/` after the first (`/lu`) the filter runs over **all paths** of the book (flattened), so `/lu` finds `Projetos/lumi.md`.
- **Tab** on a folder row completes the input to that folder (`/Projetos/`) and keeps the chip; on a note row Tab completes the full path. **Enter** on a folder opens it in the floating explorer at that folder (SPEC-PARTE2 §2); on a note it opens the note (here; `Ctrl-v`/`Ctrl-s` split, as in the explorer). `Shift-Tab` / `Backspace` at a segment start goes up one segment.
- Preview (§5): a note shows its rendered start with the title; a folder lists its children (names, counts) and the first note's start.
- Source: the client's in-memory note tree (the explorer's `notetree`), so `/` works offline and on local books with no request.

### 2.2 `#tag` and `@person`

- `#tag`: tags come from frontmatter `tags` and inline `#tag` in bodies (the index the explorer/agenda already keeps; server `search` mode `tag` has the same rule). Empty term lists the book's tags with counts (Tab completes); a full tag lists notes, then issues (type `issue`) carrying it, issues with their key and status glyph.
- `@person`: people are the assignees found on issues (SPEC-PROJECTS), `assignee` frontmatter and `@name` task mentions. Empty term lists people with open-issue counts; a full name lists that person's issues, open first, then by `due`/`rank`. `@me` is the signed-in account's username.
- Both are item listings (split layout), with the matched tag/person shown as a chip on each row.

## 3. Scopes registry

A scope is a named, versioned slice of the bar's existing commands plus optional item sources. The registry is data: `spec/vectors/palette/scopes.json` (§12) holds `id`, labels, aliases and `kind`; each client binds ids to its own command ids and providers. Adding a scope is a registry row plus a vector, never a grammar change.

`kind`: `commands` (compact layout, existing palette commands whose `group` is the scope) or `items` (split layout, provider listing). Aliases are also accepted after `:` (matched as prefixes, accent-insensitive). Commands keep their `id` and appear in `all` mode as today; scope membership is only a filter.

| id | pt-BR label | en label | aliases | kind | lists | source |
|---|---|---|---|---|---|---|
| `projeto` | Projeto | Project | `proj`, `project` | items+commands | project views (Projeto, Backlog, Sprint, Roadmap, Issues, Relatórios), projects of the book, `project.*`/`sprint.*` commands | `lib/projects`, project notes |
| `issue` | Issue | Issue | `issues`, `tarefa` | items+commands | issues of the book (open first; `term` fuzzy on key/title), "Nova issue" | `issue.list` cache (SPEC-PROJECTS) |
| `ia` | IA | AI | `ai`, `agente` | commands | AI commands, `ga` actions, consents, agent runs/confirmations | SPEC-AI, `ai.*` |
| `livro` | Livro | Book | `book`, `vault` | items+commands | books (grouped by account), book settings, sync status, sharing | books store, `books.*` |
| `nota` | Nota | Note | `note`, `notas` | items+commands | recent notes, note actions (rename, move, duplicate, delete, links, outline) | recents, `note.*` |
| `paineis` | Painéis | Panes | `panes`, `layout`, `janela` | commands | splits, focus, zoom, side panel, windows, zen | `pane.*`, SPEC-NAVEGACAO §4–5 |
| `tema` | Tema | Theme | `theme`, `cor` | items | the 12 themes (live preview on highlight, SPEC-DESIGN), prose palette, motion level | themes registry |
| `conta` | Conta | Account | `account`, `login` | items+commands | accounts and servers, sign in/out, device link, export, sessions | accounts store |
| `agenda` | Agenda | Agenda | `calendario`, `hoje`, `daily` | items+commands | today, agenda days, calendar, daily notes, reminders | SPEC-DATES |
| `modelo` | Modelo | Template | `template` | items | templates of `Modelos/` (insert, new from template) | SPEC-TEMPLATES |
| `config` | Ajustes | Settings | `settings`, `ajustes` | items | settings sections and individual settings (jump) | SPEC-SETTINGS |
| `ajuda` | Ajuda | Help | `help` | items+commands | keys by context, which-key, docs | keymap bindings |

Rules:

- The `scopes` list is ordered as above, recents of scopes first (the last three entered scopes move up; stored with the bar's recents, local only). Scopes that need a book (all but `conta`, `livro`, `tema`, `config`, `ajuda`) are hidden with no book open; scopes whose capability is missing (e.g. `ia` when the book's `ai_policy` is off) are shown dimmed with the reason, not hidden.
- Each scope row shows the label, its alias in dim text and an item count when cheap (`issue 42`).
- A scope that has both commands and items lists commands first when `term` is empty, then items; with a `term`, one ranked list (§4). A "Novo …" command of the scope always stays on top of an item scope (`issue`: "Nova issue").
- Unknown or unavailable scope ids from a vector are ignored by that client (`clients` field), never an error.
- Scope ids, aliases and command ids are never translated; labels are catalog strings (`palette` area, pt-BR source, English parity-tested).

## 4. Ranking

One shared scorer so the three clients order alike (vectors `rank.cases.json`).

1. **Match score** (fuzzy subsequence, today's `FuzzyMatch`/web scorer): exact > prefix > word-start > subsequence; consecutive runs and word boundaries score higher; a match in the title beats a match in the path/group.
2. **Recency boost.** Items opened in this book in the last 14 days get `+boost` decaying linearly (items opened in the last hour sort above equal-match older ones). Boost never lifts a non-match, and never lifts an item more than one match tier.
3. **Empty term:** recents first (most recent first), then the mode's natural order (commands by group order, notes by path, issues by status then `rank`, `/` folders first).
4. **Ties:** stable by (kind order: command, note, issue, book, theme), then title, then id. Same input, same output on every client.
5. **Cap:** 80 rows rendered in `all`/`scope`, 200 in `path`, 50 in `"` (virtualised; the cap is on rows, never on the index).
6. **`"` hits** are ranked by the server (§7), the client keeps the order (no reshuffling while typing, no recency boost).

## 5. Layout

Two layouts, chosen by the mode's `layout` (§2), not by the person.

**Compact** (commands, `all`, `scopes`, `cmdline`): today's single column list. Rows: glyph, title, dim group, key hint right (the "teclas" column generated from `bindings.json`).

**Split (Telescope-style)** (decided: `"`, `/`, `#`, `@`, item-listing scopes): the list on the left (~40 % of the bar's width, min 280 px / 32 cols), the preview on the right (rest). A hairline divides them. The input stays on top, the chip left of it, the footer below.

- **Preview content.** Note/issue: the note body rendered like the split preview (same prose stylesheet; the TUI uses the glamour preview). `"` hit: the note scrolled so the matched line is vertically centred, the matched line gets a highlight band and the matched term(s) an inline mark (`==` look, the `mark` tone); other hits of the same note are dimly marked. `/` folder: child list. Scope items without a note (a theme, an account) show their own small detail card (theme: a sample, account: server and book count); a scope may have `preview: none`.
- **Lazy.** The preview of the highlighted row starts loading after the highlight rests 60 ms (web, Mac) / 100 ms (TUI), is cancelled by any further move, keystroke or close, and never blocks input. Bodies come from the open session pool, the offline replica or the local file; only then from REST (`GET .../notes/:id`). A loading preview shows nothing (no spinner, no layout shift) until ready, then arrives on **gentle** (opacity only).
- **Keys.** `Ctrl-d` / `Ctrl-u` scroll the preview a half page, `Ctrl-f`/`Ctrl-b` a page; `Ctrl-n`/`Ctrl-p`, `Down`/`Up` move the list (existing). Mouse wheel over the preview scrolls it. When the preview has focus-free scrolling, the input keeps focus; the preview is never a tab stop.
- **Narrow** (decided): below 720 px (web/Mac window) / 100 columns (TUI) the preview goes **below** the list (list 55 %, preview 45 % of the bar's height); below 480 px / 70 columns it is hidden and the list is full width; `Ctrl-d`/`Ctrl-u` then scroll the list by half a page. Phone-width web uses the existing top-sheet form.
- **Footer** (decided): one line under the list, always visible, dim: the prefixes available in the current mode, e.g. `: escopos   / caminhos   " texto   # tag   @ pessoa   ↵ abrir   Tab completar   ⌫ sair`. In a chip mode it shows that mode's keys instead (`⌫ voltar aos escopos`, `Tab completa pasta`, `Ctrl-d/u prévia`). Counts of results appear at the right (`12 de 340`). The footer hides prefixes the book cannot serve (no book: `/ " # @` are dimmed).
- **Empty and error states** are never blank: "Nada encontrado para «x»" with the footer; `"` shows the state of the search (searching, offline replicas only, too short, forbidden) in the list's first row.

### 5.1 Motion

Uses the named springs of DESIGN-LANGUAGE §6.1 only; under **suave** travel ×0.4 and no overshoot, under **reduzido** only opacity dissolves ≤ 100 ms (§6.1 table).

| Event | Motion |
|---|---|
| Bar opens | existing overlay entrance (**bouncy**, a user-commanded overlay); exit **exit** 120 ms |
| Compact → split (preview appears) | the list narrows on **glide**; the preview fades in on **gentle**; the input and chip never move |
| Chip appears / leaves | the chip scales 0.92 → 1 on **snappy** (leave: fade 140 ms); the input text shifts on **glide** |
| Entering a scope | the old rows exit (**exit**), the new rows stagger in (**gentle**, ≤ 30 ms steps, first 8 rows only) |
| Highlight moves | the highlight bar glides (**glide**); text does not move |
| Preview line reveal (`"`) | the note is placed at the line with no scroll animation on first show; the highlight band fades in (**fade** 140 ms) |
| Preview scroll (`Ctrl-d/u`) | **glide**, ≤ 220 ms, interruptible |
| Typing path | nothing animates per keystroke except the highlight; no spring on the typing path (DESIGN-LANGUAGE §7) |

TUI: the same events as the porting table (DESIGN-LANGUAGE §10): chip and rows change in the next frame, the harmonica glide moves the divider and preview scroll offset; 0 wakeups when idle.

## 6. Keys

All keys are bar-local (context `Pal`) and consistent across clients (SPEC-KEYMAP diff in §9).

| Key | Action |
|---|---|
| `Space Space`, `⌘K` (web, Mac) | open the bar in `all`; unchanged |
| `Space ;` | open the bar in `cmdline` (a leading `;`), unchanged |
| `:` `/` `"` `#` `@` as the **first character** | set the mode (§2) |
| `Tab` | in `scopes`: enter the scope; in `path`: complete the folder/path; in `tag`/`person` with an empty term: complete the highlighted tag/person; elsewhere: moves to the next row's first field only if the row has one, otherwise nothing (never leaves the bar) |
| `Shift-Tab` | `path`: up one segment; others: reverse of Tab |
| `Enter` | run / open / enter scope (§2); `Ctrl-Enter` in `path`: open the folder in the explorer instead of completing |
| `Backspace` on empty input | leave chip (§2) |
| `Ctrl-n`/`Ctrl-p`, `Down`/`Up` | move highlight (existing) |
| `Ctrl-d` / `Ctrl-u` | scroll the preview half a page (split layout) or the list (narrow, no preview) |
| `Ctrl-f` / `Ctrl-b` | scroll the preview a page |
| `Ctrl-v` / `Ctrl-s` on a note row | open in a vertical / horizontal split (as the explorer) |
| `Esc` | close the bar |
| `?` as the whole query | no meaning (a plain `all` search for `?`; help is `?` outside the bar) |

The "teclas" column of the compact list and the footer come from `bindings.json`. Hint mode, vim keys and the leader do not run inside the bar (it owns its input).

## 7. Full-text search (`"`)

### 7.1 Client behaviour

- Term shorter than 2 characters shows the hint row "Digite ao menos 2 letras"; the query is sent after the term has rested **120 ms** (debounce) and any in-flight request is cancelled by the next keystroke. Results stream into the list as they arrive; the order is the source's ranking (§4.6).
- A hit row shows: the note title and path (dim), the **line number**, and a snippet of the matching line with the matched term(s) marked, trimmed to the row width with the match in view. One row per matching line, at most **3 rows per note** in the list (the preview shows all matches of the highlighted note; `Ctrl-d/u` scroll). The footer counts hits and notes.
- Smart case: an all-lowercase term is case-insensitive, any capital makes it case-sensitive. A term in double quotes inside the term is a literal phrase (`"` then `"a b"`); otherwise words are AND-ed; no regex in v1.
- Source selection (the book's `sync_status`): **bound, online** → server endpoint (§7.2); **local book** → local index (§7.3); **bound, offline or a read replica** → replica search (§7.4), flagged "só neste dispositivo" / "device only" in the list's first row. The row also says when the result is partial (`truncated`).
- Open: `Enter` opens the note scrolled to the line with the same highlight band the preview used; `Ctrl-v`/`Ctrl-s` as §6. The line is a 1-based line number of the markdown body in the file as a client reads it (frontmatter included), so server, index and replica agree.

### 7.2 Server endpoint

**What exists.** `search` is a `lumi-ops/1` op (`server/internal/notes/ops_search.go`, run through `POST /api/vaults/:vault/ops`): a bounded linear scan of the book on disk (case-insensitive lines, title/tag/link modes, `limit` default 20, max 50, `{note, path, title, line, text}` hits in path order, `truncated`). It has no ranking, no stable snippet window, and ops are heavy for a per-keystroke path (changeset bookkeeping, idempotency keys). Wave C0 therefore uses the op (it works today, with `limit` 50); wave C1 adds the read endpoint below, built over the same matching code and later over an index (WP 2.8).

```
GET /api/vaults/:vault/search?q=<text>&limit=<n>&mode=text|title|tag&after=<cursor>
Authorization: X-Lumi-Token | Bearer   (never lpk_ unless the agent allowlist adds it)
capability: note.read
```

- `q`: 2–200 characters (400 `validation` otherwise), UTF-8, NFC. Smart case and phrase rules of §7.1; whitespace-separated words are AND-ed within a line first, then within a note (a note matches when every word appears somewhere in it; lines containing the most words rank highest).
- `limit`: default 30, max 100. `mode` default `text`. `after`: opaque cursor from `next`.
- Response `200`:

```json
{
  "hits": [
    { "note": "ulid", "path": "Projetos/lumi.md", "title": "Lumi", "line": 42,
      "text": "…the matched line, ≤ 240 runes, trimmed around the match…",
      "ranges": [[18, 25]], "score": 0.82, "updated_at": "2026-12-07T10:00:00-03:00" }
  ],
  "truncated": false, "next": null, "took_ms": 12, "indexed": false
}
```

- `ranges` are rune offsets of the matches inside `text` (so clients do not re-match). `indexed` says whether an index answered; clients show nothing different, it is for tests.
- **Ranking** (server, deterministic): (1) phrase or all-words-in-one-line > words spread across the note; (2) title or heading match boost; (3) number of matching words/occurrences with diminishing returns; (4) recency of `updated_at` as a tiebreaker only; (5) path order last. Ties never reorder between identical requests.
- **Visibility.** Only notes the caller may read (`note.read` on the vault; notes in mirror/federated books follow their link ceiling; sealed books are never searchable server-side, see SPEC-ESPELHO-SELADO, and the client uses the local index there). Frontmatter is searched but not returned as `text` lines (hits inside it report `line` with the YAML line number and `text` redacted only for keys listed in a future `search_exclude`, none today).
- **Limits.** Scan bound `searchMaxNotes` 5000 per request (`truncated: true` beyond), per-request time budget 300 ms (`truncated` on timeout, partial hits returned). **Rate limit:** 30 requests / 10 s per user per vault (burst 10), `429 {"error":"rate_limited","retry_after"}` + `Retry-After`; agent tokens are not on the allowlist. Request logs carry no `q` (§11). Budget: p99 ≤ 60 ms (PERF-BUDGETS §3.4 "search") on the §4 corpora.
- Errors: `401`, `403 capability_missing`, `404 vault_not_found`, `400 validation`, `429`. The client treats any error as "falls back to replicas" with the cause in the first row.
- Docs: `server/docs/` gets the endpoint (SPEC.md "API surface" row) when wave C1 lands.

### 7.3 Local books

A local-only book keeps a derived, rebuildable **index** next to the client's cache (never in the book directory, never synced): web `lumi-search` IndexedDB store keyed by (account/book/note) with a normalised line array and a token set; Mac `Application Support/lumi/search/<book>.sqlite` (FTS5 over note bodies, line numbers via a line table); TUI the on-disk scan of the book (the book is the files; a bounded scan, the same as the CLI `localSearch`) with an in-memory token cache per session. The index is updated incrementally by the existing watchers (fsnotify on the TUI, the feed/replica on web/Mac) and rebuilt in the background on first use, in chunks of 50 notes yielding between chunks (never > 4 ms per slice on the UI thread). A search issued while the index builds searches what is indexed and says "indexando 63 %".

### 7.4 Offline and replicas

Offline (and read-only mirrors with no network) the bar searches the **persisted replicas** (IndexedDB `lumi-offline`, `Application Support/lumi/replicas/`) of the book, through the same local index code path, restricted to notes with a replica. The first row says "Só notas disponíveis offline". Hits open the replica. Results converge on reconnect: the next keystroke goes to the server again.

## 8. Performance budgets

Added to PERF-BUDGETS §3.2 when this spec lands (tier in brackets). Reference hardware and corpora as in that file.

| Metric | Budget | Tier |
|---|---|---|
| Bar open, 10k notes, first frame | ≤ 16 ms (web/Mac), ≤ 30 ms (TUI); settled ≤ 220 ms | warn |
| Keystroke → list repaint, `all`/`scope`/`path` modes, 10k entries | p95 ≤ 8.3 ms (one frame at 120 Hz); work is O(visible rows + matches), scoring runs incrementally and yields after 4 ms | warn (block on microbench regressions) |
| `/` and `#`/`@` filter, 10k paths | ≤ 8 ms per keystroke on the in-memory tree | warn |
| Preview (split) | starts ≥ 60 ms after rest, first paint ≤ 80 ms from replica/session (≤ 150 ms cold file), cancelled in < 1 ms; **0 ms added to keystroke latency** (separate task/queue) | warn |
| `"` hit list | first results ≤ 250 ms p75 online (server ≤ 60 ms p99 + RTT), local index ≤ 120 ms for 10k notes; UI shows incremental results, never blocks | release |
| Local index build | ≤ 4 ms per UI slice; full 10k-note build in background ≤ 20 s; memory ≤ 1.5 × corpus text | release |
| Web bundle | the bar's new code (parser, scopes, preview, search client) ≤ 6 KB gzip in the entry chunk; previews and indexer lazy chunks (counted in §3.3 "lazy") | block |
| Idle | bar closed: 0 frames, no timers; bar open and idle: no rAF, no polling | release |
| Server | `GET /search` p99 ≤ 60 ms (existing row), rate limit enforced | release |

Rules: no per-keystroke network call except `"` (debounced, cancelled); `/ : # @` never touch the network; the list may never render more than the cap (§4.5); the preview can be disabled by a setting "Prévia na barra" (default on; Settings → Geral) for slow machines.

## 9. SPEC-KEYMAP diff (not applied)

Apply to `docs/SPEC-KEYMAP.md` and `spec/vectors/keymap/bindings.json` together when wave C0 starts.

```diff
 ### Hover card, palette, AI proposal
 ...
 | `<C-n>` | Pal | `palette.next` | próximo | all |  |
 | `<C-p>` | Pal | `palette.prev` | anterior | all |  |
 | `<Down>` | Pal | `palette.next` | próximo | all |  |
 | `<CR>` | Pal | `palette.run` | executar | all |  |
 | `<Esc>` | Pal | `palette.close` | fechar | all |  |
+| `<Up>` | Pal | `palette.prev` | anterior | all | LUMI-208 |
+| `<Tab>` | Pal | `palette.complete` | completar / entrar no escopo | all | LUMI-208 |
+| `<S-Tab>` | Pal | `palette.complete.back` | subir um nível | all | LUMI-208 |
+| `<BS>` | Pal (empty input) | `palette.chip.leave` | sair do escopo | all | LUMI-208 |
+| `<C-d>` | Pal | `palette.preview.scroll` n=+0.5 | rolar prévia | all | LUMI-208 |
+| `<C-u>` | Pal | `palette.preview.scroll` n=-0.5 | rolar prévia | all | LUMI-208 |
+| `<C-f>` | Pal | `palette.preview.scroll` n=+1 | prévia: página | all | LUMI-208 |
+| `<C-b>` | Pal | `palette.preview.scroll` n=-1 | prévia: página | all | LUMI-208 |
+| `<C-v>` | Pal (note row) | `palette.run` split=vertical | abrir em split | all | LUMI-208 |
+| `<C-s>` | Pal (note row) | `palette.run` split=horizontal | abrir em split | all | LUMI-208 |
```

In §2 (Contexts) the `palette` row gains: "first-character prefixes `:` `/` `"` `#` `@` and a chip (SPEC-COMMAND-BAR §2); `:` is **still unbound outside the bar and vim's ex line in the editor**". In §3 the leader table row `Space f f` / `f g` / `f b` / `f t` ("find note / grep / book / tag, palette scopes") is redefined: `f f` = bar in `all` with notes first, `f g` = bar pre-seeded with `"`, `f b` = `:livro`, `f t` = `#`. New rows (all clients): `Space ?` is **not** taken; `Space /` opens the bar in `/` mode and `Space "` opens it in `"` mode (global layer, `palette.open` mode=path|text, note "owner 2026-12-07"); `Space :` opens the bar in scopes mode (`:` through Space does not conflict with vim because Space is the leader). §5 (deliberate exceptions) adds: "the bar's `Ctrl-d/u` scroll the preview, not the vim half-page, because the bar owns its input". §4.1 gains palette entries "Buscar no texto", "Ir para pasta ou nota (caminho)", "Escopos" (ex: `:escopos`, `:buscar`).

## 10. Accessibility

Input is a combobox (`role=combobox`, list `role=listbox`, rows `role=option`, `aria-activedescendant`); chip has an accessible name "Escopo: projeto"; the preview is `aria-hidden` except a live status line announcing "3 resultados". VoiceOver on Mac mirrors this with the existing palette's accessibility traits. Focus never leaves the input. Contrast of the highlight band and mark follow DESIGN-LANGUAGE §2 tones (semantic, no hex). Reduce Motion applies (§5.1).

## 11. LGPD and security

- **Search never leaves the server/book**: a `"` query goes only to the home server of the book it searches (never to a third party, never to another account's server, never to AI). Federated book searches go to the follower's own copy through the same endpoint; they are not relayed to the home.
- **No telemetry of queries**: queries, terms, hit counts and picked results are never logged by the server access log (the `q` parameter is dropped by the log formatter, as for `?ticket=`), never sent to metrics (no `q` label, `LUMI_METRICS_VAULT_LABELS` unaffected), never written to the audit log, never stored server-side. The rate-limit key is (user, vault).
- **Local only**: scope recents and note recents are stored per device, per book, in the existing recents store; they are wiped with sign-out, `session.ended` and `vault.revoked` together with the replicas and the search index (§7.3), after the export offer.
- **Authorization**: the endpoint checks `note.read` per vault and only reads notes the caller may read; revoked access fails closed (403, index wiped on `vault.revoked`). Sealed books and E2E content are never indexed on the server. The client index of a sealed book lives only in memory.
- Agents: the route is not on the `lpk_` allowlist in v1 (SPEC-AI default-deny); an agent reads through ops with its taint rules.
- The preview renders through the same sanitiser as the reader (DOMPurify on web); the snippet `text` is plain text and is escaped by the client before marking.

## 12. Conformance vectors (describe; to be created under `spec/vectors/palette`)

A new family `palette` (`family.json`, `README.md`, schemas, like `keymap`/`suggest`). Every client runs them in its own unit tests (`web-client` `palette.vectors.test.ts`, `LumiKit` `PaletteVectorsTests`, `tui-client/ui` `palette_vectors_test.go`); a client lacking a feature lists the case ids it skips in the case's `clients`.

- `parse.cases.json`: `{id, input, chip?, expect: {mode, scope?, term, path?, layout}}`. Must cover: empty, plain text, `:` (scopes), `:` then space, `:proj`, `:projeto␣`, `:projeto` + term, `:xyz` unknown (mode `scopes`, `empty: "unknown_scope"`), `/`, `/a/b/c`, `/lu` (flat), `"x` (too short), `"abc`, `"a:b`, `#t`, `@ana`, `@me`, ` /etc` (escape space), `;` (cmdline), leader sequences (`nk`) in `all` only, and a prefix as second character (literal).
- `chip.cases.json`: key sequences with expected states: `:` Tab → chip; Backspace on empty → back to `scopes`; second Backspace → `all`; `Esc` closes; chip `"` Backspace → `all`; typing text then Backspace deletes text, not chip.
- `scopes.json`: the registry of §3 as data (`id`, `label.pt-BR`, `label.en`, `aliases`, `kind`, `layout`, `needs_book`, `requires`). Test: every id exists in each client's binding table or is listed in `clients`; labels match the catalogs (parity test).
- `rank.cases.json`: items with titles, `opened_at`, and expected order for queries (§4: tier order, recency boost bounded, tie order, caps).
- `path.cases.json`: a small tree fixture; expected rows for `/`, `/Pro`, `/Projetos/`, `/lu` flat, Tab completion results, Shift-Tab ups, Enter on folder vs note.
- `search.cases.json`: a fixture book (notes with lines) and query → expected hits (note, line, `ranges`) for smart case, phrase, AND words, multiple matches per note, accent folding, `truncated`; run against the server `search` handler, the local index and the replica path with the same expectations (ranking only for the server; clients compare sets and lines).
- `layout.cases.json`: width → layout (`split`, `below`, `hidden`) at 479/480/719/720 px and 69/70/99/100 columns, per mode.
- `footer.cases.json`: mode → footer prefixes shown/dimmed with and without a book.
- Server tests (Go, in `server/internal/notes`): `GET /search` capability, rate limit, validation, no `q` in logs (log capture), visibility on mirror/sealed books.

## 13. Rollout (waves per client)

| Wave | Server | Web | Mac | TUI | Exit |
|---|---|---|---|---|---|
| **C0: grammar** (LUMI-209, LUMI-212, LUMI-210) | none | `parseBar`, chip, `:` scopes, `/` paths over the in-memory tree, footer, Tab/Backspace; fixes the lone `:` | same, `PaletteScope` registry | same in `palette.go` (the `:` handling replaced) | `parse`, `chip`, `scopes`, `path`, `rank` vectors green on all three; keymap diff applied |
| **C1: preview + search** (LUMI-211, LUMI-213) | `GET /search`, rate limit, docs; PERF row | split layout, lazy preview, `"` via the endpoint (op fallback), local index (IndexedDB), replica search | split layout, FTS5 index, replica search | split render, scan-based local search, REST search | `search`, `layout` vectors, perf rows measured, `"` end to end |
| **C2: items and tags** | `mode=tag` | `#`/`@` item scopes, issue/project/agenda scopes, theme live preview | same | same (Issues list view as preview) | `footer` vectors, SPEC-NAVEGACAO parity |
| **C3: polish** | index (WP 2.8) behind the same API | setting "Prévia na barra", scope recents, motion tuning | same | same | perf gates `warn` → `block` after two stable weeks |

Order inside a wave: spec/vectors first (lumi-spec), then web (reference), then Mac, then TUI. Each wave updates SPEC-KEYMAP + `bindings.json`, `docs/BACKLOG.md` and the project book in the same round.

## 14. Open questions (recommended defaults adopted)

1. **Scope names with aliases or strictly one name?** Default: one id + a few aliases (§3), accent-insensitive prefix match; labels follow the UI language, ids are stable.
2. **Should plain text in `all` also surface full-text hits?** Default: no; `"` is explicit so `all` stays fast and offline-safe. A last row in `all` ("Buscar «x» no texto ↵") jumps to `"x`.
3. **`/` search over all paths vs only the current folder?** Default: the typed folder prefix scopes the listing; a first segment without a following `/` searches all paths (§2.1).
4. **`#tag` and `@person` as scopes or prefixes?** Default: prefixes (owner's table), also reachable as `:issue` filters later.
5. **Full-text endpoint vs reusing the `search` op?** Default: op in C0, dedicated `GET /search` in C1 (§7.2); both share the matcher so they cannot diverge.
6. **Regex or fuzzy full-text?** Default: no in v1 (smart case, AND words, phrase); revisit with the index.
7. **Hits per note in the list.** Default: 3 rows per note, preview shows all.
8. **Index for local books on web.** Default: IndexedDB line index; large books (> 20k notes) fall back to scan with a "busca parcial" row.
9. **Per-prefix recents.** Default: keep one recents list per book (notes, scopes); no history of typed queries (LGPD, no query storage even locally beyond the open session).
10. **Prefix characters that clash with note names** (`#hashtag`, `@alice`). Default: the leading-space escape (§2) plus the prefix chip; no settings toggle.
11. **Bar width.** Default: compact keeps today's width; split grows to min(92 % viewport, 1100 px) / 90 % columns on glide.
12. **Phone web.** Default: preview hidden, list only (§5); revisit after real use.
13. **Sealed books.** Default: `"` searches only the in-memory decrypted notes of the open session; wave after sealed books ship.
