# Themes by file: the `lumi-theme/1` format, loading and import (SPEC-THEMES)

Status: **normative**, 2026-12-21, except the one rule marked *awaiting the owner* in §5 and §14. Epic LUMI-187 (LUMI-188 format, LUMI-189 loading, LUMI-190 import). Applies to web, Apple (Mac first) and TUI; the admin panel and the site only consume the built-in catalogue (§12). Follows the adopted brief [`briefs/themes-colors.md`](./briefs/themes-colors.md); where it departs from it, §14 says so. Builds on [`SPEC-CORES-TIPOS.md`](./SPEC-CORES-TIPOS.md) §2, §9, §10 (tones, floors), [`DESIGN-LANGUAGE.md`](./DESIGN-LANGUAGE.md) §2, [`SPEC-SETTINGS.md`](./SPEC-SETTINGS.md). Data: the built-in themes are `spec/themes/catalog.json`, the vectors are `spec/vectors/themes/` (§11) and the reference is `spec/go/themes`; they win where they are more precise than this prose. MUST / SHOULD / MAY follow RFC 2119.

| § | item |
|---|---|
| 1 | Terms and principles |
| 2 | Before this spec |
| 3 | The file |
| 4 | Slots: required, derived, inherited |
| 5 | Contrast |
| 6 | Tones |
| 7 | Terminal files from before this spec |
| 8 | The built-in catalogue, and loading per client |
| 9 | Import from other tools |
| 10 | Security |
| 11 | Conformance |
| 12 | Waves |
| 13 | Amendments to other specs |
| 14 | Decisions |

---

## 1. Terms and principles

- **Theme:** a set of colours for named slots, plus the tones computed from them. It holds no per-kind colours, fonts, sizes, CSS, scripts or addresses.
- **Built-in:** a theme shipped with lumi, from the catalogue (§8.0).
- **Slot:** one named colour in the file (`background`, `primary`, …).
- **Resolved theme:** the output of §4 to §6: every slot, six palette colours, and for each tone the colours a client draws with.
- **Theme file:** a file in this format, or a terminal file from before it (§7).

Principles:

1. **Three colours are enough.** `background`, `text` and `primary` give a complete theme.
2. **Data only.** The only value that reaches a style is a colour that matched `#rrggbb`.
3. **One resolver.** Parsing, derivation, contrast and tones are pure functions with the same result on every client. A client never derives a slot its own way.
4. **lumi never edits a person's file.** Corrections happen when the theme is drawn and are reported.
5. **A book never applies a theme.**

## 2. Before this spec (from the code, 2026-12-21)

Why the rules below exist. Each client drops its row as wave T1 (§12) lands.

| | Web | Mac | Terminal |
|---|---|---|---|
| Table | `web-client/src/lib/themes.ts` | `LumiUI/Theme/LumiTheme.swift` (an enum) | `tui-client/theme/builtin.go` |
| Themes / slots | 12 / 14 + 6 logo, no `success` | 12 / 14 + 6 logo, `success` in 7 of 12 | 12 / 14 + 6 logo + `success` |
| Themes by file | none | none (`ConfigPaths` mentions the folder for "future Apple use") | `theme/custom.go`, no validation, no messages |
| Dark/light choice | mode + one theme for each | mode changes the window's appearance only; **one** theme for both, not saved | mode + one theme for each |
| Contrast correction | text of prose and UI inks (`prose-palette.ts`), not the raw slots | icons to 3:1 (`KindToneCache`), prose inks | none |
| Missing theme id | `tokyo-night`, also in light mode | cannot happen (enum) | `tokyo-night`, also in light mode |

Differences that this spec settles:

- **D1. The light themes are not the same colours.** `themes.ts` says it matches `builtin.go` exactly; it does not. `tokyo-day` (`primary`, `text`), `lgbt-light` (`primary`) and `trans-light` (`primary`) differ between the terminal and web/Mac. The terminal's `trans-light` primary has 1.24:1 on its own background. The site has a third version of all four light themes.
- **D2. `success` is three different things.** The terminal has a slot. The Mac has it in 7 themes and falls back to the system green in `trans-dark`, `trans-light`, `transfem`, `transmasc` and `obsidian`; its `lgbt-light` value (`#2a9d8f`) is not the terminal's (`#2d8a4e`).
- **D3. On the web `success` never follows the theme.** `applyTheme()` in `themes.ts` sets `--color-success`, but nothing calls it. The live path, `applyToDocument()` in `theme.svelte.ts`, does not set it, so every theme keeps the fallback `#9ece6a` of `tokens.css`. On the four light themes that is 1.18:1 to 1.26:1. This is a bug on its own.
- **D4. The Mac does not save the theme.** `AppState.theme` starts at `tokyo-night` in every window and nothing stores it. `appearance.theme-dark` / `-light` list only `web` and `tui` as platforms. With the mode on automatic, the window follows the system and the palette does not.
- **D5. `muted` is three colours:** a mix of text and background on the web, the raw `textDim` on the terminal, `textDim` pulled to 3:1 on the Mac.
- **D6. `-strong` resolves to the plain tone everywhere.** The web reads `--tone-<t>-strong`, which nothing defines.
- **D7. Contrast is corrected with two methods:** the web mixes toward the text colour in sRGB, the Mac moves OKLab lightness.
- **D8. The terminal's own themes are second class.** The palette's theme list (`ui/bar.go`) lists only built-ins; the settings list shows custom ones in random order (map iteration); a custom theme with a built-in's name is ignored without a word.
- **D9. Default light theme:** `tokyo-day` on the web, on the Mac and in the settings registry; `catppuccin-latte` in the terminal (`config.go`).
- **D10. Default palette order:** a custom terminal theme without `logo_colors` cycles primary, secondary, accent. Most built-ins cycle primary, accent, secondary, so tones `2` and `3` swap.
- **D11.** DESIGN-LANGUAGE §2.1 and §2.4 describe `lumi-noite`, `lumi-dia` and "14 themes". The code has 12, and neither of those two.

