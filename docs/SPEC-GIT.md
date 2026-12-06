# lumi git books: repositories with auto commit and push

- Status: **normative** for the web, Apple and TUI clients and the server. Written 2026-12-06 from the "Livros com git" item of `docs/BACKLOG.md`. Open decisions are listed at the end and need the owner.
- Extends `docs/SPEC-LIVROS-SERVIDORES.md` (linked vs local books), `docs/SPEC-SETTINGS.md` (registry, scopes), `docs/SPEC-TEMPLATES.md` (placeholders), `docs/SPEC-OPS.md` §10.5 (origins), `docs/CRDT-CLIENT-PROTOCOL.md` (§6 origin tagging, §12 lineage) and `docs/SPEC-ESPELHO-SELADO.md` (sealed books).
- Keywords MUST / SHOULD follow RFC 2119.

## 0. TL;DR

1. A book folder that contains a `.git` is a **git book**. The clients show branch, remote and state; `.git/` is never listed, searched, synced or uploaded; `.gitignore` is honoured (§1).
2. **One git writer per book.** Linked book: the server (its disk mirror) commits, or one elected device (the "commit leader"). Local book: the client commits under a cross-process lock (§3).
3. A commit is a snapshot of a **quiescent, CRDT-merged disk state**, never of one client's text (§3.4).
4. Authorship comes from the per-user origins in the commit window: `Co-authored-by` trailers, or one commit per person (§4).
5. Changes arriving through git enter the same way external edits do today (`fswatch`, minimal diffs). A git merge conflict becomes a "<title> (conflito git)" copy, never conflict markers in a note (§5).
6. Git is **opt-in**, uses only the system git and SSH, stores no credentials, discloses before the first push, and a sealed book never pushes plaintext (§6).

## 1. What exists today

| Piece | Where | Behaviour |
|---|---|---|
| Debounced disk mirror | `server/internal/wsync/hub.go` (`DefaultMirrorDebounce` = 500 ms, `Room.scheduleMirror`, `fireMirror`, `flushMirror`) | Each room writes its note to disk a debounce after the last CRDT update; `flushMirror(ctx)` is the synchronous variant used on eviction. |
| External edits | `server/internal/fswatch/fswatch.go` (`Manager.dispatch`, `SkipNext`, `isInterestingPath`) | fsnotify; diff-merges a changed file into the CRDT as minimal ops with mirror mode `MirrorNone`. The server's own writes are suppressed (`SkipNext`, suppress TTL). Dotfiles and everything but `.md`/`.canvas` are ignored as notes. |
| Book metadata dir | `server/internal/storage/fs/vault.go` (`<vault>/.lumi/vault.yaml`) | Server-owned metadata; MUST NOT be committed (§6.2). |
| Origins | `docs/SPEC-OPS.md` §10.5, CRDT protocol §6 | `op:web\|tui\|apple\|cli`, `ai:<runtime>`, `<origin>:revert`, per-user session origin on live edits. |
| Offline conflict copy | CLAUDE.md "Lineage", CRDT protocol §12 | A replica from a different `crdt_epoch` becomes "<title> (conflito offline)". |
| Book settings | `vaults.book_settings` (migration 0017), `docs/SPEC-SETTINGS.md` §4 | Scopes `device` < `account` < `book`. |

No code path today knows about git. Anything named `.git`, `.gitignore` or `.gitattributes` is, at most, an uninteresting dotfile for `fswatch`; clients walk the tree without a shared ignore engine. Wave G0 (§9) adds one.

## 2. Repository awareness

### 2.1 Detecting a repo

- A book is a git book when `<book>/.git` exists (directory, or a file for worktrees/submodules) and `git rev-parse --show-toplevel` equals the book folder. A book inside a larger repo (toplevel is an ancestor) is a **nested book**: detected, shown read-only as "dentro de um repositório", and auto commit is off (D6).
- Detection runs by invoking the system `git` binary (`git status --porcelain=v2 --branch -z`). Implementations MUST NOT parse `.git` internals or link a git library that reads credentials. A missing `git` binary means the feature is silently absent and the status chip shows "git indisponível".
- On the server the same check runs on the vault directory, only when `LUMI_GIT_ENABLED=true` (§6.4).
- "Initialise as repository" (`git init`) is an explicit action in Configurações do livro → Git, never automatic.

### 2.2 Status

One status object, computed by the git writer (§3) and exposed to clients:

```json
{ "repo": true, "branch": "main", "detached": false, "remote": "origin",
  "url_host": "github.com", "state": "clean|dirty|conflict|rebasing|no-remote",
  "dirty": {"modified": 2, "added": 1, "deleted": 0, "untracked": 3},
  "ahead": 1, "behind": 0, "last_commit": {"hash": "…", "at": "…", "subject": "…"},
  "leader": "server|device:<id>|local", "last_error": null }
```

- Linked book: `GET /api/vaults/:vault/git/status` (requires `vault.manage` for details, any member sees `branch`, `state`, `ahead/behind`). Pushed to clients through the existing feed as a `vault.git` event so no polling is needed.
- Local book: the client runs `git status` itself, at most every 5 s while the book is open and on focus.
- UI (all three clients, same words): a chip near the book chip: `main  ·  limpo` / `main  ·  3 alterados` / `main  ·  ↑1 ↓0`. Click, `Space G s` (D8) or the palette opens a git pane with the file list, last commits and errors. TUI shows the same in the status line; `lumi git status [--json]`.
- The remote URL is shown host-only; userinfo in a remote URL MUST be masked and surfaced as a warning ("credenciais na URL do remoto").

### 2.3 What `.git/` and `.gitignore` mean to lumi

- `.git/` (and any path component named `.git`) MUST be excluded from: explorer tree, search/index, backlinks, attachment listing (`GET .../files`), `/changes`, sync/upload (`lumi books link`, clone, `vault sync`), federation manifests, publish mirrors, mirror rebuilds and exports. It is never uploaded to a server under any flag.
- `.gitignore` (root and nested, plus `.git/info/exclude` and the global excludes file) is honoured **for visibility in a git book**: an ignored path is hidden from explorer, search, sync and attachment uploads, exactly like a dotfile. Rationale: ignored means "not part of the book". The check uses `git check-ignore --stdin -z` in batches, or one `git ls-files -co --exclude-standard -z` walk, cached until `.gitignore` changes.
- A tracked file that matches `.gitignore` is still visible (git semantics: ignore applies to untracked files only).
- The ignore engine is one shared implementation per runtime (Go package for server and TUI, Swift for Apple, TS for web read of server-provided lists). The web never reads the disk: the server applies the filter before it builds the tree, so the web needs no engine.
- `.lumi/` is added to the repo's `.git/info/exclude` (not `.gitignore`, which the user owns) when git is enabled for the book (§6.2).
- Non-note files (images, PDFs) in a git book follow the existing attachments rules, minus ignored paths.

### 2.4 Note history from `git log`

- Per note: `git log --follow --format=… -- <path>` lists versions (hash, author, date, subject), 50 per page. The pane shows them under "Histórico" next to (not instead of) CRDT history. `lumi git log <note> [--json]`.
- Preview a version: `git show <hash>:<path>`, rendered with the diff against the current text.
- **Restore** a version is never a file checkout and never replace-all. The client computes a minimal ranged diff between the current text and the version (the same line diff the canvas and Kanban views use, `text-diff.ts`), and applies it as one transaction with origin `lumi:op` (live) or through the executor (`POST /ops` with a text edit, headless), so it is one undo unit, merges with concurrent editors and creates a normal commit later. The note's frontmatter `id` is preserved from the current text.
- A renamed or deleted note: restoring a deleted path creates the note through `note.create` with a fresh `crdt_epoch` (a new CRDT history, §12).
- History reads need `note.read`; on a linked book the server runs `git log/show`. A non-writer client never touches the repo.

## 3. Auto commit and push

### 3.1 Triggers

Configured per book (§3.6). Any combination:

| Trigger | id value | Behaviour |
|---|---|---|
| Idle | `idle` | N minutes (default 10, min 1) after the last write in the book, evaluated by the git writer. |
| Close | `close` | When the last session leaves a note or the book (server: last room evicted; client: note/book close). |
| Schedule | `at` | Local time of day in the book's timezone (`books.timezone`), e.g. `18:30`; skipped if clean. |
| Manual | `manual` | Always available: `:commit [message]`, palette "Commit now", `lumi git commit`. Bypasses idle, keeps filters and lock. |

A trigger on a clean tree is a no-op. A commit that would contain only `updated_at` frontmatter churn is skipped when `git.skip-meta-only` is true (default true).

### 3.2 Message templates

Subject and body are templates rendered with the **same renderer** as `SPEC-TEMPLATES` (`{{name}}`, `{{name:FORMAT}}`). Defaults: subject `{{author}}: {{date}}`; alternative `{{note}} — {{date}}`.

