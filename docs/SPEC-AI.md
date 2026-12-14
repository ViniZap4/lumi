# lumi AI layer (`lumi-ai/1`)

- Status: **normative** for the server, `lumi mcp` / the `lumi` CLI, the Mac app and the web. Written 2026-12-02 for Phase 3 WP 3.1 (`docs/phase3/PHASE3-PROPOSAL.md` §3 "Trust and safety", §4 wave 3, C7/C11/C18; owner decisions Q12(a), Q13(a), Q15(a) of 2026-11-26). Implementation status is in §14.
- Builds on `docs/SPEC-OPS.md` (`lumi-ops/1`: registry, executor §10, origins §10.5, changesets §12, security §14) and `docs/CRDT-CLIENT-PROTOCOL.md` §14.
- Keywords MUST / MUST NOT / SHOULD follow RFC 2119.

---

## 0. TL;DR

1. **AI is a delegated user, never a member.** Every agent acts as the user who minted its `lpk_` token, through the same ops executor as every other caller. It never gets a session.
2. **Effective capabilities = role ∩ token scope ∩ book `ai_policy` ceiling**, minus a **hard floor** that no scope can lift (members, roles, invites, `vault.manage`, `vault.delete`, federation, export, audit, admin).
3. **Default deny.** An `lpk_` token reaches only: the ops executor, note reads, list/search, `/changes`, the revert of changesets it made itself, the status of its own confirmations and its own introspection. Everything else is `403 agent_forbidden`.
4. **Shared books are off** until a book admin turns AI on (members see a banner). **Personal books** are on after per-provider consent. **Sealed books** are on-device only.
5. **Destructive or tainted writes need a human.** The executor answers `409 needs_confirmation` with a single-use 120 s confirm token; it can only be redeemed after a person approves it **from a session** (the Mac app, the web, or the TUI on a real terminal). The `lpk_` token can never approve its own request.
6. **Every agent write is a changeset** with origin `ai:<runtime>`, a feed event `ai.changeset`, and a one-click "Desfazer alteração da IA".

## 1. Runtimes

The executor runs where the plaintext and the CRDT live; the agent loop runs next to it.

| # | Runtime | Order | Model access | `lpk_` runtime | Books |
|---|---|---|---|---|---|
| R1 | `lumi mcp` (stdio) + `lumi` CLI, driven by the user's Claude Code | first (W3a) | the user's own Claude Code subscription; lumi never handles a model credential | `mcp` | bound books in the token scope; local books in-process |
| R2 | Mac in-app (`LumiToolExecutor`) | W3a | Foundation Models (on device), BYO Anthropic key (Keychain), Ollama | `mac` | all; sealed books on-device unless the per-book override (§4.3) |
| R3 | TUI `lumi ai` | W3a | BYO key, Ollama | `tui` | bound + local |
| R4 | Server agent → lazy web panel | W3b, opt-in, off by default | admin-provided key, per-user budgets | `server` | non-sealed with `ai_policy = allowed` |

- R1 is installed with `claude mcp add lumi -- lumi mcp`. The Claude.ai consumer subscription is used only through Claude Code; lumi offers no consumer OAuth for in-app inference (Q12). No model key ever reaches the browser.
- In-app runtimes (R2–R4) default to `claude-opus-5-5` (adaptive thinking, effort medium) for agentic runs and `claude-haiku-5-5` for titles, tags, summaries and re-ranking; ≤ 20 tool calls per run; prompt caching on a byte-stable tool list.
- Local-only books never touch the server: R1/R3 plan them in-process with `go/ops`; the token rules below apply to bound books.

## 2. Agent tokens (`lpk_`)

### 2.1 Shape

- Format: `lpk_` + 43 characters of unpadded base64url (32 random bytes). Shown **once**, at mint. The server stores only `sha256(token)`; the display prefix is the first 8 characters after `lpk_`.
- Fields:

