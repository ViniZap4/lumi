# lumi templates, folder rules and task → note

- Status: **normative** for the server, the TUI/CLI, the web and the Apple client. Written 2026-12-03 (owner request: "os reminders e tarefas podem se transformar em notas; seria legal ter sistema de template, e rules de pastas").
- Data that proves parity lives in `lumi-spec`: `vectors/templates/cases.json` (the renderer, formats, rule names, rule matching, template lookup, settings validation), `ops/vectors/templates.json` (the ops), `ops/registry.json` 1.4.0. The Go reference is `go/ops/templates.go` + `go/ops/templates_ops.go`. Vectors win where they are more precise than this prose.
- Related: `docs/SPEC-OPS.md` §4.2 (ctx), §4.4 (multi-note plans), §7.1, §7.2, §7.3; `docs/SPEC-DATES.md` §3.3 (`daily.open`), §5 (book settings); `docs/SPEC-LFM.md` §3.7 (links).
- Keywords MUST / SHOULD follow RFC 2119.

## 0. TL;DR

1. **A template is a note.** Any `.md` (markdown or Kanban board) or `.canvas` file in the book's templates folder (book setting `templates.folder`, default `Modelos`). Its frontmatter is merged into the new note's (template keys first, the op's own keys win, `tags` united).
2. **One renderer.** `template.render` (`RenderTemplate`) substitutes `{{title}}`, `{{date}}`, `{{date:FORMAT}}`, `{{time}}`, `{{time:FORMAT}}`, `{{book}}`, `{{folder}}`, `{{source}}`, `{{task}}`, `{{key}}`, `{{project}}` and `{{cursor}}`, in one pass, with pt-BR month and weekday names. Obsidian core Templates' placeholders render the same. The clock comes from `ctx.now`; planners never read one.
3. **Folder rules.** Book setting `rules: [{folder, template?, name?, kind?, promote_target?}]`. The longest matching folder wins. A rule names, fills and shapes every note created in its folder by `note.create`, `task.promote` and `card.promote`, whoever calls them.
4. **Tasks and reminders become notes.** `task.promote` mirrors `card.promote`: the note gets the task's dates and tags as frontmatter and its nested lines as body; the task becomes a link to it, keeps its tokens (so it stays in the agenda) and gets a `^id`.
5. **Five ops touched or added** (registry 1.4.0): `note.create` (+`template`, `kind`, `rules`), `template.insert`, `template.list`, `task.promote`, `card.promote` (+`template`, promote-target rule); `daily.open` renders through the same renderer.

## 1. Templates

- A template is any note whose path is under the templates folder (subfolders included). Kind: `.canvas` → canvas; a board (`kanban-plugin` in its frontmatter) → board; else markdown.
- **Lookup** of a `template` argument (`TemplateCandidates`): a value with a `/` is a book path; a bare name is looked up in the templates folder first, then at the book root. Without an extension `.md` is tried before `.canvas`. `..`, a leading `/`, `\` and NUL are refused (`invalid_args`). The first candidate that exists wins; none → `not_found` (`details.template`).
- **Restricted folders** (server): a configured template the new note may not take from (SPEC-ENTERPRISE §8.5) is skipped, not an error: the note is made without it and the result has `template_skipped: true`.
- **Frontmatter of a template:** `id`, `created_at` and `updated_at` are dropped; `title` is kept only when it holds a placeholder (`title: "{{title}} — {{date}}"`), because a literal title is the template's own name (the server always writes one). Every string value (and the strings of lists and flat maps) is rendered. Values lumi cannot write back (SPEC-OPS §4.3) are dropped. Any key is allowed (templates are the owner's content, not agent-chosen keys); at most 64 keys and 8 KB of YAML.
- **Merge:** template keys, then the op's own keys win (`note.create` `meta`, the promoted item's dates, `title`, `status`…); `tags` are the union (template first, no duplicates).
- In **inline** mode (whole files: local books, the TUI) the template's frontmatter block is split off, rendered as values and written back through the meta path (`planMetaInline`): the new note's block has sorted keys. In **external** mode it is the create step's `meta`. Both give the same keys and values.
- Rules never apply inside the templates folder, so creating a new template there is always a plain create.

## 2. The renderer (`template.render`)

Placeholders are `{{name}}` or `{{name:FORMAT}}`, the name lowercase, the format without `{`, `}` or a line break.

| Placeholder | Value |
|---|---|
| `{{title}}` | The title: the name typed (before a rule's name pattern), the promoted item's title, the note's `title` (else its file stem) for `template.insert`, the file stem for `daily.open`. |
| `{{date}}` | The render date (`ctx.today`; the daily note's date for `daily.open`) in `YYYY-MM-DD` (the daily format for `daily.open`). |
| `{{date:FORMAT}}` | The render date and clock in FORMAT. |
| `{{time}}`, `{{time:FORMAT}}` | The clock (`ctx.now`) in `HH:mm`, or FORMAT. |
| `{{book}}` | The book's name (`ctx.book`). |
| `{{folder}}` | The new note's folder (book-relative, `""` at the root); the note's folder for `template.insert`. |
| `{{source}}` | `task.promote` / `card.promote`: a link from the new note to the item it came from, `#^id` included, in `ctx.link_style` (markdown `[Semana](<../Semana.md#^ab12cd>)` or wiki `[[Semana#^ab12cd]]`). `""` elsewhere. |
| `{{task}}` | `task.promote` / `card.promote`: the item's text without its tokens (dates, tags, people, `^id`). `""` elsewhere. |
| `{{key}}`, `{{project}}` | A new issue (`issue.create`, `card.promote` into a project): its `KEY-n` and the project's title (else its key). Left as written elsewhere. |
| `{{cursor}}` | Removed. The first one is the caret after creation or insertion: the result's `cursor` (UTF-16 offset in the new note's text: the body in external mode, the whole file in inline mode). |

