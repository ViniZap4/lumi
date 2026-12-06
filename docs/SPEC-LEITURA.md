# lumi reading: assisted and animated reading

- Status: **normative** for the web, Apple and TUI clients. Written 2026-12-06 from the "Leitura" item of `docs/BACKLOG.md`, after reading the owner's reading app Focus (`ViniZap4/focus-web`, public). Open decisions are at the end.
- Extends `docs/SPEC-LFM.md` (render tree), `docs/DESIGN-LANGUAGE.md` (§6 motion, §7.4 Reduce Motion v2, §9 zen), `docs/SPEC-KEYMAP.md` (contexts, leader tree), `docs/SPEC-SETTINGS.md` and `spec/settings/registry.yaml`, `docs/SPEC-AI.md` and `docs/PERF-BUDGETS.md`.
- Keywords MUST / SHOULD follow RFC 2119.

## 0. TL;DR

1. Reading mode is a **view of any note**, not a file format. Nothing is written into the note; no frontmatter key, no new syntax (§1).
2. Four modes share one engine: **Focus** (current sentence lit, the rest dimmed, guided scroll), **RSVP** (one chunk at a time on a fixation point), **Follow** (text-to-speech with the spoken span lit) and **Paced** (a pacer that moves through the normal page) (§2).
3. A **pure tokenizer and timer** walks the LFM render tree and returns tokens, the optimal-recognition-point (ORP) index, a delay per token, pauses and a resume anchor. It is deterministic, so Go, TS and Swift share vectors in `spec/vectors/reading/` (§3).
4. Every block type has a rule: code, tables, math, images, callouts, embeds are paused on, skipped or read as a unit; never garbled (§4).
5. The position is stored **per note and per device**, never in the note and never on the server (§5).
6. Keys live in one new `reading` context, entered by `:ler`, the palette or `Space v r` (§6).
7. Motion uses the named springs; under Reduce Motion the pacer and RSVP keep working with dissolves only (§7). Accessibility is first class (§8).
8. TTS uses the platform's local engine; AI summaries and explanations are optional, consented and read-only (§9, §10).

## 1. What exists today

| Piece | Where | Relevance |
|---|---|---|
| Render tree | `docs/SPEC-LFM.md` (`doc.c`, `para`, `heading`, `list`, `code`, `callout`, `table`, `embed`, `wikilink`, `fnref`) | The only input the reading engine accepts. No raw markdown parsing. |
| Springs, Reduce Motion v2 | `docs/DESIGN-LANGUAGE.md` §6.1, §7.4, `web-client/src/lib/motion.ts` | Named springs; `motionAllowed()`. |
| Zen | `docs/DESIGN-LANGUAGE.md` §9 | Reading mode reuses its chrome hiding. |
| Transclusion | `web-client/src/lib/transclusion/` | Embeds expand to render trees at depth 3; the reader walks the expanded tree. |
| Scroll keys | `docs/SPEC-KEYMAP.md` "Reading" (`j/k`, `Ctrl-d/u`, `gg`/`G`, `]]`/`[[`) | Context `reader`. Reading mode keeps them unless listed in §6. |
| Speech | none in any client | New. |
| Position memory | none for reading; replicas are keyed server/account/vault/note | Same keying for positions (§5). |

No client has a reading mode. The first deliverable is the shared tokenizer (wave R0, §14).

## 2. Focus: what it does and where it stops

Focus (SvelteKit, local-only) reads PDF, EPUB and text, and has four modes: Scroll, RSVP, Paragraph and Highlight.

| Focus does well | Limit | What lumi does |
|---|---|---|
| Four modes over one word index | A flat `allWords` list: no blocks, so code, tables and headings are read like prose | Walks the render tree; each block type has a rule (§4) |
| Sentence pause on `.!?;:` (fixed 0.3 s) | One constant for every word and mark; commas, long words and numbers get nothing | Per-token delay: length, punctuation class, headings, paragraph ends (§3.3) |
| Speed ramp (quadratic, 200 words, to a max) | Fixed length; ramps again after every pause | Linear-then-hold ramp, resets only after a pause over 10 s (§3.4) |
| Bionic bolding with a strength slider | Bolds a fraction of each word; no fixation point in RSVP | Keeps bionic as an option; adds a real ORP and a fixed focal column (§3.2) |
| TTS drives the word index through `onboundary` with a 1.5 s timer fallback | Counts boundary events, so it drifts on punctuation and some voices | Maps spans by character offset when the engine gives it, else by the same timer model, resyncs per sentence (§9) |
| ETA = words left / wpm | Ignores the pauses it adds, so it is always short | ETA is the sum of the real delays still to come (§3.5) |
| Reading history, bookmarks, search | Stored in `localStorage` with the text preview | Positions per note and device, no text copied, wiped on sign-out (§5) |
| OpenDyslexic option, six themes, zen | One font, fixed contrast | Dyslexia-friendly set, theme contrast floors, screen-reader path (§8) |
| Keyboard shortcuts | Bare letters, no leader, no discoverability | One `reading` context, legend and which-key (§6) |