| Field | Meaning |
|---|---|
| `id` | uuid |
| `name` | 1–64 chars, the user's label ("Claude Code no Mac") |
| `runtime` | `mcp` \| `mac` \| `tui` \| `server` → origin `ai:<runtime>` (§7) |
| `provider` | `anthropic` \| `apple` \| `ollama` \| `other`; default `anthropic` for `mcp`, required otherwise. Keys the consent ledger (§5) |
| `books` | list of vault ids, or `"*"` = all books the user can read, now and later |
| `scope` | subset of the AI capability set (§3.1): `read`, `write`, `destructive`. `write` implies `read`; `destructive` implies `write` |
| `expires_at` | default now + 90 days, at most 365 days |
| `created_at`, `last_used_at` (updated at most once a minute), `revoked_at` | |

- A user holds at most 20 active tokens. Revocation is immediate. Deleting the user deletes the tokens (cascade).

### 2.2 REST (session only)

| Route | Who | What |
|---|---|---|
| `POST /api/agent-tokens` | a session | mint; body `{name, runtime, provider?, books, scope, expires_in_days?}` → `201 {token, id, prefix, …}`. `books` ids MUST be books the user is a member of |
| `GET /api/agent-tokens` | a session | list the user's tokens (never the secret) |
| `DELETE /api/agent-tokens/:id` | a session | revoke (`204`) |
| `GET /api/agent-tokens/self` | the `lpk_` itself | introspection: the token's fields plus, per book in scope, `ai_policy` and the effective scope |

- A token cannot mint, list or revoke tokens (`403 agent_forbidden`). The CLI mint (`lumi ai token create`) comes later and uses the TUI session.

### 2.3 Wire

- `Authorization: Bearer lpk_…` on the public API. `X-Lumi-Token` and `?token=` MUST NOT carry an `lpk_`; a WS upgrade, a ws-ticket mint, the SSE feed and every federation/admin route refuse it.
- Every `lpk_` request except `GET /api/agent-tokens/self` and `GET /api/ai/confirmations/:id` MUST carry `Lumi-Agent-Run` (§6); without it → `400 agent_run_required`.
- Route matching is case-insensitive and ignores a trailing slash, like the server's router; `HEAD` follows `GET`.

## 3. Capabilities

### 3.1 AI capability set and mapping

| Token scope | Grants (vault capabilities) | Registry ops |
|---|---|---|
| `read` | `note.read` | ops with `read: true`, `search`, note reads, `/changes` |
| `write` | `note.create`, `note.edit`, `note.comment` (amended by SPEC-QUADRO-VIVO §10.3, §18) | non-destructive writes |
| `destructive` | `note.delete`, `note.move`, and the right to run `destructive: true` ops | `task.delete`, `card.delete`, `lane.delete`, `canvas.node.remove`, `canvas.edge.remove`, `comment.delete` (always confirmed, §6; `comment.delete` added by SPEC-QUADRO-VIVO §10.3) |

### 3.2 Effective capabilities

For a request on book `V` by token `T` of user `U`:

```
effective(V) = role(U, V).caps ∩ scopeCaps(T) ∩ ceiling(ai_policy(V)) − HARD_FLOOR
```

- `role(U, V).caps` is the user's **effective** capability set of `docs/SPEC-ENTERPRISE.md` §6.3 (amended 2026-12-14): direct membership ∪ group grants ∪ the organization grant ∪ group-owner Admin, then the archive, read-only-book and mirror ceilings. A token never gains anything from a group its owner left: access is re-resolved on every request, and `T.books` only names books the owner could read at mint.
- **Restricted folders** (`docs/SPEC-ENTERPRISE.md` §8): every path an agent touches uses the owner's folder level. Agents never reach a restricted folder the token owner cannot reach; a hidden note is `404` (or `not_found` inside `/ops` results) exactly as for the owner's session, multi-note ops (`search`, `agenda.read`, `issue.list`, …) see only visible notes, and `ai.changeset` events drop note ids a subscriber cannot see. Vectors: `spec/vectors/access/resolve.json` (agent cases).
- `V ∉ T.books` → `403 agent_forbidden` (`details.reason = "book_out_of_scope"`); the book is also missing from `GET /api/vaults`.
- An op needs every registry `cap` in `effective(V)`; a `destructive` op also needs the `destructive` scope and a ceiling of `allowed`. Missing → `403 forbidden` with `details.capability`.
- Mirror clamps and `sealed_client_only` apply on top, exactly as for sessions.

