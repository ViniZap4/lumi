---
paths:
  - "SPEC.md"
  - "docs/**"
  - "spec/**"
---

# Specs and contracts (lumi)

Read the matching spec before touching sync, books or any area below. The root CLAUDE.md has the one-line index; this is the full annotated list.

Five components live in this monorepo as git submodules: a Go server (Fiber + Postgres + yrs cgo) with an admin API, a Svelte 5 web client (plus a SvelteKit admin panel), a Go TUI, a SwiftUI Apple client, and a Svelte docs site.

Specs and contracts (read before touching sync or books):
- [`SPEC.md`](./SPEC.md): v2 vault model, data model, capabilities, API surface.
- [`docs/CRDT-CLIENT-PROTOCOL.md`](./docs/CRDT-CLIENT-PROTOCOL.md): **normative** client protocol. It covers the join rules (never seed locally, join empty and wait for SyncStep2), ranged ops only, the 3-way `/diff` with `base_state`, WS tickets, offline replicas, `crdt_epoch` lineage (§12) and the conformance vectors. Its status table tracks what each server and client implements.
- [`docs/SPEC-ESPELHO-SELADO.md`](./docs/SPEC-ESPELHO-SELADO.md): one-way mirrors (M0–M3 shipped: operations, read-only live view, publish mirrors) and sealed E2E books (design, owner decisions at the end).
- [`docs/DESIGN-LANGUAGE.md`](./docs/DESIGN-LANGUAGE.md): visual and motion language (named springs, choreography, the event→motion porting table for web/Mac/TUI).
- [`docs/SPEC-KEYMAP.md`](./docs/SPEC-KEYMAP.md): **normative** keymap allocation table for web, Apple and TUI (Space leader, `Space Space` palette, hint mode, deliberate exceptions). A key change updates this file and the `spec/vectors/keymap` data together.
- [`docs/SPEC-AI.md`](./docs/SPEC-AI.md): **normative** AI layer: runtimes R1–R4, `lpk_` agent tokens, `ai_policy`, the `ai_consents` ledger, taint and human-only confirmation of agent writes.
- [`docs/SPEC-ENTERPRISE.md`](./docs/SPEC-ENTERPRISE.md): **normative** enterprise layer (LUMI-154, waves E0–E8): threat model first, one optional organization per server, nested groups (depth 5), book kinds `standard|personal|group|org`, grants and the effective role (union, then ceilings), admins see personal books as metadata only, restricted folders enforced on every surface (access control, not operator secrecy), OIDC + GitHub SSO linked by `(issuer, sub)`, lumi's device flow for the TUI, MFA, lock-out safeguards, federation v2 org trust, and the `spec/vectors/{access,sso,device-flow}` vectors. A server with no organization behaves as before.
- [`docs/SPEC-OPS.md`](./docs/SPEC-OPS.md): `lumi-ops/1`, the operations layer: one op registry, pure planners `plan(text, args, ctx) → {edits, inverse, result}`, content addresses, the `/ops` executor and server-derived `op:*`/`ai:*` origins (summarised in CRDT protocol §14).
- [`docs/PERF-BUDGETS.md`](./docs/PERF-BUDGETS.md): **normative** performance budgets and gate policy for every client and the server (keystroke → paint, idle frames, bundle sizes, server live path); it wins over DESIGN-LANGUAGE §7 on numbers.
- [`docs/SPEC-LFM.md`](./docs/SPEC-LFM.md): LFM 1.1, the pinned markdown dialect (CommonMark + GFM + lumi's Obsidian conventions, soft breaks render as line breaks), the normalised render tree every renderer maps to, reserved syntax for later waves, embed size/alignment (`![[x.png|400|center]]`), and the `spec/vectors/lfm` conformance vectors.
- [`docs/SPEC-DATES.md`](./docs/SPEC-DATES.md): **normative** dates: the shared date-token reader (Tasks, Dataview, Kanban, reminders, frontmatter), recurrence, `date.set`/`agenda.read`/`daily.open`, agenda/calendar views, reminders and the `lpc_` ICS feed.
- [`docs/SPEC-TEMPLATES.md`](./docs/SPEC-TEMPLATES.md): **normative** templates (`Modelos/`, Obsidian-compatible placeholders, one shared renderer), folder rules in book settings, `template.*` and `task.promote`.
- [`docs/SPEC-PROJECTS.md`](./docs/SPEC-PROJECTS.md): **normative** project management in markdown (projects, backlog, sprints, milestones, epics, issues, roadmap, velocity) and the task status registry (`[/]`, `[-]`, `[!]`, compound `[x!]`).
- [`docs/SPEC-QUADRO-VIVO.md`](./docs/SPEC-QUADRO-VIVO.md): proposal (LUMI-267) for the "Quadro vivo": branching flow boards (`step`/`to` on `issue_statuses`, `lumi-flow` on note boards, never trap a card), the written stage `trail`, task progress and overdue, issues that follow their tasks, `[!comment]` callout comments with `comment.*` ops, and the `spec/vectors/quadro` vectors.
- [`docs/SPEC-NAVEGACAO.md`](./docs/SPEC-NAVEGACAO.md): **normative** navigation: pane-local back/forward history (`Ctrl-o`/`Ctrl-i`, `⌘[`/`⌘]`), the Issues display toggle, hint mode `f` everywhere (`Space h` in the vim editor), the floating issue panel, independent windows, per-type icons (SF Symbol / web path / TUI glyph) and loose files (`⌘O`, `lumi open <path>`).
- [`docs/SPEC-CORES-TIPOS.md`](./docs/SPEC-CORES-TIPOS.md): **normative** colours and styles by kind: the tone vocabulary (theme tone names, never hex), the kind table (icon + default tone per note/project/issue type/cycle/canvas/board/folder/attachment), issue type tones, folder styles (`explorer.folders` in book settings, `s` picker), kind icons before internal links, and the `spec/vectors/kindstyle` vectors.
- [`docs/SPEC-PROPRIEDADES.md`](./docs/SPEC-PROPRIEDADES.md): **normative** typed properties: the types (text, number, date, datetime, checkbox, list, tags, select, multiselect, person, note, status), where a key's type comes from (built-in issue fields, the book's `properties:` schema, well-known keys, inference), suggestion sources, typed editors and keys (`a`, `d d`, date words), user property keys in `note.meta.set` (registry 1.11.0), and the `spec/vectors/props` vectors.
- [`docs/SPEC-NAVEGACAO-PROJETOS.md`](./docs/SPEC-NAVEGACAO-PROJETOS.md): **normative** moving around a v2 project: six views `1` Quadro … `6` Relatórios (immediate digits, `v` picker, Backlog as lens + Ciclo column), focus zones and the panel as a window (`Ctrl-w h/l`), a view change updates the history entry, the sprint ruler (`[c`/`]c`, `[C`/`]C`, `g a`, `c` picker, `g42⏎` / `:ciclo 42`), the N1 brief per client, and the `spec/vectors/projnav` vectors.
- [`docs/SPEC-PARTE2.md`](./docs/SPEC-PARTE2.md): part 2 UX and format contract (floating explorer, note splits, hover preview, Kanban, JSON Canvas, `lumi://` + `lumi open`, admin user login).
- [`docs/SPEC-LIVROS.md`](./docs/SPEC-LIVROS.md): the books model. It covers the account key `(server_url, username)`, the shared `~/.config/lumi/books.yaml` (byte-identical between Apple and TUI), the SSE feed `GET /api/events`, `GET /api/vaults/:id/changes?after=N` and the 7-state sync status. It ends with the owner's decisions.
