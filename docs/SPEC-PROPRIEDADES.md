# lumi typed properties

Status: **normative** (owner request 2026-12-11). Web ships first; Apple and the TUI follow (§12).

> "as propriedades que podem ficar na lateral ou no topo recebem tipo, e ficam fáceis de editar com intellisense, onde é possível selecionar: se for data tem um date picker, se for uma lista com valores como tag mostra as opções, se for texto segue, se for link de uma nota mostra as notas; vale também melhorar o estilo."

Every property a client shows, in the issue properties rail or top line (SPEC-QUADRO-VIVO §11) and in any frontmatter properties view, has a **type**. The type picks the editor (a date picker, a combobox with chips, a note picker, a checkbox, inline text) and the suggestions. Conformance: `spec/vectors/props/cases.json` (resolution, note references, typed dates, write routes, typed inline text) and `ops/vectors/note.json` (`note.meta.set/user-property*`). Go reference: lumi-spec `go/ops/props.go`.

## 1. Types

| type | value in YAML | editor | shown as |
|---|---|---|---|
| `text` | string | inline text | the text |
| `number` | number | inline text, numeric keyboard; `,` reads as `.` | the number |
| `date` | `YYYY-MM-DD` | date picker (§8) | date chip ("24 dez", "hoje", "amanhã"; SPEC-DATES chips), overdue in `warning` |
| `datetime` | `YYYY-MM-DDTHH:MM` (floating, SPEC-DATES §0) | date picker + time box | "24 dez 14:30" |
| `checkbox` | `true` / `false` | toggles on `Enter` / click, no editor | a check mark |
| `list` | list of strings | combobox with chips (free values) | chips |
| `tags` | list of strings, no `#` | combobox with chips over the book's tags | `#tag` chips in their label tone |
| `select` | one string of a set | combobox, single pick | the value (registry fields: name and tone) |
| `multiselect` | list of strings of a set | combobox with chips | chips |
| `person` | a username (`multi`: a list) | combobox over book members | `@user` |
| `note` | a book-relative path, `.md` kept (`multi`: a list) | note picker (fuzzy finder) | kind icon in its tone + the note's title |
| `status` | a status id | combobox over the registry | the status pill in its stage tone |
| `links` (accepted, not yet in the registry (lands with 1.12.0)) | list of strings, each an https URL or `[title](url)` (SPEC-PROJECTS §3.4); built-in on issues only, never named by a schema | a paste box (URL, `Tab`, optional title) plus the chip list (`j`/`k`, `Enter` opens, `y` copies, `e` retitles, `d d` removes) | link chips: kind icon (`link.commit`, `link.pr`, `link.repo`, site icon or `link.external`) + label, in the link colour; an invalid item as inert `ink3` text |

Two more resolve but never edit: `raw` (a map, or a list holding one: shown read-only as YAML) and `hidden` (never a row: `id`, `title` (the header), `lumi`, `key`, `rank`, `trail`, `closed_at`, `released_at`, `released_key`, `created_at`, `updated_at`, `scope`, `filter`, `rules`, `legacy*`, `kanban-plugin`, `columns`, `workflow`, `cadence`, every `lumi-*` key).

## 2. Where the type comes from (`PropResolve`, first match wins)