### 3.3 Hard floor

No `lpk_` token, whatever its scope, role or book policy, ever exercises: `members.*`, `roles.*`, invites, grants, groups, org routes, `folder.manage`, `book.kind`, SSO, device-flow approval, MFA and step-up routes, `vault.manage`, `vault.delete`, `vault.federate`, `vault.export`, `audit.read`, ownership transfer, vault create/copy/rename/delete, account changes, session or device-link routes, other tokens, `ai_policy`, consents, confirmation approval, or the admin API. The server enforces this twice: a route allowlist in the auth middleware (§3.4) and the capability intersection (`HARD_FLOOR` ⊇ every capability outside `note.*`).

### 3.4 Route allowlist (default deny)

| Method | Route | Extra rule |
|---|---|---|
| `GET` | `/api/vaults` | filtered to the token's books |
| `GET` | `/api/vaults/:vault` | |
| `GET` | `/api/vaults/:vault/notes`, `…/notes/:id`, `…/notes/:id/content`, `…/notes/:id/outline`, `…/notes/:id/structure` | `note.read` |
| `GET` | `/api/vaults/:vault/changes` | `note.read` |
| `GET` | `/api/vaults/:vault/ai-policy` | member |
| `POST` | `/api/vaults/:vault/ops` | §3.2 per op |
| `POST` | `/api/changesets/:id/revert` | only changesets this token created |
| `GET` | `/api/agent-tokens/self` | |
| `GET` | `/api/ai/confirmations/:id` | only confirmations this token caused |

Anything else → `403 {"error": "agent_forbidden"}`. A new route is denied to agents until it is added here and to the server allowlist in the same change.

## 4. Book policy (`ai_policy`)

### 4.1 Values

| Value | Ceiling |
|---|---|
| `off` | nothing: every `lpk_` request on the book → `403 ai_policy_off` |
| `read` | `read` only; writes → `403 ai_policy_read_only` |
| `allowed` | `read`, `write`, `destructive` (destructive still confirms) |

- Unset (the default) resolves at request time: a **personal** book (one member, not federated) is `allowed`; a **shared** book (more than one member, a federated member, or any active federation link — mirrors included) is `off`. A book that becomes shared therefore falls back to `off` until an admin decides.
- `GET /api/vaults/:vault/ai-policy` (any member, and the agent) → `{policy, effective, shared, set_by, set_by_username, set_at}`. `PUT /api/vaults/:vault/ai-policy {policy: "off"|"read"|"allowed"|null}` needs `vault.manage` and a session. It emits `vault.updated` with `fields: ["ai_policy"]` and audits `ai_policy.set`.
- **Banner:** when a shared book's effective policy is not `off`, every client MUST show members a persistent notice: "A IA está ativada neste livro por <set_by_username> (<leitura|leitura e escrita>)." with a link to the book settings.

### 4.2 Consent before the first use

Personal books are `allowed` only after the user's consent for the token's provider (§5). Shared books need both the admin's policy and the user's own consent.

### 4.3 Sealed books

Sealed books are client-only (`409 sealed_client_only` from the executor). Clients MUST use on-device providers (`apple`, `ollama` on localhost) for them. A cloud provider needs a per-book override confirmed twice ("Enviar este livro selado para <provedor>?" then a typed confirmation), stored on the device only. Writing Tools is off by default. Sealed books are never indexed by Spotlight.

## 5. Consent ledger (`ai_consents`)

