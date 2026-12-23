# CRDT client protocol (lumi, wave 1)

Status: normative for the web, Apple and TUI clients. The server requirements
in §10 were **implemented in waves 1b and 3** (deployed 2026-11-22); see the
status table at the top of §10. §12 (CRDT lineage / `crdt_epoch`, offline
replica acks, the `/state-vector` endpoint) was added with server migration
0008. Read sockets and ticket modes (§2.3–2.4, close codes `4403 read_only`
and `1012 mirror_rebuild` in §5) and the JSON-in-text canvas rules (§13.1)
were added on 2026-11-25 with server mirrors M2. §14 (operations: typed ops, content
addresses, the `/ops` executor and server-derived `op:*`/`ai:*` origins) was
added on 2026-11-26 with `docs/SPEC-OPS.md` (Phase 3 WP 2.1). §15 (32-bit client
IDs, close reason `client_id_alias`) was added on 2026-12-02 after the "Exemplos"
duplication incident. Restricted folders (`docs/SPEC-ENTERPRISE.md` §8: close `4410 access_lost`,
hidden notes answering like missing ones, filtered manifests and `/changes`, opaque ids) were added on
2026-12-14 as amendments in §2.4, §5, §10 and §12.7. Passages below that say "today"/"proposed"
describe the pre-wave-1b server and are kept for history.
Source of truth read for this spec: `server/internal/crdt/{crdt.go,registry.go}`,
`server/internal/wsync/{handler.go,hub.go,protocol.go}`,
`server/internal/notes/notes.go` (GetSnapshot / ApplyDiff / ApplyUpdate /
applyBodyToCRDT), `server/cmd/lumi-server/main.go` (fs-watcher bridge).

Keywords MUST / MUST NOT / SHOULD follow RFC 2119.

---

## 0. TL;DR (the five rules)

1. **Never seed.** A client MUST NOT write a note's text into a Y.Doc it has
   not first synced from the server. The server already holds the text in
   its own Y.Doc. A local insert under another clientID merges in as a
   *second copy* (vector V2).
2. **Join empty, edit after SyncStep2.** Start from an empty Y.Doc, connect,
   and allow editing only after the first SyncStep2 arrives. Until then show
   a read-only preview of the REST body.
3. **Ranged ops only.** Local edits become the smallest possible
   delete/insert ranges, applied to the *current* Y.Text in **one**
   transaction. Never use delete-all + insert-all (vectors V6, V7).
4. **One replica per note, kept for the session.** Reconnecting reuses the same
   Y.Doc. Do not throw it away on refetch or reconnect. If the doc has to be
   recreated, recreate it empty and join again (rule 2).
5. **Opaque editors merge 3-way.** A client that can only produce "new full
   text" (TUI + `$EDITOR`) MUST diff *base text → edited text* and apply those
   ops to a doc restored from the *base state*. It then sends the resulting
   update. It MUST NOT send bare text for the server to diff against current
   state, because that path is last-writer-wins (vector V9a).

---

## 1. Wire facts (as implemented today)

