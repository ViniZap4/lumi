# Durable book events and outbound webhooks (SPEC-EVENTS, LUMI-347)

Status: **normative**, 2026-12-17 (**spec ready**; implementation status in §16). The owner decided the open questions
on 2026-12-17 (§14): restricted folders are never delivered, v1 has **no `content` scope** (ids only), the wire format
is Standard Webhooks, and agent tokens cannot subscribe. Conformance: the vectors family `spec/vectors/events` and the
Go reference `spec/go/events` (stdlib only). It touches SPEC-LIVROS §3 (feed), SPEC-ENTERPRISE §1.4 (threats), §8.5
(a new surface row) and §15 (admin), SPEC-AI §3.4 (hard floor), and `server/docs/ADMIN.md`.

## 0. TL;DR

1. **A new durable per-book event log, `book_events`, written as a transactional outbox** in the same transaction as
   the change. `/changes` is not reused as the log: it is a *state* log (the latest row per note, content bumps
   coalesced, no comments, no changesets, no event types), which is right for sync and wrong for integrations. The two
   share the per-book head lock, and `/changes` is unchanged.
2. **Zero cost for books with no subscription.** The outbox row is written only while the book has an active
   subscription or the pull API is enabled for it (a cached per-book flag).
3. **Events carry ids, never content.** Payloads hold the event type, ids, `seq`, actor id, origin and the names of
   changed fields. v1 has one scope, `ids`: no path, title, frontmatter value or body is ever sent. An integration that
   needs content calls back through the API with its own credential (owner decision, §14 Q2). A `content` scope is
   reserved for a later version (§2.3).
4. **Outbound webhooks** are signed with the Standard Webhooks scheme: HMAC-SHA256 over `id.timestamp.body`, headers
   `webhook-id`, `webhook-timestamp`, `webhook-signature`. Rotation keeps both signatures for an overlap window, the
   receiver's replay window is 5 minutes, and each event has a stable id for dedupe.
5. **Delivery** is at least once: exponential backoff with full jitter for up to 72 h, then a dead-letter state with
   redrive. Each subscription has its own gapless `sub_seq`, so book-level gaps (hidden activity) never show.
6. **The destination guard** reuses the favicon proxy's rules: public addresses only, the host vetted at dial time,
   pinned IP, no redirects, https only. Private destinations need the operator's allow-list (CIDR or host), which the
   org can narrow further.
7. **Restricted folders are never delivered in v1**, not even ids (as for copies, publish and federation until E6).
   Everything else is filtered **at delivery time** by the subscription owner's current view.
8. **Who can subscribe:** book Admins (new capability `webhook.manage`, seeded on Admin only), with step-up. Org admins
   may create **org subscriptions to admin-domain metadata only** (books, groups, grants), never content events.
   **Agent tokens: no.** `webhook.manage` joins the SPEC-AI hard floor, because a webhook is a standing exfiltration
   channel.
9. **LGPD:** the log is kept 30 days (it follows the tombstone floor) and deliveries and dead letters 14 days. Payloads
   are rendered at delivery time, never stored. Erasure scrubs the actor and paths and emits `actor.erased` so that
   receivers can scrub too.

## 1. Why not just `/changes` and SSE

| Need | SSE `GET /api/events` | `/changes` | New log |
|---|---|---|---|
| Survives the receiver being offline for hours | no (no replay) | yes, as latest state | yes (30 days) |
| Event types (created vs moved vs deleted, changeset, comment, issue field change) | partial, ids only, `vault.head` carries nothing | no (one row per note, latest wins) | yes |
| Server-to-server push, no open connection | no | no | yes (webhook) |
| Order and gap detection per consumer | per stream | `seq` with gaps (hidden notes, R2) | per-subscription `sub_seq`, gapless |
| Cost on books nobody integrates | none | none | none (flag) |

`/changes` and the feed stay as they are. Sync never reads the new log.

## 2. The event log

### 2.1 Writing

- `vault_heads` gains `event_seq` and `event_floor`. Every logged event takes `UPDATE vault_heads SET event_seq =
  event_seq + 1 … RETURNING event_seq` **in the transaction of the change**: the same row lock note writes already
  take, so commit order equals `event_seq` order and there is no new contention point.
- Paths that log events: the note service (create, PATCH move/rename, delete, copy-in), the content coalescer,
  attachments (`PUT`/`DELETE …/files/*`), the ops executor (changeset applied or reverted), comments
  (SPEC-QUADRO-VIVO §10), vault changes (rename, kind, settings fields, delete), membership (ids only), and federation
  apply on a follower (events are local to the server where the change is applied; each server has its own log).