- Row: `(id, user_id, provider, vault_id | null, scope, created_at, updated_at, expires_at)`; one row per `(user, provider, vault_id)`, `vault_id = null` meaning "all my books".
- `scope`: `always` ("Sempre neste livro"), `once` ("Só desta vez": valid 1 hour), `never` ("Não").
- Server check for an `lpk_` request on book `V`: the row for `(U, T.provider, V)` wins over the `(U, T.provider, null)` row. `never` → `403 ai_consent_denied`; `always` or an unexpired `once` → allowed; nothing → `403 ai_consent_required` with `details {provider, vault_id}` so the client can ask.
- Minting a token is not consent. The mint flow SHOULD ask right away, per book or for all books.
- REST (session only): `GET /api/ai/consents`, `PUT /api/ai/consents {provider, vault_id|null, scope}`, `DELETE /api/ai/consents/:id`, `DELETE /api/ai/consents` (erase all), `GET /api/ai/consents/export` (JSON attachment). Also included in `GET /api/users/me/export`. Erased with the user.
- Copy (pt-BR, every client): title "Usar IA neste livro?", body "O conteúdo das notas que a IA ler vai para <provedor>. Você pode mudar isso a qualquer momento em Ajustes → IA.", buttons "Sempre neste livro" / "Só desta vez" / "Não".

## 6. Runs, taint and confirmation

### 6.1 Runs

- A run is one agent session: one `lumi mcp` process, one conversation pane, one server-agent task. The harness mints a run id (a ULID; `[A-Za-z0-9_-]{1,64}`) and sends it as `Lumi-Agent-Run` on every request. The model never chooses it.
- The server keeps `agent_runs (token_id, run_id, tainted_at, taint_reason, created_at, last_seen_at)`; a run expires 24 h after it was last seen.

### 6.2 Taint

A run becomes **tainted**, and stays tainted, when:
- it reads anything from a shared book (any allowed read route or read op on a book that is shared, §4.1), or
- the harness declares that the model read external content: header `Lumi-Agent-Taint: external` (in-app runtimes that fetch the web; can only add taint, never remove it).

Every write of a tainted run needs confirmation (§6.3). The confirmation summary flags any new remote URL in the op args (`details.adds_remote_urls`) — the exfiltration channel the confirmation guards.

### 6.3 `needs_confirmation`

A request from an `lpk_` that would write needs confirmation when **any** op is `destructive`, or the run is tainted. Session callers never need one. Book-wide bulk rewrites are confirmed too: the projects bulk ops and the 20-note cumulative rule of SPEC-PROJECTS-V2 §7, and `links.convert {part: frontmatter, scope: book}` (the reference migration, SPEC-OPS §7.8; 2026-12-08).

1. The executor validates and checks capabilities first, applies nothing, and answers `409`:
   ```json
   {"error": "needs_confirmation", "message_pt": "A IA quer apagar conteúdo. Aprove no app lumi.",
    "details": {"confirmation_id": "lcf_01JF…", "confirm_token": "lct_…", "expires_at": "…",
                "reasons": ["destructive", "tainted"], "adds_remote_urls": false, "approve": "session"},
    "results": []}
   ```
   It stores `ai_confirmations (id, secret_hash, token_id, user_id, vault_id, run_id, request_sha256, reasons, summary, status, created_at, expires_at = +120 s, decided_at, decided_by_client, used_at)` and sends the feed event `ai.confirm` to the user's own streams.
2. **A human decides from a session.** `GET /api/ai/confirmations` lists the user's pending ones; `POST /api/ai/confirmations/:id/approve` or `/deny`. Both need a session whose client kind is `web`, `apple` or `tui` — never an `lpk_` (`403 agent_forbidden`) and never a `cli` session (`403 confirmation_needs_app`): scripts do not stand in for a person.
3. The harness waits (`GET /api/ai/confirmations/:id` → `{status: pending|approved|denied|expired|used}`, polled at ≤ 1/s) and re-sends the **same** request with `confirm_token`. The server redeems it only if: the secret matches, the confirmation belongs to this token, the request hash (canonical body without `idempotency_key` and `confirm_token`) matches, the status is `approved`, it has not expired and was never used. Redemption marks it used atomically; then the request runs normally. The check runs after the idempotency lookup (`SPEC-OPS` §10.4): re-sending an applied request with the same `idempotency_key` replays the stored response without asking again.
4. Otherwise: `pending` → `409 confirmation_pending`; `denied` → `403 confirmation_denied`; expired, used or mismatched → a fresh `409 needs_confirmation`.

