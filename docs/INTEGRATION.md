# Building a second client or integrating a backend with lumi

- Status: guide (not normative). The specs it points to are normative; when this file and a spec disagree, the spec wins and this file is the bug.
- Audience: people building another lumi client (a mobile app, an editor plugin, a CLI) or a backend that reads and writes books on behalf of people or of an automation.
- Rule of this file: it is a map. It says which spec answers each question and lists the rules that are costly to learn by breaking them. It does not restate the specs' details, so it cannot drift from them. Follow the links.

Terms: a **book** is called `vault` in code and in the API. A **note** is a markdown file with optional YAML frontmatter. The server is `lumi-server`; this repo's `SPEC.md` is the data model and the API surface.

## 1. Start here

Read, in this order:

1. [`SPEC.md`](../SPEC.md): the v2 vault model, capabilities, the API surface list.
2. [`docs/CRDT-CLIENT-PROTOCOL.md`](CRDT-CLIENT-PROTOCOL.md): how any client touches note text. It is normative and has conformance vectors.
3. [`docs/SPEC-LIVROS.md`](SPEC-LIVROS.md): accounts, books, the SSE feed, `/changes`, the sync status states.
4. [`docs/SPEC-OPS.md`](SPEC-OPS.md): structured edits (tasks, boards, canvases, outlines) and the executor.
5. [`docs/SPEC-ENTERPRISE.md`](SPEC-ENTERPRISE.md) section 8 and sections 9, 11, 13 if the server you target has an organization, SSO or restricted folders.

A server with no organization, no identity provider and no folder rule behaves as it always did (SPEC-ENTERPRISE section 2). A client that supports only that case is valid, but it MUST NOT break when the extra fields and close codes of section 5 below start to appear.

`GET /api/info` is public and tells a client what it is talking to (name, version, protocol, registration, file size limit; with SSO configured also the password-login policy and the provider list). Call it before showing a sign-in screen.

## 2. Authentication: choose a credential

| Credential | For | Created by | Spec |
|---|---|---|---|
| User session (`X-Lumi-Token` or `Authorization: Bearer`) | Apps and CLIs acting as a person | `POST /api/auth/login`, SSO (browser redirect ending in a device-link redeem), the device flow for terminals, or a one-time device link between two clients on one machine | SPEC.md "Auth"; SPEC-ENTERPRISE sections 9, 11; SPEC-LIVROS (device links) |
| `lpk_` agent token (`Authorization: Bearer lpk_...` plus the `Lumi-Agent-Run` header) | Automations and AI runtimes that act on behalf of a person, with less power than that person | A person, from a session (`POST /api/agent-tokens`) | [`docs/SPEC-AI.md`](SPEC-AI.md) |
| Token exchange (`POST /api/auth/exchange`) | A trusted backend that already signed a person in through the server's OIDC provider and needs a short lumi session for that person | Two keys: the host operator sets `LUMI_TOKEN_EXCHANGE=on` (needs `LUMI_PUBLIC_BASE_URL`), and a server admin registers the backend as an exchange client under an enabled `oidc` provider | [`docs/SPEC-ENTERPRISE.md` §9.12](SPEC-ENTERPRISE.md); section 2.1 below |
| `lpa_` admin token / `lps_` admin session | Operating the server (not reading notes) | The host's terminal (`lumi-server token create`), or an admin password login to the panel | section 7 below |

Facts worth knowing before choosing:

- Sessions are stored hashed on the server, last 30 days and are revocable. SSO-rooted sessions have their own shorter TTL (SPEC-ENTERPRISE section 9.8).
- An `lpk_` token gets the intersection of the person's role, the token's scope and the book's `ai_policy`, over a default-deny route allowlist (SPEC-AI section 3.4). It never reaches members, roles, invites, `vault.manage` or the admin API. Destructive or tainted writes wait for a person to approve from a session (SPEC-AI section 6). A backend that wants unattended writes as itself should use an `lpk_`, not a borrowed session.
- Per-vault capabilities are checked in every handler. A credential can have fewer capabilities than the person it acts for, never more.
- WebSocket upgrades authenticate with a single-use ticket, not with the session token (section 3.3).
- A browser client sends `Origin`; it MUST be on the server's `LUMI_ALLOWED_ORIGINS`. Native clients send none and are gated by the ticket.
- Lock-out: 10 wrong passwords lock an account for a while. Do not retry a login in a loop.

