# lumi "Quadro vivo": branching flow, stage history, task progress, overdue, issues that follow their tasks, and comments

- Status: **proposal, defaults adopted until the owner reviews them** (written 2026-12-08). Epic **LUMI-267**, children LUMI-261 (task progress), LUMI-262 (task system gaps), LUMI-263 (comments), LUMI-264 (issue follows its tasks), LUMI-265 (branching flow and colours), LUMI-266 (overdue). Once accepted it is **normative** for the server, the TUI/CLI, the web and the Apple client.
- Source of truth for the UX: the prototype the owner validated on 2026-12-08, `lab/fluxo/` (`index.html`, `fluxo.js`, `fluxo.css`; run with the lab's `./serve.sh`, http://127.0.0.1:4173/fluxo/): *"é por aí; fazer algo do gênero, só que mais refinado e adaptado para o lumi"*. It stays a living reference; where this spec and the prototype differ, this spec wins and §18 lists why.
- Data that proves parity lives in `lumi-spec`: `vectors/quadro/` (§16) and, at QV0, `ops/registry.json` **1.9.0** (§14). Vectors win where they are more precise than this prose.
- Builds on, never restates: `docs/SPEC-PROJECTS-V2.md` (issue model §3.1, `closed_at`, registries §4, rank §5, the screen §6, executor-planned frontmatter §7, index §3.5), `docs/SPEC-PROJECTS.md` §2 (task status registry), `docs/SPEC-DATES.md` (date reader §1, overdue §3.2, recurrence §3.4/§4), `docs/SPEC-KEYMAP.md` (Kanban §4, `projects2` §4.9, panel §4.10, exceptions §5), `docs/SPEC-NAVEGACAO.md` §4 (floating panel), `docs/SPEC-OPS.md` (planners §4, origins §10.5, changesets §12), `docs/SPEC-AI.md` (taint §6.2, confirmation §6.3), `docs/SPEC-LFM.md` (callouts §3.6, block ids §3.16, links §3.7), `docs/SPEC-PARTE2.md` §5/§5a (note Kanban = Obsidian Kanban), `docs/DESIGN-LANGUAGE.md` §6 (springs), `docs/PERF-BUDGETS.md` §3.1 (0 frames at rest).
- Keywords MUST / SHOULD follow RFC 2119.

## 0. TL;DR

1. **A board is a timeline.** Columns are **steps** left to right; a step may **stack** several stages (Revisão over Reprovado). Steps and transitions are two optional keys on each `issue_statuses` entry, `step` and `to`; a registry without them is today's linear board, byte for byte.
2. **Draw only what is new.** No lines between columns (left to right *is* the flow); a short arrow for a branch inside a stacked step, dashed **return** arrows under the board. Colours are theme tones.
3. **Never trap a card.** Arrows are guidance. `H` on a card with no drawn return reopens it to where it came from; anything outside the flow is free with a warning by default (`confirm` and `block` are opt-in).
4. **History is a small written fact.** Each issue keeps a bounded `trail` (last 16 stops, visits per stage, returns, last move instant) in its frontmatter, written by the executor with the status. A move undone within 30 s erases both entries: a slip is never rework.
5. **Progress and overdue are computed, never written.** One shared function counts done / doing / to-do tasks (cancelled out, NON_TASK ignored, every depth) and the open tasks past due; the index carries the counts so boards never parse bodies.
6. **An issue follows its tasks, forward only.** Rules as data (book default, project override, note-board override): the first started task → Fazendo, all done → Feito. Applied by the executor in the same changeset as the task gesture (one undo), never pulling a card back.
7. **Comments are callouts in the note.** `> [!comment] @autor · 2026-12-08 09:10 · re ^c1 ^c3`, resolved = folded (`[!comment]-`), written only by `comment.*` ops with the author from the session; the Commenter role gets `note.comment`.
8. **Same keys as the app's Quadro**, plus: `j/k` cross stacked stages, `J/K` cross into them at the edge, `H/L` follow arrows, `m` picks any stage with `1`–`9`, `x`/`gt` advance the next task, `C` comments.

## 1. Scope and words

| Word (pt-BR UI) | Meaning |
|---|---|
| step (passo) | one column of the board, a position on the timeline |
| stage (etapa) | one issue status (Quadro) or one lane (note board) inside a step; a step has 1 to 4 |
| transition (transição) | an allowed move `from → to`; **forward** when `to` is in a later step, **branch** in the same step, **return** (volta) in an earlier step |
| in flow / out of flow | the move is / is not a transition |
| trail (caminho) | the stages a card went through (§5) |

Two boards get the flow: the **Quadro** of the v2 project view (issues, SPEC-PROJECTS-V2 §6.1) and **note boards** (Obsidian Kanban notes, SPEC-PARTE2 §5). Lista and Árvore show the same statuses without arrows.

## 2. The flow as data

### 2.1 Quadro: `issue_statuses` gains `step` and `to`

```yaml
issue_statuses:
  - {id: backlog,  name: Backlog,   category: backlog, default: true, step: 0}
  - {id: todo,     name: A fazer,   category: todo,    step: 1}
  - {id: doing,    name: Fazendo,   category: active,  step: 2, to: [review]}
  - {id: review,   name: Revisão,   category: active,  step: 3, to: [done, rejected]}
  - {id: rejected, name: Reprovado, category: active,  step: 3, to: [doing], icon: cross, tone: danger}
  - {id: done,     name: Feito,     category: done,    step: 4}
  - {id: canceled, name: Cancelado, category: canceled}
issues:
  flow_policy: free        # free (default) | confirm | block
```

- `step` (integer 0–11, optional): the column. Entries with the same `step` stack in registry order, top to bottom. Columns are the distinct steps, ascending; gaps are allowed and close up.
- `to` (list of ids, optional): the transitions **from** this entry. Direction is derived from the steps, never stored: there is no `next`/`back` pair, because a stored direction could disagree with the steps.
- **Implicit transitions.** An entry without `to` goes to the **first** entry of the next step (none from the last step). `to: []` means "no transitions".
- **Implicit flow (backward compatibility).** A registry where **no** entry has `to` is an implicit linear flow: every move is in flow (no policy, no warnings), exactly today's behaviour. A registry where no entry has `step` puts each board entry in its own step in registry order, which is today's layout (SPEC-PROJECTS-V2 §4.1 "one column per non-hidden status").
- `issues.flow_policy` is a book setting next to the registries (`vaults.book_settings` / `.lumi/book.yaml`), `vault.manage`, never agent-patched.
- **Validation** (`ValidateIssueFlow`, added to `ValidateIssueStatuses`; the PATCH and local readers; a local file that fails reads as the registry **without** `step`/`to`, never as the default registry): `step` on every non-canceled entry or on none (`step_partial`); 0 ≤ step ≤ 11 (`step_range`); at most 4 entries per step (`step_full`); a `canceled`-category entry has no `step` (`step_canceled`; it is never a column, as today); `to` ids exist (`to_unknown`), are unique and not the entry itself (`to_self`).
- Unknown status ids in files still read as category `todo` under "Outros" (SPEC-PROJECTS-V2 §4.1). "Outros" is an extra column after the last step and is **outside the flow**: `H`/`L` there do nothing (use `m`).

### 2.2 Note boards: `lumi-flow` frontmatter

The Obsidian file stays linear: lanes are `## Heading` sections in file order and lumi never reorders them for the flow. Grouping and transitions live in one lumi-only frontmatter key, so the board still opens in Obsidian as plain columns (Obsidian Kanban keeps frontmatter keys it does not know).

```yaml
---
kanban-plugin: board
lumi-flow:
  steps: [ [Backlog], [A fazer], [Fazendo], [Revisão, Reprovado], [Concluído] ]
  to: {Revisão: [Concluído, Reprovado], Reprovado: [Fazendo]}
  policy: free
  follow: {started: Fazendo, all_done: Concluído}
---
```

- **Canonical form.** The writer always puts one space inside the outer brackets of `steps` (`[ [Backlog], … ]`), so the text never contains `[[` or `]]` and never reads as a wikilink to Obsidian, to lumi's link scanners or to a person. Titles that YAML would misread (`:`, `#`, `,`, brackets, leading/trailing spaces) are double-quoted by the inline writer. Readers accept both spacings.
- Lanes are named by their exact title. A lane missing from `steps` is its own step, placed after the listed ones in file order. Rendering follows `steps`; the file order never changes.
- `to`, implicit transitions, the implicit flow and `policy` behave as §2.1, with lanes for entries. The `**Complete**` lane keeps its meaning (SPEC-PARTE2 §5: done is the lane).
- Written only by `board.flow.set {flow}` (whole object; `null` removes the key), validated by `NormalizeBoardFlow` (≤ 2 KiB, same rules as §2.1). `lane.rename` rewrites the lane's title inside `lumi-flow` in the same plan; `lane.delete` removes it. A hand edit that no longer validates is ignored whole with a warning chip on the board ("Fluxo inválido: abrindo como colunas").
- SPEC-OPS §4.3 allow-list gains `lumi-flow` and `trail` (§5); nested values use the inline YAML reader/writer that SPEC-PROJECTS-V2 §13 already extended to three levels.

### 2.3 Colours

Each stage colours its header icon, its arrows and its chips with its registry `tone`, a stored tone of SPEC-CORES-TIPOS §2 (the names, `-strong`, palette `1`–`6`; an invalid or hex value reads as the category default below), never a hex value. Defaults by category when `tone` is absent: backlog/todo `muted`, active `accent`, done `success`, canceled `muted`. Return arrows use `warning`. Note-board lanes take a tone from `lumi-flow.tones: {Reprovado: danger}` (optional). Per-card colour stays the existing tags/labels tone (SPEC-PROJECTS-V2 §4.3).

## 3. Rendering the flow board (web, Mac)

- One column per step. A stacked step shows its stages as sections, each with its own header (status icon, name, count) and an empty-state slot ("vazio") so an empty stage is still a focus and drop target.
- **No line between columns.** Forward transitions are not drawn; the panel lists them ("daqui vai para", §11).
- **Branch arrow:** a transition between two stages of one step is a short vertical arrow on the right edge of the step, from the upper stage's bottom to the lower stage's top, in the target's tone at 50 % opacity.
- **Return arrows:** each return is a dashed arrow (5 on, 5 off) routed **under** the board: down from the source stage, along its own track (tracks 24 px apart, the first 40 px from the board's bottom), up into the target stage, labelled `↺ volta · Reprovado → Fazendo` in a small monospace label, `warning` tone at 75 %.
- **Focus emphasis:** arrows leaving the focused card's stage are drawn at full opacity, the others dimmed. While dragging, stages that are transitions of the dragged card's stage are highlighted; an out-of-flow target shows a `warning` tint (`free`, `confirm`) or a not-allowed state (`block`).
- **Card:** title, key, type, project chip (as the app's Quadro), then the chips: overdue (`⚠ 2 atrasadas`, §7), returns (`↺ 2 voltas`, §5, only when ≥ 1), comments (`💬 3`, quiet when every thread is resolved), then the progress bar (§6) when the issue has tasks.
- Header icons are the status registry's icon tokens (dashed circle, circle, half, cross, check), the same status-icon family as task markers (SPEC-PROJECTS §2.1), drawn by each client's status icon map; they are **not** kind icons (SPEC-CORES-TIPOS §4, which covers files, issue types and folders). An unknown token draws the category default.
- **Narrow screens** (< 640 px): steps scroll sideways, stacks stay stacked, return arrows collapse into a `↺` chip on the source stage header that names the targets.
- **TUI:** steps are columns of text; a stacked step draws its stages separated by a rule `├─ Reprovado ─`; arrows are one dim text line per return under the board (`↺ volta · Reprovado → Fazendo`), branch arrows a `↓` beside the lower header. ASCII mode uses `v` and `<-`.

## 4. Moving cards

### 4.1 Resolution (`FlowResolve`, pure, vectors `flow.json`)

| Gesture | Targets | Outcome |
|---|---|---|
| `L` | `to` entries (or implicit) in a **later** step | none: notice "Sem próximo passo"; one: move; several: the move picker (§4.3) limited to them |
| `H` | `to` entries in an **earlier** step (returns) | one: move; several: picker; **none: the reopen fallback** below |
| `J` / `K` past the stage's bottom / top edge | the next / previous stacked stage of the step | move (top of the lower stage / bottom of the upper one); none at the stack's ends |
| `m`, drag, `Space` palette "Mover para…" | any stage | as chosen |

**Reopen fallback (never trap a card).** `H` with no return drawn takes the card back to where it came from: the stop before the current one in its `trail` when the trail is current (its last stop is the current status) and that stop is in an earlier step; else the first stage of the previous step; at step 0 nothing moves ("Começo do fluxo"). The fallback is an out-of-flow move and obeys the policy.

**Policy** (any move whose `from → to` is not a transition, in an explicit flow):

| `flow_policy` | Effect |
|---|---|
| `free` (default) | moves; a toast names it: "LUMI-251 reaberto: Feito → Revisão" (backwards) or "A fazer → Feito não está no fluxo · movido assim mesmo"; `u` undoes |
| `confirm` | an **inline** confirm in the legend line (no modal): "A fazer → Feito não está no fluxo. Mover? `y`/`n`" |
| `block` | refuses with a toast; the reopen fallback is refused too (the only way a card can be held) |

In-flow moves toast only for returns ("LUMI-251 voltou para Fazendo · 2ª volta") and play the return pulse (§13). Follow-rule moves (§8) obey `block` only.

- **Scope.** The policy applies to every status change a lumi gesture makes (board keys, drag, the picker, `x`/`gt` concluir/reabrir on a card without tasks, the properties field, the panel). `free` and `confirm` are client UX; `block` is also enforced by the planners (`issue.move`, `issue.set status`, `project.item.toggle`, `card.move` read `ctx.flow_policy` and refuse with `invalid_args` `out_of_flow`), so the CLI, agents and every client agree. Hand edits (Obsidian, `$EDITOR`) are never policed; the stale-trail rule (§5.2) absorbs them.
- **Cancel and reopen are never policed.** A move into or out of a `canceled`-category status counts as in flow under every policy: cancelling keeps its own confirmation (`dd`), and a cancelled issue, which is never a column, can always be reopened. Such a move is never a return (canceled has no step) and the picker shows it without the "no fluxo" / "fora do fluxo" tag.

### 4.2 Writes

- Quadro: every move is `issue.move {issue, status?, before?, after?}` (SPEC-PROJECTS-V2 §7), one meta patch with `status`, `closed_at`, `rank` and `trail` (§5). Reordering inside a stage is `rank` only and writes no trail.
- Note boards: `card.move` (one ranged delete + insert, unchanged). Note-board cards keep **no** trail: a lane is not an issue status, so a card move never writes the trail of an issue the card links (mixing lane titles and status ids in one trail would corrupt `returns`). A card that links a `lumi: issue` shows that issue's `↺` chip read-only.
- Counts repeat moves (`2L`) while each step resolves to one target, and stop at a picker.

### 4.3 The move picker (`m`)

A popover beside the card titled "mover para": every stage except the current one, **in-flow first**, then out-of-flow, each group by step then registry order, `canceled` last. Rows show `1`–`9`, the tone dot, the name and "no fluxo" / "fora do fluxo". `1`–`9` pick at once, `j/k` move, `Enter` picks, `Esc` closes. It replaces the status picker of `projects2` `m` (same command, `task.status.pick`, now flow-aware); `gS` keeps the same popover.

### 4.4 Correction is not rework

A move `A → B` followed by `B → A` of the same card within **30 s** (strictly less) is a correction: the second move writes `status` as usual and **removes** the first hop from the trail instead of adding one (§5.2). A correction never counts as a return, never appears in the path, never fires the return pulse twice, and does not chain (the trail forgets the instant after a correction). Undoing a move (`u`, a changeset revert) restores the previous trail with the rest of the patch, so undo is never rework either.

## 5. Stage history (`trail`)

### 5.1 Decision: a small written fact

Weighed (LUMI-265 "calculado, nunca escrito, ou registrado como fato como o `closed_at`?"):

| | Computed from the changeset/op log | **Written `trail` (adopted)** |
|---|---|---|
| Survives 30 days | no: changesets expire after 30 days (SPEC-OPS §12) | yes |
| Local books, TUI, Obsidian edits | no log exists | yes (hand edits read as an unrecorded hop) |
| Book copy, export, federation, mirror | lost | travels with the file |
| "Computed is never written" | respected | respected: a trail is a fact about the past that no current state can recompute, exactly the reason `closed_at` is written (SPEC-PROJECTS-V2 §3.1) |
| LGPD | the log holds user ids and removed text | stage ids and one instant; no person, no text |
| Cost | server joins per read | ≤ ~400 bytes of frontmatter, one key, executor-planned |

So the trail is written; returns, paths and visit counts shown on boards and in reports are read from it.

### 5.2 Format and rules (`TrailRecord`, `TrailDisplay`, vectors `trail.json`)

```yaml
trail:
  at: "2026-12-08T14:03:12-03:00"   # instant of the last recorded move (correction window); absent after a correction
  path: todo doing review rejected doing review   # last ≤ 16 stops, space-separated status ids
  returns: 1                        # recorded hops into an earlier step
  visits: doing:2 rejected:1 review:2 todo:1      # every stop ever, by id, sorted
```

- One key, a flat map of strings and a number (SPEC-OPS §4.3 shape), op-owned: written by the executor (bound books) or the local planner (local books) with every status change lumi makes (`issue.move`, `issue.set status`, `x`, follow rules, the panel). `note.meta.set trail` from an agent origin is `403 agent_forbidden`; templates' `trail` is ignored (SPEC-PROJECTS-V2 §3.6 op-owned keys). `issue.create` writes none; the first move writes `path: <old> <new>`.
- **Append:** a move `S → T` appends `T`, increments `visits[T]`, increments `returns` when `step(T) < step(S)`, sets `at = ctx.now`, and drops the oldest stop past 16 (visits keep the totals). Steps come from the **current** registry (registry order for an implicit layout); a stop whose id has no step (canceled category, unknown or removed id) never makes a hop a return. `at` is RFC 3339 with seconds and the book zone's offset (`ctx.now` rendered in `ctx.tz`), so the 30 s comparison works across devices.
- **Correction:** when `path` ends `… T S`, the move is `S → T`, `at` is present and `ctx.now − at < 30 s`: drop the last stop, decrement `visits[S]` (removing it at 0), decrement `returns` when the removed hop `T → S` was a return, and remove `at`.
- **Stale trail:** when the current status differs from the last stop (an Obsidian or `$EDITOR` edit), the move first appends the current status as an unrecorded hop (counted like any hop), then the new one. An unparsable trail is replaced by a fresh one. Trails exist only on `lumi: issue` notes (status ids); note-board cards keep none (§4.2).
- **Concurrency:** on bound books the patch is planned under the room op lock (SPEC-PROJECTS-V2 §7), so two movers serialise; per-key LWW applies only to offline hand edits, which the stale rule absorbs.
- **Display** (panel "caminho", reports): the last 6 stops joined by `→`, `↺` before a stop entered by a return; when there are more than 6 stops in total (Σ visits), a leading "… N antes" and a visits line in registry order, ids no longer in the registry last in id order (`Fazendo ×20`). The first shown stop never carries `↺` (its entering hop is outside the window). The card chip shows `returns` when ≥ 1.
- **Setting:** `issues.trail: true` (default); `false` stops writing it (existing trails stay and are still read).

## 6. Task progress (LUMI-261)

### 6.1 What counts (`TaskProgress(text, task_statuses, today)`, vectors `progress.json`)

- Every task line of the note body (SPEC-PROJECTS §2.2 markers), at **every depth**, outside frontmatter, fenced code and `[!comment]` callouts (§10). Nested tasks count individually (a parent and its children are three tasks; the user sees the same number Obsidian Tasks shows).
- By the book registry's type: DONE → `done`; IN_PROGRESS → `doing`; TODO and unknown symbols → `todo`; CANCELLED → `canceled`, **outside the total**; NON_TASK → ignored. Modifiers (`!`, `?`, `*`) never change the category.
- `total = done + doing + todo`. With `total = 0` there is no bar.
- `next`: the first open task (TODO or IN_PROGRESS) in document order and the symbol its click cycle leads to (§9.1), used by `x`/`gt` on a card.
- `late` (§7) and `due_open` (the open tasks' due dates, sorted, at most 32).
- **Subissues are a separate measure.** The Árvore rollup (SPEC-PROJECTS-V2 §6.1, done est / total est over leaf descendants) is unchanged. A card or header whose issue has children shows a text chip `subissues 1/3` (closed direct children / direct children) beside the task bar; the two are never merged into one bar.

### 6.2 Where it shows

| Surface | Shows |
|---|---|
| Quadro card, note-board card, Lista row, Árvore row | segmented bar (done `success`, doing `accent`, to-do `muted`; widths proportional) + text `2/4 · 1 fazendo` |
| Issue properties header, floating panel | the same, plus "1 cancelada" when any |
| Note-board cards | the card's own continuation task lines; a card that links a `lumi: issue` uses the issue's counts |
| TUI | text first: `▰▰▱▱ 2/4 · 1 fazendo` in the tones (ASCII `[##--] 2/4`) |

The text is always present: colour is never the only carrier.

### 6.3 Reads

- **New read op** `task.progress {}` (scope `note`, kinds `markdown`, read, idempotent) → `{done, doing, todo, canceled, total, late, next?, due_open}`.
- **`issue.list` rows** gain `tasks: {done, doing, todo, canceled, late}` (and the tree rollup is untouched). The server issue index computes the counts and `due_open` once per note change from the body (a line scan bounded to the first 256 KiB; `late` is derived at query time from `due_open` and `ctx.today`, so day rollover needs no rescan). `index_schema` bumps once (clients resync, SPEC-PROJECTS-V2 §3.5). Local indexes (TUI, Mac local books) do the same for changed issue files only.
- `board.read` cards gain `tasks` for their own lines.

## 7. Overdue (LUMI-266)

- **Rule:** SPEC-DATES §3.2 unchanged: a task is overdue when it is not done (not DONE, not CANCELLED, not NON_TASK) and its **due** (the first due token, SPEC-DATES §1; scheduled and start never count) is before `today`. Due today is not overdue. `today` is the device's date for display and `ctx.today` (book zone) for server reads.
- **Where:** the task's date chip in Reading, Live and the split preview turns `warning` with a `⚠` glyph; the panel task row the same; card chip `⚠ N atrasada(s)` (pt-BR plural via the catalogs); the properties header "N tarefas atrasadas"; TUI `!` glyph + warning tone (ASCII `!`). The agenda keeps its own presentation.
- **Day rollover:** each client schedules **one** timer at the next local midnight (and on wake / foreground) that recomputes `late` from cached `due_open`; no polling and no frame loop (0 frames at rest). The TUI uses one scheduled tick, no ticker.

## 8. Issue follows its tasks (LUMI-264)

### 8.1 Rules as data

```yaml
# book settings (default for every project)
issues:
  follow: {started: doing, all_done: done, reopened: null}
# a project note (override, SPEC-PROJECTS-V2 §3.6 gains the key)
rules:
  follow: {all_done: review}      # merged over the book default, key by key; `follow: false` turns it off for the project
```

- Keys: `started` (the first task leaves to-do: `doing ≥ 1 or done ≥ 1`, and not all done), `all_done` (`total ≥ 1 and done = total`; cancelled tasks are outside the total, so a list of only cancelled tasks never fires), `reopened` (optional, default off: the issue is in a done-category status and a task reopens). Values are status ids of the book registry (`null` disables that trigger). Book default: `{started: doing, all_done: done}` (the owner's issue title: "todas concluídas movem para Feito"); a team that reviews sets `all_done: review`.
- **Multi-project issues:** the first entry of the issue's `projects` that resolves and declares `rules.follow`, else the book default (the relocate rule of SPEC-PROJECTS-V2 §7, one project, never a merge across projects).
- **Note boards:** `lumi-flow.follow` with lane titles; it fires on the card's own continuation tasks and moves the card (`card.move`).
- Validation: `NormalizeProjectRules` accepts `follow` (ids must exist; `started` not in a done/canceled category); `board.flow.set` validates lane titles.

### 8.2 Outcome (`FollowTasks(before, after, status, registry, rule, policy)`, vectors `follow.json`)

- **Forward only.** A trigger moves the issue only when the target's step is **later** than the current status's step (registry order for an implicit layout). It never moves a card to the same or an earlier step, so a status set by hand further along (Revisão, Reprovado) is never pulled back; a canceled issue or an "Outros" status never moves. `reopened` is the single backward rule and only when configured.
- Out-of-flow targets are allowed (the rule is explicit configuration), except under `block`, where the rule is skipped and the result says so.
- **Evaluation** (pinned by `follow.json`): triggers read the counts **after** the gesture (a level, not an edge, so a card set back by hand catches up on the next gesture). Order: `all_done` (`after.total ≥ 1 and after.done = after.total`); else `reopened` (configured, the status is in a done category and `after.done < before.done`); else `started` (`after.doing + after.done ≥ 1` and not all done). The **first trigger that fires decides**: if its target is not later (or, for `reopened`, not configured), nothing moves and there is no fall-through to the next trigger. `before` serves only `reopened`. A target id missing from the registry is skipped (`no_trigger`).

### 8.3 Who applies it, and undo

- **The task gesture carries it.** `task.toggle`, `task.setStatus`, `card.toggle`, `card.setStatus` and the new `card.task.setStatus` gain an optional `follow` arg (default `true`). On a `lumi: issue` note (or a note board with `lumi-flow.follow`) the planner adds the follow step **in the same plan**: the status meta patch (with `closed_at` and `trail`) or the `card.move`. One request, one changeset, one undo. The result gains `follow: {from, to, trigger}`.
- **Bound books:** issue frontmatter is executor-planned (SPEC-PROJECTS-V2 §7). Live clients evaluate `FollowTasks` locally on the gesture; when it yields a target they send the gesture to `/ops` (the executor adds the step and the task edit reaches the open session as a remote update), else they apply the task edit locally as today (SPEC-OPS §11). They MAY paint both changes optimistically.
- **Local books:** the TUI/CLI and the Mac plan both steps with the shared planner in one file write.
- **Origin:** the request's own (`op:web`, `op:apple`, `op:tui`, `ai:<runtime>`); there is no separate rule origin. A tainted agent run's gesture needs confirmation **with** its follow step (the step inherits the taint because it is the same request); the confirmation summary lists the status change.
- Typing a marker by hand in the editor never fires a rule (rules react to lumi gestures, not to text diffs). The toast names the rule: "Regra: uma tarefa começou → Fazendo" / "todas as tarefas concluídas → Feito", with `u desfaz`.

## 9. Task system gaps (LUMI-262)

Audit against SPEC-PROJECTS §2 and SPEC-DATES: statuses, the picker (`gS`, right-click, long-press), stamps, recurrence on completion, CANCELLED dimmed and struck (LFM §3.4) already exist. Three gaps remain.

### 9.1 Click cycle `[ ] → [/] → [x]`

- The **default** registry's `next` of `[ ]` becomes `/` (it is `x` today). `[/] → x` and `[x] → space` are unchanged, so a click walks to-do → doing → done → to-do. A book with its own `task_statuses` keeps its own cycle; Configurações do livro → Tarefas offers the preset "Ciclo em dois passos" (`[ ]` → `[x]`) for books that want the old one.
- `x`, `gt`, `Space t t` and `task.toggle` keep toggling done directly (SPEC-PROJECTS §2.3), unchanged.
- **`x`/`gt` on a card (Quadro, note board, Lista)** advance the card's `next` task one step (`task.setStatus {cycle: true}` on it): with tasks, "x does the next thing"; when every task is done the notice is "Todas as tarefas já estão concluídas"; a card with **no** task keeps today's meaning (concluir / reabrir). Exception E16 (§12).

### 9.2 Cancel

- One key, the same visual everywhere: `X` on a focused task or card in non-text contexts (reader, board Reading, `projects2`, panel task rows) and `Space t c` in the editor. It sets the registry's first CANCELLED (`-`), or, on a cancelled task, its first TODO (space); the modifier stays; stamps follow SPEC-PROJECTS §2.3 (`❌ today`). On a card, `X` cancels the card's `next` task; on a card without tasks it does nothing (cancelling the issue itself stays `dd`, which confirms).
- The TUI draws a cancelled task struck with the `muted` tone (`☒`; ASCII `[-]`), closing the last parity gap.

### 9.3 Recurrence rule editor

- **Entry:** `Space t r` on a task (editor, reader, panel task row, focused card) and "Repetir…" in the task context menu and the card detail. **Output:** always one canonical SPEC-DATES §4 rule through `date.set {field: recurrence}`; the user never types the syntax (typing it by hand still works).
- **Presets (pt-BR):** "Todo dia" `every day` · "Dias úteis" `every weekday` · "Toda semana em…" (weekday toggles) `every monday, friday` · "A cada N dias/semanas/meses/anos" `every N weeks` · "Todo mês" `every month` · "Todo ano" `every year` · toggle "A partir da conclusão" → ` when done` · "Não repetir" clears.
- "Todo mês no dia N" has no Tasks syntax; the editor writes `every month` and sets the due date to the next day N (one `date.set due` in the same request), and says "repete no dia do prazo". A task without a due date gets today as its due when a rule is set (Tasks needs a reference date, SPEC-DATES §3.4).
- A preview line shows the next three occurrences, computed with the shared next-occurrence function (clamping as Tasks). Keys: `j/k` presets, `l`/`Enter` open a preset's options, digits type N, `Space` toggles weekdays, `Enter` writes, `Esc` cancels. TUI: the same list in a bordered box.

## 10. Comments (LUMI-263)

### 10.1 Notation (`ParseComments`, `SerializeComment`, vectors `comments.json`)

```markdown
## Comentários

> [!comment]- @vinizap · 2026-12-07 21:02 ^c1
> Movi para Revisão e a issue sumiu do quadro.

> [!comment]- @vinizap (agente) · 2026-12-07 21:20 · re ^c1 ^c2
> As aspas de `projects` eram removidas ao salvar. Corrigido (8817556).

> [!comment] @vinizap · 2026-12-08 09:10 · editado ^c3
> Voltou depois de reabrir o app.
```

- A comment is a **top-level** callout of kind `comment` (case-insensitive; lumi writes lowercase) whose title matches: `@<author>[ (agente)] · YYYY-MM-DD HH:MM[ · editado][ · re ^<parent>] ^<id>`. `author` is a username `[A-Za-z0-9._-]{1,64}`; times are floating in the book timezone (SPEC-DATES §0.2), written from `ctx.now` rendered in `ctx.tz` and truncated to the minute; ids are `c` + a positive integer, unique in the note, the next one is the highest + 1 (never reused while the note lives).
- **Threads are flat and contiguous:** a root, then its replies (`re ^<root>`, always the root, never a reply) in order; a new root goes to the end of the comments section; a reply goes after the last comment of its thread.
- **Resolved = folded.** `[!comment]-` on every comment of a thread means the thread is resolved (collapsed in lumi, Obsidian and any callout renderer); `[!comment]` or `[!comment]+` is open. The root decides: readers use the root's marker.
- **Section:** the first comment of a note appends `## Comentários` (book setting `comments.heading`, default "Comentários") at the end of the note. A section is any heading whose folded text is `comentarios` or `comments`, up to the next heading of the same or a higher level. Comment callouts elsewhere still read as comments; ops never move them.
- **Malformed** `[!comment]` callouts (no author, no id, bad date) render as plain comment callouts without metadata (`malformed: true`) and are never edited by `comment.*` ops.
- **Body:** markdown, rendered inline-and-block by the shared renderer (mentions `@user` highlighted). The serializer prefixes every line with `> ` (blank lines as `>`) and escapes a trailing `^id`-shaped token on the last body line (`\^x`) so a body never names the callout.

**LFM 1.4 (additive, QV0):** `comment` joins the callout kinds (the tree keeps `"kind": "comment"`; other renderers fall back to `note`, as today for unknown kinds), and a block id ending a callout's **title line** names the callout in the tree too (the line-based rule of LFM §3.16 already says so for any `>` line). The middle `^c1` after `re` is not the last token, so it stays text. Vectors in `vectors/lfm/callouts.json` and `refs.json`.

**Other editors.** Obsidian shows a `note`-style callout titled "@vinizap · 2026-12-07 21:02 ^c1", folded when resolved; GitHub shows a quote starting `[!comment]`. Links into a comment (`[nota](nota.md#^c1)`, as lumi writes them per `link_format`, SPEC-LFM §3.7; a hand-typed wikilink works too) resolve in lumi; Obsidian does not resolve title-line ids (documented degradation).

### 10.2 Ops (registry 1.9.0; scope `note`, kinds `markdown`)

| Op | Caps | Does (ranged edits only; nothing outside the comment blocks and the section heading changes) |
|---|---|---|
| `comment.list {}` | `note.read` | `{threads: [{root, replies, resolved}], open}`; each comment `{id, author, agent, at, edited, re?, resolved, body, line, verified?}` |
| `comment.add {body}` | `note.comment` | a new root at the end of the section (creating the heading when absent) |
| `comment.reply {re, body}` | `note.comment` | a reply after the thread's last comment; `re` naming a reply resolves to its root; replying to a resolved thread reopens it (same plan) |
| `comment.resolve {id}` / `comment.reopen {id}` | `note.comment` | adds / removes the fold marker on every comment of the thread (one character each); idempotent |
| `comment.edit {id, body}` | `note.comment`, author only | replaces the body, adds `· editado`. "Author" means the ledger's `user_id` for the comment (bound books), never the header text; a comment without a matching ledger row is editable only with `note.edit` |
| `comment.delete {id}` | the author (ledger, as for `edit`) with `note.comment`, or `note.edit` | removes the callout (destructive); replies of a deleted root stay and read "resposta a um comentário removido" |

- **Author from the session, never from args or text.** The executor fills `ctx.author` (the session's username) and `ctx.agent` (true for `ai:*` origins, written ` (agente)`); planners refuse an `author` arg. Local books use the configured name (`comments.author` in `config.yaml` / `apple.yaml`, default the OS login name, sanitised to the username grammar).
- **Defence in depth:** for an op whose caps lack `note.edit`, the executor checks after planning that every edit lies inside comment callouts or is the section-heading insert, else `403 forbidden`.
- **Verification ledger** (bound books): `note_comments(vault_id, note_id, comment_id, user_id null, origin, created_at, edited_at, header_sha256)` (the next free migration number at merge, numbering by merge order: 0019 if nothing else lands first). `header_sha256` hashes the title **after** the kind and fold sign (`@author … ^id`), so `resolve`/`reopen` never change it; `comment.edit` and pseudonymisation (§10.4) update the row in the same transaction. `comment.list` and the views mark a comment `verified` when its header matches the ledger; a hand-typed or altered header shows a quiet "não verificado" chip. Editors can still type callouts by hand; they can no longer pass as someone else.
- **Live sessions:** comment ops always go to the executor (the author must come from the server); the edit reaches open sessions as a remote update. Offline on a bound book a comment is kept as **Pendente** and sent with its idempotency key on reconnect (SPEC-PROJECTS-V2 §6.1 capture rule).

### 10.3 Roles, feed, AI

- **Capability `note.comment`.** Seed roles: Commenter `[note.read, note.comment]`, Editor and Admin gain it; existing custom roles are unchanged (an admin adds it). A Commenter opens notes with a read WS ticket and writes only through `comment.*`. SPEC.md's "Commenter equals Viewer until comments ship" ends.
- **Feed:** event `comment.added {vault_id, note_id, comment_id, re?, author_id, origin, mentions: [user_id], created_at}` to every stream that can read the note (ids only, never text; clients read the note). Início gains "Conversas": open threads you started, replied to or were mentioned in, newest first; read state is per device. No push notifications in this epic.
- **Agents:** every `comment.*` op is agent-reachable through `/ops` within role ∩ token scope ∩ `ai_policy` (SPEC-AI §3; the `write` scope gains `note.comment`, §18); `comment.delete` is `destructive: true`, so it needs the `destructive` scope and is always confirmed by a person (SPEC-AI §6.3). Agent comments carry ` (agente)` and the ledger's `ai:<runtime>` origin; the views show an "agente" badge and a distinct avatar. A tainted run's comment needs confirmation like any write; comment bodies are untrusted content and taint the reading run as other note text does (SPEC-AI §6.2).

### 10.4 LGPD

- **Removed from a book:** comments stay (book content, like any edit the person made); the ledger keeps the user id so they still verify.
- **Account erasure** (the user's own deletion or an admin erasure): ledger rows get `user_id = null`; the server rewrites the **author token** of every ledger-matched comment header in every book to a pseudonym `@ex-membro-<4 hex>` (4 random hex digits drawn at erasure, unique in the book and stable for that user there; never derived from the user id or name, so it cannot be reversed by hashing candidates), with a system changeset (origin `op:system`, not revertable by members); bodies are not touched (they are the book's content and the book owner is its controller). Audit `comment.pseudonymise` with counts only.
- Comment text never enters audit rows, metrics, feed events or logs; changesets hold it only in the inverse (30 days, SPEC-OPS §12).

## 11. The floating panel (SPEC-NAVEGACAO §4) on a flow board

**Two shapes, one panel** (owner, LUMI-271/272/273; the issue model of [`briefs/issue-model.md`](./briefs/issue-model.md), epic LUMI-142: an issue does not have to be a note). Both shapes are built from one shared component, so they look and key the same: the same width (NAVEGACAO §4.2), chrome, header, property chips, body, section heads and row keys. This section does not spec inline issues; it only fixes how a panel shows each shape.

1. **A note issue: the panel is the note.** Top to bottom, one scroll:
   - **Header:** the type icon in its tone (CORES-TIPOS §5), the key, the status pill (stage tone), the title, then on **one line** the segmented progress bar and its text `1/3 · 1 fazendo · 1 atrasada` (§6.2; `· N cancelada(s)` when any).
   - **Properties** (SPEC-PROJECTS-V2 §6.1) as compact chips: status, type, priority, assignee and projects always; the rest (due, est, cycle, release, labels) fold behind `+N` (`z a` toggles).
   - **Side rail** (owner, v0.4.1): an issue note opened in a pane shows its properties as a **right side rail** by default, GitHub-style: a vertical list laid out as an aligned label/value grid (amended 2026-12-11 by [`SPEC-PROPRIEDADES.md`](./SPEC-PROPRIEDADES.md): every property is **typed** and edits in place with a typed editor: date picker, combobox with chips, note picker, checkbox, inline text), display names and tones from the registry (never raw ids), empty fields collapsed behind `+N`. **Placement rule (owner, 2026-12-11; SPEC-PROPRIEDADES §7):** the panel (docked or floating) is already a side column, so inside it the properties are **always** the compact top line above (wrapping chips), never a second column. The rail is the default only when the issue is open as a **whole note**: the panel in full screen (`Ctrl-w z`; under 720 px / pt the top line stays) or a pane at least **1100 px** wide (web; Apple 1100 pt); narrower panes show the properties on top. `Space v p` (`issue.props.toggle`, context `panel`) acts per context: in the docked panel it folds / unfolds the secondary properties (as `z a`); in a whole note or a pane it hides / shows them (the rail's button too). The placement setting (rail | top, per device; Ajustes on Apple, the rail's buttons everywhere) and the hidden state apply to the whole-note context only. The TUI shows the top line only.
   - **The note body is the note itself** (owner, v0.4.1 feedback; supersedes the draft editor below on clients that have a note editor): the panel mounts the **same live editor** the client uses for notes (Live, the vim engine and keymap, the person's `.vimrc`) over the note's own document (the live session on a bound book, minimal ranged ops, own-edit undo; the local buffer on a local book), showing only the note's **editable window**: after the frontmatter (the properties are the header) and before the comments section (the timeline). No Save/Cancel box: edits land as they are typed. Layout: header, properties and "Daqui vai para" on top; the editor takes the room in the middle (it scrolls itself, like a note); the timeline below in its own scroll (≤ ~40 % of the panel). Rows become properties → flow targets → **the body** (`row: body`) → comments; `J` lands on the body, `Enter` / `e` / `i` (or a click) put the keyboard in the editor, `Esc` in idle normal mode hands it back to the body row (`Ctrl-w h/j/k/l` leave spatially, to the board or a pane: amended 2026-12-11 by [`SPEC-NAVEGACAO-PROJETOS.md`](./SPEC-NAVEGACAO-PROJETOS.md) §3.2), `Ctrl-w z` toggles full screen and `Ctrl-w P` closes the panel from inside the editor. Readers without write access, and clients without a note editor, keep the rendered body below.
   - **The note body, rendered and directly interactive** (LUMI-291, folds LUMI-245; the fallback): the panel is a usable note, not a preview. Links open (a click follows like the reader, ⌘-click beside; relative links resolve from the issue note); task rows sit **in place** inside the body (status glyph, text without date tokens, due / recurrence chips, overdue mark of §7), a click cycles (§9.1), right-click / long-press is the status picker; there is **no separate tasks list**. `e` / `i` (or the pencil) edit the prose **in place** inside the panel for people who can write: the body (comments excluded) becomes an editor, `⌘⏎` saves, `Esc` cancels; the save is one minimal ranged edit of the changed span (`note.edit`, or the open live session's ranged op), never a replace-all. `Enter` / `o` still open the note in the pane. Comment callouts and the comments heading are left out of the body.
   - **Embeds are compact** in the panel: a note embed (`![[…]]`, e.g. the parent issue under `## Issue`) never renders the target's `# Title` as a heading. It is one small linked line (kind icon in its tone, the target's title, `→` opens it, ⌘-click beside) and a two-line plain excerpt of its first prose, with a quiet chevron that expands the full fragment inline (interactive, depth rules of LFM §3.16). Images and other media keep their LFM sizing.
   - **Flow strip:** "Daqui vai para" (forward targets with `L`, branch with `J`, returns with `H`, or "`H` reabrir (volta para onde veio)"; "Começo do fluxo" at step 0), each target a row that moves the issue (`x` / `Enter`, checked against the policy).
   - **Activity at the end: one timeline** (GitHub-style, LUMI-291). A thin vertical rule (hairline, `ink3` at low contrast) runs down the left and connects every event in order:
     - **Trail events** (§5): one quiet line per recorded hop, a small dot in the destination stage's tone on the rule, "moveu para **Revisão**" (`↺ voltou para Fazendo` for a return, warning tone on the glyph only). The trail stores one instant (`at`, the last move): hops without an instant come first in path order; the last hop sorts by `at` among the comments. The first stop of a fresh trail reads "criada em **A fazer**". "… N antes" folds older hops past the 16 kept stops (§5.2).
     - **Comments** (§10): the author's avatar (initial, accent; agents `secondary` with the "agente" badge) **sits on the rule**; beside it `@autor · há 2 h` (· editado), and the body rendered **like a note** by the shared renderer at panel scale (headings, lists, code, quotes, links, mentions highlighted), no box around it. Replies follow their root on the same rule with a smaller avatar and "respondeu"; a resolved thread folds to one line on the rule `✓ resolvida · @autor: <48 chars>… · N mensagens` (`Enter` expands). Actions (Responder, Resolver / Reabrir) are discreet text in `ink3` that brightens on hover / when the row is focused.
     - Empty state: "Nenhum comentário ainda · c para comentar" (en "No comments yet · c to comment"); "ver no arquivo" toggles the raw callouts.
     - The **composer** ends the timeline, its avatar on the rule ("Comentar em markdown… (⌘⏎ envia, Esc sai)", "como @<user>", "respondendo a @<autor> ×"), with an expand button that opens it full screen (below).
2. **An item without its own note** (a note-board card today; inline keyed task lines later): the **card panel**, the same component as the issue panel with the card as its data source (owner: "the kanban has the same power as a project board"). The same header (kind icon in its tone, the **lane as the status pill** in its stage tone, title editable in place, progress line), the same **property chips** (lane, due, time, reminder, repeat, priority, people, labels, estimate; empty ones fold behind `+N`, `z a`; `Enter` or a click edits one **in place** under the chips: due takes `hoje` / `amanhã` / `+3` / `24/12` / ISO, priority takes `1`–`3` / `0`, the lane opens the move picker; `x` on a property row completes the card), **"Daqui vai para"** (the lane's `lumi-flow` transitions, §2.2; a plain board offers the lanes beside it; `x` / `Enter` / a click moves the card and the panel follows it), the description as the **live editor** (`row: body`, as above; committed as one `card.edit` when the editor lets go), then **"Notas de apoio"** (brief §3.5: the notes the card links; open one, `Vincular nota existente…` picks a book note, `Nova nota de apoio…` creates one beside the board and links it; several notes per item), then the actions: **"Promover a nota"** shows a preview (the note it creates, that the card stays as its link, that supporting notes stay linked) and runs `card.promote` on `y` / `Enter` (`p` asks from any row); Arquivar; Excluir (inline confirm). **A card that is only a link or an embed of a note** (`[[nota]]`, `![[nota]]`, `[t](nota.md)`; LUMI-235) opens that note in the panel instead: the note issue shape when it is an issue, else the note's body rendered and interactive under a small "nota vinculada" line (`Enter` / `o` open it), on boards that are read-only too.

**Rows and keys (both shapes).** `j` / `k` walk **one list of rows** in document order: note issue = properties → flow targets → the body → comments (rendered fallback: properties → the body's tasks → flow targets → comments); card = properties → flow targets → the body (boards that move cards but do not edit text: the body's tasks) → supporting notes → actions; then the card's activity (created / done stamps; a link-only card shows its note's comments). `Enter` on the body row is the body's `project.item.edit` (no new key). `J` jumps to the first row after the properties, `K` back to the first; `gg` / `G` the ends; the panel scrolls with the row. The row kind (`state.row` = `field` | `task` | `flow` | `comment`; card rows `task` | `note` | `action`) scopes the keys: `x` cycles a task, moves to a flow target, resolves / reopens a thread, toggles done on a property row; `X` cancels / reopens a task; `r` replies on a comment; `c` comments from any row but a property (where it stays `issue.cycle`); `C` comments everywhere; `Enter` expands a folded thread, opens a supporting note (`o` beside) or runs an action. `Space` stays the shell's leader. Every label ships in pt-BR and English.

**LUMI-250 (board makes room).** On the Quadro and note boards, an open panel insets the board's **viewport** by the panel's width (plus 48 px) instead of covering it, and the focused card scrolls into view (`nearest`). Columns keep their width and nothing inside a card reflows; on other surfaces NAVEGACAO §4.2's overlay rule stands.

**Full screen (LUMI-291).** The panel (either shape) can expand to the whole window as the note: the panel grows from its docked edge to the window's content area (above the board, below the shell chrome), its content at the reading width (centred, the same measure as the reader). Same rows, keys, body, timeline and composer; nothing reloads. Keys: `Ctrl-w z` in the panel (`panel.zoom`, the vim "zoom this window" key, toggles; SPEC-KEYMAP §4.10, `panel` context, web and Apple) and an expand button in the panel's top bar; `Esc` leaves full screen first (a second `Esc` closes the panel). The composer's expand button opens the panel full screen with the composer focused and tall (`Esc` leaves the composer, then full screen). Motion: the panel's frame grows on **glide**, content crossfades 120 ms; Reduce Motion: in place. The board does not reflow under it. `Space` stays the leader in full screen too.

**Calm (DESIGN-LANGUAGE).** The panel is quiet: no boxes around sections, threads or the body; one hairline between the header block and the body at most. Section heads are sentence case in `ink3` at the small size (never uppercase, no letter-spacing, no monospace). Property chips have no fill: a label in `ink3` and the value in `ink1`, separated by space; only the focused row gets the accent wash. Flow targets are text rows with their key cap, no filled pills. Tones are semantic names only (CORES-TIPOS).

**Columns size to their cards (LUMI-290).** On the Quadro and note boards a column (a flow step with its stacked stages, or a note-board lane) is as tall as its cards, up to the board's visible height (minus the return-arrow tracks), and scrolls **inside itself** past that; the board scrolls only horizontally. The focused card scrolls into view inside its column (`nearest`), with and without the panel open; return arrows start at the column's visible bottom.

## 12. Keys

Rows to add or change in SPEC-KEYMAP (`bindings.json`, `keymap.cases.json` and the doc together; the proposed cases are `vectors/quadro/keymap.cases.json`, merged into `vectors/keymap` at QV0 with `change: "QV"` (a new marker for this package, like `HOME3`) and `changes_for` = every client). New state keys: `card` (a card is focused and the board is writable), `row` (`field|task|comment`, panel), `composer` (the comment composer has focus). New command ids: `card.advance`, `task.cancel`, `task.recurrence.edit`, `task.cycle`, `comment.new`, `comment.reply`, `comment.resolve.toggle`, `comment.expand`, `comment.send`, `board.card.pick`.

| keys | contexts | command | label | note |
|---|---|---|---|---|
| `h` / `l` (counts) | Pj2 (board), BR, BE | `cursor.left` / `cursor.right` | passo | changed: **per-column memory by card id** (not index): returning to a step focuses the card last focused there, if it is still there and visible; else the first stage with a visible card, its first card. BR gains them (today only BE has them) |
| `j` / `k` (counts) | Pj2 (board), BR, BE | `cursor.down` / `cursor.up` | card | changed: walk the step's cards top to bottom **through its stacked stages**; an empty stage is one stop |
| `g g` / `G` | Pj2 (board), BR, BE | `cursor.top` / `cursor.bottom` | primeiro / último | of the whole step |
| `H` / `L`, `<S-Left>` / `<S-Right>` | Pj2 (list, board), BR, BE | `board.card.move` dir=left/right | voltar / avançar no fluxo | changed: follow transitions (§4.1), reopen fallback, policy |
| `J` / `K`, `<S-Down>` / `<S-Up>` | Pj2 (list, board), BE; BR with `card: true` | `board.card.move` dir=down/up | reordenar; na borda, etapa empilhada | changed: past the stage's edge, into the stacked stage |
| `K` | BR with `card: false` | `hover.open` | prévia do link | **reconciles LUMI-259** (Mac, 2026-12-08): in Reading `K` moves the focused card up when one is focused and movable, and is the hover card otherwise; `g h` is hover everywhere on boards |
| `m` then `1`–`9` | Pj2, BR | `task.status.pick` (Pj2) / `board.card.pick` (BR) | mover para | flow-aware picker (§4.3); BE keeps `m*` metadata (E2), its picker is `m m` |
| `x`, `g t` | Pj2 (list, board), BR, BE | `card.advance` | avançar tarefa | changed (E16): advance the next task; cards without tasks keep concluir/reabrir |
| `X` | Pj2, BR, R (`task: true`), Pn (`row: task`) | `task.cancel` | cancelar / reabrir | new |
| `Space t c` / `Space t r` | N (task line), R, BR, Pj2, Pn | `task.cancel` / `task.recurrence.edit` | cancelar / repetir | new leader rows under `Space t` |
| `C` | Pj2, BR, Pn | `comment.new` | comentar | new; opens the panel focused in the composer. `c` stays `issue.cycle` |
| `<Tab>` | Pj2, BR | `panel.toggle` / `panel.focus` | painel | Pj2 unchanged (NAVEGACAO §4.1: opening focuses the panel; `Tab` toggles focus); **BR changed**: `Tab` was a `cursor.down` alias (`j` stays) |
| `<CR>` | Pj2 | `project.item.open` | abrir | unchanged (fullscreen); the prototype's "Enter opens the panel" is not adopted |
| `j` / `k` | Pn | `cursor.down` / `cursor.up` | linha | over fields, tasks and comments |
| `x` | Pn `row: task` / `row: comment` / `row: field` | `task.cycle` / `comment.resolve.toggle` / `project.item.toggle` | status da tarefa / resolver / concluir | row-scoped |
| `r` | Pn `row: comment` | `comment.reply` | responder | `r` is `issue.release` on field rows |
| `<CR>` | Pn `row: comment` on a folded thread | `comment.expand` | abrir conversa | |
| `<D-CR>` (web on macOS, Apple), `<C-CR>` (web), `<C-s>` (TUI) | Pn `composer: true` | `comment.send` | enviar | `Esc` leaves the composer, keeping the draft (per note, per device) |
| `u` / `<C-r>` | Pj2, BR, Pn | `history.undo` / `history.redo` | desfazer / refazer | revert / re-apply the last changeset of the pane (bound books), the session undo (note boards). New in BR: E8's half-page `u` does not apply to board Reading, which writes (moves, `x`) and so needs undo |
| `f` / `F`, `/`, `?`, `Esc` | as today | | | hint labels also cover task rows, comment buttons and the composer |
| any printable key | Pn `composer: true` | text input | | while the composer has focus every panel and global key is text (the leader too); only `comment.send`, `Esc` and the ⌘/Ctrl chords of the global layer act |

Exceptions to add to SPEC-KEYMAP §5:
- **E16** — On cards (`projects2`, boards) `x`/`gt` advance the card's next task (`card.advance`) and fall back to concluir/reabrir only on a card with no task; in text contexts `x`/`gt` keep toggling done. *Why:* the owner-validated prototype; a card's checklist is what moves its work.
- **E17** — In board Reading `K` is a move when a writable card is focused, else hover (`g h` is always hover). *Why:* LUMI-259; `J` without `K` was a trap.
- **E18** — In the panel `x` and `r` are row-scoped (`row` state). *Why:* one list of rows, the same "toggle / answer what is under the cursor" meaning.
- **E8 amended** — board Reading (`BR`) is a writing context for cards: `u` is undo there, not half-page.

## 13. Motion (DESIGN-LANGUAGE §6)

- **Card glide (FLIP):** every card whose place changes (move, reorder, a peer's move, undo) glides from its old rect to its new one on **glide** (420/30); a first open deals cards in on glide with a 32 ms stagger (fade + 10 px rise). The board renders its final layout first and animates only transforms (no layout thrash).
- **Focus ring:** one ring glides between cards on glide. Its target is the card's **resting** rect (layout position, never the rect read through an in-flight FLIP transform), so a move mid-glide never strands it between columns; scrolling snaps it without animation.
- **Panel:** slides from its docked edge on glide while the board's viewport insets on the same spring (§11); closing reverses faster (an exit, ≤ 140 ms, DESIGN-LANGUAGE §6.2 budget). The panel's content crossfade stays 120 ms (NAVEGACAO §4.4).
- **Return pulse:** when a card returns in flow, a short bright dash (28 px, 3 px stroke, the arrow's tone) runs once along that return arrow (≈ 720 ms), then is removed. Arrows draw in once on the board's first open (stroke dash, 520 ms, staggered 90 ms) and never move at rest.
- **Rest:** 0 frames once settled (PERF-BUDGETS §3.1): springs stop at rest, no idle glow, arrows are static paths, overdue rollover is a timer (§7).
- **Reduce Motion** (system or app): positions and the ring jump, the panel appears in place, no pulse, no draw-in, no stagger. The app's "suave" profile keeps the glides with suave's travel and no pulse.
- **TUI:** no animation; the focused card is a highlighted border, a return briefly bolds its `↺` line for one redraw.
- **Budgets:** a move's optimistic paint ≤ 16 ms; glides settle ≤ 480 ms; nothing awaits motion (input is sacred); the flow view adds ≤ 8 kB gz to the lazy project chunk.

## 14. Ops and registry (`lumi-ops/1` 1.9.0, additive)

| Change | Kind |
|---|---|
| `task.progress {}` | new read (§6.3) |
| `comment.list`, `comment.add`, `comment.reply`, `comment.resolve`, `comment.reopen`, `comment.edit`, `comment.delete` | new (§10.2); MCP `lumi_comment_*`, CLI `lumi comment list|add|reply|resolve|reopen`, ex `:comentar` |
| `board.flow.set {flow}` | new (§2.2), `note.edit`, kinds `board` |
| `card.task.setStatus {card, n, symbol? \| cycle?, modifier?}` | new: the `n`-th task line inside a card (0-based), same rules as `task.setStatus` |
| `follow` arg (default `true`) on `task.toggle`, `task.setStatus`, `card.toggle`, `card.setStatus`, `card.task.setStatus` | additive arg + optional `follow` step and result (§8.3). Behaviour note: a caller that omits `follow` now gets the follow step on a `lumi: issue` note with a rule; CLI and agents that must not move issues pass `follow: false` |
| `issue.move`, `issue.set status`, `project.item.toggle`'s op | also write `trail` (§5); under `flow_policy: block` refuse an out-of-flow move with `invalid_args` `out_of_flow` (§4.1) |
| `issue.list` rows `tasks`; `board.read` cards `tasks` | additive result fields |
| `ctx.author`, `ctx.agent`, `ctx.now` (an instant, as SPEC-PROJECTS-V2 §13) with `ctx.tz`, `ctx.issue_statuses` with `step`/`to`, `ctx.flow_policy`, `ctx.follow` | planning context |
| SPEC-OPS §4.3 allow-list: `trail`, `lumi-flow` | |

Go reference in `lumi-spec` `go/ops/flow.go` (`ValidateIssueFlow`, `NormalizeBoardFlow`, `FlowColumns`, `FlowResolve`, `FlowCheck`, `TrailRecord`, `TrailDisplay`, `FollowTasks`), `go/ops/progress.go` (`TaskProgress`), `go/ops/comments.go` (`ParseComments`, `SerializeComment`, the `comment.*` planners). TS and Swift ports run the same vectors (clients need flow, trail display, progress, follow and comment parsing locally for optimistic paint, offline reading and local books).

## 15. Security and LGPD (summary)

- No new route besides the executor ops and the settings keys; every op is capability-checked (`note.comment` is new); Commenters never get an edit ticket.
- Authors come from the session; the ledger detects forged headers; agent comments are marked and gated like every agent write.
- `trail` holds stage ids and one instant, no person; progress and overdue are never written.
- Feed events carry ids only. Account erasure pseudonymises comment headers (§10.4). Index rows add counts and dates, no text.

## 16. Conformance (`spec/vectors/quadro/`)

| File | Pins |
|---|---|
| `flow.json` | registry validation (`step_partial`, `step_range`, `step_full`, `step_canceled`, `to_unknown`, `to_self`), columns, transitions (forward/branch/return, implicit), drawn arrows, `H`/`L` resolution with the reopen fallback and the three policies, `J`/`K` edge crossing, move checks, picker order, the implicit (legacy) flow |
| `trail.json` | append, the 30 s correction (forward and return hops, the exact boundary, no chaining), stale trails, the 16-stop cap, invalid trails, display (last 6, "… N antes", visits) |
| `progress.json` | counts by type (cancelled out, NON_TASK ignored, modifiers, unknown symbols, nesting, fences, frontmatter, comment callouts), `next` with the new cycle, overdue and day rollover, the pt-BR label |
| `follow.json` | triggers, forward-only, same-step and canceled no-ops, `reopened`, `block`, the implicit flow |
| `comments.json` | parse, serialize, byte round trips, malformed callouts, next id, and planner outcomes (`add` with and without a section, `reply` placement, `resolve`/`reopen` of a thread, an English section heading, local author, agent marker) |
| `keymap.cases.json` | the §12 rows in SPEC-KEYMAP §8.1's case format, to merge into `vectors/keymap` |

The taskstatus vectors change one expectation at QV0 (`cycle` of `" "` → `"/"`, §9.1) and LFM gains the 1.4 cases (§10.1). Clients keep screen tests (keyboard-only walk of a branching board, goldens for the TUI in pt-BR and English).

## 17. Waves

| Wave | Delivers | Depends on |
|---|---|---|
| **QV0** | This spec accepted; vectors; registry 1.9.0; Go planners (`flow.go`, `progress.go`, `comments.go`); SPEC-KEYMAP rows and exceptions E16–E18 with the keymap vectors; LFM 1.4 (`comment` kind, title-line ids); SPEC-PROJECTS §2.1 default cycle; SPEC-OPS allow-list; SPEC-PROJECTS-V2 §3.5/§4.1/§6.1 and SPEC-NAVEGACAO §4.1–§4.2 amendments (§18) | — |
| **QV1 server** | `step`/`to`/`flow_policy`/`follow`/`trail`/`comments.*` settings and validation; executor: `trail` in every status write, follow step, `comment.*` with `ctx.author`, the edit-range guard, ledger (migration 0019), `note.comment` capability and seed roles, `comment.added` feed event, erasure pseudonymisation; issue index task counts + `due_open` (`index_schema` bump); `task.progress` | QV0 |
| **QV2 web** | flow Quadro and note-board rendering (§3), keys (§12), the panel sections (§11) with composer, progress and overdue in reader/Live/cards, recurrence editor, motion (§13), "Conversas" in Início; TS ports | QV1 for bound books (local-only parts with QV0) |
| **QV3 Mac** | the same on SwiftUI/TextKit; Swift ports; LUMI-250 viewport inset | QV1 |
| **QV4 TUI/CLI** | text flow board, panel box with tasks/caminho/comments, progress text, overdue glyph, struck cancelled tasks, recurrence box; `lumi comment …`, `lumi issue flow <livro>` (prints columns and arrows); local-book planners | QV0 (local), QV1 (bound) |

QV2–QV4 run in parallel after QV1. Each client lands its keymap cases gating in the same PR (SPEC-KEYMAP §8.1).

## 18. Edits this spec makes to other documents (applied at QV0)

| Where | Today | Becomes |
|---|---|---|
| `docs/SPEC-PROJECTS.md:46` and `spec/vectors/taskstatus/cases.json` `cycle` | `[ ]` next `x` | next `/` (§9.1) |
| `docs/SPEC-PROJECTS-V2.md:136` | "Indexers read only up to the closing `---` … never the body" | issue rows also carry body task counts (bounded scan, §6.3) |
| `docs/SPEC-PROJECTS-V2.md:244` | Quadro: one column per non-hidden status | one column per **step** (§2.1, identical when no `step`) |
| `docs/SPEC-PROJECTS-V2.md:171` | `rules` unknown keys refused | `follow` allowed (§8.1) |
| `docs/SPEC-OPS.md:139` | allow-list and value shapes | `trail`, `lumi-flow`; nested maps as SPEC-PROJECTS-V2 §13 |
| `docs/SPEC-KEYMAP.md:368`, `:381`, `:786` (E1) and `docs/SPEC-PARTE2.md:136` | BR `K` is always hover; up is Shift-Up | E17 (§12) |
| `docs/SPEC-KEYMAP.md:738` (`projects2` `x` = `project.item.toggle`), `:743` (`c`/`r`) | `x` concluir; `c`/`r` cycle/release | E16; `c`/`r` unchanged on fields, `C` comments, `r` replies on comment rows (E18) |
| `docs/SPEC-NAVEGACAO.md:164` | panel hands are the issue hands | plus task and comment rows (§11, E18) |
| `docs/SPEC-NAVEGACAO.md:171` | the panel overlays, never pushes content | on boards it insets the viewport (LUMI-250, §11) |
| `docs/SPEC-LFM.md:111` | 11 callout kinds; title ids not specified | `comment` kind; title-line id (§10.1) |
| `SPEC.md:88`, `:330`, `:647` | Commenter = Viewer, comments not implemented | `note.comment` (§10.3) |
| `docs/SPEC-PROJECTS-V2.md` §3.1 / §3.6 (op-owned keys, template keys ignored) | no `trail` | `trail` is op-owned: executor-written, ignored from templates, `note.meta.set trail` from an agent is `403 agent_forbidden` (§5.2) |
| `docs/SPEC-PROJECTS-V2.md` §4.1 and `:175` (registries in book settings) | entries `{id, name, category, default?, icon?, tone?}` | entries gain `step?`/`to?` (§2.1); book settings gain `issues.flow_policy`, `issues.follow`, `issues.trail`, `comments.heading`, all `vault.manage`, never agent-patched |
| `docs/SPEC-AI.md:77` (§3.1 `write` scope), `:78` | `write` = `note.create`, `note.edit` | `write` also maps `note.comment`; `comment.delete` joins the always-confirmed destructive ops (§10.3) |
| `docs/SPEC-LIVROS.md` (feed event list) and CLAUDE.md's copy | no comment event | `comment.added` (ids only, §10.3) |
| `docs/SPEC-SETTINGS.md` registry | — | rows for `issues.flow_policy`, `issues.follow`, `issues.trail`, `comments.heading` (book) and `comments.author` (device, local books) |
| `docs/SPEC-KEYMAP.md` §3.1 leader tree, §4 Kanban (`BR` `<Tab>`), §5 (E8, E16–E18), `spec/vectors/keymap/keymap.schema.json` `change` enum | — | `Space t c` / `Space t r`; BR `Tab` = panel; E8 amended for BR `u`; the enum gains `"QV"` (§12) |
| `docs/SPEC-PARTE2.md` §5 (note Kanban format) | lumi adds no frontmatter to boards | the optional `lumi-flow` key (§2.2) |
| `docs/SPEC-OPS.md` §4.1 planning context, errors | — | `ctx.author`, `ctx.agent`, `ctx.flow_policy`, `ctx.follow`; `invalid_args` detail `out_of_flow` (§4.1) |
| `docs/PERF-BUDGETS.md` (web lazy chunks) | project chunk budget | + ≤ 8 kB gz for the flow view (§13) |

Prototype differences kept on purpose: `Enter` opens the issue fullscreen (not the panel); `Tab` focuses the panel on open (NAVEGACAO §4.1); `-` stays the explorer (cancel is `X`); `c` stays "ciclo" (comment is `C`); the comment id sits where the owner wrote it (end of the title line) with LFM 1.4 making it a real block id.

## 19. Open questions and adopted defaults

Owner-visible decisions that are **hard to reverse** (they shape files in users' books):

1. **Stage history is written into each issue (`trail`).** Default: yes, one bounded frontmatter key written with every status change (§5). Reversing later loses history that a log cannot rebuild after 30 days; the alternative (compute from changesets) loses everything older than 30 days and everything in local books. Setting `issues.trail: false` exists for books that want clean frontmatter.
2. **Comment notation and resolution.** Default: callouts `[!comment]` in a trailing `## Comentários` section, id at the end of the title (`… · re ^c1 ^c3`, LFM 1.4), **resolved = folded** (`[!comment]-`) rather than `[!comment|resolvido]` (the `|` form is not an LFM callout and would degrade to a quote in lumi's own parser and on GitHub). Once books hold comments, the format is a migration to change.
3. **Account erasure rewrites comment authors.** Default: pseudonymise the `@author` token of the erased user's verified comments in every book (`@ex-membro-<hex>`), keep the bodies. Alternative: keep usernames (book content) or delete the comments. Rewriting is irreversible by design.

Adopted defaults (cheap to change):

| # | Question | Default |
|---|---|---|
| D1 | Flow policy outside the flow | `free` with a toast; `confirm` inline; `block` opt-in |
| D2 | Correction window | 30 s, strict |
| D3 | Trail cap | 16 stops; display 6 |
| D4 | Nested tasks | every task line counts |
| D5 | Subissues in progress | separate chip, never merged |
| D6 | `all_done` target | `done` (book default); projects override |
| D7 | Follow direction | forward only; `reopened` opt-in |
| D8 | Click cycle | `[ ] → [/] → [x]` by default; two-step preset available |
| D9 | `x` on cards | advance the next task; no-task cards keep concluir |
| D10 | Comment key | `C` (keeps `c` = ciclo) |
| D11 | Anchored comments (on a paragraph `^b1`) | not in this epic; the header grammar reserves ` · sobre ^<block>` before the id |
| D12 | Notifications | feed + Início "Conversas"; no push |
| D13 | Comment edit/delete | author edits (`· editado`); author or editors delete |
| D14 | Panel on boards | insets the viewport (LUMI-250); overlays elsewhere |
| D15 | Note-board flow storage | `lumi-flow` frontmatter (travels with the file, invisible to Obsidian Kanban's columns) |

## Review 2026-12-08

Independent review (principal engineer), applied in place:
- **Waves and markers:** waves renamed `QV0`–`QV4` (they collided with SPEC-KEYMAP's `Q7` package and the themes brief's `W*`); the keymap cases use a new `change: "QV"` marker instead of reusing `Q7`.
- **Tones and icons:** stage tones are SPEC-CORES-TIPOS §2 stored tones (invalid/hex reads as the category default); stage header icons are status icons, not the kind icons of SPEC-CORES-TIPOS §4.
- **Never trap a card:** moves into or out of a `canceled`-category status are never policed (a cancelled issue is never a column and could otherwise be held forever under `block`); the policy's scope is pinned and `block` is enforced by the planners (`out_of_flow`), so CLI and agents agree (§4.1). `flow.json`: `to-canceled-confirm` now moves, picker rows for `canceled` are not "fora do fluxo", new `reopen-from-canceled-block` case.
- **Trail:** note-board card moves no longer write a linked issue's trail (lanes are not statuses; the mixed trail corrupted `returns`), so the lane-title path format is gone; steps come from the current registry and stepless ids never count as returns; `at` format pinned; the display's first stop never carries `↺` (README `return_hops` clarified).
- **Follow rules:** evaluation order and level semantics pinned (`all_done`, then `reopened`, then `started`; first firing trigger decides, no fall-through), matching `follow.json`; one case's inconsistent counts fixed.
- **Comments:** `edit`/`delete` authorship comes from the ledger, never the header text; `header_sha256` excludes the fold sign; migration number is "next free at merge"; agent reach of `comment.delete` stated consistently (destructive, always confirmed); the erasure pseudonym is random, not derived from the user; the link example is a markdown link (lumi never writes wikilinks by default).
- **`lumi-flow` canonical form** never contains `[[`/`]]`.
- **Keys:** `x`/`gt` advance on `projects2` list/board only; BR `Tab` and `u` called out as changes (E8 amended); the composer swallows keys.
- **Motion:** the panel exit is ≤ 140 ms (DESIGN-LANGUAGE §6.2).
- **§18** gained the missing amendments (SPEC-PROJECTS-V2 §3.1/§3.6/§4.1, SPEC-AI §3.1, SPEC-LIVROS feed, SPEC-SETTINGS, SPEC-KEYMAP leader/E8/schema, SPEC-PARTE2 §5, SPEC-OPS context/errors, PERF-BUDGETS).