## 3. The file

The smallest useful file:

```yaml
lumi-theme: 1
name: Pitanga
colors:
  background: "#1b1416"
  text: "#f0e4e1"
  primary: "#ff7a6b"
```

### 3.1 Text and syntax

A theme file is UTF-8 text of at most **8 KiB** (8192 bytes), with extension `.yaml` or `.yml`. A leading BOM and CRLF are accepted.

The syntax is a **subset of YAML** that a small line reader can parse, because the web and the Mac ship no YAML library and because the parts left out are the dangerous ones. Clients MUST NOT hand the file to a general YAML parser.

- One entry per line: `key: value`, `key:` opening a block, or `- value` inside `logo`.
- Keys match `[A-Za-z][A-Za-z0-9_-]*`. Blocks are one level deep, plus the `logo` list. Indentation is spaces; entries of a block share the same indentation.
- Values are plain, `"double"` (escapes `\"` and `\\` only) or `'single'` (`''` is a quote). `logo` also takes `["#…", "#…"]` on one line.
- `#` at the start of a line or after a space starts a comment. One leading `---` is allowed.
- **Bare colours:** `primary: #ff7a6b` without quotes is read as the colour. A YAML parser would see a comment there. People write it, and existing terminal files do. lumi always writes quotes.
- Anchors, aliases, tags, merge keys, block scalars, nested flow values, tabs as indentation and several documents are the error `syntax`.

### 3.2 Keys

| key | required | value | absent |
|---|---|---|---|
| `lumi-theme` | yes | `1` | the file is read as §7 |
| `name` | yes | what the picker shows, 1 to 40 code points | error |
| `id` | no | `[a-z0-9][a-z0-9-]{0,39}`, what settings store | from the file name: lowercase, every run of characters outside `a-z0-9` becomes one `-`, trimmed, cut at 40 |
| `author` | no | plain text, 1 to 80 code points; shown, never a link | not shown |
| `appearance` | no | `dark` or `light` | from the colours (§4.1) |
| `extends` | no | the id of a **built-in** (§4.3) | nothing inherited |
| `pair` | no | the id of its light or dark counterpart (§4.4) | no pair |
| `colors` | unless `extends` | the slots of §4 | |
| `tones` | no | `<tone>-strong` overrides (§6.2) | derived |
| `options` | no | `fill-background: true` or `false`, terminal only: paint `background` over the whole screen | `false` |

- `name` and `author` MUST NOT contain control characters, line separators, zero-width spaces or bidirectional controls. U+200D and U+FE0F are allowed: flag emoji need them.
- **A name has at least one visible character.** These draw nothing and do not count (code points, hexadecimal; a fixed list, because Unicode tables differ by version): `09-0D 20 85 A0 AD 34F 61C 115F-1160 1680 17B4-17B5 180B-180F 2000-200F 2028-202F 205F-206F 2800 3000 3164 FE00-FE0F FEFF FFA0 FFF0-FFFB 1BCA0-1BCA3 1D159 1D173-1D17A E0000-E0FFF`. A `name` made only of them is `bad_name`; such an `author` is skipped with `bad_value`. Next to a visible character the ones that are not forbidden above may stay.
- A colour is `#rrggbb`, any letter case, read as sRGB and stored in lowercase. Nothing else is a colour: no names, `rgb()`, three digits, alpha or `var()`.
- An **unknown key** is skipped with a warning, so a file from a later `1` still works. A duplicate key is an error.
- `options.hr` is reserved for LUMI-193. This version skips it with the same warning.
- A file whose version is not `1` is refused with the single message `version`; its other lines are not reported.

### 3.3 Messages

The code is stable and is never translated. The message is copy, with pt-BR and English parity. `{line}` is counted from 1. Values taken from the file are shown with forbidden characters replaced by `U+FFFD` and cut at 40 code points. With no line, the leading `Line {line}: ` / `Linha {line}: ` is dropped and the next letter capitalised.

**Errors: the file is not used.** All errors of a file are reported together.

| code | English | pt-BR |
|---|---|---|
| `too_large` | The file is larger than 8 KB. | O arquivo passa de 8 KB. |
| `not_text` | The file is not UTF-8 text. | O arquivo não é texto UTF-8. |
| `unreadable` | The file could not be read. | Não foi possível ler o arquivo. |
| `syntax` | Line {line}: lumi could not read this line. | Linha {line}: o lumi não conseguiu ler esta linha. |
| `version` | This theme needs a newer lumi (format {value}). | Este tema precisa de um lumi mais novo (formato {value}). |
| `missing_key` | "{key}" is missing. | Falta "{key}". |
| `duplicate_key` | Line {line}: "{key}" appears twice. | Linha {line}: "{key}" aparece duas vezes. |
| `bad_color` | Line {line}: "{value}" is not a colour for {key}. Use #rrggbb. | Linha {line}: "{value}" não é uma cor para {key}. Use #rrggbb. |
| `bad_name` | Line {line}: the name must have 1 to 40 characters, with no control characters. | Linha {line}: o nome precisa ter de 1 a 40 caracteres, sem caracteres de controle. |
| `bad_id` | Line {line}: the id takes only a to z, 0 to 9 and "-", up to 40 characters. | Linha {line}: o id só aceita a a z, 0 a 9 e "-", até 40 caracteres. |
| `bad_value` | Line {line}: "{value}" does not work for {key}. | Linha {line}: "{value}" não serve para {key}. |
| `extends_unknown` | Line {line}: this lumi has no built-in theme "{value}". | Linha {line}: este lumi não tem o tema "{value}". |
| `text_unreadable` | The text cannot be read on this background ({ratio}:1). | Não dá para ler o texto sobre este fundo ({ratio}:1). |

**Warnings: the file is used.**