- **Coalescing content:** the hub's content coalescer already bumps at most once per second per note. The log takes
  `note.updated` at most **once per note per 30 s** (`LUMI_EVENTS_CONTENT_COALESCE`, 10 s–5 min). The event carries
  the note's `change_seq` at that moment. A burst of typing gives one event per 30 s, never one per keystroke.
- **Derived events** (`issue.changed`): a deriver reads the logged `note.*` events for notes of an indexed kind, syncs
  the issue index (incremental, ≤ 5 ms per change, already built), compares the old and new raw rows and appends
  `issue.changed {fields}` with its own `event_seq`. It runs only while a subscription wants `issue.*`.
- **Only while needed:** `vaults.events_enabled` (a cached boolean) is true while the book has a subscription that is
  not `disabled`, or an org subscription covers it. When it is false, nothing is written. The pull API (§5) does not
  turn logging on by itself (it would make every book pay). A book Admin turns it on in Integrations ("Registro de
  eventos" / "Event log"), and it starts from that point (the first pull after enabling gets `head` and no history).

### 2.2 Row

`book_events(vault_id, seq, type, note_id, new_note_id, path_at, kind, actor_id, origin, changeset_id, fields text[],
created_at)`:
- `path_at` is the note's path **at event time**. It is used only for filtering (restricted prefixes, subscription
  prefix filters). It is never sent.
- `fields` holds frontmatter **key names** only, never values.
- No title, no body, no value is stored in the log.

### 2.3 Types (v1)

| Type | Data |
|---|---|
| `note.created` | `note_id`, `kind` (`lumi:` kind or `note`, `canvas`) |
| `note.updated` | `note_id`, `change_seq`, `fields` (frontmatter keys changed; `body` when the text changed) |
| `note.moved` | `note_id` |
| `note.deleted` | `note_id`, `reason` (`deleted`, `hidden`, `rekeyed`), `new_id` (only for `rekeyed` and only when visible) |
| `file.put` / `file.deleted` | `file_ref` (opaque, stable per book and path: `fref_` + 26 base32 chars of HMAC-SHA256(server key, vault ‖ path)), `size` |
| `changeset.applied` / `changeset.reverted` | `changeset_id`, `ops` (op names), `origin` (`op:*`, `ai:*`, `user`), `note_ids` |
| `comment.added` | `note_id`, `comment_id`, `re?`, `author_id` (the comment text is never sent; the receiver reads it through the API) |
| `issue.changed` | `note_id`, `kind` (`issue`, `project`, `cycle`, `release`), `key` (issues), `fields` |
| `vault.updated` | `fields` (`name`, `kind`, `settings`, `folders`) |
| `vault.deleted` | (none); the last event of the book, after which its subscriptions are deleted |
| `actor.erased` | `actor_id` (LGPD, §10) |
| `webhook.ping` | `challenge` (verification and the "Testar" button) |

Org subscriptions (metadata only, §6.2) get: `book.created`, `book.deleted`, `book.kind_changed`, `grant.changed`,
`group.changed`, `member.changed` (ids only, never book names of personal books: SPEC-ENTERPRISE §7.1).

- **Reserved: a `content` scope** (not in v1, §14 Q2). If a later version adds it, it is off by default, adds only the
  path, title and an allow-list of issue frontmatter values (never user property keys, never a body), can be forbidden
  by org policy, and needs its own owner decision. Receivers must ignore unknown fields, so adding it is not breaking.
- The envelope (canonical JSON, keys sorted, no insignificant whitespace):

```json
{"id": "evt_01JF8X3K2M9Q7R4T6V8W0Y2Z4A", "type": "issue.changed", "version": 1,
 "book": "7c1e…", "sub_seq": 1842, "seq": 99120, "occurred_at": "2026-12-17T21:04:05Z",
 "actor": "3f9a…", "origin": "user",
 "data": {"note_id": "lumi-41", "kind": "issue", "key": "LUMI-41", "fields": ["status", "closed_at", "trail"]}}
```

- `seq` is the book `event_seq`. It is sent only in the pull API, where it is the cursor. In webhooks it is omitted
  and `sub_seq` is the order (gapless per subscription, §7.4). `id` is a ULID minted when the event is logged, the same
  for every subscription.
- Unknown fields and types must be ignored by receivers (`version` is the envelope version).

## 3. Subscriptions