1. **Hidden keys** (§1) are `hidden`.
2. **Built-in issue fields** (on a `lumi: issue` note; SPEC-PROJECTS-V2 §3, `issue.set`): `status` → `status` (registry `issue_statuses`), `type` → `select` (registry `issue_types`), `priority` → `select` (`p0`–`p3`), `assignee` → `person`, `start` / `due` / `target` → `date`, `labels` → `tags`, `parent` / `epic` / `cycle` / `release` → `note`, `projects` → `note` multi, `est` → `number`, `links` → `links` (SPEC-PROJECTS §3.4; accepted, not yet in the registry (lands with 1.12.0); under 1.11.0 an issue's `links` resolves like any other key). The schema never overrides them.
3. **The book's schema**, `properties:` in book settings (Obsidian `types.json`-like): `key: <type>` or `key: {type, options?, multi?}`. `options` applies to `select`, `multiselect` and `list` (read as strings); `multi` to `person` and `note`. An unknown type or a malformed entry is ignored (resolution goes on). Stored like the other book settings (`PATCH /api/vaults/:vault/settings`, `vault.manage`); a "Propriedades" tab in Configurações do livro edits it in a later wave.
4. **Well-known keys** on every note: `tags` → `tags`; `aliases`, `cssclasses` → `list`; `remind` → `datetime`; `recurrence` → `text`; `due`, `start`, `end`, `scheduled`, `date`, `target` → `date` (`datetime` when the value carries a time).
5. **Inference from the value:** `true`/`false` → `checkbox`; a number → `number`; a valid ISO date → `date`; an ISO datetime → `datetime`; `@user` → `person`; a reference to an existing note written as one (a path with `/` or `.md`, a markdown link, a wikilink; §6) → `note` (a bare word that happens to name a note stays text); a list of `@user` → `person` multi; a list of note references → `note` multi; any other list of scalars → `list`; a map → `raw`. A quoted number (`"0042"`) and an impossible day (`2026-02-30`) stay text.
6. Otherwise **`text`**.

A key outside the writable set (§5: non-ASCII, `lumi_*`, a YAML keyword) is shown with its type but `readonly`.

## 3. Suggestions

| type | source |
|---|---|
| `tags` | the book's tags index (every note's `tags` and issue `labels`), then the registry's labels with their tones (SPEC-PROJECTS-V2 labels); typing a new one creates it |
| `list`, `select`, `multiselect` | the schema's `options` first, then the values already used for that key in the book (most used first, as far as the client has indexed them); `select` / `multiselect` with schema options accept only those |
| `person` | the book's members (username and display name); `@` is optional when typing |
| `note` | a fuzzy finder over the book's notes (title and path, kind icon in its tone); issue fields narrow it: `parent` / `epic` to issues of a higher level, `cycle` / `release` / `projects` to those kinds |
| `status`, `type`, `priority` | the registry, in order, with their tones and icons (SPEC-CORES-TIPOS); never raw ids |

At most 50 suggestions show; the filter is the shared fuzzy matcher, accent- and case-insensitive.

## 4. Writes

- **One edit, one write, one undo unit.** The built-in issue fields `issue.set` takes (`status`, `type`, `priority`, `assignee`, `start`, `due`, `labels`, `parent`, `cycle`, `release`, `projects`, `est`) go through `issue.set {issue, field, value}` (lists as `{add, remove}` deltas, so concurrent adds both survive); every other key through `note.meta.set {set}` / `{unset}`, including `target` and `epic`, which resolve as built-ins (§2.2) but belong to projects.model 1 (`issue.set` refuses them with `unsupported_model`). From 1.12.0 (accepted, not yet in the registry (lands with 1.12.0)), an issue's `links` goes through `issue.link.add` / `issue.link.remove`, one op per link (`PropRoute` answers `issue.link`; `note.meta.set` refuses to set `links` on an issue). `PropRoute(key, issue)` gives the op; clients never keep a list of their own. Each is one changeset (`u` / "Desfazer" reverts it) and one per-key last-writer-wins meta patch: the executor rewrites only that key's lines of the YAML block (SPEC-OPS §4.3), never the whole block.
- **Values:** dates as `YYYY-MM-DD`, datetimes as `YYYY-MM-DDTHH:MM` (never a zone); checkbox as a YAML bool; numbers as numbers; `tags` without `#`; `person` as the username (built-ins, `assignee`) or `@user` (other keys, so the value stays recognisable in Obsidian and by §2.5); clearing a value unsets the key (`null` for issue fields that allow it).
- **Note links are written as book-relative paths with `.md`**, double-quoted (SPEC-PROJECTS-V2 §3.4). **Never `[[ ]]`**, in any key. A wikilink already in the file is read (§6) and replaced by the path when the property is edited.
- Read-only books and Viewers see the rows without the editors.

## 5. User property keys (`note.meta.set`, registry 1.11.0)

`note.meta.set` used to accept only its allow-list. From 1.11.0 a key outside it is a **user property** when it matches `^[A-Za-z_][A-Za-z0-9_.-]{0,63}$` (the unquoted form the frontmatter scanner finds again), is not `lumi` / `lumi-*` / `lumi_*` / `lumi.*` (lumi's namespace), is not immutable (`id`, `created_at`), is not a key lumi derives or hides (`updated_at` and every hidden key of §1; the hidden keys lumi's own ops write, such as `key`, `rank`, `trail`, `closed_at` or `released_key`, stay on the allow-list and are never user properties) and is not a YAML keyword (`true`, `false`, `yes`, `no`, `on`, `off`, `null`, `y`, `n`). Its value is a scalar or a flat list of scalars, never a map. Anything else stays `invalid_args`. Agent origins follow the same rules (the agent route allowlist and `ai_policy` still apply; SPEC-AI).