### 2.1 Token exchange for a trusted backend

Off by default and invisible when off: until both keys below hold, `POST /api/auth/exchange` answers `404 {"error":"not_found"}`, the same as a server that never had the feature.

- **Turning it on.** The operator sets `LUMI_TOKEN_EXCHANGE=on` in the server environment (any value other than `on` or `off` refuses boot; `on` without `LUMI_PUBLIC_BASE_URL` refuses boot, because that URL is the audience of the client assertion). Then a server admin, with step-up, sets `exchange_audiences` in the `oidc` provider's `config` and creates an exchange client with `POST /admin/v1/providers/{id}/exchange-clients`, adding its public key with `POST …/exchange-clients/{cid}/keys`. An env flag alone does nothing, and the panel alone cannot enable it.
- **The permission your backend needs at the provider.** Signing people in is not enough: a token from the sign-in scopes (`openid`, `profile`, `email`), or one for another API, is refused (`bad_audience`). The backend must obtain, **for the signed-in person** (a delegated token, never an app-only one), an access token whose **audience is lumi**:
  - lumi is registered at the provider as an API of its own, with one delegated permission for this purpose (for example `lumi.exchange`). Its identifier goes in `exchange_audiences`, and the permission in the client's `required_scope`.
  - Your backend's application is granted that permission, usually with an administrator's consent, and asks for it as a scope of lumi's API. Its application id goes in `allowed_azp`.
  - With Microsoft Entra, lumi's API registration issues version 2 access tokens (a version 1 token fails `bad_issuer`). For accounts created through the exchange it also adds the optional claims `acct` and, where possible, `email` with `xms_edov`.
  - The token must have exactly one audience, be recent (15 minutes by default) and not have been used here before: ask the provider for a fresh one for each exchange.
- **The call.** Form-encoded or JSON body: `grant_type=urn:ietf:params:oauth:grant-type:token-exchange`, the provider's access token as `subject_token` (an access token, never an ID token), `client_id` (the client slug) and a `private_key_jwt` `client_assertion` signed by the backend (RS256 or ES256, audience `<LUMI_PUBLIC_BASE_URL>/api/auth/exchange`, single-use `jti`). Server-to-server only: a request with an `Origin` header is refused.
- **The result.** `200` with `access_token` (a normal lumi session, used as `Authorization: Bearer`), `expires_in` and `user`. It does not slide, is not refreshable and each provider token can be exchanged once. Errors use the OAuth shape `{"error","reason"}`.
- **People without an account** (specified, not built). By default the exchange answers `not_linked` for somebody lumi does not know. An admin may set `provision` on the client; then:
  - Your backend shows the operator's privacy notice. When the person accepts, the acceptance goes **inside the signed `client_assertion`**, as claims, never as fields of the body: `lumi_privacy_version`, `lumi_accepted_at` (RFC 3339 with a zone, at most 24 hours old), `lumi_tos_version` where the server has terms, and `lumi_subject_token_sha256` (base64url without padding of the SHA-256 of the `subject_token` you send).
  - On `notice_required` or `notice_version_outdated`, show the current notice and call again with a **new** provider token and a new assertion.
  - On `not_linked`, ask the person to sign in to lumi once. Do not guess why.
  - Never send a name or an email: they are not read.
  - Show the person where to sign in to lumi. The same provider account opens the same lumi account there, and exporting and erasing their data happen there.
  - SPEC-ENTERPRISE §9.12.11, with "What the person sees".
- **What the session cannot do.** It is limited to book work as that person, over a default-deny route list. Everything that changes how the person signs in, mints credentials (`lpk_`, `lpc_`, device links), approves devices or AI writes, exports or erases data, or needs a step-up answers `403 exchange_forbidden`. Server admins cannot be exchanged. Removing a key or disabling the client ends its sessions within 5 seconds.
- Exchange clients are managed only through the admin API (section 7). Details, error reasons and the vectors (`spec/vectors/sso/exchange.json`): SPEC-ENTERPRISE §9.12.

## 3. Reading and writing

### 3.1 REST notes