| Field | |
|---|---|
| `url` | https, ≤ 2048 bytes, no userinfo, no fragment; stored encrypted (it may hold a token in its path or query); the admin view shows the host and a masked path |
| `types` | a subset of §2.3 (glob `note.*` allowed); default `["note.*", "issue.changed"]` |
| `filter` | optional `prefix` (book-relative folder) and `kinds` (`lumi:` kinds) |
| `scope` | `ids` (the only v1 value; anything else is `422 invalid_scope`) |
| `secret` | 32 random bytes shown once as `whsec_<base64>`; stored with secretbox (`LUMI_SECRET_KEY`, AAD = table, row, column); without the key, creation is refused with `409 secret_key_missing` (fail closed, as SSO) |
| `owner` | the creating user; events are filtered by the owner's view at delivery time |
| `status` | `active`, `paused`, `disabled` (+ `disabled_reason`: `failing`, `owner_lost_access`, `gone`, `admin`, `policy`) |

**Creation** (`POST /api/vaults/:vault/webhooks`, session only):
- Needs `webhook.manage`, step-up (and the factor if MFA is enrolled), and an enabled server (`LUMI_WEBHOOKS_ENABLED`,
  default `false`; otherwise `404`).
- The destination is checked (§8). The endpoint is then **verified**: a `webhook.ping` with a random `challenge` must
  get a 2xx within 10 s whose body contains the challenge. Otherwise the answer is `422 endpoint_unverified`. This
  stops lumi being pointed at a third party's endpoint as a traffic source.
- Audited (`webhook.create`). Every book Admin gets an SSE `notice {reason: "webhook_created", vault_id, webhook_id}`,
  and the book's Integrations page lists it.

Limits: 10 subscriptions per book, 20 org subscriptions, 500 per server (`409 webhook_limit`).

## 4. Signing (Standard Webhooks)

- Headers: `webhook-id` (the event `id`), `webhook-timestamp` (Unix seconds at send), `webhook-signature: v1,<base64
  HMAC-SHA256(secret, id + "." + timestamp + "." + body)>`. Also `content-type: application/json` and
  `user-agent: lumi-webhooks/1`. No other headers, and none set by users (no header injection surface).
- **Rotation** (`POST …/webhooks/:id/rotate`, step-up): a new secret is shown once, and the old one stays valid for
  `overlap` (default 24 h, 1 h–7 d). During the overlap the header carries both signatures, separated by a space
  (`v1,<new> v1,<old>`), as the standard allows. Afterwards the old secret is destroyed. Audited.
- **Replay:** receivers reject a timestamp outside ±5 min and dedupe by `webhook-id`. A retry keeps the `webhook-id`
  and gets a fresh timestamp and signature. lumi's own verifier (`events.Verify`, used by the TUI's
  `lumi webhooks listen` test tool and by the vectors) applies exactly this.
- The body is the canonical JSON of §2.3, so a signature is reproducible from the vectors.

## 5. Pull API (the durable log for clients that poll)

`GET /api/vaults/:vault/events?after=N&limit=500` (`note.read`; session, Bearer or `lpk_` with `read` scope):
- Answers `{events, head, more}` in `seq` order, filtered by the caller's view at request time (§9), `limit` ≤ 1000,
  keyset cursor.
- `N < event_floor` gives `410 {"error":"resync_required","head"}`. A book with the log off gives
  `409 events_disabled`.
- Agents may pull (it is a read under their scope). It is the safe way for an `lpk_` runtime to react to changes.
- Rate limit as `/changes`.

## 6. Who can subscribe

### 6.1 Book subscriptions

- Capability `webhook.manage`: new, seeded on Admin (`*`), not on Editor, Viewer or Commenter, and assignable to
  custom roles.
- **Personal books:** the owner may subscribe. No admin can (SPEC-ENTERPRISE §7).
- **Sealed books** (when they ship): the `ids` scope only. The server holds no plaintext titles.
- **Mirrors and publish mirrors:** a mirror's Admin may subscribe on the mirror server (read-only events). Publish
  mirrors: no (they are anonymous by design).

### 6.2 Org subscriptions

Org owners and admins (`POST /admin/v1/org/webhooks`, step-up) receive **admin-domain metadata** only: the org-level
types of §2.3, with ids, never note events, and never a personal book's name. This is consistent with "admins see
metadata" (SPEC-ENTERPRISE §7).

### 6.3 Agent tokens: decided no

