# Phase 3 research 05: language design ("markdown on steroids")

Team: Language Design (PL research; prior art MDX, Markdoc, Typst, Org-babel, Dataview/Templater, Notion formulas).
Status: discovery. Nothing here is implemented. Every recommendation is open for the owner to decide.

## TL;DR

1. **Don't build a new language.** Build **LFM (lumi-flavoured markdown)**. It is a pinned profile of CommonMark 0.31 + GFM + the
   Obsidian conventions lumi already renders, plus **one** programmable extension point, the ` ```lumi ` fenced block, and
   one inline form, `` `= expr` ``. Both degrade to a code block or a code span in any other editor (GitHub, Obsidian, vim).
2. The programmable layer is **total and declarative**: queries, expressions, typed actions and templates. It has no loops,
   no user-defined recursion, no I/O, no JS. Notes are shared, federated and published, so a note must never run
   code. Templater-style JS and MDX-style components are rejected.
3. **Computed output is never written to the file or to the CRDT.** It lives only in the render layer. A write happens only when
   a user acts (a toggle, a button, "congelar resultado"), and it is a minimal ranged op, the same as today.
4. **Buttons call the same typed Lumi Ops the AI harness and the `lumi` CLI use.** The ops are one registry with one schema and one
   capability check. An action from a note never runs by itself. It always shows a confirmation preview.
5. **Step zero is not new syntax.** Today three parsers (marked, swift-markdown, goldmark/glamour) each re-implement
   the lumi dialect by hand, and no markdown conformance vectors exist. Pinning that dialect (LFM 1.0 + shared vectors) is
   the highest-leverage, lowest-risk item. The programmable layer depends on it.
6. Implement the evaluator **once** (a Rust `lumi-core`, the same model as yrs). Ship it as WASM for the web, a static lib for Apple
   and wazero-WASM for the CGO-free TUI and the server. Three hand-written evaluators would drift, as three kanban
   parsers already have to be kept in step by hand.

---

## (a) Current state, with evidence

### Three parsers, one dialect by convention only

| Client | Parser | Lumi additions done by hand | Size |
|---|---|---|---|
| Web | `marked@^18` (`web-client/package.json:32`), `new Marked({ gfm: true, breaks: true })` at `web-client/src/lib/markdown.ts:202` | footnotes pre-scan (`:127-151`), `#tag` / `==mark==` / footnote-ref inline extensions (`:204-252`), callouts in the `blockquote` renderer (`:290-306`), mermaid/math fences (`:262-275`), media-embed lifting (`:432-472`) | 501 lines |
| Apple | `swift-markdown` 0.5 (cmark-gfm) (`apple-client/Package.swift:16`), wrapped in its own AST (`LumiKit/Markdown/MarkdownAST.swift`, 186 lines) | footnotes, callout markers, inline math/mark lifted into private-use tokens, then a wikilink pre-pass (`LumiKit/Markdown/MarkdownParser.swift:9-20`) | 860 + 1042 (LivePreview) lines |
| TUI | glamour 0.10 → goldmark 1.7.8 (`tui-client/go.mod:9,40`) | prose split into segments for callouts, footnotes and mermaid before glamour (`tui-client/ui/prose.go:161-371`) | 381 + 650 + 623 lines (prose/reader/inline) |

Findings:
- **No markdown conformance vectors exist.** The shared fixtures are `bookstatus.cases.json`, `kanban/` and `canvas/`
  (`web-client/src/test/fixtures/`, mirrored in `apple-client/Tests/Fixtures/`). The CRDT protocol has normative vectors
  (`docs/CRDT-CLIENT-PROTOCOL.md` §9). The rendered dialect has none. `SPEC-PARTE2.md` §7 only says "one prose system (web `app.css` is the reference)".
