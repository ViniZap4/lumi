# Brief: colors by type and custom themes (themes-colors)

Written 2026-12-07 by the PO for the implementation agents. Tracking: [[LUMI-181 Cores e estilos por tipo issues, arquivos e pastas|LUMI-181]] (colors by type: 182, 183, 184, 185, 186), [[LUMI-187 Temas personalizados por arquivo (como iTerm)|LUMI-187]] (custom themes: 188 to 193), site [[LUMI-194 Novo seletor de temas do site prévia ao vivo, agrupado em claro e escuro,|LUMI-194]]/195/196 under [[LUMI-146 Lançamento site, instalação, downloads e READMEs|LUMI-146]]. Related: [[LUMI-92 Contraste do admin nos 12 temas|LUMI-92]] (admin contrast in 12 themes).

## 1. Goal and the owner's words

- "as issues e seus tipos, e na navegação recebem cores, tipo um bug pode ser em vermelho… uma hotfix é bem mais avermelhado, cada tipo de issue recebe uma cor, e arquivos do tipo nota, projeto, canvas, kanban, issue também recebe uma cor um estilo, as pastas podem receber estilos diferentes"
- "o tema futuramente poderá ser mudado, criado de forma personalizada, adicionado mais temas por arquivo, igual ferramentas como iTerm faz"
- Site: "melhorar o theme picker… melhorar a escolha das cores e temas até porque os temas claros estão horríveis"
- Standing rules: prose ornaments stay calm by default, gradients opt-in (DESIGN-LANGUAGE §2.6). **Colors always reference semantic theme TONES, never hex** (SPEC-PROJECTS-V2 §4.3 already says it for labels).

Outcome: one theme file format (`lumi-theme/1`) is the single source for web, Mac, TUI, admin and site (generated per client); every issue type, file kind and folder gets a tone from it; users can drop theme files in a folder or import iTerm/base16/Alacritty/VS Code themes; the light themes are redone and contrast-validated.

## 2. Current state (confirmed by grep, 2026-12-07)