`lpk_` tokens never create, change, rotate, test or redrive a webhook: `webhook.manage` and the `/webhooks` routes join
the hard floor and the route allowlist (SPEC-AI §3.4). A prompt-injected agent that can register a URL would have a
permanent outbound channel that survives the run, the token's expiry and taint. Agents **may** use the pull API (§5).
`lpa_` admin tokens may manage org subscriptions through the admin API, as with every admin route.

## 7. Delivery

### 7.1 Pipeline

1. **Fan-out:** the dispatcher reads new `book_events` per enabled book (a `LISTEN/NOTIFY events:<vault>` wake-up, and
   a 5 s poll as backstop). For each subscription whose `types` and `filter` match, it applies the **visibility
   filter** (§9) and inserts a `webhook_deliveries` row with the next `sub_seq`. Events that do not pass get no row and
   no `sub_seq`.
2. **Send:** workers claim due rows with `SELECT … FOR UPDATE SKIP LOCKED` (state `pending`, `next_attempt_at ≤ now`),
   **re-check visibility** (§9, it may have changed since fan-out), render the payload, sign it and POST it.
3. **Result:**
   - 2xx → `ok`;
   - `410 Gone` → the subscription becomes `disabled (gone)`;
   - 429/503 with `Retry-After` → honoured, capped at 1 h;
   - any other status, a timeout or a guard refusal → retry (§7.2).

   Redirects are never followed (a 3xx is a failure).

### 7.2 Retries and backoff

- Attempt n (1-based) waits `base(n) × U(0.5, 1.0)` (equal jitter), where `base` = 30 s, 2 m, 10 m, 30 m, 1 h, 2 h,
  4 h, 8 h, 12 h, 12 h, 12 h, 12 h. That is 12 attempts over about 72 h.
- After the last one the row is `dead` (the dead-letter queue).
- Timeouts: connect 5 s, TLS 5 s, whole request 10 s. At most 4 KiB of the response body is read and then discarded.
- **No head-of-line blocking:** a failing delivery is rescheduled and later ones proceed. Receivers order by `sub_seq`
  and detect gaps. A gap means "a delivery is still retrying or dead".

### 7.3 Dead letters, auto-disable, redrive

- `dead` rows are kept for 14 days, then pruned.
- A subscription with **every delivery failing for 5 days**, or more than 1000 dead rows, becomes
  `disabled (failing)`. The owner and the book Admins get a `notice`, and it is audited.
- **Redrive** (`POST …/webhooks/:id/deliveries/:did/redeliver`, `POST …/webhooks/:id/redrive {from?, to?}`) resets
  rows to `pending`. Visibility and erasure are re-checked at send (§9, §10), so a redriven event about a note that
  became hidden is dropped (`state = dropped`, no reason sent).
- Resuming a disabled subscription re-verifies the endpoint (§3).

### 7.4 Ordering and scale

- `sub_seq` is assigned at fan-out per subscription (`UPDATE webhook_subscriptions SET sub_seq = sub_seq + 1`). It is
  gapless among delivered events, so a receiver cannot count hidden activity.
- Workers: `LUMI_WEBHOOK_WORKERS` (default 4); at most 2 concurrent requests per destination host and 1 in flight per
  subscription when ordered delivery is wanted (`ordered: true`, default `false`).
- Per-subscription rate: 20 events/s, burst 100 (excess waits, it is never dropped).
- Write-path cost: one outbox insert (≈ 0.1 ms) and only on enabled books. The fan-out and sends are off the request
  path.
- PERF-BUDGETS rows: a note write on an enabled book ≤ +1 ms p95. Fan-out lag ≤ 2 s p95. Delivery of a healthy
  receiver ≤ 5 s p95 after commit.

## 8. Destinations (SSRF)

The webhook dialer reuses `internal/favicons` guard (moved to a shared `internal/netguard`), with stricter defaults:

| Rule | Webhooks |
|---|---|
| Scheme | `https` only; `http` only when the host matches the operator allow-list |
| Host | `NormalizeHost` (lowercase ASCII after IDNA, ≥ 2 labels, no IP literal, no numeric last label, no `.local`, `.localhost`, `.internal`, `.lan`, `.home.arpa`, `.intranet`, `.corp`, `.ts.net`) |
| Address | every resolved address must pass `IsPublicAddr` (loopback, private, link-local incl. `169.254.169.254`, CGNAT/Tailscale, ULA, NAT64-embedded, 6to4, Teredo, documentation and reserved ranges refused); a mixed answer refuses the host; the vetted IP is dialled (no second lookup), with SNI and certificate checked against the name; TLS ≥ 1.2 |
| Port | 443 (80 only with `http` allowed); others only through the allow-list |
| Redirects | never followed |
| Operator allow-list | `LUMI_WEBHOOK_ALLOW` = comma-separated host suffixes (`hooks.exemplo.com.br`) and CIDRs (`10.20.0.0/16`); a match lifts the public-address rule (and permits `http` and other ports) **for that destination only**; env-only, never settable through the API |
| Org policy | `org.webhook_destinations` (host suffixes), narrows further: a book subscription's host must match it when set |
| Re-check | at creation, at every send (DNS answers change), and when the env or policy changes (non-conforming subscriptions → `disabled (policy)`) |

A refused destination answers `422 destination_blocked` with no detail about why (the same body for "private",
"unresolvable" and "not allowed"), so the API cannot be used to map the internal network.

## 9. Visibility (restricted folders, access changes)

- **Restricted folders, v1: never delivered.** An event whose `path_at` **or** the note's current path is under any
  folder rule gets no delivery row for any webhook, whoever owns the subscription. For a move the old and new paths
  are both checked. This mirrors copies, publish and federation until E6 (SPEC-ENTERPRISE §8.5): content behind an
  allow-list does not leave the server through a standing channel. A later wave may add a per-rule opt-in by a
  `folder.manage` writer (§14 Q1).
- **Move into a restricted folder:** for every subscriber, the note leaves the deliverable set, so subscribers get
  `note.deleted {reason: "hidden"}` (no `new_id`), exactly as `/changes` treats an outsider. **Move out:** it appears
  as `note.created`. **Re-key:** `note.deleted {reason: "rekeyed"}` without `new_id` (the new id is opaque and inside
  the rule).
- **Everything else** is filtered by the **owner's current view**:
  - at fan-out and again at send, `Visible(owner, vault, path)` ≥ `read`;
  - the owner losing `note.read` or `webhook.manage` (removed, role change, book kind change, account disabled or
    erased) sets the subscription to `disabled (owner_lost_access)` at once (it listens to the access-change NOTIFY,
    within the 5 s rule of SPEC-ENTERPRISE §6.7), and pending deliveries become `dropped`.
- **No oracle:**
  - `sub_seq` is gapless among delivered events;
  - the book `event_seq` is never in a webhook;
  - delivery stats in the book UI count only that subscription's rows;
  - the admin view shows counts per subscription, never per note;
  - `changeset.applied.note_ids` drops ids the owner cannot see, and an event left with none is not delivered.
- The pull API filters by the **caller's** view at request time with the same function, and carries `seq` (the same
  residual as `/changes` cursors, R2).

## 10. LGPD

| Data | Retention | Erasure |
|---|---|---|
| `book_events` | 30 days (`LUMI_EVENTS_RETENTION`, 7–90 d); pruning raises `event_floor` | user erasure: `actor_id → NULL` in place; note purge: `path_at → NULL`; book delete: cascade |
| `webhook_deliveries` (state, status code, latency, error code; **no payload**) | 14 days | cascade with subscription or book |
| Dead letters | 14 days | as above |
| Subscriptions | until deleted | owner erased → deleted with their secrets (audited without the URL) |
| URLs, secrets | encrypted (secretbox) | destroyed on delete; the previous secret destroyed at overlap end |

- **Payloads are rendered at send time** from the log row and the current note, so an erasure or a deletion that
  happens before a retry is already applied. Nothing in lumi keeps a copy of what was sent.
- **Erasure propagation:** user erasure logs `actor.erased {actor_id}` to every book the user acted in, and it is
  delivered to every subscription that ever received that actor (so receivers can scrub). Note deletion is the
  ordinary `note.deleted`. Book deletion sends `vault.deleted`, then removes the subscriptions.
- **Responsibility:** creating a subscription shows "Os eventos enviados saem do lumi e ficam sob responsabilidade de
  quem recebe" / "Events sent leave lumi and become the receiver's responsibility" (ids only, but ids and timing are
  still activity data), and the creation audit records it. Data exports (`/users/me/export`) include the user's subscriptions
  (host, types, scope, dates), never secrets.

## 11. Admin view