Audit: `ai.confirm.request`, `ai.confirm.approve`, `ai.confirm.deny` (ids, op names, reasons; never text).

### 6.4 Why a session, and not the MCP client's own approval (Claude Code over stdio)

- Claude Code's tool-approval prompt is configured by the user and the environment (allow-always, project allowlists, `--dangerously-skip-permissions`), and `lumi mcp` cannot see whether a person answered it. MCP elicitation is answered by a person, but the answer reaches only `lumi mcp`, which holds only the `lpk_`; anything `lumi mcp` can send, anything holding the `lpk_` can send — including a model that runs `curl` through its Bash tool. So neither is proof of a human, and accepting either would let the `lpk_` approve itself.
- The approval therefore needs a **different credential class** (a session) presented by a client with a human UI. Primary channel: the Mac app or the web shows the `ai.confirm` dialog (the summary, the reasons, "Aprovar" / "Recusar"). Secondary: `lumi ai approve` in the TUI, which MUST read the decision from `/dev/tty` and refuse when stdin or `/dev/tty` is not an interactive terminal (an agent's shell tool has none).
- `lumi mcp` MUST NOT read `tokens.yaml` or any session to approve; it is a separate code path that only holds the `lpk_`. Its destructive tools are still annotated `destructiveHint: true`, so Claude Code asks first: a cheap first gate, not the guarantee.
- Residual risk, accepted: code already running as the user can read the TUI session file. The guarantee is against a prompt-injected model acting through MCP, not against a compromised account.

### 6.5 Changesets and revert

- Every applied agent request is a changeset (`SPEC-OPS` §12) carrying `agent_token_id` and `run_id`.
- "Desfazer alteração da IA": the user (any of their sessions) reverts with `POST /api/changesets/:id/revert`. An `lpk_` may revert only changesets it created; an agent revert needs no confirmation (it restores the state before the agent's own write, under the drift check) but counts toward the write limit. The revert origin is `<original origin>:revert` whoever reverts (`SPEC-OPS` §10.5), so the undo of an AI change is `ai:<runtime>:revert`; an agent revert passes the book gate (§3–§5) again.

## 7. Origins, feed, limits, audit

- Origin `ai:<runtime>` from the token (`SPEC-OPS` §10.5); never from the body. A session never yields `ai:*`.
- Feed event `ai.changeset` to every stream that can read the book: `{vault_id, changeset_id, origin, user_id, token_name, ops: [names], notes: [ids], reverts?, created_at}`. Clients use it for the activity list (`gs`), the AI presence peer and the "Desfazer alteração da IA" action.
- Feed event `ai.confirm` to the token owner's streams only: `{confirmation_id, vault_id, token_name, runtime, ops, notes, reasons, adds_remote_urls, expires_at}`.
- Rate limit: 60 write ops per minute per `lpk_` token, on top of the user and vault limits (`SPEC-OPS` §10.6). `429 rate_limited` + `Retry-After`.
- Audit (names and ids only): `agent_token.create`, `agent_token.revoke`, `ai_policy.set`, `ai_consent.set`, `ai_consent.delete`, `ai_consent.erase`, `ai.confirm.*`, and `note.op` with the agent origin, token id and run id.

## 8. Error codes

| Status | Code | When |
|---|---|---|
| 400 | `agent_run_required` | `lpk_` request without `Lumi-Agent-Run` |
| 401 | `unauthorized` / `token_expired` | unknown, revoked or expired `lpk_` |
| 403 | `agent_forbidden` | route outside §3.4, hard floor, book out of scope |
| 403 | `forbidden` | capability missing after the intersection |
| 403 | `ai_policy_off` / `ai_policy_read_only` | §4.1 |
| 403 | `ai_consent_required` / `ai_consent_denied` | §5 |
| 403 | `confirmation_denied` / `confirmation_needs_app` | §6.3 |
| 409 | `needs_confirmation` / `confirmation_pending` | §6.3 |
| 429 | `rate_limited` | §7 |

CLI exit codes follow `lumi-cli/1` (`SPEC-OPS` §13.1): every 403 above → 8, `needs_confirmation` / `confirmation_pending` → 9, `429` → 10.

## 9. Harness skills (R1 prompts, not server features)

`lumi mcp` exposes these as MCP prompts and tool descriptions generated next to the registry tools; the server knows nothing about them.

| Skill | What it does | Ops it uses |
|---|---|---|
| `summarize` | summary of a note, folder or book | `note.read`, `note.outline`, `search` |
| `ask` | answers from the books, every claim cited as `[[book/note#Lx-Ly]]` (1-based body lines, as `note.read` counts them) | `search`, `note.read` |
| `document` | writes or updates a doc note from code or notes | `note.create`, `note.append`, `note.meta.set` |
| `brainstorm` | ideas into a canvas or an outline | `canvas.create`, `canvas.node.add`, `canvas.edge.add`, `outline.add` |
| `plan_sprint` | a sprint from the backlog (`SPEC-PARTE2` Kanban, `lumi: sprint`) | `project.status`, `sprint.create`, `sprint.plan`, `card.move` |
| `write` | drafts prose into a note as additive ops | `note.append`, `note.edit`, `task.add` |

- Skills read before they write, use content addresses, retry once on `stale_address`, and never guess.
- Citations that do not resolve are dropped, never invented.

## 10. Data and LGPD

- Stored: token hashes and metadata, consents, confirmations (pending/decided, ids and op names only), runs (ids, taint flags), changesets (`SPEC-OPS` §12). Never prompts, model output or note text outside the changeset inverse.
- Retention: confirmations 7 days, runs 24 h idle, changesets 30 days, tokens until revoked or expired + 30 days.
- Erasure: all of it cascades with the user. Consents are exportable on their own and in the account export.

## 11. Web

The web never holds a model key and gets AI only through R4 (W3b). AI off leaves the bundle and the UI byte-identical (no empty panels, upsells or disabled buttons). The confirmation dialog and the banner are part of the shell, lazy-loaded only when the user has a token or a shared book has AI on.

## 12. Tests (conformance)

The server MUST test: every hard-floor and allowlist denial; the intersection math (role × scope × ceiling); book out of scope; the policy defaults (personal vs shared); consent precedence; confirmation single use, expiry, request binding and human-only redemption (`lpk_` and `cli` sessions refused); taint by shared read and by header; origin derivation; the per-token write limit; consent erase/export.

## 13. Not in 3.1

Remote HTTP MCP with OAuth 2.1 (deferred to 3.1 of the product); R4; embeddings; book admins reverting other members' AI changesets.

## 14. Status

| Piece | State |
|---|---|
| This spec | done (2026-12-02) |
| Server: tokens, policy, consents, confirmations, taint, limits, feed (WP 3.1) | done (`lumi-server`: `internal/agent`, migrations `0014_agent_tokens`, `0015_ai_policy`, `server/docs/AI.md`). Tested: every route of the API with a fully scoped token (only §3.4 passes), the intersection, policy defaults, consent precedence, confirmation single use / expiry / human-only decision, taint, origin, the per-token limit, consent erase/export; Postgres 16 store test; a live `curl` run against the binary; `scripts/e2e-ai.sh` (76 checks: Postgres 16 + server + `lumi ai` + `lumi mcp` over stdio, approval through a pty). Open: `ConfirmView` could carry `token_name`/`runtime`; revert drift is offset-based, so an unrelated earlier edit in the same note can make an agent revert `stale_address` |
| `lumi mcp` (WP 3.2) | done (`lumi-tui`): one tool per registry op (MCP alias names, read-only/destructive/idempotent annotations) plus `lumi_books`, `lumi_changes`, `lumi_undo`; resources and the six harness prompts; `--read-only`, `--book`; Bearer `lpk_` + `Lumi-Agent-Run` per process; never reads `tokens.yaml` once an `lpk_` is configured, and with no token bound books are refused (`--session` opts into the old fallback); `needs_confirmation` → progress/log notice, polls the confirmation ≤ 1/s, re-sends with `confirm_token` once (the token never reaches the model). go-sdk v1.4.1 (+2.6 MB); start ~16 ms, local read < 1 ms. Skill: `tui-client/docs/claude-code/skills/lumi/SKILL.md` |
| CLI `lumi ai` | done (`lumi-tui`): `token create/list/revoke` (lpk_ shown once, saved to `agent-tokens.yaml` 0600 on request, consent asked), `pending`, `approve`/`deny` (only with an interactive terminal, typing `sim`), `policy`, `consent list/set/erase/export` |
| Web control surface | done (`lumi-web`): Settings → IA e agentes (tokens, consents, export/erase, activity), book settings IA tab (policy for `vault.manage`), shared-book banner, non-blocking confirmation card (Enter never approves; Esc tucks it, never denies), owner toast "Desfazer alteração da IA"; all lazy chunks |
| Mac in-app AI (R2, WP 3.4) | done (`lumi-apple`, 2026-12-03): Ajustes → IA (off by default; Apple Intelligence preselected, Ollama on localhost only, BYO Anthropic key in the Keychain; availability in pt-BR; helpers title/tags, card summary, cards from text, sprint summary, one switch each, off). `ga` (editor visual, `gaa`, `gai{w,W,s,p}`, reader selection) → resumir / reescrever / traduzir / continuar / explicar / corrigir, streamed into an inline word diff, accept all / one hunk / reject hunk; accepting is one `ai:mac` local transaction on a local book (one undo step, minimal ranged edits); on a server note the accepted hunks go to the executor as `note.edit` with the Mac's `lpk_` (each span carries context until its `old_text` is unique, else `occurrence`; the server trims back to minimal ranged edits), so the server derives `ai:mac`, records a changeset and the toast offers "Desfazer alteração da IA" (never the WS session, which would record the person's own edit; offline, nothing is written and the proposal stays open). `gA` / `Space a a`: the conversation panel; registry 1.5.0 ops as tools (MCP aliases, `$defs` inlined, byte-stable; Foundation Models gets a 5-op compact list); ≤ 20 tool calls per run; every call shown; cancel at any time. Server books run tools with the Mac's own `lpk_` (runtime `mac`, provider = the chosen one, minted once with the session, Keychain), so the executor derives `ai:mac`, taints and asks for confirmation as §6; the pending confirmation is pushed into the Mac's confirmation overlay at once. Local books plan in-process; destructive writes wait for an inline click-only approval. Gate before any text leaves the editor: book ceiling (§4.1), sealed books on-device only (§4.3; the type is ready, sealed books do not exist in the client yet), consent per provider (§5: the ledger for server books, the device for local books). Foundation Models: no entitlement (ad-hoc signed, not sandboxed), `#if canImport` + `SystemLanguageModel.default.availability`, ~4k window handled by chunking (map-reduce for summaries), clipped tool results and trimmed history; guardrail/refusal/window errors → calm pt-BR. Anthropic: `claude-opus-5-5` (adaptive thinking, effort medium, server-side refusal fallback) for the panel, `claude-haiku-5-5` for `ga` and helpers; cached tool list. Tested with a deterministic provider (suggestion, chunking, tool loop, limit, gating, confirmation, policy/sealed/consent, wire formats) and offscreen renders. `Space a d/c/r` (2026-12-03): documentar (a `ga` proposal over the selection or the whole note), canvas (`canvas.create` beside the note, origin `ai:mac` on server books), revisar (the panel with read tools only). Open: not tried live against Apple Intelligence, Ollama or the Anthropic API; Writing Tools stays the system's |
| Mac control surface | done (`lumi-apple`): same surfaces in Settings and book settings; confirmation overlay (Aprovar click-only, armed after 0.8 s; Return/Enter/Space swallowed; Esc = Recusar), Dock badge + bounce in background, "Gravar para o lumi mcp" writes `agent-tokens.yaml` 0600 |