| Placeholder | Value |
|---|---|
| `{{date}}`, `{{date:FORMAT}}`, `{{time}}`, `{{time:FORMAT}}` | Commit time in the book timezone (SPEC-TEMPLATES semantics). |
| `{{book}}` | Book name. |
| `{{author}}` | Display name of the main author (§4), or the device user name for a local book. |
| `{{authors}}` | Comma list of all authors in the window. |
| `{{note}}` | Title of the single changed note; `{{count}} notes` when several (`{{count}}` alone is the file count). |
| `{{files}}` | Body list: `+ path` created, `~ path` changed, `- path` deleted, one per line, capped at 50 then "… and N more". |
| `{{created}}`, `{{changed}}`, `{{deleted}}` | Counts. |
| `{{lines}}` | `+A -D` line counts from `git diff --cached --numstat`. |
| `{{branch}}` | Current branch. |

- Unknown placeholders render empty and log a warning once; a template that renders an empty subject falls back to the default.
- Rendering is pure and lives in `spec/` with the placeholder vectors (§8). Subject is truncated to 72 chars at a word boundary; body wrapped untouched.
- **Conventional commits** (`git.conventional`, default false): the subject becomes `<type>(<scope>): <subject>`. `type` is `docs` for markdown-only changes, `feat` when notes are created, `chore` when only attachments/config change, `fix` never auto-chosen; `scope` is the book slug. A user template that already starts with a conventional prefix is left alone.

### 3.3 Push and pull

- `git.push`: `off` (commit only, default), `after-commit`, `schedule` (with the same `at` times). Remote name (default `origin`) and branch (default current; `git.branch` pins one, and the writer refuses to commit while on a different branch, state `wrong-branch`).
- Sequence: `git fetch` → if behind, `git pull --rebase --autostash=false` is attempted **only on a clean tree** (after the commit) → `git push`. Pull/rebase conflicts abort (`git rebase --abort`) and enter §5.3; the commit stays local, `state=conflict`, push paused. Force push is never used by lumi (`--force`, `--force-with-lease` are not offered).
- Retries: exponential 1 min → 1 h, then stop and surface `last_error`; a manual "Push now" resets.
- Hooks: lumi runs git with `core.hooksPath` unchanged, so repo hooks run. A failing hook is a commit failure (§7). `--no-verify` is never used.
- The writer never changes remotes, creates branches, or touches `user.*` config: author identity is passed with `-c user.name=… -c user.email=…` per commit (§4).

### 3.4 Quiescent snapshot

A commit MUST reflect a fully merged state:

1. Writer takes the book lock (§3.5).
2. **Quiet window:** no CRDT update applied and no mirror write for `git.quiet-seconds` (default 5, min 2, ≥ 4× `DefaultMirrorDebounce`). The writer waits; a book that never goes quiet for 5 minutes defers the commit (state `busy`) rather than committing mid-burst.
3. **Mirror flushed (server):** the server records, per room, `dirty` (CRDT update seen, file not yet written) and `last_write_seq`. A snapshot is allowed only when **no room of the book is dirty** and no `fireMirror` is in flight. To close the race, the git writer calls a new `Hub.FlushVault(ctx, vault)` that runs `flushMirror` for every dirty room (bounded by `mirrorFlushTimeout`), then re-checks that no new update arrived during the flush; if one did, back to step 2.
4. **fswatch settled:** the writer also waits until `fswatch` has no pending debounced events for the vault (its own writes are in the suppress set and do not count).
5. `git add -A` (filtered by §3.5 filters and ignore rules), then `git diff --cached --quiet`; if empty, stop. `git commit`.
6. The server writes nothing to the book folder between steps 3 and 5 except through the writer's lock: the mirror callback checks the lock and parks writes (they are not lost; the room stays dirty and writes after release). A parked write delays the next quiet window only.

A commit therefore never contains a half-applied remote update, and live edits never wait on git: while the lock is held, edits still enter Yjs and persist to Postgres; only the **disk mirror** pauses for at most the `git add`/`commit` duration (seconds). If it exceeds 10 s the writer aborts, releases and retries.

Local book (no server): the client has no CRDT room on disk for the TUI (editing in `$EDITOR`) and uses its own file save for the Mac app. The quiet window is "no file in the book modified for `git.quiet-seconds`" plus "no open editor buffer dirty" in the same app; the TUI/app lock (§3.5) covers the cross-process case.

### 3.5 Single writer

**Linked book (default: the server).**

