# lumi dates: due dates, reminders, recurrence, agenda, daily notes and calendar feeds

- Status: **normative** for the server, the TUI/CLI, the web and the Apple client. Written 2026-12-02 (owner request: "compatibilidade de datação, calendário, reminders, agenda, integrar com o kanban e o canvas").
- Data that proves parity lives in `lumi-spec`: `vectors/dates/cases.json` (the reader), `ops/vectors/dates*.json` (the ops), `ops/registry.json` 1.2.0 (`date.set`, `agenda.read`, `daily.open`, `canvas.layout` `timeline`). The Go reference is `go/ops/dates.go` + `go/ops/datesops.go`. Vectors win where they are more precise than this prose.
- Related: `docs/SPEC-OPS.md` §5.4 (inline tokens), §7 (op semantics); `docs/SPEC-PARTE2.md` §4–§6 (reader, Kanban, Canvas); `docs/SPEC-AI.md` §3.4 (agent allowlist); `docs/SPEC-LIVROS.md` (feed).
- Keywords MUST / SHOULD follow RFC 2119.

## 0. TL;DR

1. **Read everything common, write one canonical form per context.** Every client reads Obsidian Tasks emoji, Dataview fields, Obsidian Kanban `@{}`/`@@{}`, obsidian-reminder `(@…)` and frontmatter dates with one shared reader. Writers emit Tasks emoji in markdown, Kanban tokens on cards, `(@date time)` for reminders, frontmatter keys for notes. An existing token keeps its form.
2. **Times are floating.** `YYYY-MM-DD` and `HH:MM` (24 h) with no zone; a device reads them in its own zone, the server in the book's `timezone` (default `America/Sao_Paulo`).
3. **Recurrence is Tasks-compatible.** Completing a recurring task or card inserts the next occurrence above it in the same op (one undo step).
4. **Three ops:** `date.set` (minimal token edit), `agenda.read` (one shared selection and sort), `daily.open` (path of the day's note, created from the book template).
5. **Calendar feed:** per-user `lpc_` tokens scoped to chosen books serve a read-only RFC 5545 feed, `GET /api/calendars/<token>.ics`, with titles only.

## 1. Reading dates

The reader works on one line (a task line, every line of a card, every line of a canvas text node). Line scanners skip fenced code and frontmatter before calling it.

| Syntax | Field | Form | Origin |
|---|---|---|---|
| `📅 2026-12-10` (also `📆`, `🗓️`) | due | `emoji` | Obsidian Tasks |
| `⏳ 2026-12-08` (also `⌛`) | scheduled | `emoji` | Tasks |
| `🛫 2026-12-01` | start | `emoji` | Tasks |
| `➕ 2026-11-20` / `✅ 2026-11-30` / `❌ 2026-11-29` | created / done / cancelled | `emoji` | Tasks |
| `🔁 every week` … | recurrence (§4) | `emoji` | Tasks |
| `🔺` `⏫` `🔼` `🔽` `⏬` | priority `p1` `p1` `p2` `p3` `p3` (read only) | `emoji` | Tasks |
| `[due:: 2026-12-10]`, `(due:: …)`; keys `due`, `scheduled`, `start`, `remind`, `created`, `done`, `completion` (= done), `cancelled`; value a date, optionally ` HH:MM` or `THH:MM` | as the key | `dataview` | Dataview / Tasks Dataview format |
| `due:: 2026-12-10` at the end of the line (`due`, `scheduled`, `start`, `remind`) | as the key | `dataview-eol` | Dataview |
| `@{2026-12-10}` | due | `kanban` | Obsidian Kanban |
| `@@{14:00}` (also `@@{9:05}`) | time | `kanban` | Obsidian Kanban |
| `(@2026-12-10 09:00)`, `(@2026-12-10)` | remind | `reminder` | obsidian-reminder |
| `#p1` … `#p3` | priority | (SPEC-OPS §5.4) | lumi |

Rules (the vectors pin each):
- A token starts at the line start or after a space or tab. Text inside `` `code` `` spans is ignored.
- A date must be a real calendar day in exactly `YYYY-MM-DD` (`2026-02-30`, `2026-2-3`, `2026-12-101` are not tokens). A time must be `H:MM`/`HH:MM` within 00:00–23:59 and is normalised to `HH:MM`.
- A `🔁` rule runs up to the next token, a ` #tag`, a ` @…`, `(`, `[` or `^`; a rule that does not parse (§4) is not a token.
- Overlaps resolve in this order: reminder, Kanban time, Kanban due, Dataview bracketed, Tasks emoji dates, `🔁`, priority emoji, Dataview end-of-line.
- The typed view (`Dates`) takes the **first** token of each field in line order. A Dataview due with a time also sets `time`. Priority falls back to `#p1..#p3`.
- Cards and canvas nodes merge their lines' views (first line first).

**Frontmatter** keys `due`, `scheduled`, `start`, `end`, `date`, `remind` (ISO date, or datetime `YYYY-MM-DD[T ]HH:MM[:SS][zone]`: the zone is dropped, the time is floating) and `recurrence` (a rule). Malformed values are ignored. `note.meta.set` now allows `scheduled`, `date`, `remind` and `recurrence` too.

**Daily notes.** A note whose path is `<folder>/<format>.md` for the book's daily setting (§5) is the daily note of that date; the path must be the canonical rendering (`2026-12-2.md` is not a daily note for `DD`).

## 2. Writing dates (canonical forms)

| Context | due | scheduled / start | time | remind | recurrence |
|---|---|---|---|---|---|
| Markdown task | `📅 d` | `⏳ d` / `🛫 d` | lives in the reminder (Tasks has no time): sets/changes the time of `(@due HH:MM)`, or of a timed Dataview due; without either it appends `(@<due> HH:MM)`; with no due date → `invalid_args` | `(@d HH:MM)` / `(@d)` | `🔁 rule` |
| Kanban card | `@{d}` | `⏳ d` / `🛫 d` | `@@{HH:MM}` | `(@d HH:MM)` | `🔁 rule` |
| Canvas text node | as markdown task | as markdown task | as markdown task | as markdown task | as markdown task |
| Note | frontmatter `due` | `scheduled` / `start`; also `end`, `date` | not a field: write a datetime `YYYY-MM-DDTHH:MM` | `remind` (`YYYY-MM-DDTHH:MM` or date) | `recurrence` |

- An existing token is edited in place and keeps its form (`[due:: …]` stays Dataview, `📆` stays `📆`). Only the value span changes (minimal edit).
- Clearing removes the token and one adjacent space (SPEC-OPS §5.4); clearing a time removes only the time part of a reminder or Dataview due.
- New tokens are appended at the end of the first line, before a trailing ` ^id` (same placement as `card.setMeta`).
- Reminders without a time fire at **09:00** local (obsidian-reminder's default).

## 3. Ops (`lumi-ops/1` 1.2.0)

### 3.1 `date.set {target, field, value}`

- `target` (`$defs/dateTarget`): on a markdown note a task `{h, n}` or `{id}` (SPEC-OPS §5.2); on a board a card `{lane, h, i}` or `{id}` (§5.1); on a canvas `{node: id}` (a text node; other node types → `invalid_args`); on any markdown or board note `{note: true}` (the frontmatter; external mode returns a `meta` patch, inline mode edits the YAML block).
- `field`: `due | scheduled | start | end | date | time | remind | recurrence` (`end`, `date` only with `{note: true}`; `time` never with it). `value`: a string, or `null` to clear. Values are validated per field (§1) and normalised (`9:30` → `09:30`, rule whitespace collapsed).
- Result `{target: <new address>, dates: Dates}`. Idempotent (setting the current value yields no edits). Canvas edits go through the canvas commit (CRDT protocol §13.1).
- Reschedule from the agenda or a calendar is `date.set` (cards: `due` and `time`).

### 3.2 `agenda.read {from, to, include?, done?, overdue?, undated?, limit?}`

Scope `vault`, read, planned by a multi-note planner over every note of the book (local and sealed books, the vectors) and served by the server from its index with the same code (`AgendaNote` per note, `LinkAgenda` over the book, then `FilterAgenda`).

Items, per note (`AgendaNote`):
- **daily**: the daily note of a date (`addr: {note: true}`), title = file stem. A daily note yields no `note` item.
- **note**: a non-daily note whose frontmatter has a date (§1); title = frontmatter `title` or file stem; `done` when its frontmatter `status` closes it (SPEC-PROJECTS §1, `StatusCloses`): case- and accent-insensitive `done, closed, feito, feita, concluído/concluída, fechado/fechada, resolvido/resolvida, cancelado/cancelada, canceled, cancelled, arquivado/arquivada`, or the last `workflow` lane of the nearest enclosing project (`<dir>/project.md` with `lumi: project`). The lane needs the whole book, so it is a book pass (`CloseAgendaByWorkflow`, like `LinkAgenda`) over each project's `ProjectWorkflow`; the server re-runs it on every query from its per-note cache.
- **task** (markdown notes): every task line outside fences; `done` for `[x]`, `[X]`, `[-]`, `✅` or `❌`; addr `{h, n, id?}`; `line` (1-based).
- **card** (boards): every card; `done` when checked, in a `**Complete**` lane, or `✅`/`❌`; addr `{lane, h, i, id?}`; `lane`, `board` (the note title).
- **canvas** (canvases): text nodes with a date; addr `{node}`; `color`; title from the first non-empty line without heading marks.
- Fields: `kind, note (path), addr, line?, order (document order), title (tokens stripped, links read as their labels: `[t](d)` → `t`, `[[x|a]]` → `a`, `[[x]]` → `x`, `[[#h]]` → `h`, embeds kept; collapsed spaces), date (the primary date: due, else scheduled, start, date, remind's date), due?, scheduled?, start?, end?, time?, remind?, recurrence?, done, overdue?, lane?, board?, priority?, tags?, assignees?, color?, status?, linked_note?`. A task's `time` is its reminder's time when the reminder falls on the primary date.

Promoted items (`LinkAgenda`, over every item of the book): `task.promote` / `card.promote` leave the item's date tokens in place (SPEC-TEMPLATES T6) and copy them into the new note's frontmatter, so the same thing would be listed twice. A **task** or **card** whose text (a task: its line; a card: all its lines) links to a note, by a wikilink or a markdown link (embeds do not count), resolved with the shared resolver (`LinkIndex` over the book's files) relative to the item's note, where that note is itself a `note` item, **and** the two share the same `due` (date) or the same `remind` (date and time), gets `linked_note` = that note's path. The first matching link wins. Different dates (the user changed one side) link nothing: both items stay.

Selection (`FilterAgenda`), `from ≤ to`, window ≤ 366 days:
- `include` ⊆ `tasks, cards, canvas, notes, daily` (default all); `done` (default false) keeps done items.
- An item is in when any of its dates is in `[from, to]`, or its span (start or date … due or end) crosses the window; else, with `overdue` (default true), an undone item due before `from` (filed under its due date); else, with `undated`, a task or card without any date.
- `overdue` on an item = not done and `due < today`.
- Dedupe: a `note` item is dropped when a **selected** task or card has it as `linked_note`; that task or card (it has the checkbox) stands for both, and clients open the note from it ("abrir nota"). When the task or card is not selected (done with `done: false`, or `include` without it) the note item stays.
- Sort: dated before undated, then `date`, then `time` (all-day first), then `note`, then `order`. At most `limit` (default and max 2000) items; `truncated: true` when cut.
- Result `{from, to, today, items, truncated?}`. The server adds `note_id` to each item, and `linked_note_id` to items with `linked_note`.

### 3.3 `daily.open {date?, template?}`

Multi-note, `note.create`, idempotent. `date` defaults to `ctx.today`. Path = `DailyPath(date, ctx.daily)`. If the note exists → no steps, `{path, date, created: false}`. Else one create step from the template (`template` arg, else `ctx.daily.template`, found like every template: a bare name in the templates folder, SPEC-TEMPLATES §1; a missing template → `not_found`; none → an empty note), rendered by the shared renderer (SPEC-TEMPLATES §2, 1.4.0): `{{date}}` (the daily format), `{{date:FORMAT}}` (pt-BR names), `{{title}}` (the file stem), `{{time}}` from `ctx.now` (left as written without a clock), `{{book}}`, `{{folder}}`, `{{cursor}}`, in the body and in the frontmatter's string values (a literal template `title` is dropped). Folder rules do not apply. Result `{path, date, created: true, cursor?}`.

### 3.4 Recurrence in `task.toggle` / `card.toggle`

Checking an unchecked item whose `🔁` rule parses and that has a reference date inserts its next occurrence **above** it, in the same plan:
- reference = due, else scheduled, else start; the new reference = the rule applied to it, or to `ctx.today` with `when done`;
- every date of the copy (due, scheduled, start, the reminder's date, Kanban `@{}`, Dataview dates) moves by the same number of days; `✅`/`❌` are dropped; `➕` becomes today; the `^id` is dropped; the checkbox is unchecked (a card without one stays without);
- a card copies all its lines; a task copies its line only. The completed item is always stamped `✅ today` (2026-12-03 lead decision: a recurring item's history is its done dates; `ctx.stamp` does not gate it), and its other stamps follow `ctx.stamp`; the copy never carries `✅`/`❌`.
- The result gains `next` (the new item's address); `task`/`card` is the completed item's new address.
- Unchecking never recurs. Moving a card into a `**Complete**` lane does not recur (only the toggle does).

### 3.5 `canvas.layout {algo: "timeline"}`

Targets as for the other algorithms. Columns: distinct primary dates of the targets' text (text nodes only), ascending, at `x = minX + k·(maxW + gap)`; undated targets fill one last column. Rows: lanes by node `color` (uncoloured first, then colours in file order); a lane band is as tall as its fullest cell; inside a (column, lane) cell nodes stack by time, then file order, at `maxH + gap` steps. Only `x`/`y` change; one multi-hunk commit.

## 4. Recurrence rules

Case-insensitive, whitespace-collapsed: `every day|week|month|year`, `every N days|weeks|months|years` (1 ≤ N ≤ 999, singular accepted), `every weekday` (Mon–Fri), `every monday[, friday]` (English weekday names, separated by `,` and/or `and`), each optionally followed by `when done`. Anything else (`every month on the 15th`, `every fortnight`) is not a rule.

Next occurrence: days and weeks add days; months and years add months **clamped to the end of the month** (Jan 31 + 1 month = Feb 28/29, like Tasks); weekday sets take the first matching day after the reference.

RRULE (calendar feed): `FREQ=DAILY|WEEKLY|MONTHLY|YEARLY[;INTERVAL=N]`, weekday sets `FREQ=WEEKLY;BYDAY=MO,…`; `when done` rules have none. RFC 5545 skips impossible month days where Tasks clamps; the feed accepts that drift.

## 5. Book settings

```json
{"timezone": "America/Sao_Paulo", "daily": {"folder": "Diário", "format": "YYYY-MM-DD", "template": "Modelos/Diário.md"}}
```

- Defaults: timezone `America/Sao_Paulo`; daily folder `Diário`, format `YYYY-MM-DD`, no template.
- `format` tokens: `YYYY`, `YY`, `MM`, `M`, `DD`, `D`, `[literal]`; `/` makes sub-folders. It MUST contain year, month and day (a format that does not round-trip a date is refused).
- **Bound books:** `vaults.book_settings` (migration 0017). `GET /api/vaults/:vault/settings` (`note.read`) returns the settings with defaults applied; `PATCH` (`vault.manage`, sessions only) takes `{timezone?, daily?, templates?, rules?}` (the last two: SPEC-TEMPLATES §3), validates (IANA zone, safe relative folder/template, format), audits `book_settings.set` and emits `vault.updated` with `fields: ["settings"]`. The executor plans with `ctx.today` in the book's zone and `ctx.daily` from these settings.
- **Local books:** `<book>/.lumi/book.yaml` with the same shape (YAML). Clients that create a local book MAY omit it.

## 6. Calendar feeds (ICS)

### 6.1 Tokens

- `lpc_` + 43 base64url characters (32 random bytes). Stored as sha256 hex with a display prefix (`lpc_` + 6). Per user, at most 20 active, at most 50 books each; every book must be readable by the user at creation.
- `POST /api/calendars {name?, books: [vault ids]}` → `201 {token, path: "/api/calendars/<token>.ics", calendar}`; the secret is shown once (clients build `server_url + path` and offer `webcal://`). `GET /api/calendars` lists (never the secret). `DELETE /api/calendars/:id` revokes (another user's → 404). Sessions only: an `lpk_` agent token gets `403 agent_forbidden` (these routes are outside SPEC-AI §3.4 and call `RequireSession`). Audit `calendar_token.create` / `.revoke` (ids only).
- Erased with the user (FK cascade). The access log redacts the token from the path.

### 6.2 Feed

`GET /api/calendars/<token>.ics`, public (registered before the authenticated group), no cookies.
- Unknown, malformed or revoked token → `404 {"error":"not_found"}` (no oracle). Rate limits: 60/min per IP, 30/min per token (`429` + `Retry-After`).
- Every fetch re-checks that the owner can still read each book of the scope; a book the user left drops out silently.
- Window: `[today − 90, today + 365]` in each book's zone; kinds tasks, cards, canvas, notes (daily notes are not events); done items included (summary prefixed `✓ `), overdue-before-window items excluded.
- Headers: `Content-Type: text/calendar; charset=utf-8`, `Cache-Control: private, max-age=300`, `ETag` (sha256 of the body; `If-None-Match` → 304), `Referrer-Policy: no-referrer`, `X-Content-Type-Options: nosniff`, `X-Robots-Tag: noindex, nofollow`.

### 6.3 Events (RFC 5545)

- `VCALENDAR` with `VERSION:2.0`, `PRODID:-//lumi//lumi-server//PT-BR`, `CALSCALE:GREGORIAN`, `METHOD:PUBLISH`, `X-WR-CALNAME` (the token's name), `X-WR-TIMEZONE` (the first book's zone, a hint), `REFRESH-INTERVAL;VALUE=DURATION:PT1H`, `X-PUBLISHED-TTL:PT1H`. `VTODO` is not used.
- One `VEVENT` per item: `UID` = first 24 hex of sha256(`vault|note_id|kind|title|n`) + `@lumi` (n = the occurrence of the same title in the note, so a rescheduled item keeps its UID), `DTSTAMP`, `SUMMARY` = title only (LGPD minimisation: no body, no tags), `URL` = the web deep link `<LUMI_PUBLIC_BASE_URL>/#/b/<vault>/n/<note>` when configured.
- An item with a time → `DTSTART`/`DTEND` (1 hour) in **UTC**, converted from the book's zone (no `VTIMEZONE`). A span (start or date … due or end) → all-day `DTSTART;VALUE=DATE` / exclusive `DTEND;VALUE=DATE`. Else an all-day event; all-day events are `TRANSP:TRANSPARENT`.
- `RRULE` (§4) for undone recurring items. A `VALARM` (`ACTION:DISPLAY`, absolute `TRIGGER;VALUE=DATE-TIME` in UTC) for undone items with a reminder.
- Lines end in CRLF and fold at 75 octets without splitting a UTF-8 sequence; TEXT values escape `\`, `;`, `,` and newlines. Golden files: `server/internal/calendar/testdata/*.ics`.
- Out of scope this wave: `.ics` import, two-way EventKit / Google sync, server push.

## 7. Clients

### 7.1 Server index

In memory per book: note id → its `AgendaNote` items, keyed by the note row's `change_seq` and path. A query lists the book's note rows and recomputes only notes that changed, were renamed, are new, or after a daily-setting change; deleted notes drop out. The body is the live CRDT text when a room holds the note (as `/content`), else the file. No table: a restart rebuilds lazily. Books over 20 000 notes answer `truncated`.

### 7.2 TUI / CLI

| Command | Does |
|---|---|
| `lumi agenda [--days N] [--from D] [--book B] [--done] [--undated] [--json]` | `agenda.read` over every book of this terminal (or the named ones), merged and grouped Anteriores / Atrasadas / Hoje / Em andamento / Amanhã / Próximos 7 dias / Mais tarde / Sem data. Atrasadas is exactly the planner's `overdue`; an item filed before today that is not overdue is a running span (start or date ≤ today ≤ end or due, e.g. a sprint, shown `start→end`) under Em andamento, else a past item (done with `--done`, or a past date without a due) under Anteriores; JSON `{from, to, today, items:[{book, book_id, note_id?, …item}]}` |
| `lumi agenda --watch` | polls every 30 s and prints each reminder once when it comes due (bell + line; `--json` one object per line) |
| `lumi remind list [--days N] [--book B] [--json]` | upcoming reminders, nearest first |
| `lumi daily [data] [--book B] [--template T] [--json]` | `daily.open`; prints the book path, the file for local books (and for bound books once synced here), else for bound books `lumi open` and the note id when known |
| `lumi date set <livro>/<nota> <campo> <valor\|nenhum> [--match T \| --line N \| --node ID \| --note]` | `date.set`; dates accept `hoje`, `amanhã`, `ontem`, `±Nd`, `DD/MM[/AAAA]`, ISO; fields also in pt-BR (`prazo`, `agendado`, `início`, `fim`, `hora`, `lembrete`, `repetir`) |
| `lumi calendar token create --book B [--book B2] [--name N]` / `list` / `revoke <id>` | `lpc_` tokens; prints the URL and the `webcal://` form once |

`lumi op date.set|agenda.read|daily.open --args …` keep working for scripts and MCP (`lumi_date_set`, `lumi_agenda`, `lumi_daily_open`).

### 7.3 Web and Mac

Agenda, calendar, Kanban and canvas views, the Kanban Reading-mode moves and reminders follow the batch contract (`scratchpad/batch-dates/CONTRACT.md` §3–§4) and are specified with those clients. They plan `date.set` / toggles locally (§11 of SPEC-OPS) and read `agenda.read` from the server for bound books, the local planner for local books.

## 8. Security and LGPD

- Calendar tokens are read-only, revocable, scoped, hashed at rest, rate-limited, never logged, and never reachable by agents. A leaked URL exposes titles and dates of the chosen books only; revocation is immediate.
- The feed carries titles only. No body text, tags, people or note paths leave the server through it (the deep link carries ids).
- `agenda.read` and `date.set` are ordinary ops: agents reach them through `/ops` within role ∩ token scope ∩ `ai_policy` (SPEC-AI §3.2). `daily.open` needs `note.create`.
- `vaults.book_settings` holds no personal data.

## 9. Decisions made in this wave

| # | Decision |
|---|---|
| D1 | `agenda.read` is `scope: vault` with `executor: planner`: vault-scope planners count as multi-note planners in the registry checks (spec, server, TUI). |
| D2 | Book settings live in `vaults.book_settings` (JSONB) for bound books and `.lumi/book.yaml` for local books; SPEC-LIVROS had no settings store. Default daily folder `Diário`. |
| D3 | The agenda index is in memory (no table); migration 0017 carries only `book_settings` and `calendar_tokens`. |
| D4 | Times in the feed are UTC (no `VTIMEZONE`); timed items last one hour. |
| D5 | A task's time is the reminder's time (Tasks has no time token); `time` on a note target is refused (write a datetime instead). |
| D6 | The feed includes done items (`✓ ` prefix) and skips daily notes; `RRULE` and `VALARM` only on undone items. |
| D7 | Registry 1.2.0 (after links 1.1.0); `metaKey` gains `scheduled`, `date`, `remind`, `recurrence`; vector `ctx` gains `daily`. |
| D9 | (2026-12-03, lead decision) Note done-ness in the agenda uses SPEC-PROJECTS' `StatusCloses` (folded closing words + the project's last workflow lane); agenda titles read links as labels; a recurring completion is always stamped `✅`; inline mode reads `lumi: sprint` for `ctx.stamp` from the note's own frontmatter. Vectors `agenda.read/closing-statuses*`, `agenda.read/link-titles`, `task.toggle/recurring-*`, `task.toggle/inline-*`. |
| D8 | (2026-12-03, lead decision) `agenda.read` dedupes promoted items: a task or card linking a dated note with the same due or remind carries `linked_note` and the note's own item is dropped (§3.2). Registry unchanged (`agenda.read` declares no result schema); vectors `agenda.read/dedupe-*` in `ops/vectors/dates-multi.json`. Clients: web agenda/Início "↗ abrir nota" + calendar ↗ mark, TUI `lumi agenda` "↗ <nota>", Mac agenda rows "↗ abrir nota" and the item menu. |