Rules (the vectors pin each):
- **One pass.** Substituted values are never re-scanned: a title `{{date}}` stays `{{date}}`.
- **Left as written:** an unknown name (`{{nope}}`, `{{Title}}`, `{{ title }}`), a format on a name that takes none (`{{title:x}}`, `{{cursor:x}}`), `{{time}}` and any format with a time token when the runner supplied no clock, `{{book}}` when it supplied no book name. `{{date:}}` is `{{date}}`.
- **Formats** (moment.js subset, longest token first): `YYYY`, `YY`, `MMMM` (janeiro…), `MMM` (jan…), `MM`, `M`, `DD`, `D`, `dddd` (domingo, segunda-feira…), `ddd` (dom, seg…), `HH`, `H`, `mm`, `ss`, `[literal]`. pt-BR names are moment's `pt-br` (lowercase). Everything else is literal.
- **Canvas templates** (`.canvas`): values are escaped as the inside of a JSON string (`JSON.stringify` minus the quotes), so a title with `"` keeps the canvas valid. The text is otherwise kept byte for byte.
- `daily.open`'s template renders with the same function; `RenderDailyTemplate` is `RenderTemplate` with the daily format as the `{{date}}` format and no clock.

## 3. Book settings: `templates` and `rules`

```json
{"timezone": "America/Sao_Paulo",
 "daily": {"folder": "Diário", "format": "YYYY-MM-DD", "template": "Modelos/Diário.md"},
 "templates": {"folder": "Modelos"},
 "rules": [
   {"folder": "Projetos", "template": "Modelos/Projeto.md", "name": "{{date:YYYY-MM-DD}} {{title}}"},
   {"folder": "Quadros", "kind": "board"},
   {"folder": "Mapas", "kind": "canvas", "template": "Modelos/Mapa.canvas"},
   {"folder": "Inbox", "promote_target": true, "template": "Modelos/Tarefa.md"}
 ]}
```