| code | English | pt-BR |
|---|---|---|
| `contrast` | {key} was too faint ({ratio}:1). lumi draws {to} instead of {value}. | {key} tinha pouco contraste ({ratio}:1). O lumi usa {to} no lugar de {value}. |
| `surface` | {key} made the colours on it hard to read. lumi draws {to} instead of {value}. | {key} deixava as cores sobre ele difíceis de ler. O lumi usa {to} no lugar de {value}. |
| `unknown_key` | Line {line}: lumi does not know "{key}" and skipped it. | Linha {line}: o lumi não conhece "{key}" e pulou. |
| `bad_value` | Line {line}: "{value}" does not work for {key}. lumi skipped it. | Linha {line}: "{value}" não serve para {key}. O lumi pulou. |
| `legacy_format` | This file uses the older terminal format. It still works. | Este arquivo usa o formato antigo do terminal. Ele continua funcionando. |

**Notices: about the list, not about one file's content (§8).**

| code | English | pt-BR |
|---|---|---|
| `shadowed` | {file} has the same id and is used instead. | {file} tem o mesmo id e é usado no lugar deste. |
| `replaces` | Replaces lumi's {name}. | Substitui o {name} do lumi. |
| `missing` | {id} is not on this device. | {id} não está neste aparelho. |

The import messages are in §9.1. All of them are in `spec/vectors/themes/messages.json`.

`bad_value` is an error for `appearance` and for more than six `logo` colours; for `author`, `pair` and `fill-background` it is a warning and the key counts as absent. In a §7 file `bad_color` is a warning, with the text of the warning `bad_value`. `ratio` is the worst contrast over the surfaces the slot is checked on; `surface` has none.

### 3.4 Written by lumi

A file that lumi writes (import, "Duplicate", export) has the keys in the order of §3.2, the slots in the order `background overlay selected text text-dim muted border separator primary secondary accent success warning error info logo`, two spaces of indentation, `name`, `author` and colours in double quotes, and one final newline. Reading it back gives the same theme.

## 4. Slots

### 4.1 Polarity and `appearance`

The theme is **dark** when `text` has a higher relative luminance than `background`, else **light**. Every rule below uses that polarity. `appearance`, when present, only says in which list the picker shows the theme and which system appearance the client asks for; it never changes a colour.

### 4.2 Required and derived

`mix(a, b, p)` is `p` of `a` over `b`, per sRGB channel, rounded half up. `turn(d)` is `primary` with its OKLCH hue moved by `d` degrees at the same lightness and chroma; when the chroma of `primary` is below 0.03, `turn` is `primary`. `hue(h)` is OKLCH with L 0.76 on dark and 0.52 on light, chroma that of `primary` clamped to 0.10 to 0.15, hue `h`. A colour outside sRGB lowers its chroma until it fits; lightness and hue stay.

| slot | use | when absent |
|---|---|---|
| `background` | the page | **required** |
| `text` | body text | **required** |
| `primary` | the lamp, caret, main accent | **required** |
| `secondary` | second accent | `turn(+45)` |
| `accent` | links, third accent | `turn(-60)` |
| `text-dim` | text that recedes | `mix(text, background, .62)` |
| `muted` | quiet chrome | `text-dim` |
| `border` | borders | `mix(text, background, .22)` |
| `separator` | lines inside a surface | `mix(text, background, .12)` |
| `selected` | the selected row | `mix(primary, background, .16)` |
| `overlay` | what floats over the page | dark: `mix(background, black, .84)`; light: `mix(background, white, .50)` |
| `error` | failure | `hue(20)` |
| `warning` | attention | `hue(80)` |
| `success` | done | `hue(145)` |
| `info` | dates, cycles | `hue(235)` |
| `logo` | the wordmark and tones `1` to `6`; 1 to 6 colours, repeated to fill six | primary, accent, secondary, success, warning, error |

`background` is never corrected. The ramps of DESIGN-LANGUAGE §2.2 (surfaces, inks, hairlines, washes) are computed from the resolved slots, as today.

### 4.3 Inheritance: `extends`

`extends: dracula` starts from that built-in's slots and logo; the file's own keys replace them. Nothing is derived again, so a file with one colour changes one colour. Only built-ins can be extended: no chains, no cycles, and no file that depends on another file. `extends` always means lumi's own theme, even when a file replaces that id (§8.1). A built-in unknown to an older client is `extends_unknown`.

An inherited theme follows its base when lumi changes it. A copy meant to stay as it is ("Duplicate") writes every slot and no `extends`.

### 4.4 Light and dark

One file is one appearance. The settings keep one theme for dark and one for light. `pair` names the counterpart by id. It is a hint for the picker, which MAY set both choices in one action when the paired theme exists and has the other appearance. A missing pair is normal and is not reported. lumi never generates the missing half.

On read, a setting's theme is used as named, even when its appearance is not the one of that setting.

## 5. Contrast