- **Panel** (`web-client/admin`, pt-BR routes `/webhooks`): every subscription with its book (name; personal books by
  id and owner username only), owner, host and masked path, types, scope, status, last success, 24 h success rate,
  pending and dead counts. Actions: pause, resume, disable, delete (step-up; audited `webhook.admin.*`; the owner and
  the book Admins are notified). There is no payload view and there are no note ids. A server-wide kill switch
  (`LUMI_WEBHOOKS_ENABLED=false`) pauses all delivery without losing pending rows for up to the retention window.
- **Admin API:**
  - `GET /admin/v1/webhooks?vault=&status=`, `POST /admin/v1/webhooks/:id/{pause|resume|disable}`,
    `DELETE /admin/v1/webhooks/:id`;
  - `GET/POST/DELETE /admin/v1/org/webhooks` (org subscriptions);
  - `GET /admin/v1/webhooks/stats` (counts per state, the oldest pending age).

  OpenAPI goes with LUMI-346.
- **Book UI** (Configurações do livro → **Integrações** / Book settings → **Integrations**; web and Mac, keyboard-first
  list; TUI `lumi webhooks list|create|test|rotate|deliveries|redrive <livro>`):
  - subscriptions and their last 100 deliveries (type, `sub_seq`, status code, attempts, latency, never the payload);
  - "Testar" / "Test" (ping), "Rotacionar segredo" / "Rotate secret", "Reenviar" / "Redeliver" and
    "Reenviar falhas" / "Redrive failed";
  - the event-log toggle (§2.1).
- **Metrics** (opt-in Prometheus): `lumi_webhook_deliveries_total{state}`, `lumi_webhook_delivery_seconds`,
  `lumi_webhook_pending`, `lumi_webhook_oldest_pending_seconds`, with no per-book labels unless
  `LUMI_METRICS_VAULT_LABELS`.

## 12. Migration sketch (`00NN_webhooks`, the next free number at merge; today 0028)

```sql
ALTER TABLE vault_heads ADD COLUMN event_seq BIGINT NOT NULL DEFAULT 0,
                        ADD COLUMN event_floor BIGINT NOT NULL DEFAULT 0;
ALTER TABLE vaults ADD COLUMN events_enabled BOOLEAN NOT NULL DEFAULT FALSE;

CREATE TABLE book_events (
  vault_id     UUID   NOT NULL REFERENCES vaults(id) ON DELETE CASCADE,
  seq          BIGINT NOT NULL,
  id           TEXT   NOT NULL,                 -- evt_<ULID>
  type         TEXT   NOT NULL,
  note_id      TEXT,
  new_note_id  TEXT,
  path_at      TEXT,                            -- filtering only, never sent
  old_path_at  TEXT,
  kind         TEXT,
  actor_id     UUID REFERENCES users(id) ON DELETE SET NULL,
  origin       TEXT,
  changeset_id UUID,
  fields       TEXT[] NOT NULL DEFAULT '{}',    -- key names, never values
  created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (vault_id, seq)
);
CREATE INDEX book_events_created_idx ON book_events (created_at);

CREATE TABLE webhook_subscriptions (
  id                UUID PRIMARY KEY,
  level             TEXT NOT NULL CHECK (level IN ('book', 'org')),
  vault_id          UUID REFERENCES vaults(id) ON DELETE CASCADE,   -- NULL for org
  owner_user_id     UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  url_enc           BYTEA NOT NULL,
  url_host          TEXT  NOT NULL,
  types             TEXT[] NOT NULL,
  filter            JSONB NOT NULL DEFAULT '{}',
  scope             TEXT NOT NULL DEFAULT 'ids' CHECK (scope IN ('ids')),   -- widened only by a later decision
  ordered           BOOLEAN NOT NULL DEFAULT FALSE,
  secret_enc        BYTEA NOT NULL,
  secret_prev_enc   BYTEA,
  secret_prev_until TIMESTAMPTZ,
  status            TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'paused', 'disabled')),
  disabled_reason   TEXT,
  sub_seq           BIGINT NOT NULL DEFAULT 0,
  last_event_seq    BIGINT NOT NULL DEFAULT 0,   -- fan-out watermark
  failing_since     TIMESTAMPTZ,
  last_success_at   TIMESTAMPTZ,
  created_by        UUID REFERENCES users(id) ON DELETE SET NULL,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CHECK ((level = 'book') = (vault_id IS NOT NULL))
);
CREATE INDEX webhook_subscriptions_vault_idx ON webhook_subscriptions (vault_id) WHERE status <> 'disabled';

CREATE TABLE webhook_deliveries (
  id              BIGSERIAL PRIMARY KEY,
  subscription_id UUID   NOT NULL REFERENCES webhook_subscriptions(id) ON DELETE CASCADE,
  vault_id        UUID,
  event_seq       BIGINT NOT NULL,
  event_id        TEXT   NOT NULL,
  sub_seq         BIGINT NOT NULL,
  state           TEXT   NOT NULL CHECK (state IN ('pending', 'ok', 'dead', 'dropped')),
  attempts        INT    NOT NULL DEFAULT 0,
  next_attempt_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  last_status     INT,
  last_error      TEXT,              -- a code (timeout, tls, blocked, http_5xx), never a body
  latency_ms      INT,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (subscription_id, sub_seq)
);
CREATE INDEX webhook_deliveries_due_idx ON webhook_deliveries (next_attempt_at) WHERE state = 'pending';
CREATE INDEX webhook_deliveries_prune_idx ON webhook_deliveries (updated_at) WHERE state IN ('ok', 'dead', 'dropped');

ALTER TABLE organizations ADD COLUMN webhook_destinations TEXT[] NOT NULL DEFAULT '{}';
-- capability: add 'webhook.manage' to the seeded Admin role ('*' already covers it); HARD_FLOOR in code.
```

