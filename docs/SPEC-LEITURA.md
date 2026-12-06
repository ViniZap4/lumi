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

Walk `doc.c` in document order. Each block yields `segments`; each reading segment holds `tokens`.

- A **token** is `{text, start, end, kind, path}`: `text` is the display text, `start`/`end` are UTF-16 offsets in the block's plain text, `path` is the block's address (§3.7), `kind` is `word | number | punct | code | math | marker`.
- Split inline text on Unicode whitespace. Keep attached punctuation on the word (`"fim."` is one token) so the pause rule can read it. Hyphen and slash do not split (`state-of-the-art` stays one token) unless the token is longer than 14 graphemes, where it splits after the hyphen.
- Lengths and indexes count **grapheme clusters**, not code units.
- Inline formatting (`strong`, `em`, `mark`, links, wikilinks) does not change tokens. A link or wikilink yields its display text (alias, else target); the `path` keeps the link so Enter can follow it (§4.6). A `tag` reads as its text without `#`.
- CJK, Thai and other scripts without spaces: split per grapheme cluster, **chunked** by `reading.chunk` (default 1; RSVP of such scripts SHOULD use 2 to 3). Language hint rules in §3.6.
- `br` ends a token and sets a soft pause (§3.3).

### 3.2 ORP and chunks

The ORP is the letter the eye lands on. For a token of `n` graphemes, **after removing leading punctuation** (`"`, `(`, `[`, `¿`, `¡`, `«`, bullets):

| n | orp index (0-based) |
|---|---|
| 1 | 0 |
| 2 to 5 | 1 |
| 6 to 9 | 2 |
| 10 to 13 | 3 |
| 14 and up | 4 |

The index is returned relative to the token's `text` (leading punctuation counted back in). RSVP draws the token so that the ORP grapheme sits on a fixed vertical axis; the ORP is tinted (`reading.orp-color`) and a faint tick above and below marks the axis.

A **chunk** is 1 to `reading.chunk` consecutive tokens (default 1, max 4) shown together. A chunk never crosses a sentence end, a heading, a block boundary, or a token with a pause class of `comma` or higher; its ORP is the ORP of its longest token, and the chunk is placed by that grapheme. Chunk delay is the sum of its token delays divided by `chunk size` scaling of 0.85 per extra token (reading two words at once is not twice as fast to the eye).

### 3.3 Delay per token

`base = 60000 / wpm` ms per word, rounded to an integer after all factors. `delay = round(base * L * P) + H` where:

- **L, length factor**: `1 + 0.04 * max(0, n - 6)`, capped at 1.6. A `number` token uses `1.3`. A `code` or `math` token uses `1.8` and is shown whole.
- **P, punctuation factor**, from the last grapheme of the token (closing quotes and brackets are ignored):

| class | marks | P |
|---|---|---|
| none | | 1.0 |
| clause | `,` `;` `:` `–` `—` | 1.5 |
| sentence | `.` `!` `?` `…` | 2.2 |
| soft break | `br`, end of a list item, end of a table row | 2.4 |
| paragraph | end of `para`, `quote`, `callout` body | 3.0 |

  An abbreviation list (`Dr.`, `Sr.`, `etc.`, `p.ex.`, `e.g.`, single capital + `.`) per language downgrades `sentence` to `none`. A decimal point inside a number is not a mark.
- **H, hold**: a fixed addition in ms for structure, independent of wpm: heading level 1 or 2: 700 before and 400 after; level 3 to 6: 400 before and 200 after; code block entry: 600; table, math, image entry: 600; callout title: 300. Holds are returned as `{kind:"hold", ms, before|after}` segments, not folded into a token, so they can be shown as a still frame.
- `reading.pause-scale` (0 to 2, default 1) multiplies every P excess (`P - 1`) and every H. `0` turns pauses off; `2` doubles them.

All factors above are constants in the vectors file. A client MAY NOT change them; users change `wpm`, `chunk`, `pause-scale` and `ramp`.

### 3.4 Speed ramp

With `reading.ramp` on, the effective wpm of the token at position `i` after the last resume is `wpm0 + (wpmMax - wpm0) * min(1, i / 120)` (linear, then hold), where `wpm0` is the user's wpm and `wpmMax` is `reading.ramp-max` (default `wpm0 * 1.5`, never above 900). `i` resets to 0 only after a pause or seek longer than 10 s, not after punctuation. Ramp applies to RSVP and Paced; TTS has its own rate (§9).

### 3.5 Progress and time left

`progress = readTokenIndex / totalTokens` over **reading** tokens only (skipped blocks do not count). `timeLeft = sum(delay)` of the remaining tokens at the current wpm and ramp state, rounded up to 10 s under 10 minutes and to whole minutes above. Time left is shown as "~3 min"; it is a plan, not a promise, and the label never says "exact".

### 3.6 Language

The model reads the note's language from frontmatter `lang` when present, else from the book's language setting, else from a light script check (CJK, Thai, Latin). It never calls a service. The language picks the abbreviation list and the quotation marks; unknown languages use the Latin rules.

### 3.7 Addresses and resume

A block's `path` is its index path in the render tree (`[3, 1, 0]`) plus a 32-bit FNV-1a hash of its plain text. A **resume anchor** is `{path, hash, offset}` where `offset` is the UTF-16 offset of the first unread token in that block.

Resolve an anchor on a new tree: (1) the block at `path` with the same hash: use `offset`; (2) else the first block with the same hash (the note was reordered); (3) else the block at `path` if it exists and its hash differs: clamp `offset` to its length (the block was edited); (4) else the nearest preceding block that still exists; (5) else the start. The anchor never moves backwards across a heading when a later step is available.

