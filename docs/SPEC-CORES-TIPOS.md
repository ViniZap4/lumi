# Colours and styles by kind: issues, files, folders and internal links (SPEC-CORES-TIPOS)

Status: **normative**, 2026-12-08. Epic LUMI-181 (children LUMI-182, 183, 184, 185, 215) and the kind half of LUMI-218. Applies to web, Apple (Mac first) and TUI unless an item says otherwise. Follows the adopted brief [`briefs/themes-colors.md`](./briefs/themes-colors.md) (owner adopted every recommended default on 2026-12-07). Builds on: [`SPEC-NAVEGACAO.md`](./SPEC-NAVEGACAO.md) §6 (icon ids and drawings), [`SPEC-PROJECTS-V2.md`](./SPEC-PROJECTS-V2.md) §4 (registries), [`SPEC-LFM.md`](./SPEC-LFM.md) §3.7/§3.13 (links, site icons), [`SPEC-SETTINGS.md`](./SPEC-SETTINGS.md) (registry, scopes), [`DESIGN-LANGUAGE.md`](./DESIGN-LANGUAGE.md) §2 and §5 (colour, icons), [`PERF-BUDGETS.md`](./PERF-BUDGETS.md). Theme files and the tone → colour derivation are SPEC-THEMES (`lumi-theme/1`, LUMI-188; not yet written): this spec only **names** tones. Vectors: `spec/vectors/kindstyle/` (they win where they are more precise than this prose).

| § | item | summary |
|---|---|---|
| 1 | Terms | kind, tone, style |
| 2 | Tone vocabulary | 8 tones + `-strong` + palette `1`–`6` + `ink`; never hex |
| 3 | Kind resolution | one pure function `kindOf(item, book)` |
| 4 | The kind table | kind → icon (SF / web / Nerd / ASCII) + default tone |
| 5 | Issue type colours | defaults, `issue_types[].tone`, surfaces (LUMI-182, 183) |
| 6 | File kind styles | where the kind icon and tone show (LUMI-184) |
| 7 | Folder styles | `explorer.folders` in book settings, inheritance, `s` picker (LUMI-185) |
| 8 | Internal link icons | kind icon before internal links (LUMI-215) |
| 9 | Accessibility and contrast | shape carries the kind, floors |
| 10 | Themes | custom themes remap tones, kinds never hold colours (LUMI-187) |
| 11 | Settings rows | two account/device toggles, one book list |
| 12 | Amendments to other specs | |
| 13 | Conformance | vectors and client tests |
| 14 | Waves | CT0 … CT4 |
| 15 | Decisions | defaults adopted; three hard-to-reverse items |

---

## 1. Terms

- **Item:** anything a list can show: a note, a folder, an attachment, a book, an external link, a pane (calendar).
- **Kind:** the result of §3, an id from §4 (`note`, `project`, `issue`, `attachment.pdf`, `folder`, …). For an issue the kind is `issue` plus the **issue type id**.
- **Tone:** a semantic colour **name** (§2) resolved through the active theme. Kinds, issue types, folders, labels and statuses store tones, never colours.
- **Style:** `{icon, tone}` for one item: the icon id (SPEC-NAVEGACAO §6, extended in §4) and the tone. The style is presentation; it never changes a file, the LFM tree or an op.

## 2. Tone vocabulary

The vocabulary is the task-status one that already ships (SPEC-PROJECTS §2: web `STATUS_TONE_VAR`, Mac `TaskStatusLook`, TUI `theme.Tone`) plus a strong variant, the six palette slots and `ink`. A stored tone MUST match `^(ink|muted)$|^(primary|secondary|accent|success|warning|danger|info)(-strong)?$|^[1-6]$` (so `ink-strong` and `muted-strong` are invalid). Everything else, **hex included**, is not a tone.

| tone | means | theme slot | web var | TUI 16-colour | `NO_COLOR` |
|---|---|---|---|---|---|
| `ink` | untoned: the row's text colour | text | `--ink-1` / inherit | default fg | none |
| `muted` | quiet, secondary | text-dim | `--ink-3` | bright black (8) | dim |
| `primary` | the theme's lamp | primary | `--color-primary` | blue (4) | none |
| `secondary` | | secondary | `--color-secondary` | magenta (5) | none |
| `accent` | | accent | `--color-accent` | cyan (6) | none |
| `success` | done, shipped | success | `--ok` | green (2) | none |
| `warning` | | warning | `--color-warning` | yellow (3) | none |
| `danger` | failure, bug | error | `--color-error` | red (1) | none |
| `info` | dates, cycles | info | `--color-info` | bright blue (12) | none |
| `<t>-strong` | same hue, more chroma and lightness gap (SPEC-THEMES derivation) | derived | `--tone-<t>-strong` | bright variant (9–14) + bold | **bold** |
| `1`–`6` | the theme's logo palette slots (already used by labels and project `color`) | logoColors[n-1] | `--palette-n` | ANSI 1–6 in order | none |

