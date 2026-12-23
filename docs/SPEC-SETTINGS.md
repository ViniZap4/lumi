# lumi settings: one registry, one taxonomy, three scopes

- Status: **normative** for the web, Apple and TUI clients and the server. Written 2026-12-06 from the "Configurações" item of `docs/BACKLOG.md`. Open decisions are listed at the end and need the owner.
- Data that proves parity lives in `lumi-spec`: `settings/registry.yaml` (the registry) and `vectors/settings/` (the conformance cases). Vectors win where they are more precise than this prose.
- Related: `docs/SPEC-KEYMAP.md` (keys; §4 of this file must agree with it), `docs/SPEC-LIVROS.md` (the `books.yaml` precedent), `docs/SPEC-AI.md` (AI policy and tokens), `docs/SPEC-DATES.md` (calendar feeds), `docs/DESIGN-LANGUAGE.md` (motion).
- Keywords MUST / SHOULD follow RFC 2119.

## 0. TL;DR

1. **One registry.** Every setting is a row in `spec/settings/registry.yaml` with a dotted id (`editor.vim`). Clients generate their settings screen, defaults and validators from it, or validate against it in CI.
2. **One taxonomy.** Ten sections in a fixed order: General, Appearance, Editor, Keyboard, Books, Accounts & servers, AI, Sync, Privacy, About. Names and order are identical on every client.
3. **Three scopes.** Device < account < book. The account scope syncs through the server. The screen shows where each value comes from.
4. **Apply instantly.** There is no Save button and no restart. A change takes effect on the next frame.
5. **Keyboard first.** `/` searches, `j`/`k` move, `h`/`l`/`Enter` change, `u` undoes. Every setting is also a palette entry and a deep link.
6. **No secrets.** Settings files and account sync never hold tokens, passwords or keys.

## 1. What exists today

| Client | Store | Shape | Source |
|---|---|---|---|
| TUI | `~/.config/lumi/config.yaml` | flat `snake_case: value` lines, hand-parsed (`case "theme_mode":`), defaults in `Default()` | `tui-client/config/config.go` |
| Apple | `~/.config/lumi/apple.yaml` | flat `snake_case` keys (`vim_enabled`, `reduce_motion`, `escape_timeout_ms`, ...) | `apple-client/Sources/LumiKit/Preferences/LumiPreferences.swift` (`Keys`), `Config/ConfigPaths.swift` |
| Web | `localStorage` `lumi.v2.editor` (one JSON object, camelCase), `lumi.v2.theme`, `lumi.v2.zen`, `lumi-theme-settings`, `lumi.ai.*` | per-browser | `web-client/src/lib/editor-settings.ts`, `theme.svelte.ts` |
| Book | `vaults.book_settings` JSONB (migration 0017) | per-book, written by `vault.manage` | `server/migrations/0017_dates_calendar.up.sql`, book settings UI |
| Shared registry precedent | `~/.config/lumi/books.yaml` | byte-identical output from Apple and TUI | `docs/SPEC-LIVROS.md` §2.3 |

The same concept has three names and three encodings (`vim_enabled` / `vim` / a TUI `default_editor`). Screens differ in sections, order and wording. Nothing syncs between devices. This spec replaces all of that with one model; the stores stay as storage, not as the contract.

## 2. Taxonomy

Sections, in this order. A client MUST show all ten that apply to it, in this order, with the registry's labels. A section with no setting on a platform is hidden, never reordered. The web groups them as §2.1 says.

| # | id | pt-BR | en | Holds (non-exhaustive) |
|---|---|---|---|---|
| 1 | `general` | Geral | General | language, on launch, on book open, default open mode |
| 2 | `appearance` | Aparência | Appearance | theme, light/dark/auto, density, reading width, prose font, reduce motion, motion level |
| 3 | `editor` | Editor | Editor | vim, escape sequences, line numbers, wrapping, suggestions, `.vimrc`, autosave, split preview |
| 4 | `keyboard` | Teclado | Keyboard | profile (vim or not), Ctrl-hjkl panes, legend, hint mode, key remaps |
| 5 | `books` | Livros | Books | explorer options, link format, per-book defaults (task statuses, folders, calendar) |
| 6 | `accounts` | Contas e servidores | Accounts & servers | accounts, servers, sessions, device links |
| 7 | `ai` | IA | AI | provider, `ai_policy` view, agent tokens, consents |
| 8 | `sync` | Sincronização | Sync | offline replicas, pending edits, feed, bases cache |
| 9 | `privacy` | Privacidade | Privacy | favicons proxy, reminders, telemetry (none), export, wipe on sign-out |
| 10 | `about` | Sobre | About | version, licenses, spec versions, diagnostics |