## 6. Note references (`NoteRef`)

A value reads as a note when it is a book-relative path (with or without `.md`, a leading `./` or `/` dropped), a markdown link `[t](path.md)` / `[t](<path with spaces.md>)` (percent-decoded), or, for Obsidian books, a wikilink `[[name]]` / `[[name#h|alias]]`. A bare name or a wikilink resolves by its **unique** file stem (case-insensitive); an ambiguous stem is not a reference. A path with `/` never resolves by stem.

## 7. Layout and style

- **Rail** (SPEC-QUADRO-VIVO §11): a two-column grid, labels in `ink3` at the small size in a fixed left column (≈ 9 ch, sentence case, never uppercase), values in `ink1`, rows 28 px, aligned on the value's first baseline. Only set rows show; empty ones are reached with `a` (amended 2026-12-11 by SPEC-QUADRO-VIVO §11.1: the compact top line of chips and the `—` rows are retired by the quiet properties line). Built-in fields come first, in the registry order of §2.2, then the other keys in file order.
- **Placement (owner, 2026-12-11; amended the same day by the quiet note, SPEC-QUADRO-VIVO §11.1).** Properties are **closed by default everywhere**: one quiet line under the title (status, urgent priority, assignee or tags, the nearest date, task progress, late tasks, `+N`; empty values never show; overflow by `Fit`, vectors `vectors/notaline/propline.json`). `Space v p` (`issue.props.toggle`) has **one meaning in every context**: open / close the grid. The grid opens **in place of the line** and holds only the set rows plus `+ propriedade`, in the panel (docked, floating or full screen), in a pane of any width and on the TUI. The **rail is opt-in**: the device preference **Lateral** (Ajustes → Aparência → Propriedades da nota: `Linha` (default) | `Lateral`; replaces the old `Lateral | Topo` placement and the hidden state) puts the open grid in a 280 px right rail when the note is open as a whole note at least **1100 px** wide (web; Apple **1100 pt**; the full-screen panel at least 720 px / pt). The line stays under the title. Open or closed is remembered per device and per context (panel, whole note). The panel never shows the rail.
- **Hover** shows the affordance only (a faint `surface-2` wash, the type glyph at the row's end); the **focused row** gets the accent wash (one cursor, the panel's). No boxes, no fills on values except status pills and tag chips.
- **Tones** are tone names only (`toneVar`, SPEC-CORES-TIPOS), never hex: status by stage tone, type by its kind tone, priority `p0` `danger`, `p1` `warning`, `p2` `info`, `p3` `muted`, labels by their label tone, overdue dates `warning`.
- **Editors** open as a popover anchored under the value (bottom sheet on narrow screens), width 280–320 px: the filter box on top, the list below, the chips of a multi value inside the box.
- **Motion** (DESIGN-LANGUAGE §6): the popover opens on **bouncy** from its anchor (scale 0.96 → 1, opacity), closes on **snappy**; a written value flashes the row once (the remote-edit flash's own recipe, 600 ms). Reduce Motion: no transform, opacity ≤ 100 ms. Nothing animates while typing.

## 8. Typed dates (`ParseDateInput`)

The date picker's box accepts, relative to today: `hoje` / `today` / `hj`, `amanhã` / `amanha` / `tomorrow`, `ontem` / `yesterday`, `±N` / `±Nd` (days), `±Nw` / `±Ns` / `±Nsem` (weeks), a weekday in pt or en (`seg`, `segunda`, `segunda-feira`, `sáb`, `mon`, `friday`…: the next one **after** today, so `sex` on a Friday is next week's), `DD/MM` (this year), `DD/MM/AA`, `DD/MM/AAAA` and ISO. A `datetime` property also takes a trailing `H:MM` (`amanhã 14:30`, `sex às 9:00`, `tomorrow at 7:15`; a lone `14:30` is today) and an ISO datetime; a date alone stays a date. A `date` property refuses a time. Anything else is refused inline (the box shakes once, no write). It is a superset of the TUI's `date set` words (SPEC-DATES §6).

## 9. Keyboard