Down: drop the three tables and the columns. No backfill: logging starts when a book turns it on.

## 13. Threats

| # | Threat | Mitigation | Named tests |
|---|---|---|---|
| W1 | SSRF to internal services or cloud metadata | §8 guard: public addresses only, the vetted IP dialled, ports 443/80, operator allow-list only | `TestWebhooks_BlocksPrivateAndMetadata`, `TestWebhooks_BlocksNAT64Embedded` |
| W2 | DNS rebinding between check and connect | resolve once, refuse mixed answers, dial the IP; re-check per send | `TestWebhooks_RebindingRefused` |
| W3 | Redirect to an internal host | redirects never followed | `TestWebhooks_NoRedirects` |
| W4 | Restricted content leaving the server | never delivered in v1, old and new path checked | `TestWebhooks_RestrictedNeverDelivered`, `TestWebhooks_MoveIntoRestrictedIsHiddenDelete` |
| W5 | Existence oracle through sequence gaps, counts or stats | gapless `sub_seq`, no book `seq` in webhooks, stats per subscription | `TestWebhooks_SubSeqGapless` |
| W6 | A book Admin exfiltrating a book continuously | `ids` only in v1 (no path, title, value or body is ever sent); org can restrict hosts; step-up; all book Admins notified; audit | `TestWebhooks_PayloadIdsOnly`, `TestWebhooks_CreateNotifiesAdmins` |
| W7 | Prompt-injected agent opens a standing channel | `webhook.manage` in the hard floor and outside the `lpk_` allowlist | `TestAgent_WebhookRoutesForbidden` |
| W8 | Forged deliveries to receivers | HMAC-SHA256 signature, secret 256 bits | vectors `signature.json` |
| W9 | Replay of a captured delivery | timestamp ±5 min, `webhook-id` dedupe | vectors `signature.json` (`verify`) |
| W10 | Secret or URL theft from DB or backup | secretbox AES-256-GCM with AAD bound to row and column; fail closed without the key | `TestWebhooks_SecretAADBindsRow`, `TestWebhooks_RefuseWithoutKey` |
| W11 | lumi as a traffic amplifier against a third party | endpoint verification with a challenge, per-subscription rate cap, auto-disable on failure | `TestWebhooks_VerificationRequired` |
| W12 | Slow or hostile receiver exhausts workers | timeouts, 4 KiB body cap, per-host concurrency, worker pool | `TestWebhooks_SlowReceiverBounded` |
| W13 | Stale access: owner removed, still receives | owner check at fan-out and send, disable on access loss within 5 s | `TestWebhooks_OwnerLostAccessDisables` |
| W14 | Personal book content reaching org admins | org subscriptions metadata only; no admin creates a book subscription on a personal book | `TestWebhooks_OrgSubscriptionMetadataOnly` |
| W15 | Leaks through logs and the admin panel (tokens in URLs) | URL encrypted, host plus masked path displayed, no payload stored, error codes only | `TestWebhooks_AdminViewMasksURL` |
| W16 | Event log growth or write amplification | logging only on enabled books, content coalesced at 30 s, retention with floor | `TestEvents_DisabledBookWritesNothing`, `TestEvents_ContentCoalesced` |
| W17 | Erased person's data still sent on retry | render at send; actor scrub; `actor.erased` | `TestWebhooks_RetryAfterErasureScrubbed` |
| W18 | Cross-book leakage in a multi-book worker | the subscription's vault is checked against the event's vault at send | `TestWebhooks_CrossBookIsolation` |

