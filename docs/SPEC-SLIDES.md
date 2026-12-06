# lumi slides: a note as a presentation

- Status: **normative** for the web, Apple and TUI clients and the server. Written 2026-12-06 from the "Apresentação" item of `docs/BACKLOG.md`. Open decisions are listed at the end and need the owner.
- Extends `docs/SPEC-LFM.md` (§2.2 frontmatter split, §4 reserved syntax, render tree), `docs/SPEC-PARTE2.md` (note views), `docs/SPEC-KEYMAP.md` (contexts, allocation), `docs/DESIGN-LANGUAGE.md` (§6 motion, §7.4 Reduce Motion v2, §10 porting table), `docs/PERF-BUDGETS.md` and `docs/SPEC-ESPELHO-SELADO.md` (publish mirrors).
- Keywords MUST / SHOULD follow RFC 2119.

## 0. TL;DR

1. A slide deck is a **plain markdown note** with `lumi-view: slides` in its frontmatter. Nothing is stored apart from the text; git, search, sync and every other tool keep working (§1).
2. Slides are separated by a **thematic break alone on its line** (`---`, `***`, `___`), only in a note that opted in. Headings never split by default; a per-deck `slides-split` key can choose them (§2).
3. Directives live in **HTML comments** (`<!-- slide: ... -->`, `<!-- notes: ... -->`), which every other markdown tool ignores (§3).
4. Slides render through the **shared LFM render tree**. Slides never add syntax; a renderer that does not know slides still shows a valid note (§4).
5. Live blocks (Kanban, Canvas, later charts and sheets) appear **read-only** through transclusion (§5).
6. Motion uses the named springs and shared-element transitions, and collapses to dissolves under Reduce Motion (§6).
7. The presenter view is a **read-only follower**. It never writes to the CRDT; its slide index is ephemeral awareness state (§7, §10).
8. Export is print CSS (PDF) and a static HTML file; an optional publish-mirror route needs the same consent as any publication (§9).

## 1. What exists today

| Piece | Where | Behaviour |
|---|---|---|
| Note view registry | `web-client/src/lib/note-views.ts` (`registerNoteView`, `noteViewSpec`, `viewsFor`) | A view has an `id` and a label, and `viewsFor` lists the views that match a note. Kanban and Canvas are registered views with a Source switch (`docs/SPEC-PARTE2.md`). |
| `lumi-view` key | `docs/SPEC-OPS.md` (a mind map is `lumi-view: mindmap`), `docs/SPEC-PROJECTS.md` (`lumi-view: table`) | A frontmatter key picks the note view. Unknown values fall back to Reading. |
| Frontmatter split | `docs/SPEC-LFM.md` §2.2 | Frontmatter iff line 1 is exactly `---` with a closing fence. The server's rule wins. The render tree carries raw YAML in `doc.frontmatter`. |
| Thematic break | `docs/SPEC-LFM.md` (block rules, `blocks` vectors) | `---`, `***`, `___` render as `{"t":"hr"}`. A `---` under a paragraph line is a setext H2 underline, not a break. |
| Reserved syntax | `docs/SPEC-LFM.md` §4 | Forms reserved for later waves render as plain CommonMark until a spec version gives them meaning. |
| Motion | `docs/DESIGN-LANGUAGE.md` §6.1 (`vectors/motion/springs.json`), `web-client/src/lib/motion.ts` | Named springs `snappy`, `glide`, `bouncy`; shared-element transitions; Reduce Motion v2 (§7.4). |
| Transclusion | `web-client/src/lib/transclusion/` (`fragment.ts`, `expand.ts`, `host.svelte.ts`) | `![[nota#Título]]` and `#^id` embeds, depth 3, cycle chip, 20 per note. |
| Publish mirror | `server/internal/publish`, `web-client/src/public/` | Anonymous `/p/<slug>` and `/p/<slug>/n/<note>`; no token, no cookies, no Referer. |

No client has a slides view. The first thing that exists after this spec is a pure splitter shared by all clients (wave S0, §12).

## 2. Format

### 2.1 Opting in

A note is a deck iff its frontmatter has `lumi-view: slides`. Without it, `---` keeps its LFM meaning and the note is a normal note. The key is read from the raw YAML in `doc.frontmatter`; no new frontmatter parser is needed beyond the one that reads `lumi-view` for the other views. The note view registry gets one entry, `slides`, whose Source switch shows the markdown.

Other deck keys, all optional (§3.3): `slides-split`, `slides-theme`, `slides-transition`, `slides-size`.