Kept from Focus: the four-mode idea, bionic emphasis, the speed ramp, sentence-level paragraph focus, the time-left readout, and the TTS-with-fallback pattern. Dropped: file import (lumi has books), history list (Início already has recents), YouTube and media modals (embeds follow §4).

## 3. The pure model (`lumi-reading/1`)

Input: a render tree (`doc.c`) of one note, already transclusion-expanded to the depth the reader shows, plus a `Config`. Output: an ordered **segment list**. No clock, no DOM, no locale lookups beyond the note's own language hint (§3.6). Same input, same output on every client.

### 3.1 Tokens

Walk `doc.c` in document order. Each block yields **segments** of three types: `token`, `hold` (a fixed pause, §3.3) and `unit` (a block read as one frame, §4). Rules below are the whole algorithm; the reference is `spec/go/reading`.

- A **token** is `{text, start, end, kind, pause, path, hash, orp, delay}` (plus `link` when it is a link): `text` is the display text, `start`/`end` are UTF-16 offsets in the block's plain text, `path`/`hash` address the block (§3.7), `kind` is `word | number | punct | code | math | marker`.
- **Plain text of a block**: the concatenated display text of its inlines, `br` as `\n`. Display text: `text`, `kbd`, `tag` (without `#`) as is; `strong`, `em`, `del`, `mark`, `link` recurse; a link and a wikilink show their alias, else their target (a heading-only wikilink shows the heading) and the token keeps `link: {href}` or `{wiki, heading}` so Enter can follow it; `img` shows its alt; `fnref` and embedded wikilinks show nothing; `codespan` and inline `math` are **atoms**. A table's plain text is its cells joined by `\t` and its rows (head first) by `\n`. A code block's plain text is its `text`.
- **Whitespace** is Unicode White_Space except U+00A0, U+2007 and U+202F (no-break spaces do not split). A token is a maximal run of non-whitespace; whitespace inside an atom does not split, so `` `a b` `` is one token and punctuation touching an atom stays on it. Formatting never splits (`un**believ**able` is one token).
- Hyphen and slash do not split, except that a word of **more than 14 graphemes** splits after each hyphen that is not its last grapheme (`mother-in-law` stays whole; `anti-inconstitucionalissimamente-sim` becomes three tokens). Words containing an atom never split.
- **CJK, Thai** (Han, Hiragana, Katakana, Thai): the word is cut per grapheme. A cut piece keeps trailing punctuation (`す。`), an opening bracket (`「`) attaches to the next grapheme, and a run of other letters or digits stays together (`日本ABC語` is 日, 本, ABC, 語). `reading.chunk` then groups pieces like any tokens (RSVP of such scripts SHOULD use 2 to 3).
- **Graphemes (rule G, a simplified UAX 29 so the three ports agree)**: a cluster is CR LF; a regional-indicator pair; or a base rune followed by any of Mn, Mc, Me, U+200C, emoji modifiers U+1F3FB..1F3FF, tag characters U+E0020..E007F, and U+200D together with the rune it joins. Lengths and indexes count clusters, not code units.
- **Kind**: `math` or `code` if the token contains an atom of that kind; else strip leading and trailing punctuation or symbols (Unicode P*, S*): nothing left is `punct`; digits with `. , : / % - +` only is `number`; otherwise `word`. List and footnote markers are `marker` tokens (`•`, `N.`, `☐`, `☑`, footnote `N.`): they sit in the stream with delay 0, never count in progress and are skipped by RSVP and speech.
- **Pause class** of a token (§3.3): `max` of (1) the class of its last grapheme, ignoring closing quotes and brackets (`" ' ) ] } » ” ’ › 」 』 ） 】 》 〉`), none when the token ends in an atom; (2) `soft` when whitespace after it contains a newline; (3) for the last token of a block, the block's end class: `paragraph` for `para` (quote, callout body, loose list item, footnote), `soft` for a paragraph in a tight list item, `none` for a heading and a callout title, `paragraph` for the end of a table or code block read as text. Order: none < clause < sentence < soft < paragraph.
- `code` blocks read as text (`reading.code = read`) tokenise by whitespace with kind `code`, no punctuation classes, and `soft` at each line end.