Sections 6 and 7 mostly host *actions and lists* (add an account, mint an `lpk_` token, a calendar feed `lpc_`), not scalar values. They are registry rows of type `action` or `list` (§3.1) so that search, deep links and the palette cover them too.

### 2.1 Grouping on the web (amended 2026-12-21, LUMI-362)

The web shows one screen for this device, the accounts and the books. The list on the left has three groups, in this order:

| Group | Entries |
|---|---|
| Este aparelho / This device | the sections of §2 except `accounts` and `books`, in taxonomy order, with the registry's labels |
| Contas / Accounts | section `accounts`, then one entry per account on this device (the current one is marked, an expired one offers sign-in) |
| Livros / Books | section `books`, then one entry per book; a book's page is its settings, with its tabs |

- **Only the web's presentation changes.** The registry, the ten section ids, the row ids, the scopes and the stored data are the same. `accounts` comes before `books` in this list only. Apple and the TUI keep the ten sections of §2 until they adopt the grouping.
- **No row disappears.** The first entry of Contas and of Livros is the section itself and holds its registry rows. `:settings livros`, `:settings contas`, `#/settings/<id>` and every row id resolve as in §7.8, to that entry.
- **Landing.** `,` with a book open lands on that book; with none, on the first section. `Space b` always means the open book (SPEC-KEYMAP §4.16).
- **Another book.** A client whose stores hold one active book makes the chosen book active before it shows its settings. That MUST NOT drop unsent text (the same check as the account switch), and `Esc` returns to the note, and the book, one came from.
- **Search.** §7.1 stays normative for registry rows, in taxonomy order. Accounts and the tab names of each book come after them, matched by name only: searching never fetches a book's data.
- **Permissions.** A role that cannot change a book's settings sees the values as text, with one sentence saying why. The server decides, as before.

## 3. The registry

### 3.1 Row format

`spec/settings/registry.yaml`, one document, `registry: lumi-settings/1`. Row:

```yaml
- id: editor.vim                 # dotted, lowercase, [a-z0-9.-]; the id never changes
  section: editor                # §2 id
  type: bool                     # bool | int | float | enum | string | list | action
  default: true
  values: null                   # enum: [..]; int/float: {min, max, step}
  scopes: [device, account]      # §4; the first one is where a plain write goes
  platforms: [web, apple, tui]   # where the setting exists
  restart: false                 # MUST be false (§3.3)
  label: { pt-BR: "Modo vim", en: "Vim mode" }
  help:  { pt-BR: "Usa os atalhos do vim no editor.", en: "Use vim keys in the editor." }
  since: 1                       # registry version that added it
  deprecated: null               # id of the replacement, if any
  legacy: { tui: vim_enabled_x, apple: vim_enabled, web: "lumi.v2.editor#vim" }  # §5.1
```

Rules:
- `help` is one line (no newline, at most 100 characters per language). `label` at most 40.
- `type: action` has no value: it runs a command (`accounts.add`, `ai.token.create`). `type: list` is an ordered list of scalars with an `item` type.
- An id is never reused. Removing a setting sets `deprecated` to its replacement or `null` and keeps the row for one registry major.
- Ids are not translated (CLAUDE.md language rule). Labels and help are.

### 3.2 Who reads it

- **Web:** `scripts/gen-settings.mjs` generates `src/lib/settings/registry.gen.ts` (types, defaults, labels); a drift test fails when the vendored copy differs from `spec/` (same pattern as `ops/registry.gen.ts`).
- **TUI:** `go generate` emits `config/registry_gen.go` the same way, and `Default()` reads from it.
- **Apple:** a build phase emits `SettingsRegistry.generated.swift` (SwiftPM plugin or checked-in output plus a drift test); `L10n` catalogs for labels are generated, not hand-written.
- A client MAY keep a native control per setting; it MUST NOT define its own default, range, label or section.
- `scripts/sync-spec.sh` vendors the registry like the ops registry.