- **Likely real divergence: soft line breaks.** The web sets `breaks: true` (`markdown.ts:202`), so a single newline becomes `<br>`.
  cmark-gfm and goldmark default to CommonMark, where a soft break is a space. Apple's AST keeps `.softBreak` and `.lineBreak` as
  separate cases. This is not yet checked against the renderers, so the first vector should settle it. It matters for portability: Obsidian is
  `breaks`-like, GitHub is not.
- **Task identity is positional.** `taskMarkers` and `taskToggle` (`markdown.ts:162-185`) address the *n*-th checkbox, and Apple mirrors this
  (`LumiKit/Markdown/MarkdownTasks.swift:38,55`). That works for a toggle in one rendered view. It is not enough for ops sent from another note,
  the AI or the CLI, because a concurrent insert of a task above shifts the index.
- **The fenced info string is already the de facto component mechanism.** ` ```mermaid ` and ` ```math ` are drawn by a lazy pass on the web
  (`markdown.ts:268-272`, chunk `mermaid-render-*.js` 640 KB / 153 KB gz) and by the Mac `MermaidView`. The TUI draws a framed
  "◇ mermaid · kind" block (`tui-client/ui/mermaid.go:20-27`). So ` ```lumi ` follows an existing pattern rather than adding a new one.
- **Security posture to preserve:** DOMPurify with `FORBID_TAGS` covering `script, form, button, textarea, select…` (`markdown.ts:67-68`).
  The only input that survives is a *disabled* checkbox: "interactivity is added by the view, never by note content" (`markdown.ts:14-15`).
  The programmable layer must keep this invariant. Note content describes *what*, and the trusted view renders the control.
- **Incremental render exists on the web.** There is a per-block sanitised-HTML LRU (`markdown.ts:330-345`, 800 entries) keyed by block source, and
  `renderStats()` for tests. A lumi block can fit into it by adding a dependency key.
- **The structured-format pattern costs three implementations each time.** Kanban: TS `kanban.ts` 388 + `kanban-edits.ts` 189 lines, Swift
  `Structured/Kanban/*` 1328 lines, Go `tui-client/kanban/kanban.go` 310 lines, all kept in step through shared fixtures. Canvas is the same.
- **The kanban fixtures already carry metadata:** `@{2026-12-01}` dates, `#design` tags and `[[linked note]]` in card text
  (`web-client/src/test/fixtures/kanban/basic.md`). There is no task metadata model beyond the raw text.
- **Indexing:** there is no book-wide structured index anywhere. Search is out of scope server-side ("placeholder… trigram",
  `SPEC.md:532`). Apple has a local fuzzy file search (`LumiKit/Search/VaultSearch.swift`). The server parses frontmatter for
  `title`/`tags` only (`server/internal/notes/notes.go:357-397, 525`).
- **Sealed books (upcoming)** hide note text, paths, titles and tags from the server (`docs/SPEC-ESPELHO-SELADO.md` §B3). So the
  server **cannot** index or evaluate a sealed book. Evaluation must be able to run on the client.
- **The TUI release is `CGO_ENABLED=0`** (CLAUDE.md, Releases). A shared native core must reach Go without cgo.
- **Web bundle today** (`web-client/dist`, built 2026-11-24): 195 assets, main entry `index-BEBse_D9.js` 622,749 B / 205,686 B gz.
  The programmable layer must stay entirely lazy and must not add to this chunk.

---

## (b) Proposals, ranked by impact and effort

| # | Proposal | Impact | Effort | Phase |
|---|---|---|---|---|
| P0 | **LFM 1.0 spec + render-tree conformance vectors** for all three clients. Fix the divergences found (soft breaks first). | high | M | 3.0 |
| P1 | **Lumi Ops registry** (typed, JSON Schema). One registry for AI, CLI and buttons, each op lowering to minimal ranged edits. Co-owned with the AI team. | high | M | 3.0 |
| P2 | **Derived book index** (tasks, fields, links, tags, headings, frontmatter) + extraction vectors | high | L | 3.1 |
| P3 | **` ```lumi ` query blocks**, read-only views (list/table/tasks/count/board) | high | M | 3.1 |
| P4 | **Inline fields `key:: value` and stable anchors `^id`** (Obsidian-compatible) | high | S | 3.0 |
| P5 | **`lumi-core` in Rust** (index extraction + query + expressions), WASM / staticlib / wazero | high | XL | 3.1 (start), 3.2 |
| P6 | **Inline expressions `` `= expr` ``** (progress, counts, date math) | medium | M | 3.2 |
| P7 | **Templates** (creation-time substitution, Obsidian `{{date}}`/`{{title}}` compatible) | medium | S | 3.2 |
| P8 | **Sprint/project conventions** (frontmatter `type: sprint`, `sprint::` field) + board views over queries | high | M | 3.2 |
| P9 | **Action buttons** bound to Lumi Ops, with a confirmation preview | medium | M | 3.3 |
| P10 | **Op hooks** (actor-local derived edits, e.g. "moved to Done ⇒ set `completed::`") | medium | L | 3.4 / maybe never |
| — | New standalone language / file extension, MDX components, embedded JS (Templater/DataviewJS) | — | — | **rejected** |

### Why not a new language

The case for a new syntax (Typst-, Markdoc- or MDX-style) fails on four of lumi's constraints at once:
- **Portability.** `{% query %}` (Markdoc) and `<Query/>` (MDX) print as raw syntax noise in Obsidian and GitHub, and MDX does not even parse there.
  A fenced block prints as a tidy code block, and `key:: value` prints as plain text.
- **Ecosystem.** Users bring Obsidian books. Kanban, JSON Canvas and callouts are already Obsidian-compatible (`SPEC-PARTE2.md` §5-6).
  A new language would break the main promise: "your files stay yours".
- **Security.** Any general-purpose programmable surface in a *federated* note is a remote-code vector. A total query DSL
  has a bounded cost and nothing to escape from.
- **Cost.** Three renderers would each need a new block parser. A disciplined extension reuses the CommonMark parse and adds only the
  contents of one fence plus one inline-code form.

"Markdown on steroids" is still the right *product* framing. The steroids sit in the **view and index layer**, not in the grammar.

### P0: LFM 1.0 (pin what exists)

LFM 1.0 = CommonMark 0.31.2 + GFM (tables, task lists, strikethrough, autolinks) + the following, which are already shipped and now become normative:
YAML frontmatter; `> [!kind]±` callouts (the 11 kinds plus aliases, `markdown.ts:189-196`); `==mark==`; footnotes; `#tag`
(the `markdown.ts:220-236` regex); `[[wikilink|alias#heading]]`; ` ```math ` and `$…$`; ` ```mermaid `; YouTube/Vimeo image-embeds;
Obsidian kanban notes; and JSON Canvas files.

Conformance format: `spec/lfm/vectors/NNN-name.md` paired with `NNN-name.tree.json`. The tree is a **normalised block/inline tree**,
not HTML, because the TUI and Mac do not produce HTML. Example node shapes: `{"t":"callout","kind":"warning","fold":"+","title":[…],"body":[…]}`,
`{"t":"task","checked":false,"anchor":"^a1","fields":{"due":"2026-12-01"}}`. Every client gets a test that maps its own AST to this tree.
Target: **≥ 150 vectors** at 1.0, including the CommonMark spec examples that touch lumi extensions, CRLF, BOM, nested callouts,
tasks inside callouts, fences inside lists, and surrogate pairs.

### P4: inline fields and anchors (Obsidian Dataview / block-ref compatible)

```markdown
- [ ] Revisar contrato [due:: 2026-12-03] [owner:: @ana] [pts:: 3] ^rev-contrato
status:: em andamento
```
- `key:: value` on its own line belongs to the note. `[key:: value]` inside a line belongs to the enclosing list item or task.
  Both are Dataview syntax, so they are already familiar and render as plain text elsewhere.
- `^id` at the end of a block is a stable anchor (Obsidian block refs). **Ops address tasks and cards by anchor when there is one, otherwise
  by (note, normalised line text, occurrence)**, resolved at apply time against the current text. Positional indexes are only for
  the local view (today's `taskToggle`).
- Anchors are **never auto-inserted on render or index**, because that would cause churn. An anchor is written only by a user action that creates a durable
  reference ("copiar link do bloco", AI "lembre deste item"). That write is one ranged insert.
- Field values are typed by the lexer: ISO date/datetime, duration (`3d`, `2h`), number, bool, `[[link]]`, `@user`, list (`a, b`), string.

### P3 + P6: query blocks and expressions

#### Surface syntax (examples)

````markdown
```lumi
tasks from "projetos/" and #sprint-12
where !done and due <= today + 7d
sort due asc, pts desc
group by file
```

```lumi
table title, status, pts, due from #cliente
where status != "arquivado"
sort updated desc
limit 20
```

```lumi
board tasks from [[Sprint 12]] by status
columns "a fazer", "em andamento", "feito"
```

Progresso: `= progress(this.tasks)` · Pontos restantes: `= sum(this.tasks where !done, pts)`
````

#### Grammar fragment (EBNF, informative)

```ebnf
block      = query | button | let ;            (* one statement per ```lumi fence in 3.1 *)
query      = view source? where? sort? group? limit? columns? ;
view       = "list" | "tasks" | "count"
           | "table" field_list
           | "board" ("tasks" | "notes") "by" path ;
source     = "from" src_expr ;
src_expr   = src_term { ("and" | "or") src_term } ;
src_term   = ["not"] ( STRING            (* folder prefix, book-relative *)
                     | TAG | WIKILINK     (* notes linking to / linked from *)
                     | "this" | "(" src_expr ")" ) ;
where      = "where" expr ;
sort       = "sort" path ["asc"|"desc"] { "," path ["asc"|"desc"] } ;
group      = "group by" path ;
limit      = "limit" INT ;                    (* hard cap 1000 *)
columns    = "columns" STRING { "," STRING } ;
button     = "button" STRING "->" op_call ;   (* phase 3.3 *)
op_call    = IDENT { "." IDENT } "(" [arg { "," arg }] ")" ;
arg        = IDENT ":" expr ;
expr       = or_e ;  or_e = and_e { ("or"|"||") and_e } ;
and_e      = not_e { ("and"|"&&") not_e } ;  not_e = ["!"|"not"] cmp ;
cmp        = add [ ("="|"!="|"<"|"<="|">"|">="|"in"|"contains") add ] ;
add        = mul { ("+"|"-") mul } ;  mul = unary { ("*"|"/"|"%") unary } ;
unary      = ["-"] postfix ;  postfix = atom { "." IDENT | "[" expr "]" } ;
atom       = literal | path | call | list | "(" expr ")" ;
call       = IDENT "(" [expr { "," expr }] ")" ;   (* built-ins only; no definitions *)
literal    = NUMBER | STRING | DATE | DURATION | "true" | "false" | "null" | "today" | "now" ;
```

Built-ins: a fixed list of about 40 functions, versioned with the spec: `len sum min max avg round floor ceil progress contains startswith lower upper
date dur weekday format_date link default choose filter map sort first last unique flat join split…`. `filter` and `map` take a lambda-free
predicate form (`filter(list, done)`), so no closures and no recursion are possible.

#### Evaluation model
- **Pure function:** `eval(ast, indexSnapshot, ctx{this, today, tz, viewerCaps}) → Result`. It has no side effects, no network and no clock beyond
  `today`/`now` captured once per render. Equal inputs give byte-equal results on every client. Results are cached under the key
  `(ast hash, index generation of the referenced sources, today)`.
- **Bounded:** at most 100k row visits, 1000 result rows and 20 ms wall time per block. When a block exceeds a bound it renders as an inline error:
  "Consulta grande demais — refine o `from`". It never blocks input.
- **Static types:** the parser type-checks against the field types in the index. Errors render in place, with the line and column mapped to
  the fence source so the editor can underline them.
- **Determinism rules (normative):** strings compare by Unicode scalar after NFC + simple case fold. Locale collation is not used, because ICU
  differs across macOS, browsers and Go. Numbers are IEEE f64, formatted with shortest round-trip and localised (pt-BR `1.234,5`) only at render.
  Dates are civil dates in the viewer's tz. `today` depends on the viewer by design, which is acceptable because the result is never persisted.
- **Scope:** a query sees **only the book it lives in**. Cross-book and cross-account queries are not allowed, to prevent federation and sealed-book leaks.
  Roles are per vault today, so "what the viewer can read" equals "this book". If per-note ACLs ever arrive, the index must filter by them.
- **Reactivity:** the index publishes a generation counter for each folder prefix, tag and link target. A block re-evaluates when its
  source key or its dependency generations change. On the web this plugs into the `renderBlocks` LRU (`markdown.ts:362`) as an extra
  cache-key component.
- **Interactivity inside results:** a task row toggles through the `task.toggle` op on the *source* note. That is one ranged op in that note's CRDT
  (or a 3-way `/diff` in the TUI). Board drag in a query view sends `field.set` on the card's note. This is a **cross-note** write, so it is not atomic
  across notes. Each write is one field and idempotent by value, which is acceptable.

#### Render per client
- Web: the ` ```lumi ` fence renders a `<div class="md-lumi" data-src-hash>` placeholder. The view mounts trusted Svelte widgets into it, with
  the same lazy pattern as mermaid. Live Preview shows the widget when the caret is outside the fence and the source when it is inside (Obsidian behaviour).
- Mac: a `MarkdownBlock.lumi(ast)` case. Native SwiftUI table, list and board views using the shared prose tokens.
- TUI: a framed block (like mermaid: "◇ lumi · tasks (12)"), with tables in lipgloss. Rows and buttons are hint targets (`f`), and `x` toggles a task.
- Other editors: a code block that shows the query, which is still meaningful to a human reader.

### P5: one evaluator, `lumi-core`

| Option | Parity | Perf | Fits constraints | Verdict |
|---|---|---|---|---|
| Three native evaluators (TS/Swift/Go) + vectors | drifts (date math, collation, f64 formatting) | best per platform | yes | acceptable for P0/P4 extraction only |
| TS once: JSC on Mac, goja in TUI/server | good | goja is about 10-30× slower than V8 | yes (CGO-free) | fallback |
| **Rust `lumi-core`**: WASM (web), staticlib (Apple, next to yswift's yrs), WASM via wazero (TUI, CGO-free; server) | identical by construction | best | yes; Rust is already in the tree (`server/third_party/y-crdt`) | **recommended** |

Budgets: WASM ≤ **120 KB gz**, loaded only when the open note contains a lumi fence or `` `= ``, and kept off the main chunk.
The core owns: LFM *index extraction* (tasks, fields, anchors, links, tags, headings, frontmatter), the query and expression parser, the type checker and the evaluator.
The clients keep their own markdown *renderers* in 3.x. Unifying rendering is a later and separate decision (Q6).

### P2: the derived book index

- **Contents per note:** id, path, kind, frontmatter (typed), headings, links out, tags, inline fields, and tasks/cards (text, checked, anchor, fields,
  line range, parent heading or column). The index is derived and rebuildable at any time, and it is **never written into the book directory**.
- **Where it lives:** web IndexedDB `lumi-index` (keyed by server, account and vault, like `lumi-offline`); Mac `Application Support/lumi/index/`;
  TUI `<UserCacheDir>/lumi/books/<id>.index`. It is wiped together with the replicas on sign-out, `session.ended` or `vault.revoked` (LGPD, same path).
- **Where it comes from:**
  - Normal books: the server serves `GET /api/vaults/:v/index?after=N`, driven by the same `seq` as `/changes`. Capability: `note.read`.
  - Sealed books, local books and TUI/Mac with local files: the index is built on the client from the files or replicas.
  - In both cases the same `lumi-core` produces it, so the output is identical.
- **Budgets (10k notes, M1 / mid-range laptop):**
  - cold build ≤ 1.5 s, in a Web Worker on the web;
  - incremental update ≤ 2 ms per changed note, debounced 150 ms after the CRDT observe;
  - query p95 ≤ 8 ms;
  - first render of ≤ 200 rows within one frame (16 ms), virtualised above that;
  - index RAM ≤ 30 MB.

### P7: templates

- Templates are notes in `templates/` (a book setting). They are substituted **once, at creation**. The output is normal text written by the user's
  action, so it causes no churn. Placeholders are Obsidian core-compatible: `{{title}}`, `{{date}}`, `{{date:YYYY-MM-DD}}`, `{{time}}`. Lumi adds
  `{{prompt "Nome do cliente"}}` (an input sheet), `{{cursor}}` and `{{= expr}}` (one evaluation through `lumi-core`, with no I/O).
- There is no JS (Templater is rejected). The AI and the CLI create notes from a template through the `note.create{template}` op.

### P8: projects and sprints, as conventions

```markdown
---
type: sprint
start: 2026-12-01
end: 2026-12-14
goal: Livros selados M1
---
# Sprint 12
`= progress(tasks from this or links_to(this))` concluído

```lumi
board tasks from links_to(this) by status
```
```
A card or task joins a sprint with `[sprint:: [[Sprint 12]]]`, or by living on a kanban note that links to the sprint.
Velocity and burndown are `` `= ` `` and `chart` views over the index (a `chart` view comes in 3.2 and reuses the dataviz tokens).
`sprint.create`, `sprint.close` (carry over unfinished tasks) and `card.move` are Lumi Ops, so the UI, AI, CLI and buttons share them.

### P1 + P9: Lumi Ops, and buttons as their UI

- **Registry:** `spec/ops/v1/*.json` (JSON Schema). Each op has: name, args, required capability, `destructive: bool`, and a deterministic *lowering* to
  ranged edits given the current text. Starter set: `task.toggle`, `task.add`, `field.set`, `card.move`, `card.add`, `column.add`,
  `note.create`, `note.append`, `heading.append`, `sprint.create`, `sprint.close`, `canvas.node.add`, `canvas.edge.add`.
- **Implementations:** the lowering runs in `lumi-core` on clients. On the server it applies through the CRDT (normal books only). The CLI uses the TUI's 3-way
  `/diff` path, so the CRDT rules hold everywhere.
- **Buttons:** ` ```lumi\nbutton "Fechar sprint" -> sprint.close(sprint: this)\n``` `. Rules:
  1. A button runs only on a click, `Enter` or hint activation. Opening, rendering, an AI read or a mirror sync never runs it.
  2. Before anything is applied, a **preview sheet shows the exact effect**: "Vai mover 4 tarefas para [[Sprint 13]] e marcar a sprint como fechada".
     There is a one-key confirm (`y`/`Enter`) and an "não perguntar de novo para este botão" option, which is remembered per device and per button source hash.
  3. The op runs with the **clicker's** capabilities, never the author's. This prevents a confused deputy: a viewer's click on a write op is refused with
     "Você não tem permissão para editar este livro".
  4. `destructive: true` ops (delete, rename or move of notes, role and share changes, cross-book) **cannot be bound to buttons** in v1.
  5. Read-only contexts (Viewer role, read tickets, mirrors, publish reader) render buttons as inert labels.
- **Op hooks (P10)** run actor-local only: the derived edit rides in the *same transaction* as the op that triggers it, on the device that issued it.
  There is never an observer-triggered automation. If every connected client reacted to an observed change, N clients would write the same edit N times,
  and CRDT merges would duplicate inserts. This is the main trap in "comportamento programável" on a CRDT, and it is the reason hooks are deferred.

---

## (c) Contract and spec deltas

1. **New `docs/SPEC-LFM.md` (normative)** containing:
   - §1 the dialect (LFM 1.0, which pins today's behaviour; decide soft breaks, see Q3);
   - §2 inline fields and anchors;
   - §3 the ` ```lumi ` block and `` `= ` `` grammar;
   - §4 types and determinism rules;
   - §5 evaluation bounds and errors;
   - §6 the security model (scope, no I/O, click-only actions, clicker capabilities);
   - §7 the conformance vector format and the status table per client (as in the CRDT protocol).
2. **New `spec/ops/v1/`**, a registry shared with the AI-harness research (that team owns the transport). `docs/CRDT-CLIENT-PROTOCOL.md` gains
   §14 "Op lowering": every op lowers to minimal ranged ops, anchors resolve at apply time, and a stale anchor fails with `409 anchor_not_found`
   instead of guessing.
3. **`docs/SPEC-PARTE2.md`:**
   - §7 points to SPEC-LFM.
   - §5 Kanban: cards may carry inline fields and anchors, the board shows chips for `due`, `pts` and `owner`, and the `@{date}` kanban dates are read as `due`.
   - New §: query views, in Reading | Live | Source.
   - Keymap additions, kept the same on all three clients:
     - inside a lumi widget, `x` toggles, `Enter` opens the source note and `gs` jumps to the source fence;
     - `:freeze` / "congelar resultado" writes a static snapshot of the result as markdown, in one ranged insert.
4. **Server (`SPEC.md`):**
   - `GET /api/vaults/:vault/index?after=N` (capability `note.read`; `410 resync_required` like `/changes`; no sealed books).
   - Optional `POST /api/vaults/:vault/query` for the CLI and AI on normal books, running the same core with the same bounds.
   - No new migration in 3.1: the index lives in a derived table, `note_index` (migration 0014+; sealed books take 0013).
5. **SPEC-ESPELHO-SELADO:**
   - Sealed books: the index and evaluation are client-only, and the server endpoints refuse them with `409 sealed`.
   - Publish mirror: in 3.1 the public reader renders lumi blocks as their code fallback. Live evaluation on publish comes later; it is scope-safe because a
     mirror holds only published notes, but it costs bundle size.
6. **Sign-out and LGPD:** `lumi-index` is added to the wipe list next to `lumi-offline`.

---

## (d) Risks

- **Scope creep into a general-purpose language.** Every Dataview user eventually asks for DataviewJS. Mitigation: a spec rule that says "the language is
  total; new power comes from new built-ins or ops, reviewed like API changes". Built-ins are versioned (`lfm: 1.1` in frontmatter only if needed).
- **Cross-client drift.** Three kanban parsers already need constant syncing. Without `lumi-core`, query semantics (dates, sorting, number formatting)
  will drift. Mitigation: P5 plus vectors that the CI of all three clients must pass.
- **Rust is a new authoring skill on the team.** Today Rust is only a vendored dependency (yrs). Mitigation: keep the core small (target ≤ 8k LOC), and use the
  same build path as `make libyrs`. If the owner declines Rust, fall back to TS core + JSC/goja.
- **Confused deputy and social engineering through buttons.** A shared note could carry "Organizar" that actually closes a sprint. Mitigations: preview of the
  real effect, clicker capabilities, no destructive ops on buttons, and the button label shown next to the op it really calls.
- **Index cost on large books:** a cold build on the web needs every note body. Mitigation: the server-served index for normal books, a worker, a persisted
  index and incremental `after=N`.
- **Data leakage through the index.** It is a second copy of note content on the device. Mitigation: the same keying and wipe as replicas. For sealed books the index is
  encrypted at rest with the book key (the sealed design team must confirm).
- **Churn from well-meant features:** auto-anchors, auto-formatted fields, or an AI rewriting query blocks. Mitigation: spec rule "nothing writes unless a user action
  or an explicit op does", plus a CRDT test that opening, rendering and indexing a note produces zero updates (an extension of vector V17).
- **Breaking existing notes.** `key:: value` lines in existing books would start rendering as chips. That is low risk (Obsidian users expect it), but chips can be turned off
  per book.
- **Soft-break decision.** Whichever way it is pinned, notes on one client will reflow. Ship it with a changelog line and a per-book override only if users complain.

---

## (e) Questions for the owner

1. **New language or disciplined extension?**
   Options: (a) LFM, CommonMark/GFM + one ` ```lumi ` fence + `` `= ` ``; (b) a new syntax/extension (`.lumi`, Markdoc/Typst-like); (c) no programmable layer, conventions + UI only.
   **Recommended: (a).**
2. **Evaluator implementation.**
   Options: (a) Rust `lumi-core` (WASM / staticlib / wazero); (b) TS core with JSC (Mac) and goja (TUI/server); (c) three native implementations + vectors.
   **Recommended: (a).**
3. **Soft line breaks in LFM 1.0.**
   Options: (a) Obsidian-like (`breaks: true`, today's web); (b) strict CommonMark (soft break = space, GitHub-like); (c) a per-book setting.
   **Recommended: (a)**, because it matches what users see today on the web and in Obsidian. Pin it on Mac and TUI.
4. **Canonical task-metadata syntax.**
   Options: (a) Dataview inline fields `[due:: 2026-12-01]` as canonical, reading `@{date}` (kanban) and `📅 date` (Tasks plugin) as aliases; (b) emoji (Tasks plugin) as canonical; (c) frontmatter only.
   **Recommended: (a).**
5. **Dataview compatibility.**
   Options: (a) only the lumi syntax; (b) also render a documented read-only subset of ` ```dataview ` (LIST/TABLE/TASK FROM WHERE SORT LIMIT) through a translator; (c) full DQL.
   **Recommended: (b), in 3.2.** It is cheap migration value. DataviewJS is never supported.
6. **Unify markdown rendering on `lumi-core` too** (replacing marked, swift-markdown and goldmark parsing)?
   Options: (a) not in phase 3, vectors only; (b) yes, in phase 3.
   **Recommended: (a)**, to be revisited after the vectors show how much the parsers drift.
7. **Buttons in phase 3?**
   Options: (a) yes, non-destructive ops only, with a preview; (b) no, ops only through the UI, AI and CLI; (c) also allow destructive ops with a typed confirmation.
   **Recommended: (a).**
8. **Programmable automation (op hooks).**
   Options: (a) defer to after 3.3, actor-local only; (b) server-side rules (impossible for sealed books); (c) never.
   **Recommended: (a).**
9. **Live evaluation on publish mirrors.**
   Options: (a) code fallback in 3.1, live later; (b) live from day one; (c) never.
   **Recommended: (a).**
10. **Name and brand.**
    Options: "LFM", "lumi markdown", "blocos lumi" (UI). **Recommended:** "LFM" in specs, "blocos lumi" in the pt-BR UI.

## Phased path (what ships first)

- **3.0 (foundation, no new user syntax beyond fields):**
  - SPEC-LFM §1-2 and ≥ 150 vectors on three clients;
  - soft-break fix;
  - `key:: value` and `^id` rendered as chips/anchors;
  - Lumi Ops v1 registry co-designed with the AI team. `task.toggle` and `card.move` lower to the existing ranged-edit code (`taskToggle`, `kanban-edits.ts`).
- **3.1 (it becomes alive):**
  - `lumi-core` with index extraction + query;
  - the server index endpoint;
  - ` ```lumi ` list/tasks/table/count views on web and Mac, framed views in the TUI;
  - toggles from results;
  - the "zero updates on open/render/index" CRDT test.
- **3.2:**
  - `` `= ` `` expressions;
  - templates;
  - sprint conventions, board and chart views;
  - Dataview subset;
  - `:freeze`.
- **3.3:** buttons bound to non-destructive ops, with preview and clicker capabilities.
- **3.4+:** actor-local op hooks, if still wanted after 3.3 usage.