### 3.2 ORP and chunks

The ORP is the letter the eye lands on. Let `lead` be the number of leading graphemes in `" ' ( [ { ¿ ¡ « “ ‘ „ ‹ • ◦ ▪ 「 『 （ 【 《 〈` (none when stripping would leave nothing) and `n` the graphemes left. The ORP is a **grapheme index** into the token `text`: `lead` plus

| n | orp index (0-based) |
|---|---|
| 1 | 0 |
| 2 to 5 | 1 |
| 6 to 9 | 2 |
| 10 to 13 | 3 |
| 14 and up | 4 |

RSVP draws the token so that the ORP grapheme sits on a fixed vertical axis; the ORP is tinted (`reading.orp-color`) and a faint tick above and below marks the axis.

A **chunk** is 1 to `reading.chunk` consecutive tokens (default 1, max 4) planned greedily from the first unread token. A chunk holds tokens of one block only; ends after a token whose pause class is `clause` or higher; never contains a marker, hold or unit; and a `code` or `math` token is always alone. Its ORP is the ORP of its longest token (first on a tie) and the chunk is placed by that grapheme. Chunk delay is `round(sum of its token delays * s)` with `s` = 1, 0.85, 0.7225, 0.614125 for 1 to 4 tokens (reading two words at once is not twice as fast to the eye). `Timeline(plan, config, from, rampIndex)` returns the steps (`chunk`, `hold`, `unit`, `marker`, each with its segment range and ms).

### 3.3 Delay per token

`delay = round(base * L * Ps)` where `base = 60000 / wpm` (wpm clamped to 60 to 900, ramped per §3.4), rounding is `floor(x + 0.5)`, and the product is evaluated left to right in IEEE doubles:

- **L, length factor**: `n` as in §3.2; `L = min(1.6, 1 + 0.04 * max(0, n - 6))`. A `number` token uses `1.3`; a `code` or `math` token uses `1.8` and is shown whole. A `marker` has delay 0.
- **P, punctuation factor**, from the pause class:

| class | marks | P |
|---|---|---|
| none | | 1.0 |
| clause | `,` `;` `:` `–` `—` `，` `、` `；` `：` | 1.5 |
| sentence | `.` `!` `?` `…` `。` `！` `？` | 2.2 |
| soft | newline after the token (`br`, end of a table row, end of a code line), end of a tight list item | 2.4 |
| paragraph | end of a paragraph-like block (§3.1) | 3.0 |

  `Ps = 1 + (P - 1) * pause-scale`. A final `.` is **not** a sentence mark when the token without it (leading brackets and quotes removed, lower-cased) is a single upper-case letter or is in the abbreviation list of the language (§3.6). A decimal point inside a number is not a mark, since only the last grapheme counts.
- **H, hold**: fixed ms, independent of wpm, returned as `{seg:"hold", ms, at}` segments (a still frame), not folded into a token: heading level 1 or 2: 700 before and 400 after; level 3 to 6: 400 before and 200 after; callout title: 300 after; code, table and image/media entry: 600 (the `ms` of a `unit`, or a `before` hold when the block is read as text). A hold or unit is `round(H * pause-scale)` ms; holds that come to 0 are not emitted.
- `reading.pause-scale` (0 to 2, default 1) multiplies every `P - 1` and every H. `0` turns pauses off; `2` doubles them.

All factors above are constants in the vectors. A client MAY NOT change them; users change `wpm`, `chunk`, `pause-scale` and `ramp`. The `delay` stored in a token is the delay at the user's base wpm, chunk 1 and no ramp.

### 3.4 Speed ramp

With `reading.ramp` on, the effective wpm of the token at position `i` after the last resume is `wpm0 + (wpmMax - wpm0) * min(1, i / 120)` (linear, then hold; a float, not rounded), where `wpm0` is the user's wpm and `wpmMax = max(wpm0, min(900, rampMax))` with `rampMax` = `reading.ramp-max`, or `wpm0 * 1.5` when it is 0 (the default is 375 at 250 wpm). `i` counts reading tokens (not markers, holds or units) and resets to 0 only after a pause or seek longer than 10 s, not after punctuation. Ramp applies to RSVP and Paced; TTS has its own rate (§9).

### 3.5 Progress and time left