| Item | Value |
|---|---|
| Live endpoint | `GET /api/vaults/:vault/notes/:id/sync` upgraded to WebSocket. Auth is `?token=` (WS) and the server checks capability `note.edit` before the upgrade. Optional `?client_id=<uuid>` sets presence identity. |
| Framing | y-protocols v1, binary frames only (text frames ignored). Max frame 1 MiB. Idle read deadline 60 s, reset by any frame or pong. Every 15 s the server pings, and on a socket with no other traffic it also sends an empty awareness update `[1,1,0]` (keeps y-websocket's 30 s silence rule satisfied; clients ignore it). Per-user socket cap 32 (`LUMI_WS_MAX_USER_CONNECTIONS`); past it the server closes with 1008 and clients retry after 30–60 s with a notice, never treating 1008 as final. |
| Message types | `0` Sync (`0` Step1 sv, `1` Step2 update, `2` Update), `1` Awareness (the state is relayed unread; the server keeps each client's last one and sends on only new ones, §4.5). The server's `3`=Auth and `4`=QueryAwareness differ from y-websocket's (`2`=Auth, `3`=QueryAwareness), see §10 S8. |
| Server handshake | On join the server sends **SyncStep1(server sv)** first. On a client Step1 it replies **Step2(diff since client sv)**. The server treats client Step2 and Update the same way: apply, persist, fan out to the other subscribers (never echoed to the sender), schedule the disk mirror. |
| Doc layout | One root `Y.Text` named **`content`** holds the whole markdown body. Frontmatter is NOT in the CRDT. Updates are lib0 **v1** encoding. |
| Offsets | Y.Text indices are **UTF-16 code units** (JS string semantics). Native clients (Swift `String`, Go `string`) MUST convert. |
| Server init | `Registry.InitFromText` runs at note create, vault copy and federation import. It builds a fresh doc, inserts the body under the server's random clientID, and stores it as the snapshot. |
| Persistence | Every applied update is appended to `note_yjs_updates` and fires the federation persist hook. The log compacts into the snapshot at 200 rows or 1 MiB. |
| Disk mirror | Live updates are mirrored to the `.md` file (frontmatter preserved) after a 500 ms debounce. FS-watcher edits enter the live room as a prefix/suffix `ApplyTextDiff`. |
| REST | `GET …/snapshot` → `{id,path,text,vector_clock}` (vector_clock = base64 state vector). `POST …/diff` takes `{text, base_clock?, origin?}`, which is diffed against the server's current text, so it is LWW; `base_clock` is ignored today. It also takes `{update, origin?}`, a raw lib0-v1 update applied as a CRDT merge. *(Superseded: see §10 for `state`/`base_state`, §12 for `crdt_epoch` and `GET …/state-vector`.)* `GET …/content` serves the live doc's body while the note has an active room (the file mirror lags ~500 ms). |

---

## 2. Joining a note (live clients: web, Apple)

### 2.1 State machine

```
            new session(vault, note)            first SyncStep2
  IDLE ───────────────▶ CONNECTING ──▶ SYNCING ───────────────▶ LIVE
                            ▲  │ fatal close / auth dead           │  socket drop
                            │  ▼                                   ▼
                            │ CLOSED (terminal)               OFFLINE (editable)
                            └───────────── backoff reconnect ◀─────┘
```

### 2.2 Algorithm

1. Create a **new, empty** `Y.Doc` (fresh random clientID) and get
   `ytext = doc.getText('content')`. A session is bound to exactly one
   `(vaultID, noteID)`. Switching notes MUST destroy the session (provider
   first, then the doc) and build a new one. Retargeting a doc in place is
   forbidden: the previous note's items would leak into the new room.
2. Connect the provider. y-websocket does the following on its own: it sends
   Step1(local sv). It answers the server's Step1 with Step2, which for an
   empty doc is the 2-byte empty update `[0,0]`. It raises `sync(true)` when it
   receives Step2.
3. While in CONNECTING or SYNCING:
   - the editor MUST be read-only or not mounted. Show the REST `/content`
     body as a rendered preview with a "connecting" indicator.
   - the client MUST NOT insert anything into `ytext`.
4. On the first `sync(true)`, enter LIVE. Record `emptyAtSync =
   ytext.length === 0`. Mount the editor **with its initial document set to
   `ytext.toString()`**. Delta-based bindings such as y-codemirror.next only
   forward deltas, so an editor that starts empty over a non-empty Y.Text
   applies every later delta at the wrong offsets.
5. **Legacy and uninitialised notes.** Suppose `emptyAtSync` is true and the
   REST body is non-empty. Then the server never initialised this note's CRDT
   (no snapshot, no log). The client MUST NOT seed automatically, because
   editing an empty doc would make the next mirror overwrite the file with
   only the new keystrokes. The client MAY offer an explicit user action,
   "Load file contents", which inserts the body in one transaction with
   origin `lumi:init-from-file`. The action is allowed only when LIVE and
   `ytext.length === 0`. The proper fix is server-side lazy init (§10 S4).
   Once that ships, this branch becomes unreachable.
6. `sync(false)` after a disconnect does **not** return to read-only. The
   local doc is a valid replica, and offline edits are merged on reconnect
   (§5).

### 2.3 Read-only viewers

Clients without `note.edit` (Viewers, and every member of a mirror book) MAY
open a **read socket** (§2.4, `mode: "read"`, server M2). A read socket:

- joins empty, exactly like §2.2: Step1 → Step2 → live updates. It MUST NOT
  build a Y.Doc from REST text.
- MUST NOT send any update that changes the doc: no local edits, no offline
  replica merge, no Step2 with content. Answering the server's Step1 with
  the empty `[0,0]` Step2 is allowed (the server accepts an echo of what it
  already has). Clients SHOULD also send no awareness/presence state.
- binds the editor read-only: remote deltas are applied, local changes are
  dropped.
- does not persist an offline replica as an editable one.

Any doc-changing update on a read socket closes it with `4403 "read_only"`
(§5). Servers without read tickets (no `mode` in the ticket response), or a
`403` on the read ticket, fall back to the old rule: render `/content` or
`/snapshot` text only and refresh on the feed.

### 2.4 WS tickets and socket modes

`POST /api/vaults/:vault/notes/:id/ws-ticket`, optional body
`{"mode": "edit" | "read"}`:

| mode | capability | notes |
|---|---|---|
| `"edit"` (default, also for an empty body) | `note.edit` | an edit ticket on a mirror vault is `403 {"error":"mirror_read_only"}`; a Viewer gets `403 {"error":"forbidden"}` |
| `"read"` | `note.read` | the socket is read-only (§2.3) |

- `201 {ticket, expires_at, crdt_epoch, mode}`. The response **always**
  carries `mode`; servers that predate modes omit it, and clients MUST treat
  a missing `mode` as `"edit"`.
- An unknown mode is `400 {"error":"validation_failed"}`. It is gated as an
  edit ticket first, so a mirror vault still answers `mirror_read_only`.
- The ticket is single-use, valid 30 s, bound to the epoch it reported
  (§12.3), and goes in the WS URL as `?ticket=`. `?token=` is deprecated.
- **Enterprise (`docs/SPEC-ENTERPRISE.md` §6, §8, 2026-12-14).** A note in a
  restricted folder the caller cannot see answers the mint with
  `404 {"error":"note_not_found"}`, byte-identical to a missing note. An edit
  ticket needs `write` level on the note's path; at `read` level it answers
  `403 {"error":"forbidden"}` like a Viewer, and a book clamped by the
  read-only flag answers `403 {"error":"read_only_book"}` (read tickets work).
  Folder rules never change `crdt_epoch`.

---

## 3. Local edits → minimal ranged ops

### 3.1 Editor bindings that emit changes (CodeMirror, ProseMirror, NSTextView delegate)

Forward each editor change set to the Y.Text as ranged `delete(index, len)`
and `insert(index, text)` calls inside one `doc.transact(fn, ORIGIN_EDITOR)`.
y-codemirror.next already does this. For native text views, use the delegate
callback (`textView(_:shouldChangeTextIn:replacementString:)` or
`textDidChange` with the edited range). Convert the NSRange, which is in
UTF-16 already, directly to a Y index.

### 3.2 Whole-text editors (SwiftUI `TextEditor`, "save" buttons, `$EDITOR`)

When all the client has is `newText`:

```
cur  = ytext.toString()            // CURRENT replica text, read now, not "last saved"
if cur == newText: return
p = common prefix length (UTF-16 units)
s = common suffix length, limited to min(len(cur), len(newText)) - p
// never split a surrogate pair:
if p > 0 and isHighSurrogate(cur[p-1]):  p -= 1
if s > 0 and isLowSurrogate(cur[len(cur)-s]): s -= 1
doc.transact(ORIGIN_EDITOR):
    if len(cur)-p-s > 0: ytext.delete(p, len(cur)-p-s)
    if len(newText)-p-s > 0: ytext.insert(p, newText[p : len(newText)-s])
```

- The diff MUST be computed against the **current** Y.Text and applied
  synchronously. Remote updates must not interleave between the read and the
  write. On Apple, do both on the doc's serial queue or actor.
- Prefix/suffix produces one hunk. That is correct but coarse: if the user
  changed two distant places, everything between them is deleted and
  re-inserted, and concurrent remote edits inside that span get displaced. A
  **Myers / diff-match-patch** diff is RECOMMENDED. Apply its hunks in one
  transaction, **right to left** (descending index), so earlier indices stay
  valid.
- Forbidden: `ytext.delete(0, ytext.length); ytext.insert(0, newText)`.
  It resurrects text that was concurrently deleted (V7) and misplaces
  concurrent inserts (V6).
- Debounce whole-text diffs (≈150–300 ms idle). Do not run one per keystroke
  on large notes.

### 3.3 What gets sent

Live clients send nothing manually. The provider's `doc.on('update')`
handler ships each transaction's update as Sync/Update. A REST-only CRDT
client (Apple fallback) sends `POST /diff {update: base64(encodeStateAsUpdate(doc,
lastServerSV)), origin}`. After a 2xx it sets `lastServerSV` to the returned
`vector_clock`.

---

## 4. Remote updates → editors

1. Observe `ytext.observe((event, tr) => …)` and **skip** transactions whose
   `tr.origin` is the local editor origin. Those are already in the editor.
2. Convert `event.delta` (`retain` / `insert` / `delete`) into editor changes
   at running offsets, applied as one editor transaction annotated as remote.
   The annotation keeps them out of the local undo history and stops them
   being re-sent.
3. **Cursor and selection preservation.**
   - Editors with change mapping (CodeMirror, ProseMirror, NSTextStorage edits)
     map the selection through the change set themselves. Nothing else is
     needed.
   - Whole-text views (you can only `setText`): *before* applying the remote
     update, capture `anchorRel = Y.createRelativePositionFromTypeIndex(ytext,
     anchor, assoc)`, and the same for the head. After applying it, set the
     text and restore the selection with
     `Y.createAbsolutePositionFromRelativePosition(rel, doc).index`.
     Vector V14: a cursor at 6 becomes 9 after a remote `">> "` insert at 0.
     Store relative positions, not integers, for anything long-lived:
     bookmarks, comment anchors, remote cursors via awareness.
4. Never call the whole-text diff of §3.2 in reaction to a remote update.
   It would re-encode the remote change as a local one and double-apply it
   under a new clientID.

### 4.5 Presence: the awareness state

Every live editing client (web, Apple) publishes one y-protocols awareness
state per open note. Read-only sockets and headless sessions publish `null`.
The server relays it opaquely (§1) and never persists it (§6).

```json
{
  "user":   { "name": "Ana", "color": "#7aa2f7", "colorLight": "#7aa2f733",
              "self": "3f9a0c51d2e87b46", "client": "apple" },
  "cursor": { "anchor": <RelativePosition>, "head": <RelativePosition> },
  "mode":   "normal",
  "at":     { "v": "canvas", "x": 120.5, "y": -40 }
}
```

- **`user`**: display name, the colour from the shared `pickColor(username)`
  palette, and the selection tint `colorLight` (colour + `33`). `self` and
  `client` are optional. A client must not publish the username or the
  account id here: a username can be an e-mail address, and everybody in the
  note reads this state. The one exception: an account without a display name
  of its own (empty, or equal to the username) publishes the username as
  `name`, and only the part before the first `@` if it has one. A client ignores a `username` it receives from an
  older one; without a `name` it shows its own words for a person with no name
  (never the username).
- **What a peer publishes is untrusted**: the server relays it unread. Before
  drawing it, a client accepts `color` and `colorLight` only as `#rrggbb` or
  `#rrggbbaa`, else its default. `name` must be a string: control characters
  and line breaks become a space, invisible and bidirectional ones and lone
  surrogates are removed, and it is cut at 80 UTF-16 units without splitting
  a surrogate pair; an empty result is a name that is missing. It draws at
  most 50 carets, and 20 name tags and discs.
- **`user.self`** (optional): lets the windows and devices of one account know
  each other in this note. It is the first 16 lowercase hex digits of SHA-256
  over the UTF-8 text `lumi-presence/1`, the account's user id on this server,
  the vault id and the note id, joined by one NUL (`0x00`) each. It does not
  reveal the id, and differs in every note. For `u1`, `v1`, `n1` it is
  `3d0d566327df0052`. A client that can't compute it leaves it out. It is a
  hint, not a proof: anybody in the note can copy it. It may only choose the
  label of a caret (below), never a permission, an authorship or a filter.
- **`cursor`**: the focused editor's selection as Yjs relative positions of
  the note's `Y.Text` (`content`), in y-codemirror's form. The JSON is
  `JSON.stringify(Y.createRelativePositionFromTypeIndex(ytext, index))` with
  **every key present**: `{"type": null, "tname": "content", "item":
  {"client", "clock"} | null, "assoc": 0}`. Yjs tests `item !== null`, so a
  missing key breaks the receiver. Positions are between characters. A vim
  visual selection includes the character under the cursor: forward, `head`
  sits after it; backward, `anchor` sits after the anchor character. A
  blurred editor keeps its last cursor. A state without `cursor` (or one that
  doesn't resolve) draws no caret. `item` IDs name the authors' real client
  IDs (§15). A client without item-ID access (yswift) names the character at
  an index by deleting it in a scratch clone and reading the delete set; it
  throttles this, never per keystroke.
- **`mode`** (optional): the editing mode that shapes the caret peers draw.
  It's sent on change, throttled to one update per 100 ms, latest value wins.

  | `mode` | Caret drawn by peers |
  |---|---|
  | `"normal"`, `"visual"` | block over the character at `head` (visual with `head > anchor`: at `head - 1`); the selection is tinted with `colorLight` |
  | `"replace"` | underline under that character |
  | `"insert"`, `"none"` (no vim), missing, `null` or any other value | 2 px line at `head` |

  A block or underline at a line end (the character is `\n`) or the
  document end is one space wide. It never splits a surrogate pair: an
  offset on a low surrogate moves back one. Vim command-line mode publishes
  `"normal"`. Vectors: `spec/vectors/crdt/presence.cases.json`.

- **`at`** (optional): where the person is in a view that is not text: a canvas,
  a kanban or a project. A client that does not know it ignores it. It is
  display only: it never writes to the `Y.Doc`, marks a note as edited, locks
  anything or decides a permission.

  ```json
  {"v": "canvas", "x": 120.5, "y": -40, "sel": ["<node id>"],
   "drag": {"ids": ["<node id>"], "dx": 30, "dy": 12, "dw": 40, "dh": 0},
   "link": {"from": "<node id>", "side": "right"}, "edit": "<node id>"}
  {"v": "board", "card": "<card ref>",
   "drag": {"card": "<card ref>", "col": "<column ref>", "before": "<card ref>"}, "edit": true}
  {"v": "project", "view": "sprint", "issue": "<issue ref>",
   "drag": {"issue": "<issue ref>", "col": "<status>", "before": "<issue ref>"}, "edit": true}
  ```

  Every field but `v` may be missing. A client has one awareness state per
  socket: with two panes on one note, the one used last publishes `at`.

  - **Canvas.** All numbers are canvas units, never screen ones, and go out
    with at most one decimal. `x` and `y` are removed 1.5 s after the pointer
    leaves the canvas; `sel` stays.
    - `drag` needs `dx` and `dy`. They count from where the nodes were when the
      drag began: a receiver keeps the positions and sizes it had when it first
      saw that `drag` and draws from them, so an edit that arrives while `drag`
      is still set does not shift a node twice.
    - `dw` and `dh` make it a resize, and count only together. They are added to
      the width and height from when the drag began; the result is drawn at
      least 1 wide and 1 high. A resize from the bottom right corner has `dx`
      and `dy` 0.
    - `sel` is left out while it equals `drag.ids`. A receiver that gets a `drag`
      and no `sel` takes `drag.ids` as the selection.
    - `link` is a connection being drawn from one side of the node `from` (`top`,
      `right`, `bottom` or `left`) to `x`, `y`. Without `x` and `y`, or for a node
      the receiver does not have, nothing is drawn.
  - **Kanban.** A card ref is the card hash of `docs/SPEC-OPS.md` §5.1 (`h`), a
    `:` and its place among the cards of the board with the same hash, in board
    order from 0: `db67cdb2:0` for the one card `- [ ] Escrever o texto`. A
    column ref is the same hash over the UTF-8 bytes of the column's title, a `:`
    and its place among the columns with the same hash: `544c7954:0` for
    `Fazendo`. Typing in a card changes its hash: the sender publishes the new
    ref, and a receiver that finds no match keeps the last one for up to 1 s.
  - **Project.** The room is the live room of the **project note**, on every view
    of the project. `view` is `home`, `backlog`, `sprint`, `roadmap`, `issues`,
    `reports` or `board`; anything else is no view. The name of a saved view is
    never published. `col` is a status name, and only one that the project note
    itself has.
  - **`before`** is the item that the dragged one would stand in front of;
    without it, or without a match, it is the end of the column. It is never a
    number: people see different lists (filters, order, hidden issues), and a
    position would tell how many items the other one does not see.
  - **An issue ref is a hash.** Not everybody in the project's room can read
    every issue (restricted folders, `docs/SPEC-ENTERPRISE.md` §8), and a note id
    is often made of the title. The ref is the first 16 lowercase hex digits of
    SHA-256 over the UTF-8 text `lumi-presence/1`, `at`, the vault id (lowercase
    UUID text) and the issue's note id (as the server sends it, with no Unicode
    normalisation), joined by one NUL each. For `v1`, `n1` it is
    `c0a37cf8ad807ed4`; for `0b7e1c52-9d1f-4c7a-8a55-2f1d3c9e6b10`,
    `projetos-visão-geral` it is `31e2b2ebd7fa10e8`. A receiver compares it with
    the refs of the issues **it** can see. With no match it names nothing and
    hints at nothing: the person stands in the project's row of people, and no
    card, column or "hidden issue" is shown.
  - **The hash is not enough by itself**: a guessed title can be tested against
    it, it can be followed over time, and the column tells what happens to the
    issue. So a client publishes `issue`, `drag`, `edit` and `before` only when
    every restricted folder that covers the issue also covers the project note:
    whoever is in the room can then read the issue too. For another issue it
    publishes `v` and `view` only, and a `before` that would name one is left
    out.
    - The folders come from `GET /api/vaults/:vault/folders` (SPEC-ENTERPRISE
      §8.9). It gives every member the rules they can see, and so every rule over
      a note they can read. A rule covers a note when the note's folded path
      starts with its folded `prefix`, `/` included, at any depth (§8.3).
    - List not read yet, or the last read failed: `v` and `view` only. "No
      folders" and "not known" MUST be two different states. A server without
      the route (`404`, `405`, `501`) has no restricted folders.
    - When the rules change (`vault.updated` with `folders`), when the event
      stream comes back after a gap, and when the issue or the project note
      moves, the client judges again. Until the new list is there it withdraws
      the four fields. An answer asked for before the change does not count.

  **Sending.** Latest value wins, and nothing is sent when nothing changed. At
  most one update per 100 ms; the pointer and a drag may go every 50 ms with up
  to 4 other people in the room and every 100 ms with up to 10, and wait 250 ms
  above that: the server closes the socket of a receiver whose queue of 256
  frames is full. When the tab or window is hidden, `x`, `y`, `drag`, `link` and
  `edit` are removed. While it is hidden, what is no longer true is still
  withdrawn, but nothing new is said; the y-protocols renewal of the state goes
  on, or the others would see the person leave. Closing the view removes `at`. A
  socket without the right to edit publishes `null` as above, and still draws
  the others.

  **A drag** is only a drawing on the other screens; the move is the edit that
  arrives by sync, or from the server for an issue.

  - Cancelled (Esc, the view closed): the sender removes `drag` or `link` at
    once, and the ghost goes.
  - Dropped: the sender makes the edit first, then publishes the same `drag` with
    `"done": true`, and removes it once the move is confirmed or after 2 s. A
    receiver keeps that ghost where it is until the item arrives there, or for
    2 s, so nothing jumps back.
  - A person who leaves, or whose state times out, leaves no ghost.

  **Reading.** `at` is as untrusted as the rest. A number must be finite and
  within ±1e7, and `true` or `false` is not a number. `x` and `y` count only
  together. A string has at most 128 UTF-16 units; a longer one is dropped, never
  cut, since a cut id can be another item's. Of `sel` and `ids` the first 50
  count. A field of the wrong type or with an unknown value is as if missing
  (without `dx` or `dy` there is no `drag`), and an unknown `v` is no
  `at` at all. Everything is drawn as text, never as HTML. The limits of 50
  pointers and 20 tags are those of the carets.

**No echo.** A client MUST NOT send back an awareness update that came from its
socket, except when the changed ids include its own client id: somebody said it
had left, and it answers with its own state only. The `y-websocket` provider does
send everything back, so with N people in a room each of the N - 1 receivers
returns every move, and one update becomes N - 1 frames on every socket. The
answer to a `QueryAwareness` is not an echo.

**Ids, clocks and connecting.**

- A client id is at most 2^53 - 1, a clock is below 2^53 - 1 (so the next one is
  still a number that JavaScript has), and a state is valid JSON. The server
  drops an entry that breaks one of these and keeps the rest of the frame. A
  client MUST drop it in the same way, before it calculates with the clock: the
  answer to "you left" is that clock + 1, and a peer chooses the clock. An
  unchecked sum can overflow, which ends the program in some languages.
- The first awareness frame that a client sends on a socket has one entry, its
  own.
- When it reconnects, a client first raises its clock by 2. The server told the
  others that it left with its last clock + 1, and they take only a higher one.
  It also forgets the clocks of the others, or it would ignore the states that
  they still have.

The server sends on only the entries of a frame that are new, and no frame when
there are none. So an echo from an older client goes no further.

- A state is new when its clock is higher than the last one the server knows for
  that client, also for a client that left lately (it remembers at least the last
  512 per note), or when the server knows nothing of the client and its register
  (1024 clients per note) has room.
- A `null` is new only when it comes from the socket that owns the client's
  entry, with the clock of its last state or a higher one. Nobody else can report
  a client as gone.
- Exception, for clients that do not raise their clock when they reconnect: they
  may repeat the last one, but the others see them only after two more updates.
  It holds for the first awareness frame of a new socket, when the frame names
  only that client and the socket is of the same user. If the entry is still
  there, it moves to the new socket and nothing is sent on; if the client had
  left, its state is new.
- When the register is full, a new client (the 1025th) is not shown to the others
  until somebody leaves and it sends its state again.

Rendering rules shared by the clients (DESIGN-LANGUAGE §6.6):
- Carets and the name tag are in the peer's colour, with dark ink text.
- The tag shows while the peer moves, types or changes mode, and hides
  1.5 s after. A timer drives this, not a CSS animation, so it also hides
  under Reduce Motion. Hovering the caret shows it again.
- The tag floats over the text and is no part of it: it never changes a
  line's layout, makes the pane scroll or gets cut at the pane's edge. It sits
  above the caret. It hangs below on the first visible line, and when above it
  would cover the line the local user is typing on or another tag. It hides
  when neither side is free, when the caret is scrolled away or not drawn (in
  a fold, a table), and while app chrome covers the caret or the tag.
- A peer with the local `user.self` is the person's own other window: its
  caret is at 70 % and its tag shows only on hover, as "Você, em outro lugar"
  / "You, somewhere else". Without `self` on both sides it is drawn as any
  other peer.
- Carets sit above the editor's text and decorations, but below the local
  cursor, gutters, tooltips and every app overlay.
- A caret still for 12 s dims to 45 %. Carets glide on the glide spring
  (≤ 220 ms), never when they only shift because the local user typed.

---

## 5. Reconnection and resync

- Keep the **same** Y.Doc across disconnects. On reconnect the provider sends
  Step1(local sv), so the server returns everything we missed. It answers the
  server's Step1 with Step2, so the server receives every offline edit. No
  separate pending queue is needed, and none is allowed, because the doc is
  the queue. Vector V11.
- Backoff: exponential from 100 ms, capped at ~2.5 s (y-websocket default),
  with jitter recommended for native clients.
- **Fatal closes**: stop reconnecting (provider `disconnect()`) on:
  - `4401`: auth invalid or expired. Clear the session and route to login.
  - `4403`: capability missing. Show a read-only state.
    On a mirror vault every write and edit ticket answers 403 `{"error":"mirror_read_only"}`, and the vault reports `"mirror": true`. Show "Espelho de <home> · somente leitura" and read through a read socket (§2.3) or REST and the feed.
    `4403` with reason `read_only` on a read socket means the client sent a
    doc-changing update. It is **terminal**: no reconnect loop; show the
    note read-only and let the user reload it.
    `4403` with reason `update_refused`: the update holds something no lumi
    client writes, or that could damage the document. Final for this
    connection: do not reconnect with the same update; keep the local
    document and tell the person that this edit was not saved to the server.
    REST answers `422 {"error":"update_refused"}`.
    `4403` with reason `client_id_alias` means the client re-sent the
    server's items under aliased 32-bit client IDs (§15). Also terminal.
  - `4404`: note deleted.
  - `4410` with reason `access_lost` (`docs/SPEC-ENTERPRISE.md` §8.8): the
    note is no longer visible to this user (moved into a restricted folder,
    a folder rule or a group changed). **Terminal.** Drop the doc **and** its
    offline replica, do **not** create a "conflito offline" copy, do not
    offer the text for export, do not reconnect; show "Você não tem mais
    acesso a esta nota." Losing the whole book closes `4403` as before.
    The feed event `notice` `{reason:"book_group_change", vault_id, actor}`
    (`docs/SPEC-ENTERPRISE.md` §4.3) only explains why the user no longer
    administers a book: it changes no access and MUST NOT close a socket or
    drop a replica. The close code and `vault.revoked` do that.
    Clients that predate `4410` do **not** stop (the web's fatal set is
    4401/4403/4404): they reconnect, get `404` and may turn unsent edits
    into a conflict copy. Wave E5 (restricted folders on the server) MUST
    NOT ship before the web and Apple clients handle `4410` and the
    `/changes` `reason` (wave E8 part, SPEC-ENTERPRISE §19).
  - A `404` on a ticket mint or lineage probe, or a `4404`, for a note with
    unsent local edits: before making a "conflito offline" copy the client
    MUST call `GET …/changes` from its cursor. Only an entry newer than the
    last change it saw of that note counts (§12.6.1). With
    `reason: "hidden"` it drops the replica without a copy,
    with `reason: "rekeyed"` it renames the replica to `new_id` (same
    epoch, same history) and reopens it. Only `reason: "deleted"` leads to a
    copy. No such entry, or a `410 resync_required`, never does: the note is
    withheld, or kept as "only on this device" after a restore (§12.6.1).
  - `4404` with reason `rekeyed`: the note got an opaque id because its
    folder became restricted (SPEC-ENTERPRISE §8.7); handle as above.
  - `1008`: policy, the per-user concurrent-socket cap (`LUMI_WS_MAX_USER_CONNECTIONS`, default 32; §1).
  - `4409`: **client-side only**, never sent by the server. The client
    closes its own socket with it when it detects that its replica belongs
    to another CRDT lineage than the server's note (§12). Do not reconnect
    with that replica.

  **Non-fatal:** `1012` with reason `mirror_rebuild` (read sockets on a
  mirror). The mirror rebuilt the note's history after a divergence, under
  the **same** `crdt_epoch`. Drop the doc, rejoin empty with a fresh read
  ticket, and do not treat it as a lineage change (no `4409`, no conflict
  copy).

  `4401` with reason `ticket_stale` means the note's lineage changed
  between minting the ws-ticket and the upgrade: mint a fresh ticket once
  (as for any 4401 on a ticket) and run the §12 check against its
  `crdt_epoch`. A `4404` can also arrive on an open socket: the note was
  deleted.

  Codes 4401, 4403 and 4404 are implemented (§10 S6, wave 1b). Before that the upgrade was
  rejected with HTTP 401/403, which a browser sees as close `1006`. So after
  **2 consecutive attempts that never opened**, the client MUST probe
  `GET /api/users/me`. A 401 or `token_expired` is treated as `4401`. A 200
  means retry with a visible "cannot reach live editing" notice.
- A client that has to drop its doc (memory pressure, app relaunch without
  local persistence) re-joins **empty** (§2). If it persisted its doc locally
  (y-indexeddb, a file), it MAY restore that doc and reconnect. The handshake
  merges both ways. It MUST NOT rebuild the doc from text.
- REST refetch (Apple "pull to refresh") of a note that has a live doc MUST
  merge the server state into the existing doc. Two ways to do that:
  - `Y.applyUpdate(doc, serverStateDiff)` once §10 S11 exposes state.
  - simply rely on the socket.

  It MUST NOT replace the doc with a fresh one and then `setText` (V8).

---

## 6. Origin tagging

| Where | Origin value | Meaning / rule |
|---|---|---|
| client txn | editor binding config (e.g. y-codemirror `YSyncConfig`) or `'lumi:editor'` | Local keystrokes. With `'lumi:op'` (§14.3), the only origins tracked by the `Y.UndoManager`. |
| client txn | `'lumi:init-from-file'` | Explicit legacy-note recovery (§2.2.5). Not undoable by default. |
| client txn | provider instance | Remote updates applied by the provider. Never re-sent (y-websocket filters `origin === provider`). Never undoable. |
| client txn | `'lumi:3way'` | Ops built in a temporary base doc (§7). Never applied to a live editor doc directly. |
| server `originKind` (update log) | `web` (live WS, `wsync.OriginLive`), `tui-diff`/`tui`, `apple-diff`, `fs-watcher`, `snapshot-init`, `vault-copy`, `web-patch`, federation link kinds | Audit, plus echo suppression. The federation relay never sends an update back to the link whose kind matches. `fs-watcher` updates do not schedule a disk mirror, to avoid a loop. Clients SHOULD send a specific `origin` on `/diff`: `tui`, `apple`. |
| client txn | `'lumi:op'` | A typed op planned locally (§14.3). Tracked by the `Y.UndoManager` like `lumi:editor`, so `u` undoes one op as one step. |
| server `originKind` | `op:web`, `op:tui`, `op:apple`, `op:cli`, `ai:<runtime>` and `…:revert` | Ops applied by the `/ops` executor (§14.5). **Derived from the credential, never from the request body.** |
| server `originKind` | `op:recalc` | Sheet cache refresh by the server (SPEC-SHEETS §4.5, SPEC-OPS §10.5). **Server-only: no client or credential can mint it**; a client must not treat it as a collaborator edit (no remote flash) and must not track it in its UndoManager. |

Rules: a client MUST NOT echo an update it received. Awareness state is
ephemeral and MUST NOT be persisted.

---

## 7. Offline and opaque-editor clients (TUI and `$EDITOR`; Apple offline)

### 7.1 Flow

```
1. GET /snapshot            → { text: baseText, vector_clock: baseSV, state: baseState* }
   persist {baseText, baseSV, baseState} next to the edit (e.g. <notesDir>/.lumi/cache/<vault>/<note>.base)
2. write baseText to a temp file, run $EDITOR       (any amount of time, offline OK)
3. editedText = read temp file;  if editedText == baseText → done
4. tmp = new Y.Doc (fresh clientID); Y.applyUpdate(tmp, baseState)
   assert tmp.getText('content').toString() == baseText
5. hunks = diff(baseText, editedText)               (Myers; prefix/suffix acceptable)
   tmp.transact('lumi:3way'): apply hunks right-to-left as ranged delete/insert
6. update = Y.encodeStateAsUpdate(tmp, baseSV)      (only the TUI's new ops)
7. POST /diff { update: base64(update), origin: "tui" }
   → { text: mergedText, vector_clock }            (server merges: concurrent edits survive)
8. write mergedText to the local .md file (frontmatter untouched), drop the .base cache
```

`*` `state` does not exist yet (§10 S11). Until it does, the TUI can rebuild
`baseState` only if it keeps its own replica.

Why the base and not current: the ops have to say "delete *these* items, insert
after *this* item" in terms of the version the user actually saw. Applying
them as a CRDT update leaves concurrent inserts by other users intact. Inserts
inside a range the TUI deleted also survive (V10), and inserts elsewhere keep
their place (V9b). Diffing edited text against *current* text (what
`ApplyDiff` does today) treats everything the user did not see as something
they deleted (V9a).

### 7.2 Clients that cannot run a CRDT locally

The TUI is pure Go today. It MAY delegate steps 4 to 6 to the server by
sending `POST /diff {text: editedText, base_state: base64(baseState) |
base_clock, origin: "tui"}`. The server MUST then do steps 4 to 6 itself
(§10 S1). It MUST NOT fall back to diff-against-current, except when
`base_clock` equals the current state vector, because then nothing
concurrent happened and the two are identical.

**Repeating a request.** This covers requests with `base_state` only. A client
that got no answer, or a `5xx`, does not know whether the edit is in. It MUST
repeat that request unchanged (the same note id, the same `text` and the same
`base_state` bytes, by the same user) before it sends anything newer, and it
takes the next base from the answer. If the note got another id in between (a
re-key), the old request MUST NOT go to the new id, where it would add the
text twice: the client reads the note there and compares. The server
recognises the repeat and adds nothing, also when others edited in between;
what they deleted meanwhile stays deleted. Newer text on the old base is
another edit: what both texts add is then in the note twice. A server update
between the request and its repeat changes nothing, except one that changes
how the server derives an edit; such an update says so in its release notes.
The server gives the inserted items a 32-bit client id made of the note, the
user, `base_state` and `text`. An implementation MUST change the derivation
whenever the same input can give other items.

### 7.3 Direct filesystem writes

The TUI also edits `.md` files directly. The server's fs-watcher picks those
writes up as a prefix/suffix diff against the live text, which is the same
LWW weakness as V9a. A TUI connected to a server SHOULD prefer the §7.1 flow
over raw FS writes for notes that are open elsewhere. The plain FS path stays
for offline-only vaults.

---

## 8. Undo

Use `Y.UndoManager(ytext, { trackedOrigins: new Set([ORIGIN_EDITOR]) })`. It
undoes only this user's edits, as CRDT ops, so it never reverts a peer's
change. Undo history is per session and dropped with the doc.

---

## 9. Test vectors

The vectors live in the shared spec repo **lumi-spec**, at
[`spec/vectors/crdt/`](../spec/vectors/crdt/) (one JSON file per vector, with a
JSON Schema; consumed as the `spec/` submodule in every repo). They were
originally computed with yjs 13.6 by a `wave1/vectors.mjs` script that was
never committed; lumi-spec reconstructs them as data and re-checks every
document-level vector on yjs with `spec/tools/crdt-ref/run.mjs`. Server seed:
`S = "hello world"` via InitFromText. `A` and `B` are forks of S with
clientIDs 1 and 2. "Sync" means a full state exchange. Every client
implementation (yrs, Swift, Go) MUST reproduce these results.

| # | Scenario | Ops | Expected |
|---|---|---|---|
| V1 | Correct join | empty client syncs with S | client `hello world`, server unchanged |
| V2 | **Seeding bug** (old web) | client inserts `hello world` into its empty doc **before** syncing | `hello worldhello world` on both sides (and on disk) |
| V3 | Concurrent inserts, different places | A `insert(5," brave")`, B `insert(11,"!")` | `hello brave world!` |
| V4 | Concurrent inserts, same index | A `insert(5,"A")`, B `insert(5,"B")` | `helloAB world` (lower clientID left; deterministic on all peers) |
| V5 | Delete range vs insert inside it | A `delete(5,6)`, B `insert(8,"X")` | `helloX` (concurrent insert survives the deletion) |
| V6 | **Delete-all/insert-all** vs concurrent insert (old Apple) | A replaces all with `hello brave world`, B `insert(5,"X")` | `Xhello brave world`: B's insert is displaced |
| V6b | Same with prefix/suffix ops | A `insert(5," brave")` (computed), B `insert(5,"X")` | `helloX brave world` |
| V7 | **Delete-all/insert-all** resurrects a concurrent delete | A replaces all with `hello world!`, B `delete(0,6)` | `hello world!`: B's deletion is lost |
| V7b | Same with prefix/suffix ops | A `insert(11,"!")`, B `delete(0,6)` | `world!` |
| V8 | **Fresh-doc refetch + setText** (old Apple) | new empty doc, `insert(0,"hello world!")`, sync with S | `hello world!hello world` |
| V9a | **TUI today** (text diffed vs current) | base S; web inserts `# ` at 0 → server `# hello world`; TUI edited base → `hello brave world`; POST text | `hello brave world`: web's `# ` is lost |
| V9b | **TUI 3-way** (§7) | same, but ops built on a base-state doc and sent as an update | `# hello brave world` |
| V10 | 3-way, concurrent insert inside a TUI deletion | web `insert(8,"X")` → `hello woXrld`; TUI edited base → `hello` | `helloX` |
| V11 | Offline edit + reconnect | client offline `insert(11,"?")`; server meanwhile `insert(0,"> ")`; reconnect | both sides `> hello world?` |
| V12 | Surrogate safety | text `a😀b` → whole-text editor sets `a😁b` (shared high surrogate D83D) | prefix backs off from 2 to 1 so the op replaces the whole pair (`delete(1,2)`, `insert(1,"😁")`); result `a😁b`, length 4; no lone surrogate is ever inserted |
| V13 | Idempotent replay | apply the same update twice | applied once (`xhello world`) |
| V14 | Relative-position cursor | cursor relpos at index 6, remote `insert(0,">> ")` | restored index 9 |
| V15 | User types before Step2 | client in SYNCING; user types | rejected or no-op (editor read-only); nothing is sent before Step2 |
| V16 | Switch note mid-sync | open n1, switch to n2 before Step2 | n1 provider and doc destroyed; n2 doc empty, then n2 text only; n1 server text unchanged |
| V17 | Up-to-date client reconnect | synced client reconnects, no edits | server receives Step2 `[0,0]`, which MUST NOT create a log row (§10 S3) |
| V17-ext | Zero updates on open, render or index | open a note, render it in every view (Reading, Live, Source + preview, hover, Board, Canvas incl. a missing-comma canvas), index it (search, backlinks, outline) | no Yjs update emitted, no server log row, file bytes unchanged |
| V18 | **Writing Tools / system edits** | the OS replaces a whole 200-word paragraph to rewrite one word | lowered to 1 delete + 1 insert of that word only (V18b: two distant words → two trimmed hunks; V18c: a concurrent peer edit elsewhere survives). Any OS-supplied range replacement MUST be diffed to minimal hunks before it reaches Yjs |

The web client has executable versions of V1, V2, the concurrent-join case,
V11, V16 and the legacy-empty case in `src/lib/editor-session.test.ts` and
`src/views/VaultHomeView.test.ts` (branch `fix/wave1-crdt-web`).

---

## 10. Required server changes

**Status (2026-11-22): all implemented, except the rows that say otherwise.**

| Item | State | Where |
|---|---|---|
| S1 3-way `ApplyDiff` with `base_state`; 409 `base_required` / `base_mismatch` / `base_too_old` | done | wave 1b + wave 3 (`base_too_old`) |
| S2 every write through the single live room doc (`wsync.Hub`) | done | wave 1b |
| S3 no-op updates skipped | done | wave 1b |
| S4 lazy init from disk, exactly once; create rolls back on seed failure | done | wave 1b |
| S6 close codes 4401/4403/4404/1011/1008 | done | wave 1b |
| S7 valid y-protocols awareness leave | done | wave 1b |
| S8 y-websocket numbering (Auth=2, QueryAwareness=3) | done | wave 1b |
| S9/S11 `/snapshot` returns `state`; `/diff` success also returns `state` | done | wave 1b + wave 3 |
| S10 Myers multi-hunk text→ops | done | wave 1b |
| WS auth: single-use 30 s ticket (`POST /api/vaults/:vault/notes/:id/ws-ticket`, WS `?ticket=`); `?token=` deprecated | done | wave 3 |
| UTF-16 offsets in yffi (non-ASCII edits landed in the wrong range) | done (bug found during S-work) | wave 1b |
| L1 `crdt_epoch` lineage id per note (migration 0008), on note DTOs, `/changes`, `/snapshot`, `/diff`, ws-ticket (§12.1–12.3) | done | `feat/crdt-epoch` |
| L2 `GET …/state-vector` → `{id, crdt_epoch, state_vector}` (§12.4) | done | `feat/crdt-epoch` |
| L3 ticket bound to the epoch: redeem after a lineage change → `4401 ticket_stale`; ws-ticket pre-warms the room so lazy init settles the epoch first | done | `feat/crdt-epoch` |
| L4 note delete drops the live room: sockets close `4404`, pending mirror discarded, a recreate never reuses the old doc | done | `feat/crdt-epoch` |
| L5 federation propagates the epoch on note creation (optional trailing frame data) | done | `feat/crdt-epoch` |
| L6 clients: epoch-first lineage check, client close `4409`, deferred-Step1 / probe acks (§12.5–12.6) | done (web `feat/web-epoch`, Apple `feat/apple-epoch`) | clients |
| L7 server: `restore_gen` in `hello`, `/changes` and its `410`, a new number after each `lumi-server restored --confirm` (§12.6.1) | not shipped | server |
| L8 clients: a missing note that no newer entry explains is withheld; "only on this device" after a new `restore_gen`, or a head below the cursor on a server without it (§12.6.1) | not shipped: web, Apple, TUI, desktop | clients |
| R1 read tickets (`ws-ticket {"mode":"read"}`, `note.read`), read sockets closed `4403 read_only` on a doc-changing update; mirror divergence rebuild closes readers `1012 mirror_rebuild` (§2.3, §2.4, §5) | done | server `feat/mirror-m2-m3-lockout` |
| C1 empty canvases created as the multi-line `{\n\t"nodes":[],\n\t"edges":[]\n}` (§13.1) | done | server `feat/mirror-m2-m3-lockout` |
| C2 canvas ids without a `/` (§13): opaque for a canvas created in any folder, by import too, the file name only at the root; older ids with a `/` replaced at the server's start | done | server |
| O1 server executor (§14.5): ops of one note planned in sequence and applied in one yrs transaction (`Hub.ApplyPlannedSeq`), broadcast and mirrored like a WS update; origins `op:<session client>` / `…:revert` and the changeset id recorded in `note_yjs_updates`; changesets + revert; `/outline`, `/structure` | done | server `p3/ops-server` (migration 0013) |
| P1 clients: presence in canvas, kanban and projects, the awareness field `at` (§4.5). The server relays it unread | web: from the next version. Apple, desktop: later; until then they ignore it, and their people show no pointer, outline or ghost | clients |
| P2 presence frames never cost a receiver its socket: today one whose queue of 256 frames is full is closed, whatever the frame; an awareness frame could be dropped instead (§4.5) | open | server |
| P3 no echo of awareness (§4.5): clients do not send back what came from the socket; the server sends on only new entries | server: from the next version. Web: from the next version in canvases, boards and projects; plain notes still echo, which the server drops. Apple: sends only its own state already | server + clients |
| P4 awareness limits and reconnecting (§4.5): ids up to 2^53 - 1, clocks below it, valid JSON; clock + 2 after a reconnect | server: the limits from the next version. Web: raises the clock already. Apple: open, it repeats its last clock and adds 1 to a peer's clock unchecked. Desktop (not released): open, it raises the clock by 1 only and refuses a frame with a clock from 2^32 up | server + clients |
| E1 enterprise access (`docs/SPEC-ENTERPRISE.md` §6.7): group, grant, org and ceiling changes re-authorise affected live sockets within 5 s (`4403`), the 2-minute revalidation stays | not started | E1 |
| E5 restricted folders (`docs/SPEC-ENTERPRISE.md` §8): hidden notes `404` at ws-ticket and every REST read; `/changes` and the federation manifest filtered per caller/peer; a note that left the caller's view appears in `deleted`; close `4410 access_lost`; opaque ids inside restricted folders; `crdt_epoch` untouched | not started | E5 |

**Client status (2026-11-25)** for the rules added after wave 3:

| Rule | Web | Apple | TUI |
|---|---|---|---|
| Read sockets (§2.3–2.4): read ticket, join empty, never send, `4403 read_only` terminal, `1012 mirror_rebuild` rejoin | done | done | n/a (REST only) |
| Canvas multi-hunk commits (§13.1) | done | done | n/a (canvas is read-only in the TUI; Source edits go through the server's 3-way `/diff`, which is Myers multi-hunk) |
| Canvas missing-comma tolerant read (§13.1) | done | done | done (`canvas.HealMissingCommas`, tried only when strict parse fails; `a name.canvas` creates the multi-line empty canvas) |
| `4410 access_lost` and the `vault.updated{fields:["folders"]}` resync (SPEC-ENTERPRISE §8.8): drop doc and replica, no conflict copy, no export | not started (E8) | not started (E8) | not started (E8): drop the 3-way base, refuse to push, remove the local file on next sync |

The original requirement text follows.


- **S1. `ApplyDiff` must honour the base (3-way).** Accept `base_state`, the
  opaque full update from `/snapshot`. Load a temporary doc from it. Diff
  `baseText → text` (Myers, UTF-16 offsets) and apply the hunks there.
  Encode `state_diff_v1(baseSV)` and apply that update to the live doc
  through the S2 path. A state vector alone (`base_clock`) is not enough to
  rebuild the base text after GC. Use `base_clock` only to detect "no
  concurrent change" (sv equal → the plain diff is safe). If neither
  `base_state` is present nor sv-equal holds, reply
  `409 {error:"base_required"}` instead of overwriting.
- **S2. REST writes must go through the live Room.** `ApplyDiff`,
  `ApplyUpdate` and `Update(body)` → `applyBodyToCRDT` load a **cold** doc
  from Postgres even when a Room is active. Three things go wrong:
  - live clients never receive the change.
  - the Room's in-memory doc diverges from the log until it is evicted.
  - the Room's debounced mirror later overwrites the file with the stale
    room text.

  Mirror the fs-watcher pattern: `if room := hub.RoomIfActive(...)` then
  apply to `room.Doc()` and `room.ApplyAndBroadcast…`, otherwise cold path.
- **S3. Drop no-op updates.** y-websocket answers the server's Step1 with
  Step2, and from an up-to-date or empty client that is `[0,0]`. Every
  connect currently appends a log row, fires the federation hook and
  schedules a disk mirror. Compare the state vector (and delete set) before
  and after `ApplyUpdate`, and skip persistence, broadcast and mirror when
  nothing changed.
- **S4. Lazy server-side init.** When `Registry.LoadDoc` finds no snapshot
  and no updates for an existing note, run `InitFromText(body-from-disk)`
  under a per-note singleflight lock and persist it. This removes the
  legacy-empty branch of §2.2.5. Also, `Create` currently ignores
  `InitFromText` errors (`_ =`). Surface them or retry.
- **S5. Single seeder invariant.** Exactly one site may call `InitFromText`
  for a given note. Federation already ships the state from home, which is
  correct. Document that replicas MUST NOT seed from their own disk copy, or
  every replica adds its own duplicate body.
- **S6. Auth close codes.** Upgrade failures are HTTP 401/403 today, so
  browsers see an opaque 1006. Prefer to complete the upgrade and close with
  `4401` (token invalid/expired), `4403` (`note.edit` missing) or `4404`
  (unknown note). Keep `1008` for the concurrency cap. Also re-validate the
  session periodically on long-lived sockets: a revoked token keeps its socket
  today.
- **S7. Presence "left" frame is malformed.** `broadcastPresenceLeave` sends a
  JSON object inside an Awareness frame. y-protocols clients decode that
  payload as a lib0 awareness update, so it throws or corrupts awareness.
  Fix it in one of two ways:
  - emit a proper awareness update (`clientID → null` state, clock + 1),
    learning the numeric awareness clientID from the subscriber's own frames.
  - move presence to a separate message type.
- **S8. Message-type numbering.** Align with y-protocols / y-websocket:
  `2`=Auth, `3`=QueryAwareness. The server's `3`/`4` mean a client
  query-awareness frame is misparsed as Auth. That is harmless only because
  both are dropped.
- **S9. `GET /snapshot` should return `state`.** This is the base64 full
  update (`EncodeStateAsUpdate`). Opaque clients need it for §7, and
  REST-only Apple refetch needs it to merge instead of replacing.
- **S10. `ApplyTextDiff` is prefix/suffix only.** It is fine for fs-watcher
  input. For S1, add a Myers-based multi-hunk variant so concurrent edits
  between two distant changes are not displaced.

---

## 11. Client follow-ups

**Web** (done on `fix/wave1-crdt-web`):
- no seeding, sync-gated editor, single-note session.
- CodeMirror initial doc = ytext.
- the Cmd+S `/diff` text push is removed (LWW).
- auth-aware reconnect stop.

**Apple:**
- Keep one `LumiCRDT` doc per open note for the whole session and persist it
  per note if offline editing is wanted.
- Replace `setText` (delete-all + insert-all) with the §3.2 diff, Myers
  preferred, against the current Y.Text inside one transaction.
- Refetch merges into the existing doc and never creates a fresh one (V8).
- Join empty (§2): wait for Step2 before enabling the editor.
- Restore the selection through relative positions (§4.3).
- Use origin `apple`.

**TUI:**
- Implement §7.1 with the base persisted in `.lumi/cache`, and send
  `update`. If no Go CRDT is available, use §7.2 once S1 ships.
- Stop POSTing bare `text` with an empty `base_clock`.
- Keep FS-direct writes only for offline vaults.

---

## 12. CRDT lineage (`crdt_epoch`) and offline replicas

Web and Apple persist a per-note replica (a Y.Doc plus metadata) so the user
can edit offline, and merge it on the next connection (§5). That is only
correct if the replica descends from the **same CRDT history** ("lineage")
as the server's current note. A replica of a history that has ended must
never be merged: its items would land in the new doc as a second copy of the
text (vector V2/V8), or resurrect deleted content.

### 12.1 What `crdt_epoch` is

`crdt_epoch` is an opaque string per `(vault, note id)`, stored in
`notes.crdt_epoch` (migration 0008). Today it is 32 lowercase hex chars
(128 random bits). Clients MUST treat it as opaque and compare it only for
string equality.

It changes exactly when a **new** CRDT history starts for the note id:

| Event | Epoch |
|---|---|
| Note create (`POST /notes`): row inserted with a fresh epoch, the seed reuses it | new |
| Delete + recreate under the same id (new row) | new |
| Lazy init: a note with no CRDT state is seeded from its file on first load (§10 S4) | new (vault seq bumped, so `/changes` delivers it) |
| Vault copy: each copied note is seeded from text in the new vault | new |
| Federation: a peer creating the row for an announced note | adopts the sender's epoch (§12.7) |
| Live edits, `/diff`, `PATCH` body, raw updates | unchanged |
| FS-watcher diff merge of an external edit | unchanged |
| Update-log compaction into the snapshot | unchanged |
| Rename / move | unchanged |

A seed is atomic and exactly-once. It replaces the snapshot, drops every
update-log row and stamps the epoch in one transaction. If state already
exists for the note, the seed does nothing: the epoch always names the doc
the server actually holds.

Deleting a note also drops its in-memory room. Open sockets close with
`4404`, a pending debounced mirror is discarded, and a recreated note never
inherits the old doc.

Existing rows were backfilled with fresh epochs. A replica persisted before
0008 has no epoch, so it goes through the fallback in §12.5 once and then
adopts the server's value.

### 12.2 Where clients get it

| Source | Field |
|---|---|
| `GET /api/vaults/:vault/notes` (items), `GET …/notes/:id`, `POST …/notes`, `PATCH …/notes/:id` | `crdt_epoch` |
| `GET /api/vaults/:vault/changes` → `notes[]` | `crdt_epoch`. Rows untouched since 0008 keep their old `change_seq`, so an incremental pull does not re-deliver them. Use the other sources. |
| `GET /api/vaults/:vault/changes` → `deleted[]` (not in the server yet) | `crdt_epoch` of the history that ended, on entries that carry a `reason`. Absent when the tombstone has none. |
| `GET …/notes/:id/snapshot` | `crdt_epoch` (describes `state` / `vector_clock`) |
| `POST …/notes/:id/diff` (success) | `crdt_epoch` |
| `POST …/notes/:id/ws-ticket` → 201 | `{ticket, expires_at, crdt_epoch, mode}` (§2.4) |
| `GET …/notes/:id/state-vector` | `{id, crdt_epoch, state_vector}` (§12.4) |

Servers predating 0008 omit the field everywhere. Clients MUST decode it as
optional.

### 12.3 Consistency guarantees

- `/snapshot`, `/state-vector` and `/diff` read the epoch together with the
  doc. The server reads it before and after the doc view and retries if a
  new history started in between (for example the read itself triggering
  lazy init). The epoch returned always describes the returned state. If it
  keeps changing, the server answers `409`. Retry.
- `ws-ticket` loads the note's room before answering, so lazy init happens
  at mint time, not at join. The ticket is bound to the epoch it reported.
  If the lineage changes before the upgrade (delete+recreate), the redeem
  is refused with `4401 ticket_stale`. A client that joins with a ticket
  therefore joins exactly the history whose epoch the ticket response
  carried.

### 12.4 `GET /api/vaults/:vault/notes/:id/state-vector`

- Auth: `note.read`, the same as `/snapshot`.
- `200 {"id": "...", "crdt_epoch": "...", "state_vector": "<base64>"}`.
  `state_vector` is the lib0-v1 state vector, encoded the same way as
  `/snapshot` `vector_clock`. It carries no text and no full state, so it
  is a small fraction of `/snapshot`'s cost. `Cache-Control: no-store`.
- `404 {"error":"not_found"}`: the note does not exist. `503
  crdt_unavailable`: the server runs without libyrs.
- Older servers do not have the route. Fiber answers 404 with a non-JSON
  body. Clients treat a 404/405/501 from this route as "unsupported" until
  proven otherwise, and fall back to `/snapshot`. If `/snapshot` 404s as
  well, the note is gone.

Use it to confirm that the server absorbed a replica's updates (the
server's state vector covers the replica's local clocks) and that the
lineage still matches. It does not replace `/snapshot` where the text is
needed.

### 12.5 Lineage check (normative for clients)

Every persisted replica records the `crdt_epoch` it was synced under, next
to its other metadata. Before the replica's state reaches the server (any
Step1/Step2/update or REST write), the client compares that epoch with the
server's current epoch. Sources, in order of preference: the ws-ticket
response for the connection being opened, then `GET …/notes/:id`, then
`/state-vector`.

| Replica epoch | Server epoch | Verdict |
|---|---|---|
| `E` | `E` | Same lineage. Merge. No other check is needed, and equality wins over any created_at mismatch. |
| `E1` | `E2` | **Lineage changed.** Never merge. Find out what became of the replica's note (below), then drop the replica and start empty (§2). Its text becomes a conflict copy only when that allows it. If the socket is already open, close it with client code `4409`. |
| absent on either side | — | Fall back to the pre-epoch heuristic: `notes.created_at` (1 s resolution) **and** state-vector coverage (the server's sv must cover every clock the replica already had acknowledged). If it passes, **adopt** the server's epoch and persist it. If it fails, treat it as lineage changed. |

The check runs on **every** (re)connect, not only on cold start. A
long-lived in-memory session that reconnects after the note was recreated
offline is caught by the ticket's epoch.

A snapshot or REST refetch whose `crdt_epoch` differs from the session's
MUST NOT be merged into the session's doc (§5, "refetch merges").

**What became of the replica's note** (not shipped). An id can be given to
another note, so a listed id does not prove that the person may still read the
replica's text: the old note may have moved into a restricted folder first.
When the epochs differ, the client MUST read the entries of `/changes`
`deleted` for that id, to the end, before it shows, copies or sends any of the
text. Then:

1. the newest entry whose `crdt_epoch` is the replica's decides, whatever its
   `seq`;
2. without one, the **first** entry whose `seq` is higher than the last
   `change_seq` the client saw of the replica's note decides. When it kept no
   such number, all entries of the id count. **One exception:** when the first
   is `deleted` and a later one is `hidden`, `rekeyed` or of an unknown
   `reason`, the text is withheld. Without epochs, both can be about the same
   note: a server takes back a deletion that home refused, with the same
   history, and home may then take the note out of reach; and a peer with an
   older protocol is told a hide as a delete.

| It says | The replica's text |
|---|---|
| `hidden`, or an unknown `reason` | Dropped, unsent edits included. No copy, no offer to export (SPEC-ENTERPRISE §8.8). |
| `rekeyed` | The replica moves to `new_id`, where this check runs again. |
| `deleted` | A conflict copy of unsent edits. |
| `deleted`, then something else, without epochs (the exception of 2) | Withheld (§12.6.1): no copy, nothing sent. It is counted, and the person may discard it. |
| No entry, and nothing in the list below holds | The note is the same and only its history is new: a conflict copy. |
| No entry, and something in the list below holds | Withheld (§12.6.1), apart from the note that has the id now, which opens empty. |

No entry proves nothing, and the text is withheld, when one of these holds:

- `/changes` was not read whole from that number: a network error, no number
  kept, or entries that were pruned. After a `410`, or a page with a `floor`,
  it is whole only when that number is not below the `floor` and the rest was
  read from there. A `410` **without** a `floor` never counts as whole: the
  client cannot know what was pruned;
- the note was missing or withheld at any time since that number, also when it
  was listed again later. The client keeps that mark with the replica until
  the server lists the note with the replica's own `crdt_epoch`;
- the id is opaque or a canvas id. The entry of such an id goes only to callers
  who can see its `old_path` (SPEC-ENTERPRISE §8.8), so the server may have
  left it out, and a client that was offline never saw the note missing.

A text kept apart from the replica, such as a draft or an earlier copy, that has
no `crdt_epoch` of its own never becomes a visible copy while the id is listed:
nothing says which of the notes with that id it came from. When rule 2 gives
`hidden` it is dropped; in every other case it is withheld.

A catch-up that gives both an entry and a listing of one id applies the entry
to the replica first, also when both are on one page and the listing has the
higher number. Only a listing with the replica's own `crdt_epoch` cancels an
older entry: the note was given back.

The last `change_seq` seen belongs to the replica's history, not to the id. A
listing with another `crdt_epoch` MUST NOT raise it: the entry would then look
older than what the client saw.

### 12.6 Acknowledging offline edits

A replica stays "pending" (unsent edits) until the client has **proof**
that the server persisted its updates. Receiving a SyncStep2 is not proof:
the server can send its Step2 before it has applied the client's Step2.
The two shipped clients prove it in different ways. Both are valid.

- **Deferred Step1 + probe (Apple).** On join the client sends nothing
  until the server's SyncStep1 arrives (it is always the first frame).
  That frame is checked against the lineage guard (§12.5; for the
  fallback, the server's sv must dominate the acknowledged sv). Only
  then does the client send its Step2 (the offline diff) followed by its
  **own Step1 as a probe**. After later live edits it sends another
  Step1 probe (debounced ~300 ms). The server processes one socket's frames
  in order and persists each update before reading the next frame. So the
  Step2 that answers a probe proves that every update sent before that
  probe is durable. The client then marks the edits up to that point as
  acknowledged and merges the reply's sv into its known server sv.
- **REST state-vector probe (web).** y-websocket sends Step1 on its own,
  so the web client does not gate the handshake. It runs the lineage
  check over REST before connecting (`/snapshot` + note metadata, because
  it needs the server text for a conflict copy). After `sync(true)`, and
  ~1.5 s after the last live edit, it calls `GET …/state-vector`
  (falling back to `/snapshot` on old servers) and acknowledges the
  edits only if the epoch matches and the returned sv covers the
  replica's clocks.

Either way, a replica is deleted from local storage only after an
acknowledgement, never on send. After a restore of the server an earlier
acknowledgement no longer counts (§12.6.1).

### 12.6.1 A server restored from a backup (`restore_gen`), and notes that are missing

Status: not shipped, in the server or in any client (§10, L7 and L8).

A restore takes the server back in time: notes, edits and deletions made
after the backup are gone from it, while devices still have them. `hello`,
`GET …/changes` and its `410 resync_required` then carry `restore_gen`, an
opaque integer that is different after each restore. The field is absent on
a server that was never restored.

**What explains a missing note.** A replica's note is *missing* when the
server does not list it, or answers `404` or `4404` for it. An entry of
`/changes` `deleted` explains that only when its `seq` is higher than the
last `change_seq` the client saw of that note; when the client did not keep
one, higher than its cursor for the book. An older entry speaks of an
earlier note with the same id. A note that is listed is not missing,
whatever `deleted` says, unless it is listed with another `crdt_epoch` than the
replica's: then another note has the id, and §12.5 decides. Close code `4410` and `4404` with reason `rekeyed`,
`vault.revoked` and `session.ended` need no entry and act as always.

**What proves that the server went back.** One of two things:

- a new `restore_gen`, for all books of the account;
- on a server that sends no `restore_gen`, a book `head` (in `hello` or
  `/changes`) **below the client's own cursor** for that book, for that book
  only. A head never goes down otherwise. The proof is lost once the head has
  passed the cursor again.

**Without either proof**, a missing note that nothing explains is
**withheld**: its replica stays on the device, unsent edits included, but
the client MUST NOT show, open, search, copy, export or send it. It counts
withheld notes, without titles. The note is given back when the server lists
it again (the lineage check of §12.5 comes first), and an entry that
explains it is applied when it comes. The client never erases it by itself;
the person MAY, after a question that names the account and the number of
notes. A `404` alone, a `410` or a network error explains nothing.

**With a proof, and only then**, a missing note that nothing explains can
stay readable. A client keeps, per account, the last `restore_gen`
it finished handling (absent counts as a value). When the server's differs
from it, in either direction, or when the client has replicas from before it
knew this field and the server sends one, that is a new `restore_gen`. On a
proof the client MUST, before it applies any other result of that connection:

1. Treat every replica of the account as **pending**: an earlier
   acknowledgement (§12.6) proves nothing any more. On the next join with an
   equal `crdt_epoch` the normal handshake gives the server back what it
   lost. The lineage check (§12.5) is unchanged.
2. List each book again from zero, in a mode where **absence is not
   deletion**. A replica whose note is missing and not explained stays,
   readable, marked "only on this device" ("Só neste aparelho"). The same
   holds for a whole book that is missing from `hello`. A note that was
   already withheld stays withheld.
3. Offer to send such a note again, as a **new** note through the normal
   create route. It MUST NOT do so by itself: the note may have been erased
   on purpose, and the operator repeats those erasures.
4. Store the new `restore_gen` only when all books are done; an interrupted
   run starts again.

When the proof is a lower head, the same four steps apply to that book alone,
with three differences:

- A missing note stays readable, and is offered, only when the last
  `change_seq` the client saw of it is **above the server's head**: the server
  cannot know that change. Any other missing note, also one with no change
  kept, is withheld: the server was already past it, so it may be hidden.
- In step 4 the client stores the head that gave the proof as its cursor, in
  place of the higher one.
- From then on it counts that head as the last change seen of every note
  whose own was higher. Otherwise a later `hidden` or `deleted` entry, with a
  number from the lower count, would explain nothing.

The mark stays with the note after step 4: a later list without it does not
withhold it. An explanation still wins at any time, and a note that goes
missing after step 4 is withheld as above. Clients MUST NOT tell the user
that a kept note exists on the server or was hidden: they cannot know.

Accepted: a book the person was removed from after the backup looks the same
as a lost one, and so does a note hidden after it. The device keeps them
readable until the server says `vault.revoked` or explains the note.

Files in a folder on disk (a TUI working tree, a mirrored folder) are the
person's and stay readable in every case. While their note is missing and
not explained, the client does not sync them, send them as new or make a copy.

### 12.7 Federation

A follower's doc for a note is the same history as its home's doc: the
state arrives over the relay and is never seeded locally (§10 S5). The
epoch is therefore **propagated**. Manifest and announce frames carry the
sender's epochs as optional trailing data (peers predating epochs ignore
trailing bytes; a peer that omits them gets a locally generated epoch). The
peer that creates the row adopts the sender's epoch.

An **existing** row keeps its own epoch. Federation reconciles content by
CRDT state, not by epoch, and a client is bound to one server, so it only
ever compares epochs from that server.

Known gap: a note deleted and recreated on one side while the link is down
can still be CRDT-merged with the other side's old history on reconnect
(this predates epochs). The epochs on the two servers then differ, so
clients of either side refuse to merge their old replicas into it. That is
the conservative outcome.

**Open limit: two notes under one id.** Today, when two servers link a book
and each holds a different note, with its own history, under the same id, the
two are joined and each text ends up in the other. A stored verdict per link
and note is planned with migration `0035` (`docs/SPEC-ENTERPRISE.md` §17).

Tombstones record the epoch they ended. On reconnect, home refuses to recreate a note it deleted in the same history and sends a delete back instead. A follower sends the deletes it made offline instead of recreating the notes.

**Filtered manifests (`docs/SPEC-ENTERPRISE.md` §8.5, §14.5).** Home's
manifest, announces and updates on a link carry only notes that some subject
of that peer may read; a note that moves into a restricted folder is sent as
a delete on links that lose it, and moves out as an announce. The follower
applies the folder rules from the signed control state to its own users, so
its `/changes`, tickets and lists follow the same rules as home's. A note
whose id changed because it entered a restricted folder (opaque ids, §8.7)
keeps its CRDT history and `crdt_epoch`; clients key replicas by id, so it is
a new note to them and the old id is a deletion.

## 13. Canvas notes and the note id rule

Books may hold JSON Canvas 1.0 files (`.canvas`) next to markdown (SPEC-PARTE2 §6).

- **Kind.** A note's kind is derived from its path: `.canvas` → `"canvas"`, otherwise `"markdown"`. Every note DTO (list, get, create, PATCH), every `/changes` entry and `/content` carry `"kind"`. Create a canvas with `POST /api/vaults/:vault/notes {"title","kind":"canvas","body"?}`; an empty body becomes the multi-line empty canvas of §13.1.
- **Id rule.** Markdown: id = slug of the title (`[a-z0-9-]`, `-2`, `-3`… on collision), path `<id>.md`. Canvas: id = `<slug>.canvas`, path the same. Slugs never contain a dot, so the id spaces are disjoint: `a.md` and `a.canvas` are the notes `a` and `a.canvas`. A move changes only the path, except into a restricted folder, where the note gets a new id (**Opaque ids** below). A create also skips a slug whose path is already taken.
- **Id and path are independent.** The op `note.create` (SPEC.md, "Creating a note in a folder") writes the note at the path it is given and takes the id from the slug of the **file name**, with its own `-2`, `-3`… (a canvas: **Canvas ids** below): `Docs/A b/Plano.md` may be the note `plano` or `plano-2`. Even at creation the path is not always `<id>.md`: a client MUST NOT derive one from the other.
- **Opaque ids** (`docs/SPEC-ENTERPRISE.md` §8.7). A note in a restricted folder has the id `n` + 26 characters. For a canvas the opaque id has its extension, `n….canvas`. A canvas created in or imported into **any** folder, restricted or not, has one, and one moved into a restricted folder gets one: its id **changes on such a move**, as a note's does. A move into an open folder keeps the id. The old id ends in `/changes` (`rekeyed` with `new_id`, or `hidden`), the CRDT history and `crdt_epoch` stay, and clients follow `new_id`. A canvas that a new rule covers keeps its id.
- **Canvas ids** never have a `/`: no route accepts a note id with one.
  - Only a canvas created at the root may have its file name as id, and only its exact file name: `mapa.canvas` is the note `mapa.canvas` when that id is free and not retired. `POST …/notes` picks a file name of that form itself.
  - Every other new canvas, by `/ops` or import, has an opaque id: in any folder (`sub/mapa.canvas`), with a name that is not in the form of an id (`Meu quadro.canvas`, `Mapa.canvas`), or whose name is taken.
  - Why: a canvas file names no id, so a client that keeps local files takes the path for it. If `sub/mapa.canvas` had the id `mapa.canvas`, a new `mapa.canvas` at the root of a local copy would be sent as an edit of it.
  - Earlier servers gave a canvas imported into a folder its path as id, which could be listed but not opened. Each one gets a new, opaque id when that server starts, in an open folder too (a name could be the id another server of the book gives to a canvas of its own); its text, history and `crdt_epoch` stay, and `/changes` tells who can read it (`rekeyed` with `new_id`).
  - A client MUST NOT derive the path or the folder rules from the id: the path is the DTO's `path`. The server judges folder rules (`docs/SPEC-ENTERPRISE.md` §8) on the stored path, never on the id.
- **No frontmatter.** The file is the raw JSON, and the CRDT `Y.Text` `content` holds that same JSON. `/content` returns `frontmatter: {}` and the JSON as `body`. The debounced mirror writes the text verbatim; the FS watcher diff-merges external edits of the file the same way as markdown.
- **Validation.** JSON validity is checked only on create. Live edits, `/diff`, `/update` and PATCH body are not checked, because a client may be mid-edit; renderers MUST tolerate invalid JSON (keep the last good parse). Every note body must be valid UTF-8 and at most 4 MiB; the FS watcher skips files that are not.
- **Title and moves.** A canvas title is its file name without `.canvas`. PATCH `title`/`tags` on a canvas is 400; rename by moving (`PATCH {"path":"dir/New name.canvas"}`). A move may not change the kind (`.md` ↔ `.canvas` is 400), including federation moves.
- **Edits.** §3 applies, with the stricter rule of §13.1 for canvases; never delete-all + insert-all.

### 13.1 JSON in text (canvas): commits and tolerant reads

A canvas is JSON held in a `Y.Text`. Concurrent edits merge as text, so the
merged result is valid JSON only if each replica touches as little as
possible. Normative for every client that edits a canvas (or any other
JSON-in-text note):

- **Multi-hunk line diffs.** A commit (re-serialising the canvas model after
  a move, edit, add or delete) MUST be applied as a line diff (Myers) from
  the current text to the new text, with **each hunk trimmed to its own
  common prefix/suffix**, all hunks in one transaction. A client MUST NOT
  write one prefix/suffix span across the whole document: moving two distant
  nodes would delete and re-insert every node between them, and a peer's
  concurrent edit of one of those survives as an orphan fragment next to the
  re-inserted copy.
- **Empty layout.** Empty canvases are created multi-line, one array per
  line (server and clients alike):

  ```
  {
  	"nodes":[],
  	"edges":[]
  }
  ```

  i.e. the string `"{\n\t\"nodes\":[],\n\t\"edges\":[]\n}"` (tabs, no
  trailing newline), so two first cards land as separate whole lines rather than interleaving
  inside `[]`. (The pre-2026-11-25 single-line `{"nodes":[],"edges":[]}\n`
  is still read.)
- **The one tolerated corruption.** Two replicas adding the first element
  to the same array at the same time merge with **no comma** between the
  two objects. Readers MUST accept exactly that case: `}` whitespace `{`
  between two elements of an array, outside strings, read as two elements.
  Nothing broader is accepted (no top-level concatenation, no other missing
  punctuation); anything else is invalid JSON and gets the "JSON inválido"
  banner with the last good parse kept.
- **Never auto-write the comma.** Reading MUST NOT write the healed text
  back: two replicas healing concurrently would merge into `,,`. The next
  ordinary local commit re-serialises valid JSON (commas only between
  elements) through the multi-hunk diff, which heals the text.

---

## 14. Operations (typed ops over the CRDT)

Normative summary of `docs/SPEC-OPS.md` (`lumi-ops/1`). That spec and the
`lumi-spec` vectors are authoritative for details.

### 14.1 Planner contract

- Every structured mutation (board, task, canvas, outline, sprint) is a
  registry op planned by a pure function
  `plan(text, args, ctx) → {edits, inverse, result, meta?}`.
- `edits` are UTF-16 offsets into the **current** text, ascending,
  disjoint, touching edits fused, each replacement trimmed to its own
  common prefix/suffix without splitting a surrogate pair. This is §3 made
  precise: an op never deletes and re-inserts bytes it does not own.
- `inverse` restores the text exactly without CRDT undo state (rooms are
  evicted and yrs GC drops deleted content); changesets store it.
- Planners are deterministic: the date and the id seed come from `ctx`.

### 14.2 Addressing

- Cards: `{lane, h, i}` with `h` = FNV-1a 32-bit hex of the card lines
  without the final EOL (UTF-8 bytes), `i` an index hint; or `{id}` for a
  `^block-id`. Tasks and list items: `{h, n}` (whole-line hash plus
  occurrence) or `{id}`. Canvas nodes and edges: their `id`.
- An address that does not resolve uniquely fails with `409
  stale_address` or `409 ambiguous` plus a fresh read. Nothing is guessed
  and nothing is partially applied.
- Live clients acting on what the user sees (keys, mouse) address by live
  offsets; content addresses exist for asynchronous callers.

### 14.3 Live clients

A live client plans locally against `ytext.toString()` and applies the
edits right-to-left in **one** `ydoc.transact(…, 'lumi:op')` (0 RTT, works
offline, one undo step). It MUST NOT route a structured edit through
`/diff` or a whole-text replace.

### 14.4 Headless callers

CLI, MCP, AI runtimes, Siri and the reader's task toggle (no live doc)
MUST use `POST /api/vaults/:vault/ops` for structured edits, not `/diff`:
the 3-way merge of a card move against a concurrently edited card leaves
fragments, and `/diff` has no stale detection, no op audit and no
idempotency. Sealed books get `409 sealed_client_only` and are planned on
the client; local-only books are planned in-process and written with
flock + atomic rename.

### 14.5 Server executor

- Under the room op lock the server reads the text, plans every op of one
  note and applies all their edits in **one yrs transaction**
  (`Doc.ApplyEdits`, UTF-16 boundary). It then persists, broadcasts and
  mirrors like a WS update, so live peers see an ordinary remote update.
- Cross-note ops are ordered insert-before-delete under one idempotency
  key; a partial failure is `207`.
- The origin is derived from the credential (`op:web|tui|apple|cli`,
  `ai:<runtime>`, `…:revert`) and recorded with the changeset id in
  `note_yjs_updates`. It is never accepted from a body. `ai:*` updates are
  never in any client's tracked origins.

### 14.6 Frontmatter

Frontmatter stays outside the CRDT. Ops that change it return a `meta`
patch applied through PATCH meta (allow-listed keys, per-key
last-writer-wins, carried in federation `noteMeta2`). Whole-file planners
(local books, TUI) lower the same patch into edits of the YAML block.

### 14.7 Concurrency and conformance

- Two ops planned on one base and merged by Yjs MUST give the text in
  the vectors' `merged` (clientID 1 for A, 2 for B; two inserts at one gap
  integrate A first). Canvases may merge into the one tolerated missing
  comma of §13.1, never anything else.
- Every implementation (Go server + TUI, TS web, Swift Apple) MUST pass
  `lumi-spec/ops/vectors/*.json` in CI: expected edits **and** inverse,
  ≥ 10 concurrency pairs and ≥ 5 non-BMP cases.

## 15. Client IDs

**Rule:** every replica authors CRDT items only under client IDs in
`1..2^32-1`. Yjs already does (random uint32). The server sets the yrs
client ID explicitly (`crdt.NewDoc`), because yrs >= 0.19 defaults to a
53-bit ID.

**Why.** The Apple client's CRDT is yswift 0.2.1, which embeds yrs 0.18.2.
yrs 0.18 decodes a struct's client ID as a u32 lib0 varint with a wrapping
shift (`num |= (b & 0x7f).wrapping_shl(7*i)`), so an ID `k >= 2^32` is stored
as `alias32(k)`, while it decodes a state vector's clients as u64. Every note
whose items the server authored (create, `/ops`, lazy init, fs-watcher
merges, TUI `/diff`) therefore reached the Mac under aliased IDs, and the
next time the Mac answered a SyncStep1 (any reconnect or reopen of an edit
session) its SyncStep2, a diff against the server's real state vector,
carried the **whole text again** under the aliases. The server merged it as
a second copy. Five of seven notes of the "Exemplos" book duplicated this
way on 2026-12-02, plus `test.canvas` in the `test` book; the aliased client
IDs equal `alias32` of the server's IDs exactly
(`851754565545425 → 2421403641`, and so on).

**Server guard.** Before applying a peer update (WS, REST `update`,
federation), the server refuses it when it authors items under, or
references, `alias32(k)` for a client `k >= 2^32` of the document, unless
`alias32(k)` is already a client there (a note duplicated before the guard).
WS closes `4403 client_id_alias`, REST answers `422 {"error":"client_id_alias"}`.
Persisted state is never checked on replay.

**Apple.** `LumiCRDT` learns the server's large IDs from incoming updates and
state vectors and translates at the boundary: outgoing updates and state
vectors name the real IDs, and a peer state vector is aliased before yrs 0.18
computes a diff from it (`ClientIDMap`). The lineage check reads
acknowledgements stored by older builds under the aliases as the real IDs.
yrs 0.18 cannot keep `k` and `alias32(k)` apart, so a note that already holds
both (a duplicated note) is only repaired by starting a new history (new
`crdt_epoch`, §12).

**Conformance:** `lumi-spec/vectors/crdt/clientid.cases.json` (alias pairs
from the incident, and a SyncStep2 recorded from ywasm 0.18.2 that the server
must refuse). Server: `internal/crdt/clientid_test.go`,
`internal/wsync/clientalias_test.go`. Apple: `LumiCRDTClientIDTests.swift`.

### 15.2 Pending state in yrs 0.18 (Apple)

yrs 0.18.2 mishandles updates that arrive before what they depend on.
A delete range `[clock, end)` that straddles the local state is
stashed as `(clock, end - state)` instead of `(state, end - state)`
(`TransactionMut::apply_delete`). When the missing items arrive, yrs
deletes the wrong clocks: the replica diverges. A shifted range can also
end inside a surrogate pair and split it (§15.3). That leaves a block
whose length no longer matches its content (the state then encodes an
empty string), and later edits can panic. Separately, `apply_update`
drops the stashed pending structs whenever a later update integrates
completely. The vendored yrs 0.26 on the server has the same
`apply_delete` line.

**Apple rule.** yrs never holds anything pending. `LumiCRDT.applyRemote`
decodes each update into its own gate (`RemoteUpdateGate`), then hands
yrs, round by round, one update made of:

- for each client, the chain of structs whose origins are integrated,
  starting at the local state;
- the delete ranges below the state those structs reach.

Everything else waits in the gate, like Yjs' pending stores, and is
retried on the next update. The gate lives in memory and is bounded
(4 MiB). Losing it is safe: the server's next SyncStep2 resends the
missing structs with its full delete set. Updates the gate does not
model are applied as before: nested types, embeds, or a root other than
`content`.

**Server rule.** The server links yrs 0.26 built with lumi's patches
(`server/patches/yrs`, applied to a copy of the submodule by
`scripts/yrs-patched-src.sh` in `make libyrs` and the Dockerfile; the
submodule stays a clean upstream checkout):

- `0001`: `apply_delete` stashes `[state, end)`, as Yjs does.
- `0003`: the state the server encodes (snapshots, SyncStep2, federation)
  carries the pending structs and delete ranges, like Yjs'
  `encodeStateAsUpdate`. Without it, compacting the update log into a
  snapshot while an update waited for its dependencies lost that update.

yrs 0.26 already keeps stashed structs across a fully integrated update.
`ApplyUpdateChanged` also counts a change to the pending delete ranges as
a change, so a delete-only update that only grows the stash is persisted.

### 15.3 Surrogate pairs

Yjs indexes text in UTF-16 units, so an edit can cut between the two
halves of a surrogate pair (an emoji). Yjs splits its own item and turns
both halves into U+FFFD (`ContentString.splice`, yjs#248). The update it
sends still names the cut: a delete set covering one half, or an origin
or right origin between the halves. yrs cannot split a pair: `split_str`
maps the UTF-16 offset past the pair. yrs 0.18 then panics in
`TransactionMut::commit`, and across uniffi that aborts the Mac app.
yrs 0.26 has the same `split_str`.

**Sources.** Lumi's own planners and diffs never cut a pair
(`text-diff.ts`, `ops/edits.ts`, the Swift `TextDiff`, composed-character
editing). CodeMirror's DOM-change diff (`findDiff` in `@codemirror/view`)
does not align to pairs: replacing 😀 with 😁 through the emoji picker or
an IME keeps the shared high half and arrives as "replace the low half".
y-codemirror.next forwards that verbatim.

**Web rule.** Local edits never reach Yjs as a lone half.
`pairSafeEdits()` (`src/lib/pair-safe-edits.ts`), a CodeMirror
transaction filter next to `ySync` in the note editor, widens every
local change to whole surrogate pairs and to the grapheme clusters it
cut into (ZWJ emoji, flags, combining marks). It appends a sequential
change that rewrites the neighbours with themselves, so the text, the
selection and the transaction's annotations are unchanged. A lone half
left in the edited span becomes U+FFFD in the editor too, because that
is what peers receive. ySync's own transactions (remote updates, undo,
redo) are not widened. When a remote edit cuts a pair the editor holds,
Yjs turns both halves into U+FFFD in the Y.Text without a delta for
them, and the filter scrubs the same halves in the editor so it stays
equal to the Y.Text.

**Server rule.** `server/patches/yrs/0002` makes `split_str` split
inside a pair the way Yjs does: both halves become U+FFFD and each side
keeps the UTF-16 length it was cut at. The server's text, its encoded
state and every Yjs peer agree, and nothing panics.

**Apple rule.** Before a batch reaches yrs, `LumiCRDT` lists the
boundaries it will split at. Those are origins (after the unit), right
origins (before), delete-range ends, and the offset where yrs trims a
struct it partly holds. A boundary is unsafe when the unit before it is a
high surrogate and the unit at it is a low one.

- **The pair is in the replica.** The client repairs it the way Yjs
  repairs its own. In the encoded state, the struct is split at the cut
  and both halves become U+FFFD, keeping the same IDs and clocks. A fresh
  doc is then loaded from that state and the batch is applied. The editor
  gets one ranged edit for the repair. The undo history is dropped,
  because it names items of the old doc. The replica converges with
  every Yjs peer.
- **The pair is still in the gate.** The pooled struct is split the
  same way before it is applied.
- **Anything else** (malformed input, or an empty string struct, which
  is the signature of a corrupt split) is **quarantined**. It is never
  handed to yrs and never persisted, and `applyRemote` throws. The
  session keeps its replica, and the next SyncStep2 offers the update
  again.

Either outcome raises one calm toast (`NoteSyncSession.remoteNotice`).
The client never aborts.

**Conformance (Apple).**

- `Tests/LumiKitTests/CRDT/SurrogateUpdateTests.swift` covers the
  surrogate cases. `Fixtures/surrogate-updates.yjs.json`, from
  `gen-surrogate-updates.cjs`, holds Yjs updates that cut each kind of
  pair, in both delivery orders. The expected text and relative positions
  are those of a receiving Yjs peer. An exit test shows raw yrs 0.18
  aborting on the first case.
- `Fixtures/relative-positions.yjs.json` holds three pending-delete
  replays recorded by the item-index fuzz.

**Conformance (server, web).**

- Server: `internal/crdt/pending_test.go` replays
  `testdata/yjs-pending.json` (from `gen-yjs-pending.cjs`: pending
  deletes and structs, the Apple fuzz replays, each kind of pair cut in
  both orders, 24 random three-peer histories delivered out of order).
  The yrs text must equal the receiving Yjs peer's, through `ApplyUpdate`
  and `ApplyUpdateChanged`, with the state reloaded after every update,
  and the final state must round-trip. It fails against an unpatched
  `libyrs.a`.
- Web: `src/lib/pair-safe-edits.test.ts` covers picker and IME swaps
  (emoji, ZWJ, flags, skin tones, keycaps), undo and redo, vim `r` and
  `x`, and remote applies. The emitted updates carry no U+FFFD and the
  peer converges.