- With `LUMI_GIT_ENABLED=true` and the book's `git.leader = server` (default when enabled), the server's git writer is the only process that runs `git` write commands in the vault directory. Clients never commit a linked book's local clone unless leader (below).
- **Device leader:** a book may elect a device (`git.leader = device`) when the server has no git (env off) or the repo lives only on a person's disk. The device is a `(account, device_id)` pair. The server stores the lease in a new table `git_leaders(vault_id, device_id, user_id, epoch int, lease_until, heartbeat_at, git_head)`.
  - **Lease:** 90 s, renewed by a heartbeat every 30 s over `PUT /api/vaults/:vault/git/leader`. The leader's commits are only valid while the lease is held.
  - **Takeover:** another device with `vault.manage` may take over when the lease expired, or immediately with explicit confirmation ("assumir") when the leader is reachable but wrong. Takeover increments `epoch`; a device that comes back with an old `epoch` MUST stop committing and refresh. Only one row per vault (unique), compare-and-swap on `epoch`.
  - A device leader commits its **own local clone**, which for a linked book is the folder the user opened; the leader waits until its sync status is `synced` (SPEC-LIVROS 7-state) and no pending edits exist before the quiet window.
  - The leader lock for the repo on that device is still the file lock below.
  - Switching between server and device leader requires `vault.manage`, is audited (`audit` event `git.leader.changed`), and stops the former leader before the new one starts.
- Followers (every other device) show the git status read-only and offer no commit/push controls; a follower folder that contains a `.git` is treated as not-a-repo for auto commit (D5).

**Local book.**

- The client commits. Writers coordinate with an advisory lock file `<book>/.git/lumi-commit.lock` created with `O_EXCL`, holding `{pid, host, started_at, client}`; stale after the pid is dead (same host) or after 120 s. This is inside `.git/` so it is never synced or visible. App and TUI on one Mac therefore never run two commits at once. Only the process holding the book's *focus* (the app if running, else the TUI auto-committer, `lumi git daemon` is NOT provided) schedules triggers; the others only commit manually under the lock.
- The same file lock guards a device leader on a linked book.
- The user running plain `git` by hand is out of scope: lumi tolerates `index.lock` by retrying for 10 s then reporting `busy`.

### 3.6 Settings (`git.*`)

Rows in `spec/settings/registry.yaml` (section `git`, new in registry 1.x, `since` = the wave that ships them). Scope notes: `book` is where a value is shared by everyone who commits (server or leader); `device` is the default for books without a value and for local books.

| id | type | default | scopes | Notes |
|---|---|---|---|---|
| `git.enabled` | bool | false | book, device | Master switch. Off: status only if a repo exists. |
| `git.auto-commit` | enum `off\|idle\|close\|at\|idle+close` | `off` | book, device | Maps to §3.1; `manual` is always on. |
| `git.idle-minutes` | int 1..240 | 10 | book, device | |
| `git.at-times` | list of `HH:mm` | `[]` | book, device | |
| `git.quiet-seconds` | int 2..60 | 5 | book | §3.4. |
| `git.subject` | string | `{{author}}: {{date}}` | book, device | Template. |
| `git.body` | string | `{{files}}\n{{lines}}` | book, device | Template. |
| `git.conventional` | bool | false | book, device | |
| `git.skip-meta-only` | bool | true | book, device | |
| `git.push` | enum `off\|after-commit\|schedule` | `off` | book, device | |
| `git.remote` | string | `origin` | book, device | Existing remote name only. |
| `git.branch` | string | `""` (current) | book, device | |
| `git.pull-rebase` | bool | true | book, device | |
| `git.exclude` | list of globs | `[]` | book, device | Paths excluded from auto commit (not from `.gitignore`). |
| `git.large-file-mb` | int 0..500 | 10 | book, device | Warn (or LFS) over this size; 0 disables. |
| `git.lfs` | enum `warn\|lfs` | `warn` | book, device | `lfs` only if `git lfs` is installed and the repo has a `filter=lfs` attribute. |
| `git.authors` | enum `trailers\|per-person\|single` | `trailers` | book | §4. |
| `git.leader` | enum `server\|device` | `server` | book | Not a user-editable row on device scope; edited through §3.5 with audit. |
| `git.history` | bool | true | device | Show git history pane. |
| `git.disclosure.accepted` | list | `[]` | device | Per `(book, remote host)` acceptance (§6.1). Never synced. |

Rules: an id that exists only in `book` scope (`quiet-seconds`, `authors`, `leader`) is read by the writer from `vaults.book_settings`; the server MUST validate it as any registry row. `git.*` in `book` scope require `vault.manage` to write (SPEC-SETTINGS §4). The git settings panel is "Configurações do livro → Git" with the device default under "Configurações → Git".