`progress = read / total` over **reading** tokens only (markers, units and skipped blocks do not count); `read` is the count of reading tokens in segments before the first unread segment. `timeLeft` is the sum of the `ms` of the remaining steps (`Timeline` from the first unread segment, at the current wpm, chunk and ramp index; holds and units included), shown rounded up to 10 s under 10 minutes and to whole minutes above (the boundary is 600000 ms). "~3 min"; it is a plan, not a promise, and the label never says "exact".

### 3.6 Language

The model receives a `lang` string (the client resolves frontmatter `lang`, else the book's language setting). It never calls a service and never detects language: `pt*` picks the Portuguese abbreviation list, everything else the English one. The lists are in `go/reading` and pinned by the vectors (`Dr.`, `Sr.`, `etc.`, `p.ex.` and more in pt; `Mr.`, `Dr.`, `e.g.`, `i.e.`, `vs.` and more in en). Quotation marks and bracket sets are the same in every language. Scripts without spaces are handled per word (§3.1), not per language.

### 3.7 Addresses and resume

A block's `path` is its index path in the render tree: `[3]` is `doc.c[3]`, `[4, 1, 0]` is block 0 of item 1 of list `doc.c[4]`, a quote, callout or expanded embed adds the child index, and a callout title is `[i, -1]`. `hash` is the 32-bit FNV-1a of the block's plain text in UTF-8, as 8 lower-case hex digits. Only blocks that produce segments are addressable (they form `Plan.Blocks`, in document order, each with its segment range).

A **resume anchor** is `{path, hash, offset}` where `offset` is the UTF-16 offset of the first unread token in that block (0 for a hold, unit or marker). Resolve it on a new plan, first match wins, returning the step and the segment index:

1. the block at `path` with the same `hash`;
2. else the first block (document order) with the same `hash`;
3. else the block at `path` whose `hash` differs (it was edited), with `offset` clamped to its plain-text length;
4. else the nearest preceding block (the last block whose path sorts before the anchor's, comparing integer by integer, a prefix first), landing on its first segment;
5. else segment 0.

In steps 1 to 3 the landing segment is the block's first segment when `offset` is 0, else its first token with `start >= offset`, else the first segment after the block.

### 3.8 Vectors

`spec/vectors/reading/`: `tokens.cases.json` (tree in, segments out: Unicode, CJK, hyphen, abbreviations, attached punctuation), `blocks.cases.json` (§4 rules), `orp.cases.json`, `delay.cases.json` (wpm, scale, ramp, kinds, holds), `eta.cases.json` (timeline, chunks, progress, time left) and `resume.cases.json` (the five resolution steps), with schemas and a README. Go reference in `lumi-spec` (`go/reading`, generated cases by `go/cmd/genreading`), TS port in `web-client/src/lib/reading/`, Swift port in LumiKit, Go port in `tui-client/reading/`; each is held to the vectors, like `ops`. Input trees are LFM render trees; an `embed` of kind `note` carries `c` (its expanded blocks) when the client expanded it, else it is skipped.

## 4. Blocks

| Block | Paced and Focus | RSVP | TTS |
|---|---|---|---|
| `heading` | read; holds (§3.3); scroll lands it at the top; a chip "Seção 3 de 9" | shown whole, then hold, then continues | read; `1` second of silence before level 1 and 2 |
| `para`, `list`, `quote` | read normally; list markers are `marker` tokens, shown but never spoken | markers skipped; item end is a soft break | markers spoken as "item" only if `reading.tts.list-cues` |
| `code` | **one unit**: the block is lit whole and a hold of 600 ms runs; the pacer then jumps to the next block. `reading.code`: `unit` (default) is this row, `read` tokenises it at `code` speed with a 600 ms hold first, `skip` emits nothing | a single frame `‹código: <lang>, N linhas›`, then continues; pressing `Enter` opens it in Paced | `‹bloco de código, N linhas›` |
| `table` | one unit like code; the pacer lights the header row and the first body row, then jumps on; `Enter` steps by row | frame `‹tabela: R × C›` | header cells and a count; rows only when `reading.table = read` |
| math (`code` lang `math`, inline `$…$`) | a `math` token read whole at `math` speed; display math is a unit | frame `‹fórmula›` | `‹fórmula›` |
| `embed` image/video | shown as the pacer reaches it; hold 600 ms; alt text is the speech/RSVP text, else `‹imagem›` | `‹imagem: alt›` | alt text, else `‹imagem›` |
| `embed` note (transclusion) | read inline as part of the flow, framed by a left rule; cycle chips are skipped | read inline | read inline, announced "trecho de <título>" |
| `callout` | title is read first, body follows; folded callouts are **not** opened and read as the title only | title then body | `<tipo>: <título>` then body |
| `link`, `wikilink` | display text; `Enter` while paused follows it; `Esc` returns to the exact token | display text | display text; the target is never spoken |
| `fnref`, `footnotes` | reference marks skipped; the footnotes block is a section read last, off by default | skipped | skipped |
| `hr`, `frontmatter`, comments | skipped | skipped | skipped |
| `kanban`, `canvas`, `lumi-view` notes | not supported in v1: the view stays Reading; the command says "esta nota não tem texto corrido" | same | same |

Skipped and unit blocks never count in `progress`. A note with no reading tokens shows an empty state in the same voice as DESIGN-LANGUAGE §6.9.

## 5. Position and history

- A **position** is the resume anchor of §3.7 plus `{mode, wpm, at}`. It is saved at most every 2 s while reading, and on pause, mode change, close and `visibilitychange`.
- **Never in the note.** No frontmatter write, no sidecar in the book, so git, search and sync are unaffected and a read-only or sealed book works the same.
- **Per device.** Web: IndexedDB `lumi-reading`, key `(server, account, vault, note)`. Apple: `Application Support/lumi/reading/`. TUI: `<UserCacheDir>/lumi/reading/<vault>.json`. Positions hold ids and offsets, never note text.
- A position is **not** synced through the server (decision 2): reading is private by default, and syncing a "last read" leaks activity to book admins in a shared book.
- Sign-out, `session.ended` and `vault.revoked` wipe positions with the replicas (LGPD), as in the offline rules. Settings → Privacidade has "Apagar histórico de leitura".
- Opening reading mode on a note with a saved position offers "Continuar de onde parou (3 min atrás)" on a one-line pill; `Enter` continues, `Esc` starts at the top. It never jumps without asking.
- The anchor survives edits by §3.7. Reading is read-only: it joins the note through a **read ticket** on web and Apple, never an edit session, so it never touches the CRDT.

## 6. Keys and commands

New context `reading` (short `Rd`), active while a reading mode is open; `Esc` leaves it. Contexts `reader` and `preview` keep every key not listed here.

**Entry**: `:ler` (and `:read`), palette "Ler com foco", `Space v r` (`reading.enter`; group `v` = "ver", shared with SPEC-SLIDES `Space v f`), toolbar button, deep link `lumi://open?...&read=1`. The mode picked last is reused; inside the mode `1`..`4` pick Focus, RSVP, Follow, Paced (a prefix and a leaf on the same keys would be ambiguous, so there is no `Space v r 1`). `h` and `l` both map to `reading.sentence`; only the unit differs per mode.

| keys | command | label |
|---|---|---|
| `Space` | `reading.toggle` | pausar / retomar |
| `Esc`, `q` | `reading.exit` | sair |
| `j`, `k`, `<Down>`, `<Up>` | `reading.sentence` n=±1 | frase seguinte / anterior (in Paced: guided scroll by line) |
| `l`, `h`, `<Right>`, `<Left>` | `reading.sentence` n=±1 | frase seguinte / anterior (RSVP: word) |
| `]` `]`, `[` `[` | `reading.section` n=±1 | seção seguinte / anterior (headings) |
| `}` `{` | `reading.paragraph` n=±1 | parágrafo seguinte / anterior |
| `+`, `=` / `-` | `reading.wpm` d=+25 / -25 | mais / menos palavras por minuto |
| `1` to `4` | `reading.mode` | Foco, RSVP, Voz, Ritmo (no counts in this context) |
| `s` | `reading.tts.toggle` | ligar a voz |
| `b` | `reading.bionic.toggle` | ênfase biônica |
| `r` | `reading.ramp.toggle` | rampa de velocidade |
| `gg` / `G` | `reading.seek` | início / fim |
| `Enter` | `reading.open` | follow the link, open the code or table unit, or show the context |
| `a` `s` | `reading.ai.summary` | resumo da seção (only when AI is on, §10) |
| `?` | `help.open` | ajuda |

Checks against SPEC-KEYMAP: `Space` is the leader everywhere else; in `reading` it is pause, the same exception the show mode uses in SPEC-SLIDES (deliberate exception **E13** in SPEC-KEYMAP §5: the leader is suspended while a reading mode is open and returns on `Esc`; `Space Space` is **not** bound in `reading`, the palette is ⌘K on web and Mac or `Esc` then `Space Space`; digits are modes, there are no counts, and `-` is wpm down instead of the explorer). `f`/`F` stay hint mode, `h/j/k/l` keep their reader sense (line and sentence moves), `q` closes like it does in `reader`. `+`/`=` are free in `reader`; `-` is `explorer.open` there and is taken over in `reading` (E13). `a s` is deliberately not `Space a s` (AI summarise) because `Space` is paused; the leader entry remains available through the palette. Bare `p`, `m`, `z` (Focus's keys) are not taken. The mouse keeps pace: click a sentence to move there, wheel scrolls without losing the anchor, and a click on the progress bar seeks.

The legend line shows `espaço pausa · h/l frase · +/- ppm · s voz · esc sair`. Which-key lists the rest. Keymap rows, `reading` vectors and the ex commands (`:ler`, `:ppm 300`, `:ler rsvp`) are added to `bindings.json`, `keymap.cases.json` and SPEC-KEYMAP §4 in the same commit that lands each wave.

## 7. Motion

Following DESIGN-LANGUAGE §6 and §7. The reading modes add no new spring.

- **Focus**: the lit sentence is a highlight on `opacity` of the rest (dim to 0.35, never below the contrast floor of §8). Moving to the next sentence cross-fades dim and light on `gentle`; the page follows with a guided scroll on `glide` that keeps the lit sentence at 38 % of the viewport height. Scroll is a `transform`, never a layout write; one `getBoundingClientRect` per sentence, read before the change.
- **RSVP**: the word swaps without animation (a motion on every word costs more than it helps). The axis ticks and the ORP tint are static. Between a pause and the resume, the word fades in over `fade` (140 ms). The progress bar width uses `transform: scaleX` on `soft`, updated at most every 250 ms.
- **Follow**: the spoken span is lit with a `fade` cross; the line scrolls like Focus.
- **Entry and exit**: the chrome (sheet, toolbar, margin) hides like zen (§9) on `gentle`; the open sheet pops on `bouncy` because the user commanded it; exit is `exit` 120 ms.
- **Reduce Motion (reduzido)**: no transforms. Focus becomes a static background tint on the sentence with a dissolve at most 100 ms; scrolling is an instant jump to the lit sentence; the progress bar is a width change with a dissolve. RSVP and Paced keep their **timing** (it is the feature, not an animation) and never stop. The `suave` level uses travel × 0.4 and no overshoot.
- **Attention budget** (§6.11): at most the lit sentence and the progress bar move at once. A hidden tab pauses the timer and the animation; reading resumes only on a key press, never on its own.
- **Idle**: a paused session schedules no frames and no timers (PERF-BUDGETS §3.1).

## 8. Accessibility

- **Screen readers**: the note is never replaced. Reading mode is an overlay on the real DOM (web) or text view (Apple) with `aria-live="off"`; the lit sentence is announced only on explicit navigation (`h`/`l`), never at the pacer's speed. RSVP exposes the whole current sentence as a visually hidden live text updated per sentence, and a "Pausar" button first in focus order. With VoiceOver or NVDA detected, `reading.mode` defaults to Focus, and the pacer starts paused.
- **Dyslexia options** (all in settings, none on by default): font set (OpenDyslexic or Atkinson Hyperlegible, bundled, not fetched), letter spacing, word spacing, line height up to 2.4, left-aligned text, a line mask that shows 3 lines, and a sentence tint instead of dimming.
- **Contrast**: dimmed text stays at least 4.5:1 against the page in every theme (the dim is a tint toward the background, not an opacity of the text colour, so the floor is checked per theme, DESIGN-LANGUAGE §2.4). The ORP colour has 3:1 against the page and is never the only cue: the axis ticks mark it too.
- **Photosensitivity**: no flashing; the highest swap rate is `wpm 900` chunked to 4, below 3 changes per second of the same position.
- **Speed limits**: wpm range 60 to 900, step 25; the first use starts at 200 and the ramp is off, with the calibration in §11.
- **Keyboard only** is complete (§6); every control has a `title`/label and the mouse is optional.

## 9. Text to speech

| Client | Engine | Spans | Notes |
|---|---|---|---|
| Web | Web Speech API (`speechSynthesis`) | `boundary` events with `charIndex` where the voice gives them, else the §3.3 timer scaled to the rate | local voices only by default (`localService`); remote voices need `reading.tts.remote` and show a one-line warning that the browser may send text to its vendor |
| Mac | `AVSpeechSynthesizer` | `willSpeakRangeOfSpeechString` | on-device system voices; Personal Voice is never used |
| TUI | none by default | none | `reading.tts.command` MAY name a command (`say`, `espeak`); a sentence is passed on stdin, never on the command line, and spans follow the sentence timer |

Rules: speech is queued **per sentence** (never the whole note), so a seek cancels one utterance and the lit span resyncs at each sentence start; a heading, a code or a table placeholder uses §4's text; the rate is `reading.tts.rate` (0.6 to 2.0, default 1.0) and shows the equivalent wpm for the chosen voice, measured on the first 3 sentences of that session; the voice defaults to the one matching the language hint (§3.6). Speech never starts without a key press and stops on tab hide, sign-out and `session.ended`. Privacy: no text, voice name or rate leaves the device through lumi; the server sees nothing. The browser or OS engine is the user's choice; lumi states that in Settings → Privacidade.

## 10. AI assist (optional)

Per `docs/SPEC-AI.md`; hidden when AI is not configured (no upsell). Two actions, both **read-only** and shown in the side pane, never written into the note without an explicit "Inserir como nota" (an ordinary `ga` proposal):

- **Resumo da seção** (`a s`): the text of the current section.
- **Explicar o trecho** (`a e` on a selected sentence or the lit one): a short explanation or definition.

Requirements: the call uses the user's configured runtime and the §5 consent ledger of SPEC-AI (`ai_policy` and a per-provider consent); sealed books are on-device only; the request carries the section text and nothing else, no position, no history and no counters; the answer is not stored by lumi. Reading position and speed are never inputs to AI. Without consent the key shows the once-per-session line "IA não configurada · :settings ia".

## 11. Settings (new `reading.*` rows)

Rows follow `spec/settings/registry.yaml` (`lumi-settings/1`, version 2, `since: 2`). They live under **Aparência → Leitura**: the section list of SPEC-SETTINGS §2 does not change, a group is added to `appearance`. Registry ids carry their section (a tested rule), so the ids below are `appearance.reading.<name>` in the registry (`reading.mode` is `appearance.reading.mode`, `reading.tts.rate` is `appearance.reading.tts.rate`); the short names are used in prose. The hidden gate `reading.enabled` (§14) is the row `appearance.reading.enabled` with `hidden: true`: no screen, search or palette shows a hidden row. All are `device` scoped unless noted; `platforms` shows who reads them.

| id | type, default | values | platforms |
|---|---|---|---|
| `reading.mode` | enum, `focus` | `focus rsvp follow paced` | all |
| `reading.wpm` | int, 250 | 60 to 900, step 25 | all |
| `reading.chunk` | int, 1 | 1 to 4 | web, apple, tui |
| `reading.pause-scale` | float, 1.0 | 0 to 2, step 0.25 | all |
| `reading.ramp` | bool, false | | all |
| `reading.ramp-max` | int, 375 | 100 to 900 | all |
| `reading.bionic` | bool, false | | web, apple |
| `reading.bionic-strength` | float, 0.5 | 0.3 to 0.7 | web, apple |
| `reading.orp-color` | enum, `accent` | `accent warm cool none` | web, apple, tui |
| `reading.focus-dim` | float, 0.35 | 0.2 to 0.6 | web, apple |
| `reading.focus-unit` | enum, `sentence` | `sentence paragraph line` | web, apple, tui |
| `reading.code` | enum, `unit` | `skip unit read` | all |
| `reading.table` | enum, `unit` | `skip unit read` | all |
| `reading.font` | enum, `prose` | `prose dyslexic hyperlegible` | web, apple |
| `reading.line-mask` | bool, false | | web, apple |
| `reading.tts.voice` | string, `auto` | platform voice id | web, apple, tui |
| `reading.tts.rate` | float, 1.0 | 0.6 to 2.0 | web, apple |
| `reading.tts.remote` | bool, false | | web |
| `reading.tts.list-cues` | bool, false | | web, apple |
| `reading.tts.command` | string, empty | | tui |
| `reading.confirm-resume` | bool, true | | all |

Labels and help are pt-BR and English in the registry; ids are never translated. Changes apply instantly, even mid-session (the engine re-plans from the next token).

## 12. Per client

| Capability | Web | Mac | TUI |
|---|---|---|---|
| Focus (sentence lit, guided scroll) | yes | yes | **paging**: the lit sentence is bold, the rest faint, the page turns by sentence |
| RSVP with ORP axis | yes | yes | yes, centred line, ORP coloured; the simple RSVP the owner asked for |
| Paced | yes | yes | no (Focus paging covers it) |
| Follow (TTS) | Web Speech | AVSpeechSynthesizer | optional external command |
| Bionic, dyslexia font, line mask | yes | yes | no (terminal font) |
| AI summary / explain | yes | yes | yes (`a s`) |
| Positions | IndexedDB | files | cache JSON |

The TUI uses REST only and no motion beyond a tick that schedules at the chunk delay; it draws no frames while paused. Under `--reduce-motion` the TUI behaviour is unchanged (it has no transforms).

## 13. Performance

Additions to PERF-BUDGETS §3.

| Metric | Budget |
|---|---|
| Tokenize a 200 KB note (pure model) | p95 ≤ 25 ms web, ≤ 20 ms Mac, ≤ 40 ms TUI; O(note) once, then O(changed blocks) on edits (reading is read-only, but the note may change underneath) |
| Reading-mode open on a 20 KB note | ≤ 120 ms p75 (same as note open) |
| RSVP tick drift | each token fires within ±8 ms of its planned time (a monotonic clock, re-anchored per token, never `setInterval`) |
| Focus sentence change | one frame at p95 ≤ 8.3 ms on 120 Hz; no layout read in the loop |
| Bundle | the reading code is a lazy chunk, ≤ 12 KB gzip, no new dependency; the dyslexic font is loaded only when selected |
| Idle | paused or hidden: 0 frames, 0 timers |
| Memory | token list ≤ 40 bytes per token on web; nothing kept after exit |

## 14. Rollout

| Wave | Content |
|---|---|
| R0 | spec, vectors (§3.8), the pure model in Go/TS/Swift/Go-TUI, the `reading` keymap context, settings rows, entry command, Paced on web with the pill and position storage |
| R1 | Focus and RSVP (ORP axis, chunks, ramp, progress, time left), Reduce Motion, accessibility options, Mac parity, TUI RSVP and paging |
| R2 | Follow (TTS) on web and Mac, TUI external command, sentence resync, bionic |
| R3 | AI summary and explain, section chips, deep link, calibration, Playwright and offscreen captures |

Each wave ships behind `reading.enabled` (hidden setting) until its vectors pass on every client it targets.

## 15. Tests

- Vectors in §3.8 pass in Go, TS, Swift and the TUI port, with the same JSON files (a drift test in each repo, like `ops`).
- Property tests: the sum of token delays equals the ETA; no chunk crosses a sentence end; ORP index is always within the token; resolving an anchor on an unchanged tree returns the same token.
- Web: Playwright for mode entry, `Space` pause, `h/l` moves, `+/-` wpm, a 300-word run timed within drift, Reduce Motion capture (0 transforms, dissolves ≤ 100 ms), the leader returning on `Esc`, and a position surviving reload; axe checks on the overlay; the hard-coded-copy lint covers new copy. Apple: LumiUI offscreen renders of each mode; `L10nTests` parity. TUI: goldens for RSVP and the Focus page, and `i18n` parity.
- Security and privacy: positions wiped on sign-out; TTS never starts without a key press; AI calls blocked without consent (SPEC-AI vectors).

## Owner decisions

Decided 2026-12-06: the owner accepted every recommended option below. Each item is normative as recommended; the alternatives are kept for the record.

1. **The model is pinned by vectors.** Recommended: the ORP table, the punctuation factors and the holds of §3 are normative constants in `spec/vectors/reading/`; clients cannot tune them, only `wpm`, `chunk`, `pause-scale` and `ramp`. Alternative: leave the constants per client. Changing a constant later breaks parity and every saved ETA.
2. **Where positions live.** Recommended: device-local only; never in the note, never synced through the server (§5). Alternative: sync positions through the account store. It adds cross-device resume, but a "last read" per note becomes server data and visible to admins in shared books.
3. **Which voices TTS may use.** Recommended: local on-device voices only by default; browser voices that stream to a vendor need an explicit setting with a warning (§9). Alternative: allow every voice by default, which is nicer and leaks text to a third party.
4. **Reading entry key.** Recommended: `Space v r` and `:ler`; `v` is the "ver" group shared with slides. Alternative: a bare `R`.
5. **Code and tables.** Recommended: units, not read word by word (§4). Alternative: read them as prose by default.
6. **TUI Focus.** Recommended: paging by sentence, not guided scroll. Alternative: no Focus on the TUI.
7. **Dyslexia fonts.** Recommended: bundle OpenDyslexic and Atkinson Hyperlegible (SIL OFL), loaded on demand. Alternative: system fonts only.