The list, create, read, rename/move and delete routes are in SPEC.md "API surface" under `/api/vaults/:vault/notes`. The TUI-style whole-text path is `GET .../notes/:id/snapshot` plus `POST .../notes/:id/diff`: the client sends the text it started from and the text it ends with, and the server merges three-way (CRDT protocol sections 3.2 and 7). Use it only when your client cannot hold a live document (an `$EDITOR`-style flow). It has no stale detection and no op audit, so it is the wrong tool for structured edits (next section).

Plain markdown files with no frontmatter are valid. Saving preserves the on-disk format; add frontmatter only when the user asks for metadata. The note format and the pinned markdown dialect are in CLAUDE.md "Note Format" and [`docs/SPEC-LFM.md`](SPEC-LFM.md).

The UI-free LFM helpers (frontmatter split, transclusion fragments and expansion, embed parameters, the task status registry and checkbox parser) ship as the TypeScript package `@lumi/lfm` in `web-client/packages/lfm` (ESM, typed, no DOM), checked against `spec/vectors/transclusion` and `spec/vectors/taskstatus`; see its README. Not yet published to a registry.

### 3.2 The ops executor

For structured changes (toggle a task, move a card, edit a canvas, plan a sprint) a headless caller MUST use `POST /api/vaults/:vault/ops`, not `/diff` (CRDT protocol section 14.4, SPEC-OPS section 10). It takes a batch of registry ops, each addressed by content (hash) rather than by position, so a stale address fails with `409 stale_address` or `409 ambiguous` instead of corrupting anything. Retries carry an idempotency key. Every call records a changeset you can revert with `POST /api/changesets/:id/revert`. The registry (`spec/ops/registry.json`) lists every op with its arguments and required capabilities. The current registry is `1.13.0`; it includes `issue.link.add` and `issue.link.remove` (issue links) and the read ops `cycle.summary` and `cycle.report`. Server-side notes are in `server/docs/OPS.md`.

A live client does not call the executor for edits to a note it has open: it runs the same planners locally and applies the result in one transaction (CRDT protocol section 14.3). If you port the planners, they MUST pass the ops vectors (section 8).

### 3.3 Live editing

Live editing is Yjs over WebSocket. The whole protocol is the CRDT client protocol; the parts people get wrong:

1. Mint a ticket: `POST /api/vaults/:vault/notes/:id/ws-ticket`, body `{"mode":"edit"|"read"}` (default edit). The ticket is single-use, valid 30 seconds, and goes in the WebSocket URL as `?ticket=`. A read ticket needs only `note.read`. `?token=` is deprecated. See CRDT protocol section 2.4.
2. **Join empty.** Start from an empty document, connect, and allow editing only after the first SyncStep2. Show the REST body read-only until then. Never write the note text into a document you have not synced (CRDT protocol section 0, rules 1 and 2).
3. **Ranged ops only.** Turn each local edit into the smallest delete and insert ranges, applied to the current text in one transaction. Never delete-all-then-insert-all (rule 3, section 3).
4. **One replica per note**, kept across reconnects. If you must recreate it, recreate it empty and join again (rule 4).
5. **Lineage.** The ticket response carries `crdt_epoch`. Compare it with the epoch your persisted replica was synced under on every connect. If it differs, never merge: the local text becomes a conflict copy and you start empty (CRDT protocol section 12.5).
6. **Close codes** are part of the contract (CRDT protocol section 5): `4401` sign in again; `4403` read-only state (a `read_only` reason on a read socket is terminal); `4404` note deleted; `4410 access_lost` drop everything for this note and stop (section 5 below); `1012 mirror_rebuild` rejoin with the same epoch; `4409` is client-side only. Do not loop on the terminal ones.
7. Read-only sockets (viewers, mirror books) join empty and never send a document-changing update; the server closes them with `4403 read_only` if they do.
8. The server caps concurrent sockets per user (default 32, close `1008`).

A client that cannot run a CRDT (TUI, scripts) uses REST plus the three-way `/diff` with a stored base, and checks the epoch before every push (CRDT protocol section 7).

### 3.4 Feed and catch-up