### 3.8 Vectors

`spec/vectors/reading/`: `tokens.cases.json` (tree in, tokens out, with Unicode, CJK, hyphen and attached punctuation cases), `orp.cases.json`, `delay.cases.json` (wpm, chunk, scale, ramp, abbreviations, holds), `blocks.cases.json` (§4), `resume.cases.json` (the five resolution steps), `eta.cases.json`. Go reference in `lumi-spec` (`go/reading`), TS port in `web-client/src/lib/reading/`, Swift port in LumiKit, Go port in `tui-client/reading/`; each is held to the vectors, like `ops`.

## 4. Blocks

| Block | Paced and Focus | RSVP | TTS |
|---|---|---|---|
| `heading` | read; holds (§3.3); scroll lands it at the top; a chip "Seção 3 de 9" | shown whole, then hold, then continues | read; `1` second of silence before level 1 and 2 |
| `para`, `list`, `quote` | read normally; list markers are `marker` tokens, shown but never spoken | markers skipped; item end is a soft break | markers spoken as "item" only if `reading.tts.list-cues` |
| `code` | **one unit**: the block is lit whole and a hold of 600 ms runs; the pacer then jumps to the next block. A `reading.code` of `read` tokenises it at `code` speed (default `skip`) | a single frame `‹código: <lang>, N linhas›`, then continues; pressing `Enter` opens it in Paced | `‹bloco de código, N linhas›` |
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

**Entry**: `:ler` (and `:read`), palette "Ler com foco", `Space v r` (group `v` = "ver", shared with SPEC-SLIDES `Space v f`), toolbar button, deep link `lumi://open?...&read=1`. The mode picked last is reused; `Space v r` then `1`..`4` picks Focus, RSVP, Follow, Paced.

| keys | command | label |
|---|---|---|
| `Space` | `reading.toggle` | pausar / retomar |
| `Esc`, `q` | `reading.exit` | sair |
| `j`, `k`, `<Down>`, `<Up>` | `reading.sentence` n=±1 | frase seguinte / anterior (in Paced: guided scroll by line) |
| `l`, `h`, `<Right>`, `<Left>` | `reading.sentence` n=±1 | frase seguinte / anterior (RSVP: word) |
| `]` `]`, `[` `[` | `reading.section` n=±1 | seção seguinte / anterior (headings) |
| `}` `{` | `reading.paragraph` n=±1 | parágrafo seguinte / anterior |
| `+`, `=` / `-` | `reading.wpm` d=+25 / -25 | mais / menos palavras por minuto |
| `1` to `4` | `reading.mode` | Foco, RSVP, Voz, Ritmo |
| `s` | `reading.tts.toggle` | ligar a voz |
| `b` | `reading.bionic.toggle` | ênfase biônica |
| `r` | `reading.ramp.toggle` | rampa de velocidade |
| `gg` / `G` | `reading.seek` | início / fim |
| `Enter` | `reading.open` | follow the link, open the code or table unit, or show the context |
| `a` `s` | `reading.ai.summary` | resumo da seção (only when AI is on, §10) |
| `?` | `help.open` | ajuda |

Checks against SPEC-KEYMAP: `Space` is the leader everywhere else; in `reading` it is pause, the same exception the show mode uses in SPEC-SLIDES (§5 deliberate exception **E-R1**: the leader is suspended while a reading mode is open and returns on `Esc`; `Space Space` still opens the palette after 300 ms of the pair). `f`/`F` stay hint mode, `h/j/k/l` keep their reader sense (line and sentence moves), `q` closes like it does in `reader`. `+`/`-` do not collide in `reader`. `a s` is deliberately not `Space a s` (AI summarise) because `Space` is paused; the leader entry remains available through the palette. Bare `p`, `m`, `z` (Focus's keys) are not taken. The mouse keeps pace: click a sentence to move there, wheel scrolls without losing the anchor, and a click on the progress bar seeks.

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

Rows follow `spec/settings/registry.yaml` (`lumi-settings/1`, version bump, `since: 2`). They live under **Aparência → Leitura**: the section list of SPEC-SETTINGS §2 does not change, a group is added to `appearance`. All are `device` scoped unless noted; `platforms` shows who reads them.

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
| `reading.code` | enum, `skip` | `skip unit read` | all |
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

Status 2026-12-06: the recommended options below are adopted as defaults until the owner reviews them. The first three are hard to reverse once vectors and clients ship.

1. **The model is pinned by vectors.** Recommended: the ORP table, the punctuation factors and the holds of §3 are normative constants in `spec/vectors/reading/`; clients cannot tune them, only `wpm`, `chunk`, `pause-scale` and `ramp`. Alternative: leave the constants per client. Changing a constant later breaks parity and every saved ETA.
2. **Where positions live.** Recommended: device-local only; never in the note, never synced through the server (§5). Alternative: sync positions through the account store. It adds cross-device resume, but a "last read" per note becomes server data and visible to admins in shared books.
3. **Which voices TTS may use.** Recommended: local on-device voices only by default; browser voices that stream to a vendor need an explicit setting with a warning (§9). Alternative: allow every voice by default, which is nicer and leaks text to a third party.
4. **Reading entry key.** Recommended: `Space v r` and `:ler`; `v` is the "ver" group shared with slides. Alternative: a bare `R`.
5. **Code and tables.** Recommended: units, not read word by word (§4). Alternative: read them as prose by default.
6. **TUI Focus.** Recommended: paging by sentence, not guided scroll. Alternative: no Focus on the TUI.
7. **Dyslexia fonts.** Recommended: bundle OpenDyslexic and Atkinson Hyperlegible (SIL OFL), loaded on demand. Alternative: system fonts only.