- **Resolution is the theme's job.** A client resolves a tone with one function per platform (web `toneVar(tone)`, Mac `Tone.color(in:)`, TUI `theme.Tone`) over the active theme; nothing else maps tones to colours. The colours come from [`SPEC-THEMES.md`](./SPEC-THEMES.md) §6: `success` is always the theme's `success` slot, `muted` is its `text-dim`, and `<t>-strong` is the derived deeper fill. A client that has not landed SPEC-THEMES T1 yet draws `<t>-strong` as `<t>` with the strong treatment of §9 (filled chip or bold).
- **Reading an invalid tone** (hex, unknown name, empty) in any registry or `explorer.folders`: ignore it and use the default of that entry; never error, never rewrite the file. **Writing** one is refused (`invalid_args` / `422 validation`), except that `issue_types[].tone` hex values already stored keep reading as the default (§5).
- `-soft` (the 16 % wash) is a **fill** recipe of SPEC-THEMES, not a stored tone.

## 3. Kind resolution

One pure function, ported to TS, Swift and Go and held to `kindstyle/resolve.cases.json`:

```
kindOf(item, book) -> { kind, type?, icon, tone, unregistered? }
item = { path, is_dir, meta? }     # meta = the frontmatter subset of §3.1, may be absent
book = { templates_folder = "Modelos", daily_folder?, issue_types = defaults, folders = [] }
```

Rules, first match wins:

1. `is_dir` → `folder` (style from §7).
2. The last path segment has an extension (`\.[^./]+$`) that is not a note extension (`md markdown mdown txt`, ASCII case-insensitive) and not `canvas` → `attachment.<k>` by `spec/vectors/icons/icons.json` `attachment_extensions`, else `attachment.other`.
3. Extension `canvas` → `canvas`.
4. The path is inside the templates folder (`<templates_folder>/…`, book setting `templates.folder`, default `Modelos`) → `note.template`. **Templates win over frontmatter**: an issue template holds `lumi: issue` but is not an issue.
5. `meta.lumi`:
   - `project` → `project.overview` when `meta.scope == "all"` (also accept the legacy `overview: true`), else `project`;
   - `issue` → `issue` with `type = meta.type` (string, trimmed; absent or empty → the registry's default type, SPEC-PROJECTS-V2 §3.1 "incomplete"); icon and tone from §5;
   - `cycle` → `cycle`; `release` → `release`; `sheet` → `sheet`; `slides` → `slides`;
   - v1 compatibility (SPEC-PROJECTS): `milestone` → `release`, `epic` → `issue` type `epic`, `sprint` → `cycle`;
   - any other value → continue.
6. `meta["lumi-view"] == "table"` → `view.table`.
7. `meta["kanban-plugin"]` present (any non-empty value) → `board`. A client that has the body and no frontmatter MAY also detect the Kanban text form (`isKanbanText`), but the index (§3.1) never needs the body.
8. The path is inside `daily_folder` (book setting `daily.folder`, SPEC-DATES §5) → `note.daily`.
9. Otherwise → `note`.

Paths are book-relative, `/`-separated, compared after NFC normalisation; folder prefixes compare case-sensitively (`Modelos/x.md` yes, `modelos/x.md` no). Books (`book`, `book.bound`, `book.mirror`), `view.calendar` and `link.external` are not resolved from a path; their callers name them.

### 3.1 The kind index (no file reads at render time)

`kindOf` needs only `path`, `is_dir` and five frontmatter keys: `lumi`, `type`, `scope`, `lumi-view`, `kanban-plugin` (plus the legacy `overview`). Every client keeps them in a **kind index** (`path → kind result`), built from:
- **Server books:** the note list, `/changes` and the SSE feed. The server adds `meta` to the note DTO of `GET /api/vaults/:vault/notes` and `/changes` (CT3-server): `{"lumi"?, "type"?, "scope"?, "lumi-view"?, "kanban-plugin"?, "overview"?}`, string values ≤ 64 bytes each (longer → absent), only keys present in the frontmatter, same capability as the list (`note.read`). Until it lands, clients use the frontmatter they already cached and fall back to the path-only result (rules 1–4, 8, 9).
- **Local books (Mac, TUI):** the frontmatter read when the book is indexed or a file changes (fswatch), never at render time.
- **Attachments:** the file list (SPEC.md "Files"), extension only.

The index updates on the same events that update the explorer. A render (explorer row, link, palette result) does one map lookup; it MUST NOT read a file, call the network or parse frontmatter.

## 4. The kind table

The icon columns repeat SPEC-NAVEGACAO §6 (authoritative for drawings; this table adds the **tone** column and the rows marked **new**, see §12 A1). The TUI cell is the Nerd Font `nf-fa` codepoint, with the ASCII fallback used when Ajustes → Aparência → Ícones is `ascii` (always 2 cells, glyph + space).

| kind | icon id | SF Symbol | web | Nerd | ASCII | default tone |
|---|---|---|---|---|---|---|
| `note` | `note` | `doc.text` | `markdown` | `f0f6` | `#` | `ink` |
| `note.daily` | `note.daily` | `calendar` | `daily` | `f274` | `d` | `info` |
| `note.template` | `note.template` | `doc.on.doc` | `template` | `f0c5` | `t` | `muted` |
| `project` | `project` | `square.stack.3d.up` | `project` | `f135` | `P` | `primary` |
| `project.overview` | `project.overview` | `square.grid.2x2` | `project-overview` | `f009` | `O` | `accent` |
| `issue` | by type, §5 | | | | | by type, §5 |
| `cycle` | `cycle` | `arrow.triangle.2.circlepath` | `cycle` | `f021` | `@` | `info` |
| `release` | `release` | `tag` | `release` | `f02b` | `r` | `success` |
| `canvas` | `canvas` | `rectangle.connected.to.line.below` | `canvas` | `f0e8` | `%` | `secondary` |
| `board` | `board` | `rectangle.split.3x1` | `kanban` | `f0db` | `K` | `warning` |
| `view.table` | `view.table` | `tablecells` | `table` | `f0ce` | `=` | `ink` |
| `view.calendar` | `view.calendar` | `calendar.day.timeline.left` | `calendar` | `f073` | `C` | `ink` |
| `sheet` | `sheet` | `tablecells.badge.ellipsis` | `sheet` | `f1c3` | `S` | `success` |
| `slides` | `slides` | `rectangle.on.rectangle.angled` | `slides` | `f1c4` | `s` | `accent` |
| `folder` | `folder` or a §7 folder icon | `folder` | `folder` | `f07b` | `/` | `muted` (or §7) |
| `attachment.image` | `attachment.image` | `photo` | `attach-image` | `f1c5` | `i` | `muted` |
| `attachment.pdf` | `attachment.pdf` | `doc.richtext` | `attach-pdf` | `f1c1` | `p` | `muted` |
| `attachment.audio` | `attachment.audio` | `waveform` | `attach-audio` | `f1c7` | `a` | `muted` |
| `attachment.video` | `attachment.video` | `film` | `attach-video` | `f1c8` | `v` | `muted` |
| `attachment.archive` | `attachment.archive` | `archivebox` | `attach-archive` | `f1c6` | `z` | `muted` |
| `attachment.other` | `attachment.other` | `paperclip` | `attach` | `f016` | `.` | `muted` |
| `book` / `book.bound` / `book.mirror` | same ids | §6 of NAVEGACAO | | | | `ink` |
| `link.external` | site icon / `globe` (SPEC-LFM §3.13) | | | | | the link colour (no tone) |
| `link.unresolved` | `link.note` | `link` | `link` | `f0c1` | `[` | `muted` |
| `link.commit` (issue link, SPEC-PROJECTS §3.4, registry 1.12.0) | `link.commit` | `smallcircle.filled.circle` | `link-commit` | `f10c` | `*` | the link colour (no tone) |
| `link.pr` (issue link) | `link.pr` | `arrow.triangle.merge` | `link-pr` | `f126` | `>` | the link colour (no tone) |
| `link.repo` (issue link) | `link.repo` | `books.vertical` | `link-repo` | `f1c0` | `R` | the link colour (no tone) |

- `note` is the only untoned file kind (calm: most rows of a book stay ink).
- Tones repeat across kinds on purpose (the palette is small); two kinds that share a tone always differ in shape. The kind name is the accessible label (§9).
- Kanban uses `warning`, not `danger`, so it never reads as a bug.

## 5. Issue type colours (LUMI-182, LUMI-183)

### 5.1 Defaults

Keyed by type **id**; they apply whenever the registry entry has no valid `icon` / `tone` of its own.

| type id | pt-BR name | icon id | tone | note |
|---|---|---|---|---|
| `epic` | Épico | `issue.epic` | `secondary` | default registry |
| `feature` | Feature | `issue.feature` | `accent` | default registry |
| `task` | Tarefa | `issue.task` | `primary` | default registry, `default: true` |
| `bug` | Bug | `issue.bug` | `danger` | default registry |
| `chore` | Manutenção | `issue.chore` | `muted` | default registry |
| `hotfix` | Hotfix | `issue.hotfix` (**new**) | `danger-strong` | preset in "Novo tipo", level 2; "bem mais avermelhado": filled chip |
| `test`, `teste` | Teste | `issue.test` (**new**) | `info` | preset, level 2 (the project book already registers `teste`) |
| `docs` | Documentação | `issue.docs` (**new**) | `ink` | preset, level 2 |

New icon ids (SPEC-NAVEGACAO §6 amendment A1): `issue.hotfix` = SF `flame`, web `issue-hotfix`, Nerd `f06d`, ASCII `H`; `issue.test` = SF `testtube.2`, web `issue-test`, Nerd `f0c3`, ASCII `Q`; `issue.docs` = SF `book.pages`, web `issue-docs`, Nerd `f15c`, ASCII `D`.

Resolution (`issueStyle(type, registry)`, vectors `tone.cases.json` section `issue`):
1. **Unregistered** type (not an id of the effective `issue_types`): icon `issue.unknown` **dashed**, tone `muted`, `unregistered: true`, raw type text shown (SPEC-PROJECTS-V2 §4.2). This holds even for a default id that the book's custom registry dropped.
2. Registered: icon = entry `icon` when it is a known icon id, else the §5.1 icon of the id, else `issue.unknown` (solid, not dashed); tone = entry `tone` when valid (§2), else the §5.1 tone of the id, else `muted`.

### 5.2 Storage and editing

- `issue_types[].tone` already exists (SPEC-PROJECTS-V2 §4.2; `.lumi/book.yaml` / `vaults.book_settings`). This spec only constrains its **value** to §2 (additive and backward compatible: absent = default). `ValidateIssueTypes` refuses a new hex or unknown tone on write; a stored hex keeps reading as the default (§2).
- Editing: Configurações do livro → Issues → Tipos. Each type row shows icon + chip preview; `l`/`Enter` on the Cor field opens the tone picker (the 9 tones, their `-strong` variants, `1`–`6`, and "Padrão" = remove the key), `j`/`k` move with live preview, `Enter` applies, `Esc` reverts; the Ícone field picks from the `issue.*` icon ids. "Novo tipo" offers the presets of §5.1. Writes need `vault.manage` (book settings); never reachable by `lpk_` tokens (SPEC-PROJECTS-V2 §7 rule (3)). TUI: the same rows in Ajustes → Livro (SPEC-SETTINGS S4) and `lumi book set issue_types …`.

### 5.3 Where the type colour shows (LUMI-183)

On every surface below the **type icon** takes the type tone. A **type chip** (icon + name) takes the tone for its text only when the text meets 4.5:1 (§9), else the text stays ink and only the icon is toned. A `-strong` tone draws a **filled** chip (tone fill, on-tone ink ≥ 4.5:1).

| surface | what is toned |
|---|---|
| Quadro card (project board, Kanban card that is an issue) | type icon at the card's top-left; never a coloured edge or background (a 2 px line means focus, DESIGN-LANGUAGE §5) |
| Lista row, Árvore row, Roadmap bar label | type icon; the chip column when shown |
| floating issue panel header (SPEC-NAVEGACAO §4), issue properties header | type icon + type chip |
| explorer row, pane header / tab / breadcrumb, Início recents | type icon |
| command palette results, search and grep lists, link-helper suggestions | type icon |
| hover card header | type icon + chip |
| internal links to the issue (§8) | link icon |
| TUI | icon cell in the tone's colour; Lista/Árvore type column as text in the tone when the theme passes 4.5:1, else ink |

Titles and keys (`LUMI-12`) stay ink everywhere. Hotfix vs bug: SPEC-THEMES MUST make `danger-strong` differ from `danger` by ΔE(oklab) ≥ 8 in every built-in theme; the filled chip and the `issue.hotfix` shape already make them distinct without colour.

## 6. File kind styles (LUMI-184)

Every item whose kind is resolved by §3 shows `{icon, tone}` from §4 (issues from §5, folders from §7) on: explorer rows (notes, folders and attachments, LUMI-218), pane headers / tabs / breadcrumbs, Início (recents, pinned), command palette results, the book switcher and books overview (book kinds, `ink`), the hover card header, search and grep/find lists, link-helper suggestions, the history-entry list (SPEC-NAVEGACAO §1.4), the floating panel header and **internal links** (§8). Hint labels never carry icons (unchanged).

- Only the **icon** is toned. Row titles, file names and paths stay ink; selection, focus and hover keep their own treatment (accent wash, lamp).
- In a selected or focused row the icon keeps its tone if it holds 3:1 against that row's background, else the client pulls it toward ink until it does (§9). Never invert to a light-on-tone fill for normal tones.
- Setting `appearance.kind-tones` off (§11): every icon uses the row's text colour, as before this spec; shapes are unchanged.
- TUI: the 2-cell icon in the tone's lipgloss colour; 16-colour terminals use the §2 ANSI column; `NO_COLOR` draws no colour, `-strong` bold, `muted` dim.

## 7. Folder styles (LUMI-185)

### 7.1 Storage

A book setting, travelling with the book (brief decision 2; the brief's "a book never auto-applies a **theme**" is untouched: a folder style uses only tones, so every reader's own theme colours it):

```yaml
# .lumi/book.yaml  (vaults.book_settings: {"explorer": {"folders": [...]}})
explorer:
  folders:
    - {path: Projetos, tone: primary, icon: folder.star}
    - {path: Arquivo, icon: folder.archive}
    - {path: Diário, tone: info, inherit: false}
```

- A **list** of `{path, tone?, icon?, inherit?}` (the brief sketched a map keyed by path; a list keeps the settings-registry `list` type of `books.task-statuses`/`issues.labels` and avoids quoting arbitrary folder names as YAML keys).
- `ValidateFolderStyles` (lumi-spec `go/`, server PATCH, local readers): at most 500 entries, encoded ≤ 64 KiB; `path` 1–512 bytes, NFC, book-relative, no leading or trailing `/`, no empty, `.` or `..` segment, no `\` or control character, not `.lumi` or below it, unique (exact); `tone` per §2; `icon` one of §7.2; at least one of `tone`/`icon`; `inherit` boolean (default `true`). Write: the whole list is refused with the first error. Read: invalid **entries** are dropped one by one (a style is cosmetic; one bad hand edit never unstyles the book).
- Writing needs `vault.manage` (like every book setting); never reachable by `lpk_` agent tokens. Viewers and Editors see the styles and cannot change them (the `s` picker shows "Só quem administra o livro muda o estilo das pastas").
- Local-only books store it in `.lumi/book.yaml` the same way. Nothing is ever written inside the folder itself (Obsidian parity).

### 7.2 Folder icons

A closed set (the folder is still the kind; the variant is decoration, so ASCII mode always shows `/`). No variant reuses the glyph of another kind on the same platform (`folder.star` is the outline star `f006`, not issue.feature's `f005`; `folder.archive` is `archivebox.fill`, not attachment.archive's `archivebox`):

| icon id | SF Symbol | web | Nerd | ASCII |
|---|---|---|---|---|
| `folder` (default) | `folder` | `folder` | `f07b` | `/` |
| `folder.star` | `star` | `folder-star` | `f006` | `/` |
| `folder.archive` | `archivebox.fill` | `folder-archive` | `f187` | `/` |
| `folder.inbox` | `tray` | `folder-inbox` | `f01c` | `/` |
| `folder.people` | `person.2` | `folder-people` | `f0c0` | `/` |
| `folder.code` | `chevron.left.forwardslash.chevron.right` | `folder-code` | `f121` | `/` |
| `folder.media` | `photo.on.rectangle` | `folder-media` | `f03e` | `/` |
| `folder.journal` | `book.closed` | `folder-journal` | `f02e` | `/` |
| `folder.lock` (restricted, SPEC-ENTERPRISE §8; tone `warning`, overrides any folder style) | `lock` | `folder.lock` | `f023` | `L` (the one variant that changes ASCII: access is a signal, not decoration) |

### 7.3 Effective style and inheritance

`folderStyle(path, folders)` (vectors `tone.cases.json` section `folder`):
- **icon:** the entry of `path` itself, else `folder`. Icons never inherit.
- **tone:** the entry of `path` if it has a tone; else the **nearest ancestor entry that has a tone**: its tone when that entry's `inherit` is not `false`, else stop; else `muted`. Entries without a tone are skipped while walking up.
- Files inside a styled folder keep their own kind style (§4); a folder style tones folder rows only.
- An entry whose folder does not exist is ignored; the book settings screen lists it as "pasta ausente" with Remover.

### 7.4 Rename, move, delete

The actor that executes a folder rename/move (the server for bound books, the client for local books) rewrites `explorer.folders` in the same request: every `path` equal to the old path or under `old/` gets the new prefix; a delete removes them. This is a book-settings write performed on behalf of a user who may lack `vault.manage`: it is allowed because it only follows a move the user is entitled to make, and it can only rename keys, never add or change a style. If the rewrite fails the move still succeeds and the entries become "pasta ausente".

### 7.5 Display and keys

- **Explorer:** the folder icon in its effective tone; name ink. **Breadcrumbs / pane header path:** a folder segment that has an entry (own or inherited tone) shows its 12 px icon tinted before the name; unstyled segments stay text-only. Also Início folder lists, palette folder results, hover card of a folder link, internal links to a folder (§8).
- **Key:** `s` on a folder in the explorer (all clients; free in the `explorer` context) runs `folder.style`; on a non-folder it shows "Estilo só vale para pastas". Palette entry "Estilo da pasta…" (`folder.style`, on the selected or current folder). The picker is inline under the row (narrow screens: a bottom sheet): two lines **Cor** and **Ícone**; `h`/`l` move within a line, `j`/`k` switch lines, the row previews live, `Enter` applies (one settings write), `Esc` reverts, `x` clears the style, `i` toggles "Aplicar às subpastas" (`inherit`). Mouse: right-click a folder → "Estilo…". TUI: the same picker; CLI `lumi book folder-style <path> [--tone t] [--icon i] [--no-inherit] [--clear]`.
- SPEC-KEYMAP gains the `explorer` row `s → folder.style` and a `folderstyle` context (§12 A6).

## 8. Internal link icons (LUMI-215)

External links already lead with a site icon (SPEC-LFM §3.13). Internal links lead with the **kind icon of their target**, toned by the target's kind (owner, 2026-12-07).

### 8.1 Which links

A link gets a kind icon when all hold:
- it is an inline `link` whose `href` has no scheme and does not start with `#`, or a non-embed `wikilink` (SPEC-LFM §5);
- it names something other than the current note (`[[#Título]]`, `[x](#h)` and a link that resolves to the note it is written in get none);
- it is not inside a code span or block, and its content is not only an image;
- it is not an embed (`![[…]]`, `![](…)`): transclusions and embed cards are unaffected (their cards have their own header icon).

`mailto:`, `lumi://`, `http(s)://` and any other scheme get no kind icon (`http(s)` keeps the site icon rule of SPEC-LFM).

### 8.2 Decision

| target | icon | tone | link text style |
|---|---|---|---|
| resolved note, any kind of §3 (note, daily, template, project, overview, issue, cycle, release, canvas, board, table view, sheet, slides) | the kind's icon (issue: §5 icon of its type) | the kind's tone (§4, §5); `ink` → the link colour | unchanged |
| resolved attachment (`[manual](manual.pdf)`, or a hand-typed `[[foto.png]]`) | `attachment.*` | `muted` | unchanged |
| markdown link to an existing folder (`[x](Projetos/)` or a path that is a folder) | the folder's §7 style | its effective tone | unchanged |
| ambiguous wikilink (SPEC-LFM §3.7) | the icon of the **picked** target | its tone | LFM's ambiguous warning (dotted underline, tooltip) |
| unresolved | `link.note` | `muted` | **unresolved style**: text in `--ink-3`, dashed `hairline` underline; hover card "Nenhuma nota em X" with "Criar nota" (SPEC-PARTE2) |
| kind not yet in the index (§3.1) | `note` | the link colour | unchanged; swapped in place when the index learns the kind |

Resolution reuses the shared link resolver (`spec/vectors/links`: wikilinks by shortest path, markdown links exact) over the book's path index, then one kind-index lookup. A fragment (`#Título`, `#^id`) does not change the target's kind.

### 8.3 Rendering

- Same metrics as the site icon: 14 px at the default prose size (0.875 em), 4 px before the text, on the baseline, the underline starting after it, never changing the line height; `user-select: none`, not part of copied text, not part of the LFM tree. The icon replaces nothing (internal links have no `↗` marker).
- **Surfaces:** reader, Live Preview (off the cursor line only, like the site icon), split preview, hover card (header and body), Kanban cards, canvas text nodes, the floating panel body, transcluded fragment content (links inside the fragment, not the embed), and link chips of frontmatter properties (`projects: [lumi-web](../lumi-web.md)`, the markdown form lumi writes per `link_format`; wikilinks typed by hand too) SHOULD show it. The anonymous public reader (`/p/<slug>`) shows none in v1 (it has no kind index).
- **Swap without shift:** the icon box is fixed at 14 px from the first paint; a later kind upgrade changes only the glyph and colour.
- **TUI** (glamour preview, Live-less): in `nerd` icon mode the Nerd glyph in the tone precedes the link text; in `ascii` mode no glyph is added (a bare `#`/`P` before a word reads as markdown); unresolved links keep the TUI's existing broken-link style.
- **Setting:** `appearance.link-kind-icons` (§11) off removes the icon and the accessible prefix; `appearance.kind-tones` off keeps the icon in the link colour.
- **Accessibility:** on web the icon is an `<svg role="img" aria-label="<kind name>">` inside the link, so the accessible name reads "Bug, LUMI-12 …"; Mac prefixes the kind name to the link's accessibility label; the TUI needs nothing.

### 8.4 Performance

- No file read, network request or frontmatter parse per link render; one memoised resolve per `(from folder, target)` per index version, then one map lookup.
- Live Preview decorates only the viewport, in the same decoration pass as the existing link decorations; keystroke → paint stays within PERF-BUDGETS (p95 ≤ 8.3 ms on a 20 KB note) with icons on; a note with 500 internal links resolves all of them in ≤ 2 ms (web, reference machine, warm index).
- An index change re-decorates only visible links whose target path changed kind.
- Web bundle: `shell.js` unchanged; the link-icon code lives in the reader/editor lazy chunks and uncommon glyphs come from `icons-more.ts` (lazy), drawn into the fixed box when loaded.

## 9. Accessibility and contrast

- **Never colour alone.** Every kind and every issue type has a distinct icon **shape** (the folder variants and the unknown issue type aside, which are decoration and carry text labels); each icon has the kind or type name as its accessible label. With `appearance.kind-tones` off or `NO_COLOR`, nothing is lost but colour.
- **Floors** (checked per theme by the SPEC-THEMES validator, vectors there): a tone used as an icon ≥ 3:1 against `surface-0`, `surface-1` and the selected-row background; as text ≥ 4.5:1; a `-strong` filled chip's on-tone ink ≥ 4.5:1 against the fill. When a theme misses a floor for a tone, the client pulls that tone toward ink until it passes (SPEC-THEMES §5.1, the same function on every client; a 16-colour TUI takes the nearest ANSI), at runtime and without rewriting the theme. A `-strong` fill has no floor of its own; drawn as an icon, it is pulled to 3:1.
- **Hue budget.** Kind icons ≤ 14 px are exempt from DESIGN-LANGUAGE §2.3's "≤ 2 hues per 600 × 400 region" (like site icons); prose text, titles and chrome stay within it. A link text is never toned by kind.
- **Reduce Motion:** irrelevant. No motion is added; the picker previews instantly.

## 10. Themes (LUMI-187 tie-in)

- Kinds, issue types, folders, labels and statuses store **tone names only**. A theme file (`lumi-theme/1`, SPEC-THEMES) maps tones to colours through its slots and its optional `tones:` overrides (for example `danger-strong`), so a custom or imported theme recolours every kind at once.
- A theme MUST NOT carry per-kind or per-type colours (no `kinds:` map): the kind → tone table of §4/§5 is fixed by this spec and by each book's registry, the colour by the theme. This keeps a shared book's look under each reader's own theme.
- A book never auto-applies a theme (brief decision 2); book themes are offered, folder styles only pick tones.

## 11. Settings rows

Added to `spec/settings/registry.yaml` (next registry version):

| id | type | default | scopes | platforms | label (pt-BR / en) |
|---|---|---|---|---|---|
| `appearance.kind-tones` | bool | `true` | account, device | web, apple, tui | "Cores por tipo" / "Colours by kind" (help: "Ícones de notas, issues e pastas com a cor do tipo.") |
| `appearance.link-kind-icons` | bool | `true` | account, device | web, apple, tui | "Ícones nos links internos" / "Icons on internal links" (help: "Mostra o tipo do destino antes do link.") |
| `books.explorer.folders` | list | `[]` | book | web, apple, tui | "Estilo das pastas" / "Folder styles" (help: "Cor e ícone por pasta, guardados no livro.") |

The issue type tone needs no row (part of `books.issue-types`).

## 12. Amendments to other specs (to apply when this spec merges)

- **A1 SPEC-NAVEGACAO §6** (`docs/SPEC-NAVEGACAO.md:259`): replace the "Color" bullet ("only issue types and `project.overview` carry a tone") with a pointer to this spec's §4/§5; add rows `issue.hotfix`, `issue.test`, `issue.docs` and the folder icons of §7.2; `spec/vectors/icons/icons.json` gains the same ids.
- **A2 SPEC-PROJECTS-V2 §4.1/§4.2/§4.3 and §3.2**: `tone` values per §2 on `issue_types` **and** `issue_statuses` (the stage tones of SPEC-QUADRO-VIVO §2.3 use them), the labels' `color` and the project / v1 epic `color` property; default tones of §5.1; presets `hotfix`, `test`, `docs`. On write every validator refuses hex: `spec/go/ops/projects.go:806` `reColor` (accepts `#rrggbb` and any `[a-z][a-z0-9-]*` today) is used by `validRegEntry` (both registries), the epic and project `color` args (`projects.go:914`, `projects2_views.go:253`) and the `color` property patch (`projects2_views.go:377`); all switch to the §2 grammar. Stored hex keeps reading as the default.
- **A3 DESIGN-LANGUAGE** §2.3 (`:90`): kind icons exempt from the hue budget; §5 (`:194`): "at rest the only icons on screen…" gains internal link icons and toned explorer icons.
- **A4 SPEC-LFM §3.13**: a sibling "Rendering note (kind icons)" pointing to §8; §3.7 defines the unresolved style of §8.2.
- **A5 SPEC-SETTINGS**: the three rows of §11; §4's book row "Never: UI chrome, theme" gains "folder styles are book data (tones only), not chrome".
- **A6 SPEC-KEYMAP**: `explorer` `s → folder.style`; context `folderstyle` (`h l j k Enter Esc x i`); cases land with their own `change` marker (`"CT"`, added to `keymap.schema.json`'s enum), not `Q7`.
- **A8 SPEC-PROJECTS §2.1** (`docs/SPEC-PROJECTS.md`, task status registry): the `tone` token (`[a-z0-9-]{1,32}` today) is a §2 tone on write; an invalid stored one reads as the entry's default tone. Status `icon` tokens stay their own family (they are not kind icons).
- **A7 SPEC.md / server**: `meta` on the note DTO (§3.1); `ValidateFolderStyles` on `PATCH /api/vaults/:vault` book settings; folder move rewrites `explorer.folders` (§7.4).

Contradictions found (fixed by the amendments above or by the client waves):
- **C1** `docs/SPEC-NAVEGACAO.md:259` says only issue types and `project.overview` are toned; this spec tones every kind but `note`.
- **C2** `spec/go/ops/projects.go:806` (`reColor`, used by `validRegEntry` for `issue_types[].tone` and `issue_statuses[].tone`, and by the epic/project `color` validators) accepts hex and any lowercase token; the brief and SPEC-PROJECTS-V2 §4.3 say tones are never hex. SPEC-PROJECTS §2.1's task-status `tone` grammar (`[a-z0-9-]{1,32}`) is looser than §2 too (A8).
- **C3** `success` resolves differently: web `web-client/src/styles/tokens.css:74` (`--color-success` with a hard-coded hex fallback), TUI `tui-client/theme/status.go:56` and Mac `TaskStatusLook.swift:50` (`success` = primary). **Settled** by SPEC-THEMES §4.2 and §6.1: `success` is an explicit slot, fixed in each client by its T1.
- **C4** `web-client/src/lib/icons.ts:76` detects the overview by `overview: true`, SPEC-PROJECTS-V2 (`:113`) writes `scope: all`; `icons.ts:83` hard-codes `Modelos/` and checks it after frontmatter (§3 rule 4 puts templates first and uses `templates.folder`).
- **C5** Attachment extensions: SPEC-LFM `:121` (images add `bmp heif tiff`; video `m4v ogv`) vs `spec/vectors/icons/icons.json` (`mkv`, no `bmp/heif/tiff/m4v/ogv`). Recommended: icons.json becomes the union; until then §3 follows icons.json.
- **C6** SPEC-LFM `:134` uses a dotted underline as the **ambiguous** warning while web `app.css:631` draws every internal link dotted; §8.2 keeps LFM's meaning, so the web's resting internal underline should become solid (or the ambiguous one gains the tooltip-only signal).

## 13. Conformance

`spec/vectors/kindstyle/` (family `kindstyle`, README there):
- `tones.json`: the vocabulary, the grammar, ANSI-16 and `NO_COLOR` columns, valid/invalid tokens.
- `kinds.json`: the §4 table and the §5.1 issue defaults, presets and new icon ids, the §7.2 folder icons.
- `resolve.cases.json`: `kindOf` over paths, folders, frontmatter subsets and book settings.
- `tone.cases.json`: issue type style with registries (overrides, invalid tones, unregistered), folder style with inheritance, `ValidateFolderStyles`, the rename rewrite.
- `linkicon.cases.json`: the §8 decision over a small book (resolved kinds, attachment, folder, ambiguous, unresolved, external, `lumi://`, self link, code, embed, image-only, settings off).

Client tests: web vitest (`kindstyle.vectors.test.ts` for `kindOf`, `issueStyle`, `folderStyle`, `linkIcon`; icon coverage incl. new ids; a Playwright headless capture with a mock API of a note with mixed links in two themes), Apple `swift test` (`KindStyleTests` on the vectors; offscreen render), TUI `go test` (vectors; goldens for explorer, Lista and preview in nerd, ascii and `NO_COLOR`). Every new string through the pt-BR/en catalogs.

## 14. Waves

| wave | content | who |
|---|---|---|
| **CT0** | this spec + vectors; amendments A1–A6 merged; Go reference `kindstyle` in lumi-spec `go/` (pure `KindOf`, `IssueStyle`, `FolderStyle`, `ValidateFolderStyles`, `LinkIcon`) generating the case files | spec |
| **CT1** | web: `lib/kindstyle.ts` (+ `tones.ts` `toneVar`), toned icons on every §6 surface, issue type colours (§5.3), settings rows; then §8 link icons in reader / Live / hover / Kanban / canvas | web |
| **CT2** | Mac: `KindStyle` in LumiKit, `LumiIcon.tone`, same surfaces, TextKit link icon attachment; TUI: tones on icon cells, ANSI-16 / `NO_COLOR`, nerd-mode link glyphs in the preview | apple, tui |
| **CT3** | folder styles (§7): book settings UI (web, Mac), `s` picker everywhere, CLI; server `ValidateFolderStyles`, folder-move rewrite, note DTO `meta` (§3.1) | all + server |
| **CT4** | type presets (`hotfix`, `test`, `docs`) in "Novo tipo"; once SPEC-THEMES W1 lands, `-strong` and `success` from theme slots, contrast floors enforced per theme | all |

Server work is limited to CT3 (validation, move rewrite, DTO `meta`); CT1/CT2 work with the frontmatter already cached and the path-only fallback.

Wave names: `CT*` are this spec's waves. `W*` always means the themes brief / SPEC-THEMES waves (`docs/briefs/themes-colors.md`): CT0–CT2 deliver the brief's W2, CT3 its W3 (folder styles), and CT4 waits for its W1 (theme slots).

## 15. Decisions

Adopted with the recommended default (no owner input needed): templates win over frontmatter (§3); v1 kinds map onto v2 kinds; `note` stays untoned; Kanban `warning`; attachments `muted`; only icons are toned (titles and link text never); the unresolved link style of §8.2; ASCII mode never adds link glyphs; the public reader has no link icons in v1; both new settings default on; folder icon set closed at eight; presets `hotfix`/`test`/`docs`.

Hard to reverse (once books carry the data), surfaced for the owner:

1. **Folder styles are shared book data written with `vault.manage`** (§7.1). *Recommended:* yes, in `explorer.folders` of `.lumi/book.yaml` (the brief's adopted rule), so every member sees the same structure, each in their own theme. *Alternative:* per-device/account styles (each person colours folders privately; nothing is written to the book), or a lower capability (`note.edit`) so Editors can style folders.
2. **The stored tone grammar** (§2): the 9 names, `-strong`, `1`–`6`, hex refused on write. Every registry and folder entry in every book will carry these tokens, and themes map them. *Recommended:* as specified. *Alternative:* allow hex as an escape hatch (rejected by the brief: themes could no longer recolour it).
3. **Folder tone inheritance** (§7.3): *Recommended:* tones inherit to subfolders (stoppable with `inherit: false`), icons never. *Alternative:* no inheritance (every subfolder styled one by one).

## Review 2026-12-08

Independent review (principal engineer), applied in place:
- **Tone grammar:** the §2 regex accepted `ink-strong` / `muted-strong`, contradicting its own parenthesis and `tones.json` `validate`; the regex (and `tones.json` `grammar`) now excludes them.
- **Shape distinctness:** `folder.star` used issue.feature's Nerd glyph (`f005`) and `folder.archive` used attachment.archive's SF Symbol; now `f006` and `archivebox.fill` (§7.2, `kinds.json`).
- **Links:** examples lead with the markdown links lumi writes (`link_format`, SPEC-LFM §3.7); wikilinks appear only as hand-typed input.
- **Amendments:** C2/A2 widened to every `reColor` use (issue statuses, labels, project/epic `color`), new A8 for SPEC-PROJECTS §2.1 task-status tones; SPEC-QUADRO-VIVO's stage tones now point at §2. A6 names its own keymap `change` marker.
- **Waves** renamed `CT0`–`CT4` and mapped onto the themes brief's `W*` waves, which they collided with.
- Vectors re-checked by an independent implementation of `folderStyle` and the rename rewrite (all cases pass); `resolve`, `issue` and `linkicon` spot-checked by hand.