### 3.7 Filters and large files

- Paths matched by `git.exclude` are never staged by lumi (`git add -A -- . ':!pattern'`), always excluded: `.lumi/`, `.git/`, `*.lumi-tmp`, editor swap files, and `.DS_Store`.
- A staged blob above `git.large-file-mb` triggers: `warn` → the commit proceeds without it and the status shows "arquivo grande não commitado: <path>" (it stays untracked); `lfs` → `git lfs track` is NOT run by lumi (it edits `.gitattributes`); lumi only stages files that already match an LFS filter, others are skipped with the same warning.

### 3.8 Credentials

Only the system git: its credential helpers, `ssh-agent`, `~/.ssh/config`, `GIT_ASKPASS` as already configured. lumi MUST NOT prompt for, store, log or put a password/token in `books.yaml`, `book_settings`, env, `argv` or a remote URL. Commands run with `GIT_TERMINAL_PROMPT=0` (and `GIT_SSH_COMMAND` unchanged plus `-o BatchMode=yes` when SSH): if auth would need a prompt, the push fails with `auth_required` and the pane tells the user to fix it in a terminal.

## 4. Authorship

- **Window:** the set of changes since the previous successful commit. The server keeps, per vault, an in-memory (and persisted on every commit boundary) **author ledger**: for each path, the origins that produced CRDT updates since `last_commit_seq`, with counts of changed characters (from the update's applied delta). Per-user live edits carry the user id; `op:*` ops carry the user of the session plus the op origin; `ai:*` carries the agent token's owner plus the runtime; `fswatch`/git-pull input carries origin `ext` (no author).
- **`git.authors = trailers` (default):** one commit; the author is the user with the most changed characters (ties: earliest edit). Every other human in the window is a `Co-authored-by: Name <email>` trailer. `{{author}}` = the main author.
- **`per-person`:** one commit per user in the window, in order of first edit; a path touched by several users is attributed to the user with the most characters in that path. Because the tree is already merged, each commit stages only its attributed paths; a path with equal contribution goes with the earliest. Attribution by paths is coarse by design and is documented as such; per-hunk attribution is out of scope.
- **`single`:** the commit author is the committing identity (below); no trailers.
- **Identity:** `user.name` = display name; `user.email` = the account's verified email if present, else `<username>@users.noreply.<server-host>`. Committer = the same as the main author for device leaders, and `lumi <git@server-host>` for the server writer (so the log shows who persisted it). Emails of collaborators are used in trailers only when `git.expose-emails` is true (default false in D4: use the noreply form).
- **AI and ops:** `ai:<runtime>` edits never become the author. The run's owner is credited as `Co-authored-by` and a fixed trailer `Lumi-Origin: ai:mcp` (and `op:web`, `op:tui`, ... for ops) is appended, so the log can be audited. When a window contains only AI edits, the commit author is the token owner with subject prefix per template and trailer `Lumi-Origin: ai:<runtime>`; AI edits that are still pending human confirmation (SPEC-AI taint) are not on disk, so they are never committed (the mirror writes only confirmed state).
- **Reverts:** a changeset revert (`<origin>:revert`) counts as the reverting user's edit.
- Local book: the author is `git config user.name/email` of the repo, or the device default; no trailers, since there are no per-user origins.

## 5. Incoming changes

### 5.1 Sources

`git pull`, a checkout, another clone writing the same folder, or any external editor all change files on disk. On a linked book the server watches its vault dir: **all of them go through `fswatch`**, the existing path (`MirrorNone`, minimal diff into the CRDT, no replace-all, connected editors keep their cursors). The writer takes the book lock while it runs `git pull`/`rebase`/`checkout` so that the mirror does not write concurrently, then releases it and `fswatch` sees the changed files. For a device leader the device's own sync handles it (3-way `/diff` on TUI, the file watcher on the Mac app).

- A path that is new through git (file added) enters as a new note with a fresh `crdt_epoch`; a deleted path enters as a delete (tombstone epoch, CRDT §12); a rename is two events (delete + create) unless the file keeps its frontmatter `id`, which is the existing rename path.
- A bulk change (more than 200 files in one pull, or a `checkout` of another branch) is processed as one **import batch**: clients get a single `vault.head` event, the status shows "importando do git (N)", and the writer does not commit until the batch is applied and fswatch is quiet.
- `git.branch` pinned and the working copy checked out on another branch: state `wrong-branch`, fswatch input from that checkout is accepted (it is disk truth) but auto commit is paused.

### 5.2 Epoch rules

Whenever a note's file content changes through git without minimal-diff continuity (the whole file replaced, e.g. branch switch with unrelated history), the server MUST treat it as a diff against the current CRDT text anyway (still ranged ops, so `crdt_epoch` is unchanged and connected clients keep merging). The epoch changes only for create/delete/recreate of a path, as today. Clients never see git-originated updates as lineage changes.

### 5.3 Conflicts

- A text merge conflict during `pull --rebase` means git leaves `<<<<<<<`, `=======`, `>>>>>>>` in files. lumi **never lets those reach the CRDT**. Procedure while the rebase is stopped (`state=rebasing`): for each conflicted path (`git diff --name-only --diff-filter=U`), read both sides (`git show :2:<path>` ours, `:3:<path>` theirs), keep **ours** (the CRDT-authoritative text) as the note, and write **theirs** to a sibling note `"<title> (conflito git).md"` (title from frontmatter, `id` regenerated, `created_at` now, a first line callout `> [!warning] Conflito git: versão de <branch>@<short-hash>`). Then `git checkout --ours -- <path>` equivalent via writing the ours blob, `git add`, `rebase --continue`. If anything else fails the writer runs `git rebase --abort`, state `conflict`, and pauses.
- If rebase is not usable (`git.pull-rebase=false`), the same rule applies to a merge (`git merge`): ours kept, theirs copied.
- The copy is a normal new note (new `id`, new epoch); it is tracked and committed at the next commit as `chore: git conflict copy` content, named in `{{files}}`.
- A path with conflict markers appearing on disk by an external tool (no active rebase) is not rewritten; fswatch merges it as a normal edit but lumi shows a warning chip "marcadores de conflito em <note>" and the commit **skips** such a file (state `conflict-markers`) so the user's markers never get committed by the robot. D7 covers whether this is warn or skip.
- Binary conflicts (attachments): ours kept, theirs saved as `<name> (conflito git).<ext>` beside it.
- Same naming for English: "<title> (git conflict)"; the pt-BR form is the canonical stored name in both languages, like "(conflito offline)".

## 6. Security and LGPD

### 6.1 Disclosure before the first push

Before the first push to a given `(book, remote host)` a blocking dialog (web, Mac) / prompt (TUI, `--yes` allowed only when already accepted, as in SPEC-LIVROS-SERVIDORES §3.4) states: the remote host, that **all** note text, frontmatter and attachments in the repo history go to that remote, that history on a remote cannot be recalled by lumi (LGPD erasure on the remote is the remote operator's), and that members' names and emails appear in commits. Acceptance is stored in device scope (`git.disclosure.accepted`), per `(book, host)`. On a linked book enabling server-side push needs a **per-book acknowledgement by an Admin**, recorded in the audit log (`git.push.enabled`, host), because other members' content leaves the server.

### 6.2 Never commit secrets

- `.lumi/` is excluded (§2.3, §3.7). Scan on every commit: staged paths named `.env*`, `*.pem`, `id_rsa*`, `tokens.yaml`, `accounts.yaml`, `*.key`, and content matches for `lps_`, `lpk_`, `lpa_`, `lpc_`, `BEGIN .* PRIVATE KEY` abort that commit's file (not the entire commit), report `secret_blocked: <path>`. The scan is a seatbelt, not a guarantee; the disclosure says so.
- Calendar (`lpc_`) URLs inside a note are plain note text and are the user's own; the scan only warns for them.
- `.git/config` is never read for secrets by lumi except the host part of the remote URL (masked).

### 6.3 Sealed books and mirrors

- A sealed book (`docs/SPEC-ESPELHO-SELADO.md` Part B) has no plaintext on the server: server-side git is **forbidden** (the server cannot make a readable commit). A device leader for a sealed book is allowed only to a **local** repo; `git.push` for a sealed book is refused unless the owner explicitly sets `git.sealed-push = plaintext-confirmed` on that device (a typed confirmation, shown as "enviar texto claro"), never in book scope and never from the server. D2.
- A one-way mirror book (read-only on the mirror) never commits on the mirror side. A publish mirror book never has git. The home server of a mirrored book may commit its own copy as any linked book.
- Federation: a federated book commits where it is home; follower servers do not run git unless the owner of that server enables it for their copy (their own env and acknowledgement).

### 6.4 Server-side git

- Opt-in env `LUMI_GIT_ENABLED=true` (default off), plus a per-book capability: new capability `git.manage` (seed role Admin; the Editor role does not get it) for enable/disable, remote, leader and push. `git.status` readable by members.
- The server invokes `git` via `exec.Command` with argument arrays, no shell; `GIT_CONFIG_NOSYSTEM=1`, `GIT_CONFIG_GLOBAL=<server data dir>/git/gitconfig` (with `protocol.allow=user`, `core.fsmonitor` off, `core.hooksPath` unchanged for the repo), `GIT_TERMINAL_PROMPT=0`, and a timeout (60 s commit, 5 min push). Only `file`-free protocols: `ssh` and `https` (`GIT_ALLOW_PROTOCOL=ssh:https`).
- **SSH key:** the server uses a **dedicated deploy key** per server (not per user): `LUMI_GIT_SSH_KEY` (path to an ed25519 private key, 0600, outside any vault directory) and `LUMI_GIT_KNOWN_HOSTS` (required; `StrictHostKeyChecking=yes`, no TOFU). The key is never uploaded to a book, never in `book_settings`, never shown by the API (only its public part, `GET /api/git/server-key`, for the admin to copy to the remote). A remote that rejects the key fails with `auth_required`. Per-book keys are out of scope (D3).
- Vault paths are server-controlled; the remote URL is user-supplied: it MUST be validated (`ssh://`, `git@host:path` or `https://host/...`), no `file://`, no `ext::`, no local paths, no private-address hosts unless `LUMI_GIT_ALLOW_PRIVATE_REMOTES=true` (SSRF guard like `internal/favicons`). Userinfo in the URL is rejected.
- Hooks in the vault repo run as the server user: for a book where a member could place a `.git/hooks` file through sync, `.git/` is not writable by sync (§2.3), and the server refuses a repo whose `.git/hooks` has executable files it did not create (`hooks_unsafe`, override by the operator with `LUMI_GIT_ALLOW_HOOKS=true`).
- Audit events: `git.enabled`, `git.commit` (hash, count only), `git.push` (host), `git.leader.changed`, `git.failure`.

### 6.5 Other

- `.git/` of a clone or restore (`lumi books clone`) is not created; a clone is a plain folder. "Start git for this clone" is a separate explicit action.
- Account sign-out or `vault.revoked` wipes replicas (LGPD); a git device leader MUST drop its leader lease; the local repo on disk is the user's and is not deleted.
- Logs never contain note text, diffs or message bodies (hash and counts only).

## 7. Failure modes

| Situation | Behaviour |
|---|---|
| `git` binary missing/too old (< 2.30) | Feature off, chip "git indisponível"; no error loop. |
| `index.lock` present | Retry 10 s, then `busy`; next trigger tries again. Stale lock older than 10 min is reported, never deleted by lumi. |
| Hook fails | Commit fails, `last_error` holds the hook name and the first 20 lines, trigger backs off; repo untouched. |
| Disk full | Commit aborted, `state=error`, auto commit paused until the user resumes; the mirror may also fail separately (existing behaviour). |
| Remote unreachable / auth | Commit succeeds, push retries with backoff, `ahead` grows; `auth_required` stops retrying until manual. |
| Non-fast-forward, pull needed | Pull --rebase on clean tree; conflicts per §5.3; never force. |
| Detached HEAD | Commit refused (`detached`), status shows it. |
| Server crash during commit | Next start: writer checks `git status`, removes its own stale lock, re-evaluates; a half commit is impossible (git is atomic); the author ledger resumes from `last_commit_seq` stored in `git_state`. |
| Leader dies | Lease expires in ≤ 90 s; the book shows "sem líder"; another `vault.manage` device takes over. Pending changes remain uncommitted; no data loss. |
| Two leaders (partition) | Epoch compare-and-swap; the loser aborts at its next heartbeat, and its unpushed commits stay in its local repo (push rejected as non-ff, resolved by the next leader's pull). |
| Large burst of edits | Commit deferred (`busy`) until the quiet window; max deferral 5 minutes then a commit after the next flush point regardless. |
| Book is sealed | Server side forbidden (§6.3). |
| Repo is a shallow clone / bare / submodule worktree | Status shown; auto commit off, reason shown. |

Errors are stable codes: `git_unavailable`, `busy`, `auth_required`, `secret_blocked`, `wrong_branch`, `detached`, `hooks_unsafe`, `remote_invalid`, `sealed_forbidden`, `lease_lost`, `conflict`.

## 8. Tests and vectors

- `spec/vectors/git/message.json`: template inputs (author lists, file sets, counts) → expected subject and body; conventional-commit typing; truncation; unknown placeholders.
- `spec/vectors/git/authors.json`: author ledgers → commit plan (`trailers`, `per-person`, `single`), including `ai:` and `op:` origins and ties.
- `spec/vectors/git/ignore.json`: `.gitignore` trees → visible paths (nested ignores, negation, tracked-but-ignored, `.git/` always hidden).
- `spec/vectors/git/conflict.json`: ours/theirs pairs → resulting note and "(conflito git)" copy; no marker characters in any note output (property test).
- `spec/vectors/git/restore.json`: current text + historical text → minimal ranged diff, never replace-all (assert the edit covers only the changed ranges).
- Server: integration test with a temp repo and a local bare remote: live edits from two users, quiet window, commit snapshot equals the merged text, no commit during a burst, `FlushVault` closes the race (race detector), pull with a remote change enters as minimal ops and connected clients keep cursors, conflict path, leader lease CAS and takeover, `LUMI_GIT_ENABLED=false` disables every route, URL validation table, hooks refusal, secret scan.
- Clients: status reducer vectors shared across web/Apple/TUI (`git.status.cases.json`, like `bookstatus.cases.json`); TUI goldens for the git pane; lock-file test with two processes; the web ignore of `.git/` in tree and search; keyboard-only audit of the git pane (Space leader, no modal).
- Tests never touch the real `~/.config/lumi` or the user's git config (`GIT_CONFIG_GLOBAL` to a temp file).

## 9. Rollout waves

- **G0: compatibility, no writes.** Shared ignore engine, `.git/` excluded everywhere, repo detection and status (local and linked, read-only), chip and pane in the three clients, `lumi git status`. Server only needs the filter.
- **G1: history.** `git log/show` pane, restore-as-minimal-edit (live and headless), `spec/vectors/git/restore.json`.
- **G2: local auto commit.** Client commits for local books: triggers, templates, filters, lock, manual `:commit`, `git.*` settings (device scope), disclosure. No push.
- **G3: push.** `after-commit`/`schedule`, pull --rebase, remotes and branches, backoff, LFS warnings, secret scan.
- **G4: server writer.** `LUMI_GIT_ENABLED`, `git.manage`, quiet window with `Hub.FlushVault`, author ledger and trailers, status event, SSH key, `git.*` in book scope, audit.
- **G5: device leader.** `git_leaders` migration, lease and takeover, the linked-book device path.
- **G6: incoming and conflicts.** Import batches, "(conflito git)" copies, `wrong-branch`, hooks policy.
- Each wave updates `docs/CRDT-CLIENT-PROTOCOL.md` status table only where the sync surface changes (G4/G5/G6) and the PERF budget for the mirror pause (the mirror MUST NOT stay parked more than 10 s).

## Owner decisions

Status 2026-12-06: the recommended options below are adopted as defaults until the owner reviews them.

1. **Default writer for a linked book.** Options: server, device leader, both selectable. Recommended: server when `LUMI_GIT_ENABLED` is on, device leader otherwise; the owner chooses per book.
2. **Sealed books and push.** Options: forbid, allow plaintext with a typed confirmation, allow only encrypted blobs. Recommended: forbid server side; local device repo with typed confirmation, never in book scope.
3. **Server SSH identity.** Options: one deploy key per server, per-book keys, per-user keys. Recommended: one server key (`LUMI_GIT_SSH_KEY`) with required known_hosts; revisit per-book keys later.
4. **Author emails.** Options: expose real emails, noreply addresses, user choice. Recommended: noreply by default, `git.expose-emails` opt-in.
5. **Device followers in a git folder.** Options: ignore their `.git` for auto commit, warn, block opening. Recommended: ignore for auto commit and show a one-time notice.
6. **Nested books (inside a bigger repo).** Options: treat as a repo, read-only status only, unsupported. Recommended: read-only status, no auto commit.
7. **Conflict markers written by an external tool.** Options: commit anyway, skip the file, block the commit. Recommended: skip that file and warn.
8. **Keys and names.** `Space g` is already the "ir para" leader group (`Space g h` = Início, SPEC-KEYMAP), so git cannot take it. Recommended: a `Space G` leader group for git (`Space G s` status, `Space G l` log, `Space G c` commit, `Space G p` push), CLI `lumi git`, and `Configurações do livro → Git`; update SPEC-KEYMAP and `spec/vectors/keymap` in G0. Alternative: put git under the sync pane (`Space s`, then a Git tab) with no new leader.
9. **Per-person commits.** Options: ship with G4, defer. Recommended: ship `trailers` in G4, defer `per-person` to a later wave since path-level attribution is coarse.
10. **Default `git.auto-commit`.** Options: off, idle 10 min. Recommended: off everywhere; enabling is explicit after the disclosure.