- `GET /api/events` is an SSE stream per account (Bearer only). Events: `hello`, `vault.head`, `vault.access`, `vault.updated`, `vault.revoked`, `session.ended`, `reconnect`; a ping every 25 seconds. Semantics are in SPEC-LIVROS section 3.3.
- On a changed head, call `GET /api/vaults/:vault/changes?after=N&limit=...`. It returns changed notes, `deleted` entries, changed attachments, the new head and `more`. `410 resync_required` means a full resync from `GET .../notes`.
- Treat the feed as a hint and `/changes` as the truth. Persist the cursor per book and account.
- `GET .../notes/:id/state-vector` is the cheap acknowledgement and lineage probe (CRDT protocol section 12.4).
- The feed never carries file paths or note content.

### 3.5 Files (attachments)

`PUT`, `GET` (also `HEAD`, `Range`, `ETag`), `DELETE` on `/api/vaults/:vault/files/*path`, and `GET /api/vaults/:vault/files?prefix=` to list. Uploads are raw bytes, session-only (an `lpk_` cannot upload), limited by `LUMI_MAX_FILE_MB` (published in `/api/info`), and types are an allowlist. Details: SPEC.md "Files" and `server/docs/FILES.md`. Changes appear in `/changes` under `files`.

### 3.6 Webhooks and events

Contract: [`docs/SPEC-EVENTS.md`](SPEC-EVENTS.md) (normative). Use this instead of polling `/changes` when a backend must react to book activity. The feed and `/changes` are for sync; events carry a type and ids and are durable.

- **Turn on.** The operator sets `LUMI_WEBHOOKS_ENABLED=true` (default `false`; off, the webhook routes answer `404`). `LUMI_SECRET_KEY` must be set, or creating a subscription answers `409 secret_key_missing`. Destinations on private networks need the operator's `LUMI_WEBHOOK_ALLOW` list; otherwise only public https hosts work (`422 destination_blocked`).
- **Subscribe.** `POST /api/vaults/:vault/webhooks` with a user session (never an `lpk_`), the `webhook.manage` capability (seeded on book Admins) and a fresh step-up. Body: `url`, `types` (default `["note.*","issue.changed"]`), optional `filter` (`prefix`, `kinds`). The response shows the signing secret once, as `whsec_<base64>`. Before saving, the server sends a `webhook.ping` with a `challenge`; your endpoint must answer 2xx with a body that contains it, or creation fails with `422 endpoint_unverified`. Other routes under `/api/vaults/:vault/webhooks`: `GET`, `GET/PATCH/DELETE /:id`, `POST /:id/rotate`, `/:id/test`, `/:id/redrive`, `GET /:id/deliveries`, `POST /:id/deliveries/:did/redeliver`. Limits: 10 subscriptions per book.
- **Ids only.** v1 payloads hold the event type, ids, `sub_seq`, the actor id, the origin and the names of changed fields. Never a path, a title, a property value or note text. To read content, call the API with your own credential. Ignore unknown fields and types.
- **Verify every delivery** (Standard Webhooks). Headers `webhook-id`, `webhook-timestamp`, `webhook-signature` (`v1,<base64 HMAC-SHA256>` over `id.timestamp.body` with the decoded secret). Reject a timestamp more than 5 minutes off and dedupe on `webhook-id`. During a secret rotation (`POST …/rotate`, overlap 1 hour to 7 days, default 24 hours) the header carries two signatures separated by a space; accept either. The reference verifier is `Verify` in `spec/go/events`, with vectors in `spec/vectors/events`.
- **Delivery guarantee.** At least once, so handle duplicates. A failing delivery is retried with growing waits (12 attempts over about 72 hours), then becomes a dead letter you can redrive. `sub_seq` is gapless per subscription; a gap means a delivery is still retrying or dead. Answer `410` to end the subscription. A subscription failing for 5 days is disabled (`failing`), and one whose owner loses access is disabled (`owner_lost_access`).
- **Pull API.** `GET /api/vaults/:vault/events?after=N&limit=` (needs `note.read`; a session or an `lpk_` with read scope may call it) returns `{events, head, more}` by `seq`. `410 resync_required` means your cursor is older than the log (retention `LUMI_EVENTS_RETENTION`, 30 days by default); `409 events_disabled` means the book's log is off (`PUT /api/vaults/:vault/event-log` turns it on). A book with no subscription and no pull log records nothing.
- **Agents.** An `lpk_` may pull but never creates, changes or redrives a subscription: a webhook is a standing outbound channel.
- **Restricted folders are never delivered**, not even as ids, and everything else is filtered at delivery time by the owner's current view.
- Operators see and stop subscriptions through `/admin/v1/webhooks…` (list, stats, pause, resume, disable, delete); the admin view shows the host, never the URL or secret.