On the properties rows (the panel's one row list, SPEC-QUADRO-VIVO §11; `panel` context, row `field`):

| key | action |
|---|---|
| `j` / `k` | walk the rows (the panel's cursor) |
| `Enter` / `e` | edit the row: opens its editor; a checkbox toggles |
| `a` | add a property: a key box with suggestions (schema keys missing on the note, then keys used in the book); `Tab` / `Enter` accepts the key, then that key's typed editor opens (an unknown key gets inline text, typed on save by `PropCoerce`: `true` / `false` a bool, a number (`,` read as `.`, no leading zero, at most 15 digits on each side) a number, anything else the trimmed text; only a key with no value and no type yet is typed this way, an existing text value stays text) |
| `d d` | remove the property (unset), at once, with the "Desfazer" toast (`u` undoes); built-ins that cannot be unset (`title`, `type`, `status`, `projects`) refuse with a toast |

Inside an editor:

| key | action |
|---|---|
| typing | filters the suggestions (combobox, note picker) or edits the value (text, number, date box) |
| `↓` / `↑`, `Ctrl-n` / `Ctrl-p` | move in the suggestions |
| `Tab` / `Enter` | accept the suggestion; in a multi value `Tab` adds the chip and keeps the editor open, `Enter` adds and commits |
| `Backspace` on an empty box | removes the last chip |
| `Esc` | cancels (nothing is written); a second `Esc` is the panel's |
| date picker grid | `h` / `l` a day, `j` / `k` a week, `H` / `L` a month, `t` today, `Enter` picks, `x` clears |

The date picker opens with the box focused: typed text goes to the box (§8) and `Enter` accepts it; `↓` (or `Tab` on an empty box) moves the keyboard into the grid, where `hjkl`, `H` / `L`, `t`, `x` and `Enter` work and `i` / `/` return to the box. These rows are added to SPEC-KEYMAP §4.10 (context `panel`, row `field`) with the commands `prop.edit` (= `project.item.edit`), `prop.add`, `prop.remove`.

## 10. Security and LGPD

Values stay in the note's frontmatter (the user's file); suggestions read only what the session can already read (the book's notes, tags and members). User property keys never reach identity, derived or op-owned keys (§5): `updated_at` is the server's, and an agent (`lpk_`) cannot forge it through `note.meta.set` either. No property value leaves the server except through the existing sync and federation paths (`noteMeta2` carries the keys unchanged).

## 11. Conformance

- `spec/vectors/props/cases.json`: `resolve` (built-ins, schema, known keys, inference, hidden and read-only keys), `note_ref`, `date_input`, `route` (`PropRoute`: `issue.set` or `note.meta.set`; the `issue.link` route is accepted, not yet in the registry (lands with 1.12.0)), `coerce` (`PropCoerce`). Go `go/ops/props_vectors_test.go`; web `src/lib/props/types.vectors.test.ts`; Apple `Tests/LumiKitTests/Props/PropsVectorTests.swift`; the TUI calls the Go reference directly.
- `ops/vectors/note.json`: `note.meta.set/user-property`, `user-property-list-and-unset`, `user-property-non-ascii-key`, `user-property-map`, `user-property-yaml-keyword`, `user-property-derived-updated-at`, `user-property-derived-unset`, and `not-allowed` (now `lumi-segredo`).

## 12. Status

| piece | server | web | Apple | TUI |
|---|---|---|---|---|
| registry 1.11.0 (user property keys) | re-vendor the planners (`scripts/sync-spec.sh`) and drop any allow-list of its own in the PATCH meta path | planners ported | — | vendored planners |
| `links` type and `issue.link` route (SPEC-PROJECTS §3.4; accepted, not yet in the registry (lands with 1.12.0)) | after 1.12.0 | after 1.12.0 | after 1.12.0 | after 1.12.0 |
| `properties:` in book settings | store and validate (types of §1, ≤ 200 keys) | read | read | read |
| typed rail / top line, editors | — | shipped (panel: top line; full screen and panes ≥ 1100 px: rail by preference) | panel top line, full-screen and pane ≥ 1100 pt rail; typed editors to port | top line: typed `e` prompts (date words §8, member and note completion) |
| quiet line + grid (SPEC-QUADRO-VIVO §11.1, `vectors/notaline`), rail opt-in | — | M1 | M2 | M3 |
| Configurações do livro → Propriedades | — | later | later | later |