Residuals: a receiver keeps what it received (§10). Ids, event types, field names and timing still describe activity
in the book (who changed which note when); that is the purpose of the channel, it is visible to all book Admins, and it
is audited. No content leaves through it in v1.

## 14. Owner decisions (2026-12-17)

- **Q1. Restricted folders in webhooks: never delivered in v1** (not even ids), for every subscription whoever owns it
  (§9). A per-rule opt-in by a `folder.manage` writer may be considered together with E6. Rejected: delivering to
  subscriptions whose owner can see the folder (a standing declassification path).
- **Q2. No `content` scope in v1: ids only.** Every integration that needs a path, title or value calls back through
  the API with its own credential, under its own access check. The scope is reserved (§2.3) and needs a new decision.
- **Q3. Wire format: Standard Webhooks** (`webhook-id`, `webhook-timestamp`, `webhook-signature: v1,<base64>`), so
  existing receiver libraries verify lumi out of the box (`signature.json` includes the published Standard Webhooks
  example as an interop case). Rejected: lumi's own `Lumi-Signature` headers.
- **Agent tokens cannot subscribe** (§6.3): `webhook.manage` and every `/webhooks` route join the SPEC-AI hard floor
  and stay outside the `lpk_` route allowlist. Agents may use the pull API (§5).

## 15. Vectors (`spec/vectors/events`, Go reference `spec/go/events`, stdlib only)

| File | Cases |
|---|---|
| `signature.json` (**shipped**) | `sign`: secret, id, timestamp, body → header (single and rotated double signatures); `verify`: valid, wrong secret, body altered, timestamp ±301 s (refused), ±299 s (accepted), multiple signatures where only the old one matches during the overlap, malformed header |
| `destinations.json` | URL validation (scheme, userinfo, fragment, length, IDNA already applied, numeric last label, blocked suffixes) and address vetting (each `specialPrefixes` range, NAT64-embedded private, v4-mapped, mixed answers), operator allow-list by suffix and CIDR, org list intersection, port rules; output `allowed` or `blocked` (no reason, as the API) |
| `backoff.json` | attempt n → `[min, max]` delay; `Retry-After` seconds and HTTP-date, capped; `410` → disable; attempt 12 failure → `dead`; auto-disable after 5 days of failures |
| `filter.json` | event × subscription × owner levels: types globs, prefix and kinds filters; restricted prefix on old or new path → no delivery; move-in → `note.deleted {reason: hidden}`; move-out → `note.created`; rekey → `deleted rekeyed` without `new_id`; `changeset.applied` with some hidden ids pruned, all hidden → dropped; owner without `note.read` → none; resulting `sub_seq` gapless |
| `payload.json` | canonical JSON per type in the `ids` scope (key order, ids and field names only: no path, title, value or body) |
| `coalesce.json` | a timeline of content bumps per note → the `note.updated` events logged at a 30 s coalesce |
| `retention.json` | event times and a prune instant → `event_floor`, pull `after` below the floor → `410` |

Server tests named in §13. Clients only need `signature.json` (the TUI's `lumi webhooks listen` verifier) and render
the Integrations UI. The keymap gains no global key: the Integrations list uses the settings context's existing keys.

## 16. Implementation status

| Piece | State |
|---|---|
| This spec, owner decisions | **spec ready** (2026-12-17) |
| `spec/go/events` (Sign, SignatureHeader, Verify, DecodeSecret) + `spec/vectors/events/signature.json` (5 sign, 26 verify) | done (lumi-spec, 2026-12-17); the vectors were produced by an independent implementation and pass `go test ./events` |
| Other vector files of §15 (`destinations`, `backoff`, `filter`, `payload`, `coalesce`, `retention`) | open, with the server wave |
| Server (`book_events` outbox, subscriptions, dispatcher, netguard, pull API, admin API, migration `0029_webhooks`) | done 2026-12-18 (v0.4.12; five Opus review rounds, the last clean). Org subscriptions (§6.2) not built yet |
| Web Integrations tab (book settings), admin panel `/webhooks` | done 2026-12-18 |
| Mac Integrations UI, TUI `lumi webhooks …` | not started |
| SPEC-LIVROS §3, SPEC-ENTERPRISE §1.4 / §8.5 / §15, SPEC-AI §3.4, `server/docs/ADMIN.md` cross-references | open, with the server wave |
