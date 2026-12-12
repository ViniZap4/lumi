# Proposal: the quiet note (properties and comments on demand)

Status: **accepted 2026-12-11, D1–D3 as recommended; promoted to [`SPEC-QUADRO-VIVO.md`](./SPEC-QUADRO-VIVO.md) §10.5 (conversation line and sheet), §11.1 (properties line and grid) and §20 (implementation brief), [`SPEC-PROPRIEDADES.md`](./SPEC-PROPRIEDADES.md) §7 (placement: the line by default everywhere, the rail opt-in as "Lateral") and [`SPEC-KEYMAP.md`](./SPEC-KEYMAP.md) §4.12 (`change: "NOTA"`), with the vectors `spec/vectors/notaline` (Go `go/notaline`).** This document stays as the rationale. Where it differs from the specs, the specs win; §12 lists the refinements made after acceptance. Prototype: `lab/nota-minima/` (`./serve.sh`, then http://127.0.0.1:4173/nota-minima/).

> Owner, 2026-12-11 (paraphrased): "Na nota tem muita coisa acontecendo, como as propriedades e os comentários. Mantenha, mas mude como os comentários aparecem e como se interage com eles. A intenção continua minimalista."

## Resumo (pt-BR)

**Aceita em 2026-12-11** (D1–D3 como recomendado) e refinada no mesmo dia (§12). As regras agora estão nas specs; este texto fica como justificativa.

Hoje uma issue aberta mostra, antes e depois do texto, tudo o que ela sabe: o cabeçalho com pílula de status e barra de progresso, de 5 a 13 propriedades (as vazias como "—"), "Daqui vai para" com três linhas, a linha do tempo inteira (cada movimento do quadro, cada comentário aberto com avatar, corpo e ações) e o compositor sempre visível. Na nota inteira as propriedades ainda ganham uma coluna lateral de 280 px. O texto da nota, que é o motivo de abrir, fica espremido no meio.

A proposta: **o texto é o protagonista; os metadados sussurram; o resto aparece quando você pede.**
- **Propriedades fechadas = uma linha quieta** sob o título: `● Revisão · p1 · @ana · vence dom · ▮▯▯ 1/3 · 1 atrasada · +5`. Só valores preenchidos, nunca "—"; a linha nunca quebra: o que não cabe entra no `+N`. `Space v p` (ou um clique na linha) abre a grade editável no mesmo lugar; `Esc` fecha. Igual no painel, na nota inteira e na TUI. A coluna lateral vira opção ("Lateral"), não o padrão.
- **Comentários = uma linha de conversa** no pé da coluna da nota: `2 conversas · @bia há 2 h · 1 resolvida`, com um ponto de destaque se houver novidade desde a última visita. `Space v c` (ou um clique) abre a **folha de conversas** subindo a partir dessa linha: uma linha por conversa aberta; `Enter` abre a conversa; resolvidas ficam escondidas atrás de "1 resolvida". Movimentos do quadro só aparecem dentro da folha, num "caminho" dobrado.
- **Escrever e responder:** `C` comenta de qualquer lugar da nota (a folha abre com o compositor), `r` responde à conversa sob o cursor, `x` resolve / reabre, `⌘⏎` envia, `Esc` sai guardando o rascunho (a linha mostra "rascunho"). Mouse: clique na linha, "Responder" e "Resolver" aparecem ao passar o mouse.
- **O formato não muda:** continuam callouts `[!comment]` na seção `## Comentários` escritos pelos ops `comment.*`; resolvida = dobrada. A seção só deixa de aparecer no corpo em Leitura e Ao vivo (a Fonte mostra o arquivo como é; "ver no arquivo" continua na folha).
- Movimento reduzido: a folha e a grade aparecem no lugar, opacidade ≤ 100 ms.

Decisões para o dono (§9): **D1** propriedades fechadas por padrão também na nota inteira (a lateral vira opção): recomendado **sim**. **D2** onde as conversas abrem: folha no pé da coluna, igual no painel e na nota inteira (recomendado) ou expandidas no fim do texto. **D3** comentários ancorados num trecho com marcas na margem: recomendado **agora não** (exigiria acrescentar ` · em ^bN` ao título do callout).

---

## 1. Today: what competes with the note text

Counted on the prototype's issue (LUMI-284, 13 properties of which 3 empty, 3 tasks, 3 trail hops, 3 threads with 7 comments, 1 resolved).

### 1.1 Web (`web-client/src/components/projects2/IssuePaneView2.svelte`, `panel/PanelDoc.svelte`, `panel/PanelComments.svelte`)

| region | panel (docked) | whole note (pane ≥ 1100 px) |
|---|---|---|
| header | kicker, type icon, key, stage pill, title, progress bar + `1/3 · 1 fazendo · 1 atrasada` | top bar: type chip, key chip, Liberar, Nota, pane controls; title; full-width progress bar |
| properties | 5 always-on chips (status, type, priority, assignee, projects) **plus every non-empty one**, `+ adicionar`, "Liberar" (`PanelDoc` `props(all)`) | a 280 px right rail with a head (Propriedades, ⤒, ⇥) and every row; empty ones read `—` |
| between | "Daqui vai para": up to 3 target rows, each with a key cap; sub-issues list | sub-issues list |
| body | the live editor, squeezed between the header block and the timeline (the timeline takes ≤ ~40 %) | the rendered body at the reading measure, narrowed by the rail |
| after | "Atividade": every trail hop as a line with a dot, then every comment open with a 22 px avatar on the rule, the author, time, rendered body and Responder / Resolver; resolved threads one line each; the composer (avatar + textarea) always at the end | the comments section renders as plain callouts at the end of the body |

What competes: on a 900 px tall docked panel the body gets ~260 px; the timeline alone is taller than the body on any issue with 2+ threads. The composer is a permanent input box. Empty properties are visible as `—`. Every hop of the board is a line of text that says what the status pill already says.

### 1.2 Mac (`apple-client/Sources/LumiUI/Projects2/P2PanelSections.swift`, `IssuePanelRail.swift`, `Props/PropRowsView.swift`)

The same stack in `IPPanelLayout`: header, `IPChips` (top line, `+N` fold), flow strip, then the live body, then the timeline footer (hops, threads, composer). Full screen uses `IPRail` by preference (rail, shown). Same density as the web; the rail head carries its own buttons; avatars on the rule and actions on each message.

### 1.3 TUI (`tui-client/ui/p2_panel.go`, `ui/p2_props.go`)

A box beside the board, top to bottom: key + status, wrapped title, progress, **Tarefas** (every task), **Caminho**, **Daqui vai para**, **Comentários** (every open message, each with its header line), the composer when open, then **Propriedades** with every key including `—` ones. On a 40-row terminal the properties start below the fold; the panel is a list of section heads in `Secondary` bold.

### 1.4 The pattern

1. **Everything is always on.** There is no closed state: properties fold only to the 5 "main" ones (still 5 chips), comments never fold except resolved threads, the composer never hides.
2. **Repetition.** Status shows as the header pill, as a property chip and as the last trail hop. Progress shows in the header and again as the task list (TUI).
3. **Chrome per item.** Avatars, action buttons, section heads, a rule, key caps: each is calm alone; together they are a dashboard.
4. **Two columns in a whole note.** The rail halves the room the text gets on screens just over 1100 px.

## 2. Principles

1. **The note text is the hero.** On open, the first screen is the title and the text. Nothing above the title; at most one line between title and text; at most one line under the text.
2. **Metadata whispers.** Closed metadata is one line of `ink3` text at the small size: no boxes, no pills except the status dot in its stage tone, no section heads, no empty values.
3. **Show on intent.** A key, a click or a hint opens more; `Esc` closes it. Opening never moves the text above it (the grid opens below the line, the sheet rises over the bottom of the column).
4. **One closed state, everywhere.** Panel, whole note and TUI show the same two lines (properties line, conversation line); only what opens differs in shape.
5. **Format unchanged.** The file stays the same markdown (`[!comment]` callouts, frontmatter). This is a rendering and interaction change only.
6. **Keyboard first, mouse friendly.** Every closed line is a row (`j`/`k` in the panel), an `f` hint target and a click target.

## 3. Properties

### 3.1 Closed: the properties line

One line directly under the title, `ink3`, the small size, items separated by ` · `:

```
● Revisão · p1 · @ana · vence dom · ▮▯▯ 1/3 · 1 atrasada · +5
```

- **Order:** status (dot in its stage tone + name), priority when urgent (below), assignee, the nearest date (due if set, else target, else start; overdue in `warning`), task progress (the segmented bar at 6 px tall, then `1/3`; `· 1 atrasada` only when late), then `+N` = the other non-empty properties.
- **Empty values never show.** A property with no value is not a chip, not a `—`, not counted in `+N`.
- **Priority** joins the line only when `p0` or `p1` (`p0` / `p1` as text in its `danger` / `warning` tone right after the status), else it counts in `+N`. Status, urgent priority and an overdue date are the only coloured items.
- **Type** is the kind icon in front of the key above the title (one 13 px glyph, no chip), not a property item.
- **Plain notes** (not issues): `tags` as `#tag` in `ink3`, then `+N`; a note without frontmatter shows no line at all.
- **Width:** the line never wraps; when it is too long, items drop from the right into `+N`.
- **Hover:** the whole line brightens to `ink2` and the `+N` reads `+5 propriedades` (where it fits; a tooltip in the panel). A click on an item opens the grid with that row focused and its editor open; a click elsewhere opens the grid.

### 3.2 Open: the grid

`Space v p`, a click on the line, `Enter` on the line row (panel) or its `f` hint opens the grid **in place of the line**, below the title, pushing the text down (never covering it):

```
Status       ● Revisão
Responsável  @ana
Vence        dom, 13 dez
Prioridade   ● p1
Projetos     ◇ Lumi 0.5
Ciclo        ◷ Ciclo 42
Etiquetas    #sync  #offline
Estimativa   3
Pai          ◆ LUMI-270 Comentários
+ propriedade                       a
```

- The SPEC-PROPRIEDADES §7 grid (labels `ink3` in a 9 ch column, values `ink1`, 28 px rows), **only non-empty rows**, then one `+ propriedade` row. `a` adds; the key box lists the empty built-ins first (`início`, `alvo`, `release`), so nothing is lost by hiding them.
- Keys inside: `j`/`k`, `Enter`/`e` edit (typed editors unchanged), `a` add, `d d` remove (toast, `u` undoes), `Esc` closes the grid (a second `Esc` is the context's). Editors and writes are SPEC-PROPRIEDADES §4, §9 unchanged.
- **Memory:** open/closed is remembered per device per context (panel, whole note), not per note. Default closed.
- **Rail.** "Lateral" stays a device preference for whole notes (D1): with it on, the grid sits in the right rail at whole-note widths and the line still shows under the title while the rail is closed. Default: off.

### 3.3 Flow strip and sub-issues (the panel's other neighbours)

Not the owner's complaint, but they share the space:
- **"Daqui vai para"** becomes one quiet line under the properties line in the panel: `→ Testando  L   ↺ Fazendo  H` (`ink3`, key caps at `ink3`, no section head). `x`/`Enter` on that row opens the existing move picker. In a whole note it is absent (the board is not there).
- **Sub-issues** move into the grid as a row `Sub-issues  1/2 ▸` (Enter lists them), not a section.

## 4. Comments

### 4.1 Closed: the conversation line

One line pinned to the **bottom of the note column** (inside the panel; at the bottom of the note pane in a whole note, above the window's margin line, never part of it):

```
2 conversas · @bia há 2 h · 1 resolvida                          •
```

- Reads: open threads (`N conversas`, or `1 conversa`), the latest activity (`@author há 2 h`, `@author (agente)` for agent comments), then resolved (`· 1 resolvida`) and, when present, `· 1 pendente` (offline queue), `· rascunho` (an unsent draft for this note on this device).
- **New since last visit:** a 6 px accent dot at the line's end (per device read state, the same one Início's "Conversas" uses, SPEC-QUADRO-VIVO §10.3). Opening the sheet clears it.
- **No comments:** the line reads only `comentar` in `ink4` (mouse discoverability; `C` for keys). Read-only viewers without `note.comment` and no comments: no line.
- **Writing:** the line hides in the "writing" rest state and in Zen (DESIGN-LANGUAGE §8.3, §9), like other chrome.
- In Reading and Live the `## Comentários` section **does not render in the body**; the line stands for it. Source shows the file as is.

### 4.2 Open: the conversation sheet

`Space v c`, a click on the line, `Enter` on it (panel row) or `C` opens the **sheet**: it rises from the line over the bottom of the note column, up to 60 % of the column's height (panel and whole note alike), with a hairline top edge and the column's own surface (no shadow box, no scrim; the text above stays readable and scrollable by mouse).

Level 1, the list (one line per open thread, newest activity first):

```
Conversas                                  ver no arquivo  ×
▌B  @bia · há 2 h      O rascunho some ao trocar de aba?      ↳ 2
 V  @vinizap · ontem   Comentário do agente marcado como…     ↳ 1
 1 resolvida
```

- Initial in a 18 px disc (accent; agents `secondary` with `✦`), author, relative time, the first line of the root (plain text, ≤ 1 line), replies count. The focused row gets the accent wash.
- `1 resolvida` is the last row, `ink3`; `Enter` lists the resolved threads below it, dimmed.

Level 2, a thread (`Enter` / `l` on a row, or a click):

```
‹ Conversas
B  @bia · há 2 h
   O rascunho some ao trocar de aba? Testei no Safari e no app.
V  @vinizap · há 1 h
   Some só no Safari. O `saveDraft` roda no `blur`, que o Safari…
✦  @vinizap (agente) · há 40 min
   Achei: `visibilitychange` resolve. Abri o PR #212.
                                   r responder · x resolver
```

- Messages rendered by the shared renderer at panel scale, no avatars on a rule, no per-message buttons: the thread's two actions sit once at its end, `ink3`, brightening when the thread is focused or hovered.
- "não verificado" (§10.2 ledger) stays visible on any unverified message: it is a security signal, never hidden while the content shows.
- `h` / `Backspace` / `‹` return to the list; `Esc` closes the sheet.
- **Trail hops** (board moves) are not in the list. The thread list ends with one fold `caminho: A fazer → Fazendo → Revisão` (`Enter` expands to the hop lines with times). The status in the properties line already tells where the issue is.

### 4.3 Composing and replying

| intent | keys | mouse |
|---|---|---|
| new comment | `C` from any row of the note (panel, whole note in Reading; in the editor `Space v c` then `C`) | the line's `comentar`, or "Nova conversa" at the sheet's foot |
| reply | `r` on a thread row (list or thread) | "Responder" at the thread's end |
| send | `⌘⏎` (Apple, web on macOS), `Ctrl-Enter` (web), `Ctrl-s` (TUI) | "Enviar" |
| leave keeping the draft | `Esc` (the line then shows `· rascunho`) | click outside the sheet |
| resolve / reopen | `x` on a thread row | "Resolver" / "Reabrir" |
| expand composer | `⌘⇧⏎` / the expand button | as today: full screen panel |

- The composer appears **only** when composing: a single growing textarea at the sheet's foot, `como @user` or `respondendo a @bia ×` above it in `ink3`. While it has focus every key is text (SPEC-QUADRO-VIVO §12 unchanged).
- A sent comment lands in its thread with the remote-edit flash (600 ms) and the sheet stays open on that thread; resolving a thread folds its row out of the list on **snappy** and bumps `1 resolvida → 2 resolvidas`.

### 4.4 Mapping to the format (unchanged)

| on screen | in the file |
|---|---|
| a conversation | a root `[!comment]` callout and its contiguous `re ^cN` replies (§10.1) |
| open / resolved | `[!comment]` / `[!comment]-` on the root (resolve = `comment.resolve`, one character per comment) |
| new / reply / edit / delete | `comment.add` / `comment.reply` / `comment.edit` / `comment.delete` (executor, author from the session) |
| "ver no arquivo" | the raw callouts, as today |
| hidden from the body | the `## Comentários` section (§10.1 section rule) in Reading and Live; comment callouts **outside** the section still render in place (ops never move them) and are counted by the line |
| unread dot | per-device read state (feed `comment.added`), no file change |

No new frontmatter, no new callout syntax, no new op. In Live, the section is one atomic, read-only replaced range (the panel's "editable window" rule, §11, generalised to the whole note); `G` lands before it.

## 5. Per context

| | panel (docked / floating) | whole note (pane, full-screen panel) | TUI |
|---|---|---|---|
| properties line | under the title; a row (`j`/`k`) | under the title | under the title, one line, `+N` |
| properties open | grid in place, inside the panel's scroll | grid in place (or the rail, D1 "Lateral") | the rows replace the line (`Space v p` / `Enter` on it); `e` prompts unchanged |
| flow line | one line under the properties | absent | one line |
| conversation line | pinned at the panel's bottom; a row | pinned at the pane's bottom | the box's last line |
| sheet | rises within the panel (≤ 60 %) | rises within the pane's column (≤ 60 %, reading measure) | the box's lower half becomes the list / thread; the body keeps the upper half |
| rows (`j`/`k`) | properties line → flow line → body → conversation line (was: every property, target, body, every comment) | — (scroll keys; the lines are hint and leader targets) | as the panel |

## 6. Keys (delta against SPEC-KEYMAP)

| keys | contexts | command | label | note |
|---|---|---|---|---|
| `Space v p` | `panel`, `reader`, `editor.normal` (issue or frontmatter note) | `issue.props.toggle` | propriedades | **changed:** one meaning everywhere: open / close the grid (was fold-secondary in the panel, hide-rail in panes) |
| `Space v c` | `panel`, `reader`, `preview`, `editor.normal` | `comment.sheet.toggle` (new) | conversas | new; `v` is already the "ver" group (`v r`, `v p`); free in every client |
| `C` | `panel`, `reader` (any note the session can comment on) | `comment.new` | comentar | **extended** from `panel`/BR to `reader`; free there. In `editor.normal` `C` stays vim's change-to-end |
| `j` / `k`, `l` / `Enter`, `h` / `<BS>`, `x`, `r`, `Esc` | new context `comments` (the sheet has focus) | `cursor.*`, `comment.expand`, `comment.back` (new), `comment.resolve.toggle`, `comment.reply`, `sheet.close` | | E18's row-scoped `x` / `r` carry over unchanged |
| `f` / `F` | everywhere | `hints.start` | | the properties line items, the conversation line, each thread row and the two thread actions get labels |

No existing binding moves. `z a` (fold secondary properties in the panel) becomes an alias of `Space v p` in `panel` for one release, then retires.

## 7. Motion and reduced motion

- Grid: height on **glide** (the line crossfades out in 120 ms as the rows rise in, stagger 18 ms, capped at 6 rows); closing is an exit (≤ 140 ms).
- Sheet: rises from the line on **glide** (translate, not height, so the text never reflows); level changes (list ↔ thread) slide 12 px horizontally with a 120 ms crossfade; closing ≤ 140 ms.
- Unread dot: static (no pulse; DESIGN-LANGUAGE §6.11 attention budget).
- **Reduce Motion** (system or app) and the TUI: everything appears in place; web/Mac use an opacity fade ≤ 100 ms. Nothing animates while typing; at rest 0 frames.

## 8. Hidden by default, and how to reach it

| hidden | reach it |
|---|---|
| empty properties | `a` (the key box lists them first) |
| non-key properties | `+N`, `Space v p`, a click on the line |
| the rail | the "Lateral" preference (D1) |
| every comment body | `Space v c`, a click on the line, `Enter` on its row |
| resolved threads | the "N resolvida(s)" row in the sheet |
| board trail hops | the `caminho` fold in the sheet |
| the composer | `C`, `r`, "comentar" |
| comment actions | the focused or hovered thread's end |
| the `## Comentários` section in the body | Source view, or "ver no arquivo" |

Never hidden: the status, an overdue date, late tasks, `não verificado` on shown messages, pending offline comments (counted on the line), a read-only notice.

## 9. Wireframes

### 9.1 Web / Mac: the panel, closed (proposed)

```
┌ ◆ LUMI-284 ───────────────────────────── ⤢  × ┐
│ Rascunho de comentário some ao trocar de aba  │
│ ● Revisão · p1 · @ana · vence dom · ▮▯▯ 1/3 +5 │
│ → Testando L   ↺ Fazendo H                    │
│                                               │
│ Quando o compositor perde o foco, o rascunho  │
│ deveria ficar salvo por nota e por aparelho.  │
│ No Safari ele some ao trocar de aba.          │
│                                               │
│ ## Tarefas                                    │
│ [x] Reproduzir no Safari                      │
│ [/] Salvar no visibilitychange                │
│ [ ] Teste de regressão                        │
│                                               │
│                                               │
│ 2 conversas · @bia há 2 h · 1 resolvida     • │
└───────────────────────────────────────────────┘
```

### 9.2 Web / Mac: the panel, sheet open on a thread

```
┌ ◆ LUMI-284 ───────────────────────────── ⤢  × ┐
│ Rascunho de comentário some ao trocar de aba  │
│ ● Revisão · p1 · @ana · vence dom · ▮▯▯ 1/3 +5 │
│ Quando o compositor perde o foco, o rascunho  │
│ deveria ficar salvo por nota e por aparelho.  │
│ ─────────────────────────────────────────────│
│ ‹ Conversas                    ver no arquivo │
│ B @bia · há 2 h                               │
│   O rascunho some ao trocar de aba? Testei no │
│   Safari e no app.                            │
│ V @vinizap · há 1 h                           │
│   Some só no Safari. O saveDraft roda no blur │
│ ✦ @vinizap (agente) · há 40 min               │
│   Achei: visibilitychange resolve. PR #212.   │
│                      r responder · x resolver │
└───────────────────────────────────────────────┘
```

### 9.3 Web / Mac: whole note, properties open

```
  ◆ LUMI-284
  Rascunho de comentário some ao trocar de aba

  Status       ● Revisão
  Responsável  @ana
  Vence        dom, 13 dez
  Prioridade   ● p1
  Projetos     ◇ Lumi 0.5
  Etiquetas    #sync  #offline
  + propriedade                              a

  Quando o compositor perde o foco, o rascunho deveria
  ficar salvo por nota e por aparelho. …

  2 conversas · @bia há 2 h · 1 resolvida               •
```

### 9.4 TUI: panel closed and sheet open

```
╭ LUMI-284 ───────────────────────────╮   ╭ LUMI-284 ───────────────────────────╮
│ Rascunho de comentário some ao      │   │ Rascunho de comentário some ao      │
│ trocar de aba                       │   │ trocar de aba                       │
│ ● Revisão · p1 · @ana · dom · 1/3 +5│   │ ● Revisão · p1 · @ana · dom · 1/3 +5│
│ → Testando L  ↺ Fazendo H           │   │ Quando o compositor perde o foco,   │
│                                     │   │ ─────────────────────────────────── │
│ Quando o compositor perde o foco,   │   │ Conversas                           │
│ o rascunho deveria ficar salvo por  │   │ ▌@bia · 2 h   O rascunho some… ↳2   │
│ nota e por aparelho.                │   │  @vinizap · ontem Coment… ↳1        │
│ [x] Reproduzir no Safari            │   │  1 resolvida                        │
│ [/] Salvar no visibilitychange      │   │                                     │
│ [ ] Teste de regressão              │   │                                     │
│                                     │   │                                     │
│ 2 conversas · @bia 2 h · 1 resolv. •│   │ Enter abrir · r responder · x resol.│
╰─────────────────────────────────────╯   ╰─────────────────────────────────────╯
```

The TUI sections "Tarefas", "Caminho", "Daqui vai para", "Comentários", "Propriedades" go away as heads: tasks are the body's own lines, caminho is in the sheet, the flow is one line, properties are the line.

## 10. Decisions for the owner

- **D1. Properties closed by default in the whole note too; the rail becomes an opt-in "Lateral".** Today (SPEC-PROPRIEDADES §7, accepted this morning) a whole note at ≥ 1100 px opens with the rail. *Recommended: yes*, closed line everywhere; whoever wants the rail turns on "Lateral" once (per device). Alternative: keep the rail as the whole-note default and apply the quiet line only in the panel and narrow panes.
- **D2. Where conversations open.** *Recommended: the sheet rising from a line pinned at the bottom of the note column*, the same in the panel and the whole note, so a long note never hides its conversations at the end. Alternative: in the whole note, the line sits at the end of the text and expands inline there (closer to the file, but far away on long notes).
- **D3. Anchored comments with margin markers.** Commenting on a paragraph (a dot in the margin beside it) needs an anchor in the format, e.g. ` · em ^b3` in the callout title pointing to a block id (Obsidian keeps showing it as text). *Recommended: not now*; ship the line and the sheet first with note-level threads, and revisit when the sheet is in use.

## 11. Waves (if accepted)

1. **M1 (web):** properties line + grid, conversation line + sheet, `Space v c`, `C` in `reader`, section hidden in Reading/Live; keymap vectors.
2. **M2 (Apple):** the same in `IPPanelLayout` and the whole note; `IPRail` only behind "Lateral".
3. **M3 (TUI):** the box layout of §9.4; section heads retired; golden renders updated.

## 12. Refinements after acceptance (2026-12-11)

The owner accepted D1–D3 and asked for a more refined version. A critical pass changed these points, now normative in the specs:

- **Properties line:**
  - Separators are ` · ` at 55 % of `ink3`, fainter than the values.
  - Priority shows as `p0` / `p1` text in its tone after the status. The two-dot version read as two statuses.
  - Late tasks are their own item, `1 atrasada` in `warning`, which never drops. An overdue due date reads `venceu …` and never drops either.
  - Overflow is no longer "drop from the right": it follows an explicit rank (progress, then assignee or tags, then a plain date, then the urgent priority). That rank is pure and vector-tested (`Fit`).
  - The hover text `+5 propriedades` was cut; `+N` has a tooltip naming the keys.
  - Plain notes lead with their tags.
- **Conversation line:**
  - With no comments there is no line at all. `comentar · C` appears only on hover of the column's bottom edge or as an `f` target.
  - The new-activity dot leads the line (not at the far end, where it read as decoration).
  - Only open threads make news. Your own comments never do; agent comments do.
  - A note never opened on this device has no dot.
  - When narrow, the line drops the resolved count first.
- **Sheet:**
  - Height is the content, capped at `min(60 %, column − 160 px)` so the title and the properties line stay visible. Narrow columns get the whole column.
  - The note behind gains bottom padding so its end stays reachable.
  - `Esc` returns focus where the sheet was opened from.
  - The board-move history (`caminho`) left the sheet: it is a read-only `Caminho` row in the grid, next to the status it explains.
- **Composer:** drafts persist per device and per `(server, account, book, note)`, saved on input, blur, `visibilitychange` and `pagehide`, and are wiped with the replicas (LGPD). `@` opens the book's members. `Enter` is a new line; `⌘⏎` / `Ctrl-Enter` / `Ctrl-s` send.
- **Motion:** the sheet and the grid use **snappy** (90 % at 112 ms, within 1 % by 220 ms), not glide. Exits use `exit` (120 ms). Level changes slide 8 px and never crossfade. `reduzido` is a 100 ms dissolve.
- **Keys:**
  - `Space v c` also works inside the sheet (toggle).
  - The sheet is a context of its own (`comments`) with `h` / `Backspace` back and `l` / `Enter` in.
  - In the editor `C` stays vim's, so the path from Source/Live is `Space v c` then `C`.
- **TUI:** the line is fitted in cells (`lipgloss.Width`). It shows `● Revisão · p1 · vence dom · 1 atrasada · +6` at 120 columns and `● Revisão · 1 atrasada · +8` at 80, and no progress bar (only `1/3`). The five section heads are retired.
- **Themes:** the prototype runs in the dark (Tokyo Night) and light (Tokyo Day) tokens. Every colour is a tone.

**New decision (one, with a default):** *D4. Where the dot's read marker lives.* Recommended: **per device** (as Início's "Conversas" today; no server state, nothing to sync, LGPD-simple). Alternative: per account on the server, so reading on the Mac clears the dot on the web, which needs a new table and feed event.