### 2.2 Separators

Splitting runs on the **LFM block structure**, never on raw lines, so a `---` inside a code fence, an HTML block, a table or a blockquote can never split.

1. Take the render tree of the body (frontmatter already removed, §2.2 of LFM). Each top-level `hr` node ends a slide. `hr` inside a list item, blockquote or callout is not top level and does not split.
2. A `---` directly under a paragraph line is a setext H2 underline in CommonMark, so it does not make an `hr`. Authors MUST leave a blank line before a separator. Editors SHOULD show a lint hint ("separador colado ao parágrafo") on the line pair.
3. `***` and `___` also split. Marp and Advanced Slides use `---` by default, so `---` is what the clients insert.
4. Empty slides (two separators with nothing between, or only comments) are dropped. A deck of zero slides shows an empty state, not an error.
5. The leading slide is the content before the first separator. A trailing separator does not create an empty slide.

`slides-split` selects the rule per deck:

| value | meaning |
|---|---|
| `hr` (default) | thematic breaks only, as above |
| `h1`, `h2` | a new slide starts at every heading of that level (the heading belongs to the new slide); thematic breaks also split |
| `auto` | `hr` if the body has at least one top-level `hr`, else `h2` |

Heading splitting is opt-in because a normal note with headings would otherwise silently become a deck. Nested slides (Advanced Slides' vertical `--`) are not supported (§3.4).

### 2.3 Frontmatter versus separator

The ambiguity is only at the top of the file. The rule is LFM's: line 1 exactly `---` plus a closing fence is frontmatter; unclosed means the body starts with a thematic break (an empty first slide, dropped by §2.2.4). A deck author who wants a title slide before any content writes the frontmatter first, then the slide, and never relies on a bare leading `---`.

## 3. Directives

### 3.1 Per-slide comments

A top-level HTML comment (a block of its own) is a directive. It is invisible in Reading, Live and every markdown viewer.

```markdown
<!-- slide: bg=#0b0b10 transition=fade class=lead -->
<!-- notes: Remember the demo. Ask for questions. -->
```

- `slide:` takes `key=value` pairs separated by spaces; values with spaces are quoted. Known keys: `bg` (colour, or a vault image path), `transition` (§6.3), `class` (a theme class from the allow list), `align` (`start|center`), `fit` (`true|false`: scale a lone image or embed to the slide), `skip` (`true`: hidden from the show and from export, still in the note).
- `notes:` starts presenter notes. They run to the end of the comment, which MAY span lines, and also apply when written as the Marp/Obsidian block `Note:` (§3.4). Notes are plain text with inline LFM (no embeds).
- A directive applies to the slide that contains it. Unknown keys are ignored and kept. The planners that rewrite a slide MUST preserve comments.
- Directives never affect the note outside slides view; the vectors pin that Reading renders without them.

### 3.2 Fragments

A list item or block ending in `<!-- .fragment -->` is revealed one step at a time (`<!-- .fragment fade -->` names the effect: `fade`, `rise`). One keypress to advance reveals the next fragment before moving to the next slide. Fragments are an authoring aid only; export prints them all revealed.

### 3.3 Deck keys

| key | values | default |
|---|---|---|
| `slides-split` | §2.2 | `hr` |
| `slides-theme` | `auto` (follows the app theme), or one of the 12 themes by id | `auto` |
| `slides-transition` | `glide`, `fade`, `none` | `glide` |
| `slides-size` | `16:9`, `4:3`, `fluid` | `16:9` |

These are allow-listed in the frontmatter ops of `docs/SPEC-OPS.md` §(frontmatter keys) so `note.setMeta` can write them. Any other key is left alone.

### 3.4 Compatibility with Obsidian Advanced Slides and Marp

| Feature | Advanced Slides / Marp | lumi |
|---|---|---|
| `---` separator | yes | **supported** |
| `--` vertical slides (Advanced Slides) | yes | ignored (renders as text; a lint hint suggests `---`) |
| `<!-- slide: ... -->` (Advanced Slides) | yes | supported for the keys of §3.1; others ignored |
| `<!-- .element: class="fragment" -->` | yes | the `.fragment` form is supported; other `.element:` attributes are ignored |
| `Note:` block (reveal.js) | yes | supported as notes (to the end of the slide) |
| `<!-- _class: lead -->`, `<!-- _backgroundColor -->` (Marp local directives) | yes | `_class` and `_backgroundColor` map to `class` and `bg`; the rest are ignored |
| Marp front matter (`marp: true`, `theme`, `paginate`, `size`) | yes | `marp: true` is accepted as a deck marker when `lumi-view` is missing (the view is offered, not forced); `paginate` shows the slide number; `theme` and `size` are ignored |
| Marp `![bg left](img)` image directives | yes | ignored: the image renders as a normal image |
| Custom CSS, `<style>`, scripts, iframes | yes | **never** run; DOMPurify and the CSP still apply (SPEC-LFM, web `markdown.ts`) |
| `![[x.png|400|center]]` embed sizing | Obsidian | supported (LFM 1.1) |

The rule: a deck written for those tools opens as a readable deck, and a lumi deck degrades to a readable note in them. Ignored syntax is never deleted by an op.

## 4. Rendering

1. The deck view takes the body, runs the **shared splitter** (§2.2) and renders every slide from its own sub-tree of the LFM render tree. Web, Mac and TUI already map that tree; slides add no node types.
2. One slide is one scaled "stage" (`16:9` by default) with the prose stylesheet shared with the reader (`web-client/src/app.css`, Apple reader). Text scales with the stage, not with the window. `fit` and long content use a "shrink to fit down to 70 %, then scroll the slide" rule, so nothing is silently clipped.
3. Task checkboxes, callouts, tables, code (syntax highlighted), footnotes (collected on the slide that cites them) and math, where LFM has it, behave as in Reading, all read-only.
4. Headings are not auto-numbered. The first `h1` or `h2` of a slide is its title for the overview, the slide counter tooltip and the PDF outline.
5. Slides rendering is a **view of the same text**. The deck never keeps its own copy; the only state is the current slide index and the fragment step.

## 5. Live embeds

- `![[Board]]` of a Kanban note, `![[Desenho.canvas]]` and later chart or sheet blocks render as **read-only live views** inside the stage. They use the transclusion host (`web-client/src/lib/transclusion`, depth 3, cycle chip) and the registered note view's reader mode.
- They update as the underlying note changes (live edits, remote edits), without the remote-edit flash while presenting. They never take focus, never show an editor, and do not run `card.*`, `lane.*` or task toggles from a click in presenter or show mode.
- A board or canvas is fitted to the stage with `fit`. A canvas that cannot be legible at the stage scale shows a "abrir" affordance in the editor view only, never in the show.
- An embed the viewer cannot read (permission, sealed book, other server offline) renders the standard unavailable chip. The export (§9) prints a placeholder box with the embed's name, never fetches it silently.
- The 20 embed per-note limit counts per slide in the deck, because a slide is the unit on screen.

## 6. Motion

All values come from the one spring table (`DESIGN-LANGUAGE` §6.1, `spring.json`); slides define no new constants.

1. **Slide change:** the outgoing slide leaves on `snappy` (translate ≤ 4 % of the stage plus opacity); the incoming slide enters on `glide`. Total ≤ 220 ms on the key path.
2. **Shared elements:** an element with the same identity in two consecutive slides morphs instead of leaving and entering. Identity is, in order: the same `^id` block anchor; the same embed target; the same image source; the same heading text. The morph uses `glide` on transform and opacity only. At most 8 shared elements per transition; the rest fade.
3. `<!-- slide: transition=none|fade|glide -->` overrides `slides-transition` (§3.3). `none` is a hard cut.
4. **Fragments** reveal on `snappy`.
5. **Reduce Motion** (system or app setting, `data-motion="reduce"`): no transforms at all. Slide change is an opacity dissolve ≤ 100 ms (or a cut when `transition=none`), shared elements do not morph, fragments appear with the same dissolve. `suave` keeps the choreography with travel × 0.4 and no overshoot.
6. Nothing animates while idle (PERF-BUDGETS idle rule). A running timer in the presenter view updates its text once per second and is not an animation.
7. Mac uses the interpolating spring equivalents of the table; the TUI has no transitions (§8).

## 7. Presenter mode

- **Show:** one window with the current slide on the stage, fullscreen on request (§8.2). Controls auto-hide after 2 s of pointer rest and reappear on move.
- **Presenter view:** current slide, the next slide (or the next fragment), the notes of the current slide, a timer and the slide counter `n / total`. The timer counts up from the first slide change (or `Space`-less start button), supports a target duration (`slides-duration: 20m` in frontmatter, shown as remaining and tinted when over), pauses and resets from its own controls.
- **Two windows:** web opens the show in a second window with `window.open` from the presenter view, synced through `BroadcastChannel("lumi-slides:<book>:<note>")` carrying only `{index, step}`. Mac opens a second `NSWindow` on the other display when present. If the browser blocks the pop-up, the presenter view shows a "copiar link do show" button and the same sync works across windows of the same browser profile.
- **Notes** are never part of the show view, PDF or HTML export unless the user picks "com notas" (§9.2).
- **Resume:** the last index per note is a device setting (`slides.lastIndex`, SPEC-SETTINGS device scope) and is restored when the deck opens. It is clamped when the deck shrank.
- **Deep link:** `lumi://open?...&slide=3` and `#/b/<vault>/n/<note>?slide=3` open the deck at slide 3 (strictly validated integer).

## 8. Keyboard

### 8.1 Context

Slides is a note view, so its keys form a new keymap context **Slides** (`S`) in `docs/SPEC-KEYMAP.md` §2, allocated like Kanban and Canvas. The deck view is a Reading-class pane, so the Reading rules for `j`/`k` (scroll) are **overridden** in `S`: a slide is a page, not a scroll area. Collisions with the Reading table (`j`, `k`, `d`, `u`, `i`, `e`, `H`, `L`, `K`, `q`, `y`, `]]`) are resolved below; every other Reading and global key keeps its meaning.

| keys | context | command | label |
|---|---|---|---|
| `l`, `j`, `<Right>`, `<Down>`, `<PageDown>` | S | `slides.next` (a fragment first) | próximo |
| `h`, `k`, `<Left>`, `<Up>`, `<PageUp>` | S | `slides.prev` | anterior |
| `3` `l` | S | `slides.next` n=3 | counts |
| `g` `g`, `G` | S | `slides.first`, `slides.last` | primeiro, último |
| `<count>` `G` | S | `slides.goto` | ir para o slide |
| `o` | S | `slides.overview` (grid of all slides; `h/j/k/l` move, `<CR>` opens) | visão geral |
| `p` | S | `slides.present` (show in this pane, §7) | apresentar |
| `P` | S | `slides.presenter` (presenter view and second window) | modo apresentador |
| `t` | S | `slides.timer.toggle` (presenter view) | cronômetro |
| `n` | S (presenter) | `slides.notes.toggle` | notas |
| `<Esc>`, `q` | S | leave show or overview, else `note.close` as in Reading | sair |
| `i`, `e` | S | `note.edit` (as in Reading: opens Source) | editar |
| `<C-f>` fullscreen | see §8.2 | | |

`H`/`L` keep note history in Reading; in `S` they are unbound to avoid clashing with `h/l`. `d`/`u` half-page scroll is unbound in `S`. The row `gg` is chosen because the Reading `gg` already means "top".

### 8.2 Space and fullscreen

- **`Space` stays the leader.** Slide advance with `Space` (reveal.js, Advanced Slides) is not allocated in the deck view, because `Space Space` is the palette and `Space <key>` the which-key tree (SPEC-KEYMAP §3). The `l`/`j` pair plus `<Right>` and `<PageDown>` cover presenter clickers, which send `PageDown`/`PageUp`.
- **While presenting** (the show or presenter view is on screen, after `p`/`P`), the leader is suspended and `Space` advances and `Shift-Space` goes back, as every presentation tool does. `Esc` ends the show and gives `Space` back. This is the one entry for §5 of the keymap's "deliberate exceptions" (owner decision pending, Open decision 1).
- **Fullscreen** is `<F11>` on web and `⌃⌘F` on Mac (the platform keys), plus `Space v f` in the leader tree and `:fullscreen`; there is no bare letter, because `f`/`F` are hint mode (SPEC-KEYMAP "Hint mode") and `f` is a global layer key.
- Mouse and touch: click or tap the right 2/3 for next and the left 1/3 for previous, swipe on touch, a progress bar that seeks, and a visible "sair" button. Nothing is mouse-only.
- Palette entries and ex commands: `:slides`, `:present`, `:presenter`, `:overview`, `:goto N`. The change updates `SPEC-KEYMAP.md` and `spec/vectors/keymap` together, as that file requires.

## 9. Export

### 9.1 PDF

- A print stylesheet (`@media print`, `@page { size: 1280px 720px; margin: 0 }`) puts one slide per page with `break-after: page`, fragments revealed, directives hidden. The user picks "Exportar PDF" and the OS print dialog saves it; the web needs no server render. Mac prints through `NSPrintOperation` of the same views.
- Live embeds print as a **snapshot** of the current state, taken at export time. The PDF is a copy: it does not update after.
- The PDF outline is built from slide titles (§4.4) when the platform prints one.

### 9.2 Static HTML

- "Exportar HTML" produces **one self-contained `.html`**: inlined CSS, a small inlined script (keys, swipe, `BroadcastChannel`-free), images and attachments inlined as `data:` URIs up to a configurable budget (default 20 MB total), and embeds as snapshots. No network access, no external fonts, no analytics.
- "Com notas" adds the notes, and the file then says so in the filename (`deck.notas.html`) and a visible banner, because notes are often private.
- The script is the only script, shipped as a fixed string; the file declares its own CSP `default-src 'none'`.

### 9.3 Via the publish mirror (optional)

A deck that is a published note (`/p/<slug>/n/<note>`) is rendered by the anonymous reader. When the note carries `lumi-view: slides`, the public reader MAY show a **"Apresentar"** control that uses the same stage, keys of §8.1 (no leader there) and transitions, and no presenter notes, ever. It reuses the publish consent (`web-client/src/lib/publish.ts`): publishing the note already states that the text becomes public. Embeds of other notes are included only if those notes are inside the publish scope; others render the unavailable chip.

### 9.4 LGPD and sealed books

- Export writes a local file the user chose; nothing is uploaded. The export dialog says that the file leaves the book's access control.
- Notes (`notes:`) are excluded from every public route and from "publish" by default (the splitter strips them for the public reader).
- Sealed books (`docs/SPEC-ESPELHO-SELADO.md`): export is local and allowed for a member who can read; the publish route is refused, as for any sealed note.
- Agents (`lpk_` tokens) may read a deck, and `ai_policy` still gates what they see. Speaker notes are note text and follow the same taint rules.
- Public decks never send Referer or cookies, and load only same-origin assets (as `src/public/` does).

## 10. Collaboration

1. A deck is an ordinary CRDT note. A collaborator editing the text changes the splits live; the show re-splits on the next transaction, keeps the current slide by **content anchor** (the slide's first `^id`, else its title, else the index), and never jumps while a transition is running.
2. **The presenter view and the show never write.** They hold a read ticket (`mode: "read"`) or the already-open read session and never send a doc-changing update. Local state (index, step, timer) is not stored in the note.
3. **Follow mode:** a presenter MAY broadcast the slide index as ephemeral awareness state (`{slide, step, mode: "presenting"}` on the existing awareness channel, CRDT protocol §4.5). Other members opening the deck see a "seguir apresentador" chip; "seguir" syncs their index, any manual navigation leaves follow mode. Awareness is never persisted, and leaving the session clears it.
4. The presenter's view is hidden from people without `note.read`. Awareness carries no notes text.
5. Deck edits made from slides (insert separator, move slide, set a directive) are `lumi-ops/1` ops over the text: `slides.split`, `slides.move`, `slides.setDirective`, `slides.delete` (names pending the op registry), each a minimal ranged edit with origin `lumi:op` and one undo unit. They require wave S2.

## 11. Performance and accessibility

Budgets come from `docs/PERF-BUDGETS.md` §3; slides add the following gate rows, measured in the web harness (`§6`) and the Mac one:

| Metric | Budget |
|---|---|
| Slide change (key to first frame of the incoming slide) | p95 ≤ 16.7 ms; the transition itself ≤ 220 ms, 0 long tasks > 50 ms (§3.1 "Motion frames") |
| Splitter, 200 KB deck | p95 ≤ 5 ms; re-split is incremental per transaction and O(changed range) after the first pass (§3.1 "Live Preview work") |
| Deck open, 100 slides | first slide painted ≤ 150 ms; other slides render lazily when within ±2 of the current index |
| Idle | 0 frames once idle begins; the timer is a text update, not a frame loop (§3.1 "Idle") |
| Web bundle | the slides view is a lazy chunk (≤ 12 KB gzip, §3.3), never in the main entry; the print stylesheet ships in it |
| Reduce Motion | 0 transforms; dissolves ≤ 100 ms (§3.1 "Reduce Motion") |

Accessibility: each slide is a labelled region (`aria-roledescription="slide"`, "n de total"), changes announce the title in an `aria-live="polite"` region, the overview is a list of buttons, and focus is never trapped. Contrast follows the active theme; `bg` directives are checked and fall back to the theme surface when the contrast ratio is under 4.5:1.

## 12. TUI

- The TUI renders a deck as **text slides**: `lumi slides <note>` and the `slides` note view in the explorer. One slide fills the pane, rendered by the same glamour/prose mapping as the preview, centered, with `n/total` in the status line.
- Keys are those of §8.1 that make sense in a terminal (`h/j/k/l`, arrows, `PageDown`, `gg/G`, `o` overview as a list, `Esc`/`q`). `Space` is the leader unless presenting, as in §8.2. There are no transitions, no shared elements and no fullscreen command (the terminal is already full).
- Presenter notes show in a split below the slide (`P`), with the timer in the status line.
- Embeds render as the text summary the TUI already uses for boards and canvases (name, counts), never a live view.
- Export: `lumi slides export <note> --html|--pdf` writes the static HTML of §9.2; PDF is delegated to the system browser or reported as unavailable. `--json` and piped output never change (TUI i18n rule).

## 13. Conformance vectors and tests

- `spec/vectors/slides/split.cases.json`: `{name, lfm, body_or_file, slides_split, expected: [{start_line, end_line, source}]}`. Cases: `---` / `***` / `___`; separator inside fence, blockquote, list item, table, HTML block and callout (no split); setext underline pitfall (no split); frontmatter plus leading `---`; unclosed frontmatter; empty and trailing slides; CRLF; `slides-split` `h1`, `h2`, `auto`; Unicode headings; a 2 000-slide input.
- `directives.cases.json`: parsing of `slide:` pairs (quoting, unknown keys), `notes:` multi-line, `.fragment`, Marp `_class`, Advanced Slides `Note:`, ignored `--`, comments preserved by rewriting ops.
- `shared-element.cases.json`: identity matching and the 8-element cap.
- Keymap vectors get the `S` context rows (`spec/vectors/keymap`), and the keymap lint that `Space` stays the leader outside presenting.
- Go reference splitter in `lumi-spec` (`go/slides`), TS port in `web-client/src/lib/slides/`, Swift port in LumiKit; each held to the vectors, like `ops` and `transclusion`.
- Web: Playwright for transitions, Reduce Motion, print to PDF page count, two-window sync; unit for the splitter and presenter state; the hard-coded-copy lint covers the new copy. Apple: LumiUI offscreen renders of a slide and the presenter. TUI: goldens for a text slide and the overview.

## 14. Rollout

| Wave | Content |
|---|---|
| S0 | spec, vectors, the splitter in Go/TS/Swift, the `S` keymap context, registry entry `slides` (web) with a plain stage, keys and overview |
| S1 | transitions, fragments, shared elements, read-only embeds, theme and stage scaling, Reduce Motion |
| S2 | presenter view, notes, timer, second window, `slides.*` ops, resume and deep link |
| S3 | PDF and static HTML export, TUI text slides, Mac parity |
| S4 | follow mode, publish-mirror "Apresentar", charts and sheets as embeds once their specs land |

Each wave ships behind the shared setting `slides.enabled` until its vectors pass in every client it targets.

## Owner decisions

Status 2026-12-06: the recommended options below are adopted as defaults until the owner reviews them.

1. **Slide separator default.** Recommended: `---` only (thematic break), headings opt-in through `slides-split`. Alternative: headings by default, which turns every long note into a deck.
2. **`Space` while presenting.** Recommended: suspend the leader and let `Space` advance during the show or presenter view only; the leader returns on `Esc`. Alternative: never bind `Space`, leaving `l`/`j`/`PageDown`.
3. **Fullscreen key.** Recommended: `F11` / `⌃⌘F`, `Space v f` and `:fullscreen`, no bare letter. Alternative: `gF`.
4. **Heading-as-slide and vertical slides.** Recommended: no vertical (`--`) slides in v1; ignore with a lint hint. Alternative: nested slides in S4.
5. **Marp front matter.** Recommended: offer the slides view for `marp: true` notes but never force it or rewrite their front matter. Alternative: ignore Marp entirely.
6. **Notes in the public reader.** Recommended: speaker notes are never published, and exports include them only by explicit "com notas". Alternative: a per-note publish toggle for notes.
7. **Static HTML asset budget.** Recommended: inline up to 20 MB, then warn and offer to skip images. Alternative: link attachments in a folder zip.
8. **Follow mode scope.** Recommended: awareness-only follow in S4, off by default and visible to members with `note.read`. Alternative: drop it and rely on screen sharing.
9. **Print path.** Recommended: OS print dialog (web) and `NSPrintOperation` (Mac), no server-side headless render. Alternative: a server PDF endpoint (adds a headless browser dependency; not recommended).