- **Bound books:** `vaults.book_settings` (migration 0017, no new migration). `GET /api/vaults/:vault/settings` returns `templates.folder` and `rules` with defaults applied (`Modelos`, `[]`). `PATCH` (`vault.manage`, sessions only) takes `templates?` and `rules?`; `rules` replaces the whole list (`[]` clears it). Audit `book_settings.set` (which sections changed), feed `vault.updated` with `fields: ["settings"]`.
- **Local books:** `<book>/.lumi/book.yaml`, same shape in YAML.
- **Validation** (`NormalizeTemplateSettings`, shared by the server and the TUI): folders and templates are book-relative with no empty, `.`, `..` or hidden (`.x`) segment, no `\`, NUL or line break, at most 256 bytes (512 for a template); slashes around folders are trimmed; a template without an extension gets `.md`; at most 50 rules; folders unique (canonically equivalent under NFC); `kind` is `note`, `board` or `canvas`, a `.canvas` template only with `canvas` (or no kind) and a `canvas` rule only with a `.canvas` template; at most one `promote_target`; a `name` at most 200 bytes, no line break. A refused PATCH is `422` with the reason; a refused `.lumi/book.yaml` makes the template ops fail with `invalid_args` naming the file.
- **Matching** (`MatchRule`): a rule matches a note created in folder `d` when its folder is `""` (the root: a default for the whole book), equals `d`, or is a whole-segment prefix of `d` (`Proj` does not match `Projetos`). Comparison is canonical-equivalence (NFC/NFD) and case-sensitive. The longest matching folder wins; on a tie the first. The templates folder matches no rule.
- **What a rule does** on a create in its folder:
  - `name`: renders the file name (§2 with `{{title}}` = the name typed), then `SanitizeFileName`: `/`, `\`, `:` → `-`; `* ? " < > | [ ] # ^` and control characters dropped; whitespace collapsed; leading dots and surrounding spaces trimmed; at most 120 characters. An empty result falls back to the sanitised title.
  - `template`: the body and frontmatter (§1).
  - `kind`: `board` creates an Obsidian Kanban board (the `board.create` layout when there is no template), `canvas` a `.canvas` file (the empty canvas of CRDT protocol §13.1 when there is no template).
  - `promote_target`: the default folder of `task.promote` (and of `card.promote` outside a project).
- **Out of scope v1:** moving existing notes by tag or frontmatter (later, opt-in); rules on `board.create` / `canvas.create` (explicit kinds); the REST `POST /api/vaults/:vault/notes`, which never applies rules (sync and imports create files as they came: clients that want rules call `note.create`).

## 4. Ops (`lumi-ops/1` 1.4.0)

### 4.1 Planning context

`ctx` gains (SPEC-OPS §4.2):

| Field | Meaning |
|---|---|
| `now` | The wall clock in the book's zone, `YYYY-MM-DDTHH:MM[:SS]` (a zone suffix is ignored). `{{time}}`. Absent = no clock. When `today` is absent its date is `today`. |
| `book` | The book's name (`{{book}}`). |
| `templates` | `{folder}`; absent = `Modelos`. |
| `rules` | The folder rules (§3). |
| `template` | `{path, text, kind?, meta?}`: the template a single-note op names (`template.insert`), read by the runner. |

The executor fills them from `vaults.book_settings` and the vault row; the TUI from `.lumi/book.yaml` and its clock; live clients from their own settings copy.

### 4.2 `note.create {path, text?, meta?, template?, kind?, rules?}`

Multi, `note.create`. `kind`: `note` | `board` | `canvas`; `rules` defaults to `true`.
1. `path` is the name as typed. A trailing `.md` or `.canvas` is an explicit extension; the folder is its directory.
2. The folder's rule applies when `rules` is not `false`. Its `template` and `kind` apply only when the call passes neither `template` nor `kind`, and only when an explicit extension agrees with the rule's kind (`Mapas/notas.md` in a canvas folder stays markdown). Its `name` always applies.
3. Kind = `kind`, else the template's kind, else the rule's kind, else markdown. A `.canvas` path that ends up anything but a canvas is `invalid_args` (unchanged from 1.0: use `canvas.create` or `kind: canvas`); a `.md` path with a canvas kind is `invalid_args`; a canvas template with `kind: note|board` too.
4. `text` and `meta` are for markdown notes (`text` with a template is appended after the rendered body, separated by one blank line); a board takes no `text`, a canvas neither `text` nor `meta`.
5. Final path = folder + (rule name or the typed name) + the kind's extension. An existing path is `conflict`.
- Result `{path, kind? (when not markdown), template?, cursor?, rule? (the rule's folder, when the rule named or filled the note)}`.

### 4.3 `template.insert {template, at?}`

Note scope, kinds `markdown`, caps `note.edit`. The runner reads the note `template` names (§1 lookup) into `ctx.template`; a missing one, or one that is not a candidate of the argument, is `not_found`. A canvas or board template is `invalid_args`.
- `at`: `{line: N}` (1-based; the rendered text goes at the start of line N, ending with a line break; `N = lines + 1` is the end), `{cursor: U}` (UTF-16 offset; the text goes there as rendered), both → `invalid_args`. Default: appended at the end of the note like `note.append` (one blank line after the last non-blank line; leading and trailing line breaks of the rendered text trimmed). In inline mode a position inside the frontmatter moves to the first body line. The note's line breaks are used (CRLF notes get CRLF).
- Frontmatter: keys the note lacks are added; `tags` are united; existing keys keep the note's values. External mode: the op's `meta` (PATCH per key); inline: edits of the YAML block (a block insertion at offset 0 and the text insertion at 0 are one edit, block first).
- Result `{template, from, to, cursor?}` (UTF-16, in the new text).