**lumi corrects when drawing, says so, and never rewrites the file.** (*Awaiting the owner's confirmation; clients implement it as written, behind one function, so that drawing colours as written stays a small change.*) A theme is refused only when its body text cannot be read. The rules apply to every theme, built-in included; a built-in MUST need no correction (§11).

### 5.1 The pull

`pull(c, toward, floor, surfaces)` returns the first of `mix(c, toward, 1 - 0.04k)`, k = 0 to 25, that has at least `floor` (WCAG 2) on every surface. `ink` is the resolved `text` on dark and `mix(text, black, .45)` on light. This is what the web's `ensureContrast` ships today; it is exact in 8-bit channels, so it gives the same result in every language.

### 5.2 Order and floors

1. `text`: refuse with `text_unreadable` when its contrast on `background` is below 2:1. Otherwise pull it toward white (dark) or black (light) to 4.5:1; refuse when that cannot be reached.
2. Derive the absent slots (§4.2) from the resolved `text`.
3. `overlay`, then `selected`: the surface gives way before the colours do. Move it toward `background` in steps of 4 % (`mix(surface, background, 1 - 0.04k)`) until `text` has 4.5:1 on it **and** every tone slot that has 3:1 on `background` also has 3:1 on it. For `selected`, once `text` has its 4.5:1, stop before a step that would leave the row under 1.12:1 on `background`: a selection nobody can see is worse than the pull of step 6. A change to a slot the file sets is reported as `surface`.
4. `text-dim`, `muted`: pull toward `ink` to 4.5:1 on `background` and `overlay`.
5. `border`: 1.3:1 on `background`.
6. `primary`, `secondary`, `accent`, `error`, `warning`, `success`, `info`: 3:1 on `background`, `overlay` and `selected`.
7. `ink-4` (DESIGN-LANGUAGE §2.2), which is computed and not a slot: `pull(mix(text, background, .36), ink, 2.2, background)`. The plain 36 % mix misses its own 2.2:1 floor in 28 of the 73 built-ins, even with near-black text on white, so no palette can fix it. Clients MUST use the pulled value.

`separator` and `logo` have no floor in a person's file; when a tone `1` to `6` is drawn as an icon or text, the client pulls it at that moment (SPEC-CORES-TIPOS §9). In a built-in, every `logo` colour has 3:1 on `background`. A correction to a slot that the file sets is reported as `contrast`. Corrections to derived and inherited slots are not.

The terminal, when it does not paint `background`, draws on a background it does not know. The floors then describe the theme, not the screen; the client MUST NOT claim more than that.

## 6. Tones

A client maps a stored tone name (SPEC-CORES-TIPOS §2) to colours only through this table.

### 6.1 What a tone resolves to

| tone | icon | text | soft fill | strong fill | ink on the icon colour / on strong |
|---|---|---|---|---|---|
| `ink` | `text` | `text` | none | none | none |
| `muted` | `text-dim` | `text-dim` | none | none | none |
| `primary` `secondary` `accent` `success` `warning` `info` | the slot | the slot pulled to 4.5:1 on `background` and `overlay` | `mix(slot, background, .16)` | §6.2 | §6.3 |
| `danger` | the slot `error`, then as above | | | | |
| `1` to `6` | `logo[n-1]`, pulled to 3:1 | pulled to 4.5:1 | | none | |

- **`success` is always the theme's `success` slot,** never `primary`, a fixed green or the system green.
- Text in a tone uses the **text** column. The terminal draws tones as text almost everywhere, so it uses that column by default.
- 16-colour terminals and `NO_COLOR` keep the columns of SPEC-CORES-TIPOS §2.

### 6.2 `-strong`

Same hue, more chroma, one clear step **deeper**. From the tone's icon colour in OKLCH: chroma × 1.25 and lightness − 0.10, fitted to sRGB as in §4.2. When that is less than 0.08 (OKLab distance) from the icon colour, there was no room below: use + 0.10. When that is no better either, use the icon colour.

**The fill has no contrast floor of its own.** A strong tone is a filled chip, and its label (§6.3) carries 4.5:1. A 3:1 floor on the fill would turn the deeper red into a paler pink in several dark themes, and a hotfix would look milder than a bug. When a client draws a strong tone as an icon or a line, not as a fill, it pulls it to 3:1 at that moment.

A `danger-strong` entry under `tones` replaces the derived colour and is used as written. Only the seven `-strong` names are accepted under `tones`; the plain tones already are slots.

In every built-in `danger-strong` is at least 0.08 away from `danger`, which SPEC-CORES-TIPOS §5.3 asks for (hotfix against bug).

### 6.3 Ink on a fill

The first of `background`, `text`, black, white with 4.5:1 on the fill. Black or white always passes, so the rule always ends.

## 7. Terminal files from before this spec

`tui-client/theme/custom.go` reads a flat format that was never documented. A file **without a line starting with `lumi-theme:`** is read by these rules on every client, with no end date:

- Lines are `key: value`, indentation is ignored, quotes are optional, unknown keys are ignored without a message.
- Keys: `name` (required), `is_dark`, `fill_background`, `primary`, `secondary`, `accent`, `muted`, `background`, `selected_bg`, `overlay_bg`, `text`, `text_dim`, `border`, `separator`, `error`, `success`, `warning`, `info`, `logo_colors` (a list).
- **The id is `name`, exactly as written** ("Meu Tema"), because that is what settings already store. `[a-z0-9-]` and the 40 character limit do not apply to it; a longer name is only cut when shown, and what is left (its first 39 characters) must have a visible one. The characters §3.2 forbids in a `name` do: such a file is refused with `bad_name`, never cleaned, because the id goes into the settings file and a cleaned one would not be the text that settings stored.
- Colours may also be `#rgb` or an ANSI number 0 to 255 (the xterm palette), which the terminal draws today. Any other value counts as absent, with a warning.
- `is_dark` gives `appearance`; without it, `background` decides, and without that the theme is light, as today.
- Absent `background`, `text` or `primary` come from `tokyo-day` (light) or `tokyo-night` (dark). The other absent slots are derived. An absent `logo_colors` cycles primary, secondary, accent, as today.
- A legacy file is refused only for `too_large`, `not_text`, `unreadable`, a missing `name` or `bad_name`.
- **Unreadable text is always corrected to 4.5:1, never refused.** When the text cannot reach it on its own side (white on `#fefefe`), it is pulled from the colour written toward the other pole, black for white and white for black, and the theme takes that polarity for everything derived after it. One of the two always reaches 4.5:1. The correction is always reported as `contrast`. `appearance` keeps what `is_dark` says.
- **On the terminal, colours written in a legacy file are drawn as written,** without §5 corrections, so an existing file looks the same after the update. `contrast` is still reported, and `lumi theme check` shows it. Its written colours can be ANSI numbers, whose real colour the terminal does not know, so correcting them there would be a guess. Other clients, where these files were never drawn, correct as usual.

lumi never converts the file by itself. `lumi theme export <id>` prints it in the new format. What it prints MUST load: when the new format would refuse the written text (`text_unreadable`), the export has the corrected one.

## 8. The built-in catalogue, and loading

### 8.0 The catalogue

`spec/themes/catalog.json` is the only source of the built-in themes: 73, in four families, in the order the picker shows them (lumi 13, accessibility 4, pride 26, classics 30). Web, Apple, TUI, the admin panel and the site generate their tables from it. Nobody edits a theme's colours in a client.

- A built-in holds more than a theme file can: `name` and `description` in pt-BR and English, `family`, `group`, `search` words, `source`, `license`, `credit`, `adjustments` and, for pride themes, the flag's own colours for the picker's swatch. `spec/themes/README.md` describes each field.
- **Names are shown, ids are stored.** The picker shows the name in the interface language, never the id. An id never changes; if one must, the old one goes into `aliases` and keeps working. The 12 ids that existed before this spec are all kept, though some of their colours changed.
- **The picker finds** a theme by both names, the id and the `search` words, ignoring case and accents.
- **Order and reach.** Accessibility comes second so that nobody scrolls past the classics to find it. Every pride theme has a dark and a light version.
- **Credits.** The classic palettes are MIT or Apache-2.0 work of other projects. An app that ships the catalogue ships `spec/themes/CREDITS.md` and `LICENSES.md`, or shows the same content on a credits screen under Settings, About.
- **Quality.** No built-in needs a correction of §5. lumi's own hold 10:1 for text and 4.5:1 for every tone; the high contrast pair holds 7:1 for text. The colour-safe pair was checked against simulated colour blindness, not yet by people who have it: the copy MUST NOT claim more.

**The default pair** is `lumi-noite` (dark) and `lumi-dia` (light), for people who never chose. **A stored choice always stays:**

- Any theme id found in a store counts as a choice: `settings.yaml`, the terminal's `config.yaml` (`dark_theme`, `light_theme`), the web's `lumi.v2.theme`, the account settings. It counts even when it equals the old default (`tokyo-night`, `tokyo-day`, `catppuccin-latte`) and even when lumi itself wrote it there, because the two cases cannot be told apart. No migration rewrites it.
- So only a new install, a new browser or a store without the key gets the new pair.
- **A theme row is written only by an explicit act on that row:** choosing a theme for it (from the picker, the settings or a command), choosing a pair, which acts on both rows, or resetting it. Never as a side effect: saving another setting, starting, falling back (§8.2), previewing or mirroring to an older store MUST NOT add an absent row. The Mac and the terminal share `settings.yaml`, so a default written there by one would become a choice for both.
- An explicit choice is written even when it equals the default, so that a later change of default cannot move it. A client therefore records *that* the person chose, instead of comparing the value with the default (the terminal's `config/store.go` compares, and would skip it).
- A reset removes the row from every store the client reads. The person is then someone who never chose.
- The new defaults arrive with **registry version 5**, which lands only when the web, the Mac and the terminal all ship the catalogue: they share the registry, and a client without the catalogue has no `lumi-noite` to draw. Until then every client keeps the defaults of version 4, a client that already has the catalogue included, so that someone who never chose sees the same pair everywhere.

### 8.1 Ids and precedence

- `appearance.theme-dark` / `-light` store an id. One namespace: a file in the person's folder wins over a built-in with the same id, so a built-in that lumi adds later never takes the place of a file someone already uses. The picker marks it with `replaces`.
- Two files with the same id: the last one in byte order of the file name wins, as today; the others get `shadowed`.
- **Adding or importing never replaces anything by itself.** When the id exists, the client saves the new theme as `<id>-2`, `-3`, …; replacing is an explicit choice. A theme from outside therefore cannot take over `dracula`.
- **Adding never activates.** An id that a setting names counts as busy even when no theme on this device has it (§8.2), so a file that carries the missing id gets a free one and the screen does not change. A client MAY ask "is this that theme?" and keep the id when the person says yes; that is the same explicit choice as replacing. The ids to check are those of both theme settings, in every scope and store the client reads. A file the person puts in the folder of §8.3 by hand is outside this rule: nothing is added by lumi there, and the theme comes back as §8.2 says.

### 8.2 A missing or broken theme

1. While the app runs, a file that becomes invalid keeps its last good version and shows its errors.
2. At start, an id with no usable theme falls back to the built-in with that id, then to the default of the **same setting** (§8.0), never to a dark theme in light mode. An id that is a built-in's alias counts as that built-in.
3. The setting is **not rewritten**: the theme comes back when the file does. The picker shows one quiet line: "{id} is not on this device." / "{id} não está neste aparelho."

A bad file never stops the start, never blocks another file and never opens a dialog.

### 8.3 Terminal and Mac: the folder

`~/.config/lumi/themes/`, shared by both. lumi creates it only when it saves a theme there.

- Read `*.yaml` and `*.yml` directly in the folder, not in subfolders. Skip names starting with `.`. At most **200** files, in byte order of the name.
- Symbolic links are followed (dotfile managers use them). The target MUST be a regular file. Open without blocking, check the type on the open descriptor, and read at most 8193 bytes: a pipe or a device cannot hang the app.
- At start read only the themes in use. Because an id can live in any file, the client keeps an id → file index; without one it scans the folder once. The full list is read when the picker or the settings open, off the drawing path.
- Files are written with a temporary file and a rename, mode 0600, name `<id>.yaml`. Names reserved by Windows (`con`, `nul`, …) get the suffix `-theme`.

**Live reload.** A saved change appears within one second, with no key pressed, and no work while nothing changes.
- **Terminal:** the existing one-second stamp loop (`account_sync.go`, name, size and modification time) also stamps the folder and the files in use. No new library.
- **Mac:** FSEvents with file-level events, as `BookFolderWatcher` does. The simpler `DirectoryWatcher` is not enough: editors that write in place do not touch the folder. Check again when the app becomes active.

**Sandbox.** The Mac app is not sandboxed today (`Lumi.entitlements` is empty), so it reads the real home folder. If it is sandboxed later, `NSHomeDirectory()` becomes the container: the person picks the folder once and lumi keeps a security-scoped bookmark, as it does for books. On iOS and iPadOS the folder already lives in the app's container, so themes are added with the file picker.

**Terminal commands:** `lumi theme list`, `lumi theme check <file>` (messages of §3.3, exit 1 on an error), `lumi theme import <file> [--name N]`, `lumi theme export <id>`.

### 8.4 Web: no folder

- **Add:** a button that opens the file picker, and dropping files on the theme picker. Dropping elsewhere keeps its present meaning (an attachment). A file is read with `File.text()` after its size is checked; nothing is uploaded.
- **Keep:** `localStorage`, one entry per theme, `lumi.v2.theme-file.<id>` = `{"v": 1, "src": "<file text>", "resolved": {…}, "derive": 1}`. At most **50** themes. The theme must be known before the first paint, and only `localStorage` is synchronous; IndexedDB would show the default theme first.
- **Start:** read only the entry in use and apply `resolved` after checking that every value matches `#rrggbb`. The reader and the resolver stay out of the entry chunk; they load with the picker, or after the first paint when `derive` is older than the client's.
- **Another tab** updates through the `storage` event. When storage is full or blocked, the theme applies to this tab and the client says it was not saved.
- Themes belong to this browser, like the theme setting. Clearing the site's data removes them, so each one can be exported as a file.

### 8.5 A theme inside a book

`.lumi/themes/*.yaml` may carry themes with a book. They are only **offered**, in a group with the book's name. Choosing one copies it to the person's themes (§8.1, never replacing). A client never resolves an id from a book, so opening a book cannot change the look. This is the last wave (§12, T5): the server skips `.lumi/` today and has no route that lists it.

### 8.6 Room for account sync (LUMI-192)

Not designed here. What this version leaves in place: ids and file text are all there is to sync; the file text is kept exactly as it came; limits per theme (8 KiB) and per person on the web (50) already fit an account quota; and a setting may name a theme the device does not have yet (§8.2).

## 9. Import

`import(bytes, filename) → themes or one error` is pure. The format is recognised by content, not by extension. The result is always a normal `lumi-theme/1` file (§3.4), shown before it is saved, with the colours **as the source had them**; §5 corrects when drawing. Each theme comes with where every slot came from (`error` ← `ansi 1`), for the picker's summary.

The readers are in `spec/go/themes/import.go`. They were checked on 2026-12-21 against 13 real files fetched from the projects (three `.itermcolors`, three base16/base24, three Alacritty, four VS Code): 12 gave a usable theme, and the thirteenth, whose colours are in another file, gave `import_include`. Those files are not in the repository; the vectors are lumi's own.

### 9.1 Common rules

- At most **1 MiB** per source (VS Code themes are large). In a YAML or TOML source a key, and the full dotted path of a key, has at most **256 bytes** in UTF-8, read by lumi or not; a longer one is `import_invalid`, refused before the path is built. Keys lumi does not read are passed over, and one that repeats does not refuse the file (an ordinary Alacritty file has many `[[keyboard.bindings]]`); a repeated key that lumi reads is `import_invalid`.
- **A line starting with `lumi-theme:` is looked for before anything else:** that file is already a lumi theme and goes to the reader of §3, not to an importer, because its `colors:` block would otherwise pass for an older Alacritty file.
- Then, in this order: `<` first (iTerm), `{` or a comment first (VS Code), a `base00:` key (base16, base24), `[colors…]` or `colors.` in TOML and `colors:` in YAML (Alacritty). Anything else is `import_unsupported`.
- Colours: `#rgb`, `#rrggbb`, `0xrrggbb` and, for base16, `rrggbb`. Alpha (`#rgba`, `#rrggbbaa`, iTerm's Alpha Component) is composited over the theme's background; the background's own alpha is dropped.
- Name: from the source, else the file name. Forbidden characters are removed and the result is cut at 40; when no visible character is left (§3.2) it counts as missing: the file name is used, then `Theme`. The cut leaves room for " Dark" or " Light" when one file gives two themes. The id is its slug, `theme` when that is empty.
- A theme with no usable accent colour gets `primary` = `text`, so it is still a valid file.

| code | English | pt-BR | when |
|---|---|---|---|
| `import_too_large` | The file is larger than 1 MB. | O arquivo passa de 1 MB. | |
| `import_unsupported` | lumi does not recognise this theme file. | O lumi não reconhece este arquivo de tema. | unknown format, or no background and text |
| `import_invalid` | This {format} file is damaged or incomplete. | Este arquivo {format} está danificado ou incompleto. | bad syntax, a colour that is not one, a base16 colour missing |
| `import_include` | This theme keeps its colours in another file ({value}). Import that one. | Este tema guarda as cores em outro arquivo ({value}). Importe aquele. | VS Code `include` and no colours of its own; the other file is never opened |

### 9.2 Terminal palettes (iTerm, Alacritty, and VS Code's `terminal.ansi*`)

The slots follow the 16-colour column of SPEC-CORES-TIPOS §2, so an imported theme matches what a 16-colour terminal already shows.

| slot | from ANSI | note |
|---|---|---|
| `background`, `text` | default background, foreground | |
| `error` `success` `warning` | 1, 2, 3 | † |
| `primary` `secondary` `accent` | 4, 5, 6 | † |
| `info` | 12 | `accent` when 12 equals `primary`, is grey (OKLCH chroma < 0.05) or is below 3:1 |
| `text-dim` | 8 | only when it has 2:1 or more on the background and less than `text`; some palettes hide the background there |
| `selected` | selection background | only when `text` has 4.5:1 on it |
| the rest | derived | |

† When the normal colour is below 3:1 and its bright version is at or above, take the bright one, but only when it is not grey and its hue is within 40° (some palettes keep greys in the bright row).

| source | reads | lost |
|---|---|---|
| **.itermcolors** (XML plist) | `Background Color`, `Foreground Color`, `Selection Color`, `Ansi 0 Color` to `Ansi 15 Color`; components 0 to 1, cut to that range. `Color Space` P3 is converted and clipped to sRGB, "Calibrated", or no `Color Space` at all (common in older files), is read as sRGB. Files with `(Dark)` and `(Light)` variants give **two** themes that `pair` each other | cursor, bold, link, badge and tab colours; colours outside sRGB; transparency |
| **Alacritty** (TOML; the older YAML) | `colors.primary`, `colors.normal`, `colors.bright` (absent: normal), `colors.selection.background` when it is a colour | `dim`, cursor, search, hints, indexed colours, `import` lines |

### 9.3 base16 and base24

Flat files (`scheme`, `author`, `base00: "rrggbb"`) and the newer form (`system`, `name`, `author`, `variant`, `palette`). `base0A` and `base0a` are both read. All 16 colours are required; `base10` and `base16` together make it base24.

| slot | base16 | base24 |
|---|---|---|
| `background` `separator` `selected` | 00, 01, 02 | same |
| `text-dim` `muted` `text` | 03, 04, 05 | same |
| `error` `warning` `success` | 08, 0A, 0B | same |
| `accent` `primary` `secondary` | 0C, 0D, 0E | same |
| `info` | 0C | 16 |
| `overlay` | derived | 10 |

`variant` gives `appearance`. Lost: 06, 07, 09 (orange), 0F (brown), and 11 to 15 and 17.

### 9.4 VS Code

JSON with comments and trailing commas. The first key present wins:

| slot | keys |
|---|---|
| `background` | `editor.background` |
| `text` | `editor.foreground`, `foreground` |
| `overlay` | `editorWidget.background`, `sideBar.background` |
| `selected` | `list.activeSelectionBackground`, `editor.selectionBackground` |
| `text-dim` | `descriptionForeground`, `editorLineNumber.foreground` |
| `border` | `editorWidget.border`, `panel.border`, `sideBar.border` |
| `primary` | `textLink.foreground`, `terminal.ansiBlue`, `focusBorder`, `button.background` |
| `secondary` `accent` | `terminal.ansiMagenta`, `terminal.ansiCyan` |
| `error` | `editorError.foreground`, `errorForeground`, `terminal.ansiRed` |
| `warning` | `editorWarning.foreground`, `terminal.ansiYellow` |
| `success` | `gitDecoration.addedResourceForeground`, `terminal.ansiGreen` |
| `info` | `editorInfo.foreground`, `terminal.ansiBrightBlue`, `terminal.ansiCyan`; a grey (OKLCH chroma < 0.05) is passed over |

`focusBorder` and `button.background` come after the terminal's blue because real themes use them for a dull or unrelated colour. `null` counts as absent. `type` gives `appearance`. Lost: `tokenColors` and semantic tokens (code keeps the colours lumi derives from the slots), every other interface colour, and whatever an `include` would add.

## 10. Security

Theme files come from strangers. The defence is the shape of the format: nothing in a file but `#rrggbb` reaches a style, and nothing but cleaned `name` and `author` reaches the screen as text.

| threat | rule |
|---|---|
| CSS or HTML in a value (`red;} body{…`, `</style>`) | a colour matches `^#[0-9a-fA-F]{6}$` or the file is refused; the web sets custom properties with `setProperty`, never builds style text |
| Tracking or fetching (`url(…)`, `include`, `import`, plist DTD) | no value is an address; no importer opens another file or the network |
| Escape codes in a terminal, reversed names | control and bidirectional characters are refused in `name` and replaced in messages |
| YAML bombs, tags that build objects | anchors, aliases, tags and merges are not in the subset; no general YAML parser, in import too: base16 and old Alacritty files use the same line reader |
| XML entities, external DTD | refuse `<!ENTITY` and any DOCTYPE with an internal subset before parsing; the standard Apple DOCTYPE is accepted and never fetched; only `plist`, `dict`, `key`, `real`, `integer`, `string` are read |
| Huge or deep input | 8 KiB and 1 MiB caps checked before parsing; at most 32 levels of nesting in JSON, TOML and XML |
| Writing outside the folder (`id: ../../x`) | the file name comes only from a validated or slugged id |
| Pipes, devices, slow files | §8.3: regular files only, bounded read |
| Taking the place of a theme in use, or of one a setting is missing | §8.1: adding never replaces and never activates |
| A theme nobody can see in the list (a name of invisible characters) | §3.2: refused; on import the file name is used |
| Unreadable or deceptive colours (text the same as the page) | §5: refused or corrected; in an older file always corrected to 4.5:1 and reported (§7), except that the terminal draws those as written; error, warning and success always hold 3:1 |
| A tampered `localStorage` entry | values are checked again when read |

**Privacy.** The name of the theme someone uses can say something about them, identity themes above all. Theme ids, names and file contents MUST NOT be written to logs, audit events, error reports or the admin panel. A client that logs a problem logs the code only.

## 11. Conformance

`spec/vectors/themes/`, generated by `spec/go/cmd/genthemes` from hand-written cases with the reference `spec/go/themes` (stdlib only). The generator refuses to write when a case's outcome is not the one stated by hand. All clients run every file.

| file | proves |
|---|---|
| `parse.cases.json` | text → the parsed file, or the errors with code, line and key: quoting, bare colours, comments, CRLF, BOM, the limit at 8192 and 8193 bytes, anchors, duplicates, unknown keys, names with emoji and with bidirectional characters |
| `resolve.cases.json` | text → slots, logo, `ink-4`, tones and warnings: three-colour files, both polarities, `extends`, a grey primary, surfaces that give way, Solarized's text at 4.13:1 |
| `legacy.cases.json` | §7: missing `is_dark`, ANSI numbers, `#rgb`, unquoted colours, repeated logo |
| `choose.cases.json` | the person's files, a setting and its value → the theme used, and each file's state (§8.0 to §8.2); free ids |
| `detect.cases.json` | §9.1: which reader a file goes to, the `lumi-theme:` line first |
| `import.cases.json` | §9: one sample per format and shape, written for lumi, plus hostile and damaged ones |
| `builtin.json` | `ink-4` and the tones of every built-in; the rest of each theme is the catalogue |
| `messages.json` | codes with both texts, compared with each client's catalogue |

`go/themes` also checks the catalogue itself: its schema, that no built-in needs a correction, 3:1 for `logo`, 10:1 and 4.5:1 for lumi's own, pairs, credits, and that the 12 older ids exist.

Colours compare with a tolerance of 1 per channel (powers and cube roots round differently between languages); `ratio` with 0.01. Codes, keys and lines compare exactly.

Named tests per client: an invalid file does not stop the start; a file broken while open keeps the last good version; adding does not replace; `success` follows the theme; no theme id in logs. Folder tests use a temporary home, never the real `~/.config/lumi`.

For an author or a developer, `go -C spec/go run ./cmd/lumi-theme file…` prints what lumi makes of any of these files.

## 12. Waves

T0 first; T1 before the others of the same client. Sizes are relative.

| wave | content | files |
|---|---|---|
| **T0 spec** (M), done 2026-12-21 | this document, the catalogue, the vectors, the Go reference | `docs/SPEC-THEMES.md`; `spec/themes/`, `spec/go/themes/`, `spec/go/cmd/genthemes`, `spec/vectors/themes/`, `spec/settings/registry.yaml` |
| **T1 one table** (M per client) | the table generated from the catalogue, the resolver, tones of §6, `ink-4`, `success` and `-strong`, the default pair with the regenerated settings registry (§8.0), credits. Fixes D1 to D3, D5 to D7 and D9 to D11 | web: `src/lib/themes.ts`, `theme.svelte.ts`, `prose-palette.ts`, `tones.ts`, `src/styles/tokens.css`, `contrast.test.ts`; admin: `scripts/gen-themes.mjs`, `src/lib/themes.gen.css`; Mac: `LumiTheme.swift`, `ThemeTokens.swift`, `KindTone.swift`, `OKLab.swift`; terminal: `theme/builtin.go`, `status.go`, `theme.go`, `ui/styles.go`, `ui/kindtone.go`, `config/config.go`; site: `src/lib/themes.ts` |
| **T2 Mac choice** (S) | the Mac saves dark and light themes and follows the system (D4) | `App/Sources/AppState.swift`, `LumiApp.swift`, `Shell/AppState+Settings.swift`, `Shell/CommandPalette.swift`, `SettingsSheet.swift`, `LumiKit/Preferences/LumiPreferences.swift`, `LumiKit/Settings/AppleSettingsBridge.swift` |
| **T3 files** (M per client) | reader, folder or browser storage, live reload, messages, fallback. Terminal also D8 | terminal: `theme/custom.go`, `resolve.go`, `account_sync.go`, `ui/bar.go`, `ui/keys_config.go`, new `cmd_theme.go`, `main.go`, `i18n/`; Mac: `ConfigPaths.swift`, new `LumiKit/Themes/`, a type that replaces the `LumiTheme` enum at its call sites; web: new `src/lib/theme-file.ts`, `theme-store.ts` (lazy), the picker, `i18n/catalog/theme*.ts` |
| **T4 import** (M per client) | §9 | terminal: new `theme/importer/`; Mac: `LumiKit/Themes/Import/`; web: new lazy `src/lib/theme-import/` |
| **T5 later** | themes in a book (§8.5), account sync (LUMI-192), editor (LUMI-191), ornaments (LUMI-193) | server route for `.lumi/themes`, then the clients |

**T1 changes how the 12 older themes look,** the light ones most: they now have a paper page, because no correction could save a mid-grey one. Dark ones change mainly in quiet text; `lgbt-dark` moves its main colour from red to orange (§14).

## 13. Amendments to other specs (applied 2026-12-21)

- **DESIGN-LANGUAGE §2.1, §2.2, §2.4:** the slots, the catalogue and the floors point here; `ink-4` is pulled to its floor.
- **SPEC-CORES-TIPOS §2, §9, §12:** the "until SPEC-THEMES ships" clauses are gone; `muted` is `text-dim` on every client (D5); the pull is §5.1 here.
- **SPEC-SETTINGS §5.1 and `spec/settings/registry.yaml` (version 5):** `appearance.theme-dark` / `-light` default to `lumi-noite` / `lumi-dia` and add `apple`.

## 14. Decisions

Adopted from the brief: the key names and shape of the file, 8 KiB, hex only, unknown keys skipped, the folder, a person's file over a built-in, book themes only offered.

**Open to change by the owner,** and implemented as written meanwhile:

- **Faint colours are corrected when drawing, never in the file** (§5). The other choice is to draw them as written and only warn.
- **"Não Binárie"** as the pt-BR name of `nonbinary-*`, with neutral agreement; search also finds "não binário" and "não binária". Ideally read first by someone from the community.
- **LGBT+ Noite has an orange lamp,** not the red it had: red was also the error colour, so a cursor and a failure looked the same.

Changed from the brief, with the reason:

1. **The web keeps themes in `localStorage`, not IndexedDB:** no flash of another theme at start (§8.4).
2. **Terminal files keep working with no end date,** not for one release (round rule: "those files must keep working").
3. **`tones` takes only `-strong` names;** the brief's `hot` is `danger-strong` (SPEC-CORES-TIPOS §10).
4. **Import does not change the colours it saves;** they are corrected when drawn, so an exported theme is still the original.
5. *(Awaiting the owner.)* **Low-contrast text is corrected, and refused only below 2:1 or when it cannot be fixed.** The brief refused below 4.5:1, which would refuse Solarized Light (4.13:1).
6. **New: `extends` and `pair`.** `extends` costs one lookup, since only built-ins can be extended, and makes "this theme with my colour" four lines long.
7. **`-strong` is always the deeper colour, with no floor on the fill** (§6.2), and **surfaces give way before colours** (§5.2). Both came from running real palettes: the first from the catalogue, the second from imported Gruvbox, whose strong selection colour washed out every tone.

Hard to reverse once people have files: the key names of §3.2 and §4.2; ids as the identity stored in settings; and correcting instead of drawing colours as written.