### 3.3 Instant apply

`restart: false` is a registry-lint requirement: the linter fails any row with `restart: true`. A setting that today needs a restart (for example a TUI `Mouse` toggle) MUST be reworked to apply live before it is registered. Change events:
- Web: a Svelte store emits on write; every consumer is reactive.
- Apple: `LumiPreferences` publishes through Observation; no view caches a value across a frame.
- TUI: a `ConfigChanged` message reaches the Bubbletea model; the file is rewritten after the change, not before.

### 3.4 Validation

A value outside `values`, of the wrong type, or for an unknown id is **ignored on read** (the default applies, the file is not rewritten) and **rejected on write** with an error line in the UI. Unknown ids from a newer client are preserved verbatim on rewrite (never dropped) so that an older client cannot erase them.

## 4. Scopes and precedence

| Scope | Lives | Written by | Wins over |
|---|---|---|---|
| `device` | this machine's files or storage (§6) | any user | nothing |
| `account` | the server, per `(server_url, username)`, mirrored locally | any signed-in user | device |
| `book` | `vaults.book_settings` | holders of `vault.manage` | account and device |

Precedence, highest first: **book > account > device > registry default**. A book value exists only for ids whose registry row lists `book` in `scopes`; the same holds for account. A row without `device` in `scopes` (for example a book's task statuses) has no device value.

Which ids may live where (rules, not an exhaustive list; the registry is authoritative):

| Scope | Allowed | Never |
|---|---|---|
| device | everything that depends on hardware or window: font size, density, mouse, escape timeout, split ratio, paths, `editor.external-command`, `.vimrc` path | server data |
| account | taste that should follow the person: theme, language, vim, key profile, suggestions, reading width, motion, link format, on-launch | file paths, per-device sizes, credentials |
| book | `books.*` ids: task statuses, folder and template rules, calendar options, timezone, link format override, reading width override | UI chrome, theme, vim (folder styles are book data, tones only, not chrome; amended by SPEC-CORES-TIPOS §12 A5) |

Rows added by other specs (registry rows, all following §3.1):
- SPEC-CORES-TIPOS §11 (A5): `appearance.kind-tones` and `appearance.link-kind-icons` (bool, default `true`, account and device scopes) and `books.explorer.folders` (list, book scope; "Estilo das pastas" / "Folder styles").
- SPEC-QUADRO-VIVO §18: `issues.flow_policy`, `issues.follow`, `issues.trail` and `comments.heading` (book scope, written with `vault.manage`, never agent-patched) and `comments.author` (device scope, local books only).

The UI MUST show each value's source: a short badge (`dispositivo`/`device`, `conta`/`account`, `livro`/`book`) and, when a higher scope overrides a lower one, the overridden value in muted text ("tema: Dracula (conta); neste aparelho: Nord"). Changing a value writes to the scope the user is looking at; a scope switcher (`Tab`, or `s` in the TUI) moves between "this device / my account / this book". A row with several scopes starts on the first one in `scopes`.

### 4.1 Account sync endpoint

Minimal, REST, authenticated by the normal session (`X-Lumi-Token` / Bearer). It is **not** reachable by `lpk_` agent tokens (not on the allowlist, SPEC-AI §3.4) and not by `lpa_`.

- `GET /api/me/settings` returns `200 {"registry": 1, "settings": {"appearance.theme": "nord", ...}, "updated_at": "..."}` with `ETag: "<hash>"`. Only keys the user has set; absent means "inherit".
- `PUT /api/me/settings` with `If-Match`. Body `{"set": {id: value}, "unset": [id]}`; this is a patch, not a replace, so two devices editing different keys do not conflict. `412` when the ETag is stale: the client re-reads, re-applies its patch and retries once. Same key on two devices: last write wins per key. `428` when `If-Match` is missing.
- Server validation: ids must be known to the server's vendored registry with `account` in `scopes`; values are type-checked; unknown ids from a newer registry are stored but not interpreted (forward compatible). Body at most 64 KiB, at most 512 keys; strings at most 1 KiB.
- Storage: table `account_settings(user_id PK, settings JSONB, etag, updated_at)`, next free migration number. One row per user and server, deleted with the user.
- Capability: any authenticated user, for their own row only. No vault capability is involved. The book scope reuses `PATCH /api/vaults/:vault` book settings and `vault.manage`.
- Feed: `GET /api/events` gains `account.settings` (payload `{etag}`) so other devices pull. Before the event exists, clients poll on app foreground.
- Offline: the client keeps the last server copy beside the device scope and queues a patch; a failed `PUT` never blocks the UI.
- LGPD: the data is the user's own preferences, no sensitive category; it is included in the account data export and removed on account deletion. Sign-out and `session.ended` wipe the local mirror (not the device scope).

## 5. Mapping and migration

### 5.1 Today's keys to registry ids

The registry's `legacy` field carries this table as data. Representative rows (the full table is in the registry; the vectors check every row):

| Registry id | TUI `config.yaml` | Apple `apple.yaml` | Web storage (`lumi.v2.editor`, ...) |
|---|---|---|---|
| `appearance.theme-mode` | `theme_mode` | `theme_mode` | `lumi.v2.theme` |
| `appearance.theme-dark` / `-light` (defaults `lumi-noite` / `lumi-dia`; a stored id always stays; a row is written only by an explicit choice, even when it equals the default, and removed by a reset, SPEC-THEMES §8.0) | `dark_theme` / `light_theme` | (none) | `lumi.v2.theme` |
| `appearance.reduce-motion` | `reduce_motion` | `reduce_motion` | `reduceMotion` |
| `appearance.motion` | (none) | `motion_level` | `motion` |
| `appearance.density` | (none) | `density` | `density` |
| `appearance.reading-width` | (none) | `reading_measure` (enum names; the older `reading_width` points are bucketed, below) | `readingWidth` |
| `editor.vim` | `default_editor` (internal) | `vim_enabled` | `vim` |
| `editor.escape-sequences` | `escape_sequences` | `escape_sequences` | `escapeSequences` |
| `editor.escape-timeout` | `escape_timeout_ms` | `escape_timeout_ms` | `escapeTimeout` |
| `editor.line-numbers` | `show_line_numbers` | `show_line_numbers` | `lineNumbers` |
| `editor.relative-line-numbers` | (none) | `relative_line_numbers` | `relativeLineNumbers` |
| `editor.wrap` | (none) | `line_wrapping` | `lineWrapping` |
| `editor.suggest.source` / `.live` | (none) | `suggest_in_source` / `suggest_in_live` | `suggestSource` / `suggestLive` |
| `editor.vimrc` | (none) | `vimrc` | `vimrc` |
| `editor.vimrc-enabled` | `vimrc` (on/off switch) | (none) | (none) |
| `editor.autosave` | `autosave`, `autosave_ms` | (always on) | (always on) |
| `editor.split-preview` | `show_preview` (column) | `split_preview` | `previewSplit` |
| `editor.split-preview-ratio` | (none) | `split_preview_ratio` | `previewRatio` |
| `general.language` | `language` | `language` | language store |
| `general.open-in` | `open_in` | `default_open_mode` | `openIn` |
| `general.on-launch` / `.on-book-open` | (none) | (none) | `onLaunch` / `onBookOpen` |
| `keyboard.pane-nav` | `pane_nav` | `ctrl_hjkl_panes` | `paneNav` |
| `keyboard.legend` | `show_legend` | `show_keybinds_bar` | `legend` |
| `keyboard.profile` | (new) | (new) | (new) |
| `books.link-format` | `link_format` | (none) | `linkFormat` |
| `books.explorer.show-hidden` | `show_hidden` | `explorer_show_hidden` | (none) |
| `privacy.link-favicons` | (none) | `link_favicons` | `linkFavicons` |
| `privacy.reminders` | (none) | `reminders_enabled` | `reminders` |
| `appearance.zen` | `zen` | `zen_mode` | `lumi.v2.zen` |

Differences in value spelling (`default_editor: internal` vs `vim: true`) are resolved by a `legacy_map` on the row; the vectors cover each. The TUI's `on_book_open` values `last_folder`/`last_note` map to `last-folder`/`last-note` the same way (`legacy_map` for `tui`).

Apple's pre-S1 `reading_width` (points, not a registry legacy key) is read only by the Apple client when `reading_measure` is absent: `>= 5000` is `full`, otherwise the nearest of narrow 732, medium 881, wide 1068 pt (thresholds 806.5 and 974.5). It is never written back.

### 5.2 Migration rules

1. **Read old, write new.** On first run of a client that implements this spec, if the new store has no value for an id and a legacy key exists, the legacy value is read, validated (§3.4) and written to the new store. Legacy keys are never deleted by the client.
2. **Never lose a value.** An invalid or unmapped legacy value is kept where it is and copied to `legacy:` in the new file (a verbatim map, keys `<client>/<legacy key>`). Legacy keys that have no registry row are neither migrated nor copied (they may be credentials), and rows without `device` scope are skipped. Migration is idempotent and runs on every start until the new file exists, then once per legacy key whose new id is still unset.
3. **Dual write for one release.** For one release after a client migrates, it also writes the legacy key, so an older client on the same machine keeps working (TUI + Mac app share `~/.config/lumi`). Then legacy writes stop; legacy reads stay for two more releases.
4. **Conflicts:** if both a legacy key and a new id exist and disagree, the newer file mtime wins for the device scope; the loser is logged to the diagnostics list in About.
5. **Web:** `localStorage` values move into the registry-shaped store `lumi.v2.settings` (one JSON object keyed by id). `lumi.v2.editor` is read for two releases, never removed automatically.
6. **Account scope:** nothing is uploaded on migration. The first time a user signs in on a client, it offers "Sync these settings to your account?" (one question, default no, listing which ids), because uploading device values silently would overwrite another device's taste.

## 6. The shared file on a Mac

`~/.config/lumi/settings.yaml` is the **device scope** store shared by the Mac app and the TUI, like `books.yaml` is the book registry (SPEC-LIVROS §2.3). `config.yaml` and `apple.yaml` stay as legacy inputs (§5.2) and as the dual-write targets during the transition.

```yaml
# ~/.config/lumi/settings.yaml — lumi device settings. Format: SPEC-SETTINGS §6.
version: 1
registry: 1
settings:
  appearance.theme-mode: auto
  editor.vim: true
  general.language: pt-BR
unknown:            # ids this client does not know; preserved verbatim (§3.4)
  future.thing: 3
```

Byte-identical rules (the Apple and TUI writers MUST produce the same bytes for the same data, checked by a round-trip vector, as for `books.yaml`):
- UTF-8, LF, no BOM, exactly one trailing newline, two-space indent.
- `settings` keys sorted by id in byte order; `unknown` likewise, after `settings`.
- Scalars: `true`/`false`; integers without a leading `+` or zeros; floats in the shortest round-trip form; strings plain when safe, else double-quoted with `\"` and `\\` only; lists in block form.
- Exact layout (vectors `settingsfile.cases.json`): line 1 is the comment `# ~/.config/lumi/settings.yaml — lumi device settings. Format: SPEC-SETTINGS §6.`, then `version: 1`, `registry: <n>` (the larger of the file's and the client's registry integer), then `settings:` (`settings: {}` when empty), then `unknown:` and `legacy:` only when non-empty, in that order. No other comments and no blank lines are written; a reader ignores comments. Entries are `<key>: <value>` at two spaces; a list is `<key>:` with `- <item>` at four spaces, and an empty list is `[]`.
- Plain string rule: plain when it matches `[A-Za-z][A-Za-z0-9._/#-]*` and is not (case-insensitive) `true false null yes no on off y n`; otherwise double-quoted with the escapes `\"`, `\\`, `\n` and `\t`, other characters (including non-ASCII) literal UTF-8. A string with any other control character is invalid. The same rule applies to keys. Integers are decimal (`-` allowed); floats use the shortest round-trip decimal, never an exponent, and a float with an integral value has no `.0` (`15`, `0.5`, `1.05`); the registry type says how to read it back.
- `unknown` and `legacy` values that are not a scalar or a list of scalars are written as a double-quoted one-line JSON string with sorted keys. `legacy` keys are `<tui|apple|web>/<legacy key>` (§5.2 rule 2). A known id whose value is invalid here, and any id this client does not know, is kept in `unknown` on rewrite (never dropped, never applied); an `unknown` id that the client now knows and accepts is promoted to `settings`.
- Any other **top-level** key of the file is unknown too: it is written back after the five above, in the order of the file (SPEC-LIVROS §2.3).
- Only keys that differ from the default are written (an absent id means "default"). A key set explicitly to the default value is written only when its scope can be overridden by a higher one (so "device says dark" is still recorded when the account says light).
- Write atomically: temp file in the same directory, `fsync`, `rename`; mode 0600 (it carries no secrets, but also no reason to be world-readable). A reader that fails to parse leaves the file untouched and falls back to defaults, with a warning in About.
- Concurrent writers: read-modify-write under `flock` on `settings.yaml.lock`; a change from the other client is picked up by an fsnotify / `DispatchSource` watcher and applied live (§3.3).
- On iOS and visionOS the file lives in the app container with the same format. On Linux and Windows the TUI uses the same path rules as `config.yaml` (`XDG_CONFIG_HOME`).
- The web has no shared file; its device scope is `lumi.v2.settings` in `localStorage`, same ids and values, and it exports and imports the same YAML (§7.6).

## 7. UX contract

1. **Search.** `/` filters by id, label and help in the active language, across all sections, with a match highlight. Results keep section grouping and show the section name. `Esc` clears; `n`/`N` step through matches.
   **Search rule (normative; vectors `search.cases.json`).** Fold = lower case, Latin accents removed, whitespace collapsed. Only rows available on the client's platform are searched, and only the active language's label and help (plus the id). Tier 0: the folded query is a substring of the label or the id. Tier 1: every word of the query is in label+id. Tier 2: every word is in label+id+help. Anything else is not a match. Display and `n`/`N` order: taxonomy section order, then tier, then registry order. An empty query shows every row. Hidden rows (AI unconfigured, §7.9) are removed by the caller before searching.
2. **Navigation.** Section list on the left (narrow screens: a first level), options on the right. `j`/`k` move between options, `h` back to sections, `l` or `Enter` changes the value: toggles a bool, cycles an enum, opens an inline stepper for a number (`h`/`l` or `-`/`+`, `H`/`L` big step), and enters text for a string. `gg`/`G`, counts and `Ctrl-d/u` work as in the explorer. The mouse does the same; nothing is mouse-only.
3. **Apply instantly** (§3.3). The value changes under the cursor on the keypress; the row flashes once on the remote-edit-flash spring. Reduce Motion removes the flash.
4. **Non-default marker.** A dot before the label for any value that differs from the registry default (or that has an override from a higher scope). A section header shows the count ("Editor · 3").
5. **Undo and reset.** `u` undoes the last change (a session-long stack, cleared on close; `Ctrl-r` redoes). `R` resets the focused option to its default (confirm inline, as the explorer's `d`); `R` on a section header resets the section after an inline confirm that names the count. Actions and lists are not reset by section reset.
6. **Export and import.** `Export` writes a YAML in the §6 format (device and account values, no `unknown` unless asked) to a path or the clipboard; `Import` validates against §3.4, shows a diff ("12 changes, 2 ignored"), and applies on confirm as one undo unit. Export never includes the account scope's server data beyond the user's own values and never any token.
7. **Legend.** The one-line legend at the bottom shows the keys valid for the focused row (`l alterar · u desfazer · R padrão · / buscar · Tab escopo`), generated from the keymap data.
8. **Deep links.** `:settings` opens the screen; `:settings <id>` (or a unique id suffix) opens it with that row focused and highlighted; `:settings ia` opens a section. `lumi://settings` and `lumi://settings/<id>` follow the `lumi://open` rules of SPEC-PARTE2 (strictly validated, never creates accounts or books; an unknown id opens the screen and shows "unknown setting"). The web hash is `#/settings/<id>`. **Resolution rule (normative; vectors `deeplink.cases.json`).** The argument is folded (above) and resolved in this order: (1) an exact row id on this platform opens that row; (2) a section id or its pt-BR or en label opens the section (a section with no row on the platform opens the root with the notice); (3) a suffix after a dot that matches exactly one row (`vim` is `editor.vim`) opens that row; (4) otherwise the screen opens with the notice "unknown setting", on the section named by the argument's prefix when it is a visible section id (`editor.nope`), else at the root. Characters outside letters, digits, space, `.` and `-` after one percent-decoding, an argument over 64 characters, a second path segment, or a `lumi://` URL with a query, a fragment or a host other than `settings` are invalid: nothing opens and no notice shows. A link never changes a value.
   The CLAUDE-documented hint "IA não configurada · :settings ia" resolves to the `ai` section.
9. **Palette.** Every non-action row appears as "Ajustes: <label>" (en "Settings: <label>") with its current value, and Enter toggles or cycles it in place (no screen change); an enum or number opens the screen on that row. Actions appear as their own command ("Criar token de agente"). AI rows are hidden when AI is unconfigured (SPEC-KEYMAP rule: no upsell, no disabled entries).
10. **Keys.** `,` and `settings.open` already exist (SPEC-KEYMAP §3 rows `,`; ⌘, on the Mac app only). This spec adds no global key; `Space b` (the open book's settings) came later, with SPEC-KEYMAP §4.16. Inside the settings screen the keys above are screen-local and listed in a new `settings` context in `spec/vectors/keymap/bindings.json` (`/`, `j`, `k`, `h`, `l`, `Enter`, `u`, `Ctrl-r`, `R`, `Tab`/`Shift-Tab`, `gg`, `G`, `Ctrl-d/u`, `n`, `N`, `Esc`, `?`, and `H`/`L`/`-`/`+` inside the number stepper). They landed on 2026-12-06 as SPEC-KEYMAP §4.7 with the `settings` context vectors; there are no section-jump keys (`h` and `j`/`k` on the section list are enough); in a book's page on the web `[` `]` and `1`-`9` change tab (SPEC-KEYMAP §4.7). `:` stays vim-only; the deep link is the ex alias `:settings` that SPEC-KEYMAP §3 already lists.
11. **First run.** A one-time profile step before the home: (a) "Do you use vim?" yes / no (sets `keyboard.profile` and `editor.vim`; SPEC-KEYMAP's first-run profile), (b) theme (a small preview strip, light/dark/auto), (c) language (default Automático). Three questions, each skippable with `Esc`; the answers are device scope and offered for account scope when signed in. It re-opens from Ajustes → Geral → "Rever perfil inicial".
12. **Wording.** Labels are nouns or short phrases, help is a full sentence, both from the registry. No client may rename a setting locally.
13. **Accessibility.** Every control has a text label; the source badge and the non-default dot are not colour-only; the screen is fully usable with VoiceOver and the TUI's no-colour mode.

## 8. Security and LGPD

- **No secrets.** The registry linter rejects a row whose id or default looks like a secret and rows of `type: string` marked `secret: true` do not exist. `settings.yaml`, `account_settings`, exports and diagnostics MUST NOT contain session tokens, `lpa_`/`lpk_`/`lpc_` tokens, passwords, API keys or private keys. Tokens stay where they are today: Keychain (Apple), `tokens.yaml` 0600 (TUI), the in-memory or IndexedDB session store (web), and the AI provider keys wherever SPEC-AI puts them.
- Section 6 (Accounts) and 7 (AI) show tokens only by name, prefix, scope and last use, with create and revoke actions; the value is shown once at creation, as now.
- Paths in the device scope (for example the external editor command) are local only and never leave the machine: `account` scope is forbidden for them by the registry linter (`scopes` without `account` when the type is a path or command).
- Account sync is opt-in per id by the registry (not every device id is syncable) and per user by the §5.2 prompt. It is encrypted in transit like any API call, rate-limited with the other `/api/me/*` routes, audited as `account.settings.update` without values.
- Privacy section: shows what leaves the device (favicon proxy, reminders, calendar feed), has the data export (including settings) and "wipe local data", and states that there is no telemetry.
- Import is untrusted input: it is validated like a write, never evaluated, and a `.vimrc` remains the safe subset parser that never evaluates anything.

## 9. Rollout waves

- **S0, spec and registry** (this file): `spec/settings/registry.yaml` with all current ids and `legacy` maps, the linter (`restart: false`, no secrets, label/help length, unique ids, scope rules), `vectors/settings/`.
- **S1, one model per client, no new UI:** generated registry, the store keyed by ids, migration (§5.2), `settings.yaml` for the TUI and Apple (§6), web `lumi.v2.settings`. Gate: vectors green on all three, old `config.yaml`/`apple.yaml` still round-trip.
- **S2, one screen:** taxonomy, search, deep links, palette entries, undo, reset, source badges, non-default marker, legend, `settings` keymap context.
- **S3, account scope:** migration `account_settings`, `GET/PUT /api/me/settings`, `account.settings` feed event, sign-in prompt, source display with overrides.
- **S4, book scope and reorganisation:** book rows from `book_settings` in the same screen (a "this book" tab), AI/agent tokens/calendar ICS/themes/`.vimrc`/Reduce Motion/language gathered into their sections, export/import, first-run profile.

Waves S0 to S2 need no server change.

## 10. Conformance

In `lumi-spec`, `vectors/settings/`:
- `registry.cases.json`: every row parses; defaults satisfy their own `values`; ids are unique; `restart` is false; `help` fits one line; pt-BR and en exist; scope rules (§4, §8) hold.
- `migrate.cases.json`: `{legacy store, contents} -> {new store}` for every `legacy` row, including invalid values (kept in `legacy:`), partial files, and both-present conflicts (§5.2).
- `settingsfile.cases.json` + `fixtures/settings.v1.yaml`: byte-identical round trip for Apple and TUI (§6), sorted keys, default elision, unknown-key preservation.
- `precedence.cases.json`: `{device, account, book} -> {value, source, overridden}` per id.
- `account.cases.json` (server): ETag, `If-Match` 412/428, patch semantics, unknown ids, size limits, agent token refused.
- `deeplink.cases.json` and `search.cases.json` (S2): `:settings <id>`, `lumi://settings/<id>`, `#/settings/<id>`, id suffix, section names in both languages, unknown id fallback, invalid links; and the search order of §7.1. Both come from `go/settings/ui.go` through `gensettings`.
- `keymap/` (`settings` context, SPEC-KEYMAP §4.7).
- Each client also keeps a screen test: section order and labels match the registry; every setting is reachable by `/` search and by the palette; no row has `restart: true`; the TUI goldens include the settings screen in pt-BR and English.
- The hard-coded copy lints (`hardcoded-copy.test.ts`, `ui/i18n_lint_test.go`, `L10nTests`) cover the generated catalogs.

## Owner decisions

Decided 2026-12-06: the owner accepted every recommended option below. Each item is normative as recommended; the alternatives are kept for the record.

1. **Shared file name and scope.** A new `~/.config/lumi/settings.yaml` for device scope (recommended), versus keeping `config.yaml` for the TUI and `apple.yaml` for the app with identical keys and no shared file. Recommended: the new file, with dual write for one release.
2. **Account sync default.** Whether account sync is on for every account-scoped id once the user signs in (recommended: on, but only after the one-time "sync these settings?" prompt per device) or an explicit opt-in per setting.
3. **Account storage shape.** A dedicated `account_settings` table with `PUT` patch semantics (recommended) versus reusing a JSON column on `users`.
4. **Conflict policy.** Per-key last write wins (recommended; simple, no merge UI) versus a CRDT or a conflict prompt.
5. **Which ids are account-scoped.** Recommended: theme, language, vim, key profile, suggestions, reading width, motion, link format, on-launch. Never: sizes, paths, mouse, escape timeout.
6. **Book overrides of personal taste.** Whether a book may override reading width and link format (recommended: yes, only those two) or books hold only book-nature settings.
7. **Web device scope backend.** Plain `localStorage` (recommended) versus IndexedDB; and whether the web exports a file to be hand-copied to the TUI.
8. **First-run questions.** Vim yes/no, theme and language (recommended), versus also asking about reduce motion and AI.
9. **Registry versioning.** A `registry` integer bumped on additions, with the server accepting unknown ids (recommended), versus strict semver and hard-fail on mismatch.
10. **Settings keymap context.** Adding a `settings` context to SPEC-KEYMAP with `R` for reset and `Tab` for scope (recommended) versus reusing the explorer's context and keys wholesale.