### 4.4 `template.list {folder?}`

Multi, read, `note.read`. Every `.md` and `.canvas` note under the folder (default the templates folder), by path: `{path, name (relative, without extension), kind, preview?}`; `preview` is the body without frontmatter, leading blank lines dropped, at most 8 lines and 400 characters, placeholders raw (not for canvases). At most 200 (`truncated: true`). Result `{folder, templates, truncated?}`. Runners hand every note under the folder.

### 4.5 `task.promote {note, task, title?, folder?, template?}`

Multi, `note.create` + `note.edit`. `note` is a markdown note (a board is `wrong_kind`: use `card.promote`); `task` is a task address (SPEC-OPS §5.2).
- **Title:** `title`, else the task text without its tokens (dates, tags, people, `^id`), made file-safe like `card.promote` (`\ / : * ? " < > | [ ] # ^` → space, collapsed, at most 80 characters). Empty → `invalid_args`.
- **Folder:** `folder`, else the `promote_target` rule's folder, else the note's folder. **Template:** `template`, else the rule of that folder (a markdown template; a board or canvas rule's template is ignored). **Name:** the rule's `name`, else the title. An existing path is `conflict`.
- **Frontmatter:** `title`; `due` (`YYYY-MM-DDTHH:MM` when the task has a time), `scheduled`, `start`, `remind` (`YYYY-MM-DDTHH:MM` or a date), `recurrence` and `tags` from the task's tokens (SPEC-DATES §1); merged over the template's (§1).
- **Body:** the task's nested lines (its subtree, trailing blank lines dropped), dedented by their smallest indentation. Without a template: `# <title>`, a blank line, the nested lines. With one: the rendered template, then the nested lines after a blank line.
- **The task line** becomes `- [ ] <link> <tokens> ^<id>`: the checkbox kept as it was; the link in `ctx.link_style` (markdown `[Title](<rel/path.md>)` relative to the note's folder; wiki the shortest unambiguous `[[…]]`); every token of the line except `^id` kept in line order, as written (so the task stays in the agenda and keeps its reminder); the existing `^id`, else a generated one (SPEC-OPS §4.2). The nested lines leave the note.
- Steps: the create first, then the rewrite (insert before delete, SPEC-OPS §4.4). Result `{note, link, task (the new address), template?, cursor?}`.
- Reminders are tokens on tasks and cards, so a reminder becomes a note through `task.promote` / `card.promote`.

### 4.6 `card.promote` (1.4.0)

Gains `template?`. Folder: `folder`, else the project's `notas` (unchanged), else the `promote_target` rule's folder, else the board's folder. Template: `template`, else the rule of that folder (markdown templates only). Name: `<KEY>-<n> <title>` in a project (the key wins over a rule name), else the rule's `name`, else the title. With a template the continuation lines are appended after the rendered body; without one the body is unchanged (`# <title>` + continuation). `{{source}}` links to the board with `#^id`; `{{task}}` is the card text without tokens. Result gains `template?`, `cursor?`.

### 4.7 `daily.open`

Unchanged contract (SPEC-DATES §3.3), now on the shared renderer: `{{date}}` in the daily format, `{{date:FORMAT}}` with the full format set, `{{title}}` the file stem, `{{time}}` from `ctx.now` (left as written without a clock), `{{folder}}` the daily folder, `{{book}}`, `{{cursor}}` (result `cursor`). The template argument uses the §1 lookup (a bare name finds `Modelos/<name>.md`); a canvas template is `invalid_args`; folder rules do not apply (the daily setting decides the path).

## 5. Executor (server)

- `ctx` of every planner carries `now` (book zone), `book`, `templates`, `rules`.
- Multi-note ops that may read templates (`note.create`, `task.promote`, `card.promote`, `daily.open`) receive, besides their usual notes, the first existing candidate of their `template` argument and of every rule's template (`daily.open`: of the daily template); the planner picks. `task.promote` receives `args.note`. `template.list` receives the notes under the folder (at most 201, by path).
- `template.insert`: before planning (planning runs under the room lock), the executor reads the template (CRDT text + disk frontmatter) into `ctx.template`.
- Creates run through `createForOp` (SPEC-OPS §10): frontmatter written with the server's `id`, `title` (the template's rendered `title`, else the file stem) and timestamps; the body by the step's edits with the op origin, so the changeset reverts it.

## 6. Clients

### 6.1 TUI / CLI

| Command | Does |
|---|---|
| `lumi note create <caminho> [--template M] [--kind note\|board\|canvas] [--rules=false] [--book B]` | `note.create`; prints the path, the template and the rule that applied |
| `lumi template list [--book B] [--folder F]` | `template.list` |
| `lumi template insert <livro>/<nota> <modelo> [--at '{"line":N}']` | `template.insert` (local books read the template from the book) |
| `lumi task promote <livro>/<nota> (--line N \| --match TEXTO) [--title T] [--folder F] [--template M]` | finds the task like `lumi date set`; `task.promote`, or `card.promote` on a board |

- Local books read `templates` and `rules` from `<livro>/.lumi/book.yaml` (normalised by the shared code; a broken section fails the template ops with `invalid_args`).
- Explorer `a`: a name typed in a folder with a rule that names, fills or shapes notes is created through the shared `note.create` planner (inline mode) and written create-only; other folders keep the explorer's own create. Bound books use the server's settings, refreshed in the background when the prompt opens and cached per book (`<UserCacheDir>/lumi/books/<id>.settings.json`, 0600).
- MCP: `lumi_template_list`, `lumi_template_insert`, `lumi_task_promote` come from the registry like every other tool.

### 6.2 Web and Mac (their own batch)

Palette "Nova nota a partir de modelo…" (`Space n t`), "Inserir modelo…" (`Space i t`, `template.insert` at the caret, the result's `cursor` placed), "Transformar tarefa em nota" (`Space t n` on a task line, and the agenda/Início/calendar item menu "Transformar em nota"). A picker lists `template.list` with the preview. The explorer `a` stays a plain name prompt; the folder's rule applies. Configurações do livro → Pastas edits `templates.folder` and `rules`. Keys go into SPEC-KEYMAP and `spec/vectors/keymap` with those clients.

## 7. Security and LGPD

- Templates are notes of the same book: reading one needs nothing beyond the op's capabilities on that book; a template can never come from another book (paths are book-relative, `..` refused).
- Rendering is a pure string substitution (no expressions, no includes, no network); values are never re-scanned, so user text cannot inject placeholders.
- Agents reach these ops through `/ops` within role ∩ token scope ∩ `ai_policy` (SPEC-AI §3.2); `task.promote` and a templated `note.create` are ordinary non-destructive writes.
- `vaults.book_settings` holds folder names and patterns, no personal data. The TUI's settings cache is 0600 in the user cache dir.

## 8. Decisions made in this wave

| # | Decision |
|---|---|
| T1 | `template.render` is a shared function with its own vector family (`vectors/templates`), not a registry op: clients preview locally and every create renders through it. |
| T2 | `template.insert` is a note-scope op (live clients plan it on their text in one transaction); the template travels in `ctx.template`, read by the runner. |
| T3 | Template frontmatter goes through the meta path in both modes (sorted keys in inline files), so a file and the server agree; a literal template `title` is dropped. |
| T4 | Rule `template`/`kind` apply only without an explicit `template`/`kind` and when an explicit extension agrees; the rule `name` always applies; `rules: false` turns rules off for scripts and imports. |
| T5 | A root rule (`folder: ""`) is a book-wide default; the templates folder is exempt from every rule. |
| T6 | `task.promote` keeps every token of the line (not only dates), like `card.promote`; the nested lines move into the note. |
| T7 | `card.promote` keeps the project `notas` folder before the `promote_target` rule, and `<KEY>-<n>` names before a rule name. |
| T8 | `note.create` can make boards and canvases (`kind`); a `.canvas` path still needs a canvas kind (1.0 behaviour kept). |
| T9 | The REST create never applies rules (sync and imports); explorers and agents use `note.create`. |
| T10 | Placeholders whose context the runner did not supply (`{{time}}` without a clock, `{{book}}` without a name) are left as written; op-dependent ones (`{{source}}`, `{{task}}`, `{{folder}}`) are empty. |
| T11 | Registry 1.4.0 (1.3.0 is board.settings.set, which landed first). |