## 4. Books, accounts and federation (what a client stores)

- A client holds many accounts, keyed by `(server_url, username)`, each with many books. A federated book binds to its home server by default. The shared on-disk config and the seven sync states are in SPEC-LIVROS; the status reducer has vectors.
- Between organizations, servers can trust each other once (federation v2, SPEC-ENTERPRISE §14): an admin approves a peer by comparing key fingerprints out of band (`/admin/v1/trusted-servers`, `…/repin`, `GET /admin/v1/federation/health`). A client sees nothing new except that remote users and groups may appear as `name@server` in access lists.
- One-way mirrors and read-only live views are in [`docs/SPEC-ESPELHO-SELADO.md`](SPEC-ESPELHO-SELADO.md). On a mirror, every write answers `403 mirror_read_only`; the book reports `"mirror": true`.
- Anonymous reading of publish mirrors: `GET /api/public/books/:slug[/notes/:id]`. No token, no cookies.

## 5. Access control a client must honour

This section exists because an access-control bug in a client leaks content. SPEC-ENTERPRISE section 8 is normative; this is the checklist.

A restricted folder hides notes from people who lack a level on its path. The server enforces it on every route. A client must also behave correctly when content disappears:

- **Close `4410 access_lost`** (a note became hidden): terminal. Drop the document and its offline replica. Do not create a "conflito offline" copy. Do not offer the text for export. Do not reconnect. Show that access was lost. Losing the whole book is `4403` / `vault.revoked`.
- **`/changes` `deleted` entries carry a `reason`**: `deleted`, `hidden` or `rekeyed` (with `new_id`). Before you turn unsent edits for a note that answers `404` or `4404` into a conflict copy, read `/changes` from your cursor. Copy only for `deleted`. `hidden` drops the replica without a copy. `rekeyed` renames the replica to `new_id` and reopens it. An unknown reason reads as `hidden`. When the reason cannot be read (a `410`, a network error), do not copy.
- **A hidden note looks like a missing one** (`404 note_not_found`, byte-identical). Do not use a `404` to infer deletion without the check above.
- **Opaque ids**: a note entering a restricted folder is re-keyed. Follow `new_id`; do not assume ids are stable across a classification change.
- **`vault.updated` with `fields: ["folders"]`**: resync the book from `GET .../notes`. For every note that is no longer in the result, take its replica, base, cached body and index entry out of use at once. If a `/changes` entry newer than the last change you saw of the note explains it, act on its `reason`. Otherwise withhold the note: keep it, but do not show, search, export or send it, and count it without a title, until the server lists it or says why (CRDT protocol section 12.6.1).
- **Folder rename goes through the route.** For any folder move that touches a restricted folder, call `POST /api/vaults/:vault/folders/rename {from, to}`. Renaming note by note moves notes out of their rule and is refused (`folder_declassify`). Fall back to note-by-note only when `GET .../folders` itself is missing (an older server). Error codes are in SPEC-ENTERPRISE section 8.9.
- **Access loss wipes offline data with no export offer** (LGPD): on `vault.revoked` with a reason other than `deleted`, on `session.ended`, on sign-out, and on `4410`, delete the replicas for the scope that lost access. Do not offer an export of text the person can no longer see.
- **Effective role**: read the `access` payload on a book (kind, group, level, `via`) instead of guessing from membership. A missing `access` means direct membership. Read-only books and mirror books clamp to read.
- A server with restricted folders MUST NOT be used by a client that does not handle `4410` and `reason`: older builds reconnect on `4410` and copy on `404`.

## 6. Failure modes of the server you should expect

- `401 invalid_credentials` is generic on purpose (no policy or account oracle). `423 account_locked` appears only for the right password during a lock.
- `403 session_required` for an `lpk_` or an `lpa_` on routes that need a person.
- `409 needs_confirmation` for an agent write that waits for a person.
- Errors are JSON with a stable `error` code. Codes are never translated; show your own copy for them. The code lists live next to each spec section.

## 7. The admin API

