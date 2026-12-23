# LFM 1.4: lumi-flavoured markdown

- Status: **normative** for the reader, the split preview, hover cards and every other surface that renders a markdown note as prose, on web, Mac and TUI. Phase 3, WP 1.8 (pulled forward into wave 0/1).
- Decided by the owner on 2026-11-26 (`docs/phase3/PHASE3-PROPOSAL.md` §7): Q8 (a) Obsidian-like soft breaks, Q14 (a) no new language. Research input: `docs/phase3/research/05-language.md`.
- **LFM 1.1** (owner decision 2026-12-01): embeds take a display size and an alignment, Obsidian-style with `|` (§3.14), and the embed kinds `video`, `audio` and `pdf` (§3.7, §3.11).
- **LFM 1.2** (owner request 2026-12-01): note transclusion `![[nota#Título]]` / `![[nota#^id]]` gets a defined rendering, block ids `^id` become live (hidden, carried as `"id"`), and heading / block links navigate (§3.16). Everything else is unchanged; §9 lists what moved.
- **LFM 1.3** (owner request 2026-12-03): task statuses and compound markers (§3.4, `docs/SPEC-PROJECTS.md` §2): `[/]`, `[-]`, `[>]`, `[x!]`… are task items carrying `status` and `modifier`.
- **LFM 1.4** (SPEC-QUADRO-VIVO §10.1, QV0, 2026-12-10): the `comment` callout kind (a thread is a flat run of `> [!comment]` callouts, folded `[!comment]-` = resolved) and the block id ending a callout's **title line** (§3.6, §3.16).
- Conformance data: `lumi-spec` repo, `vectors/lfm/` (434 vectors in 22 suites, plus `render-tree.schema.json` and `vectors.schema.json`), `vectors/transclusion/` (fragment extraction, slugs, the depth / cycle / limit walk) and `vectors/taskstatus/` (the status registry and the checkbox rule).
- Out of scope: Live Preview decorations (they follow this spec's syntax rules but render in the editor), the Kanban and JSON Canvas note views (`SPEC-PARTE2.md` §5–6), and the programmable layer itself (wave 4). Section 4 only reserves its syntax.

The key words MUST, MUST NOT, SHOULD and MAY are used as in RFC 2119.

---

## 1. The profile

LFM 1.4 = **CommonMark 0.31.2** + the **GFM** extensions (tables, task list items, strikethrough, extended autolinks) + the Obsidian conventions lumi already renders, pinned below:

| Extension | Section | Notes |
|---|---|---|
| YAML frontmatter | §2.2 | Split off before rendering, by the rule for note files (SPEC.md, "Note files"). |
| Soft line breaks render as line breaks | §3.1 | Q8. Same as Obsidian, unlike GitHub. |
| Callouts `> [!kind]±`: 12 kinds (1.4: `comment`) + 16 aliases, foldable | §3.6 | |
| Task list items, incl. the empty task, task statuses and compound markers | §3.4 | Statuses are Obsidian Tasks custom statuses (1.3); compound markers `[x!]` are a lumi extension. |
| `==mark==` | §3.5 | |
| Footnotes `[^id]` / `[^id]: text` | §3.12 | Single-line definitions only. |
| `#tags` | §3.8 | |
| Wikilinks `[[target#heading\|alias]]` and embeds `![[…]]` | §3.7 | |
| Special fences: ` ```mermaid `, ` ```math ` (`latex`, `tex`) | §3.2 | |
| `$inline$` and `$$display$$` math | §3.10 | Obsidian/pandoc delimiter rules. |
| YouTube / Vimeo image embeds | §3.11 | |
| Video, audio and PDF embeds | §3.7, §3.11 | 1.1 |
| Embed size and alignment `![[x.png\|400\|center]]`, `![alt\|600x300\|right](url)` | §3.14 | 1.1. Size is Obsidian's; alignment is a lumi extension. |
| Note transclusion `![[nota#Título]]`, block ids `^id`, heading / block links | §3.16 | 1.2. Obsidian syntax. |

Nothing else is part of LFM 1.4. In particular there are **no** definition lists (goldmark's `DefinitionList` is on in the TUI; the vectors do not use it), no GFM tagfilter semantics beyond §3.9, no Obsidian comments `%%…%%`, no HTML attributes. Syntax that later waves will give meaning to is listed in §4 and renders as plain text or code in 1.1.

**One renderer per client, one tree.** Each client keeps its own parser (marked on the web, swift-markdown/cmark-gfm on Apple, goldmark in the TUI, drawn by its own renderer). Phase 3 does not unify them (§6 of the proposal). Each client instead ships an adapter that maps its own output onto the render tree (§5), and its CI runs the shared vectors (§7). "Pinned" in this spec means: the vector encodes it, and a client that differs is non-conformant until it changes or the vector is revised by a spec change.

---

## 2. Input

### 2.1 Normalisation (before anything else)

1. One leading U+FEFF (BOM) MUST be removed.
2. `\r\n` and lone `\r` MUST become `\n`.
3. U+0000 becomes U+FFFD (CommonMark §2.3).

The render tree never contains `\r` or a BOM. Code block text keeps tabs and inner blank lines as written.

### 2.2 Frontmatter split

Renderers receive the note **body**. The server and the clients split the file by one rule, SPEC.md, "Note files" (NF1–NF6), which is normative; this is its summary. The split comes before §2.1, on the file as it is, past a BOM. The vectors give the whole file, so each adapter applies its client's split function first.

- The file has frontmatter iff its first line is `---` and a closing fence follows. Spaces and tabs after the dashes are allowed.
- The closing fence is the next line that is `---`, spaces and tabs after it allowed. `...` does **not** close it. lumi writes a bare `---` only.
- An empty block (`---` immediately followed by `---`) is valid frontmatter with empty YAML.
- Unclosed frontmatter is not frontmatter: the whole file is body (it then renders as a thematic break plus text).
- A blank line before the first `---` means no frontmatter.

The tree carries the raw YAML between the fences as `frontmatter` (no YAML parsing, because YAML libraries differ), or `null`.

---

## 3. Dialect rules

Where this section is silent, CommonMark 0.31.2 and the GFM spec apply.

### 3.1 Line breaks (Q8)

- A soft line break inside a paragraph, heading (setext), list item, quote, callout or link text **renders as a line break**: `{"t":"br"}`. This is marked's `breaks: true`, Obsidian's default.
- Hard breaks (two trailing spaces, a backslash, inline `<br>`) also render as `br`. The tree does not distinguish them.
- Trailing spaces before a break and leading whitespace of the continuation line are not content.
- A hard break at the end of a block is dropped (CommonMark).
- Inside a code span a newline is a space (CommonMark).
- Block-level interruption rules are CommonMark's: an ATX heading, a fence, a thematic break, a bullet list, or an ordered list **starting at 1** interrupts a paragraph; `2. x` after a paragraph line is a break plus literal text.

Consequence for Mac and TUI: notes reflow once (the proposal accepted this). The TUI renders soft breaks as line breaks since 2026-12-04.

### 3.2 Headings and code

- ATX headings 1–6 and setext headings, per CommonMark. `#5 bolt` and `####### x` are paragraphs. Heading ids/slugs are presentation, not part of the 1.0 tree.
- A fenced code block's `lang` is the first word of the info string, lowercased, with every character outside `[a-z0-9_+#.-]` removed, cut at 24 characters (web `cleanLang`). Indented code has `lang: ""`.
- Special fences are code blocks the renderer MAY draw specially. The tree is still `{"t":"code"}`:
  - `mermaid`: a diagram (lazy on the web, `MermaidView` on Mac, framed block in the TUI).
  - `math`, `latex`, `tex`: display math. The tree normalises all three to `lang: "math"`.
  - `lumi`, `dataview`: plain code in 1.0 (§4).
- Code text has no trailing newline. An unclosed fence runs to the end of its container.

### 3.3 Lists

CommonMark lists. The tree records `ordered`, `start` (ordered only), and `tight`. A tight item's paragraphs are still `para` nodes in the tree; tightness is a list-level flag. Changing the bullet character starts a new list.

### 3.4 Task list items

- A list item whose content starts with a **marker** followed by a space, a tab or the end of the line is a task. A marker (1.3) is `[` + a status character + an optional modifier + `]`: the status is any one character of the Basic Multilingual Plane (U+0000–U+FFFF, one UTF-16 code unit; SPEC-PROJECTS §2.2) except a line break, `[` or `]` (` `, `x`, `X`, `/`, `-`, `>`, `!`, `?`, `i`…); the modifier is `!`, `?` or `*` and may follow any status, the space included (`[x!]`, `[ ?]`, `[/*]`).
- The tree is pinned to the **default status registry** (`docs/SPEC-PROJECTS.md` §2.1): `checked` is true for DONE and CANCELLED statuses (`x`, `X`, `-`) and false for the others; NON_TASK markers (`*`, `"`, `i`, `b`, `I`, `p`, `c`, `l`) have **no** `checked`. `status` (the character) is present unless the marker is a plain `[ ]`, `[x]` or `[X]`; `modifier` is present when written. Unknown characters are open tasks (`checked: false`, `status: "z"`). A book with its own registry changes only `checked` (renderers use the book's types); the structure does not depend on it.
- Renderers draw the status icon in its tone (theme tokens), a small modifier badge, CANCELLED dimmed and struck, and NON_TASK markers as callout-like bullets without a checkbox. The only form control stays a disabled checkbox (or the icon); interactivity is added by the view.
- **The empty task** `- [ ]` (nothing after the marker) is a task with no content. This matches Obsidian and the positional `taskMarkers()`/`MarkdownTasks` helpers, which already count it. (Today the web renderer shows `[ ]` as text while the toggle helper counts it, so a click toggles the wrong task. See §8.)
- `- [ ]foo`, `- [  ] a`, `- [abc] a`, `- [x#] a` and `- [🚀] a` (outside the BMP) are **not** tasks. In 1.0–1.2 `- [-] a` and `- [/] a` were not tasks either (custom Obsidian Tasks statuses were not part of the profile); 1.3 made every one-character status a task (§9).
- Toggling stays a single-character ranged edit (`CRDT-CLIENT-PROTOCOL.md`). Positional task identity is a view-local detail; ops address tasks by `^id` or line hash (`SPEC-OPS.md`, wave 2).

### 3.5 Mark

`==text==` on one line: the opener is not preceded by `=` and not followed by whitespace; the closer is not preceded by whitespace and not followed by `=`; the content contains no `=` and no newline. Content is parsed as inline markdown. `===a===` is text. Marks do not form inside code spans.

### 3.6 Callouts

- A blockquote whose **first line** starts (after `>` and optional spaces) with `[!kind]`, where `kind` matches `[A-Za-z][\w-]*`, optionally followed by `+` (foldable, open) or `-` (foldable, closed), is a callout. The rest of that line is the title, parsed as inline markdown. The following lines are the body (blocks).
- Kinds are case-insensitive. The 12 kinds are `note abstract info todo tip success question warning danger example quote comment`; `comment` is new in LFM 1.4 (SPEC-QUADRO-VIVO §10.1): the tree keeps `"kind": "comment"`, and a renderer that does not know it falls back to `note`, as for any unknown kind. Aliases: `summary tldr → abstract`, `hint important → tip`, `check done → success`, `help faq → question`, `caution attention → warning`, `fail failure missing error bug → danger`, `cite → quote`. Any other kind renders as `note`.
- An empty title becomes the **written** kind, lowercased, with its first letter uppercased (`[!WARNING]` → "Warning", `[!tldr]` → "Tldr", `[!my-kind2]` → "My-kind2").
- Callouts nest (a callout inside a callout, in a list item, in a quote). A marker on any line but the first is literal text inside a plain quote. A marker outside a quote is text.
- **Title-line id and comments (1.4).** A trailing ` ^id` token on a callout's **first line** (the title) is a block id like any other (§3.16): it is removed from the title and becomes `"id"` on the callout (`> [!comment] @ana · 2026-12-08 09:10 ^c1`). Only the last token counts: in `… · re ^c1 ^c2` the id is `c2` and `re ^c1` stays in the title text. A comment callout is `[!comment]` with that metadata title; folded `[!comment]-` means **resolved** (`fold: "closed"`), `[!comment]` / `[!comment]+` is open. The grammar of the title and the thread rules belong to SPEC-QUADRO-VIVO §10.1, not to the render tree.
- The tree: `{"t":"callout","kind","fold":"none|open|closed","id?","title":[…],"c":[…]}`. The written kind is not in the tree (the default title carries it).

### 3.7 Wikilinks and embeds

- `[[target]]`, `[[target|alias]]`, `[[target#heading]]`, `[[target#heading|alias]]`, on one line. Target, heading and alias are trimmed; the target splits at the first `#`, the alias at the first `|`. An empty target (`[[]]`) is text. `\[[x]]` (escaped) is text. Wikilinks are not recognised in code spans or fenced code.
- Inline: `{"t":"wikilink","target","heading"?,"alias"?}`. The display text is the alias, else the target (renderers MAY show `target › heading`). Resolution (by path, then by title, then by file name, case-insensitive) is the client's link router (`link-open.ts`, `NoteDetailView.openMarkdownLink`, TUI `findLinks`); it is not part of the tree.
- `![[…]]` is an embed. Its trailing `|` fields MAY carry a size and an alignment (§3.14); they are never part of the alias. Inline (with other text on the line) it is a wikilink with `"embed": true` plus `width?`/`height?` (no alignment inline). As the **only** content of a paragraph it lifts to a block, by the target's file extension (ASCII case-insensitive, taken before any `#`):
  - image (`png jpg jpeg gif webp svg avif bmp heic heif tiff`) → `{"t":"embed","kind":"image","src","alt"}`;
  - video (`mp4 webm mov m4v ogv`) → `kind: "video"`, same fields (1.1);
  - audio (`mp3 wav ogg m4a flac`) → `kind: "audio"`, same fields (1.1);
  - `pdf` → `kind: "pdf"`, same fields (1.1);
  - for these four file kinds `src` is the target percent-encoded like an href (§3.13), with the `#…` part kept as the URL fragment (`![[manual.pdf#page=3]]` → `manual.pdf#page=3`), and `alt` is the alias, else the target without the `#…` part;
  - anything else → `{"t":"embed","kind":"note","target","heading"?,"alias"?}`: a note transclusion, rendered as §3.16 defines (1.2).
- An empty target with a heading (`[[#Título]]`, `![[#^id]]`) names the current note: `"target": ""` plus `heading` (1.2). `[[]]` and `![[#]]` stay text. The heading field keeps everything after the first `#`, so `[[n#A#B]]` has `heading: "A#B"` (a nested section) and `[[n#^id]]` has `heading: "^id"` (a block).
  - Every block embed also carries `width?`, `height?` and `align?` from §3.14 (audio: `width?` and `align?` only).
- **Links lumi writes (owner decision 2026-12-02).** Wikilinks are read everywhere but are not lumi's default output: a bare name gives no control over which note opens (a same-named note can silently retarget it) and is plain text outside lumi/Obsidian. Every link lumi writes into a body (the `[[` suggestion, a note dragged into the editor, a pasted `lumi://` or deep link, `card.promote`, canvas quick links, AI and ops output) follows the `link_format` setting (web *Configurações → Editor → Formato dos links*, Mac Preferences, TUI/CLI `config.yaml` `link_format` / `--link-format`):
  - `markdown` (default): `[Label](<relative/path.md#Fragment>)`, the path relative to the linking note's folder (`../` allowed), `.md` kept, wrapped in `<…>` only when it holds a space or a parenthesis, nothing percent-encoded; the fragment is the heading text as written (`#Título com espaço`) or `#^id`; the label is the alias, else the heading text for heading links, else the note title (frontmatter `title`, else the file stem);
  - `wiki`: today's wikilink, but with the shortest **unambiguous** path (`[[Formatação/Texto e citações]]` when the bare name is ambiguous), like Obsidian;
  - transclusions have no markdown equivalent and are always `![[<full book path without .md>#Fragment]]` (size/alignment fields unchanged).
  - **Owner decision 2026-12-08 ("Option A"): lumi never writes a wikilink on its own.** Copied links (`Space y h`/`y b`, `:copylink`, the heading `#` click) are always the markdown form whatever `link_format`, and frontmatter references (`projects`, `parent`, `cycle`, `release`, `epic`, `milestone`) are always quoted book-relative paths (`"Projetos/Web.md"`, SPEC-PROJECTS-V2 §3.4); readers keep accepting wikilinks in both places. `link_format: wiki` remains only as an explicit user opt-in for links inserted into bodies, and transclusions (below) keep `![[…]]`, which has no markdown equivalent.
  `[[` stays the editor trigger (the user types `[[` to search; accepting inserts the explicit link). The exact rules and the Go reference are in `spec/vectors/links/README.md` and SPEC-OPS §7.8; `links.convert` converts existing links in either direction.
- **Resolution.** Wikilinks resolve by the shared shortest-path rule (`spec/vectors/links`). Markdown links are **exact**: relative to the linking note's folder, a leading `/` being the book root, never searched elsewhere; their fragments use the §3.16 heading match (`#Heading` text, accent/case-folded, or the slug) and `#^id`. A wikilink whose bare name is **ambiguous** (several candidates at the winning tier) still opens the pick, but renders with a quiet warning (dotted underline, tooltip / hover line *"Ambíguo: 2 notas com este nome — converter em link explícito"*) and the hover card names the note it picked. Never blocking.

### 3.8 Tags

`#name` is a tag when:
- the `#` is at the start of an inline run, or follows whitespace or `(`;
- `name` matches `[\p{L}\p{N}_][\p{L}\p{N}_/-]*` and contains at least one character that is not a digit (`#v2`, `#2026q1`, `#_x`, `#proj/lumi` are tags; `#123`, `#-x`, `#🎉` are not);
- it is not inside a code span, link text, a wikilink, an autolink or a URL.

A tag ends at the first character outside the set (`#tag,` → tag `tag` + `,`). A line starting with `#tag` is a paragraph, not a heading. The tree: `{"t":"tag","v":"name"}` (case preserved, no `#`).

### 3.9 Raw HTML

LFM is not an HTML carrier. The portable subset is:
- inline `<kbd>…</kbd>` → `{"t":"kbd","v"}`;
- inline `<br>` → `br`;
- other inline tags are **unwrapped**: their text stays, the tag does not (the tree has no node for them; the web MAY keep harmless formatting like `<sub>` after DOMPurify);
- the content of `<script>`, `<style>` and other forbidden elements is dropped, inline and block. Inline, this needs the closing tag in the same block: without it only the tag is dropped and the text after it stays (`a <script>b` → `a b`), so that nothing the person typed disappears. A line that **starts** with `<script>` or `<style>` opens a CommonMark HTML block, which without a closing tag runs to the end of its container and renders nothing;
- HTML blocks render nothing in the tree when they sanitise to nothing (`<script>`, comments). Other HTML blocks are renderer-defined (`{"t":"html"}`, opaque) and are not used by the vectors.

Every renderer MUST keep the security invariant of `markdown.ts`: note content never produces executable or interactive markup. The only form control is a disabled task checkbox; interactivity is added by the view.

### 3.10 Math

- Display: a paragraph whose only content is `$$…$$` (newlines allowed inside) lifts to `{"t":"code","lang":"math","text"}`, the same node as a ` ```math ` fence. `$$…$$` inside other text is `{"t":"math","v","display":true}`.
- Inline: `$…$` on one line, where the opening `$` is not followed by whitespace, the closing `$` is not preceded by whitespace and not followed by a digit, and the content is not empty → `{"t":"math","v"}`. So `custa $5 e $10` is text. `\$` is a literal dollar. Not inside code.

### 3.11 Images and media embeds

- A paragraph whose only content is one image lifts to `{"t":"embed","kind":"image","src","alt","title"?}`. Since 1.1 the destination's file extension (the URL path, before `?` and `#`, ASCII case-insensitive) picks a media kind with the same fields: `mp4 webm mov m4v ogv` → `video`, `mp3 wav ogg m4a flac` → `audio`, `pdf` → `pdf`. Any other destination, with or without an extension, stays `image` (as in 1.0).
- If that image's URL is YouTube (`youtube.com/watch?v=`, `/embed/`, `youtu.be/`) or Vimeo (`vimeo.com/<id>`, `player.vimeo.com/video/<id>`), it lifts to `{"t":"embed","kind":"youtube"|"vimeo","id"}`. The web plays it in a sandboxed, allow-listed iframe; other clients MAY show a link card.
- The lifting never happens inside code (fenced or inline).
- An image inside text, inside a link, or next to another image stays an inline `img` (with `width?`/`height?`, never `align`).
- `alt` is the plain text of the image description (`![*a* b](i.png)` → `a b`), per CommonMark, after the size/alignment fields of §3.14 are taken off its end.
- Every block embed from an image (all kinds above, YouTube and Vimeo included) carries `width?`, `height?` and `align?` from §3.14 (audio: `width?` and `align?` only).

### 3.12 Footnotes

- A definition is a line starting at column 0 with `[^id]:` followed by at least one space or tab and the text, outside fenced code. The definition is one line. An indented line after it is **not** a continuation (it is whatever CommonMark makes of it once the definition line is removed).
- **Removed, not blanked:** the lines before and after a definition become neighbours. `x[^1]`, `[^1]: n`, `y` on three lines is one paragraph with a line break, and a definition between two items does not make a list loose.
- **Only at column 0.** Anywhere else (indented, in a quote, in a list item), or without the space after the colon, `[^id]: text` is text. It is never a CommonMark link reference definition either, which would hide it: a label that starts with `^` does not define a link. Its `[^id]` is a reference like any other when a definition of that id exists.
- `id` is any run of characters other than `]` and whitespace (non-BMP allowed).
- A reference `[^id]` with a definition renders as `{"t":"fnref","id","n"}`. A reference without a definition is literal text. A definition without a reference is dropped. The first definition of an id wins.
- Numbering (`n`) follows the **first reference** in document order. Every reference to the same id gets the same number. Only what renders as a reference counts: `[^id]` in a code span, in a fence or escaped does not.
- **References inside definitions** count too, after those of the body: the used definitions are read in the order of their numbers, and each new id takes the next one. So a definition that only another used definition mentions is used, and a definition nobody reaches from the body is dropped with the references in it.
- All used definitions render once, at the end, as `{"t":"footnotes","items":[{"id","n","c"}]}`, with the definition text parsed as inline markdown.

### 3.13 Links and hrefs

CommonMark inline, reference and autolinks, plus GFM extended autolinks (`https://…`, `www.…` → `http://www.…`, emails → `mailto:`). In the tree, `href`/`src` is the destination after backslash-escape and entity decoding, then percent-encoded like `encodeURI` (existing `%XX` sequences are kept). So `[n](<a b.md>)` → `a%20b.md` and `notas/ação.md` → `notas/a%C3%A7%C3%A3o.md`. Resolution against the note's folder is the client's job. A `title` is present only when written.

**Rendering note (kind icons).** The render tree is unchanged; clients MAY draw a kind icon before a resolved internal link, tinted by the target kind's tone, per SPEC-CORES-TIPOS §8. Unresolved and ambiguous links keep the style of §3.7.

**Rendering note (site icons, not part of the tree).** Renderers draw a 14 px site icon before the text of an external `http(s)` link whose host is a public DNS name: reader, Live Preview (off the cursor line only), hover card, Kanban cards and canvas text and link nodes. Never inside code spans or blocks, never on embed cards or links that hold only an image. Drawing a note never asks for an icon, because the server contacts the host when it has none cached and a host made for one note would reveal when the note was opened. A client asks only for the exact hosts whose links the person has followed on this device; that list stays on the device, per account, bounded, and is erased at sign-out. The icon comes only from the account's own server (`GET /api/favicons/:host`, SPEC.md); until such a link is followed, until the icon loads, when it fails, with the setting off, in the anonymous public reader and in local-only books, a generic globe glyph stands in. It is rounded 3 px, sits on the text baseline and never changes the line height. The text and the tree are unchanged.

### 3.14 Embed size and alignment (1.1)

Owner decision 2026-12-01. Images, video, audio, PDF, YouTube/Vimeo and note embeds take a display size and an alignment, Obsidian-style:

```
![[foto.png|400|center]]
![[aula.mp4|640x360|left]]
![[manual.pdf|100%x800]]
![Diagrama|600|right](https://exemplo.com/d.png)
![|560|center](https://youtu.be/abc123)
```

**Fields.**
- `![[inner]]`: `inner` splits at every `|` whose preceding character is not `\`. Backslashes are not counted: `\\|` does not split either. A `\|` never splits and reads as `|` in the alias (inside a GFM table cell the table's own `\|` unescape runs first, so the Obsidian table idiom `![[a.png\|400]]` is a size). The first field is the target (`target#heading`); the others are candidate fields.
- `![text](dest)`: the **written** description `text` (before CommonMark escapes are decoded) splits the same way. The first field starts the alt; the others are candidate fields. A destination, a title and plain links (`[[…]]` without `!`, `[x](y)`) never take parameters.

**The parameter run.** Walk the candidate fields from the **last** one backwards. Each field, trimmed of spaces and tabs, is a parameter if it is a *size* and no size was taken yet, or an *alignment* and no alignment was taken yet. The walk stops at the first field that is neither (or a second size / second alignment). The fields before the run are the alias (`![[…]]`) or the rest of the alt (`![…](…)`), joined back with `|`, exactly as 1.0 read them. So the order inside the run is free (`|center|400` = `|400|center`), a field that only looks like a size in the middle (`![[a.png|400|praia]]`) stays text, and a note that only used plain aliases renders exactly as in 1.0.

**Size** = `W` or `WxH` (lowercase `x`), each side a run of ASCII digits optionally followed by `%`: regex `^[0-9]+%?(x[0-9]+%?)?$`.
- A bare number is CSS pixels, `%` is a percent of the measure (the prose column).
- Values clamp: px to at most **10000**, percent to at most **100**. Arbitrarily long digit runs clamp too.
- A **zero** side (`|0`, `|0x300`, `|0%`) is still a parameter (it is consumed, not alt text) but sets nothing: that dimension is omitted from the tree.
- Not a size (so they stay alias/alt text): `400x`, `x300`, `400px`, `40.5`, `-400`, `400X300`, `abc`, an empty field.

**Alignment** = `left`, `center` or `right`, ASCII case-insensitive, normalised to lowercase. A lumi extension: Obsidian reads the size only (§6). Written `left` is kept in the tree; *no* alignment means the client's default, which is today's look (see rendering).

**Tree.** `width` and `height` are `{"value": int ≥ 1, "unit": "px" | "%"}` and `align` is the keyword; each is present only when written (and non-zero). Where they go:

| Node | width | height | align |
|---|---|---|---|
| block `embed` `image`, `video`, `pdf`, `youtube`, `vimeo`, `note` | yes | yes | yes |
| block `embed` `audio` | yes | dropped | yes |
| inline `img`, inline `wikilink` with `embed: true` | yes | yes | dropped (consumed, not alt) |

Order of operations for `![[…]]`: split the fields, take the parameter run, then split the target at `#` (§3.7) and trim. For `![…](…)`: take the run off the written text, then decode the remaining alt as CommonMark plain text.

**Rendering** (all surfaces that render the tree; MUST unless marked):
- The width is a *preferred* width: an embed is never wider than the measure (`max-width: 100%`); percentages are of the measure.
- `WxH` on an image, video or PDF sets a box the media fits inside with its aspect ratio kept (`object-fit: contain`); a PDF viewer or iframe uses the box as is. YouTube/Vimeo without a height keep 16:9.
- Alignment places the block embed in the measure: `left` at the start, `center` centred, `right` at the end. Text never wraps around it (no floats in 1.1). Without an alignment the client keeps its pre-1.1 placement.
- Sizes and alignments MUST NOT become author-controlled markup or CSS: a renderer emits only its own classes for the alignment and numeric values it validated itself (web: clamped `width`/`height` presentation or a custom property set from the validated number, never a style string from the note).
- The TUI MAY ignore sizes. A drawn image keeps its alignment; a placeholder (a chip naming the file, kind, size and alignment) starts at the margin, since centred or right-aligned placeholders scatter the page (owner request 2026-12-04).
- Editors that offer resize/align controls MUST write **only the parameter run** as a minimal ranged edit (CRDT protocol: ranged ops, never replace-all), one transaction per gesture, so one undo reverts it. Removing every parameter removes the run's `|` separators with it. They write the canonical order `|size|align`, and never touch the target, alias, alt or destination.

### 3.15 Table formatting (editors, 2026-12-01)

Rendering does not depend on padding; this section pins what the table **editors** write (web `table-ops.ts`, Apple `TableOps.swift`, SPEC-KEYMAP §4.2), so two clients never re-format each other's tables. Vectors: `spec/vectors/tables`.

- **Canonical lines.** Every line is `| ` + cells joined by ` | ` + ` |`: outer pipes always, no indent (a pipe-less or indented table is normalised the first time an editor formats it).
- **Widths.** A column is as wide as its widest cell's source text in display columns, minimum 3. Display width: East Asian wide/fullwidth ranges (`1100–115F 2E80–303E 3041–33FF 3400–4DBF 4E00–9FFF A000–A4CF AC00–D7A3 F900–FAFF FE30–FE4F FF00–FF60 FFE0–FFE6 1F300–1F64F 1F900–1F9FF 20000–2FFFD 30000–3FFFD`) and any grapheme with an `Emoji_Presentation` scalar or a VS16 count 2; nonspacing/enclosing marks and U+200B count 0; everything else 1 per grapheme cluster.
- **Padding always trails** the cell text, whatever the column's alignment (no right-aligned or centred padding), so an alignment change never moves other cells.
- **Delimiter cells** fill the column width: `---` none, `:--` left, `--:` right, `:-:` centre (`:` + dashes + `:`).
- **Ragged rows**: short rows get empty cells; cells beyond the header are kept verbatim after the columns, unpadded.
- **Source kept byte for byte**: cell text (escaped `\|`, code spans, markup) is never rewritten; only padding, pipes and delimiter dashes move.
- **What formats.** Tab / Shift-Tab / Enter moves, `table.format` and every row/column/sort operation output the canonical table. `table.align` rewrites **only** that column's delimiter cell (same length, at least 3) and re-pads nothing.
- **Sort.** Stable; header stays; empty cells last in both orders. Two cells that both read as numbers compare numerically, otherwise pt-BR collation (case- and accent-insensitive, digit runs numeric). A cell is a number when its trimmed source matches, in this order: `^[+-]?\d{1,3}(\.\d{3})+(,\d+)?$` (pt-BR thousands: `1.500` = 1500), `^[+-]?\d{1,3}(,\d{3})+(\.\d+)?$` (English thousands), `^[+-]?\d+(,\d+)?$` (`3,14`), `^[+-]?\d*\.\d+$|^[+-]?\d+$` (`3.14`). No currency, `%` or markup stripping.
- **Rows** end at a blank line or a line without a pipe; such a line is not a table row **for the editors**: they neither format nor move it. Rendering follows GFM, where a table ends at a blank line or at the start of another block, so a line without a pipe right after a row still renders as a row, with its text in the first cell.
- **Edits.** Writing the canonical table is still minimal ranged edits (CRDT protocol §3.2): lines that come out equal are not touched, and inside a changed line only the changed cells or padding runs are.

### 3.16 Note transclusion, block ids and heading links (1.2)

Owner request 2026-12-01: *"quero que seja possível de fácil linkar títulos e subtítulos, e componentização de conteúdo, como colocar ! na frente de um link interno, ou até de uma seção, reusando aquela parte, funcionando inclusive com o kanban e o canvas."* No new syntax: everything here is Obsidian's, already valid LFM. UX (affordances, keys, Kanban and Canvas) is `SPEC-PARTE2.md` §14. Vectors: `vectors/lfm/refs.json` (the tree) and `vectors/transclusion/` (fragments, slugs, the walk).

**What a transclusion shows.** A block note embed (§3.7) shows `fragment(body, subpath)` of the target note, where `subpath` is the embed's `heading` field:

| Written | Fragment |
|---|---|
| `![[nota]]` | the whole body (frontmatter never shown), leading blank lines dropped |
| `![[nota#Título]]` | the section: the heading line and everything after it up to (not including) the next heading of the same or a higher level (lower number), or the end of the note |
| `![[nota#A#B]]` | section `B` searched inside section `A` only (Obsidian's nested form) |
| `![[nota#^id]]` | the block whose id is `id` (below) |
| `![[#Título]]`, `![[#^id]]` | the same, in the current note |

- **Headings** for sections are ATX headings outside fenced code; setext headings are not section boundaries. The heading text is the line after its `#` run, a closing `#` run removed, trimmed, markup kept.
- **Heading match**, first heading in document order per tier: (1) the exact text; (2) case- and accent-insensitive (NFD, marks dropped, lowercase, whitespace collapsed); (3) the slug, also accent-insensitive: `fold(slug(q)) == fold(slug(text))`.
- **Slug** (GitHub style): lowercase; drop every character that is not a letter, mark, number, `_`, `-` or a space; each space becomes `-`. Unicode letters stay (`Título X` → `título-x`). No trimming, collapsing or `-1` de-duplication: the first matching heading wins. Links lumi writes carry the heading text itself (`[Título X](<nota.md#Título X>)`, §3.7); a slug fragment written by hand or by another tool (`[Texto](nota.md#titulo-x)`) still matches through tier 3.
- **Block id**: a marker ` ^id` (`id` = `[A-Za-z0-9-]+`, after a space or tab) at the end of a line outside code and headings; ids match exactly. A marker alone on its line names the block above it (blank lines skipped): a fenced code block whole, else the run of non-blank lines above (a table, a list, a quote, a paragraph). A marker on a `>` line names the whole quote / callout run. Otherwise it names the list item it belongs to (with its children, dedented) or else the paragraph that ends with it. The first occurrence of an id wins.
- The fragment is source text: markers stay in it (the renderer hides them). Trailing whitespace is dropped. `null` (not found) when the heading or block does not exist. The exact algorithm is `vectors/transclusion/README.md`; it is line based on purpose, so the three parsers agree.

**Block ids in the tree.** A trailing text token matching `^\^[A-Za-z0-9-]+$`, preceded by a space, a tab or a line break, is removed from the inline content (with the whitespace or `br` before it) and becomes `"id"` on:
1. the previous sibling block, when the marker is a paragraph on its own (`- a\n\n^lista` → the list gets `id`; that paragraph disappears). Eligible: `para`, `list`, `quote`, `callout`, `table`, `code`. With no eligible block before it, the paragraph stays text;
2. else the list `item`, when the paragraph is the item's first block;
3. else the `quote` / `callout`, when the paragraph is its last block;
4. else the `para`.

**Embeds.** A marker at the end of the line of a block embed (`![[nota]] ^id`, `![x](a.png) ^id`) is a marker of that paragraph: it is hidden, does not stop the lifting to a block, and the client keeps the id, so that `[[nota#^id]]` reaches the embed. The tree does not show it: `embed` has no field for a block id (decided 2026-12-22; on a YouTube or Vimeo embed, `id` is the video). An embed is not in the list of rule 1, so a marker alone in the paragraph after one stays text; no vector pins that case.

Headings never take an id (`## H ^h` keeps its text; headings are linked by their text). A marker that is not the last token (`a ^x b`), has no space before it (`a^x`) or has other characters (`^x_y`) is text. This retires the `^id` row of §4: rendering hides markers, and they are still never inserted by rendering or indexing (§4 rules); only an explicit user command writes one (SPEC-PARTE2 §14).

**Rendering** (Reading, Live widget, split preview, hover card, publish reader, Kanban cards, canvas nodes; MUST unless marked):
- A block note embed renders its fragment with the **same** prose renderer and sanitiser, inside a quiet frame: a hairline left rule (or a box, per theme token), a small header with the source (`nota › Título`) that opens it at that heading or block. No gradient, glow or shadow (DESIGN-LANGUAGE §2.6). Size and alignment (§3.14) still apply: the width is the frame's preferred maximum width.
- An inline `![[nota#x]]` (other text on the line) stays a link chip: no transclusion inline.
- Read-only inside the host: editing happens in the source note. In Live the widget shows the rendered fragment; the cursor entering the line reveals the raw `![[…]]`.
- **Recursion**: nested transclusions render up to **depth 3** (host embeds are depth 1). A cycle (the same note and subpath, case-folded, already on the chain from the host) or depth 4 renders a chip `⟲ nota › Título` instead. Never infinite.
- **Budget**: at most **20** transclusions resolved per rendered note (found or not, all depths, pre-order); the rest render as chips.
- **Missing** note, heading or block: a muted chip `não encontrado: nota#Título` that is still a link. Creating the note is never automatic.
- **Resolution** of the target is the client's wikilink router (path, title, file name; case-insensitive). The content comes from the open session's text when that note is open, else the cached note body (REST), fetched lazily, cached per (note, `updated_at`). When the embedded note changes (feed, list refresh, open session) the fragment re-renders.
- **Permissions**: only notes of the same book; never across books or servers. A Viewer sees transclusions like any reader. The publish reader resolves only notes that are themselves published; any other target renders as a chip **without** a link.
- The fragment's own `^id` markers are hidden like any others; frontmatter is never shown.

**Links.** `[[nota#Título]]`, `[[#Título]]`, `[[nota#^id]]`, `[[nota#A#B]]` and `[Texto](nota.md#titulo-slug)` open the note and scroll to the heading or block (heading match as above; for a markdown link the fragment is percent-decoded first), with a brief highlight on the shared spring. A link whose heading or block does not exist opens the note at the top.

**Computed output is never written.** Rendering a transclusion produces zero CRDT updates in the host and in the source.

---

## 4. Reserved syntax (later waves)

Table padding (§3.15) has one stated exception: a sheet cell write replaces only that cell and never re-pads other rows (SPEC-SHEETS §4.1); the canonical layout is written only by `table.format` and structural ops.

These forms are reserved now so that books written today keep their meaning. **In LFM 1.0 they render exactly as plain CommonMark would**, and the vectors pin that (`vectors/lfm/reserved.json`). A renderer MUST NOT give them meaning before the spec version that defines it.

| Syntax | 1.0 rendering | Meaning later | Wave |
|---|---|---|---|
| `key:: value` on its own line | text | note-level inline field (Dataview-compatible) | 4 (index) |
| `[key:: value]`, `(key:: value)` inside a line | text | field of the enclosing list item / task | 4 |
| `^id` at the end of a block | **live since 1.2** (§3.16): hidden, `"id"` on the block | stable block anchor; ops address tasks/cards by it | 2 (ops write it); rendered in 1.2 |
| ` ```lumi ` fence | code, `lang: "lumi"` | a query/view block: total, declarative, no I/O | 4 |
| `` `= expr` `` | code span `= expr` | inline expression | 4 |
| `@{YYYY-MM-DD}`, `@user` | text | due date / assignee chips (Q11) | 2 |
| ` ```lumi-formulas ` fence | code | the formulas of a sheet note (SPEC-SHEETS §1); only the sheet view gives it meaning, other renderers and the Reading view show plain code. Not hidden | sheets S0 |
| ` ```lumi-pivot ` fence | code | a pivot definition rendered by the sheet view (SPEC-SHEETS §5); plain code elsewhere | sheets S0 |
| ` ```chart ` fence | code | a chart bound to a sheet range (SPEC-CHARTS, later); plain code until then | charts |
| ` ```dataview ` | code | read-only translated subset (research Q5, later) | — |

Rules that hold even then:
- Computed output is never written to the file or the CRDT. Opening, rendering or indexing a note produces zero updates.
- **Date chips** (presentation, no node kind): renderers MAY draw the date tokens of the SPEC-DATES shared reader (`📅 ✅ ⏳ 🛫 ➕ ❌ 🔁`, `(@date time)`, `[due:: …]`, `@{…}`, `@@{…}`) as chips — a line icon in a theme tone and a short localized date (hoje / amanhã / ontem when near), overdue (an open task's past due) in the danger tone, today in the accent, records and closed tasks muted — outside code and links. The render tree keeps the token's source text (`text`), so the vectors do not change. Live Preview shows the chip off the cursor line and the raw token on it.
- Anchors are never auto-inserted by rendering or indexing.
- Field types, the query grammar and the evaluator are specified when wave 4 starts (W4.0 spike, Q14). Phase 3 adds no other new syntax.

---

## 5. The render tree

A normalised JSON tree, not HTML, because the Mac and TUI do not produce HTML. Every node has `t`. Optional fields are **omitted**, never `null` (except `doc.frontmatter`). Adjacent text nodes are merged; a paragraph's leading and trailing whitespace is not content; empty text nodes do not exist. Text is entity-decoded and escape-decoded. The machine-readable definition is `vectors/lfm/render-tree.schema.json` (JSON Schema 2020-12).

### Document and blocks

| Node | Fields | Notes |
|---|---|---|
| `doc` | `frontmatter: string\|null`, `c: block[]` | |
| `para` | `c: inline[]` (≥ 1), `id?` | `id?` (1.2, §3.16) also on `quote`, `callout`, `list`, `item`, `table`, `code` |
| `heading` | `level: 1–6`, `c` | |
| `code` | `lang`, `text` | §3.2; display math too (§3.10) |
| `quote` | `c: block[]` | plain blockquote |
| `callout` | `kind`, `fold: none\|open\|closed`, `title: inline[]` (≥ 1), `c: block[]` | §3.6 |
| `list` | `ordered`, `start` (iff ordered), `tight`, `items: item[]` | |
| `item` | `checked?` (tasks, not NON_TASK markers), `status?`, `modifier?` (1.3, §3.4), `c: block[]` | |
| `table` | `align: (none\|left\|center\|right)[]`, `head: inline[][]`, `rows: inline[][][]` | rows padded/truncated to the header (GFM) |
| `hr` | | |
| `embed` | `kind: image\|video\|audio\|pdf` + `src`, `alt`, `title?` · `kind: youtube\|vimeo` + `id` · `kind: note` + `target` (empty = current note, then `heading` is required), `heading?`, `alias?`; every kind + `width?`, `height?` (not audio), `align?` | §3.7, §3.11, §3.14, §3.16 |
| `footnotes` | `items: {id, n, c: inline[]}[]` | always the last block |
| `html` | | opaque, renderer-defined (§3.9) |

### Inlines

| Node | Fields |
|---|---|
| `text` | `v` |
| `br` | (soft or hard break, §3.1) |
| `em`, `strong`, `del`, `mark` | `c` |
| `codespan` | `v` |
| `link` | `href`, `title?`, `c` |
| `img` | `src`, `alt`, `title?`, `width?`, `height?` |
| `tag` | `v` |
| `fnref` | `id`, `n` |
| `wikilink` | `target` (empty = current note, then `heading` is required), `heading?`, `alias?`, `embed?: true`, `width?`, `height?` (embeds only) |
| `kbd` | `v` |
| `math` | `v`, `display?: true` |

A size is `{"value": int ≥ 1, "unit": "px"|"%"}` (§3.14); `align` is `left|center|right`.

Example: `> [!tip]+ **Dica**\n> veja [[Plano]]` →

```json
{"t":"doc","frontmatter":null,"c":[
  {"t":"callout","fold":"open","kind":"tip","title":[{"t":"strong","c":[{"t":"text","v":"Dica"}]}],
   "c":[{"t":"para","c":[{"t":"text","v":"veja "},{"t":"wikilink","target":"Plano"}]}]}]}
```

**What the tree deliberately leaves out:** heading slugs, syntax highlighting, the mermaid diagram kind, colours/hues of tags, a callout's written kind, the YouTube URL before it became an id, scroll-sync line numbers, the block cache. These are presentation; the tree pins *structure and content*.

---

## 6. Degradation in other editors

LFM files stay portable: every lumi extension is either Obsidian syntax or degrades to readable text.

| Construct | Obsidian | GitHub / CommonMark | vim / plain text |
|---|---|---|---|
| Soft breaks | same | joined into one line (GitHub ignores single newlines) | as written |
| Callouts | same (all kinds, folding) | GitHub renders 5 alert kinds (`NOTE TIP IMPORTANT WARNING CAUTION`); others show as a quote starting `[!kind]` | quote |
| Tasks | same (empty task too) | task list (empty task shows `[ ]`) | as written |
| Task statuses `[/]`, `[-]`, `[>]` … (1.3) | same with the Tasks plugin or a theme that styles them, else a checked-looking box | text `[/] …` in a list | as written |
| Compound markers `[x!]` (1.3) | text `[x!] …` | text | as written |
| `==mark==` | same | literal `==text==` | as written |
| Footnotes | same | GitHub renders them; CommonMark shows `[^1]` | as written |
| `#tags` | same | literal text | as written |
| Wikilinks / embeds | same | literal `[[…]]` | as written |
| ` ```mermaid ` | same | GitHub renders it; elsewhere code | code |
| `$math$` / ` ```math ` | same | GitHub renders `$…$` and ` ```math `; elsewhere text/code | as written |
| YouTube image embed | broken image | broken image (link still visible in source) | as written |
| Embed size `\|400`, `\|640x360` (1.1) | same | `![[…]]` literal; `![alt\|400](x.png)` shows alt `alt\|400` | as written |
| Embed alignment `\|center` (1.1) | ignored: the size still applies when written alone; with an alignment field after it Obsidian may read the fields as alt text and drop the size (write `\|400` alone for full Obsidian fidelity) | as above | as written |
| Video / audio / PDF embeds (1.1) | same (Obsidian embeds these) | `![…](a.mp4)` is a broken image | as written |
| Note transclusion `![[n#h]]`, `^id` (1.2) | same | `![[…]]` literal; `^id` shows as text | as written |
| Reserved syntax (§4) | Dataview renders fields/queries if installed; else text/code | text / code | as written |

Writing rules that keep this true (all clients, AI and CLI included):
- Prefer relative markdown links when *creating* links; keep existing wikilinks as written.
- Never rewrite a user's syntax to "normalise" it. Saving preserves the on-disk format (CLAUDE.md, Note Format).
- New syntax is added only by a spec revision that states its degradation in this table.

---

## 7. Conformance

### 7.1 Vectors

- Location: `lumi-spec` repo, `vectors/lfm/<suite>.json`, consumed as the `spec/` submodule (Q1). The umbrella copy at `spec/` is the same repo.
- File format (`vectors.schema.json`): `{lfm: "1.0"|"1.1"|"1.2", suite, title, div?, cases: [{id, desc, md, tree, div?}]}`. `md` is the whole file text (§2). `tree` is the pinned render tree. `div` is **informative**: how a client renders the case today when it differs. It never changes what passes.
- Suites (434 cases): `breaks` 22, `callouts` 48, `tasks` 20, `mark` 14, `footnotes` 24, `tables` 12, `wikilinks` 21, `tags` 18, `headings` 10, `code` 20, `reserved` 8, `inline` 29, `blocks` 16, `embeds` 10, `embeds-size` 51 (1.1), `refs` 26 (1.2), `task-status` 28 (1.3), `unicode` 12, `normalise` 11, `frontmatter` 10, `edge` 14, `comments` 10 (1.4). A file whose `lfm` is `1.1`, `1.2`, `1.3` or `1.4` holds cases that need that version (`embeds`, `embeds-size`; `refs`; `task-status`; `comments`).
- Transclusion (`vectors/transclusion/`): `fragment.cases.json` (43), `slug.cases.json` (14), `expand.cases.json` (6 walks over `fixtures/book/`). Every client implements `fragment(body, subpath)` and `slug(text)` and makes its renderer take the walk's decisions.
- The trees were bootstrapped from the web renderer's output, reviewed case by case against this spec, and hand-pinned wherever the spec decides differently (29 cases today; see §8).

### 7.2 Client adapters

Each client maps **its real renderer output** (not a parallel parser) onto the tree and compares with deep equality:

| Client | Adapter | Runs in |
|---|---|---|
| Web | `src/test/lfm-adapter.ts` maps `renderBlocks()` HTML (DOM) to the tree; `src/lib/markdown.lfm.test.ts` runs all vectors and validates the files against both schemas | `npm test` (vectors from the `spec/` submodule, else the umbrella `../spec`; skipped when absent unless `LUMI_SPEC_REQUIRED=1`) |
| Apple | `MarkdownDocument` (LumiKit AST) → tree, in `LumiKitTests` | `swift test` (to do) |
| TUI | TUI needs a structural pass (segments + goldmark AST) before glamour; map that to the tree | `go test ./ui` (to do) |

A vector a client knowingly fails because it encodes an intended change is listed in that client's **XFAIL** table with a reason and runs as an expected failure, so fixing it forces the entry's removal. XFAIL entries are a migration aid, not a waiver: wave-1 exit requires each table to be empty or owner-approved.

### 7.3 Status (2026-11-26, web updated 2026-12-01)

| Client | Passing | XFAIL | Notes |
|---|---|---|---|
| Web | 334 / 357 (2026-12-01) | 23 | plain wikilinks (12 + `es-plain-wikilink`), tags (3), `$` math (2), BOM (2), frontmatter split (2), empty task, `===`. `![[…]]` embeds, LFM 1.1 sizes/kinds, the fenced YouTube line and plain-text alt pass since 1.1. |
| Apple | not run | — | expected gaps by inspection: soft breaks, wikilink heading/escape/image embeds, `$` pairing, tags `(`, frontmatter edge cases (§8) |
| TUI | not run | — | expected gaps by inspection: breaks (soft and hard), mark, tags, wikilinks, footnote numbering, nested/list callouts (§8) |

---

## 8. Renderer disagreements found (audit of 2026-11-26) and what the vectors pin

Found by running the web renderer on every vector, by running glamour 0.10 with the TUI's style on probes, and by reading the Apple parser (`LumiKit/Markdown/MarkdownParser.swift`, `LumiUI/Markdown/Document/MarkdownAttributedBuilder.swift`). "By inspection" means not executed.

| # | Area | Web (marked) | Apple (swift-markdown) | TUI (glamour/goldmark) | Pinned (vector) |
|---|---|---|---|---|---|
| 1 | Soft break | `<br>` | space (`.softBreak` → " ") | space (paragraph reflow) | line break, Q8 (`breaks.json`) |
| 2 | Hard break | `<br>` | line separator | **lost**: reflow turns it into a space (executed) | line break (`break-004/005`) |
| 3 | Empty task `- [ ]` | text `[ ]`, but `taskMarkers()` counts it, so toggles hit the wrong task | unverified | task | task (`task-empty`) |
| 4 | `- [ ]foo` | not a task | not a task (by inspection) | **task** (goldmark is lenient, executed) | not a task (`task-no-space`) |
| 5 | Wikilinks | printed literally in the reader | link to `target.md`, `#heading` dropped | printed literally (navigation only, `findLinks`) | `wikilink` node (`wikilinks.json`) |
| 6 | `![[img.png]]` | literal | rewritten to `img.png.md` (markdown embed) | literal | image embed (`embed-image`) |
| 7 | `\[[x]]` | text | pre-pass ignores the escape → link | literal | text (`wiki-escaped`) |
| 8 | Tag boundary | after space or `(`; also mid-word after a token boundary (`a#b` → tag) | after whitespace only | no tags | start / whitespace / `(`; never mid-word (`tag-intraword`, `tag-paren`) |
| 9 | Tag first char | letter or `_` | digit allowed if a letter follows | — | digit allowed (`tag-leading-digit`) |
| 10 | Tag in link text | tag chip inside the link | plain | — | plain (`tag-in-link`) |
| 11 | `===a===` | `=` + mark(`a=`) | text | literal | text (`mark-triple`) |
| 12 | `==mark==` | mark | mark | literal `==…==` | mark |
| 13 | Footnote numbering | first reference | first reference | **definition order** | first reference (`fn-order`) |
| 14 | Undefined `[^x]` | literal | literal | numbered | literal (`fn-undefined`) |
| 15 | Duplicate definition | first wins | first wins | last wins | first wins (`fn-duplicate-def`) |
| 16 | Indented line after a definition | not joined (becomes code) | not joined | joined | not joined (`fn-continuation`) |
| 17 | Nested callout | yes | yes | no (prints `[!tip]` in a quote) | yes (`callout-nested`) |
| 18 | Callout in a list item | yes | yes (≤ 3 spaces of indent) | lifted out of the list | yes (`callout-in-list`) |
| 19 | Callout kind `[!my-kind2]` | note | note | not detected (letters only) | note (`callout-dash-kind`) |
| 20 | Fold `+`/`-` | `<details>` | fold | ignored | fold (`callout-fold-*`) |
| 21 | `$…$` math | none (literal) | yes, but pairs any two `$` on a line: `$5 e $10` → math | none | Obsidian/pandoc rule (`inl-math*`) |
| 22 | YouTube image line inside a fence | **rewritten to an `<iframe>` string inside the code** (liftMediaEmbeds runs before lexing) | code | code | code (`emb-youtube-in-fence`) |
| 23 | Leading BOM | kept: `# Title` becomes a paragraph, frontmatter missed | by inspection: cmark strips it for the body, `Frontmatter.split` misses frontmatter | printed (executed) | stripped (`norm-bom-*`) |
| 24 | Frontmatter closer `...` | accepted (`hover-preview.ts`) | accepted (`HoverPreview.swift`) | — | not a closer (`fm-dots`) |
| 25 | Empty frontmatter `---\n---` | not recognised | not recognised (`Frontmatter.split`) | — | recognised, server rule (`fm-empty`) |
| 26 | Inline `<script>x</script>` | dropped | tags dropped, **text `x` shown** | — | dropped (`inl-script-inline`) |
| 27 | Image alt with markup | raw markdown (`*a* b`) | plain text | — | plain text (`edge-image-alt-formatting`) |
| 28 | Code `lang` case | lowercased | as written | as written | lowercased (`code-lang-case`) |
| 29 | Default callout title | first letter uppercased | builder: first letter; legacy `MarkdownView`: `.capitalized` (`My-Kind2`) | label as written, first letter uppercased | first letter uppercased |

### Follow-ups by client (not in this WP)

- **Web:** render wikilinks/embeds in `markdown.ts` (route through `link-open.ts`); strip the BOM in `renderBlocks`; make the empty task a task (and keep `taskMarkers()` in step); tag boundary, leading digit, no tags in links; `==` closer; run `liftMediaEmbeds` on lexer tokens instead of raw lines; `$` math (lazy, like mermaid); image alt plain text; frontmatter helper = server rule. Each fix deletes its XFAIL entry.
- **Apple:** soft break → line break in `MarkdownAttributedBuilder` and `InlineRenderer`; wikilink heading kept, escape honoured, image-extension embeds; `$` delimiter rule; tag boundary `(`; inline raw HTML content dropped; lowercase lang; frontmatter split = §2.2; then add the LumiKit adapter test.
- **TUI:** move from "segments + glamour" to a goldmark AST pass that produces the tree first and renders it second (mark, tags, wikilinks, nested callouts, footnote numbering, breaks preserved), then add the adapter test; disable goldmark's DefinitionList.

---

## 9. Versioning

- This is LFM **1.4**. Additive changes (a new reserved form becoming live, a new callout alias) bump the minor version and add vectors; changing a pinned behaviour bumps the major version and needs owner approval.
- **Clarified in 1.4** (2026-12-22, no pinned vector changes): BMP status characters (§3.4), an unclosed inline `<script>` (§3.9), footnotes away from column 0, removed definition lines and references inside definitions (§3.12), `\\|` in embed fields (§3.14), where a rendered table ends (§3.15), the block id of an embed (§3.16).
- Notes do not declare a version. If one is ever needed, frontmatter `lfm: <version>` is reserved for it.
- **1.1** (2026-12-01, owner decision): embed size and alignment (§3.14); `video`, `audio` and `pdf` embed kinds (§3.7, §3.11). Two 1.0 pins moved with the owner's approval, both of which 1.0 had left open on purpose ("renderers MAY specialise by extension"): `![doc](file.pdf)` is now `kind: "pdf"` (vector `emb-pdf`), and `![[x.mp4]]` / `![[x.mp3]]` / `![[x.pdf]]` are media embeds instead of note transclusions. A 1.0 note renders the same in 1.1 unless it ends an embed's alias/alt with a field that is a valid size or alignment, or embeds one of those file types. The suite files that need 1.1 declare `"lfm": "1.1"`.
- **1.2** (2026-12-01, owner request): note transclusion rendering, block ids and heading / block links (§3.16). One reserved form went live: `^id` at the end of a block is hidden and carried as `"id"` (the three `res-anchor-*` vectors moved from `reserved.json` to `refs.json` with their 1.2 trees). Same-note targets (`[[#h]]`, `![[#h]]`) are wikilinks / note embeds with an empty `target`. A 1.1 note renders the same in 1.2 unless a line ends with ` ^id`.
- **1.3** (2026-12-03, owner request "mais opções de marcações … funcionando como um toggle"): task statuses and compound markers (§3.4). Two 1.0 pins moved with the owner's approval: `- [-] cancelled` and `- [/] half` are task items now (`task-dash-status` and `task-slash-status` moved from `tasks.json` to `task-status.json` with their 1.3 trees). A 1.2 note renders the same in 1.3 unless a list item starts with a one-character marker other than `[ ]`, `[x]`, `[X]`, or with a compound marker. Clients that do not render statuses yet list the `task-status` cases in their XFAIL tables.
- **1.4** (2026-12-10, SPEC-QUADRO-VIVO §10.1, wave QV0): the `comment` callout kind (12 kinds) and the block id on a callout's title line, so a comment can be linked and replied to by id. Additive: a 1.3 note renders the same unless it uses `[!comment]` (older renderers fall back to the `note` style) or ends a callout's title line with ` ^id` (older renderers show the marker as text). Vectors: the `comments` suite.