- **Themes are hand-copied five times.** Web `web-client/src/lib/themes.ts` (12 themes, 14 colors + `logoColors[6]`), `tui-client/theme/builtin.go`, `apple-client/Sources/LumiUI/Theme/LumiTheme.swift` (+ `ThemeTokens.swift`, `OKLab.swift`), `site/src/lib/themes.ts` ("keep in sync by hand"), and `web-client/admin/scripts/gen-themes.mjs` which regex-parses the web `themes.ts` into `admin/src/lib/themes.gen.css` (admin's `lib/theme.ts` lists the names). Note: `web-client/scripts/gen-themes.mjs` does not exist (admin's comment in `theme.ts` and `themes.gen.css` points at the wrong path).
- **Catalogue gap:** DESIGN-LANGUAGE §2.1 "Catalogue (Phase 3, §5b)" promises `lumi-noite`/`lumi-dia` (14 themes, default "Seguir o sistema"); code still ships 12 (`grep lumi-noite` finds nothing). `contrast.test.ts` says 14.
- **Derivation is per client:** web `prose-palette.ts` (`ensureContrast`, `mix`, `proseVars`), `applyTheme()` in `theme.svelte.ts`; Mac `OKLab.swift`; TUI maps to terminal cells. Ramps are oklch (DESIGN-LANGUAGE §2.2).
- **Custom themes half exist in the TUI only:** `tui-client/theme/custom.go` hand-parses `~/.config/lumi/themes/*.yaml` (keys `name, is_dark, fill_background, primary…info, logo_colors`), no validation, no contrast check. Web/Mac/admin/site have nothing. No importers anywhere.
- **Tone vocabulary exists** for task statuses: `muted, primary, accent, success, warning, danger, info, secondary` (SPEC-PROJECTS §2, web `task-status-icons.ts` `STATUS_TONE_VAR`, Mac `TaskStatusLook.swift`). `success` is `--ok`, derived; themes have no explicit success slot. Issue type registry already has `icon?`/`tone?` (SPEC-PROJECTS-V2 §4.2; defaults epic/feature/task/bug/chore) and SPEC-NAVEGACAO §6 says "only issue types and `project.overview` carry a tone". Label colors are tone names (§4.3).
- **Icons registry** (SPEC-NAVEGACAO §6, `spec/vectors/icons/icons.json`, web `lib/icons.ts`) has ids for note, note.daily, note.template, folder, project, project.overview, issue.*, board, canvas, sheet, slides, attachments: no color column.
- **Light themes are murky:** `tokyo-day` background `#d5d6db`, `catppuccin-latte` `#ccd0da`, `lgbt-light`/`trans-light` `#d6d6d6` (grey cast, low-lift surfaces; the site shows them far worse, [[LUMI-195 Temas claros do site estão ruins refazer as paletas claras (contraste AA, fundo,|LUMI-195]]). Admin contrast in 12 themes is unchecked ([[LUMI-92 Contraste do admin nos 12 temas|LUMI-92]]).
- **Site:** `site/src/lib/themes.ts` (copy, display names) and `ThemePicker.svelte` (dropdown, group classic/identity, modes auto/dark/light, j/k nav, no live preview of the page beyond applying on click).
- **Settings:** theme keys are `appearance.theme-mode`, `appearance.theme-dark/-light` (SPEC-SETTINGS §136; account-scoped). Account sync of custom themes is [[LUMI-192 Temas da conta sincronizar os temas da pessoa entre dispositivos|LUMI-192]].

## 3. Scope and waves

Dependencies: W0 first for everything. W1 gates W2 to W4 and site. W2 depends on the icons/navigation brief shipping the `lib/icons.ts` registry (SPEC-NAVEGACAO N5) and on the projects-v2 brief only for the type registry (already shipped P0/P1). W4 sync needs the settings S-waves (shared `settings.yaml`, `/api/me/settings`).

### W0: specs and vectors (spec agent, no client code). Size M. Opus review: YES (file format, derivation, server storage)
Amend FIRST:
- New `docs/SPEC-THEMES.md` (normative): `lumi-theme/1` format, slots, tone table, derivation, validation, importers, locations, sync, security. Link from CLAUDE.md index and DESIGN-LANGUAGE.
- DESIGN-LANGUAGE §2.1 (catalogue, 14 themes), §2.2 (ramps are now specified by the format's derive rules), §2.3 (hue carries meaning: tone by type is the allowed exception, with shape redundancy), §2.4 (light redesign rules), §2.6 (ornaments become theme options, calm default).
- SPEC-NAVEGACAO §6 ("Color" bullet: add the tone table, folder style), SPEC-PROJECTS-V2 §4.2 (default tones, `hotfix` preset, unknown type tone) and §4.3 (unchanged rule, add strong tones), SPEC-SETTINGS (theme rows, `appearance.themes` list, import actions, book `explorer.folders`), SPEC-PROJECTS §2 (tone list gains `success`/strong variants, token names).
- `spec/`: `themes/builtin/*.yaml` (the single source, 14 files), `vectors/themes/` (valid, invalid, derivation, contrast, importer cases), `scripts/gen-themes` (see W1).
Format (recommended, see section 4):
```yaml
lumi-theme: 1
id: tokyo-night            # [a-z0-9-]{1,40}, unique; file name is <id>.yaml
name: Tokyo Night
author: ...                # optional
appearance: dark           # dark | light
colors:                    # sRGB hex, #rrggbb only
  background: "#1a1b26"    # + overlay, selected, text, text-dim, border, separator
  primary: ...             # + secondary, accent, muted
  error: ...               # + warning, info, success   (success becomes explicit)
  logo: [6 colors]         # optional, defaults derived from primary/secondary/accent
tones:                     # optional overrides of the derived tone table
  hot: "#..."              # strong danger for hotfix
options:                   # optional, all default to the calm variant
  hr: line                 # line | gradient
  fill_background: false   # TUI only
```
Unknown keys are ignored (forward compatible); `lumi-theme` major above 1 is refused with a message; file at most 8 KiB; no URLs, no CSS, no fonts (data only).
Tone table (normative, one of the 8 existing tone names plus strong variants; every client resolves tone -> color through the theme, never hex):

| Subject | Tone | Notes |
|---|---|---|
| issue `epic` | `secondary` | |
| issue `feature` | `accent` | |
| issue `task` | `primary` | the default, calm |
| issue `bug` | `danger` | |
| issue `hotfix` (preset type, level 2) | `danger-strong` | "bem mais avermelhado": same hue, higher chroma and lightness gap, filled chip |
| issue `chore` | `muted` | |
| issue unknown type | `muted`, dashed icon | |
| note | none (ink) | calm; the only untoned kind |
| note.daily | `info` | |
| note.template | `muted` | |
| project / project.overview | `primary` / `accent` | |
| board (Kanban) | `warning`-soft (`success` if warning collides on the theme) | decision at spec time: use `info` if a theme's warning is too close to danger |
| canvas | `secondary` | |
| sheet / slides | `success` / `accent` | |
| cycle / release | `info` / `success` | |
| attachments | `muted` | |
| folder | style, see below | |
Rule: the icon SHAPE already differs per type (NAVEGACAO §6); color is redundancy, never the only carrier. `-strong` = the tone pulled to chroma +25% (oklch) and used as a filled chip with `on-tone` ink; plain tones are icon/text color.
Folder style ([[LUMI-185 Estilo por pasta cor e ícone escolhidos pela pessoa, guardados nas configurações|LUMI-185]]): book setting `explorer.folders: { "<path>": { tone?, icon?: folder|folder.open|folder.star|folder.archive … } }` stored in `book_settings` (travels with the book, validated like the other registries, agent-gated like `issues.*`); default folders get a calm `muted` tone, no new hue. `note.move`/rename of a folder rewrites the key in the same changeset.
Custom issue types per book ([[LUMI-186 Tipos de issue personalizados por livro (ex. hotfix) com cor e ícone no registro|LUMI-186]]): a `hotfix` preset in the "Novo tipo" picker (no change to the 5 default types).
Derivation rules (spec'd as pure function with vectors): ramps (surface-0..3, ink-1..4, hairlines, accent wash/soft/line/glow), `success` fallback, `on-primary`, tone variants (`-soft` = tone at 16% over surface, `-strong`), logo defaults.
Validation (AA, `ValidateTheme`): text vs background >= 7:1 (warn at 4.5:1, refuse below 4.5:1); text-dim >= 4.5:1; every tone color vs surface-0 >= 3:1 as icon, >= 4.5:1 as text (the client may auto-adjust when importing, never when loading a hand-written file: it reports and applies the pulled-toward-ink color, as `ensureContrast` does); primary vs on-primary >= 4.5:1; selection vs text >= 3:1; border vs background >= 1.3:1. Output is a list of `{slot, ratio, floor, fixed?}`.
Importers (pure functions `import(format, text) -> {theme, report}`, vectors with real samples): `.itermcolors` (plist XML, floats 0..1 sRGB; Background/Foreground/Ansi 0-15/Selection/Cursor), base16 (YAML `base00..base0F`), Alacritty (TOML and legacy YAML `colors.primary/normal/bright`), VS Code (JSONC `colors` + `terminal.ansi*`, editor.background/foreground). Mapping table in the spec; after mapping, run Validate and auto-adjust with a report; `appearance` from background luminance.
Locations and precedence: `~/.config/lumi/themes/<id>.yaml` (Mac and TUI share it; byte-identical like `books.yaml`; web keeps imported themes in IndexedDB, exportable), book `.lumi/themes/<id>.yaml` (offered with "Usar este tema", NEVER auto-applied, never overrides a built-in id), account sync `GET/PUT/DELETE /api/me/themes/:id` (W4, [[LUMI-192 Temas da conta sincronizar os temas da pessoa entre dispositivos|LUMI-192]]; ids colliding with built-ins get a `-custom` suffix; per-user quota 50 themes x 8 KiB; LGPD wipe with sign-out like other account data). Precedence on same id: user file > account > book > built-in; a built-in id can be shadowed only by the user file.
Vectors/tests: `spec/vectors/themes/{valid,invalid,derive,contrast,import-*}.json`; schema file; generator drift check in `spec/scripts/check-copies.sh`.
Acceptance: spec merged, vectors parse, an Opus review pass recorded in the commit body of the spec change (list of findings fixed).

### W1: single source, generator, light redesign ([[LUMI-188 Formato de tema em arquivo (lumi-theme YAML) paleta, tons semânticos, cores por|LUMI-188]], part of 187). Size L. Opus review: only for the spec (done in W0)
Deliverables:
- spec: `scripts/gen-themes` (Node, zero deps) reads `spec/themes/builtin/*.yaml`, writes per client: web `src/lib/themes.gen.ts` (replaces the hand table in `themes.ts`, which re-exports), admin `themes.gen.css` (replaces `admin/scripts/gen-themes.mjs` regex parsing), TUI `theme/builtin_gen.go`, Apple `LumiTheme+Generated.swift`, site `src/lib/themes.gen.ts`. CI drift check fails if a generated file differs.
- web: `ValidateTheme` + derive in TS (`lib/theme-format.ts`, vector-tested), `contrast.test.ts` runs over all themes through the format (not a hand list); admin contrast pass closes [[LUMI-92 Contraste do admin nos 12 temas|LUMI-92]]; add `lumi-noite`/`lumi-dia` as defaults of "Seguir o sistema" if the owner confirms (section 4).
- apple: generated tokens, `ThemeTests` over the vectors; tui: generated builtin, `custom.go` switched to the YAML library and the new format (old `is_dark`/`selected_bg` snake_case files still read for one release).
- **Light redesign:** every light theme gets a paper background (warm off-white, L >= 96%, chroma <= 0.012) with a text ink at >= 10:1, primary darkened to >= 4.5:1 on background, tones darkened to >= 3:1 icon / 4.5:1 text, surfaces stepping DOWN (white-ish raised cards) not grey-on-grey, shadows ink-tinted (DESIGN-LANGUAGE §2.4). Keep each theme's identity (latte keeps mauve primary, trans-light keeps the pastel pair) through accent/secondary, not through a grey background. Provide a side-by-side before/after in the PR (offscreen render for Mac, Playwright headless with mock API for web, golden for TUI: `go test ./ui -update` and review the diff).
Acceptance: all 14 themes pass `ValidateTheme` in all three runtimes with the same report (vector); no handwritten theme table remains; web `shell.js` <= 180.4 KB (the generated table is lazy for non-default themes; default pair inline only); theme switch stays <= 1 frame of style recalculation (no layout), Reduce Motion drops the crossfade; pt-BR/en strings for new names; keyboard: picker j/k, Enter applies, Esc cancels (previews live and reverts on Esc).

### W2: color by issue type and file kind ([[LUMI-182 Tabela de cores por tipo de issue com tons do tema (bug vermelho, hotfix|LUMI-182]], 183, 184). Size M per client
- web: `lib/tones.ts` (`toneVar(tone)`, `toneOf(kind|issueType)` from the spec table, vector-tested), icons registry gets a `tone` column consumed by explorer rows, pane headers, Início recents, palette results, issue card/list/tree/header ([[LUMI-183 Cor do tipo de issue no card, na lista, na árvore, no explorador, na paleta e no|LUMI-183]]), Kanban cards of issues, hover card; class-based, no inline hex (extends `md-st-t-*` pattern).
- apple: `LumiIcon.tone` + `ToneStyle` (SwiftUI `Color` from tokens), same surfaces; `IssuePropertiesHeader.swift`, explorer, palette, issue list/tree/board.
- tui: icon cell colored with the lipgloss color of the tone; `NO_COLOR` keeps attributes (bold for `-strong`, dim for muted); 16-color terminals map tones to the nearest ANSI (spec table in SPEC-THEMES); goldens updated.
- server: none (the registry already carries `tone`); validation of a `tone` value in `issues.types` accepts the new `-strong` names (spec'd, vectors in lumi-spec Go).
Acceptance: hotfix visibly more red than bug in all themes (delta E >= 8 in oklab, vector); color never sole carrier (test: every toned icon has a distinct id/shape); icons keep >= 3:1 on the row bg in selected state too; no new hue in chrome (DESIGN-LANGUAGE §2.3 budget, <= 2 hues in a 600x400 reading region still holds because toned icons are small).

### W3: folder styles and custom types ([[LUMI-185 Estilo por pasta cor e ícone escolhidos pela pessoa, guardados nas configurações|LUMI-185]], 186). Size S/M
Book setting `explorer.folders` UI in Configurações do livro (web, Mac) and `lumi book set` / palette `Space b f` style picker action in the explorer (keyboard: `s` on a folder opens a tone/icon picker); TUI reads and draws, edits through the CLI/palette. Custom type creation with preset hotfix. Acceptance: round trip through `book_settings`, rename keeps the style, Obsidian-unaware (nothing written into folders), vectors for validation (`explorer.folders` unknown tone refused).

### W4: user themes ([[LUMI-189 Carregar temas de ~ .config lumi themes (e do livro), os 12 atuais viram|LUMI-189]], 190, 191, 192, 193). Size L, split in two PRs per client. Opus review: YES for server storage and file loading
- 4a files: load `~/.config/lumi/themes/` (Mac, TUI), web via drag-drop/file picker into IndexedDB, book `.lumi/themes/` offer, error list per bad file (never crash, never block startup), file watcher live reload (Mac/TUI), importers in each client (TUI: `lumi theme import <file> [--format auto]`, `lumi theme list|export|validate`; Mac and web: Import button, palette "Importar tema"), report of auto-adjusted slots shown before saving.
- 4b editor ([[LUMI-191 Editor de tema com prévia ao vivo, duplicar um tema existente e exportar|LUMI-191]]): web and Mac editor with live preview and per-slot contrast badge, duplicate a built-in, export; TUI uses `lumi theme edit` ($EDITOR + validate on save).
- 4c sync ([[LUMI-192 Temas da conta sincronizar os temas da pessoa entre dispositivos|LUMI-192]]): server migration (next free number, `scripts/check-migrations.sh`), `account_themes` table, REST above, SSE `settings.updated`-style event reuse; LGPD wipe; tests for quota, size, injection (a theme containing `</style>` or CSS is rejected at parse because only `#rrggbb` is accepted).
- 4d ornaments ([[LUMI-193 Ornamentos da prosa como opções do tema (divisor, sublinhado de título,|LUMI-193]]): `options.hr`, later code-block/quote ornaments as theme options; default stays calm, setting "Personalização de tema" keeps working and overrides the theme option.
Acceptance: dropping a valid file shows it in the picker without restart (Mac/TUI) or immediately (web); invalid file lists a pt-BR/en error naming the slot; importers pass the sample vectors from real tools; no network, no eval; Reduce Motion respected in the editor preview.

### W-site: [[LUMI-194 Novo seletor de temas do site prévia ao vivo, agrupado em claro e escuro,|LUMI-194]], 195, 196. Size M. Depends on W1 (generated palettes) for 195; 194/196 can start after W0
- 194: new theme picker: grid of live mini-previews (the real page tokens applied to a small card), keyboard (arrows/hjkl, Enter, Esc revert), grouped lumi / classics / identity, auto/dark/light modes, remembers choice, no flash on load (inline var script as today), reduced motion.
- 195: light palettes come from the W1 generated source (no local edit), AA checked in the site test.
- 196: review site colors to follow the app's tokens (`--ink-*`, surfaces) and the tone table in screenshots of the product; `site` test for contrast over all themes.
Acceptance: Lighthouse accessibility >= 95 on all themes; picker usable with keyboard only; no layout shift; copy in pt-BR/en/es.

## 4. Decisions

1. **(owner) Theme file format `lumi-theme/1`.** Recommended: YAML, `lumi-theme: 1`, semantic slots (14 colors + explicit `success` + optional logo), optional `tones` overrides and `options`, hex sRGB only, data only (no CSS/URL), unknown keys ignored, major version gate, 8 KiB cap. Hard to reverse because users' files and synced themes will carry it. Alternative: reuse the TUI's existing snake_case flat format (rejected: not extensible, hand-parsed).
2. **(owner) Where book and folder styles live.** Recommended: folder styles in `book_settings` (`explorer.folders`), book themes as `.lumi/themes/*.yaml` offered but never auto-applied (a shared book must not restyle a reader's app). Alternative: frontmatter in a folder note (rejected: clutters books, breaks Obsidian parity).
3. Recommended defaults, no owner needed: tones are the 8 existing names plus `-soft`/`-strong` derived variants (hotfix = `danger-strong`); note kind stays untoned; ship `lumi-noite`/`lumi-dia` now as the default pair (completes DESIGN-LANGUAGE §2.1); importers auto-adjust to AA and report; same-id precedence user > account > book > built-in; user quota 50 themes; light themes keep names; old TUI custom files read for one release; site uses the same generated source.

## 5. Risks and gotchas

- Generated files must be committed and drift-checked; do not hand-edit them (the old admin generator regex-parsed `themes.ts`, which is why it broke easily).
- Bundle budget: `shell.js` <= 180.4 KB (PERF-BUDGETS); lazy-load the importers, editor and non-default themes. Theme apply must not trigger layout or long tasks; 0 frames after idle grace.
- Mac: KeyRouter vs `.onKeyPress` double handling (apple 7eb6b4a): the picker/editor keys go through the KeyRouter only. Never launch GUI apps (no `open`/osascript); visual checks are offscreen renders (Apple), headless Playwright + mock API (web), goldens (TUI). Delete DerivedData, `.build`, generated xcodeproj afterwards; disk is low.
- Server cgo tests: `GOTOOLCHAIN=go1.26.11`, see CLAUDE.md "Local tooling". Migration numbering has no gaps (`scripts/check-migrations.sh`); take the next free number at merge time.
- Security/LGPD first: theme files are untrusted input (size, depth, only `#rrggbb`, no CSS injection into `<style>`, never `eval`); account themes wiped on sign-out/`session.ended`; admin panel CSP unchanged (nonce styles only; generate CSS at build, do not inject user CSS).
- TUI: respect `NO_COLOR`, 16/256-color fallbacks, `background: auto|terminal|theme` setting; ASCII icons mode must still convey type by glyph.
- Contrast is the point: do not "fix" a failing test by lowering a floor; pull colors toward ink.
- Commits: use `/private/tmp/claude-501/s/054369440633/scratchpad/safe-commit.sh` (commit hours: no Mon-Fri 08-19 or 01-07), never `Co-Authored-By` or any Claude attribution, conventional commits with module scope. Submodules push to BOTH remotes (`origin` via `git -c credential.helper= -c credential.helper='!gh auth git-credential' push origin main`, `gitea`), umbrella to origin only. Pull --rebase first; add only your own files.

## 6. Agent prompts (paste as is)

**Agent A: spec (run first, then Opus review)**
You are the spec agent for lumi (monorepo /Users/vinizap/Projects/personal/lumi, read CLAUDE.md). Task: write `docs/SPEC-THEMES.md` (normative, English) and amend DESIGN-LANGUAGE §2.1-2.6, SPEC-NAVEGACAO §6 (Color), SPEC-PROJECTS-V2 §4.2/4.3, SPEC-SETTINGS (theme rows, book `explorer.folders`), SPEC-PROJECTS §2 tones, following `docs/briefs/themes-colors.md` sections 3 (W0) and 4 exactly. In `spec/` (submodule lumi-spec) add `themes/builtin/*.yaml` for the 14 themes (migrate the 12 from `web-client/src/lib/themes.ts`; redo the 4 light ones as paper themes passing the AA floors; add lumi-noite/lumi-dia), `vectors/themes/*` with schemas (valid, invalid, derive, contrast, importer samples for .itermcolors, base16, Alacritty, VS Code) and the reference validator/derive/import in Go under `go/`. Do not write client code. Run the spec's tests. Commit with `safe-commit.sh -m "docs(spec, themes): lumi-theme/1 ..."` (spec repo to both remotes, umbrella docs to origin only), no Co-Authored-By. Report (under 150 words): files, test results, open questions for the Opus reviewer.

**Agent B: web + admin** (after A) Implement W1, W2, W3, W4 web parts of `docs/briefs/themes-colors.md` in `web-client/` (and `web-client/admin`): generated themes, `theme-format.ts`, tones, folder styles, import, editor. Keyboard-first, Reduce Motion, pt-BR + en catalogs, `shell.js` <= 180.4 KB, tests green (`npm test`, `npx svelte-check`, admin `npm run check`). Commit per wave (`feat(web, themes): ...`), push both remotes, bump pointer in umbrella (origin). Report: waves done, budgets measured, screenshots of light themes before/after.

**Agent C: apple** (after A) Same for `apple-client/` (LumiTheme generated, tones in `LumiIcon`, issue UI, explorer folders, theme import/editor, `~/.config/lumi/themes/` watcher). KeyRouter only for keys. `swift test`; offscreen renders only; clean DerivedData. Report as B.

**Agent D: tui** (after A) Same for `tui-client/`: generated `builtin_gen.go`, `custom.go` on the new format, `lumi theme import|list|export|validate|edit`, toned icons with NO_COLOR/16-color fallbacks, goldens (`go test ./ui -update`, review diffs), i18n pt-BR/en.

**Agent E: server** (W4c, after A and Opus review) Migration + `account_themes` + `/api/me/themes` REST, quota/size/validation via the vendored reference validator, LGPD wipe, tests (cgo env per CLAUDE.md). Report with test output.

**Agent F: site** [[LUMI-194 Novo seletor de temas do site prévia ao vivo, agrupado em claro e escuro,|LUMI-194]]/195/196 per W-site in `site/`: picker with live previews, generated light palettes (after W1 source exists; until then work on the picker), AA test, pt/en/es copy. `npm run build` clean.

## 7. Sizes (for budgeting)

W0 M, W1 L, W2 M (x3 clients), W3 S/M, W4 L (two PRs per client plus server S/M), W-site M. Critical path: W0 -> W1 -> W2 -> W4; W3 and site run alongside once W1 lands.

> **Owner decisions (2026-12-07):** every recommended default in this brief is adopted.