For operating the server, not for reading notes. Base `/admin/v1`, on a separate listener (`LUMI_ADMIN_ADDR`), authenticated with `Authorization: Bearer lpa_...` (a token minted only by `lumi-server token create` on the host) or `Bearer lps_...` (an admin session from `POST /admin/v1/session` with a server admin's username and password, 12 hours at most).

- Routes, payloads and errors: `server/docs/ADMIN.md` (pt-BR) and, for the organization, groups, providers and folder rules, SPEC-ENTERPRISE sections 15 and 16.
- **Step-up**: privilege-changing calls (provider changes, grants with sweeping roles, folder rules, policy changes, MFA reset) need a fresh step-up, `POST /admin/v1/step-up` from an `lps_` session. An `lpa_` token cannot step up. SPEC-ENTERPRISE section 15.2 lists the calls.
- Some changes need a person: a call that could give the actor access (group membership, grants, self-add) answers `403 session_required` to an `lpa_`.
- Every call is audited. Treat the admin listener as internal: never publish it to the internet.
- **OpenAPI**: `server/docs/openapi/admin-v1.yaml` (OpenAPI 3.1). It covers every `/admin/v1` route, `GET /admin/healthz` and the public `/api` organization, group, grant, restricted-folder and step-up routes an admin client uses with a user session. Per operation it gives auth, body, response, every error code and `x-lumi-step-up` where a fresh step-up is required (`428 step_up_required`). It is held to the code by tests (section 9). `server/docs/ADMIN.md` (pt-BR) is the prose reference.
- Areas the admin API now covers beyond users, vaults, sessions and federations: organization, groups and grants; identity providers and exchange clients; MFA reset and step-up; audit export and retention; restricted-folder rules, including writes by an admin (`PUT /vaults/{id}/folders`, SPEC-ENTERPRISE §8.9: an admin creates rules, never reads note paths and never overrides folder managers); trusted servers and federation health; webhooks.

The panel in `web-client/admin` is itself a client of this API (a BFF: the credential stays in the panel's server process). It is a good reference implementation.

## 8. Conformance

`spec/` (the `lumi-spec` repo, a submodule here) holds the machine-readable contracts. A second client MUST run, in CI, the vector families for what it implements:

- `spec/vectors/crdt`: always, for any client that edits text. Its README says how to run it.
- `spec/ops/vectors` and `spec/ops/registry.json`: for any client that plans ops locally (CRDT protocol section 14.7 requires it).
- `spec/vectors/bookstatus`, `spec/vectors/canvas`, `spec/vectors/kanban`, `spec/vectors/lfm` (renderers), `spec/vectors/taskstatus`, `spec/vectors/dates`, `spec/vectors/links`, `spec/vectors/transclusion`: for each feature you ship.
- `spec/vectors/access`: if you compute effective access client-side.
- `spec/vectors/keymap` and the other UI families: only for a full lumi UI client; see `spec/README.md` for the table of families and their consumers.
- `spec/vectors/sso` and `spec/vectors/device-flow`: server-side and TUI consumers; a client that implements the device flow should run the latter.

`spec/README.md` is the index. A vector failure is a bug in the client, not in the vector, unless the spec text says otherwise.

## 9. Versioning and stability

- **Pin released versions.** The monorepo is tagged `vX.Y.Z`; each release lists the exact submodule versions that work together. Pin to a tag, never to `main`.
- **Read the release notes** before upgrading a server or a client. New server fields and close codes are additive, but the notes say which client behaviour a server feature depends on (for example, restricted folders need clients that handle `4410`).
- **Ops registry**: contract `lumi-ops/1`; the registry has a semver `version`; an op's own `version` is bumped only when its semantics change incompatibly, and adding an optional argument is not a bump (SPEC-OPS section 3). Send optional fields only when needed: older servers refuse unknown fields in a request.
- **Admin API contract (`/admin/v1`).** Stable within v1; the OpenAPI file is the contract.
  - Additive changes only: new routes, new optional request fields, new response fields, and new error codes on a status that is already documented. Clients ignore unknown response fields and treat an unknown error code by its HTTP status.
  - Never inside v1: removing or renaming a route, field or error code; changing a field's type or meaning; making an optional field required; changing the status of a documented response. A fix that brings the code back to the documented contract is not a break.
  - A removal or incompatible change ships as `/admin/v2`. The old route or field carries a `Deprecation` header (and `Sunset` when dated) for at least one release before it goes, and the release notes say so.
  - Every contract change updates `server/docs/openapi/admin-v1.yaml` in the same commit. `server/internal/admin/openapi_drift_test.go` walks the Fiber route tables and fails on a route that is registered but not documented or documented but not registered. The only exception is an operation tagged `x-lumi-pending-merge`, documented ahead of a merge. A second test (`openapi_samples_test.go`) validates the responses of the handler tests against the schemas.
  - The public routes in the same file follow the same rule. The rest of the public `/api` follows the additive rule of the next bullet but has no machine-checked contract.
- **Responses**: ignore fields and event types you do not know. Treat an unknown `reason`, `kind` or close code conservatively (as the specs say per case).
- **Unconfigured features are invisible** (SPEC-ENTERPRISE section 2). Do not require an organization, SSO or MFA to be present.
- `GET /api/info` returns a `protocol` number and the server `version`. Log both in bug reports.
- Not promised: the exact text of error messages, the order of keys in JSON, internal ids' format beyond what a spec says, and anything marked "draft" or "reserved" in a spec.

## 10. What a client must never do

Collected from the specs. Each is a bug that has cost data, or a privacy or security incident.

Text and sync:
- Never write note text into a document you did not first sync from the server (it merges in as a second copy). Never "seed" a document.
- Never send replace-all edits (delete everything, insert everything). Always minimal ranged ops, in one transaction.
- Never merge a replica or a base into a different `crdt_epoch`. Make a conflict copy instead (only when the reason allows it).
- Never keep a separate pending-edit queue next to the document: the document is the queue.
- Never send bare text for the server to diff against its current state (last-writer-wins). Diff base to edited text locally and send that.
- Never use `/diff` for structured edits; use the executor (headless) or the planners (live).
- Never accept an origin from user input; the server derives it from the credential.
- Never reuse the same ticket, or put the session token in a WebSocket URL.
- Never loop-reconnect on a terminal close (`4401`, `4403`, `4404`, `4410`).

Access and privacy:
- Never cache, index, preview, export or keep offline content after `4410`, `vault.revoked`, `session.ended` or sign-out. Never offer an export of content the person lost access to.
- Never create a "conflito offline" copy for a note that was hidden or whose reason you could not read.
- Never rename a restricted folder note by note.
- Never show an admin or a group the content of a personal book: admins see its metadata only.
- Never put secrets, tokens, codes or `state` in logs, URLs after a callback, or the Referer.
- Never fetch third-party URLs on the person's behalf from the client: no link unfurling, no title lookups, no status badges. The one allowed exception is site icons, asked for only after the person has followed a link to that exact host on this device (never because a note is drawn), and they go through the server's `GET /api/favicons/:host` proxy so the client never contacts the third-party site (SPEC-LFM and SPEC-PROJECTS state this; `server/docs/FAVICONS.md`).
- Never write `[[wikilinks]]` unless the book's `link_format` setting says so; lumi reads them from other tools but writes standard markdown links (SPEC-OPS `link_style`).
- Never let an agent credential approve its own destructive write, or an `lpa_` token stand in for a person.
- Never use the admin API from an end-user client.

Operations:
- Never run against a server's database or books directory directly; the server mirrors files and the CRDT, and an external edit is diff-merged by the file watcher only as a fallback.
- Never expose the admin listener or the metrics listener to the internet.

## 11. Items not verified

- The exact setting name `link_format` for wikilink writing follows SPEC-OPS and was not checked in each client.
- The exact event payloads of `GET /api/events` and the full close-code table are in SPEC-LIVROS and CRDT protocol section 5; this file lists them by name only.
- SPEC-EVENTS describes org subscriptions (`/admin/v1/org/webhooks`) and a TUI `lumi webhooks listen` test tool. Neither route nor command was found in the code on this date, so this guide does not promise them. Book subscriptions, the pull API and the admin routes in section 3.6 were checked against the server routes.
- Seven token-exchange admin operations in the OpenAPI file still carry `x-lumi-pending-merge: exchange-clients` although the routes are registered; the tag is stale and the drift test cannot tell.

Resolved since the previous version: the OpenAPI file exists (section 7), and token exchange is documented from the server code (section 2.1).
