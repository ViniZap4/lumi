# lumi for companies: organization, groups, access, SSO, federation v2

- Status: **normative** for `lumi-server`, `web-client` (app and `admin/`), `apple-client` and `tui-client` once each wave below lands. Written 2026-12-14 for wave E0 of the enterprise epic (LUMI-154, LUMI-155) from `docs/briefs/enterprise.md`. What is built is tracked in the status table, §20.
- Builds on `SPEC.md` (data model, capability vocabulary, auth), `docs/SPEC-ADMIN.md` (admin API, panel, step-up §7.3, `server_settings` §3.9), `docs/SPEC-LIVROS.md` (feed, `/changes`), `docs/SPEC-LIVROS-SERVIDORES.md` (§4 people and access, §6 servers), `docs/SPEC-ESPELHO-SELADO.md` (federation §1, mirrors Part A, sealed books Part B), `docs/SPEC-AI.md` (agent tokens), `docs/CRDT-CLIENT-PROTOCOL.md` (tickets, close codes, lineage) and `docs/SPEC-KEYMAP.md`. Where this document and the CRDT protocol disagree about sockets or lineage, the CRDT protocol wins and this document is the bug.
- Grounded in `server/internal/{capguard,members,roles,invites,auth,federation,admin,domain,wsync,feed,notes}` and `server/migrations/0001…0019` as of 2026-12-14.
- Keywords MUST / MUST NOT / SHOULD / MAY follow RFC 2119. "Book" (UI) = "vault" (code, API, DB).
- Pillars, in order: security/LGPD, performance, DX, scale, UX, UI, QA.
- Conformance vectors: `spec/vectors/access` (effective role, folder visibility, group tree, grants), `spec/vectors/sso` (claim validation, linking, username derivation, group mapping, token exchange), `spec/vectors/device-flow` (state machine). Go reference: `spec/go/access`, `spec/go/sso`, `spec/go/deviceflow` (stdlib only, run by `cd spec/go && go test ./...`).

---

## 0. TL;DR

1. **Organizations are optional, and a server may hold several** (O1 revised 2026-12-21, §22; built in waves M1–M4). A server with no organization behaves exactly as today. Creating the first organization is the opt-in for groups, group and organization books, SSO policies and org trust (§3, §19).
2. **Groups nest up to 5 levels.** A grant to a group reaches its sub-groups unless the grant says `no_inherit`. Group membership roles are `owner`, `maintainer`, `member` (§4).
3. **Effective capabilities = the union of every applicable role, then ceilings.** Direct membership, group grants, the organization grant and the owning group's owners are unioned; then archive, read-only book, mirror, federation link and agent ceilings intersect. There are no deny rules except restricted folders (§6).
4. **Restricted folders are an allow-list enforced by the server on every surface.** A hidden note is absent everywhere: lists, `/changes`, search, indexes, tickets, federation frames, exports. A hidden note answers exactly like a note that does not exist. This is access control, **not** secrecy from the operator; that is sealed books (§8).
5. **Admins manage, they do not read.** Org admins and server admins see personal books as metadata only. No break-glass in v1. Adding oneself to a group or org book is audited and announced to the book's admins (§7).
6. **SSO is OIDC (code + PKCE) plus a GitHub OAuth adapter.** Accounts link by `(issuer, sub)` only. Email linking needs a verified email, an allow-listed domain **and** the local account's password. Claims never make anyone `server_admin` or a group manager (§9, §10).
7. **The TUI signs in with lumi's own device flow**, approved in the browser, so it works with every provider and every MFA factor (§11).
8. **Nobody gets locked out.** Password login can be turned off only from a working SSO admin session; MFA enforcement starts with enrolment, never a refusal; the CLI on the host can always restore access (§12, §13).
9. **Trusted backends exchange a provider token for a short lumi session.** RFC 8693 with `private_key_jwt`; off unless the host operator (`LUMI_TOKEN_EXCHANGE=on`) and a server admin both enable it. The session acts as the person for book work only: it never approves devices, never touches credentials or MFA, never mints tokens, and never lasts beyond the provider token's expiry (§9.12). Off by default, an admin may let one client have accounts created for people the domain rules allow (§9.12.11, not built).

---

## 1. Threat model

### 1.1 Assets

| Id | Asset |
|---|---|
| A1 | Note content, attachments and CRDT history of every book |
| A2 | Note metadata: paths, titles, ids, folder names, tags, issue keys, dates |
| A3 | Who belongs where: org roles, groups, memberships, grants, folder rules |
| A4 | Credentials: passwords, lumi sessions (`X-Lumi-Token`), `lps_`/`lpa_`/`lpk_`/`lpc_` tokens, device codes, TOTP secrets, WebAuthn keys, recovery codes |
| A5 | IdP secrets: OIDC client secrets, `LUMI_SECRET_KEY`, the server's Ed25519 federation key |
| A6 | Audit trail and access history (integrity and completeness) |
| A7 | Availability of sign-in for admins (lock-out is an outage) |

### 1.2 Actors

| Actor | Can |
|---|---|
| Member | Use lumi within their effective capabilities. |
| Group maintainer / owner | Manage a group's membership; owners hold Admin on the group's books (§6.3). |
| Org admin / owner | Manage users, groups, org books and org settings through `/api/org/*` (§3.3). |
| Server admin (`users.server_admin`) | Everything in the admin API (`/admin/v1`), providers, policies, trust. Never content (SPEC-ADMIN §4). |
| Host operator | Shell on the host: reads the database, the disk, the env. Trusted for plaintext books (SPEC.md "Threat model summary"). |
| External attacker | Network access to the public API, can register IdP accounts at public providers, can phish users. |
| IdP (honest, compromised, malicious) | Signs ID tokens for its issuer; controls claims (`email`, `groups`, `amr`). |
| Agent (`lpk_`) | Acts as its owner within SPEC-AI §3. |
| Peer server | Federates books; holds what home sends it. |

### 1.3 Trust boundaries

B1 browser/app ↔ public API; B2 panel browser ↔ BFF ↔ admin API; B3 server ↔ IdP (outbound HTTPS: discovery, JWKS, token, userinfo, Graph, GitHub API); B4 server ↔ peer server (federation relay and control plane); B5 server process ↔ Postgres and disk (operator side); B6 agent harness ↔ public API.

### 1.4 Threats, mitigations and tests

Every row is normative: the mitigation is a MUST and the named test MUST exist in the wave that ships the feature (test names are Go test names in `lumi-server` unless prefixed with a client). Server tests that use an IdP use the in-process fake IdP (§9.9); no test touches the network.

| # | Threat | Mitigation | Test (wave) |
|---|---|---|---|
| T1 | **IdP account takeover through email linking**: an attacker with an IdP account carrying the victim's email signs in and inherits the victim's local account. | Link by `(issuer, sub)` only (§10.1). Email only *offers* a link, and only when `email_verified` is the JSON boolean `true`, the domain is on the provider's allow-list, and the person then proves the **local account's password** (plus its second factor). `preferred_username`, `name`, `upn` and unverified `email` never link. | `TestSSO_EmailClaimNeverLinksWithoutPassword`, `TestSSO_UnverifiedEmailNoOffer`, `TestSSO_DomainNotAllowlistedNoOffer`, `TestSSO_SameEmailDifferentSubIsNewIdentity` (E2); vectors `sso/linking.json` |
| T2 | **Malicious or compromised IdP** mints tokens for any `sub`, or claims arbitrary groups. | The IdP is trusted only for its own issuer. Claims never set `server_admin`, org `owner`/`admin`, or group `owner`/`maintainer` (§10.4). An IdP-managed group shows its source and a grant of a managing role (`members.*`, `roles.*`, `vault.*`, `folder.manage`, `*`) to such a group needs step-up and is flagged. Disabling a provider ends all its sessions, derived ones included (§9.8). Multi-tenant Entra is refused unless the tenant id is allow-listed (§9.6). JIT needs a restriction (§9.1). Panel SSO is opt-in per provider and never trusts the IdP's MFA for server admins (§9.10). | `TestSSO_ClaimsNeverGrantServerAdmin`, `TestGroups_IdPMappingOnlyMemberRole`, `TestGrants_ManagingRoleToIdPGroupNeedsStepUp`, `TestSSO_DisableProviderEndsSessions`, `TestSSO_EntraTenantNotAllowlisted`, `TestPanelSSO_IgnoresIdPMFAForAdmins`, `TestSSO_JITNeedsRestriction` (E1/E2) |
| T3 | **Group-claim escalation**: a user edits a self-service IdP attribute (or a group name) to match a mapping. | Mappings match the exact claim value; Entra mappings use group **object ids**, never display names (§10.4). Values are compared byte-for-byte, case-sensitive. Only the configured claim is read; the `groups` overage is resolved through Graph with the app's own token, never from a URL inside the token (§9.6). | `TestSSO_GroupMappingExactValue`, `TestSSO_OverageIgnoresClaimSourcesURL`; vectors `sso/mapping.json` (E2) |
| T4 | **Org admin reads personal books** (curiosity, coercion, LGPD), directly or by taking over the owner's account (admin password set, identity pre-link, MFA reset), or through note titles and paths in the admin audit. | Personal books expose only metadata to org and server admins (§7). No route lets any admin join, read, export, copy, transfer, federate or set `ai_policy` on a personal book. No break-glass in v1 (O2). Admin credential actions are visible to the user: a pre-link stays pending until the user confirms it from their own session, and every admin password set, pre-link or MFA reset ends the user's sessions and notifies them (§7.4; residual R8). Admin audit responses and exports carry no note titles, paths or ids (§7.1). | `TestAdmin_PersonalBookMetadataOnly` (REST), `TestWS_AdminCannotJoinPersonalBook`, `TestOrg_SelfAddRefusedOnPersonal`, `TestAdmin_AuditPayloadHasNoPaths` (E1); `TestAdmin_PrelinkNeedsUserConfirm`, `TestAdmin_CredentialResetNotifiesUser` (E2/E4) |
| T5 | **Org admin quietly joins a group or org book**, directly or by adding themselves to a group (or making themselves its owner), which brings that group's grants and folder allow-lists. | Self-add (§7.3) and self-join of a group (§4.3) both need step-up, are audited and notify the book Admins, group owners and rule managers concerned. Group maintainers legitimately reach what their group reaches; that is by design and visible in the access matrix. | `TestOrg_SelfAddAuditedAndNotified`, `TestGroups_AdminSelfJoinAuditedAndNotified` (E1) |
| T6 | **Stolen admin session** (`lps_` cookie or `lpa_` token). | SPEC-ADMIN §7 stays: BFF, `__Host-` cookie, 12 h cap, 30 min idle, Origin + CSRF, step-up for privilege actions. New privilege actions in §15.2 all need step-up; with MFA the step-up asks the factor too (§13.4). Provider secrets and `LUMI_SECRET_KEY` are never returned. Minting `lpa_` stays CLI-only. | `TestAdmin_EnterpriseRoutesNeedStepUp`, `TestAdmin_StepUpAsksFactorWhenEnrolled` (E3/E4) |
| T7 | **Confused deputy between group grants and agent tokens**: an `lpk_` reaches a book or folder its owner reaches only through a grant it should not use, or reaches more than its owner. | Agent capabilities = the owner's *effective* capabilities (grants and ceilings included) ∩ token scope ∩ `ai_policy` − hard floor, and the owner's folder visibility applies unchanged (§6.5). A token's `books` list names vault ids the owner could read **at mint**; access is re-resolved on every request, so losing a group drops the token's access at once. | `TestAgent_GroupGrantIntersection`, `TestAgent_FolderACLApplies`, `TestAgent_LosesGroupLosesBook`; vectors `access/resolve.json` (agent cases) (E1/E5) |
| T8 | **Folder ACL bypass** through any surface: WS, `/changes`, `/diff`, `/snapshot`, `/content`, `/state-vector`, search, graph, backlinks, transclusion, `/ops` (multi-note ops), `/outline`, `/structure`, SSE (`vault.head`, `ai.changeset`, `ai.confirm`), book audit, book settings, files, ICS feed, copies, import, export, changeset revert, idempotent op replays, AI confirmations, federation frames, mirror, publish, agent routes. | One visibility filter (§8.4) used by every listed surface (§8.5 table, normative); hidden notes are absent, never `403`. A route-table lint test fails when a handler that reads notes does not call the filter. | `TestFolderACL_LeakMatrix` (every row of §8.5), `TestFolderACL_RouteLint`, `TestFolderACL_AdminCannotDeleteHiddenRule`, `TestFolderACL_ParentRenameLeavesHiddenSubtree` (E5) |
| T9 | **Existence oracle**: a 403 versus 404, timing, an id collision (`hello-2`), a pagination count, or a path conflict reveals a hidden note. | Hidden = not found, same body and status (§8.6). The visibility check runs before any disk read. Notes in restricted folders carry opaque ids (§8.7), assigned on create, on move-in and to every existing note when a rule is created or widened, so title-derived ids never collide with them. Canvases created in or imported into any folder, or moved into a restricted one, get opaque ids too (one that a new rule covers keeps its id, a known limit), and an id that a note had while it was open is not given out again while its tombstone exists, so `secret-2` says only what `/changes` already told every reader (once retired ids are kept for longer than the tombstone, it also tells later members: accepted, §8.7 Known limits); an old copy of such a note is refused at import (`id_retired`, §8.7). Counts and pages are computed after filtering. | `TestFolderACL_HiddenEqualsMissing`, `TestFolderACL_NoIDCollisionOracle`, `TestFolderACL_CanvasInFolderTakesNoTitle` and `TestFolderACL_ImportOfRetiredID` (with those changes), `TestFolderACL_CountsAfterFilter`, `TestFolderACL_TimingParity` (E5) |
| T10 | **SSRF through discovery, JWKS, token, userinfo, Graph or GitHub URLs.** | Every outbound call goes through a `NetPolicy` like `federation/netguard.go`: https only, the IP resolved at each dial must be public unicast unless in `LUMI_SSO_ALLOWED_CIDRS`, no proxies, **no redirects**, 5 s timeout, response caps (§9.7). | `TestSSO_SSRFMetadataIP` (169.254.169.254), `TestSSO_SSRFPrivateCIDR`, `TestSSO_SSRFRedirectRefused`, `TestSSO_SSRFRebindAtDial` (E2) |
| T11 | **Open redirect** through `return_to` on start or callback. | `return_to` is chosen at start from a fixed allow-list (§9.3) and stored in the state row; the callback never reads a redirect target from its query. An invalid or unknown `state` renders a static error page, never a redirect. | `TestSSO_ReturnToAllowlist`, `TestSSO_CallbackNeverRedirectsOnBadState` (E2) |
| T12 | **CSRF, login CSRF, `state` fixation**: an attacker makes the victim's browser complete the attacker's login, or replays a `state`. | `state` is 32 random bytes, single use, 10 min, stored hashed; it is bound to a `__Host-lumi_sso` cookie set at start (Path=/, SameSite=Lax, HttpOnly, Secure) whose value must match at callback, with `response_mode=query`; the panel BFF has its own binding cookie (§9.10); PKCE (S256) between server and IdP; `nonce` bound to the state. The session reaches the app only through a PKCE handoff code whose verifier never left the app (§9.3). | `TestSSO_StateSingleUse`, `TestSSO_StateNeedsBrowserBinding`, `TestSSO_NonceReplay`, `TestSSO_HandoffNeedsVerifier`, `TestPanelSSO_StateNeedsBFFBinding` (E2/E3) |
| T13 | **Token leakage in logs, Referer or URLs.** | Codes, `state`, ID/access tokens, client secrets, device and user codes, TOTP codes and recovery codes are never logged, never stored in clear, never put in a query string after the callback; the handoff code rides in the URL **fragment**; callback responses send `Referrer-Policy: no-referrer` and `Cache-Control: no-store`. IdP access tokens are discarded after the login request. | `TestSSO_SecretsAbsentFromLogsAndResponses`, `TestDeviceFlow_CodesNotLogged` (E2) |
| T14 | **Device code replay or brute force; device-flow phishing.** | `device_code` 32 random bytes, stored hashed, single use, 10 min; `user_code` 8 characters from a 20-letter alphabet; polling below the interval → `slow_down`; 5 wrong user codes per session per 10 min, and per approving user and globally (§11.2), then `429`; approval needs an authentication at most 5 min old; the approval page names the client, its label and request time and needs an explicit click (§11). | `TestDeviceFlow_Vectors` (all of `device-flow/flow.json`), `TestDeviceFlow_UserCodeBruteForce`, `TestDeviceFlow_ConsumedCodeIsInvalidGrant` (E2) |
| T15 | **Federation trust confusion across orgs**: a peer that one org trusts acts for another URL, or a key is swapped. | Trust is pinned to `(url, public key)` (§14.2); peer URLs and subject refs compare in one canonical form. A key rotation is accepted only when signed by the pinned key; a retired key is never accepted again; anything else needs an org admin to re-pin with a key compared out of band (step-up, audited), never the pending key by default. The anonymous rotate route answers one `403 forbidden` for every refusal (§14.4). Subjects `group@peer` are resolved only against the peer that signs them and are bounded by the link and trust ceilings. | `TestFed_TrustPinnedKey`, `TestFed_RotationNeedsOldKeySignature`, `TestFed_RemoteGroupOnlyFromItsPeer`, `TestFed_SubjectRefsCanonical`, `TestFed_RotationRefusesRetiredKey`, `TestFed_PendingKeyNeverOverwrittenOrPinnedByDefault`, `TestFed_RotateNoKnownPeerOracle`, `TestFed_ProxyFloodCannotStarveSignedRotation` (E6, integration) |
| T16 | **Revocation lag**: a removed member, group, grant, folder rule or peer keeps a live socket or relay session. | Every access change re-resolves affected users and closes their live sockets within **5 s** (`4403` or `4410`, §8.8) and emits `vault.access`/`vault.revoked`; revoking trust severs relay sessions within 5 s, and a severed replica hides every note under home's last signed folders (§14.4). The 2-minute periodic revalidation stays as a backstop. | `TestRevocation_GroupRemovalClosesWSWithin5s`, `TestRevocation_FolderRuleClosesWS`, `TestFed_RevokedPeerCutWithin5s`, `TestFed_SeveredReplicaKeepsHomeFolders_{Unlink,HomeRevoke,TrustRevoke}`, `TestFed_SweepHidesOnSeveredReplicas` (E1/E5/E6, integration) |
| T17 | **Grant escalation**: a group maintainer, or a member with `members.manage`, grants a role above their own, or nests a group into one that carries a stronger grant. | Granting follows `capguard.AuthorizeGrant`: the actor's effective capabilities MUST cover the role's (owner exempt). Re-parenting a group is a group-admin act (org admin/owner) because it changes inherited grants; maintainers cannot re-parent (§4.3). Members of a peer server follow the same rule, for the role they have as well as the one they get (§14.1). | `TestGrants_NoEscalation`, `TestGroups_MaintainerCannotReparent`, `TestFederatedMembers_NoEscalation`; vectors `access/grants.json` (E1) |
| T18 | **Group cycles or unbounded depth** make the resolver loop or explode. | Depth ≤ 5 (root = level 1), cycle check on every create and re-parent inside one transaction holding a lock on the group tree (§4.2). The resolver walks parents with a hard cap. | `TestGroups_CycleRefused`, `TestGroups_DepthCap`; vectors `access/tree.json` (E1) |
| T19 | **Admin lock-out** by disabling password login, enforcing MFA, or disabling the only provider. | Password login can leave `enabled` only from a session that was itself established by an enabled SSO provider and belongs to a server admin; MFA enforcement grants enrolment-only sessions instead of refusals; disabling a provider warns with the number of accounts that would lose their only sign-in; CLI break-glass on the host (§12); SSO-only accounts complete step-up by fresh SSO re-authentication (§13.4); the password lockout never blocks SSO, and password attempts refused by policy never count (§10.1, §12). | `TestPolicy_PasswordLoginNeedsSSOAdminSession`, `TestPolicy_MFARequiredEnrolmentOnly`, `TestCLI_BreakGlassRestoresPassword`, `TestStepUp_SSOReauth`, `TestSSO_LockoutDoesNotBlockSSO` (E2/E4) |
| T20 | **Provider secret theft from the database or a backup.** | Client secrets and TOTP seeds are AES-256-GCM encrypted with `LUMI_SECRET_KEY`, bound by associated data to table, row and column (§9.8). Saving a provider without the key is refused. The key never lives in the database. | `TestSecrets_AADBindsRow`, `TestSecrets_RefuseWithoutKey`, `TestSecrets_RotationReencrypts` (E2) |
| T21 | **ID token forgery**: `alg: none`, HS256 with the public key as secret, wrong `aud`/`iss`, expired, replayed `nonce`, unknown `kid`. | Strict validation (§9.5): allow-list RS256 and ES256 only; key from JWKS by `kid`; exact `iss`; `aud` contains the client id and `azp` equals it when present or when `aud` has several values; `exp`, `iat`, `nbf` with 60 s skew; `nonce` from the state. | `TestSSO_IDTokenVectors` (all of `sso/idtoken.json`), `TestSSO_JWKSRotation` (E2) |
| T22 | **MFA bypass**: replayed TOTP, brute force, recovery code reuse, SSO used to skip a required lumi factor. | ±1 step window, last accepted step stored per factor (replay refused), 5 failures per MFA challenge and the account lockout counter, recovery codes hashed and single use; SSO counts as MFA only when the provider is trusted for it and `amr` says so (§13). | `TestMFA_TOTPRFC6238Vectors`, `TestMFA_TOTPReplay`, `TestMFA_RecoveryCodeSingleUse`, `TestMFA_SSOWithoutAMRNeedsFactor` (E4) |
| T23 | **Peer server receives restricted content** it has no user entitled to. | From E6: home sends a note on a link only if some subject of that peer may read its path; folder rules travel in the signed control state, before any restricted note; a peer that loses a note gets a hide before the new document; a link below relay protocol 3 carries no restricted note and no folder name; a restricted delete reaches only links that carried the path (§14.3, §14.5). Publish mirrors never carry restricted folders. Home drops follower frames touching paths the acting user may not write. | `TestFed_RestrictedNeverSentToUnentitledPeer`, `TestFed_E5NoRestrictedOnAnyLink`, `TestFed_FollowerWriteIntoRestrictedDropped`, `TestPublish_RestrictedNeverPublished`, `TestFed_PreE6PeerNeverGetsRestricted`, `TestFed_PreE6PeerGetsNoFolderNames`, `TestFed_ACLRemovalEnforcedBeforeRebuild`, `TestFed_ControlPushFailsClosed`, `TestFed_MirrorResumeNeverAnnouncesRestricted`, `TestFed_RestrictedDeleteOnlyToCarryingLinks` (E5/E6) |
| T24 | **Offline replicas keep hidden content** after access is lost, or a `404` on a hidden note turns unsent edits into a visible "conflito offline" copy. | On `4410`, `vault.revoked` or a folder change (§8.8) clients drop the affected replicas and never offer them for export. Before turning a `404`/`4404` into a conflict copy, clients read `/changes`: `deleted` entries carry `reason` (`deleted`, `hidden`, `rekeyed`), and only `deleted` yields a copy. Residuals R4, R9. | web `replica.folder-loss.test.ts`, Apple `ReplicaFolderLossTests`, TUI `TestBases_DroppedOnHidden` (E8) |
| T25 | **Audit tampering or silent gaps.** | Audit rows are append-only from the API; every enterprise mutation writes one (§16.1); the retention prune writes a summary row; exports are themselves audited. | `TestAudit_EveryEnterpriseMutation` (table test over §16.1), `TestAudit_PruneWritesSummary` (E7) |
| T26 | **Lateral movement by an org guest** (contractor) through org-wide grants. | Organization grants (`subject org`) never apply to guests; guests reach only books granted to them directly or through a group they were explicitly added to (§6.2). | vectors `access/resolve.json` (guest cases) (E1) |
| T27 | **Open signup through JIT**: a provider on a public issuer (Google without `hd`, GitHub without orgs) with JIT creates org members for anyone. | JIT can be enabled only with a restriction or an explicit, stepped-up `jit_unrestricted` (§9.1). | `TestSSO_JITNeedsRestriction`; vectors `sso/linking.json` (E2) |
| T28 | **Derived sessions outlive their root**: device-flow and device-link sessions minted from an SSO session survive provider disable and `sso_session_ttl`. | Every session records its root `auth_method` and never outlives its parent; disabling a provider ends descendants (§9.8, §11.3). | `TestSessions_DerivedCappedByParent`, `TestSSO_DisableProviderEndsDerived` (E2) |
| T29 | **Stolen backend credentials** (the client's private key, or the backend host). | `private_key_jwt` only: lumi stores public keys, nothing in the DB or backups can impersonate a client (T20). Assertions are audience-bound, live ≤ 300 s, carry a 16–128-byte `jti` and are single-use. A key alone is useless without fresh subject tokens with `azp` = that backend. Sessions are short, non-sliding and route-limited (§9.12.5). Server admins are refused. Per-client rate limits and the failure throttle. Removing a key or disabling the client ends every session of the client within 5 s, and the session insert re-checks client, key and provider in one transaction (§9.12.3 step 15). Residual R10. | `TestExchange_ClientAssertionReplayRefused`, `TestExchange_ClientAssertionWrongAudience`, `TestExchange_ClientAssertionTooLong`, `TestExchange_ClientSecretNotAccepted`, `TestExchange_KeyRemovalEndsSessions`, `TestExchange_KeyRemovalRaceLeavesNoSession`, `TestExchange_DisableClientEndsSessionsWithin5s`, `TestExchange_DisableRaceLeavesNoSession`, `TestExchange_RateLimitPerClient`, `TestExchange_FailureThrottle`, `TestExchange_PrivateJWKRefused` (E9) |
| T30 | **Confused deputy / audience confusion**: a token minted for another resource, an ID token, a token another backend obtained, an app-only token, or a multi-audience token is presented. | Access tokens only (ID tokens refused, §9.12.1). `aud` single-valued and in `exchange_audiences`. `azp` ∈ the authenticated client's `allowed_azp`, unique across clients, never lumi's own `client_id`. `required_scope` in `scp`. App-only tokens refused. `actor_token` and foreign `audience`/`resource` refused. No `Origin` header. A body with repeated keys, non-string JSON values or trailing data is refused. | `TestExchange_IDTokenRefused`, `TestExchange_LumiIDTokenRefused`, `TestExchange_ForeignAudience`, `TestExchange_MultiAudienceRefused`, `TestExchange_OtherClientsAZPRefused`, `TestExchange_AppOnlyTokenRefused`, `TestExchange_MissingScopeRefused`, `TestExchange_BrowserOriginRefused`, `TestExchange_ActorTokenRefused`, `TestExchange_JSONDuplicateKeysRefused` (E9) |
| T31 | **Token replay or stockpiling** (logged, cached or intercepted subject tokens or assertions). | Every subject token is single-use (replay key `jti`/`uti`/hash) in a Postgres store shared by all instances. `iat` age cap (default 15 min). Lifetime cap 24 h. Session expiry ≤ token `exp`. Replay insert only after the signature check. | `TestExchange_ReplayRefused`, `TestExchange_ReplayAcrossInstances` (pg), `TestExchange_NoJTIUsesUTIOrHash`, `TestExchange_TokenTooOld`, `TestExchange_LifetimeTooLong`, `TestExchange_UnsignedTokensDoNotFillReplayStore` (E9) |
| T32 | **Cross-tenant use**: a token from another tenant of a multi-tenant provider, or the same `oid` in another tenant. | Issuer template with `tid ∈ allowed_tenants` on every exchange (§9.6). The stable subject includes `tid`. The identity must belong to this provider. | `TestExchange_TenantNotAllowed`, `TestExchange_SameOIDOtherTenantNoMatch`, `TestExchange_IdentityOfOtherProviderNoMatch` (E9) |
| T33 | **Pairwise-sub mislinking**: the backend's `sub` is matched to the wrong account, or a fallback (email, `upn`) links a stranger. | `entra_oid` mode matches only `tid+oid` recorded by an interactive SSO login while the feature is on. Immutable once set; a mismatch fails the login. Unique per provider. Missing claims fail closed. The exchange never links and never offers email; it provisions only under §9.12.11 (T41–T46). Pending pre-links are not usable. | `TestExchange_NeverMatchesByEmail`, `TestExchange_NeverJIT`, `TestExchange_MissingOIDFailsClosed`, `TestExchange_PendingPrelinkNotUsable`, `TestExchange_EndToEndPairwiseSubject`, `TestSSO_StableSubjectRecordedAtLogin`, `TestSSO_StableSubjectMismatchRefused`, `TestSSO_StableSubjectUniquePerProvider` (E9) |
| T34 | **Privilege escalation through the exchange**: the session mints durable credentials, changes how the person authenticates, approves devices, confirms AI writes, passes freshness gates, or declares a trusted client kind. | Default-deny route allow-list with a lint. `root_authenticated_at` NULL, never `428`, `403 exchange_forbidden`. `client = exchange` cannot be declared. No device links, no `lpk_`/`lpc_`, no MFA, password or identity routes, no step-up, no AI confirmations, no export or erasure. Lumi factor ⇒ proven IdP MFA. Server admins refused. | `TestExchange_RouteAllowlistLint`, `TestExchange_RulesInStepWithSpec`, `TestExchange_DeniedRoutesMatrix` (every row of §9.12.5), `TestExchange_NeverFresh`, `TestExchange_CannotApproveDevice`, `TestExchange_CannotIssueDeviceLink`, `TestExchange_CannotMintAgentToken`, `TestExchange_CannotConfirmAIWrite`, `TestExchange_ClientKindNotDeclarable`, `TestExchange_LumiFactorNeedsIdPMFA`, `TestExchange_PolicyRequiredNoEnrolmentSession`, `TestExchange_ServerAdminRefused`, `TestExchange_SessionDoesNotSlide`, `TestExchange_SessionCapPerUser` (E9) |
| T35 | **Phishing through a configurable `verification_uri`**: a look-alike approval page harvests sign-ins or tricks approvals. | Env-only (host operator), validated at boot: https (http only for localhost), origin ∈ `LUMI_ALLOWED_ORIGINS`, no userinfo or query; an invalid value refuses boot. Not settable through the admin API or org policy. The approval page and Mac sheet keep §11.4 (explicit click, facts, warning; on the Mac focus starts on Recusar and Aprovar is never the default action). `lumi://device` never auto-approves and never adds accounts. | `TestDeviceFlow_VerificationURIValidation` (table), `TestDeviceFlow_VerificationURINotSettableByAdmin`, `TestDeviceFlow_InvalidURIRefusesBoot`, Apple `DeviceApprovalTests` (strict parse, no auto-approve) (E9) |
| T36 | **Resource exhaustion through the exchange endpoint** (JWKS refresh amplification, replay-store growth, locking a backend out with garbage). | Unauthenticated limits per IP; the per-client failure budget counts only assertions whose signature verified. Per-client and per-person limits. JWKS refresh ≤ 1/min per provider. Replay rows swept and bounded by rate × lifetime. Body caps 32/16/8 KiB. | `TestExchange_UnknownKidRefreshBounded`, `TestExchange_UnauthenticatedRateLimit`, `TestExchange_GarbageFromManyIPsDoesNotLockOutClients`, `TestExchange_BodyCaps` (E9) |
| T37 | **A stranger gets an account through a domain rule**: a look-alike domain, an address the person typed, a guest in an allowed Entra tenant, or a personal Google account that carries a company address. | Only the evidence of §10.7.1 counts, compared exactly in ASCII with no sub-domains; anything doubtful is "no domain", and no rule matches. Guests are read from `idp`, `acct` and `#EXT#`; Google needs `hd` equal to the domain. The username domain is evidence for rules only: it never links and never fills `users.email`. | `TestSSO_RulesVectors` (all of `sso/rules.json`), `TestSSO_UsernameDomainNeverFillsEmail` |
| T38 | **An admin links the wrong person, or links an identity of their own to someone's account** to read their books. | A link made from a request is pending, as in §7.4: it signs in nobody until the user confirms it from their own session. Candidates come from a verified email only. Server admins are never a target. `link` needs a panel session and step-up, and is audited with both ids. | `TestSSORequest_LinkNeedsUserConfirm`, `TestSSORequest_NoCandidatesFromUnverifiedEmail`, `TestSSORequest_LinkServerAdminRefused`, `TestSSORequest_LinkNeedsPanelSession` |
| T39 | **The request list is abused**: flooded, used to learn who has an account, used to carry hostile text into the panel, or used to undo a block. | At most 500 pending rows per provider, one per identity, behind the limits of §9.3. The answer depends only on the identity's own row and the rules, never on other accounts. Texts are cut and cleaned (§10.7.3). A block beats every rule and is never deleted by age. | `TestSSORequest_QueueCap`, `TestSSORequest_NoAccountOracle`, `TestSSORequest_TextsCleaned`, `TestSSORequest_BlockBeatsCreateRule`, `TestSSORequest_BlockOutlivesRetention` |
| T40 | **Races**: two admins decide at once, or an admin decides while the person signs in or the provider is turned off. | Each decision locks the row and re-checks state, provider and target in one transaction (§10.7.4); `(issuer, subject)` stays unique. | `TestSSORequest_ConcurrentDecisions`, `TestSSORequest_DecisionVersusSignIn` |
| T41 | **A compromised backend creates accounts** in bulk, or for people who accepted nothing. | It needs a fresh, single-use provider token of each person, so it reaches only people who sign in to it. Off by default, on per client with step-up, and so is every change that widens it; `create` rules only; `provision_per_minute` (default 20); an audit row with the client's name in the creating transaction. The acceptance is signed with the client's key and tied to that token, and the person acknowledges the notice again at the first sign-in; until then it is the backend's word (R27). | `TestExchangeProvision_OffByDefault`, `TestExchangeProvision_WideningNeedsSessionAndStepUp`, `TestExchangeProvision_NoticeBoundToToken`, `TestExchangeProvision_FirstSignInAddsItsOwnRow` (§9.12.11, not built) |
| T42 | **A stranger gets in through weak claims of an access token**: no email, an unverified one, a guest, also one with a verified email. | Evidence of §10.7.1 only; the guest check applies to both kinds of evidence, with `acct` present and `0` for Entra; no domain, no account; nothing the backend says is read. | `TestExchangeProvision_NoDomainNoAccount`, `TestExchangeProvision_GuestRefusedWithBothEvidences` |
| T43 | **Account takeover or a split identity**: the new account attaches to somebody's account by email; a pairwise `sub`, an identity linked without a stable subject, or a race gives the person two accounts. | Never links; a held email stops the creation and an admin's `link` waits for the user (T38). `provision` is refused while an Entra identity or block has no stable subject; a reserved one never signs anybody in, and a proven one always wins; two rows with one value stop the exchange and alert an admin, never a merge. In `sub` mode each `azp` is proven by itself. All writers take the same locks in one order and read the row again after locking. | `TestExchangeProvision_EmailHeldRecordsRequestNeverLinks`, `TestExchangeProvision_DormantIdentityStopsEnable`, `TestExchangeProvision_ReservedStopsAndNeverSignsIn`, `TestExchangeProvision_AzpProvenOneByOne`, `TestReserve_ProvenWinsAndClears`, `TestStableConflict_SignInWorksExchangeStopsAdminAlerted`, `TestIdentityLocks_OneOrder`, `TestIdentityLocks_RereadAndRetry` |
| T44 | **An erased, unlinked, disabled or blocked person comes back in silence**, also through an admin who approves an old request. | Removal marks (HMAC with a dedicated key) and blocks are checked in the creating transaction, by subject and stable subject, a reserved one included; without the key nobody is created, and every missing mark closes the gate until an admin accepts it. A key that does not open is never replaced by itself. Only an interactive sign-in ends a mark, and an approval only when the person tried by themselves after it. | `TestExchangeProvision_ErasedAndUnlinkedStayOut`, `TestExchangeProvision_ApprovalNeedsLaterInteractiveTry`, `TestRemovalMark_MissingKeyCreatesNobodyAndErases`, `TestRemovalMark_LaterMissClosesAgain`, `TestRemovalMark_ReplaceClosesEveryIssuer`, `TestExchangeProvision_BlockByStableSubject` |
| T45 | **A backend learns about accounts from the answers**: who has one, or who was disabled or erased. | One answer, `not_linked`, for every cause; the notice and the limit are checked before any account state. A hint remains (R29). | `TestExchangeProvision_OneAnswerForEveryRefusal`, `TestExchangeProvision_NoticeBeforeAnyAccountState` |
| T46 | **A person with an account they cannot control**: made for them, without a password, and with a session that cannot export or erase. | Interactive sign-in works from the first day; erasure works without a password (E9c, required first); the notice names lumi's address; the origin is shown at the first sign-in. | `TestExchangeProvision_FirstInteractiveSignInFindsTheAccount`, `TestDeleteMe_SSOOnly` |

Threats between organizations on one server: §22.8 (M-T1–M-T22, residual risks R16–R25).

### 1.5 Residual risks (accepted)

- **R1 Operator reads everything.** Folder ACLs and personal-book privacy are enforced by the server process. Anyone with the database, the disk or the backups reads plaintext. Operator-proof secrecy is a sealed book (O3, `SPEC-ESPELHO-SELADO` Part B).
- **R2 Activity timing in restricted folders.** `vault.head` is per book; a member without access sees the head move while `/changes` returns nothing for it. They learn "something changed somewhere", never what or where. Likewise `vault.updated{fields:["folders"]}` tells members that some rule changed, and a `4410` (versus `4404`) or a `hidden` tombstone tells someone who could see a note that it was hidden rather than deleted.
- **R3 Restricted folder names to someone who guesses them.** A write under a restricted prefix answers `403 folder_denied` without saying whether anything exists there (§8.6). A person who guesses the exact folder name and tries to write learns that the prefix is restricted. Name restricted folders accordingly; the panel says so.
- **R4 What was seen stays seen.** Revocation is not retroactive for content a person already read or copied.
- **R5 IdP state between logins.** lumi does not poll the IdP; a user disabled in the IdP keeps their lumi session until it ends. The org policy `sso_session_ttl` (default 7 days for SSO sessions) bounds this, and disabling the user in lumi is immediate.
- **R6 Device-flow phishing** cannot be ruled out by protocol; §11.4 makes it visible and explicit.
- **R7 A compromised peer** holds whatever home sent it (unchanged from `SPEC-ESPELHO-SELADO` §A16).
- **R8 A server admin can take over an account** (set its password, reset its MFA, pre-link an identity once the user confirms, or simply read the database as operator, R1). The API paths are audited, end the user's sessions and notify the user (§7.4), so a takeover is detectable, not impossible.
- **R10 A compromised exchange client acts as the people who use it**, within §9.12.5's allow-list, until its key is removed, plus at most the session TTL. It reaches only people who sign in to that backend while it is compromised, because it needs their fresh provider tokens.
- **R26 A verified address proves a mailbox, not a job.** A GitHub or generic IdP address stays verified after the person leaves the company. A `create` rule on such a provider admits whoever still holds the address there. Restrict the provider too (`allowed_orgs`), or use `ask`.
- **R27 The acceptance is the backend's word until the person signs in** (§9.12.11). lumi records which version was accepted, when, and which client and key signed it, but did not see the person accept. The operator answers for the backend it registered.
- **R28 Two accounts for one person** (§9.12.11). An existing account without an email cannot be recognised, so the exchange may create a second one. The audit marks a username that needed a suffix. lumi has no merge.
- **R29 A hint in `not_linked`** (§9.12.11). For somebody a domain rule allows, the answer tells the backend that something stands in the way (a held email, a block, an erasure, a disabled account), never what.
- **R30 A silent sign-in** (§16.3, E9c). A provider whose session is still open may complete an SSO sign-in without asking anything. A fresh SSO session therefore shows control of the browser, not that the person is present. The explicit confirmation before an erasure stays, and the lumi factor when there is one.
- **R11 Intent through a backend**: lumi cannot tell what the person asked the backend to do, only that the provider vouched for them recently (§9.12.7 analysis).
- **R12 Rotation route timing and store errors** (E6, §14.4). A rotation notice for a known peer takes measurably longer than one for an unknown URL, and only a known peer can see a `500` when the trust store fails; status and body never differ.
- **R13 Delete-only edits on a hidden note** (E6, §14.5). A follower parks only edits that add items; a local edit that only deleted text in a note home then hides is lost.
- **R14 Pasted attachments at open paths** (E10, §14.8.1). The default paste folder `attachments/` is shared by the book, so an image pasted into a restricted note is readable by every book member through `GET …/files` (the local rule is by path). Federation narrows it by reference; locally, clients SHOULD paste into an `attachments/` folder under the note's restricted folder.
- **R15 Peer backups of erased attachments** (E10, §14.8.6). Home proves a delete was sent and acknowledged, not that it left a peer's backups.
- **R9 Very long offline edits.** A client offline for longer than tombstone retention (30 days) gets `410 resync_required` and cannot tell a hidden note from a deleted one. It makes no conflict copy: the note and its unsent edits are withheld on the device (§8.8), and the person may not get them back. After a restore of the server, a note hidden since the backup can stay readable on the devices that had it until the server says why it is gone (accepted, CRDT-CLIENT-PROTOCOL §12.6.1).

---

## 2. Compatibility: servers that configure nothing

- A server MUST behave byte-identically on every existing route, payload, close code and feed event while `organizations` is empty and no identity provider, folder rule, group or policy exists. Golden route tests (`TestCompat_NoOrgGolden`) pin this in E1 and every later wave.
- Without an organization the server sends **no** new field: `kind`, `group` and `access` (§5.5) appear only once an organization exists, so `TestCompat_NoOrgGolden` compares byte for byte. Clients treat a missing `access` as "direct membership".
- Exceptions, additive and independent of any organization (E1): `GET /api/vaults/:vault/members` carries `invited_by` (LUMI-21) on memberships created through an invite after E1, omitted when unknown; invites addressed to an account by username (LUMI-26, `invites.invitee_user_id`) never appear in `GET /api/vaults/:vault/invites`, so the list cannot tell the inviter that a username exists (the invitee lists, accepts or declines them under `/api/users/me/invites`).
- Single sign-on, MFA, the device flow and the policies of §12–§13 do **not** need an organization: they live in `server_settings` and work on any server once configured (JIT users then get no org role). Configuring them is the opt-in; an unconfigured server is unchanged.
- Existing books get `kind = 'standard'`; existing memberships stay direct memberships; seed roles are unchanged.
- The token exchange (§9.12) answers `404` and sends no new field unless `LUMI_TOKEN_EXCHANGE=on` and an enabled exchange client exists; `TestCompat_NoOrgGolden` stays byte-identical.
- The migrations in §17 only add tables and nullable or defaulted columns.

---

## 3. Organization

### 3.1 Model (owner decision O1, revised 2026-12-21)

- A server holds **zero or more** organizations. Groups, `group` and `org` books, grants to them, identity providers and trusts belong to one organization each. §22 is normative for everything that differs with several; this section describes one.
- A person has at most one role per organization in `org_members`: `owner`, `admin`, `member` or `guest`. While exactly one organization exists every new account joins it; an account may also belong to none (§22.1). Federated users (`user@peer`) are not org members.
- Creating the first organization (`POST /admin/v1/org` or `lumi-server org create --owner <user>`) MUST name at least one `owner`; the host CLI is `lumi-server org create --name n --slug s --owner <user> [--owner …] [--retention-days 365] [--default-role member|guest]` (audited `org.create`, `409 org_exists` if one exists; further ones: §22.4), and `lumi-server org show [--json]` prints it; every existing active account becomes `member`. The create form asks for the audit retention explicitly (prefilled 365 days, §16.2); it never changes silently. New accounts get the org's `default_role` (`member` unless set to `guest`); a provider MAY override it for its JIT users (§10.3).
- The last `owner` cannot be demoted, disabled or deleted (`409 last_org_owner`). Deleting the organization (`DELETE /admin/v1/org`, step-up) is refused (`409 org_in_use`) while any group, group or org book, `subject org` grant or `org` folder ACL row exists; deleting the last one returns the server to §2 behaviour.

### 3.2 Org roles

| Role | May |
|---|---|
| `owner` | Everything `admin` may, plus change org `owner`/`admin` roles and the org's name. |
| `admin` | Create, edit, re-parent and delete groups; set any group's members and roles; set `member`/`guest` org roles; create org books; read the metadata of every book (§7); self-add to group and org books (§7.3). |
| `member` | Create `personal` and `standard` books; create `group` books for groups they own or maintain; receive organization grants. |
| `guest` | Use books granted directly or through groups they were explicitly added to. Cannot create books except `personal` (§5.2), never receives organization grants (T26), cannot list groups beyond their own, and never exercises `book.kind` (a kind change by a guest is `403`, whatever their book role). |

- Org roles are **not** book roles. An org `owner` or `admin` has no capability in any book unless a book role, grant or §6.3 rule gives it.
- Server administration stays with `users.server_admin` (admin API and panel). A server admin can do everything an org owner can through `/admin/v1`. An org owner who is not a server admin uses the public API (§3.3); the panel login keeps requiring `server_admin` (brief decision 6).

### 3.3 Public org routes (session only, never `lpk_`)

They answer for the **caller's** organization, never for "the server's". A caller in none gets `404`; a caller in several (M2) gets `409 org_ambiguous` and uses `/api/orgs/:org/…` (§22.4).

| Route | Who |
|---|---|
| `GET /api/org` | any org member: `{name, slug, my_role, mfa, password_login}` (policy values the client needs) |
| `GET /api/org/members?q=` | `member` and above: username, display name, org role. Guests: `403` |
| `PATCH /api/org/members/:user` `{role}` | `admin` (`member`↔`guest`), `owner` (any); step-up when the old or the new role is `owner` or `admin` (§15.2) |
| `GET /api/org/books?kind=&q=` | `admin`, `owner`: book metadata per §7 |
| `POST /api/org/books/:vault/self-add` `{role}` | `admin`, `owner`; group and org books only; step-up (§13.4) |

---

## 4. Groups

### 4.1 Model

- `groups(id, slug, name, parent_id, depth, description, created_by, created_at)`. A group belongs to one organization (`org_id`) for life. `slug` is unique **inside its organization** (`[a-z0-9][a-z0-9-]{0,62}`); it is the stable name in federation (`slug@server`, scoped by §22.7). Everything else refers to groups by id.
- `group_members(group_id, user_id, role, manual, idp_provider_id, added_by, added_at)`; `role ∈ {owner, maintainer, member}`. A row exists while `manual` is true or `idp_provider_id` is set (§10.4).
- Groups require an organization, and their members belong to it. Guests may be group members.

### 4.2 Nesting, depth, cycles

- A root group has `depth = 1`; a child has its parent's depth + 1; **depth ≤ 5** (`409 group_depth`). Re-parenting MUST check the whole moved subtree: `depth(new parent) + height(subtree) ≤ 5`.
- The new parent must be of the same organization (`422 unknown_group` otherwise).
- A re-parent that would make a group its own ancestor is refused (`409 group_cycle`). Create and re-parent run in one transaction that locks the group tree (`SELECT … FOR UPDATE` on the affected rows, or an advisory lock), so two concurrent re-parents cannot form a cycle.
- Vectors: `access/tree.json`.

### 4.3 Who manages a group

| Action | Who |
|---|---|
| Create a root group | org `admin`/`owner` |
| Create a sub-group | org `admin`/`owner`, or an `owner` of the parent group |
| Rename, edit description | group `owner`, org `admin`/`owner` |
| Add/remove `member` | group `owner`/`maintainer`, org `admin`/`owner` |
| Set `maintainer`/`owner` | group `owner`, org `admin`/`owner` |
| Re-parent | org `admin`/`owner` only (it changes inherited grants, T17) |
| Delete | org `admin`/`owner`; refused while the group has sub-groups (`409 group_has_children`) or owns books (`409 group_owns_books`) |

- **Self-join.** An org admin/owner (or server admin) who adds themselves to a group, or raises their own group role, does so only with step-up; the server audits `group.self_join` and notifies the group's owners, the Admins of every book the group's grants reach (inheritance included) and the managers of every folder rule naming the group (`TestGroups_AdminSelfJoinAuditedAndNotified`). Group owners get the account-feed event `notice` `{reason:"group_self_join", group_id, actor}` (new in E1; it changes no access); book Admins get `vault.access{reason:"group_self_join", actor}` as in §7.3; folder-rule managers are notified once E5 adds folder rules. Like every feed event, a notice is not replayed to a user who is offline when it is sent.
- **A book changes hands.** When a book's kind or owning group changes, the server tells the people who had or have admin level on it, except the actor. Those who still have it get `vault.access` `{reason:"book_group_change", actor}`. Those who no longer have it get the account event `notice` `{reason:"book_group_change", vault_id, actor}`, because their stream may no longer carry the book. When the book belongs to an organization, only that organization's people are told (§22.2 rule 1). Test: `TestMultiOrg_KindChangeTellsAdminsWhoLoseAccess`.
- The last `owner` of a group that owns books cannot leave or be removed (`409 last_group_owner`) unless an org admin does it, in which case the group's book ownership moves per §5.3.
- Deleting a group deletes its memberships, its grants (`book_grants`, `folder_acl` rows with that subject) and its claim mappings in the same transaction; affected users are re-resolved (§6.7).

### 4.4 Group routes (session only)

`GET /api/groups` (the caller's org: members see all groups' names and parents; guests see only their own), `GET /api/me/groups`, `POST /api/groups`, `GET/PATCH/DELETE /api/groups/:group`, `GET /api/groups/:group/members`, `PUT /api/groups/:group/members/:user {role}`, `DELETE /api/groups/:group/members/:user`, `POST /api/groups/:group/parent {parent_id|null}`. Admin API mirrors these under `/admin/v1/groups` (§15).

---

## 5. Book kinds

### 5.1 Kinds

| Kind | Owning subject | Members | Notes |
|---|---|---|---|
| `standard` | a user (`owner_user_id`) | direct members, grants | Every book that exists today. The default of `POST /api/vaults`. |
| `personal` | a user | **the owner only**; no grants, invites, federation or publish | LGPD-private (§7). To share, convert it to `standard` (§5.4). |
| `group` | a group (`owner_group_id`) plus a responsible user (`owner_user_id`) | direct members, grants; the owning group's owners hold Admin (§6.3) | Team books. |
| `org` | one organization (`owner_org_id`) plus a responsible user | direct members, grants | Company-wide books (handbook, policies). |

- `vaults.kind`, `vaults.owner_group_id` (non-null iff `kind = 'group'`), `vaults.owner_org_id` (non-null iff `kind` is `group` or `org`, §22.6), and `vaults.read_only` (§6.4) are new columns.
- The resolver MUST ignore every grant and every non-owner membership row of a `personal` book (defence in depth; vectors `access/resolve.json` "personal").

### 5.2 Who creates which kind

| Kind | Who | Without an organization |
|---|---|---|
| `standard` | any account except org `guest` | everyone (today's behaviour) |
| `personal` | any account | available |
| `group` | `owner`/`maintainer` of the group, org `admin`/`owner` | not available (`422 org_required`) |
| `org` | org `admin`/`owner` | not available (`422 org_required`) |

`POST /api/vaults` accepts `{name, slug?, kind?, group_id?}`. Creating a `group` book writes one grant `(group, Editor, inherit)` unless the request names another seed role, and makes the creator a direct `Admin`. Creating an `org` book writes no grant (an org book starts private to its creator).

### 5.3 Ownership when people leave

- `group` book: when `owner_user_id` leaves the owning group, loses its last group role, or is deleted, ownership moves to the longest-standing `owner` of the owning group, else its longest-standing `maintainer`, else the longest-standing org `owner`. `org` book: to the longest-standing org `owner`. The move is audited (`vault.owner_auto_transfer`) and emits `vault.updated{fields:["owner"]}`.
- `personal` and `standard`: unchanged (SPEC.md LGPD erasure rules: sole-admin books need a transfer or explicit deletion).
- `POST /api/vaults/:vault/transfer-ownership`: for a `group` book the recipient MUST be a member of the owning group; for an `org` book an org member (not guest).

### 5.4 Changing kind

`PATCH /api/vaults/:vault {kind, group_id?}` needs the new capability `book.kind` (granted by `*`, i.e. the seed Admin) plus:

- → `group`: the actor is `owner`/`maintainer` of the target group or an org admin.
- → `org`: the actor is an org admin.
- → `personal`: only from `standard`; the actor is the book owner, the book has exactly one member, no grant, no pending invite, no folder rule, no federation link, no publish mirror and no `lpk_` token naming it. Group and org books never become personal (they must first be transferred out of the org's hands by an org admin, which makes them `standard`).
- → `standard`: the actor is the owner (from `personal`) or holds `book.kind`.
- A personal book never becomes `group` or `org` directly (`409 book_kind`, detail "a personal book becomes standard first"): its owner changes it to `standard`, then a group owner or org admin changes the kind.
- Federated books refuse kind changes (`409 federated`). Every change is audited (`vault.kind_change`) and emits `vault.updated{fields:["kind"]}`.

### 5.5 Payload

`GET /api/vaults` and `GET /api/vaults/:vault` gain, per book:

```json
{"kind": "group", "group": {"id": "…", "slug": "engenharia", "name": "Engenharia"},
 "access": {"level": "edit", "read_only": false,
            "via": ["direct", "group:engenharia"], "ceilings": []}}
```

- `level ∈ {admin, edit, comment, read}` derived from the effective capabilities (§6.6); `via` lists every source that contributed (§6.6); `ceilings` lists the ceilings that removed something (`archived`, `read_only_book`, `mirror`, `agent`).
- Without an organization the server sends none of these fields (§2); clients MUST tolerate their absence. `via` names groups by slug.
- `vault.access` feed events gain the same `access` object.

---

## 6. Grants and the effective role

### 6.1 Grants

- `book_grants(id, vault_id, subject_kind, subject_id, subject_ref, role_id, no_inherit, created_by, created_at)`; `subject_kind ∈ {group, org, remote_group}` (`remote_group` from E6, §14.3). Direct user access stays in `vault_members`: a "user grant" **is** a membership.
- Subjects come from the book's organization, or from the owner's for a `standard` book (§22.2 rule 3).
- At most one grant per `(vault, subject)`. `role_id` references a role of the same book (seed or custom).
- Creating, changing or deleting a grant needs `members.manage` in the actor's **effective** capabilities (owner included: an archived book takes no grant changes). Then no escalation: a role with a wildcard entry (`*`, `x.*`) may be granted only by the book owner (wildcards stay structural, so a role never reaches capabilities added later); every exact entry must be in the actor's effective set; the owner is exempt from these two checks. This rule is for grants only: invites and role changes keep today's `capguard.AuthorizeGrant` (§2). Vectors: `access/grants.json`. A grant on a `personal` book is refused (`409 book_kind`); a `subject org` grant without an organization is `422 org_required`.
- Routes (session only, `members.manage`; listing needs only membership, and a guest sees group names only for groups they belong to, other groups as "Outro grupo"): `GET /api/vaults/:vault/grants`, `PUT /api/vaults/:vault/grants {subject_kind, subject_id, role_id, no_inherit}`, `DELETE /api/vaults/:vault/grants/:id`.
- A grant in an answer MAY carry `other_org: true` (answers only, absent otherwise): a `group` or `org` grant of another organization than the reader sees on this book. Either a former organization left it, and it gives nobody access when the server has several (§22.2 rule 4); or the reader is an owner who is not of the book's organization (§22.2 rule 1). A `group` one then names no group; a server admin still sees whose it is, also on `GET /admin/v1/vaults/{id}/grants`, and gets the mark only when the server has several organizations. Clients go by this field, never by the name.
- "Read-only access for some" is a grant of a role without write capabilities (seed `Viewer`). v1 has **no** per-grant read-only flag: a flag that clamped the whole effective role would be a deny rule (brief §4 decision 4). Book-wide read-only is the `read_only` book flag (§6.4).

### 6.2 Which grants apply to a user

For user `u` and book `b`:

1. **Direct**: `vault_members(b, u)`.
2. **Owner**: `u = b.owner_user_id` → the seed `Admin` role (as today: owners always hold Admin).
3. **Group**: a grant to group `g` applies when `u` is a member (any group role) of `g`, or — unless the grant is `no_inherit` — of any descendant of `g`. Inheritance goes **down** the tree only.
4. **Owning group's owners**: on a `group` book, every `owner` (not `maintainer`) of `b.owner_group_id` holds the seed `Admin` role (`via: group-owner:<slug>`). Owners of ancestor groups do not.
5. **Organization**: a `subject org` grant applies to the `owner`, `admin` and `member` people of the **grant's** organization, never to its guests (T26) nor to anyone of another organization (§22.2). With several organizations, a `group` or `org` grant whose organization is not the book's applies to nobody (§22.2 rule 4).
6. A `personal` book uses rules 1 and 2 for its owner only.
7. Disabled or locked accounts never reach the resolver (the auth layer refuses them first).

### 6.3 Effective capabilities

```
base(u, b)  = ∪ caps(role) for every applicable source in §6.2
eff(u, b)   = base
              ∩ ARCHIVE_KEEP              if b.archived_at is set
              ∩ READ_ONLY_KEEP            if b.read_only and vault.manage ∉ base
              ∩ MIRROR_KEEP               if b is a mirror on this server
eff_agent   = eff ∩ scopeCaps(T) ∩ policyCaps(ai_policy(b)) ∩ note.*      (§6.5)
level(u, b, path) per §8.3
```

- Union, not "the highest role": with custom roles that are not ordered, the union is the only deterministic answer, and for ordered seed roles it equals the highest.
- `ARCHIVE_KEEP = {note.read, vault.export, audit.read}` (writes answer `423 vault_archived`, SPEC-ADMIN §2.2). `READ_ONLY_KEEP = {note.read, note.comment, vault.export}`: a read-only book keeps comments for everyone and full rights for holders of `vault.manage`. `MIRROR_KEEP = domain.MirrorCapabilities = {note.read, vault.export}` (unchanged).
- Federation link ceilings apply to frames, not to local users (`SPEC-ESPELHO-SELADO` implementation notes; §14.5).
- `capguard.Require` stays the single choke point. `Resolver.RoleForUser` returns a synthetic `domain.Role` whose `Capabilities` is `eff`, with `MirrorReadOnly` set as today, plus the `via` and `ceilings` lists for the `access` payload. The federation-aware `ControlResolver` keeps answering follower books from the replicated control state, with group subjects per §14.3.

### 6.4 The read-only book flag

`vaults.read_only` (`PATCH /api/vaults/:vault {read_only}`, `vault.manage`). Clients show the seal "Somente leitura"; WS edit tickets for users clamped by it answer `403 {"error":"read_only_book"}`; read sockets work. Comments stay possible.

### 6.5 Agents

SPEC-AI §3.2 becomes `effective(V) = eff(U, V) ∩ scopeCaps(T) ∩ ceiling(ai_policy(V)) − HARD_FLOOR`, where `eff` includes every grant and ceiling above, and every path check uses the owner's folder levels (§8.3). The token's `books` list is checked against the owner's current access on every request. Group membership is never a reason to widen a token. Vectors carry agent cases.

### 6.6 Level, `via` and `ceilings`

- `level`: `admin` if `vault.manage ∈ eff`; else `edit` if `note.edit`; else `comment` if `note.comment`; else `read` if `note.read`; else no access (the book is absent from lists).
- `read_only` = `note.read ∈ eff` and `note.edit ∉ eff`.
- `via`: sorted, each of `owner`, `direct`, `group:<slug>`, `group-owner:<slug>`, `org` that applies to the user and whose role grants at least one capability (a source is listed even when another source grants the same capabilities).
- `ceilings`: sorted, each of `archived`, `read_only_book`, `mirror`, `agent` that removed at least one capability present before it.

### 6.7 Change propagation (the 5 s rule)

- Any change to `org_members`, `group_members`, `groups.parent_id`, `book_grants`, `vault_members`, `folder_rules`/`folder_acl`, a book's `kind`/`read_only`/`archived_at`, or a user's disablement MUST, after commit:
  1. invalidate the resolver cache for every affected user (a group change affects every member of its subtree);
  2. re-authorise each affected user's live WS sockets **within 5 s**: a socket that lost `note.read` on its note closes `4403` (book access lost) or `4410` (the note became hidden, §8.8); an edit socket that lost `note.edit` closes `4403`;
  3. emit `vault.access` (changed level or access) or `vault.revoked` (lost) to the affected users' feeds, and `vault.updated{fields:["folders"]}` for folder changes (§8.8).
- The periodic 2-minute revalidation (`wsync.RevalidateInterval`) stays.
- Resolver performance: p99 under 1 ms warm (cache keyed by user, invalidated as above), benchmarked against `docs/PERF-BUDGETS.md` server live path; `GET /admin/v1/access/matrix` answers within 300 ms for 5 000 users and 1 000 books.

---

## 7. Admin visibility and LGPD (owner decision O2)

### 7.1 What admins see

| Book kind | Org admin/owner (`/api/org/books`) and server admin (`/admin/v1/vaults`) see |
|---|---|
| `personal` | **Metadata only**: name, owner (username), created, size in bytes, note count, attachment count, last activity time. Never: content, titles, paths, member list (it has only the owner), audit rows that name notes, AI activity per note. |
| `group`, `org`, `standard` | The same metadata plus members, grants, roles, federation links, publish state, `ai_policy`. Never content. |

- With several organizations an org admin sees only what §22.2 rule 6 lists; server admins see all.
- No admin route returns note bodies, titles or paths for any book (SPEC-ADMIN §7.6). **Change in E1:** today `GET /admin/v1/audit` returns raw payloads, and note actions store `path`, `title`, `old_path`, `new_path` (`internal/notes` `recordAudit`). E1 MUST strip those keys and note ids from every admin audit response and from the audit exports (§16.2), for all books (`TestAdmin_AuditPayloadHasNoPaths`). The book-level audit (`audit.read`) keeps them, filtered per §8.5. `GET /admin/v1/vaults/{id}/members` on a personal book returns only the owner.
- **No break-glass in v1**: no route, CLI or setting gives anyone access to another user's personal book. A future break-glass (legal hold) is a new owner decision and a new spec section; the schema reserves nothing for it.

### 7.2 What admins may do to a personal book

Delete it through user erasure (existing LGPD path) or `DELETE /admin/v1/vaults/{id}` with step-up (counts and name re-typed), archive it, and see its size. Not: transfer, join, export, copy, federate, publish, set `ai_policy`, change kind.

### 7.3 Self-add to group and org books

It is the only way an admin gives **themselves** access. Adding, re-roling or removing **other** people is SPEC-ADMIN §2.11 (`PUT`/`DELETE /admin/v1/vaults/{id}/members/{user}`), which refuses the actor's own account.

`POST /api/org/books/:vault/self-add {role}` (or `/admin/v1/vaults/{id}/self-add`): org admin/owner (or server admin), step-up, `group` and `org` books only (`409 book_kind` otherwise). The actor becomes a direct member with the requested role (any role, since org admins are trusted for the org's books). The server audits `org.self_add` with actor and role, and sends every book Admin a feed event `vault.access{reason:"org_self_add", actor}` that clients surface as a notice ("<nome> (admin da organização) entrou neste livro como <papel>"). Removing oneself later is an ordinary member removal.

---

### 7.4 Admin credential actions on a user

- `POST /admin/v1/users/{id}/password` (exists), `POST /admin/v1/users/{id}/mfa/reset` and `POST /admin/v1/users/{id}/identities` all need step-up, end every session of the user (derived ones included), and leave a notice the user sees at the next sign-in on every client ("Um administrador redefiniu sua senha / seu segundo fator / vinculou uma identidade em <data>") plus a `session.ended` event.
- An identity pre-link is created **pending**: it signs in nobody until the user confirms it from a session of their own (`POST /api/users/me/identities/:id/confirm`, which requires a session that is fresh as in §10.2, else `403 reauth_required`: *as built*, a sign-in or step-up within 5 minutes, and no password in the request). From E9e the screen also shows the provider, the address and whether it is verified (§9.12.11). A pending link expires after 7 days.
- These paths are how operators recover accounts; they are audited and visible to the user, not prevented (R8).

## 8. Folder permissions and restricted folders (owner decision O3)

### 8.1 What it is and is not

- A **restricted folder** is a folder whose notes and attachments are visible only to an allow-list. It is **server-enforced access control**. The operator, the database and backups still hold plaintext (R1). Operator-proof secrecy needs a sealed book (`SPEC-ESPELHO-SELADO` Part B, LUMI-10).
- v1 has no other folder rules: no per-folder deny on open folders, no per-folder write-only.

### 8.2 Model

- `folder_rules(id, vault_id, prefix, prefix_fold, restricted, sealed_keyring_id, created_by, created_at)`; `prefix` is a folder path ending in `/` (`RH/`, `RH/Salários/`); `prefix_fold` is its fold (§8.3); unique per `(vault_id, prefix_fold)`. `restricted` is always true in v1. `sealed_keyring_id` is NULL in v1 and reserved for "restricted folder = sealed sub-keyring" (§8.10).
- `folder_acl(rule_id, subject_kind, subject_id, subject_ref, level)`; `subject_kind ∈ {user, group, org, remote_user, remote_group}` (remote kinds from E6, §14.3); `level ∈ {read, write}`. `none` is the default for anyone not listed and is never stored.
- Capability `folder.manage` (new; held by `*`) manages rules, and only for folders the actor can see at `write` level.
- Anti lock-out: a rule MUST keep at least one `write` row whose subject resolves to at least one active user (`409 rule_lockout` otherwise). On a `group` or `org` book, if every such user leaves, an org admin may add a manager through `POST /admin/v1/vaults/{id}/folders/{rule}/managers` (step-up, audited, the remaining allow-list and the book Admins are notified); on `standard` and `personal` books the owner is always on the list.
  - **Remote writers on that route (LUMI-356).** A `remote_user` or `remote_group` `write` row still counts as a manager while its server has a live trust (§14.2; `link_groups` for a group, inside `allowed_subjects`) and the book has an active, unpaused replica link with that server; the route then answers `409 rule_has_managers`. On a severed, revoked or paused link, a mirror link, or a revoked, expired or narrowed trust it does not count. The anti lock-out itself stays local: a remote row never satisfies it.
  - **Nesting under the rule lock.** An admin never creates a rule inside another restricted folder (`403 folder_denied`). Rule creates and rule renames of one book serialise on a per-book lock, and the nesting check runs again inside the save transaction under it, so a parent rule created at the same moment cannot leave the admin's rule inside a restricted folder.

### 8.3 Level of a path

```
fold(p)        = lower(NFC(p))                       // Unicode simple lower-case
match(rule, p) = fold(p) starts with rule.prefix_fold   // prefixes end in "/", so "RH/" never matches "RH2/x.md"
L(rule, u)     = write  if u = book owner and b.kind ∈ {standard, personal}   // the owner is on every allow-list there
               = max level of every acl row of rule whose subject applies to u, else none
                 (subject applies: user = u; group = u in the group or a descendant; org = u is org owner/admin/member)
folder(u, b, p)= min over every rule matching p of L(rule, u); write when no rule matches
level(u, b, p) = none  if note.read ∉ eff(u, b) or folder = none
               = read  if folder = read or note.edit ∉ eff(u, b)
               = write otherwise
```

- Nested restricted folders **narrow and never widen**: a path inside `RH/Salários/` needs `RH/` and `RH/Salários/` to both allow the user.
- `level` caps capabilities on a path: at `read`, only `note.read` (and `vault.export` of what is visible) applies; at `none`, nothing does. A folder level never adds capabilities the book role lacks.
- Book Admins who are not the owner are **not** implicitly on allow-lists. On `group` and `org` books nobody is: ownership there moves automatically (§5.3), and an automatic owner must not inherit every secret. Org and server admins never are.
- Vectors: `access/resolve.json` `paths`.

### 8.4 The visibility filter

One server function `Visible(ctx, user, vault, path) level` (with a batched form for lists) is the only way any surface decides what a caller sees. It runs **before** any disk or CRDT read, uses the cached effective capabilities and the book's compiled rule set, and is O(rules matching the path). A book with no rules short-circuits to the book level (no cost for books without restricted folders).

### 8.5 Enforcement on every surface (normative)

| Surface | Rule |
|---|---|
| `GET /api/vaults/:vault/notes` (list, paging) | Hidden notes absent; counts, `more` and cursors computed after filtering. |
| `GET …/notes/:id`, `/content`, `/snapshot`, `/state-vector`, `/outline`, `/structure` | Hidden → `404 {"error":"note_not_found"}`, identical to a missing note. |
| `POST …/notes`, `PATCH …/notes/:id` (move/rename), `DELETE`, `POST …/diff` | A target or source path at level `< write` → `403 {"error":"folder_denied"}` if the path is under a rule the caller cannot see (no existence check first), else the usual capability errors. A hidden source note → `404`. A move that takes a note out of a rule it does not carry along (REST, `/ops`, revert, folder rename, import, federation) needs `folder.manage` and `write` level on that rule, else `403 {"error":"folder_declassify"}`; a revert of a move-in is a move-out. Every destination is checked before any collision check. |
| `POST …/notes/:id/ws-ticket`; WS join and revalidation | Hidden → `404` at mint; an open socket whose note becomes hidden closes `4410 access_lost` (§8.8); `crdt_epoch` is unaffected by ACL changes. Edit tickets need `write` level. |
| `GET …/changes` | Hidden notes and files absent; a note that left the caller's view appears in `deleted` (§8.8). |
| SSE `vault.head` | Stays per book and carries no path or id (R2). |
| SSE `ai.changeset`, `comment.*` and any event naming notes | Note ids the subscriber cannot see are removed; an event left with none is not sent. |
| `POST …/ops` (executor) | Single-note ops on hidden notes → that op's result is `not_found`; multi-note ops (`search`, `agenda.read`, `issue.list`, `project.list`, `project.status`, `roadmap.read`, `sprint.status`, `comment.list`, `template.list`, `links.convert` with book scope, `daily.open`, `task.promote`, `card.promote`, `issue.relocate`, `note.move`) see only visible notes as input and may write only to `write`-level paths. Server-side indexes (issues, comments, agenda, links) are filtered at query time. Search snippets come only from visible notes, and ranking and limits apply after filtering. A template that comes from configuration (daily setting, folder rule, project rules) and lies under a rule that does not also cover the new note counts as not found, for every caller; with no other candidate the note is made without it and the result has `template_skipped: true` (a project rule: `rule_warnings` `template_missing:template-skipped`), never the path. A template named in the call is the caller's own act, under their own level. |
| Wikilinks, transclusion, hover preview, backlinks, graph | Clients compute them from visible notes; a link to a hidden note resolves like a missing note ("unresolved", no title, no count). Server-side backlink or link counts are computed over visible notes only. |
| `PUT/GET/DELETE …/files/*path`, `GET …/files?prefix=` | Same rules by path as notes. |
| `GET …/audit` (book audit, `audit.read`) | Rows whose target path or note is hidden to the reader are omitted, whether the row names the note by path or only by id (`note_id`, `notes[]`, `new_id`, at any depth); an id that resolves to no note or tombstone hides its row. No owner exception (as built: safer). |
| `GET/PUT …/settings` (book settings) | Path-bearing keys (`explorer.folders`, template folder rules, project rules, daily-note folder) under hidden prefixes are omitted on read; a write cannot add or change entries under prefixes the actor cannot see. The daily template and the folder rules' templates count too, a bare name resolved in the templates folder first; a hidden daily template reads blank, and sent back blank it is kept. |
| ICS feed `GET /api/calendars/<lpc_>.ics`, agenda | Filtered by the token owner's levels at request time. |
| `POST …/copies` (book copy) | Copies never include notes or files under any restricted folder, whoever copies; no folder rules are copied. |
| `POST …/import` | Each entry needs `write` level at its path. |
| `GET /api/users/me/export`, `vault.export` | Visible notes only. `/users/me/export` holds no notes; it keeps the user's own audit rows, which may name paths they once could see (R4). Admin LGPD exports contain no content (SPEC-ADMIN §2.9). |
| `lpk_` agent routes | Exactly the owner's view (§6.5). |
| `POST /api/changesets/:id/revert` | Re-checks the caller's level on every note of the changeset at revert time; a hidden note makes that step `not_found` and the revert reports it without naming the note. |
| Idempotent op replays (`op_requests`) | A stored response is replayed only after re-checking that every note it names is still visible to the caller; otherwise the request runs again (and fails as `not_found`). |
| `GET /api/ai/confirmations[/:id]`, approve/deny, event `ai.confirm` | Summaries omit notes the owner can no longer see; approval re-checks visibility and write level before redeeming. |
| Federation frames (replica) | §14.5: a note travels on a link only if some subject of that peer may read its path, and home drops (and audits `federation.peer_denied`) any follower frame the acting user may not write. On a link below relay protocol 3 (and before E6) restricted notes are sent on **no** link, and every follower frame under a restricted prefix is dropped. |
| Mirror | As replica, clamped to read (§14.5); a resumed mirror never announces a restricted note it does not carry. Below relay protocol 3 (and before E6) restricted notes are never sent. |
| Publish (`/api/public/books/…`) | Restricted folders are **never** published, whatever `publish: true` says. |
| Admin API | No content and no paths anywhere (§7). |

### 8.6 No existence oracle

- A hidden note and a missing note produce the same status, body, headers (no `ETag`) and the same order of database work up to the response. The visibility check uses the same query whether or not the note exists.
- Writes into a restricted prefix the caller cannot write fail with `403 folder_denied` **before** any existence check, so the answer is the same whether or not a note exists there (R3 is the accepted residual).
- List, search and index counts are computed after filtering.

### 8.7 Opaque ids inside restricted folders

Note ids are book-unique and derived from titles (`allocateNoteID`). A hidden note with a title-derived id would make `hello` become `hello-2` for an outsider. Therefore:

- A note **created** in a restricted folder gets an opaque id: `n` followed by 26 lowercase Crockford base32 characters (128 random bits), e.g. `n01jf8x3…`.
- A note **moved into** a restricted folder gets a new opaque id in the same transaction: the old id gets a tombstone (`reason = 'hidden'`, §8.8), the CRDT history moves with the note and `crdt_epoch` stays the same (no new lineage: the content is the same history; clients key replicas by id and treat it as a new note).
- **Creating a rule, or widening one by renaming its folder over existing notes**, re-keys every note under it that has a title-derived id (canvases excepted, below), in the same transaction, exactly like a move-in.
- A re-key rewrites the `id:` key of the file's YAML frontmatter on disk (frontmatter is not in the CRDT, CRDT §1, so this is no CRDT edit), keeps the CRDT history and `crdt_epoch`, writes a tombstone `reason = 'rekeyed'` with `new_id` for the old id, closes open sockets of users who still see the note with `4404` reason `rekeyed` (and `4410` for those who do not), and `/changes` gives entitled callers `deleted{id, seq, reason: "rekeyed", new_id}` so clients move panes, replicas and history entries to the new id. Links by path or title keep resolving; links that used the old id literally do not.
- A `rekeyed` tombstone for a title-derived old id goes to every reader of the book; one for an opaque old id goes only to readers of the path before the move.
- **Canvases.** A canvas **created in or imported into any folder**, restricted or not, gets an opaque id with its extension, `n….canvas`; only one created at the root may have its file name as id (CRDT-CLIENT-PROTOCOL §13). One **moved into** a restricted folder gets an opaque id too; a move-in works as for a note, with no file to rewrite. One that was already in the folder, or that a new or widened rule covers, keeps its id, which may hold a title when the canvas was created at the root or by an earlier server: a canvas created at the root under the same name then gets another id (`-2`, or an opaque one), which tells that the title exists. A canvas id never contains a `/`; one from an earlier server that does is replaced by an opaque id at the start (CRDT-CLIENT-PROTOCOL §13).
- A note moved out of a restricted folder keeps its opaque id.
- The allocator for title-derived ids never needs to consider opaque ids (collision probability 2⁻¹²⁸).

**Retired ids.** An id is *retired* when its note went on under another id (a move-in or a re-key), or when home hid the note from this server (§14.5). The id of a note that was simply deleted is not retired.

- **Not given out again.** While the tombstone exists (30 days), no new note takes a retired id, by `POST …/notes`, `/ops` or import: the allocator skips it. A tombstone that cannot be read is an error, never "not retired".
- **An old copy is refused at import**: `status: "skipped"`, `error: "id_retired"`, for every `on_conflict` and in a dry run. A file is an old copy when its id is retired (a file without an `id:`, and every canvas, is known by its path: the one the note had, or, for a canvas that an earlier server imported, the path that was its id) and taking it could open the text: the note is now, or was last, under a rule that does not cover the entry's path, home hid it, or its place or the rules are not known. The answer is the same for every caller and names neither the folder nor the new id. For a canvas that is in the folder under an id made of its title it says more than `/changes` does, to someone who already has the file.
- **A later file is another note.** It is taken, under an id of its own (`id:` is rewritten), only when its frontmatter `created_at` is an RFC 3339 time **with a zone**, later than the retirement and not in the future. A date alone, a time without a zone or no `created_at` is refused; so is every such canvas, which has no frontmatter. A file whose text would not be opened is taken the same way.
- **Peers.** Home also knows an old copy by its history: it answers an announce with a delete that names the new id when a live note has the same `crdt_epoch` and taking the announce would open its text (the live note is under a rule that does not cover the peer's path, or has an opaque id where the peer has a title-derived one).
- **The kept record** (from its own migration on, in a server after that one). When a tombstone is pruned, the server keeps for imports a keyed hash of the retired id, the new id, the `crdt_epoch` and the time. It is kept while the note exists and for 180 days after it is gone; for a note home hid, 180 days from the prune. Without the record nothing is pruned. An old copy is refused for as long as the record is kept. Retention: §16.2.
- **Not given out again while the record is kept** (not shipped: in a version after the one that adds the record; until then a new note may take the id once the tombstone is pruned). A new note does not take an id that left its note or that was hidden, by `POST …/notes`, `/ops` or import: the allocators read the kept record as well as the tombstones, and a record that cannot be read is an error, never "not retired". The id of a note that was simply deleted is not retired and is free at once, as today.
- **Known limits.**
  - A follower with an older server may import an old file, which gets a new history there. Home cannot tell its announce from a new note: it takes it, and audits `federation.retired_id` while the tombstone exists.
  - A peer that sends no `crdt_epoch` is checked against the tombstone only, so for 30 days.
  - A note that a follower moves from one restricted folder to another while the link is down is refused when home's rule for it does not cover the new place. Home's place stands, and what was written on the follower meanwhile is lost.
  - A file without an id, or a canvas, is known by its path only while the tombstone exists: after 30 days it is taken as a new note.
  - Ids whose tombstones were pruned before the migration are not known.
  - **`-2` tells something** (T9; from the version that does not give the id out again). A new note with the title of a retired id gets `-2`, or an opaque id for a canvas. That tells a member that a note of that name left for a restricted folder or was hidden, for as long as the record is kept, also a member who joined after the tombstone was pruned. It does not tell the folder, the new id or the text. Accepted: if the id were given out again, a client that was away for more than 30 days would meet another person's note under the id of its own, and an older client puts the text it kept next to that note, or sends it to that note's folder (CRDT-CLIENT-PROTOCOL §12.5).

### 8.8 Moves, rule changes and clients

- `/changes` `deleted` entries gain `reason ∈ {deleted, hidden, rekeyed}` (and `new_id` for `rekeyed`). An entry with a `reason` also carries the `crdt_epoch` of the history that ended (not in the server yet), so a client can tell which note it is about when the id was given out again. Servers without restricted folders send only `deleted` entries and MAY omit `reason`.
- **Move into** a restricted folder: users who could see the old path and cannot see the new one get the old id in `/changes` `deleted` with `reason: "hidden"` (tombstone rows carry `old_path` and `reason`; which callers get it: next item). Their open sockets close `4410`.
- **Which ended ids `/changes` lists**: a `hidden` or `rekeyed` entry for a title-derived id goes to every reader of the book, also when a rule now covers its old path, because the id was given while the note was open. One for an opaque id, or for a canvas (which can be in a folder under an id made of its title), goes only to callers who can see `old_path`. `new_id` never goes to a caller who cannot see the note.
- **A new or widened rule does write entries.** Each note it re-keys (§8.7) gets one for its old id, and `/changes` gives it to a reader who cannot see the note any more as `reason: "hidden"`, without `new_id`. This is in the server. Three changes write no entry: a note that keeps its id under the new rule (a canvas, or an id that is already opaque), a changed ACL row, and a group change. There the clients only see that the note is missing, and withhold it (below).
  - **Open:** after one of these three changes nothing ever tells the client why, so text the person may no longer read stays on the device, not readable, with no end date. A server design is being made for it: an **access generation** per person and book, which would say that access changed. Until it is decided, no client may rely on it.
- **Move out**: the note appears in `/changes` as a new note for the users who can now see it.
- **Rename of a restricted folder** goes through `POST …/folders/rename` (§8.9), which rewrites its rules' prefixes in the same transaction as the moves. There is no other server folder rename: a client that renamed note by note would move notes out of the rule, which is refused (`folder_declassify`). Deleting every note of a restricted folder leaves its rule in place.
- **Deleting a restricted folder** (by someone who can write in it) deletes its notes and then its rule.
- **Renaming or deleting a parent folder by someone who cannot see a restricted sub-folder** acts on visible notes only: the restricted sub-tree, its notes and its rule stay at the old prefix, and nothing hidden is moved, deleted or counted in the answer.
- **Creating or changing a rule** (or an ACL row, or a group change that affects one) emits `vault.updated{fields:["folders"]}` to every member. Clients MUST then resync the book from `GET …/notes` (as for `410 resync_required`) and, for every note absent from the result, take its replica, 3-way base, cached body and index entry out of use at once. When an entry of `/changes` newer than the last change seen of the note explains the absence, they are dropped (`deleted`: with a conflict copy of unsent edits; `rekeyed`: moved to `new_id`). Otherwise they are **withheld**: kept, not readable, counted without a title, until the server lists the note or says why (CRDT-CLIENT-PROTOCOL §12.6.1; not shipped, clients today drop them). Files in a TUI working tree are the user's: the TUI stops syncing them and reports them, it does not delete them.
- **Before a conflict copy**: a client holding unsent edits for a note that answers `404` or `4404` MUST read `/changes` first and make a "conflito offline" copy only for `reason: "deleted"`, in an entry newer than the last change it saw of that note (CRDT-CLIENT-PROTOCOL §5, §12.6.1). `hidden` drops the replica without a copy; `rekeyed` moves it to `new_id`. Without such an entry, or after a `410`, the client cannot tell: it does not copy, and withholds the note (below). The same holds when the id **is** listed, with another `crdt_epoch`: another note has it now, and the old one may have been hidden first (CRDT-CLIENT-PROTOCOL §12.5).
- **Release order**: wave E5 MUST NOT ship before the web and Apple clients handle `4410` and the `reason` field (older web builds reconnect on `4410` and copy on `404`).
- **Close `4410 access_lost`** (new, terminal): the note is no longer visible to this user. Clients MUST drop the doc and its offline replica, MUST NOT create a "conflito offline" copy or offer the text for export, MUST NOT reconnect, and show "Você não tem mais acesso a esta nota." (CRDT-CLIENT-PROTOCOL §5 amendment).
- The TUI deletes its 3-way base for the note, marks the local file as no longer synced (it never deletes it: a working tree may hold unsent edits) and never pushes it again. A TUI push of a hidden note gets `404` or `403 folder_denied` and MUST NOT retry.
- **When the reason cannot be read** (`410`, no tombstone, a network error) clients MUST NOT make a copy (this replaces R9's "MAY copy"). The note is withheld. Only when the server is proved to have gone back to a backup (a new `restore_gen`, or on a server without it a head below the client's cursor) can an absent note without an entry stay readable, as "Só neste aparelho" / "Only on this device" (CRDT-CLIENT-PROTOCOL §12.6.1; not shipped). An unknown `reason` reads as `hidden`. A ws-ticket `404 not_found` is handled like `4404`. On `vault.revoked` with a reason other than `deleted` (or none), replicas are dropped without an export offer. A book that is only missing from `hello` after a new `restore_gen` is not revoked.
- **TUI** (as built in E8): a `404` push reads `/changes`; `deleted` or no entry → a local "(conflito offline)" copy; `hidden` or `403 folder_denied` → stop syncing the file; `rekeyed` → follow `new_id` (the frontmatter `id:` is rewritten). *To change:* no entry, or only an older one, makes no copy; the TUI stops syncing the file and leaves it as it is (CRDT-CLIENT-PROTOCOL §12.6.1).

### 8.9 Rule routes

`GET /api/vaults/:vault/folders` (rules the caller can see; `folder.manage` for ACL rows), `PUT /api/vaults/:vault/folders {prefix, acl: [{subject_kind, subject_id, level}]}`, `DELETE /api/vaults/:vault/folders/:id`. Every write (create, update, delete) needs `folder.manage` **and** `write` level on the rule's prefix (for an update that changes the prefix, on both); a rule the caller cannot see answers `404`, like a missing one (`TestFolderACL_AdminCannotDeleteHiddenRule`). The actor is not added automatically; the anti lock-out of §8.2 applies. A `user` row that is new to the rule must name an active person who has the book, by any path. Someone without access, a disabled account and an id that does not exist all get the same `422 user_not_found`. A person already in the rule stays accepted, so an old row never blocks an edit (`TestMultiOrg_FolderRulesNameOnlyPeopleOfTheBook`). Each subject appears at most once in a rule: named twice it would have two levels, so the write is refused with `422 invalid_acl` (`TestFolders_SubjectNamedTwice`; it ships with the server of §22). A server admin sees every account, so on the admin route a row naming someone outside the book is stored; it gives nothing and never counts as a manager. Admin API: `GET/PUT/DELETE /admin/v1/vaults/{id}/folders` and `POST …/folders/{rule}/managers` show subjects and counts, never note paths below the prefix (LUMI-351, 2026-12-17). They reuse the public checks and audit. Writes are allowed only on `group` and `org` books: `personal` answers `404`, `standard` answers `409 book_kind`, and a mirror answers `403`. Admin `PUT` only creates a rule: a body with an `id` is refused with `409 rule_update_refused`, and the allow-list is changed by the book's own managers through the public API. `DELETE` and `/managers` need a person's panel session (`lps_`); an `lpa_` token gets `403 session_required`, because these changes can give the actor access (§15.1). A panel session needs step-up on every write. The admin cannot create a rule inside a restricted folder (`403 folder_denied`). Managers can be added only once every manager has left (`409 rule_has_managers`); that check runs under a row lock in the save transaction. All audited (`folder.rule.create|update|delete`).

A row in an answer MAY carry `other_org: true` (optional, answers only, ignored in a request; absent otherwise): a `group` or `org` row left by an organization the book no longer belongs to. Its `subject_id` is a stand-in, and it gives nobody access (§22.2 rules 1 and 4). A client shows it as a row of another organization that can stay or be removed.

`POST /api/vaults/:vault/folders/rename {from, to}` needs `note.move` and `write` level on both paths, plus `folder.manage` with `write` level on every rule at or under `from`. In one transaction it moves the rules and every note the caller can write, re-keys notes entering a rule, writes tombstones and the audit action `folder.rename`, and answers `200 {notes, rules, rekeyed, left, changeset_id?}` (`rekeyed` counts only rules the caller sees). It also rewrites the links to and from what moved; `left` counts, per visible note, the links it could not rewrite, and `changeset_id` is absent when rules moved along: SPEC-OPS §7.8. Every destination path, and every moved rule's new prefix, is checked for `write` level before any collision check. Hidden content under a rule that would move → `403 folder_denied`; a rule or notes left hidden below `from` stay put and are not counted. Errors: `400 invalid_body`; `403 folder_denied`, `folder_declassify`, `forbidden`; `404 not_found` (nothing to move, the same for a folder holding only hidden notes); `409 folder_has_files` (attachments under a moving rule), `rule_exists`, `conflict`; `422 invalid_folder`. Clients use it for any folder move that touches a restricted folder; they fall back to note-by-note moves only when `GET …/folders` itself is missing (an older server).

### 8.10 Room for sealed books

- A sealed book already hides paths and content from the server; folder rules on a sealed book would be unenforceable metadata, so **v1 refuses folder rules on sealed books** (`409 sealed`).
- Later phase ("restricted folder = sealed sub-keyring", after LUMI-10 S7): a rule with `sealed_keyring_id` names a per-folder key generation chain wrapped only to the allow-list's members, using the Part B key hierarchy. The ACL rows stay the authority for *who* gets wrapped keys; the server still filters lists. No v1 table changes are needed beyond the reserved nullable column.

---

## 9. Authentication: OIDC and GitHub

### 9.1 Providers

- `identity_providers(id, slug, display_name, kind, issuer, discovery_url, client_id, client_secret_enc, secret_key_id, scopes, config, enabled, created_by, created_at, updated_at)`; `kind ∈ {oidc, github, saml}` (`saml` reserved, §18). `config` (JSONB) holds: `vendor` (`generic|entra|google|keycloak|authentik`; Entra rules of §9.6 and §10.5 apply only to `entra`), `allowed_email_domains`, `email_linking` (bool, default false), `jit` (bool, default false), `jit_unrestricted` (bool, default false), `allow_admin_login` (bool, default false, §9.10), `default_org_role` (`member`|`guest`), `groups_claim` (default `groups`), `allowed_tenants` (Entra), `hosted_domain` (Google `hd`), `allowed_orgs` (GitHub), `trust_idp_mfa` (default false; an admin sets it per `oidc` provider; forced false for `github`), `username_claim` (default `preferred_username`, used only for derivation), `exchange_audiences` and `stable_subject` (token exchange, §9.12.2; read only while `LUMI_TOKEN_EXCHANGE=on`), `access_requests` (bool, default true, also for providers saved before it existed) and the domain rules (§10.7.2).
- **Domain rules** (§10.7) replace `jit` and `allowed_email_domains` for creating accounts, so a provider with rules needs no JIT restriction for them. `email_linking` keeps its own `allowed_email_domains`.
- **JIT needs a restriction**: saving a provider with `jit: true` is refused (`422 jit_needs_restriction`) unless a restriction **that the login enforces for that provider** is set (`allowed_tenants` only for vendor `entra`, `hosted_domain` only for vendor `google`, `allowed_orgs` only for kind `github`, `allowed_email_domains` for all), or `jit_unrestricted: true` is set with step-up (meant for single-tenant Entra and self-hosted IdPs whose every account belongs to the company). Vectors `sso/config.json` and `sso/linking.json`, `go/sso.ValidateConfig`.
- **Stored providers** that these rules or §9.6 would refuse keep loading and keep signing in linked identities; JIT creates no account through them, and the next save is refused until they are fixed. A save that only turns such a provider off is always accepted.
- A provider belongs to one organization (`org_id`, §22.2 rule 11), or to none on a server without organizations. JIT, mappings and email offers stay inside it.
- Configured only through the admin API (`/admin/v1/providers`, §15) by server admins; no env variables per provider. `GET /api/auth/sso/providers` is public and returns a JSON array `[{id, slug, display_name, kind, icon}]` of enabled providers only. `icon` is `microsoft`, `google`, `github` or `generic`, from `kind` and `vendor`; it is a name, never a URL, and clients draw it from their own files. On a server with several organizations, or with `LUMI_MULTI_ORG=on`, it leaves out those with `listed: false`; `listed`, `login_domains` and `POST /api/auth/sso/find` are in §22.11.

### 9.2 Flows

| Client | Flow |
|---|---|
| Web | Browser redirect: app → `GET /api/auth/sso/:id/start` → IdP → `GET /api/auth/sso/:id/callback` → app with a handoff code in the fragment → `POST /api/auth/device-links/redeem`. |
| Apple | Same, inside `ASWebAuthenticationSession` with `return_to = lumi://sso`; the redeem is the existing PKCE device-link redeem. |
| TUI | lumi device flow (§11); the browser part is the web flow. |
| Panel | `GET /admin/v1/sso/:id/start` through the BFF with its own redirect URI; the result is an `lps_` session only for a `server_admin` (§9.10). |

### 9.3 Start, callback, handoff

1. The app creates a PKCE verifier `v` (43–128 chars) and calls `GET /api/auth/sso/:id/start?client=web|apple&challenge=S256(v)&return_to=<allow-listed>[&link=1]`.
   - `return_to` MUST be one of: an origin in `LUMI_ALLOWED_ORIGINS` followed by `/` (web), or exactly `lumi://sso` (apple). Anything else → `400 return_to_invalid`.
   - Linking does not use this URL directly: the signed-in app calls `POST /api/auth/sso/:id/link-start {challenge, return_to}` (session authenticated within 5 minutes or with a step-up mark) and gets a single-use start URL (60 s) that carries the link binding; a browser navigation or `ASWebAuthenticationSession` cannot send headers (§10.2).
   - `start` is unauthenticated and writes a row: it is rate-limited per client IP (§11.2 defines the IP) to 20 per minute and globally to 600 per minute, and at most 1 000 live states exist.
2. The server stores `sso_states(state_hash, provider_id, nonce, pkce_verifier_enc, browser_binding_hash, return_to, client, client_challenge, link_user_id, created_at, expires_at = +10 min, used_at)`, sets `__Host-lumi_sso=<binding>` (random 32 bytes; Secure, HttpOnly, SameSite=Lax, **Path=/**, as the `__Host-` prefix requires), and answers `303` to the IdP's authorization endpoint with `response_type=code`, `client_id`, `redirect_uri` (fixed: `<public base URL>/api/auth/sso/<id>/callback`), `scope` (`openid email profile` plus configured), `state`, `nonce`, `code_challenge` (S256 of the server's own verifier), `code_challenge_method=S256`, `response_mode=query` (a `form_post` callback is a cross-site POST that would not carry the Lax cookie); for a step-up re-authentication also `prompt=login` and `max_age=300` (§13.4).
3. Callback: look up `state` by hash; it MUST exist, be unused, unexpired, and its binding MUST equal the cookie (constant-time). Otherwise: a static error page (`400`), **no redirect** (T11). Mark it used before anything else.
4. Exchange the code at the token endpoint with the server verifier (client authentication `client_secret_basic` or `client_secret_post`; `private_key_jwt` later). Validate the ID token (§9.5). Discard the access token after any userinfo or group call this request needs.
5. Resolve the account (§10). While the token exchange is on, record or check the identity's `stable_subject` (§9.12.4) before the handoff. When the result is an email-link offer (§10.1 step 3), the callback redirects to `return_to#sso_error=link_confirm_required&sso_pending=<t>` (`t` is a row of `sso_link_tickets`); the app asks for the username and password and finishes with `POST /api/auth/sso/link/confirm {pending, username, password, verifier}`, which returns a session, or `401 mfa_required` with an `mfa_token` when the account has a factor (completed through `POST /api/auth/sso/mfa`). An account with an enrolled lumi factor goes through the lumi MFA step unless the IdP's MFA counts (§13.3): the callback redirects to `#sso_mfa=<mfa_token>&sso_methods=<m,…>`. A person who cancels at the IdP gets `sso_cancelled`. On success the server creates a handoff code: a device-link code (migration 0011 table, new `kind = 'sso'`, no issuer session), bound to the start's `client_challenge`, single use, 60 s. Redirect `303` to `return_to` + `#sso=<code>`; on a resolved failure, `return_to` + `#sso_error=<code>` with a code from §9.11.
6. The app calls `POST /api/auth/device-links/redeem {code, verifier: v, client, label}` (unchanged route) and gets an ordinary lumi session whose `client` is the app's kind and whose `auth_method` is `sso:<provider slug>`.

Callback responses carry `Referrer-Policy: no-referrer`, `Cache-Control: no-store`, and clear `__Host-lumi_sso`.

### 9.4 GitHub adapter

- Not OIDC. Authorization `https://github.com/login/oauth/authorize` (or the configured GitHub Enterprise Server base) with `state` and PKCE, scopes `read:user user:email` plus `read:org` when `allowed_orgs` is set. Token exchange, then `GET /user` (subject = the numeric `id`, never `login`), `GET /user/emails` (the email used is the one with `primary: true` **and** `verified: true`, else none), and `GET /user/memberships/orgs/{org}` (`state: active`) for each `allowed_orgs` entry until one matches; group mapping values are `org/team-slug` from `GET /user/teams`.
- Issuer string for linking: `https://github.com` (or the GHES base URL). `trust_idp_mfa` is false.

### 9.5 ID token validation (exact)

All MUST hold, in this order; the first failure decides the error (`sso/idtoken.json` vectors):

1. Compact JWS, three parts, at most 64 KiB (else `malformed`); header `alg ∈ {RS256, ES256}` (`none`, `HS*`, `PS*` and anything else → `alg_not_allowed`).
2. Key: `kid` MUST be present and name a JWKS entry with a matching `kty`/`alg`; an unknown `kid` refreshes JWKS once (at most once per minute per provider); absent or still unknown → `unknown_kid`. Signature verifies, else `bad_signature`.
3. `iss` equals the provider's configured issuer exactly (Entra multi-tenant: §9.6), else `bad_issuer`.
4. `aud` (string or array) contains `client_id`, else `bad_audience`. If `aud` has more than one value, `azp` MUST be present; if `azp` is present it MUST equal `client_id`, else `bad_azp`.
5. `exp` > now − 60 s, else `expired`. `iat` ≤ now + 60 s and ≥ now − 10 min, else `bad_iat`. `nbf`, when present, ≤ now + 60 s, else `not_yet_valid`.
6. `nonce` equals the state's nonce (constant time), else `bad_nonce`. A nonce is usable once because the state is.
7. `sub` non-empty, at most 255 bytes, else `bad_subject`.
8. Provider restrictions (§9.6): `tid`, `hd`, email domain for JIT.

Discovery: the document's `issuer` MUST equal the configured issuer exactly; `jwks_uri`, `authorization_endpoint`, `token_endpoint` MUST be `https`. Discovery is cached 24 h and JWKS 1 h, both refreshed under the SSRF guard.

### 9.6 Provider specifics

- **Microsoft Entra ID.** Configure the tenant-specific issuer `https://login.microsoftonline.com/<tenant-id>/v2.0`. A multi-tenant app (`organizations`/`common`) is allowed only with a non-empty `allowed_tenants`: the issuer template `https://login.microsoftonline.com/{tenantid}/v2.0` is accepted when `{tenantid}` equals the token's `tid` and `tid ∈ allowed_tenants`; otherwise `tenant_not_allowed`. **`allowed_tenants` is enforced whenever it is set**, with a tenant-specific issuer too: a token whose `tid` is absent or not in the list is `tenant_not_allowed`. The tenant of Microsoft's personal accounts (`9188040d-6c67-4c5b-b112-36a304b66dad`) would let anyone in, so a provider that has it in `allowed_tenants` or in its issuer cannot be saved (`422 tenant_not_allowed`). Entra does not send `email_verified`: an Entra email is treated as verified only when the token carries `xms_edov: true`. Groups: the `groups` claim carries object ids. On overage (`_claim_names.groups` present, no `groups` claim) the server calls Microsoft Graph `POST https://graph.microsoft.com/v1.0/users/{oid}/getMemberObjects` with an app-only token (client credentials, `GroupMember.Read.All`), **never** the URL in `_claim_sources`. If the call fails and the provider has mappings, the login fails `502 sso_groups_unavailable` (fail closed; nothing is changed).
- **Google.** Issuer `https://accounts.google.com`; when `hosted_domain` is set, the `hd` claim MUST equal it (`hd_mismatch`). `email_verified` is standard.
- **Keycloak, Authentik, other OIDC.** Generic. Group claims as configured (Keycloak paths like `/eng/backend` are matched as strings). On-premises IdPs on private addresses need `LUMI_SSO_ALLOWED_CIDRS`.

Restrictions (`tid`, `hd`, `allowed_orgs`, the email domain list when JIT relies on it) are checked on **every** login, before §10.1 step 1, so someone who left the tenant, domain or GitHub org stops signing in even with a linked identity.

### 9.7 Outbound requests

Discovery, JWKS, token, userinfo, Graph and GitHub API calls MUST use an SSRF-guarded client equivalent to `federation/netguard.go`: https only; IP resolved at every dial MUST be public unicast unless in `LUMI_SSO_ALLOWED_CIDRS`; no proxy; **no redirects** (a 3xx is an error); 5 s total timeout; response caps 512 KiB (discovery, userinfo, GitHub, Graph) and 256 KiB (JWKS).

### 9.8 Secrets

- `LUMI_SECRET_KEY` (base64 of 32 bytes) or `LUMI_SECRET_KEY_FILE`. Without it, saving a provider or enrolling TOTP is refused (`409 secret_key_missing`), and existing providers report `status: secret_unavailable` and refuse logins (fail closed).
- Each secret: AES-256-GCM, random 96-bit nonce, associated data `lumi-secret-v1|<table>|<row id>|<column>`; stored as `nonce || ciphertext` with `secret_key_id` = first 8 bytes of SHA-256 of the key.
- Rotation: set the new key and `LUMI_SECRET_KEY_PREVIOUS`; the server decrypts with either; `lumi-server secrets rotate` re-encrypts every row with the new key (audited); then remove the previous key.
- No API returns a secret: providers show `client_secret_set: true`. Logs redact `client_secret`, `code`, `state`, `id_token`, `access_token`, `refresh_token`, `device_code`, `user_code`, TOTP and recovery codes.
- Every session records `auth_method` (`password`, `sso:<slug>`, `device`, `device_link`, `exchange:<client slug>`) and `root_auth_method`, the method of the session it descends from (a device-flow or device-link session inherits its approver's or issuer's root), and its expiry is capped at its parent's. Sessions also carry `root_authenticated_at` (migration `session_auth_time`): stamped only by a password or SSO login (never by `exchange:*`, §9.12.5), inherited by device-link and device-flow sessions; freshness gates read it, never `created_at`. SSO-rooted sessions expire after `sso_session_ttl` (default 7 days). Disabling or deleting a provider ends every session whose `root_auth_method` is that provider, and the `exchange:<c>` sessions of its exchange clients (`session.ended` feed event).

### 9.9 Test harness

E2 ships an in-process fake IdP (discovery, JWKS with rotation, authorization, token, userinfo, a Graph stub and a GitHub stub) used by unit and integration tests. No test reaches a real IdP.

### 9.10 Panel login by SSO

**Not built** (cut from E2): the panel signs in by password only.

The panel may offer SSO with its own registered redirect URI (`https://<panel host>/entrar/sso/retorno`, a BFF route that forwards `code` and `state` to `POST /admin/v1/sso/callback`). Same validation as §9.3–§9.5, with its own binding: the BFF sets `__Host-lumi_admin_sso` at start and passes the binding's hash with `code` and `state`; `state` rows carry `audience = admin`. Only providers with `allow_admin_login: true` are offered. **No JIT, no linking**: the identity must already be linked (and confirmed) to a user with `server_admin = true`, else `403 not_server_admin` and no session (brief decision 6). Claims never set `server_admin`. For server admins and for every step-up, `trust_idp_mfa` is ignored: an admin with an enrolled lumi factor must present it (`TestPanelSSO_IgnoresIdPMFAForAdmins`). Panel `lps_` sessions (`admin_tokens`) gain `auth_method` and `step_up_at` like `sessions` (§17).

### 9.11 Error codes

| Status | Code | When |
|---|---|---|
| 400 | `return_to_invalid`, `sso_state_invalid` | §9.3 |
| 401 | `sso_token_invalid` (`details.reason` = a §9.5 reason, vectors `sso/idtoken.json`) | validation failure |
| 403 | `sso_not_provisioned` | no linked account and nothing recorded: requests off, a rule that blocks, a blocked person, a link waiting for confirmation, or a full queue (§10.7) |
| 403 | `sso_request_pending` (as `#sso_error=` on the callback) | an access request was recorded, or already waits (§10.7.3) |
| 403 | `tenant_not_allowed`, `hd_mismatch`, `org_not_allowed` | §9.4, §9.6 |
| 403 | `account_disabled` is never sent: disabled accounts get `sso_not_provisioned` | no account-state oracle |
| — | `sso_cancelled` (fragment `#sso_error=` only) | the person cancelled at the IdP |
| 403 | `mfa_enrolment_required` (as `#sso_error=` on the callback, when no enrolment-only handoff can be issued) | §9.3 step 5 |
| 409 | `identity_in_use`, `link_confirm_required` | §10.2 |
| 409 | `secret_key_missing` | §9.8 |
| 502 | `sso_provider_unavailable`, `sso_groups_unavailable` | IdP unreachable, overage failure |
| 403 | `exchange_forbidden` | an exchange session on a route outside §9.12.5's allow-list |
| 409 | `identity_in_use` | a second identity presents a stable subject another identity of the provider holds (§9.12.4; from E9e only for a new link or account) |

`POST /api/auth/exchange` answers in the RFC 6749 §5.2 shape of §9.12.3, not this table.


### 9.12 Token exchange for trusted backends (LUMI-342, wave E9)

Built 2026-12-17, **off by default** (`LUMI_TOKEN_EXCHANGE`). A backend that already signed a person in through the server's OIDC provider gets a **short, non-sliding, never-fresh, route-limited** lumi session for that person. It can do book work as that person. It can never change how that person authenticates, and it can never mint anything that outlives itself. Where the as-built server differs from the first draft, the text below is the server (marked *as built*).

#### 9.12.1 Model

1. **Standards.** The exchange is an RFC 8693 token exchange. The subject token is a JWT access token issued by the provider and validated like an RFC 9068 / RFC 7523 JWT. The exchange client authenticates to lumi with `private_key_jwt` (RFC 7523 §2.2, as profiled by OIDC Core §9).
2. **Who.** An *exchange client* is a backend registered under one identity provider (§9.1). It already authenticated a person with that provider and holds an access token for that person whose audience is this lumi server. It exchanges that token for a normal lumi session that acts as the person.
3. **Off by default. Two keys turn it on.**
   - The host operator sets `LUMI_TOKEN_EXCHANGE=on` (values `on` or `off`; anything else, or `on` without `LUMI_PUBLIC_BASE_URL`, refuses boot). Without it the feature does not exist: the exchange route answers `404`, the admin routes answer `404`, and no exchange column is read. *To change (E9e):* the stable subject of an Entra identity is recorded all the same (§9.12.4).
   - A server admin creates an enabled exchange client (§9.12.2) on an enabled `oidc` provider, with step-up.
   - Both MUST hold. A panel compromise alone cannot enable impersonation on a server whose operator did not opt in, and an env flag alone does nothing.
   - `POST /api/auth/exchange` answers `404 {"error":"not_found"}` until both hold (no feature oracle). *As built*, the route is always registered and the handler answers the JSON `404` itself: an unregistered route would fall through to the authenticated router and answer `401`, which would tell a caller the feature is off (`TestExchange_OffIs404`).
4. **Never for browsers.** A request that carries an `Origin` header MUST be refused (`400 invalid_request`, reason `browser_origin`), and the route sends no CORS headers. Browsers and apps sign in through §9.3. The exchange is for server-to-server calls only.
5. **Never links, and creates no account by default.** The exchange only resolves people who already have a confirmed identity of the provider (§9.12.4). It never links an account, never offers an email link, and never syncs group mappings (`group_mappings` settle at the next interactive login, as for any SSO session, §10.4).
   - **One exception, off by default** (owner, 2026-12-23): a client with `provision` may have an ordinary account created, under every rule of §9.12.11. Until this date the item was "never JIT", without exception. The two reasons below are why the default stays off, and §9.12.11 says how each is met.
   - Reason (LGPD first): JIT records a sign-in consent and shows the operator's notice (§16.3). An exchange has no person in front of lumi to show it to.
   - Reason (security): without `provision`, every account the exchange can reach was first reached interactively, by the person, through §9.5 and §10.1.
6. **Provider kinds.** Only `kind = oidc` providers whose access tokens are signed JWTs verifiable with the provider's JWKS. Providers that issue opaque access tokens cannot use the exchange. RFC 7662 introspection is reserved and not part of v1. `github` providers MUST NOT have exchange clients.

##### ID tokens are not accepted as subject tokens

`subject_token_type` MUST be `urn:ietf:params:oauth:token-type:access_token` (or `urn:ietf:params:oauth:token-type:jwt`, treated identically). `urn:ietf:params:oauth:token-type:id_token` MUST be refused (`400 unsupported_token_type`).

Justification:
- An ID token's audience is the backend (the relying party that requested it), not lumi. Accepting a token whose audience is someone else is the textbook confused deputy: any other party that ever saw that ID token could present it.
- An ID token is proof that a person signed in *to the backend*. It is not an authorisation, granted by the provider, for the backend to call lumi. The access token is. Its `aud` names lumi, its `azp` names the backend, and its `scp` names the delegated permission that the person or tenant admin consented to at the provider.
- Accepting both would double the validation surface and the vectors for no capability gained.

The only place lumi reads an ID token presented by a backend is the reserved step-up extension (§9.12.7), where the ID token is bound to a lumi-issued nonce.

#### 9.12.2 Exchange clients

`exchange_clients(id, slug, provider_id, display_name, allowed_azp, required_scope, jwks, session_ttl_seconds, max_token_age_seconds, mfa_acr_values, rate_per_minute, enabled, provision, provision_per_minute, created_by, created_at, updated_at)`:

| Field | Rule |
|---|---|
| `slug` | `[a-z0-9-]{2,32}`, unique on the server. It names the client in `auth_method` (`exchange:<slug>`), audit and UI. |
| `provider_id` | An `oidc` provider. A client belongs to exactly one provider and never sees tokens of another. |
| `allowed_azp` | 1–8 exact strings: the backend's client id at the provider (Entra: its application id). They MUST NOT contain the provider's own `client_id` (lumi's) and MUST NOT appear in `allowed_azp` of another client of the same provider (`422 azp_in_use`), so one subject token can belong to one client only. |
| `required_scope` | One scope value, 1–128 bytes. The subject token's `scp` (Entra) or `scope` MUST contain it as a whole space-separated token, for example `lumi.exchange`. This proves a delegated (person-present) token minted for this purpose and refuses app-only tokens. |
| `jwks` | The client's public keys, **inline** (JWK Set, 1–4 keys, each with a unique `kid`, `kty` RSA ≥ 2048 bits or EC P-256, `use` absent or `sig`, no private members). Inline means lumi never fetches a client JWKS URL: no SSRF, no outbound call on the exchange path. Saving a key with private members (`d`, `p`, `q`, …) is refused (`422 jwk_private`) and the request body is not logged. |
| `session_ttl_seconds` | Default 3600, range 300–43 200 (§9.12.5). |
| `max_token_age_seconds` | Default 900, range 60–3600 (§9.12.3 step 9). |
| `mfa_acr_values` | 0–8 exact strings. When the subject token's `acr` equals one of them, or `acrs` (array) contains one, the provider's MFA counts (§9.12.6). An operator lists only values whose policy at the provider requires MFA (for Entra, an authentication context whose Conditional Access policy requires MFA). |
| `rate_per_minute` | Default 300, range 1–6000 (§9.12.8). |
| `enabled` | Default `true` on create. |
| `provision` | Default `false`. Lets the exchange create accounts (§9.12.11). |
| `provision_per_minute` | Default 20, range 1–100. Tries to create an account through this client, refusals included (§9.12.11). |

Provider `config` (§9.1) gains two keys:

- `exchange_audiences`: 1–4 exact strings, the `aud` values that mean "this lumi server" in the provider's access tokens (Entra v2: lumi's API application id). It is required before a client can be created on the provider (`422 exchange_audiences_required`).
- `stable_subject`: `sub` or `entra_oid` (§9.12.4). It is forced to `entra_oid` when `vendor = entra` and defaults to `sub` otherwise.

**Client authentication: `private_key_jwt` only (recommended and normative for v1).** `client_secret_basic`/`client_secret_post` and mTLS are not supported:
- `private_key_jwt` leaves no shared secret at lumi. lumi stores only public keys, so a database or backup theft (T20) yields nothing that can impersonate the client. The backend can keep its key in a KMS/HSM.
- Every assertion is short-lived, audience-bound and single-use (`jti`), so a logged or captured assertion cannot be replayed. A client secret is a static bearer credential.
- mTLS is unavailable behind the production TLS-terminating sidecar, and it would need a CA policy lumi does not have.

Admin routes (server admins, step-up, audited, `404` without `LUMI_TOKEN_EXCHANGE=on`):

- `GET/POST /admin/v1/providers/{id}/exchange-clients`
- `GET/PATCH/DELETE /admin/v1/providers/{id}/exchange-clients/{cid}`
- `POST /admin/v1/providers/{id}/exchange-clients/{cid}/keys` and `DELETE …/keys/{kid}`

No route returns key material beyond the public JWK. Exchange clients are configured only through the admin API, with no env variables per client (the same rule as providers).

#### 9.12.3 The request and its validation (vectors `sso/exchange.json`)

`POST /api/auth/exchange`, body `application/x-www-form-urlencoded` (RFC 8693 §2.1) or `application/json` with the same keys, at most 32 KiB. A form body with a repeated key, and a JSON body with a repeated key, a non-string value or trailing data after the object, is refused (`400 invalid_request`): two parsers must never read different values from one body (`TestExchange_JSONDuplicateKeysRefused`, `TestExchange_HTTPDuplicateJSONKeyRefused`).

| Key | Rule |
|---|---|
| `grant_type` | MUST be `urn:ietf:params:oauth:grant-type:token-exchange`. |
| `subject_token` | The provider access token, compact JWS, at most 16 KiB. |
| `subject_token_type` | §9.12.1. |
| `client_id` | The exchange client's `slug`. |
| `client_assertion_type` | MUST be `urn:ietf:params:oauth:client-assertion-type:jwt-bearer`. |
| `client_assertion` | §9.12.3 step 2. |
| `requested_token_type` | Absent or `urn:ietf:params:oauth:token-type:access_token`. |
| `audience`, `resource` | Absent, or exactly lumi's public base URL. Anything else → `400 invalid_target`. |
| `actor_token`, `actor_token_type`, `scope` | MUST be absent. Delegation chains and scope narrowing are not supported → `400 invalid_request`. |

Every check MUST hold, in this order. The first failure decides the answer. The 62 cases of `spec/vectors/sso/exchange.json` (Go reference `go/sso.ValidateExchange`, format in the family README) pin steps 1 to 15; the server runs them in `TestExchange_Vectors`. Errors use the RFC 6749 §5.2 shape `{"error": <oauth code>, "reason": <lumi reason>}`, never echo the token, and carry `Cache-Control: no-store` and `Pragma: no-cache`.

1. **Gate.** Feature on (§9.12.1). No `Origin` header. Body shape as in the table above. Failures: `404`, or `400 invalid_request` / `unsupported_token_type` / `invalid_target`.
2. **Client authentication** → `401 invalid_client` on any failure, with no finer reason sent (the reason is audited):
   - `client_id` names an enabled client whose provider is enabled and usable (§9.8 `secret_unavailable` counts as unusable).
   - The assertion is a compact JWS ≤ 8 KiB with `alg ∈ {RS256, ES256}`, and `kid` names a key in the client's inline `jwks` with a matching `kty`.
   - The signature verifies.
   - `iss` = `sub` = `client_id`.
   - `aud` is a single value equal to `<public base URL>/api/auth/exchange`.
   - `exp` > now and `exp − iat ≤ 300`, `iat ≤ now + 60`.
   - Any other claim is ignored, except the notice claims of §9.12.11, which are never an error of this step.
   - `jti` is 16–128 bytes and was never seen for this client. It is inserted into the replay store (§9.12.3a) with expiry `exp + 60 s`.
3. **Subject token form.** Three parts and ≤ 16 KiB, else `malformed`. Header `typ`, when present, ∈ {`JWT`, `at+jwt`, `application/at+jwt`}, else `bad_type`. `alg ∈ {RS256, ES256}`, else `alg_not_allowed` (`none`, every `HS*`, `PS*` and anything else are refused, so a public key can never act as an HMAC secret).
4. **Key.** `kid` present and in the **provider's** JWKS (the same cache as §9.5: 1 h, an unknown `kid` refreshes at most once per minute per provider, under the SSRF guard of §9.7), with a matching `kty`/`alg`. Else `unknown_kid`. Signature verifies, else `bad_signature`.
5. **Issuer.** `iss` equals the provider's issuer exactly, with the Entra multi-tenant template of §9.6 (`{tenantid}` = `tid` and `tid ∈ allowed_tenants`). Else `bad_issuer` or `tenant_not_allowed`. For Entra this means only v2.0 access tokens are accepted: the operator sets `accessTokenAcceptedVersion = 2` on lumi's API registration, and v1.0 tokens (`https://sts.windows.net/<tid>/`) fail `bad_issuer`.
6. **Audience.** `aud` is exactly one value (a string, or an array of length 1) and that value is in the provider's `exchange_audiences`, else `bad_audience`. Multi-audience tokens are refused: a token valid at several resource servers can be replayed by any of them.
7. **Authorised party.** `azp` is present (Entra v1 `appid` is not read, since v1 tokens already failed step 5), is in this client's `allowed_azp`, and is not the provider's `client_id`. Else `bad_azp`. This binds the token to the authenticated backend: backend B cannot spend a token minted for backend A, and an ID token issued to lumi itself (`azp` = lumi's client id, no `scp`) is refused here and again at step 8.
8. **Delegated, for this purpose.** `scp` (or `scope`) contains `required_scope`, else `bad_scope`. When `idtyp = "app"` is present, or `roles` is present without `scp`, → `app_only_token`.
9. **Time** (skew 60 s on clock-ahead checks only):
   - `exp > now`, else `expired`.
   - `nbf`, when present, ≤ now + 60, else `not_yet_valid`.
   - `iat` present and ≤ now + 60, else `bad_iat`.
   - `iat ≥ now − max_token_age_seconds`, else `token_too_old`.
   - `exp − iat ≤ 86 400`, else `lifetime_too_long`.
10. **Subject.** `sub` is 1–255 bytes, else `bad_subject`. In `entra_oid` mode, `tid` and `oid` MUST both be present and be canonical GUIDs, else `missing_stable_subject`. No fallback to `sub`, `email`, `upn` or `preferred_username` (fail closed).
11. **Provider restrictions** (§9.6), checked on every exchange: `tid ∈ allowed_tenants`, `hd` (where present), and the email allow-list only when JIT relies on it (it never matters here: accounts are created by domain rules only, §9.12.11).
12. **Replay.** Replay key = `jti` if present, else `uti` (Entra), else SHA-256 of the whole token. The key is inserted with expiry `exp + 60 s`, and a conflict → `replayed`. This runs **after** the signature, so unsigned garbage cannot fill the store. Each subject token is exchangeable **once**.
13. **Resolve the person** (§9.12.4). No confirmed identity, a pending pre-link, a disabled or erased account → `not_linked` (one answer for all, with no account-state oracle, as in §9.11). A `server_admin` account → `subject_not_allowed`. For a client with `provision`, §9.12.11 takes the place of `not_linked`.
14. **MFA gate** (§9.12.6) → `mfa_required`.
15. **Issue** the session (§9.12.5). *As built*, the session insert re-checks, in one transaction with it, that the client is still enabled, that the assertion's `kid` is still in the client's keys and that the provider is still enabled; otherwise `401 invalid_client` and no session. A disable or key removal that races an exchange therefore never leaves a session behind (`TestExchange_DisableRaceLeavesNoSession`, `TestExchange_KeyRemovalRaceLeavesNoSession`, `TestExchange_ProviderDisableRaceLeavesNoSession`).

OAuth error codes by step: 1 → `invalid_request`/`unsupported_token_type`/`invalid_target` (400); 2 → `invalid_client` (401); 3–14 → `invalid_grant` (400) with `reason` set to the step's reason; rate limits → `429 rate_limited` with `Retry-After`. `reason` is sent only after step 2 succeeded, so only an authenticated client learns why its token failed.

Success, `200` (RFC 8693 §2.2.1):

```json
{
  "access_token": "<lumi session token>",
  "issued_token_type": "urn:ietf:params:oauth:token-type:access_token",
  "token_type": "Bearer",
  "expires_in": 3412,
  "user": { "id": "…", "username": "…" }
}
```

The backend uses it as any session: `Authorization: Bearer` or `X-Lumi-Token`. It is not refreshable. The backend SHOULD cache it until `expires_in − 60 s`, share it across its instances, and exchange again only with a **new** provider token (step 12 makes every subject token single-use). A backend whose token library caches access tokens SHOULD force a fresh token when exchanging, so that step 9's age cap holds.

#### 9.12.3a Replay store

`exchange_replay(key_hash bytea primary key, kind text /* subject|assertion */, client_id, expires_at)`. An insert that conflicts means replay. It is shared by every server instance, because it lives in Postgres. Expired rows are swept every 5 minutes. The rate limits of §9.12.8 bound its size (≤ `rate_per_minute × (max lifetime + 60 s)` rows per client). Only the SHA-256 of a key is stored, never the token.

#### 9.12.4 Identity resolution and the stable provider subject

Linking stays `(issuer, sub)` (§10.1). Some providers issue a **pairwise** `sub` per application: Entra's `sub` in the backend's access token differs from the `sub` in the ID token lumi received at SSO login, so `(issuer, sub)` cannot find the person. The provider's `stable_subject` mode decides how the exchange matches:

| Mode | Recorded at interactive SSO login | Matched on exchange |
|---|---|---|
| `sub` (generic, Keycloak, Authentik; the default) | nothing new | the confirmed `external_identities (issuer, subject)` of this provider equal to the token's `(iss, sub)` |
| `entra_oid` (forced for `vendor = entra`) | `external_identities.stable_subject = "entra:" + lower(tid) + ":" + lower(oid)` from the ID token, when both are present and canonical GUIDs | the confirmed identity of **this provider** whose `stable_subject` equals the token's `entra:<tid>:<oid>` |

Rules:

- **Recorded only at interactive SSO login, and only while the feature is on** (*as built*). `stable_subject` is written (or checked) by the SSO callback (§9.3 step 5) after §9.5 and §10.1 resolved a confirmed identity, and only when `LUMI_TOKEN_EXCHANGE=on`. `link/confirm` and `link/complete` do not write it, and neither do the exchange, an admin pre-link (§10.1) or the CLI. An identity linked by those paths, or before the feature was turned on, becomes exchangeable only after the person's next interactive SSO login with it. An approval or a link of an access request (§10.7.4) does record it, when the request has one and the feature is on.
  - *To change (E9e; it may ship earlier, and the earlier the fewer dormant rows remain):* it is **always** recorded in `entra_oid` mode, with the feature on or off, by every path that has the person's validated ID token: the callback, `link/confirm`, `link/complete` and an account created at sign-in, each in the transaction that writes the identity. The pending link and ticket rows carry it from the callback. An account created by §9.12.11 has it from the start.
- **Notice gate (E9d, not built).** An account that an admin made from an access request (§10.7.4) has no record that its person saw the operator's notice until they first sign in. *Today* the exchange gives it a session all the same, because the approval confirms the identity and step 13 checks neither the record nor a first sign-in. This holds in **both** modes. The exchange MUST answer `not_linked` (audit reason `notice_missing`) while all three hold: `admitted_domain IS NOT NULL` (an **empty string counts**: it is what an approval stores when the request had no domain), `last_login_at IS NULL`, and the account has no notice record. A link that its user confirmed (§7.4) also carries `admitted_domain`; the gate makes no exception for it. It passes at once when the account has a notice record, and otherwise waits for the same single sign-in. The first interactive sign-in with that provider ends the gate. With E9e, a client with `provision` may bring the record itself, in its assertion. Tests: `TestExchange_ApprovedAccountNeedsNoticeFirst` (`sub` and `entra_oid`; with a domain and with an empty one), `TestExchange_ApprovedAccountAfterFirstSignIn`, `TestExchange_ConfirmedLinkNoticeGate` (with and without a notice record).
- **Immutable once set.** On a later SSO login, the ID token's `entra:<tid>:<oid>` MUST equal the stored value. Otherwise the login fails `403 sso_not_provisioned` (audit reason `stable_subject_mismatch`) and nothing changes. A NULL value is filled on the next login (the migration path for identities linked before this amendment: until then the exchange answers `not_linked`).
- **Unique per provider.** There is a partial unique index on `(provider_id, stable_subject)` where not NULL. A second identity presenting a stable subject that another identity already holds is refused (`409 identity_in_use`). Merging is an admin act: unlink, then pre-link.
  - *To change (E9e):* an identity that is already linked keeps working. When its sign-in proves a stable subject that **another row** of the provider holds, the sign-in by `(issuer, subject)` goes on as usual. lumi does not write the value as that row's `stable_subject`, moves nothing and merges nothing. It keeps the value on the row as a **conflict** (`stable_conflict`), and from then on the exchange answers `not_linked` for that person (audit reason `stable_subject_conflict`), whichever row holds the value, and ends the exchange sessions of both accounts. Admins are alerted: an audit row `idp.identity.conflict` with both users, and a notice in the panel on the provider and on both people. An admin ends it by unlinking one of the two; the next sign-in of the other records the value. Until then a sign-in with the provider opens the account whose row has the `subject`. Before the unlink the panel warns that the other account may be left without a way in, and shows the books it owns, so that they are moved first. `409 identity_in_use` stays for a **new** link or account.
- **Fail closed.** Missing `tid`/`oid` on the subject token → `missing_stable_subject`. Missing on the ID token → the SSO login still succeeds, the stable subject stays NULL, and the exchange answers `not_linked` for that person.
- **Never.** The exchange never matches or links by email, `upn`, `preferred_username`, `name`, `sub` across modes, or a claim from another provider. It never provisions because of the provider's `jit`; the only way to an account is §9.12.11.
- `oid` is immutable per user within a tenant and `tid` scopes it, so `tid+oid` cannot collide across tenants (T32).
- Data minimisation: the stable subject is stored like `sub` (an opaque pseudonymous id), appears in the data-subject export (§16.3) and is deleted on erasure. Audit payloads carry only its last 4 characters.

#### 9.12.5 The resulting session

| Property | Value |
|---|---|
| `auth_method`, `root_auth_method` | `exchange:<client slug>` |
| `client` | `exchange`. It is a new kind (`domain.ClientExchange`) that MUST NOT be accepted by `NormaliseClient`, so no login, register or redeem body can declare it. Ops origin `op:exchange` (SPEC-OPS §10.5 amendment); changesets and audit also record `exchange_client_id`, so a person and the book's admins see "via <display name>". |
| `exchange_client_id` | New nullable column on `sessions`. |
| `root_authenticated_at` | **NULL.** An access token proves neither when the person authenticated (`iat` is minting time, and refresh tokens mint for days) nor that they are present. `IssueSessionWithLineage` MUST NOT stamp `now` for this method (today it stamps every root session). `FreshlyAuthenticated` is therefore always false. |
| `step_up_at` | Never set in v1 (§9.12.7). |
| `parent_ref` | NULL. Nothing derives from an exchange session (§9.12.5 table below), so T28 holds trivially. |
| Expiry | `min(now + session_ttl_seconds, subject token exp, now + sso_session_ttl)`, stored as `root_expires_at`. A session whose computed expiry is less than 60 s away is not issued (`invalid_grant`, `expired`). |
| Sliding | **None.** `Validate` MUST NOT extend an exchange session. |
| Live sessions | At most 20 per `(client, user)`; issuing the 21st ends the oldest (`TestExchange_SessionCapPerUser`). |

**What an exchange session may do: a default-deny route allow-list.** It works like the `lpk_` allow-list (SPEC-AI §3.4). Every public route is denied to `client = exchange` unless listed, with `403 {"error":"exchange_forbidden"}`. A route added later is denied until someone lists it, and `TestExchange_RouteAllowlistLint` fails when a registered route is in neither list.

Allowed (within the person's effective capabilities, §6, folder ACL §8 unchanged):
- `GET /api/users/me`, `POST /api/auth/logout` (its own session only; `scope: device` → `403 exchange_forbidden`).
- Reads of the person's own organization and groups: `GET /api/org`, `GET /api/me/groups`.
- Restricted folder rules, read only: `GET /api/vaults/:vault/folders`. It answers exactly what the person's own session gets (§8.9): the rules whose folder the person can see, with allow-lists only for `folder.manage`; a folder hidden from the person is not named. Creating, changing, deleting or renaming a rule or folder stays denied, whatever the person may do (`TestExchange_ReadsFolderRulesAsThePerson`).
- Book and note work: vault list/read, `/changes`, book settings reads, notes CRUD, `/diff`, `/snapshot`, `/content`, `/state-vector`, `/ops`, `/outline`, `/structure`, changeset revert, files, WS tickets (`read` and `edit`), and `GET /api/events`.
- *As built* the list is `auth.ExchangeAllowedRoutes` in the server, and `TestExchange_RulesInStepWithSpec` keeps it in step with this section. Search, graph, backlinks and agenda reads are not listed yet, so they answer `403 exchange_forbidden` until a later change lists them here and there together.
- Members, roles and invites routes of a book, under the same capability checks as any session. A person who holds `members.manage` holds it through the backend too, because that is what "acting as them" means.

Denied, each on purpose:

| Surface | Decision | Why |
|---|---|---|
| `POST /api/auth/device/approve`, `/deny`, `/verify` | **Deny** (already true today: approval accepts `web`/`apple` only, so `client_not_allowed`) | Approval mints a durable session for another client, rooted in this person, and is the phishing-sensitive act of §11.4. An exchange session carries no proof of presence or intent. A compromised backend could approve an attacker's TUI code and turn an hour of access into a long-lived TUI session. See §11.7. |
| `POST /api/auth/device-links`, redeem as issuer | **Deny** | A device link would launder the exchange lineage into a `web`/`apple` session that passes client checks (device approval, AI confirmations). |
| `/api/auth/mfa/*` (enrol, remove, recovery codes), `POST /api/auth/step-up` | **Deny** | Enrolling an attacker's TOTP or removing a factor is account takeover with persistence. `step-up {password}` would be a password-guessing oracle for the backend. |
| `POST /api/users/me/password`, set password, `/api/auth/sso/*/link-start`, `link/complete`, `DELETE /api/users/me/identities/*` | **Deny** | They change how the person authenticates. |
| `POST /api/agent-tokens` (and list/revoke) | **Deny** | An `lpk_` outlives the exchange session (days or months), is not tied to the provider lineage, so provider or client disable would not end it, and minting is the person's own consent act (SPEC-AI §5). |
| `lpc_` calendar token create/rotate | **Deny** | A long-lived bearer feed URL; the same reasoning as `lpk_`. |
| `lpa_`, `lps_` | Unreachable | `lpa_` is CLI-only; the admin listener never accepts a public session. Stated so that no future route changes it. |
| AI confirmations (`/api/ai/confirmations/*` decide) | **Deny** (already true: decide accepts web/apple/tui) | Agent writes need human-only confirmation (SPEC-AI §6). A backend is not a human. |
| `/api/org/*`, `/api/groups/*` mutations; self-add; group self-join; grants | **Deny** (reads of the person's own org/group info allowed) | These are freshness-gated (`428`) or managing acts. An exchange session is never fresh, so they would otherwise loop on `428`. `403` tells the backend to stop. |
| `PUT /api/vaults/:vault/folders`, `DELETE …/folders/:id`, `POST …/folders/rename` | **Deny** (reading the rules is allowed) | They decide who sees a part of the book, and a rename moves many notes at once: the person does them in lumi. |
| Federation link create/delete, mirror and publish consent | **Deny** | Long-lived cross-server effects outside the person's view. |
| `GET /api/users/me/export`, account erasure | **Deny** | A bulk LGPD export to a third system and an irreversible erasure are the person's own acts. |
| Consent writes (`ai_consents`, ToS) | **Deny** | Consent is personal and recorded per interactive client. |

Freshness: an exchange session never receives `428 step_up_required`. Any freshness-gated route answers `403 exchange_forbidden`, so backends do not try a step-up they cannot complete.

Transparency (LGPD): the person's session list in web, Apple and TUI settings SHOULD show exchange sessions as "<display name> (aplicação conectada)" with the last use, and the person MAY end them. Ending them does not block the client: the next exchange works again. Blocking a client per person is reserved.

#### 9.12.6 MFA

The policy of §13.2 applies with no lumi factor ever presented, because the backend cannot present one:

1. **IdP MFA proven** means the provider's `trust_idp_mfa` is true **and** either
   - the subject token's `amr` (array ≤ 16 strings) satisfies §13.3's rule, or
   - `acr` equals, or `acrs` contains, a value in the client's `mfa_acr_values`.

   Entra v2 access tokens do not carry `amr`, so Entra deployments use an authentication context (`acrs`).
2. The account has an enrolled lumi factor → refused (`mfa_required`) unless IdP MFA is proven.
3. The policy requires a factor (`required`, or `required_for_admins` for org owners/admins) → refused (`mfa_required`) unless IdP MFA is proven. An enrolment-only session (§13.3) is never issued by the exchange: there is nobody in front of lumi to enrol.
4. Otherwise the session is issued. The audit records `mfa: idp|none`.

`mfa_required` is sent only to an authenticated client (§9.12.3), which needs it to send the person back to the provider with the MFA context. It reveals to that client that the account has a factor or falls under policy. This is accepted, because the client already acts as the person.

`server_admin` accounts are refused outright (§9.12.3 step 13), so the §9.10 rule "IdP MFA never counts for server admins" needs no exception here.

#### 9.12.7 Step-up (reserved extension, not in v1)

v1: exchange sessions never step up (§9.12.5). If a later wave needs exchange sessions to perform a freshness-gated action, it MUST use this mechanism and nothing weaker:

1. The backend calls `POST /api/auth/exchange/step-up/challenge` with its exchange session **and** a fresh client assertion. lumi answers `{nonce, expires_in: 300}`. The nonce is 32 random bytes, stored hashed, single use, and bound to the session, the client and the user.
2. The backend runs an interactive authorization request at the provider with `prompt=login`, `max_age=300`, `nonce=<lumi nonce>`, and the MFA context when one is needed.
3. The backend posts the resulting **ID token** with a fresh client assertion to `POST /api/auth/exchange/step-up`. lumi validates it with §9.5 except:
   - `aud` MUST equal one of the client's `allowed_azp` (the ID token was issued to the backend) and `azp`, when present, MUST equal it;
   - `nonce` MUST equal the stored challenge (constant time, consumed);
   - `auth_time` MUST be present and ≥ now − 300 s;
   - its stable subject (§9.12.4) MUST equal the session user's;
   - IdP MFA MUST be proven (§9.12.6) when the account has a factor or the action needs MFA.
4. On success, `sessions.step_up_at = now` (5 minutes), audited `auth.exchange.step_up`.

Analysis:
- The lumi-issued nonce makes the ID token unforgeable *for this challenge*. Neither a token the backend minted earlier nor one obtained for another purpose can match.
- `auth_time` gives the freshness that access tokens lack. lumi cannot verify that `prompt=login` was honoured, but `auth_time` within 300 s is what §13.4 already accepts for SSO step-up.
- `aud = backend` is acceptable here only because the nonce binds the token to a lumi challenge requested by the same authenticated client. It is the one case where the confused-deputy argument of §9.12.1 does not hold.
- What remains: the step-up proves the person re-authenticated at the provider recently. It does not prove they intended *this lumi action*, because the backend controls the UI that asked them to. A compromised backend can induce a re-authentication. For that reason, even with this extension, device approval, credentials, MFA, `lpk_`/`lpc_` and erasure stay denied (§9.12.5). The extension could unlock only grant and membership acts on books where the person already holds the capability.

#### 9.12.8 Rate limits and cost

- Unauthenticated (before step 2 succeeds): 20 failures per minute per client IP (§11.2 IP rule). *As built*, the second budget, 600 failed client authentications per minute, is kept **per client** and counts only failures whose assertion signature verified with one of that client's keys. Every other failure (unknown client, malformed or unsigned assertion, wrong key) counts per IP only, so garbage that merely names a client, whose id is no secret, cannot lock that backend out (`TestExchange_GarbageFromManyIPsDoesNotLockOutClients`).
- Per client: `rate_per_minute` exchanges (sliding window). 50 failed exchanges after client authentication within 5 minutes → that client gets `429` for 5 minutes and an audit `auth.exchange.client_throttled`. Only a holder of the client's key can trip it, so an outsider cannot use it to deny service.
- Per person: 30 exchanges per minute per `(client, user)`.
- Warm path: no outbound call (provider JWKS cached, client keys inline). Cost is two signature verifications, two replay inserts, one indexed identity lookup and one session insert. Budget: p99 ≤ 25 ms server-side warm. An unknown `kid` refreshes JWKS at most once per minute per provider, so tokens cannot be used to amplify outbound calls.

#### 9.12.9 Revocation

| Event | Effect | How fast |
|---|---|---|
| Provider disabled or deleted (§9.8) | Ends every session whose `root_auth_method` is `sso:<p>` **or** `exchange:<c>` for any client `c` of `p`. A deletion ends the exchange sessions in the same transaction as the delete (`TestExchange_DeleteProviderNotifiesStreams`) | Same transaction. REST `401` on the next request. WS sockets closed and SSE `session.ended` within **5 s** |
| Exchange client disabled, deleted, or a key removed | Ends every session with that `exchange_client_id` (removing a key assumes it may be stolen; the backend re-exchanges with the new key) | Same as above |
| Account disabled or erased | Existing path: sessions refused at once (`Check` → `revoked`), sockets closed and `session.ended` within 5 s | Immediate / 5 s |
| Identity unlinked (by the person or an admin), or a stable-subject mismatch at SSO login | Ends the exchange sessions of that user for clients of that provider | Same transaction, 5 s |
| MFA reset or admin password set (§7.4) | Already ends all the user's sessions, including these | Existing |
| Person disabled at the provider only | lumi does not learn of it. The next exchange fails at the provider (no new token), and the current session dies at its expiry | ≤ `session_ttl_seconds` (default 1 h, cap 12 h). This is strictly better than R5 (7 days) |
| The person ends it in settings | That session only | Immediate |

The feed's 60 s re-check stays as a backstop.

#### 9.12.10 Audit

New actions in §16.1:
- `auth.exchange.success` `{client, provider, user, subject_last4, mfa: idp|none, expires_at}`
- `auth.exchange.failed` `{client?, provider?, reason, ip}`. `client` is present only after step 2; the reason for a step-2 failure is audited, never sent.
- `auth.exchange.provision` (§9.12.11)
- `auth.exchange.client_throttled`
- `auth.exchange.sessions_ended {client|provider, count, cause}`
- `exchange_client.create|update|delete|enable|disable|key_add|key_remove` (step-up, old and new values without key material)
- `auth.exchange.step_up` (reserved)

Payloads never carry tokens, assertions, claims beyond the subject's last 4 characters, or JWK private members.

Success audits are one row per exchange, which is about one per person per hour per backend. The opt-in prune (§16.2) covers them.

#### 9.12.11 Accounts created through the exchange (approved by the owner 2026-12-23; not built)

By default the exchange creates nobody (§9.12.1 item 5). A server admin may let **one exchange client** have accounts created for people who use its backend and never opened lumi. This changes that item on purpose. Its two reasons are answered here: the backend shows the notice and signs a statement that the person accepted it, and only people a domain rule lets in get an account.

**What never changes.** Such an account is an ordinary one, never `server_admin`. The exchange never links an existing account, never matches by email, and gives the same session as in §9.12.5.

**Two parts ship first, on their own**, because they fix the server as it is today: erasure without a password (§16.3, wave E9c) and the notice gate for approved accounts (§9.12.4, wave E9d). Creating accounts (wave E9e) MUST NOT ship before both.

##### What the person sees (not normative)

This section describes the result when E9e is built. "The provider" is the company sign-in the server uses, for example Microsoft.

- **First use through the backend.** The person is already signed in to the backend with the provider. The backend shows the operator's privacy notice once, the person accepts, and they are working in lumi. They choose no username and no password. **A new person has no separate linking step**: the account is made for that provider identity.
- **Later uses.** Nothing to do. The backend gets a new short session by itself.
- **Opening lumi directly**, with the same provider, reaches **the same account**, with the same books:

| Where | How |
|---|---|
| Web | The provider's button on the sign-in page. |
| Mac app | The same button. The sign-in happens in the browser window the system opens, and returns to the app. |
| Terminal | `lumi login --sso <server>` shows a code and an address. The person opens the address, signs in on the web with the provider, checks the code and approves. |
| Desktop client (Linux, Windows) | The same flow with a code as the terminal. *Planned, not built.* |

- **The first time they open lumi directly**, the app says that the account was created through that backend and when, shows the notice again, and says where to export and erase their data.
- **When lumi already has an account with the same email**, nothing is joined by itself. The backend can only say "sign in to lumi once". The person signs in to the account they have and links the provider in its settings, or accepts the offer lumi makes at sign-in when the operator allows it, or an admin proposes the link and the person confirms it. This happens **once**; after it, every way above reaches that account.
- **When the server requires MFA**, it applies in each app. On the web and the Mac app lumi asks for its factor after the provider, unless the operator trusts the provider's own MFA and the sign-in had it. The terminal and the desktop client are approved from a session that already passed it. The backend cannot ask for a lumi factor, so it works only when the provider's MFA counts (§9.12.6); otherwise the person uses lumi directly.

##### Turning it on

`provision` on the exchange client (§9.12.2), default `false`. It stays under `LUMI_TOKEN_EXCHANGE=on`: with the variable off nothing is created, and accounts that exist keep signing in interactively.

A save with `provision: true` is refused (`422`) unless all of these hold. They are checked again at run time, and when one fails the exchange creates nobody (`not_linked`):

| Condition | Code | Why |
|---|---|---|
| The provider has a domain rule with `create` (§10.7.2) | `provision_needs_rules` | The rules say who is allowed. `jit` is not read: it can be unrestricted, and it was turned on for people who are in front of lumi. |
| The server has `LUMI_PRIVACY_VERSION` | `privacy_version_required` | Without a current version there is nothing to compare the acceptance with. |
| The removal key can be read (below) | `removal_key_unavailable` | Without it lumi cannot tell who left. |
| `entra_oid` mode: every identity of the provider, pending ones included, and every blocked request has a stable subject, proven, in conflict (§9.12.4) or reserved (below) | `provision_identities_unproven`, with the `count` | A person whose identity was linked without one looks new, gets a second account, and then cannot sign in to the first (`identity_in_use`). A disabled or blocked person would get in. |
| `sub` mode: at least one of the client's `allowed_azp` is **proven** | `provision_subject_unproven` | See below. |

- **Proven `azp` (`sub` mode).** A provider may give each application its own `sub`. An `azp` is proven when an exchange with a token of **that** `azp` found an identity that had signed in interactively, a server admin's own included (that exchange is still refused). Each value of `allowed_azp` is proven by itself, and accounts are created only from tokens of a proven one. The proof is dropped when the provider's `issuer`, `client_id` or `stable_subject` changes, and with the value when it leaves the list.
- **Dormant rows (`entra_oid` mode).** Most rows get their stable subject at the person's next sign-in (§9.12.4). For people who will not sign in, an admin settles each row, an identity or a blocked request, with `POST /admin/v1/providers/{id}/stable-subjects` (at most 500 rows a call, all or nothing, `lps_` with step-up, audited per row as `idp.identity.reserve`). It gives the row the person's `tid` and `oid`, read at the provider, as a **reservation**: an admin's statement that nobody has proven.
  - **Its own column.** A reservation is kept in `reserved_stable_subject`, never in `stable_subject`, and outside the unique index of §9.12.4. **Only the creation of an account by the exchange reads it, and only to stop.** Sign-in, linking, the resolution of an exchange and the block check of a sign-in never read it. Otherwise an admin could give someone's account to another identity, or keep a person out of their own.
  - **What is accepted.** `tid` and `oid` are canonical GUIDs, stored in lower case (`422 stable_subject_invalid`). `tid` is in the provider's non-empty `allowed_tenants` and, when the row has an issuer with a tenant, is that tenant (`422 tenant_not_allowed`). The value is not twice in the call, and no other row of the provider has it as proven, in conflict or reserved (`409 stable_subject_in_use`, with the row). A row that has a proven value takes no reservation (`409 stable_subject_proven`).
  - **It can be corrected.** The same route replaces a reservation, or clears it with `null`; the audit has the last 4 characters of the old and the new value. A correction leaves no removal mark.
  - **A proven value always wins.** When an interactive sign-in proves a value, the same transaction writes it and clears that row's reservation, equal or not. It also clears the same value where it is reserved on **another** row of the provider, because that reservation was wrong. A reservation cleared because it was wrong is audited (`idp.identity.reserve_cleared`) and shown to admins. A row left without any value is dormant again, so the condition above stops creation until it is settled. A reservation can never make a sign-in fail. When another row already holds the value as **proven**, §9.12.4 applies: the sign-in works, the exchange stops for that person, admins are alerted.
  - **It is shown.** The panel says "N reserved, unverified" on the provider and on the client, and asks for confirmation of that number when `provision` is turned on. The audit row of that save has it (`reserved_unverified`).
  - A row can also be removed instead (unlink, or forget a block). The panel says that the person then counts as new, unless an unlink leaves a mark (below).
  - An admin pre-link (§7.4) on a provider that has a client with `provision` MUST carry `tid` and `oid` too, reserved under the same rules.
- **Who may change it.** Turning `provision` on needs an `lps_` session with step-up (`403 session_required` for `lpa_`). While it is on, so does every change that widens who gets in or who can ask: the client's keys, `allowed_azp`, `required_scope`, `mfa_acr_values` and `provision_per_minute`; the provider's rules, `allowed_tenants`, `issuer`, `client_id`, `vendor`, `stable_subject`, `exchange_audiences`, `default_org_role` and `trust_idp_mfa`; and **enabling again** a client that has `provision`, or a provider that has such a client. Turning `provision`, the client or the provider off, and removing a key, stay possible with what they need today, so that an incident can be stopped fast.

##### The acceptance, inside the signed assertion

The statement about the notice is **part of the client assertion** (§9.12.3 step 2), not of the request body. The backend's key signs it, so a proxy or a log cannot add or change it, and lumi can show later which key said it. Four more claims:

| Claim | Rule |
|---|---|
| `lumi_privacy_version` | The version of the operator's privacy notice that the person accepted. MUST equal `LUMI_PRIVACY_VERSION`. |
| `lumi_accepted_at` | When: RFC 3339 **with a zone**, at most 60 s in the future and at most 24 h old. |
| `lumi_tos_version` | Required, with the same rule as the version above, only when the server has `LUMI_TOS_VERSION`. |
| `lumi_subject_token_sha256` | base64url, without padding, of the SHA-256 of the exact `subject_token` string of this request. It ties the statement to this person's token: without it, one acceptance could serve for anybody. |

- **They are read only when no account answers** (and by the notice gate). For a person who has an account they are ignored: a backend cannot renew or change a record. A client without `provision` may send them; they do nothing.
- **An old version is refused**, also when the person accepted before the change: they did not see the current text. **24 hours** is enough for a retry or a short outage. An older acceptance was given for something else, long before this account.
- **The backend identifies nobody.** There is no claim or field for a name, an email, a domain, a group or a role. Everything about the person comes from the provider's token.
- **The notice** MUST say that an account is created in lumi, who the controller is, what is stored (§16.3), the removal hash with its purpose and time, the address where the person signs in to lumi by themselves, and how to reach the operator about their data. The backend SHOULD show that address again after the account exists.
- **What the record is.** lumi stores that the person **acknowledged the notice**, as the backend stated it. It is called consent only when the operator's legal basis is consent; UI text says "ciência do aviso" / "notice acknowledged" otherwise.

##### Which claims the domain rule reads

The person's domain is that of §10.7.1, read from the **access token**, with stricter rules. Many access tokens carry no email. No usable domain means no account.

1. **A verified email** in the token (§10.5: `email` with `email_verified: true`, or `xms_edov: true` for Entra). It is the preferred evidence.
2. **Vendor `entra` without one**: the domain of `preferred_username`. It decides **admission only**: never the identity, never a link, never `users.email`.
3. **Nothing else.** Not `upn`, `unique_name`, `name` or `sub`; not userinfo or Graph (no outbound call on this path); nothing the backend says.

**Guests.** On vendor `entra` **both** kinds of evidence need all of these: `tid` in a non-empty `allowed_tenants`; `acct` **present** and `0`; `idp` absent or equal to `iss`; no `#EXT#` in `preferred_username` or `upn`. At an interactive sign-in a verified email skips the guest check (§10.7.1) and `acct` may be absent; here nobody is in front of lumi to notice a guest who got in.

The operator adds `acct`, and `email` with `xms_edov` where possible, as optional claims of lumi's API registration. They SHOULD turn on "assignment required" for lumi at the provider, and MUST test with a real external member of the tenant before turning `provision` on; the panel says both.

Then `Admit` (§10.1 step 4) decides with the provider's rules: `create` goes on, `ask` records a request, `block` records nothing.

##### Order (replaces §9.12.3 step 13 for a client with `provision`)

1. A confirmed identity of an active account → as today, after the notice gate of §9.12.4. A `server_admin` → `subject_not_allowed`.
2. Everybody else, whatever the cause, takes the same path:
   1. **Limit**: `provision_per_minute` → `429 rate_limited`. Every try counts, also one that ends in a refusal.
   2. **Notice**: `notice_required` (a claim is missing), `notice_unbound` (the hash is not that of this token), `notice_version_outdated` (either version differs; the answer adds `privacy_version`, and `tos_version` when the server has one, so the backend can show the current text), `notice_time_invalid`. This runs before any look at accounts and before anything about the person is stored.
   3. **Refusals, one answer** → `not_linked`, with the cause only in the audit: a condition above no longer holds, an `azp` that is not proven; a disabled account; a pending link; an identity of another provider; an identity blocked in §10.7; a person who erased the account or removed the link (below); a reserved stable subject; a stable subject in conflict; no domain, or a guest; a rule that asks or blocks; an email that an account already holds; a full request queue.
   4. **MFA** (§9.12.6), as if the account existed, with the policy of the organization it would join → `mfa_required`. No account is made for someone who could not get a session.
   5. **Create** the account and its session in one transaction (next).

**Failures.** Nothing in item 2 counts toward the 50 failures of §9.12.8: `provision_per_minute` is its bound. Otherwise a morning with many new people would lock the backend out for everybody. The subject token is spent all the same (step 12), so after `notice_required` the backend asks its provider for a new one and signs a new assertion.

**What a backend can infer.** The answer never names a cause, and the `notice_*` reasons depend only on the request and the server's settings. But a backend that knows a rule allows somebody, and gets `not_linked`, learns that **something** stands in the way: a held email, a block, an erasure, a disabled account. That hint cannot be removed without creating the account. It is accepted (R29).

##### One order of locks

Two requests, or a request and an admin, may decide about the same person at once. *Today* the lock covers `(issuer, subject)` only, and a sign-in that creates an account writes its stable subject after that transaction.

- **Every writer** of an identity, a request or a mark takes the locks of the person it touches in one transaction, always in this order: first all `(issuer, subject)` keys, then all stable-subject keys, each group sorted. The writers are:
  - a sign-in that creates an account (JIT or rule), and **a sign-in that changes a row that exists**: it fills `subject`, records a stable subject, clears a reservation or records a conflict;
  - both link paths, the **creation** of a pre-link, its **confirmation**, and the **expiry** of a pending link;
  - the exchange, approve, link, block, unblock and forget, reserve (also a correction), unlink and erasure.
- **Which keys.** The keys of the row as it is and as it will be: its `(issuer, subject)`, and every stable value it has (proven, in conflict or reserved) or receives. The stable key is made of the provider and the value, the same for all three, so a reservation and a creation for one person always meet. A writer that has no `subject` yet takes the stable keys only. A sign-in that only clears the same reservation on another row needs that value's key for it, not the other keys of that row.
- **Read again after locking.** The keys come from a row read before the lock, so they may be old. After taking the locks the writer reads the row again `FOR UPDATE`. When the row is gone, it stops or starts over as if it had never seen it. When the row's keys are not all among the locked ones, it **rolls back** and starts again with the new keys: it never adds a lock to those it holds, which would break the order. After 5 tries it fails with a retryable error and changes nothing; expiry leaves the row for its next run.
- A sign-in that creates an account inserts the stable subject **in the same transaction** as the account.
- Erasure and unlink write the mark, or the note that a mark is missing, **in the transaction that deletes**. Expiry of a link nobody confirmed leaves no mark: nobody left.
- Inside its transaction the exchange checks again: client and key valid, provider enabled and unchanged since it was read, `provision` on and its conditions, not blocked, not marked, not reserved, no open note of a missing mark for the issuer, email not held.
- **The loser** of two first requests for one person does not fail: it resolves the person once more, finds the account, and gets its session. Any other lost race creates nothing.

##### An account that already has the email

The addresses in the token (`email`, `preferred_username`, `upn`), **verified or not**, are compared with `users.email` of every account, disabled ones too, ignoring case. A match only **stops** the creation; it never links. An unverified address is enough to stop, because the worst it can do is to ask an admin.

- A match on a person a rule would create, and the rule outcome `ask`, record an **access request** in the existing list (§10.7.3), with its limits, retention and decisions, when `access_requests` is on. A second list would need the same protections again. It changes in this way:
  - `via_client`: the exchange client's slug, shown as "por <display name>" / "via <display name>";
  - `email_held: true` when an account holds one of the addresses. It names no account; candidates still come from a verified email only (§10.7.4);
  - `last_interactive_at`: the person's last try in front of lumi. A try through the exchange does not touch it;
  - in `entra_oid` mode the row has the stable subject and **no `subject`**: the token's `sub` is the backend's (§9.12.4). It is unique by `(provider_id, stable_subject)`, and the person's own later try fills in `subject` in the same row;
  - a block is found by `(issuer, subject)` **or** by proven stable subject, in both directions. A reservation on a blocked request stops only the creation by the exchange.
- **An admin's decision never finishes a link.** `link` proposes it. The account's own user confirms it from a **fresh** session (§7.4, as the server already asks). The screen shows the provider, the address, and "not verified" when it is not. Otherwise an admin could attach an identity of their own to somebody's account (T38). `approve` makes a separate, new account.
- **Without an admin**, the person signs in to the account they have and links the provider there (§10.2), or accepts the email offer (§10.1 step 3). The next exchange finds it. A plain sign-in with the provider does not link by itself, here as today.
- An account **without** an email cannot be matched. The new account then gets a username with a suffix when the name is taken, and the audit says so (`username_suffixed`). Residual R28.

##### What is stored

- **Account**: as §10.3 (username, unusable password, `display_name` from `name`, cleaned as in §10.7.3). `users.email` only from a verified email.
- **Organization and groups**: it joins the provider's organization with `default_org_role`, and the groups of the rule that let it in (§10.7.2). Group **mappings** are not applied: they settle at the first interactive sign-in (§9.12.1 item 5), so access that comes from a mapping is missing until then.
- **Sign-up policy**: `registration` is not read, as in §10.1 step 4. Closed sign-up closes the public form; here an admin named the domains and the client.
- **Identity**: confirmed, `last_login_at` empty, `admitted_domain` from the evidence, `created_via = exchange:<slug>`.
  - `sub` mode: `(issuer, sub)` of the access token, of a proven `azp`.
  - `entra_oid` mode: `stable_subject`, and `subject` **NULL**. The token's `sub` is not stored: it is not the one lumi gets, so a row under it would never match the person. The first interactive sign-in finds the row by stable subject from its ID token, writes the real `sub`, and only then goes on with §10.1. This lookup reaches only rows without a `subject`, never moves an identity that has one, and runs also with `LUMI_TOKEN_EXCHANGE=off`: otherwise turning the feature off would lock those people out.
- **Notice record**: a `user_consents` row with the versions and the time the backend stated, the time lumi received it, `via = exchange:<slug>`, and the `kid` and `jti` of the assertion. No IP: the address lumi sees is the backend's.
- **The person's own record.** At the first interactive sign-in lumi shows the notice itself, and the person acknowledges it before going on. This **always adds a second row** (`via = interactive`). *Today* the server skips the first-sign-in record for anyone who already has a row; for these accounts it MUST NOT, or the backend's word would stay the only evidence.

##### Somebody who left does not come back in silence

Erasure deletes everything that would let lumi know the person again, and unlinking deletes the identity. Without a trace, the next click in the backend would make a new account. So, from this migration on, **an erasure** (by the person or by an admin) **and an unlink** (by either) of an identity of an `oidc` provider leave a **removal mark**. Other kinds of provider have no exchange and leave none.

- **Value.** `HMAC-SHA256(key, m)`, one for the subject and one for each stable value the row has: proven, in conflict **or reserved**. A dormant person who is erased has only the reserved one, and without it the backend could bring them back. When the reservation was wrong, the mark stops only the exchange for somebody else, until their first interactive sign-in. `m` is, in order: `lumi/removal/v1`, the kind (`sub` or `stable`), the issuer, and the value. Each field is preceded by its length in bytes as a 4-byte big-endian number, so two different lists of fields never give the same bytes. The mark holds the value, the kind, the issuer, the time and the id of the key, and nothing else.
- **Key.** 32 random bytes used for nothing else, made at the first use, and only when the server has neither a stored key nor any mark; stored sealed by the server's keyring (§9.8) and sealed again by `lumi-server secrets rotate`. Rotation changes the seal, never the key: the old marks could not be computed again.
- **One key for every process.** The key is a single row with an id. Every transaction that writes or compares a mark reads that row under a shared lock, after the locks of the person; the first creation, the sealing by `secrets rotate` and a replacement take it exclusively. No process uses a key it kept in memory from before. Otherwise two servers, or one that did not see a replacement, would write marks that never match.
- **Without the key** (no `LUMI_SECRET_KEY`, the stored key does not open, or it is gone while marks exist) the exchange creates nobody. An erasure or an unlink still goes through, because the person's right comes first. The **transaction that deletes** then also writes a note that a mark is missing: the issuer and the time, nothing about the person. If the note cannot be written, nothing is deleted.
- **An open note closes the gate** for every provider with that issuer: `provision` is refused and the exchange creates nobody (`removal_key_unavailable`), also after the key works again. An admin opens it with `POST /admin/v1/providers/{id}/removal-gaps/accept`, which needs an `lps_` session with step-up **and a key that opens at that moment** (else `409 removal_key_unavailable`). The admin accepts that the people who left meanwhile are not known. The call lists the exact ids of the notes the admin saw; any other note stays open, also one with a lower number that was committed later. The audit (`idp.removal_gap.accept`) has the issuer, the count and the period. **A later miss is a new note and closes the gate again.**
- **A key that does not open is never replaced by the server.** Not at boot, not at the first use, not by `secrets rotate`, which stops with an error and leaves the key as it is. The fix is to bring back the old `LUMI_SECRET_KEY` (or set it as the previous one). When it is lost, the host operator runs `lumi-server secrets replace-removal-key`, which asks for confirmation and is audited. The old marks can no longer be compared, so in one transaction it stores a new key, deletes the old marks, and writes a missing-mark note for **every issuer that had any**. Each of those issuers then has to be accepted as above.
- With a mark, the exchange creates nobody, whatever the backend states, and records no request.
- **Only the person ends it**, by signing in interactively: any interactive sign-in that proves a value deletes the marks of that value in the same transaction, on a new identity and on one that already existed (for example the mark left by unlinking the other side of a conflict). If no rule lets them in, that sign-in records an ordinary request. **Approving a request ends the mark only when its `last_interactive_at` is later than the mark**; otherwise the approval is refused (`409 person_removed`), because the person has not come back by themselves.
- **How long** *(to be confirmed by the owner)*: while a provider with that issuer exists, and then for 12 months. The mark has the issuer of the person's token. For Entra the provider's issuer may be the template with `{tenantid}` (§9.6), so the comparison is by template: any tenant GUID in that place matches, also one that is no longer in `allowed_tenants`. Comparing the text as it is would find no provider and delete live marks. The same comparison decides which providers a missing-mark note closes. A daily job notes since when no provider matches, and forgets that when one matches again. Notes, open or accepted, stay as long as marks do.
- **Purpose and legal basis** *(legitimate interest suggested; counsel to confirm)*: to honour the person's own act of leaving. It is pseudonymous data, not anonymous: whoever has the key and the database can test a guess. It is named in the operator's notice and reviewed once a year.
- Limit: people erased or unlinked before the migration are not known, nor is one whose identity had no stable value at all, not even a reserved one, in `entra_oid` mode.

##### What the person can do

The exchange session does book work only (§9.12.5). It cannot export, erase, step up, enrol a factor or set a password, and `provision` changes none of that. Those rights are used in lumi itself:

- **Every account made this way can sign in interactively**, with the same provider, from the first day. That session is an ordinary SSO one: it exports and erases (§16.3), sees and ends the backend's sessions, and enrols a factor.
- **At the first interactive sign-in** the app also shows that the account was created through `<display name>` and when, with the ways to export and to erase.
- **Someone who cannot sign in** asks the operator, who can erase the account (`DELETE /admin/v1/users/{id}`). The export by an admin is specified (SPEC-ADMIN §2.9) and not built, so until then an admin sets a password for the person, who signs in and exports.
- **Turning off or deleting the provider** leaves these people without a way in, as any SSO-only account. The panel's existing count of accounts whose only sign-in it is includes them.

##### Audit

- `auth.exchange.provision` `{client, client_name, provider, user, subject_last4, azp, rule, evidence: verified_email|preferred_username, groups, privacy_version, tos_version?, accepted_at, kid, username_suffixed}`, written in the creating transaction: no row, no account. `client_name` is the display name at that time.
- `auth.exchange.failed` gets the true cause in `reason` (`provision_condition`, `provision_azp_unproven`, `provision_email_held`, `provision_removed`, `provision_reserved`, `stable_subject_conflict`, `provision_blocked`, `provision_disabled`, `provision_no_domain`, `provision_guest`, `provision_rule_ask`, `provision_rule_block`, `provision_queue_full`, `provision_rate`, `notice_*`), never an address. A new request also writes `sso.request.record`.
- `exchange_client.update` shows `provision` and `provision_per_minute`, old and new, and `reserved_unverified` when `provision` is turned on. `idp.identity.reserve` and `idp.identity.reserve_cleared` have the user or request id and the last 4 characters, old and new. Also `idp.identity.conflict`, `idp.removal_gap.accept` and `server.removal_key.replace` (above).

##### Tests

- On and off: `TestExchangeProvision_OffByDefault`, `TestExchangeProvision_EnableConditions` (every `422`), `TestExchangeProvision_ConditionsHoldAtRunTime`, `TestExchangeProvision_NothingWithFeatureOff`, `TestExchangeProvision_WideningNeedsSessionAndStepUp` (one case per setting, enabling the client or the provider again included; turning off does not)
- Stable subjects: `TestSSO_StableSubjectRecordedOnEveryPath` (sign-in, `link/confirm`, `link/complete`, exchange off), `TestExchangeProvision_DormantIdentityStopsEnable`, `TestExchangeProvision_ReservedStopsAndNeverSignsIn`, `TestExchangeProvision_AzpProvenOneByOne`
- Reservations: `TestReserve_InputRules` (GUID, tenant, twice in a call, held by another row, all or nothing), `TestReserve_CorrectAndClear`, `TestReserve_ProvenWinsAndClears` (own row, equal and different; another row), `TestReserve_NeverRefusesASignIn`, `TestReserve_CountShownAndAuditedOnEnable`, `TestStableConflict_SignInWorksExchangeStopsAdminAlerted`, `TestStableConflict_UnlinkEndsIt` (the mark goes with the next sign-in)
- Notice: `TestExchangeProvision_NoticeInAssertionOnly` (the same keys in the body do nothing), `TestExchangeProvision_NoticeBoundToToken`, `TestExchangeProvision_NoticeVersionAndTime`, `TestExchangeProvision_NoticeBeforeAnyAccountState`, `TestExchangeProvision_NoticeIgnoredForExistingAccount`, `TestExchangeProvision_FirstSignInAddsItsOwnRow`
- Who gets in: `TestExchangeProvision_NoDomainNoAccount`, `TestExchangeProvision_GuestRefusedWithBothEvidences`, `TestExchangeProvision_JITNotRead`, `TestExchangeProvision_BackendCannotNameThePerson`, `TestExchangeProvision_NeverServerAdmin`, `TestExchangeProvision_OrgRoleAndRuleGroups`, `TestExchangeProvision_MFARequiredCreatesNothing`
- Email: `TestExchangeProvision_EmailHeldRecordsRequestNeverLinks` (verified, unverified and disabled account), `TestExchangeProvision_RequestWithoutSubjectMergesWithSignIn`, `TestExchangeProvision_BlockByStableSubject`, `TestSSORequest_LinkConfirmNeedsFreshSession`
- Answers and limits: `TestExchangeProvision_OneAnswerForEveryRefusal` (same status and body for every cause), `TestExchangeProvision_LimitCountsRefusals`, `TestExchangeProvision_RefusalsDoNotLockTheClient`
- Leaving: `TestExchangeProvision_ErasedAndUnlinkedStayOut`, `TestExchangeProvision_InteractiveSignInEndsTheMark`, `TestExchangeProvision_ApprovalNeedsLaterInteractiveTry`, `TestRemovalMark_FieldsCannotShift`, `TestRemovalMark_KeyResealedOnRotate`, `TestRemovalMark_MissingKeyCreatesNobodyAndErases`, `TestRemovalMark_OnlyOIDC`, `TestRemovalMark_Retention` (the templated issuer included), `TestRemovalMark_ReservedValueMarked`, `TestRemovalMark_MissingNoteInDeletingTransaction`, `TestRemovalMark_AcceptNeedsSessionStepUpAndKey`, `TestRemovalMark_AcceptCoversListedNotesOnly`, `TestRemovalMark_LaterMissClosesAgain`, `TestRemovalMark_OneKeyAcrossInstances` (pg: two first uses at once; a replacement while another server runs), `TestRemovalMark_KeyNeverReplacedByItself` (boot, first use, rotate), `TestRemovalMark_ReplaceClosesEveryIssuer`
- The same account everywhere: `TestExchangeProvision_FirstInteractiveSignInFindsTheAccount` (`sub`, and `entra_oid` with a pairwise `sub`; also with the feature off), `TestExchangeProvision_StableLookupNeverMovesASubject`
- Races (pg, each pair of writers of the lock order): `TestIdentityLocks_OneOrder`, `TestIdentityLocks_RereadAndRetry` (the row gets its `subject` or loses its reservation between the read and the lock), `TestIdentityLocks_ErasureVersusFirstSignIn`, `TestIdentityLocks_PrelinkConfirmVersusExpiry`, `TestExchangeProvision_ConcurrentCreatesOneBothGetSessions`, `TestExchangeProvision_VersusInteractiveJIT`, `TestExchangeProvision_VersusErasure`, `TestExchangeProvision_VersusBlock`, `TestExchangeProvision_DisableRaceCreatesNothing`, `TestExchangeProvision_AuditInTheSameTransaction`
- Vectors: a new file `sso/provision.json` (evidence from access tokens, order of the refusals, assertion claims and times, mark values), Go reference `go/sso`. `sso/exchange.json` does not change: its cases have no `provision`.

---

## 10. Accounts: linking, JIT, group mapping

### 10.1 Resolving an identity (vectors `sso/linking.json`)

Given a validated identity `(issuer, sub)` from provider `p`:

1. `external_identities` has `(issuer, sub)` (and the link is confirmed, §7.4) → that user. Disabled → `sso_not_provisioned` (§9.11). The password lockout (`locked_until`) does **not** block SSO or the device flow: it protects the password, which SSO does not use. Done.
2. A link flow is running (`link_user_id` in the state) → link to that user unless `(issuer, sub)` is linked elsewhere (`409 identity_in_use`) or that user already has an identity of `p` (`409 identity_in_use`). Audit `auth.sso.link`.
3. **Email offer**: when `p.email_linking` is true, the email is verified (§10.5), its domain (the part after the last `@`, lower-cased, exact match, no sub-domains) is in `p.allowed_email_domains`, exactly one active local account has that email (`users.email`, case-insensitive), and that account has no identity of `p` yet → answer `#sso_error=link_confirm_required&sso_pending=<t>` with a short-lived ticket (`sso_link_tickets`, single use, 10 min, bound to `(p, issuer, sub)`, the candidate and the start's challenge). The app asks for that account's **password** (and second factor when it has one) and calls `POST /api/auth/sso/link/confirm {pending, username, password, verifier, mfa?}`. Success links and signs in; failure counts toward the account's lockout. The offer never reveals the username; the person must type it with the password.
4. **No account yet** (vectors `sso/rules.json`). An identity that an admin blocked is refused before anything else (`403 sso_not_provisioned`). Then:
   - **`p` has no domain rules** → **JIT** when `p.jit` is true and every restriction passes (when `allowed_email_domains` is set, a verified email in it; `tid`, `hd`, GitHub org) → create the account (§10.3). Otherwise the outcome is `ask`.
   - **`p` has domain rules** → the first rule whose domain equals the person's domain (§10.7.1) decides; when none does, `unmatched` decides. `create` makes the account as in §10.3 and adds it to the rule's groups; `ask` and `block` make none. `jit` and `allowed_email_domains` are not read here.

   Audit `auth.sso.provision` on a create, with the rule's domain when a rule decided. Neither JIT nor a rule ever attaches to an existing account, even one with the same email. Public sign-up may be closed: this step does not read `registration`.
5. **Not let in.** `ask` records an access request and answers `403 sso_request_pending` (§10.7.3), when `p.access_requests` is true and the queue has room. Everything else is `403 sso_not_provisioned`.

Steps 4 and 5 run for an ordinary sign-in only. A link flow (step 2), the panel's own login (§9.10), the token exchange (§9.12, except as §9.12.11 allows), an identity linked elsewhere, a disabled account, a pending link and a refusal by `tid`, `hd` or GitHub org never create an account and never record a request.

Never: link or match an account by username, `preferred_username`, `upn`, `name`, unverified email, or an email outside the allow-list; never match an exchange subject by anything but §9.12.4. A server admin MAY pre-link an existing account with `POST /admin/v1/users/{id}/identities {provider_id, subject}` (step-up, audited); the link stays pending until the user confirms it (§7.4). It is the migration path for Entra accounts without verified emails.

### 10.2 Link and unlink (signed in)

- `POST /api/auth/sso/:id/link-start` from a fresh session → a start URL → step 2 of §10.1. Freshness = `root_authenticated_at` (§9.8) within 5 min, or a step-up mark.
- The callback never links. It returns `#sso_link=<code>` (`sso_pending_links`, single use, 10 min), and only the starting session completes it with `POST /api/auth/sso/link/complete {code, verifier}`.
- `GET /api/users/me/identities` lists `{provider, issuer, linked_at, last_login_at}` (never `sub` in full: last 4 characters). `DELETE /api/users/me/identities/:id` unlinks, refused (`409 last_sign_in_method`) when it is the account's only way to sign in (no usable password and no other identity).

### 10.3 JIT provisioning and usernames (vectors `sso/username.json`)

- Username derivation, first candidate that is at least 2 characters after normalisation: the `username_claim` value, then the email, then `name`, then `user`. A username is visible to everybody, so a candidate never gives an address: when it holds `@`, only the part before the first `@` counts (Entra sends the UPN in `preferred_username`), and when that part holds `#EXT#`, in any case (an Entra guest, `ana_example.com#EXT#@tenant.example`), only what comes before `#EXT#` and before the last `_` in it (`ana`). Existing accounts keep their username. Normalisation: Unicode lower-case → canonical decomposition (NFD) with combining marks (`Mn`) dropped → every run of characters outside `[a-z0-9._-]` becomes one `-` → trim `-`, `.`, `_` from both ends → cut to 32 bytes → trim again.
- Reserved names are never assigned: `admin`, `root`, `system`, `lumi`, `api`, `support`, `owner`, `null`, `anonymous`. This list is authoritative (the server has none today); it also binds local registration from E2 on. A reserved or taken candidate becomes `<candidate>-2`, `-3`, … (cutting the base so the result stays ≤ 32 bytes); when `-50` is taken too, the derivation answers `username_exhausted` and the server appends `-` and 8 random hexadecimal digits instead, so nobody is kept out for lack of a name. A name that another new account takes between the check and the insert counts as taken: the next one is tried.
- Without an organization a JIT account gets no org role; otherwise it joins the provider's organization with `p.default_org_role`.
- The new account: random unusable password (`users.password_set = false`), `email` and `email_verified_at` when verified and no active account already holds that email (else `email` stays NULL), `display_name` from `name`, org role `p.default_org_role` (else the org default), consent recorded as an SSO sign-in consent (§16.3). It is never `server_admin`.
- The username is chosen once; later logins never rename.

### 10.4 Group mapping (vectors `sso/mapping.json`)

- `group_mappings(id, provider_id, claim, value, group_id, created_by, created_at)`; unique `(provider_id, claim, value, group_id)`.
- On **every** SSO login with provider `p`: `want` = the set of groups whose mapping value appears (exact, case-sensitive) in the claim's values (string or array of strings; anything else is ignored). Then for every group: if in `want` and the user has no row → insert `member` with `idp_provider_id = p`; if in `want` and a manual row exists → set `idp_provider_id = p` (role unchanged); if not in `want` and the row has `idp_provider_id = p` → clear it, and delete the row when `manual` is false. Rows from other providers and manual rows are never removed. A row carries one provider mark: a row already marked by another provider keeps that mark (v1 simplification; the row then follows that provider).
- Mapping grants the group role **`member` only**. `owner`/`maintainer` are set by people (§4.3). Mappings never target org roles or `server_admin`.
- Changes run in one transaction and then §6.7 propagation (revocation within 5 s).
- Deleting a mapping clears the provider mark from rows of its group **only if no other mapping of the same provider targets that group** (then deletes the rows that are not manual), with propagation; otherwise the next login settles them (`TestSSO_DeleteMappingKeepsOtherMappingsRows`).

### 10.5 What counts as a verified email

`email_verified` is the JSON boolean `true` (a string `"true"` is not), or, for Entra, `xms_edov: true`; for GitHub, the primary email with `verified: true`. Anything else is unverified. The domain rules ask for more than this from Google (§10.7.1).

### 10.6 Local passwords

- Local password login stays. JIT accounts have no usable password; they can set one from account settings after a fresh SSO sign-in (≤ 5 min) when `password_login = enabled` (not built: cut from E2; an admin or `lumi-server user set-password` sets it meanwhile).
- `users.email` is new (nullable, unique case-insensitively among active accounts); only a verified IdP email or an admin sets it in v1 (no self-service email verification yet).

### 10.7 Domain rules and access requests (vectors `sso/rules.json`)

A person who signs in at the IdP and has no account here is either let in by a rule or shown to an admin, who decides. It works the same with public sign-up open or closed.

#### 10.7.1 The person's domain

It is read from the validated token (§9.5) and is either one ASCII host name or nothing. With no domain, no rule matches.

1. **A verified email** (§10.5): its domain. On vendor `google` it counts only when the token's `hd` equals it, or when it is `gmail.com`: a personal Google account can hold a company address and keeps it after the person leaves.
2. **Without a verified email, on vendor `entra` only**: the domain of `preferred_username`, when **all** of these hold:
   - `tid` is in a non-empty `allowed_tenants`;
   - `idp` is absent or equal to `iss`;
   - `acct` is absent or `0`;
   - neither `preferred_username` nor `upn` contains `#EXT#`, in any case.

   The others are guests: their `preferred_username` is usually the address they have at home. A claim of an unexpected type counts as a guest. This domain is evidence for rules only. It never links, never offers a link, never fills `users.email`, and is always shown as not verified.
3. Anything else: no domain.

**Comparison.** The address has exactly one `@` with something before it. The domain has at least two labels of letters, digits and hyphens, and no final dot. Only the letters A–Z are lower-cased: Unicode lower-casing turns other characters into ASCII ones (the Kelvin sign becomes `k`). A domain with other characters counts only when converting it to punycode and back gives the same text; then its punycode form is compared. The comparison is exact: `mail.example.com` is not `example.com`. The API and the panel show the ASCII form (`xn--…`), so a look-alike is visible.

#### 10.7.2 Rules

`rules: {unmatched, items: [{id, domain, action, group_ids}]}` on the provider, in order.

- `action`: `create`, `ask` or `block`. `unmatched`: `ask` (default) or `block`; it is never `create`. With no `items` the provider has no rules, whatever `unmatched` says.
- `group_ids` only with `create`. The new account joins them as `member` with `manual = true`, so group mapping (§10.4) does not remove it. A deleted group leaves the rules. With several organizations the groups are of the provider's organization (§22.2 rule 11).
- An existing account is never touched by a rule: rules add nobody to a group later, and removing a rule removes nobody.
- A save replaces the whole list and refuses (`422`): `rule_domain_invalid` (not a domain of §10.7.1; no wildcards), `rule_domain_duplicate` (compared in ASCII), `rule_action_invalid`, `rule_groups_need_create`, `too_many_rules` (more than 200). An unknown group is refused as in a mapping. The domain is stored in ASCII; the panel may accept letters with accents and shows both forms before saving.
- The panel warns, and does not refuse, when a rule cannot match as configured (vendor `entra` without `allowed_tenants` and without the `xms_edov` claim) or when `create` names a public mail service (`gmail.com`): anyone can have an address there.
- A save needs what any change of the provider needs, step-up included. It leaves requests as they are; the person's next try follows the new rules.

#### 10.7.3 Requests

`sso_access_requests(id, provider_id, issuer, subject, stable_subject, email, email_verified, username_domain, name, suggested_username, state, attempts, first_seen_at, last_seen_at, decided_by, decided_at)`; unique `(issuer, subject)`; `state` is `pending`, `linking` (a link waits for the user, §10.7.4) or `blocked`.

- **One row per identity.** A new try updates its data, `attempts` and `last_seen_at`. A try through another provider with the same issuer moves the row to it, unless it is `blocked` or `linking`.
- **Limit**: 500 `pending` rows per provider. Beyond it a new identity is audited, gets no row and is answered `sso_not_provisioned`: nobody is told that a request waits when none does. Known identities still update theirs.
- **Data**: what the table lists and nothing else; no token, no groups (the next sign-in maps them). `stable_subject` is kept only when §9.12.4 would record it. `suggested_username` is that of §10.3, computed without reserving it.
- **Texts from the IdP are data.** Control, format and bidirectional characters are removed and the length is cut (name 200 characters, email 254 bytes) before storing. They are shown as text, never as a link.
- **Answers.** A recorded or waiting request: `sso_request_pending`. A blocked person, a `linking` one, requests off, a full queue: `sso_not_provisioned`. No answer says that an account with that email exists.
- **Settled rows.** Any path that links the identity or creates its account deletes the row in the same transaction, unless it is `blocked`: a block survives a link, an unlink and a refused pre-link.

#### 10.7.4 Decisions

All are admin API calls with step-up (§15.2), audited, each in one transaction that locks the row and checks again that the provider is enabled and that the state still allows the decision (`409 request_not_pending` otherwise). `block`, `unblock` and forget do not need the provider enabled.

| Decision | From | Effect |
|---|---|---|
| approve `{username?, group_ids?}` | `pending` | Creates the account as in §10.3 with the identity linked and confirmed. `users.email` is set only from a verified email. The username is validated as any other; without one the suggestion is computed again. The account is never `server_admin`. The person signs in the usual way next time, and every check of §9.6 runs then. |
| link `{user_id}` | `pending` | Creates a **pending** identity on that active account, exactly as an admin pre-link (§7.4): the user confirms it from their own session, it expires after 7 days, their sessions end and they see the notice. The row becomes `linking`. |
| block | `pending` | `blocked`. It beats every rule, `create` included, and JIT. |
| unblock | `blocked` | `pending` again. |
| forget | `pending`, `blocked` | Deletes the row, and with it the block. A new try starts from zero. |

- **Why a link waits.** The sign-in proved who holds the identity, not that this person owns the account. Without the user's confirmation an admin could link an identity of their own to someone's account and read their personal books (T4), or link the wrong person by mistake. A user with no way to sign in first gets a new password (§7.4).
- **After a link.** Confirmed → the row is deleted. Expired, refused, unlinked or the account gone → `pending` again.
- **Refused links**: `409 identity_in_use` when the account already has an identity of this provider, or the identity is linked or pre-linked elsewhere; `409 server_admin_links_itself` for a server admin, who links from their own session (§10.2).
- **Who.** `link`, and `approve` with `group_ids`, need an `lps_` panel session (`403 session_required` for `lpa_`), as adding a group member does (§15.1). A scoped token never gains from a request what it could not do by creating a user.
- **Candidates**: up to 3 active accounts whose `users.email` equals the request's **verified** email, compared as in §10.1 step 3. With an unverified email the list is empty: otherwise anyone could type a director's address and be offered as that director. It is a hint for the admin and no other answer carries it.

#### 10.7.5 Retention and privacy

- `pending` rows are deleted 30 days after the last try. Deleting the provider deletes its rows.
- `blocked` rows lose `email`, `username_domain`, `name` and `suggested_username` 12 months after the last try. `issuer` and `subject` stay, because deleting them would undo the block; the panel then shows the row by the subject's last 4 characters. Only unblock, forget or deleting the provider ends it.
- These deletions always run; `LUMI_AUDIT_PRUNE` does not control them.
- Purpose and legal basis: controlling access to the server, at the request of the person who tried to enter. The person gets the operator's privacy notice on the sign-in page. A request to erase or correct from someone without an account is answered by an admin with forget or block.
- `sub` is never shown in full (last 4 characters), in the API, the panel, the audit or logs. Audit rows carry ids and the provider's slug, never the email or the name.

---

## 11. Device flow (TUI and CLI)

### 11.1 Endpoints

| Route | Auth | Body / answer |
|---|---|---|
| `POST /api/auth/device/code` | none | `{client: "tui"|"cli", label}` → `200 {device_code, user_code, verification_uri, verification_uri_complete, expires_in: 600, interval: 5}` |
| `POST /api/auth/device/token` | none | `{device_code}` → `200 {token, user, expires_at}` or `400 {"error": authorization_pending | slow_down | access_denied | expired_token | invalid_grant}` |
| `POST /api/auth/device/verify` | session (web) | `{user_code}` → `{client, label, created_at, requester}` (requester = truncated IP) or `404 invalid_user_code` |
| `POST /api/auth/device/approve` / `/deny` | session (web or apple only, never `exchange`, else `403 client_not_allowed`); approve needs a fresh session as §10.2, else `403 reauth_required` | `{user_code}` → `204` |

`verification_uri` is §11.6's effective URI (by default the web app's `/#/dispositivo`); `verification_uri_complete` adds `?code=<user_code>` (§11.6). Every device route answers `404` until an identity provider is configured. The MFA check on approval is not built (cut from E2).

### 11.2 Codes

- `device_code`: 32 random bytes, base64url; stored as SHA-256. `user_code`: 8 characters from `BCDFGHJKLMNPQRSTVWXZ`, shown as `XXXX-XXXX`; input is upper-cased and stripped of `-` and spaces; stored as SHA-256; unique among live codes.
- Expiry 600 s. At most 5 live codes per client IP; `POST /device/code` limited to 10 per minute per client IP and 300 per minute globally; `verify` limited per session (below), per approving user (10 failures per 10 min) and globally (1 000 failures per 10 min, then every verify is `429` for a minute).
- **Client IP.** Behind the production Tailscale userspace sidecar every connection comes from loopback, so per-IP limits and the IP shown to approvers would be meaningless. The client IP is the socket address, or, when that address is in `LUMI_TRUSTED_PROXIES`, the first untrusted hop of `X-Forwarded-For` (or `Tailscale-User-Login`'s node when the sidecar sets it). With no usable IP the per-IP limits fall back to the global ones and the approval page shows "origem desconhecida" instead of an address. The same rule serves §9.3 and the login rate limits.

### 11.3 State machine (vectors `device-flow/flow.json`, Go `spec/go/deviceflow`)

States: `pending`, `approved`, `denied`, `consumed`, `expired`. Events and answers:

| State | Event | Result |
|---|---|---|
| any live (`pending`, `approved`, `denied`) | `t ≥ expires_at` | → `expired` |
| `pending` | `poll` earlier than `last_poll + interval` | `slow_down`, `interval += 5` (stays `pending`) |
| `pending` | `poll` otherwise | `authorization_pending` |
| `pending` | `approve(user)` (the approving session authenticated or stepped up within 5 min) | → `approved` (bound to that user) |
| `pending` | `deny` | → `denied` |
| `approved` | `poll` (interval respected) | → `consumed`, answer `token` (a session for the approving user, `client` from the code, `auth_method: device`, `root_auth_method` and expiry cap from the approving session, §9.8) |
| `approved` | `poll` too early | `slow_down` (stays `approved`) |
| `denied` | `poll` | `access_denied`, → `consumed` |
| `expired` | `poll` | `expired_token` |
| `consumed` | `poll` | `invalid_grant` |
| unknown code | `poll` | `invalid_grant` |
| not `pending` | `approve` / `deny` | `404 invalid_user_code` (the page says the code is invalid or expired) |

`verify` with an unknown code counts one failure for the approving session. Once 5 failures fall inside the last 600 s, every `verify` (right or wrong) answers `429 rate_limited` with `Retry-After` and is not counted, until the oldest failure leaves the window (`device-flow/ratelimit.json`). `last_poll` is updated by every poll, including `slow_down`. User-code input is upper-cased with `-` and spaces dropped; any other character outside the alphabet makes it invalid (`device-flow/usercode.json`).

### 11.4 Approval page and phishing

The web page `/#/dispositivo` shows: "Entrar no <cliente> '<rótulo>'?", the request time and the truncated requester IP, and the warning "Só aprove se foi você quem pediu este código agora." The code from `verification_uri_complete` is prefilled but never auto-approved: approval is an explicit click ("Aprovar") with `Enter` never bound to it. The session that approves must satisfy the MFA policy (§13). Audit `auth.device.approve|deny|token`.

### 11.5 Clients

`lumi login --sso <server>` (and `lumi login` when `/api/info` `password_login` is `admin_only` or `disabled`) runs the flow, shows the user code and the URL (and a QR code when the terminal supports it), polls at `interval`, and stores the session in `tokens.yaml` as today.

### 11.6 Configurable verification URI (LUMI-343, built)

- `LUMI_DEVICE_VERIFICATION_URI`: an absolute URL set **only** by the host operator in the environment. It is not available through the admin API, org policy or `server_settings` (D3, T35). The server validates it at boot and **refuses to start** when it is invalid (fail closed, no silent fallback):
  - scheme `https`; `http` is allowed only for the hosts `localhost`, `127.0.0.1` and `::1` (dev);
  - no userinfo, no query string, length ≤ 512 bytes;
  - its origin (scheme, host, port) MUST be in `LUMI_ALLOWED_ORIGINS`. A page that approves devices calls the API from a browser, so it must already be an allowed origin. This also keeps the URI on a host the operator already trusts for the web app;
  - a fragment is allowed (the web app routes by fragment).
- Unset: `LUMI_WEB_BASE_URL` (else the first allowed origin) + `/#/dispositivo`, as before.
- `verification_uri_complete`: when the URI has a fragment, `?code=<user_code>` is appended inside the fragment, otherwise as a query. The code is never auto-approved (§11.4).
- Tests: `TestDeviceFlow_VerificationURIValidation` (table), `TestDeviceFlow_VerificationURINotSettableByAdmin`, `TestDeviceFlow_InvalidURIRefusesBoot`.
- Not built (MAY, later): `/api/info` publishing the effective verification origin, and the TUI printing the URI's host on a line of its own ("Abra em: <host>") next to the full URI and QR code.

### 11.7 Approval from the Mac app; who may approve

- **Mac app** (built).
  - The palette command `device-approve` ("Aprovar login de dispositivo"; no default key, SPEC-KEYMAP lists it as palette-only) and the deep link `lumi://device?code=<user_code>[&server=<url>]` open the approval sheet.
  - The deep link is validated strictly: `code` only from the §11.2 alphabet (dashes and spaces stripped); `server`, when present, MUST equal an existing signed-in account's `server_url` exactly, and otherwise the person picks the account. It never adds accounts or books, and it never approves by itself.
  - The sheet calls `/device/verify` and shows the same facts as §11.4: client, label, request time, truncated IP, the warning, and the account it approves for.
  - Keyboard: focus starts on **Recusar**. `Return` acts on the focused button only, so it approves only when **Aprovar** holds the focus; "Aprovar" is never the sheet's default action (no `.defaultAction`), and `Esc` closes.
  - The server answers an approval from a session that is not fresh (§10.2) with `403 reauth_required`. The sheet then runs the Mac step-up (password and factor, §13.4) and retries once; still not fresh after the step-up stops without a loop, and a cancelled step-up approves nothing.
  - Tests: Apple `DeviceApprovalTests` (strict parse, never auto-approves, step-up once, no loop).
- `POST /api/auth/device/code` MAY add `verification_uri_app: "lumi://device?code=<user_code>"` to its answer, which the TUI would show as a second option on macOS only. Not built.
- **Exchange sessions MUST NOT approve or deny** (normative):
  - Approval is the step where a person proves, in front of lumi, that they want *this* terminal signed in. An exchange session carries neither proof of presence (`root_authenticated_at` is NULL) nor proof of intent (the backend owns the UI).
  - The device session would inherit the exchange root and its expiry cap (§9.8), so it would die within the exchange TTL. That makes it useless to the TUI anyway.
  - A backend-hosted page that wants to help SHOULD link to the lumi verification URI with the code prefilled, never call `approve`.
- `POST /api/auth/device/approve`, `/deny` and `/verify` keep `web` or `apple` only (`403 client_not_allowed`). `TestExchange_CannotApproveDevice` pins this for `client = exchange`.

---

## 12. Password login policy and lock-out safeguards

- Policy `password_login ∈ {enabled, admin_only, disabled}` in `server_settings` (SPEC-ADMIN §3.9 registry row; editable, live). `admin_only`: only `server_admin` accounts may sign in by password (the break-glass path stays usable). `disabled`: nobody signs in by password on `/api/auth/login`; the admin panel's password login follows `admin_only` semantics regardless (server admins keep it) unless the CLI disables it.
- Moving away from `enabled` MUST be refused (`409 sso_admin_required`) unless the request comes from a server-admin session whose own `auth_method` is `sso:<p>` with `p` enabled, and at least one other server admin or org owner has an identity linked to an enabled provider (two people can still get in).
- Disabling or deleting the last enabled provider while `password_login ≠ enabled` is refused (`409 last_provider`). Disabling any provider shows how many accounts would lose their only sign-in method.
- **Break-glass (CLI on the host, audited `cli.*`)**: `lumi-server policy set password_login enabled`, `lumi-server user set-password <user>`, `lumi-server user mfa-reset <user>`, `lumi-server admin grant <user>` (exists). These never go through HTTP. `TestCLI_BreakGlassRestoresPassword` covers them.
- Login refusals keep SPEC.md's rules: a password login refused by policy answers the generic `401 invalid_credentials` (no policy oracle) and never increments `failed_logins` (a policy-refused attempt cannot lock an SSO user out), and `GET /api/info` publishes `password_login` and the providers list so clients choose the right screen.

---

## 13. Multi-factor authentication

### 13.1 Factors

- **TOTP** (RFC 6238): SHA-1, 6 digits, 30 s step, accepted window ±1 step; the secret (20 random bytes) is encrypted with `LUMI_SECRET_KEY` (§9.8); the factor row stores `last_step`, and a code for a step ≤ `last_step` is refused (replay).
- **WebAuthn / passkeys** (not built in E4): registration and assertion per WebAuthn Level 2; RP ID = the web app's registrable host; user verification `required` for server admins and for step-up, `preferred` otherwise; sign counters checked when non-zero.
- **Recovery codes**: 10 codes of 10 characters (`[a-z0-9]`, shown grouped `xxxxx-xxxxx`), generated at first enrolment and on demand (regenerating voids the old set), stored as SHA-256, each single use.

### 13.2 Policy

`mfa ∈ {off, optional, required, required_for_admins}` in `server_settings`; default `optional` once an organization exists and `off` without one (no change for existing servers). `off` only means "never required": users may enrol factors whenever `LUMI_SECRET_KEY` is set, and an enrolled factor is always asked. `required_for_admins` covers server admins and org owners/admins. An organization may ask for more, never less: the strictest value among the server's and the person's organizations' applies (§22.3, M3).

### 13.3 Login

- A password login of an account with a factor (or that the policy requires to have one) answers `401 {"error":"mfa_required","mfa_token":"lmf_…","methods":["totp","webauthn","recovery"]}`; `POST /api/auth/mfa/verify {mfa_token, method, code | assertion}` finishes it. `mfa_token`: single use, 5 min, bound to user and client; 5 wrong codes kill it, and each wrong code counts toward the account lockout (SPEC.md). At most 10 codes per account per 15 min. Errors: `invalid_code`, `invalid_mfa_token`, `no_factor`, `mfa_required_by_policy` (removing the last factor when the policy requires one).
- **Enrolment, not lock-out**: when the policy requires a factor the account lacks, the login succeeds with an **enrolment-only session** (`restricted: "mfa_enrolment"`) that may only call `/api/users/me`, `/api/auth/mfa/*` enrolment routes and logout. Everything else answers `403 mfa_enrolment_required`. An enrolment-only session lasts 1 h and does not slide. Adding a factor to a full session needs a fresh step-up. Clients show the enrolment screen.
- **SSO**: the IdP's MFA counts when the provider's `trust_idp_mfa` is true (never `github`) and the ID token's `amr` (an array of at most 16 strings, compared exactly) contains `mfa`, `otp`, `hwk`, `fido` or `sc`, or `swk` together with another value. Otherwise, if the user has a factor, the callback issues no session and redirects to `#sso_mfa=<mfa_token>&sso_methods=<m,…>` (single use, 5 min, 5 wrong codes per challenge, counted toward the account lockout); `POST /api/auth/sso/mfa {mfa_token, method, code}` returns `{sso: <handoff code>}`, redeemed with the original PKCE verifier, and the session keeps the SSO lineage. If the policy requires a factor the user lacks, the handoff yields an enrolment-only session (`device_link_codes.restricted`, migration 0025). `link/confirm` answers `401 mfa_required` and links nothing until the factor passes.
- **Token exchange**: §9.12.6 (no lumi factor is ever presented; a factor or a requiring policy needs proven IdP MFA).
- The TUI accepts TOTP and recovery codes at a password login; WebAuthn-only accounts sign in to the TUI through the device flow (§11), where the browser does WebAuthn. A policy can therefore require WebAuthn without stranding TUI users.

### 13.4 Step-up

SPEC-ADMIN §7.3 step-up (`POST /admin/v1/confirmations`) asks, for an `lps_` session, the password **and** a factor when the admin has one (WebAuthn with user verification or TOTP). The public API's privilege actions (org self-add, group self-join, provider-sensitive grants, password set after SSO, device approval) use `POST /api/auth/step-up {password | mfa}` or a **fresh SSO re-authentication** (`GET /api/auth/sso/:id/start?step_up=1`, with `prompt=login` and `max_age=300`, the ID token's `auth_time` at most 5 minutes old and its `sub` equal to the session user's linked identity) → a 5-minute step-up mark on the session (`sessions.step_up_at`). An account with an enrolled factor must present it on every path. SSO-only accounts therefore always have a step-up path (`TestStepUp_SSOReauth`). The panel's §7.3 confirmations accept the same SSO re-authentication through the BFF for SSO-only admins.

*Not built (2026-12-23):* `POST /api/auth/step-up` asks for a password always, and `step_up=1` does not exist. An SSO-only account passes a freshness gate only by signing in again, which gives a new session that is fresh for 5 minutes (`FreshlyAuthenticated`).

- A privilege action on the public API without a fresh step-up answers `428 {"error":"step_up_required"}`. The client calls `POST /api/auth/step-up {password}` (wrong password `401 invalid_credentials`; after 5 wrong passwords per user in 15 minutes `429 rate_limited`; these do not count toward the login lockout of §12), which answers `{expires_at}`, and retries within 5 minutes.
- Step-up works with the password alone when the account has no factor or the server has no `LUMI_SECRET_KEY`.
- Exchange sessions never step up in v1 (§9.12.7): every freshness-gated route answers them `403 exchange_forbidden`, never `428`.
- Step-up marks persist on the session rows (`sessions.step_up_at`, `admin_tokens.step_up_at`, migration `enterprise_mfa`) and survive a restart.
- Panel: `POST /admin/v1/step-up {password, method?, code?}` → `{expires_at}`; `401 invalid_credentials|mfa_required|invalid_code`; `409` for an `lpa_` token (SPEC-ADMIN §7.3).

### 13.5 Recovery and resets

Lost factors: recovery codes; else a server admin resets the user's factors (`POST /admin/v1/users/{id}/mfa/reset`, step-up, audited, ends the user's sessions); the last server admin uses `lumi-server user mfa-reset` on the host.

---

## 14. Federation v2

### 14.1 What stays

Per-book links, Ed25519 server keys, the signed control state, `NetPolicy`, revocation notices, mirrors and publish mirrors (`SPEC-ESPELHO-SELADO`) all stay. `LUMI_FEDERATION_OPERATORS` stays the fallback for linking with untrusted peers. Org trust is an **additional, optional** layer (brief decision 10).

- **Invites** (`POST /api/vaults/:vault/federation-invites`). An invite lives 7 days by default and at most **30 days**; a later `expires_at` is brought back to 30 days, and the answer carries the real one.
- **An invite is worth what its author may still do.** When a peer accepts it, home checks again that the author is an active account that holds `vault.federate` on the book (and `vault.manage` for a publish mirror), by any path. If not, the peer gets the `403 forbidden` of an unknown token, and the invite is not used up: it works again if the access comes back before it expires. Leaving the book's organization revokes it for good (§22.1).
- **Accepting is one transaction.** It holds the book and the author's account, uses the invite, asks again from the database (past every cache) whether the author still may, and stores the link: all of it or nothing. When the book already has a link with that peer the answer is `409 conflict` and the invite is not used up. Tests: `TestInviters_MayFederate`, `TestInviters_StillMayFederateSkipsTheCache`, `TestAccept_RechecksTheInviter`, `TestAccept_AuthorLosesTheBookMeanwhile`, `TestFederation_FormerOwnerAfterTransfer`, `TestCreateInvite_ExpiryIsCapped`, `TestFederationInvite_DiesWithTheInvitersAccess`.
- **Limits of accepting.** The route is anonymous, so one accept ends after 10 s with `503 unavailable` and leaves the invite usable, and one address gets 60 requests per minute (`429 rate_limited`). Tests: `TestAccept_EndsByItself`, `TestAccept_RateLimited`. *Rollout:* these limits ship first, in the server release without several organizations (§22).
- **Members of a peer server** (`/api/vaults/:vault/federated-members`) follow the no-escalation rule of local members (`capguard.AuthorizeGrant`, T17). The actor's capabilities must cover the role they give **and** the role the member has now, so nobody gives, changes or removes a role above their own (`403 forbidden`; the book's owner is exempt). A change or removal holds only for the role that was checked: when the member has another one by then, the answer is `409 conflict` and nothing changes. Tests: `TestFederatedMembers_NoEscalation`, `TestFederatedMembers_WriteCarriesTheCheckedRole`.

### 14.2 Trusted servers

- `trusted_servers(id, url, public_key, key_fingerprint, org_name, trust_level, ceiling, allowed_subjects, expires_at, approved_by, approved_at, previous_key, previous_key_until, revoked_at)`.
- An org admin approves a peer once (step-up) after comparing the key fingerprint out of band (the panel shows both sides' fingerprints as 8 groups of 4 hex characters). `trust_level`: `link` (book Admins with `vault.federate` may create and accept links with this peer without an operator) or `link_groups` (also `group@peer` subjects).
- A trust belongs to one organization and serves its books and people only (§22.7).
- `ceiling`: a capability set; every link with the peer that the trust covers (§22.7) is clamped by it on top of the per-link ceiling (e.g. a partner server that may only read). `allowed_subjects`: patterns `user@peer`/`group@peer` (`*` wildcard on the local part) that may appear in grants; default all.
- `expires_at`: at expiry the links the trust covers **pause** (not revoke) until renewed; audited.
- The table also holds `pending_key`, `pending_key_at` and `retired_keys` (every key this peer rotated or was re-pinned away from, at most 32 kept). Migration `0028_enterprise_federation` also adds an index on `vault_federations (lower(rtrim(peer_url, '/')))` and `vault_federations.sever_hidden_at`.
- Peer URLs and subject refs compare in one canonical form: lower-case scheme and host, no trailing slash. `user@peer` and `group@peer` are stored canonically, and a ref written in another spelling is matched to its peer (`SplitSubject` canonicalises before validating).

### 14.3 Groups across servers

- A grant subject `remote_group` with `subject_ref = "<slug>@<peer url>"` (and folder ACL rows likewise) is allowed only with a `link_groups` trust. Home signs it in the control state; the follower resolves `slug` against **its own** groups for its local users (with several organizations, only those of the organization that trusts home, §22.7). Home trusts the follower's membership claim for that peer's groups only; the per-link and trust ceilings bound the damage (T15).
- Frames from a follower carry the acting local user (`username@follower`) in a v3 frame header; home checks that user's capabilities and folder levels per frame, bounded by the link ceiling, and drops and audits (`federation.peer_denied`) anything else. This finishes G3 for replica links (the per-link ceiling already shipped, `SPEC-ESPELHO-SELADO` implementation notes).
- Control document v3 carries `groups` and `folders` only to peers that speak relay protocol 3. Below 3, both are stripped from the per-link document, and **no** restricted note travels on that link (the folder level of a link below protocol 3 is `none`).
- The level of a path on a link is the minimum of the level from the folders sent to that peer and the level from home's own rules. Every local rule that matches the path must also be in the sent document, otherwise the level is `none`.

### 14.4 Keys and revocation

- **Rotation notice.** `POST /api/federation/rotate {url, new_key, not_before, sig, proof?}`. `sig` is by the pinned key over `lumi-federation-rotate-v1|<url>|<new key>|<not_before>`. `proof` (optional) is the same message signed by the new key.
  - A notice signed by the pinned key is applied. The old key stays valid for **7 days from acceptance** (whatever `not_before` says), then it is dropped. It also joins `retired_keys`.
  - A notice that names a retired key is refused (no replay of an older rotation).
  - A notice that names the pinned key is idempotent (`204`) when its `sig` verifies under **any** of the up to 32 retired keys of that peer, so a replay of any applied rotation still succeeds. Without such a signature it is refused like any other notice.
  - A notice not signed by the pinned key never changes the pin. If it carries a valid `proof` and no unverified key is recorded yet, the new key is recorded **once** as `pending_key` for the admin (audited `federation.trust.key_refused`). It is never overwritten by a later notice and never pinned from there.
  - Re-pin (`POST /admin/v1/trusted-servers/{id}/repin`, step-up, audited `federation.trust.repin`) requires an explicit `public_key` that the admin compared out of band. It never defaults to the pending key, refuses a retired key, and retires the old one.
  - A rotating server announces to every trusted and linked peer concurrently (bounded pool of 8). It retries a 429, a 5xx or a network error with backoff, and never retries a 4xx refusal.
- **Rotation endpoint limits** (anonymous route; checks in this order):
  1. A per-IP bucket of 60/min, charged before any work → `429 rate_limited`. This bucket does not depend on the URL, so it reveals nothing. Behind a proxy all callers share it, and announcers retry.
  2. Body ≤ 4 KB → `413 body_too_large`.
  3. URL ≤ 2048 bytes and host ≤ 253 (RFC limits). The same caps apply to every peer URL (`validateServerURL`).
  4. `new_key` and `sig` are checked for hex and length.
  5. The URL is checked against an in-memory index of trusted and linked peers. It reloads at most every 5 s on a miss and every 30 s otherwise. An unknown URL costs no database lookup, leaves no cache entry and charges no budget.
  6. Only then the signature. The per-IP (10/min) and per-peer (20/h) budgets are charged only by well-formed notices for known peers that do not verify. A signed notice never spends them, so no flood can starve a real rotation.
- **No oracle.**
  - Steps 3–6 answer the same `403 {"error":"forbidden"}` for malformed, unknown, unsigned, retired and over-budget notices.
  - A server with no trust and no link answers `404 not_found` (the route is closed).
  - The trust cache (5 s) holds only peers in the index and is bounded (1024 entries).
  - **Accepted residual: timing and store errors (R12).** A notice for a known peer takes measurably longer: it costs a trust lookup and one or more Ed25519 verifies, while an unknown URL is refused from memory. Only a notice for a known peer can reach the trust store, so only a known peer can see a `500` when that store fails. The status and body never differ.
- **Revocation** of a trust (or of a link): for each link it covers (§22.7), send the signed revoke notice, mark the link `severed`, close live relay sessions **within 5 s**, audit. Replayed control states are refused by `seq` monotonicity and signature (existing).
  - Unlinking, home's revoke notice, revoking an org trust and a CLI promote all **sever** the follower link. Severing hides every note under home's last signed folders, held folders included (§14.5). It hides directly: **nothing is parked**, and any delta parked earlier for the book is erased, because no link will restore it.
  - A severed follower row with no active follower row for the book is marked `sever_hidden_at` once that hide succeeded. Notes written on the kept replica afterwards are its own and are never swept.
  - A sweep at boot and on every trust-monitor tick (1 min) catches a sever whose hide did not complete. Examples: a crash, a failed hide, an unreadable replicated document (which counts as a failure), or a promote from the CLI.
  - The kept replica keeps enforcing home's last signed folders with no owner bypass.

### 14.5 Folder ACL across a link

On a link below relay protocol 3 (and before E6), restricted notes cross **no** link (replica, mirror or publish), and home drops, and audits as `federation.peer_denied` cause `folder`, every follower frame that creates, edits, moves or deletes a note under a restricted prefix.

From E6, home sends a note on a link only if some subject of that peer (`user@peer`, `group@peer`) may read its path (level per §14.3). Folder rules for the paths it sends travel in the signed control state, and the follower enforces them per local user with §8.4. Home checks every follower frame against the acting user's folder level (§14.3). Mirrors behave like replicas clamped to read; publish mirrors never carry restricted folders.

- **Opening.** When the link carries any folder, the control document goes first, so the follower enforces it before it learns a restricted note. A mirror that resumes never announces a restricted note it does not carry.
- **Reach changes (home, `pushControl`).**
  - Notes the peer lost are hidden **before** the new document (hide frame 12 to v3 peers, a delete otherwise). A move into a restricted folder is a loss like any other.
  - Notes still readable under a folder that leaves the document are announced **before** it.
  - Notes the peer gained are sent after it.
  - If home cannot list the affected notes, it closes the link rather than send the document without the hides.
  - A control change is rebuilt with retries (6, backoff from 1 s).
  - When the peer names a note home holds that the link no longer carries (manifest, frames), home answers with a hide.
- **Held folders (follower).**
  - A folder that leaves home's document is not dropped at once. It is recorded in `replicated_control_state.held_folders`, before the new document is stored, and stays enforced with its last allow-list. This survives a restart.
  - A link settles held folders only after it has seen home's full listing (the manifest):
    1. Notes under them that home did not list or send on this link are hidden.
    2. The folder is released (`vault.updated{fields:["folders"]}`).
    3. If something was hidden, the link reopens, and a mirror forgets its resume point.
  - A hide that fails keeps the folder held. On a live link that is already open, this happens as soon as the document arrives.
  - A resumed mirror cannot settle a held folder (a resume names only what changed). It forgets its resume point and reopens for a full listing.
  - So a reconnect after a declassify keeps the now-public notes and the edits written on the replica, and hidden still means hidden before any restricted content flows.
- **Parked edits (follower, live hides only).** Before a follower hides a note on a live link (home's hide, or settling a held folder), it keeps aside only what home does not have.
  - This is the CRDT delta since the state home is known to hold for that note **on this link, in this session**. The state counts as known only once home's Step1 for the note has arrived in the current session; every update home sent in the session is merged into it.
  - Home relays live updates before its opening's Step1s, so before that Step1 the vector may name only part of home's state. Until then the state is unknown, and so is every note after a reconnect or a restart.
  - The delta never carries home's content; its delete set may name home's items by id. This assumes home's Step1 is honest. A dishonest home that under-reports its state vector only gets its own content parked and sent back to it; it never learns anything from the follower beyond what the follower's users wrote on that note.
  - Nothing is parked when the delta carries no item, when home's state is not known in this session, or on a mirror. A local edit that only deletes text is not kept (R13).
  - Parked deltas (`federation_parked_notes`) are on no surface. When home lists the note again under the **same** `crdt_epoch`, the delta is applied after home's state for the note has arrived and is then sent home. A different epoch never merges (CRDT-CLIENT-PROTOCOL lineage).
  - A delete from home, a sever and a 30-day retention purge (trust-monitor tick) erase parked deltas.
  - This is not a "conflito offline" copy: §8.8 still holds, and a hidden note never becomes visible text.
- **Open limit:** two notes with different histories under one id are joined when two servers link a book (CRDT-CLIENT-PROTOCOL §12.7).
- **Deletes.** A delete of a note under a restricted folder reaches only the links that carried its path, read from the tombstone's `old_path`. When the path cannot be read, no peer is told; a missed delete is reconciled on the next opening (G2). A peer that never held a restricted note never learns its id (§8.6, §8.7). Before E6, no peer receives such a delete.

### 14.6 Admin

Per-link audit and health in the panel: frames in/out, last frame time, denied frames by cause (`ceiling`, `folder`, `trust`, `trust_refused`), lag, pending deletes; `GET /admin/v1/trusted-servers`, `POST` (approve), `PATCH`, `DELETE` (revoke), `POST /…/{id}/repin`.

`GET /admin/v1/federation/health` returns per-link counters: frames in and out, last frame time, connected, and denied frames by cause (`ceiling`, `folder`, `trust`, `trust_refused`).

### 14.7 Named tests (E6)

Server `internal/federation` unless noted; rounds are the Opus review rounds, in order.

- Round 1: `TestFed_PreE6PeerNeverGetsRestricted`, `TestFed_PreE6PeerGetsNoFolderNames`, `TestFed_ACLRemovalEnforcedBeforeRebuild`, `TestFed_ControlRebuildRetried`, `TestFed_PendingKeyNeverOverwrittenOrPinnedByDefault`, `TestFed_RotationRefusesRetiredKey`, `TestFed_RotationOverlapIsSevenDays`, `TestFed_SubjectRefsCanonical`, `TestFed_RotateEndpointRateLimited`.
- Sever: `TestFed_SeveredReplicaKeepsHomeFolders_{Unlink,HomeRevoke,TrustRevoke}`, `TestFed_SweepHidesOnSeveredReplicas`, `TestFed_SeverHidesWhateverCreatedAt`, `TestFed_SweepRetriesUnreadableDocument`.
- Round 2: `TestFed_OfflineACLRemovalHidesStaleCopy`, `TestFed_FollowerHidesUnderVanishedFolder`, `TestFed_DeclassifiedFolderKeptOnFollower`, `TestFed_ControlPushFailsClosed`, `TestFed_ForgedRotationsCannotStarveSignedOne`, `TestFed_RotationAnnounceRetried`.
- Round 3: `TestFed_MirrorDeclassifyKeepsNotes`, `TestFed_ReplicaOwnNoteKeptOnDeclassify`, `TestFed_HideUnderVanishedFolderReopensFull`, `TestFed_ProxyFloodCannotStarveSignedRotation`, `TestFed_RotateKeyAnnouncesConcurrently`, `TestFed_ResumedMirrorDeclassifyKeepsNotes`.
- Round 4: `TestFed_RotateJunkURLsLeaveNoCacheGrowth`, `TestFed_RotateOversizeRefusedBeforeDB`, `TestFed_RotatePreAuthBucket`, `TestFed_RotateClosedWithoutPeers`, `TestFed_ReconnectAfterDeclassifyKeepsOfflineEdits`, `TestFed_HeldFolderEnforcedUntilListing`, `TestFed_HiddenNoteEditsPendingNotLost`, `TestFed_ResumedMirrorWithHeldFolderReopensFull`, `TestFed_ServiceHoldsVanishedFolders`.
- Round 5: `TestFed_SeverParksNothing` (unlink, home revoke, trust revoke, promote sweep), `TestFed_RotateNoKnownPeerOracle`, `TestFed_RotationReplayStillIdempotent`, `TestFed_RestrictedDeleteOnlyToCarryingLinks`; `crdt.TestUpdateStateVector_MatchesDoc` (`internal/crdt`).
- Round 6: `TestFed_PartialHomeVectorParksNothing`.
- Also: `TestFed_TrustPinnedKey`, `TestFed_RotationNeedsOldKeySignature`, `TestFed_RemoteGroupOnlyFromItsPeer`, `TestFed_RevokedPeerCutWithin5s`, `TestFed_RestrictedNeverSentToUnentitledPeer`, `TestFed_MirrorResumeNeverAnnouncesRestricted`, `TestTrustStore_RoundTripAndHiddenTombstone` (`internal/storage/pg`: trust, held folders, parked deltas, tombstone path).
- Production hotfixes before E6 (E5 semantics): `TestFed_MirrorResumeNeverAnnouncesRestricted` (resume leak) and `TestFed_E5RestrictedDeleteNeverOnAnyLink` (a restricted delete went to every link; server `284c5dc`). E6 supersedes the latter with `TestFed_RestrictedDeleteOnlyToCarryingLinks`.

### 14.8 Attachments (LUMI-348, wave E10, normative)

- Status: **normative**, written 2026-12-18, owner decisions D1–D3 settled the same day (§14.8.13); E10a built, E10b not (§20). It adds attachments to replica and mirror links. Publish mirrors stay out (§14.8.12, E10c).
- **Today, as built:** the relay (`server/internal/federation`, protocol 3, frames 1–12) carries only notes: their CRDT state, metadata, frontmatter, control state, hides and deletes. No frame names a file. `internal/files` serves `attachments/` and every other allow-listed file from its own book directory only (SPEC.md "Files (attachments v1)", "Not in v1"; `SPEC-ESPELHO-SELADO` §A5). So a replica or mirror shows a broken image or file for every embed whose file lives at home.
- Terms used here: an **attachment** is an allow-listed file of the book (SPEC.md "Files", the allowlist of `internal/files/allowlist.go`). **Home** is the server that holds the book; the **follower** holds the replica or mirror. The **sender** is the side that has the bytes and the **receiver** is the side that fetches them: home and follower respectively in E10a, either side from E10b.

#### 14.8.1 What may travel on a link

For a link `L`, home computes the **eligible set** `E(L)`: the attachment paths `L` may carry. A path `p` holding a file with hash `h` is in `E(L)` only if **all** of these hold:

1. **Proto, mode and switch.** The peer advertised relay protocol **4** (§14.8.3), the link is a replica or mirror link, and its `files` switch is on (§14.8.9). Below protocol 4, **no** attachment travels, as today. Publish links carry none in E10 (§14.8.12, E10c).
2. **Type.** `p` passes `files.ValidatePath` and has an allow-listed extension. Notes (`.md`, `.canvas`), hidden paths and anything under a dot directory never travel.
3. **Folder level.** `carries(p)` holds: the same level rule as notes (§14.3, §14.5), applied to the attachment's own path. An attachment under a restricted folder that no subject of the peer may read never travels (§8.5), whatever references it.
4. **Referenced by a carried note.** At least one note that `L` carries (`carries(note.path)`, not hidden on `L`, not deleted) references `p`:
   - Links and embeds in the body: wikilinks and `![[…]]` resolve by the shared shortest-path rule (`spec/vectors/links`). Markdown links and images `![](…)` resolve exactly, relative to the note's folder, with a leading `/` meaning the book root (SPEC-LFM §3.7).
   - Frontmatter string values (and the string items of a list), trimmed: `[[t]]` or `![[t]]` resolves as a wikilink, a value that is one whole markdown link `[x](d)` or `![x](d)` resolves exactly, and any other value with no scheme resolves as a wikilink target (so `cover: attachments/foto.png` counts). Nested maps, numbers and booleans never count.
   - Wikilinks and embeds to attachments never guess an extension: `![[foto]]` does not reach `foto.png`.
   - External URLs, `lumi://` links and targets that resolve to no allow-listed file never count.
   - A file that no carried note references (an orphan) never travels. Neither does a file referenced only by notes the peer cannot see, even at an open path. This is narrower than the local rule (§8.5 gives files the path rule only) on purpose: the default paste folder `attachments/` is shared by the whole book, so a screenshot pasted into a restricted note usually lands at an open path (R14).
5. **Not sealed.** The book is not sealed. Sealed books carry ciphertext only (`SPEC-ESPELHO-SELADO` §B11). E10 sends no file frame on a sealed link.

On the follower, held folders (§14.5) add a rule: the follower **does not fetch** a new attachment under a held folder until the folder settles. One it already holds stays enforced with the held allow-list, and settling removes the ones home did not list (§14.8.6).

Home keeps the raw link targets of each note (`note_attachment_refs`, §14.8.10). It refreshes them whenever it writes the note to disk, on the same debounce as the disk write. It resolves them against the book's current file list each time it computes `E(L)`, so a file that appears later resolves without a note edit. The reference rule and the resolver are specified by data in `spec/vectors/fedfiles` (§14.8.11). The vectors give one reason per excluded file, in this precedence: `sealed`, `publish`, `proto`, `disabled` (link-wide), then `type`, `not_carried`, `unreferenced`, and last the follower's `held` gate.

#### 14.8.2 Transport: receiver-driven frames on the relay socket (decision D2)

Bytes move as **frames on the existing authenticated relay WebSocket**. The receiver asks for each range it wants and the sender answers in chunks. There is no new HTTP route and no bearer capability.

Why this transport and not an HTTP pull with a short-lived capability:

- **Security first.**
  - The relay socket is already authenticated: an Ed25519 signature over a single-use nonce at the upgrade, the active link row and the trust checks. It already carries per-frame attribution (v3 header) and per-frame checks.
  - Frames add no anonymous or bearer-authenticated surface. No URL-borne token can leak through logs, proxies or `Referer`, and no route needs its own rate limit or no-oracle analysis like §14.4.
  - Revocation is unchanged: closing the session within 5 s (§14.4) also ends every transfer, with no outstanding capabilities to expire.
  - Eligibility is re-checked at **every** range request against the session's current folder snapshot, so an ACL change between the offer and the fetch takes effect at once.
- **Performance second.**
  - Chunks are small (64 KiB) and the session writer always sends pending note, control, hide and delete frames before the next chunk. A live keystroke therefore waits behind at most one chunk.
  - Receiver-driven ranges give flow control and resume for free.
  - The cost is one TCP stream shared with notes, so there is no parallel-connection throughput. That is accepted: attachments are at most `LUMI_MAX_FILE_MB` (default 25 MiB).
  - If the PERF-BUDGETS server live path regresses under measurement, a later wave MAY open a second relay socket for files with the **same** challenge authentication. That change does not alter the frames.

#### 14.8.3 Frames (relay protocol 4)

`RelayProtoVersion` becomes 4. A side sends frames 13–19 only to a peer that advertised 4, and only while the link's `files` switch is on. A peer at 3 or below sees no change. Encoding is lib0 varints, as for frames 1–12. In the bodies below, `sha256` is `varBytes` of the 32 raw bytes (exactly 32), `path` is never empty, and `fileMeta := varBytes(path) sha256 varUint(size)`.

| # | Frame | Direction (E10a) | Body | Rule |
|---|---|---|---|---|
| 13 | `fileManifest` | home → follower | `varUint(n) n×fileMeta varUint(more)` | Exactly `E(L)` at the opening. Sent after the control document and the note manifest, in pages of at most 5 000 entries (`more` = 1 on every page but the last), at most 200 000 entries in all. A resumed mirror gets it too: the files have no resume point. |
| 14 | `fileAnnounce` | home → follower | `fileMeta` | A path entered `E(L)`, or its file changed (a new `sha256`). |
| 15 | `fileRemove` | home → follower | `varBytes(path) varUint(reason)` | `reason` 1 `deleted` (the file is gone at home) or 2 `hidden` (it left `E(L)`). |
| 16 | `blobWant` | follower → home | `varBytes(path) sha256 varUint(offset) varUint(length)` | 1 ≤ `length` ≤ 4 MiB. At most 2 paths in flight per link. |
| 17 | `blobChunk` | home → follower | `varBytes(path) sha256 varUint(offset) varBytes(data)` | 1 ≤ `data` ≤ 64 KiB; the chunks of one want arrive in order. |
| 18 | `blobNack` | home → follower | `varBytes(path) sha256 varUint(code) [varUint(retry_after_ms)]` | `code` 1 `unavailable`, 2 `busy`; `retry_after_ms` is present exactly when `busy`. |
| 19 | `fileAck` | follower → home | `varBytes(path) sha256 varUint(state) [varUint(cause)]` | `state` 1 `present`, 2 `removed`, 3 `skipped`; `cause` is present exactly when `skipped` (codes in §14.8.8). |

- **No oracle.** Home answers a `blobWant` only when `path` is in `E(L)` **now** and the file at `path` hashes to `sha256` now. Every other case gets the same `unavailable`: an unknown path, a path not carried, a hidden path, a changed or deleted file.
- **Unannounced wants.** A want for a `(path, sha256)` that home never announced on this link is also counted as `federation.peer_denied` cause `file`, at most one audit row per link per minute. So a follower cannot probe home for content by hash.
- **Recovery after `unavailable`.** The follower drops its partial for that pair. If the file changed, a new `fileAnnounce` follows.
- **Bounds.** Every frame passes the existing caps: `maxRelayMessageBytes`, path ≤ 4096 bytes and the ID caps. A manifest page names at most 5 000 entries, checked before they are read. An unknown enum value, a hash that is not 32 bytes, an empty path, a zero `length` or empty `data` is malformed. A malformed file frame closes the link like any malformed frame. As for frames 1–12, bytes after the defined fields are ignored, so a later protocol may append optional fields. A sender never encodes a frame its own decoder would refuse.

#### 14.8.4 Integrity, dedupe, resume

- **Integrity.** The receiver writes each chunk to a partial file **outside** the book directory: `<server data dir>/fed-partial/<federation id>/<sha256>.part`, mode 0600, never listed and never served. When the last byte arrives it checks, in this order:
  1. the size equals the announced `size`;
  2. the SHA-256 of the whole file equals the announced hash;
  3. the receiver's **own** allowlist accepts the extension and `files.SniffMatches` accepts the first bytes;
  4. the scan hook passes, if one is configured (§14.8.7).

  Only then does it move the file into the book through the same path as `files.Service.Put`: `ValidatePath`, `SafeJoin`, the resolved-parent check, a temp file `.lumi-upload-*` in the destination directory and one rename. It logs the write at a vault seq with `RecordFile`. Followers' clients therefore see it in `/changes` `files` and as `vault.head` with no client change. A failed check discards the partial and sends `fileAck skipped`. An integrity failure is retried at most 3 times with backoff, then left as skipped until the file changes at home (a new hash). Every failure is audited (§14.8.8).
- **Content addressing and dedupe.** The receiver MAY satisfy an announce without a transfer by copying bytes it already holds with the same `sha256`, but only bytes it **received or sent on this same link** (rows of `federation_file_links`, §14.8.10). It never dedupes against other books, other links or replica-own files. Otherwise the presence or absence of a `blobWant` would tell the sender whether the receiver already holds some content, a cross-boundary confirmation oracle. A dedupe copy is a copy (a reflink where the filesystem has one), never a hard link: the book directory is the user's and an external editor must not change two files at once. A rename at home (a put at the new path and a delete of the old one, §14.8.5) therefore costs no transfer.
- **Resume.** A partial survives reconnects and restarts for 24 h. On reopening, the receiver asks from the partial's length, re-hashing the partial from disk. A partial older than 24 h, or one whose path left the manifest, is deleted. Partials are part of the link's state for sever and erasure (§14.8.5, §14.8.6).
- **Conflicts on the follower.** When the follower already holds, at the same path, a file it did not receive on this link (a replica-own file) with another hash, home's file wins the path. The replica's file is first renamed to `<stem> (conflito offline).<ext>`, logged as a put and a delete. The suffix is the existing conflict-copy name and is never translated: it is file content. It is never deleted.

#### 14.8.5 Lifecycle

- **Put and change at home.** Home announces the file to every link whose `E(L)` gains the path or sees a new hash.
- **Delete at home.** Home sends `fileRemove deleted` to every link that holds the path, read from the `out` rows of `federation_file_links`. The row stays in state `removing` until `fileAck removed` arrives. A link that is offline gets the delete at its next opening: the receiver removes every file it holds from this link that the manifest does not list. A delete reaches only links that held the path, as with restricted notes (§14.5): a peer that never held a file never learns its path.
- **Reference removed.** When the last carried note that references a path stops doing so (an embed deleted, the note deleted), the path leaves `E(L)` **lazily**: at the next opening, or at the hourly reconciliation tick, whichever comes first. This avoids a removal and a refetch on every edit and undo. Losses caused by **access** are never lazy; see the next item.
- **Reach changes (rules, ACLs, hides).** When `pushControl` (§14.5) changes what a peer may see, home computes `E(L)` before and after the change:
  - every path that leaves `E(L)` because of a folder level, or because its only referencing notes are being hidden on `L`, gets `fileRemove hidden` **before** the new control document, in the same ordering as note hides;
  - paths gained are announced after the document.

  If home cannot compute the new set, it closes the link, as for notes. This covers a rule created over existing attachments, a rule widened by a folder rename, an ACL row removed, a group change and a move of a referencing note into a restricted folder.
- **Rename and move.** The files API has no move: a rename is a put at the new path plus a delete of the old one, and travels as such, deduped (§14.8.4). A move into a restricted folder the peer cannot read is a `fileRemove hidden` for the old path and nothing for the new one. `POST …/folders/rename` still refuses a move of attachments under a restricted rule (`409 folder_has_files`, §8.9).
- **Follower held folders.** Held attachments stay enforced with the folder's last allow-list (§8.5 files row). They are settled with the notes after the full listing, which now means the note manifest **and** the last `fileManifest` page. Received files under a held folder that home did not list are deleted. A deletion that fails keeps the folder held.
- **Sever** (unlink, home's revoke notice, trust revoke, CLI promote; §14.4).
  - The follower deletes, from disk, every file it received on the link under a folder of home's last signed document (held folders included), and every partial of the link.
  - Files outside those folders stay, as notes on a kept replica do: they become the replica's own. Their `federation_file_links` rows are dropped, so no later sweep touches them.
  - Nothing is parked for files.
  - The boot and trust-monitor sweep (§14.4) retries a sever whose file purge did not complete. `sever_hidden_at` is set only once both notes and files are done.
- **Pause and expiry.** A paused or expired trust pauses transfers. Partials are kept within their 24 h.
- **Key rotation** (§14.4) changes nothing for files. Transfers belong to the session; after a reconnect under the new key they resume from the partials. A file holds no key material.
- **Mirrors.** A mirror receives files as a replica does, clamped to read. Its integrity pass (`SPEC-ESPELHO-SELADO` §A7) also compares each received file's `sha256` with home's manifest and refetches the ones that differ, audited `mirror.integrity` with counts only.

#### 14.8.6 LGPD: erasure reaches peers

- Every removal of an attachment at home reaches every link that held it, and is tracked until the peer acknowledges it (`fileAck removed`). This covers a `DELETE …/files/*path`, a book deletion, a personal book erased with its owner (SPEC-ADMIN §2.9) and any operator purge.
- On the receiver, removal means: the file is unlinked from the book directory and its partial deleted, its `federation_file_links` row deleted, and its `vault_files` delete row written so clients drop cached bytes. There is no trash for received files.
- The erasure SLA check (`CheckErasureSLA`, `SPEC-ESPELHO-SELADO`) extends to **every** link mode for files. A link with a `removing` row older than the SLA (`DefaultErasureSLA`) is audited `federation.erasure_lagging` with `pending_file_deletes`, at most once per link per day, and shows in the panel's health.
- Book deletion at home first sends `fileRemove deleted` for every held path on live links, then the revoke notice (sever). A peer that gets only the notice purges the restricted files (§14.8.5) and keeps the open ones as its own, the same as notes (R7).
- Accepted residual **R15**: a peer's backups and a copy a peer's user already downloaded are outside home's reach (R4, R7). Home can prove the delete was sent and acknowledged, not that it reached a backup.
- Data subject export (`/api/users/me/export`) holds no attachments, as today.

#### 14.8.7 Safety

- **SSRF does not apply.** Bytes move only over the relay socket to a peer whose URL was validated at link time (`NetPolicy`, `netguard`). No frame carries a URL and the receiver never fetches one. This section adds no outbound request.
- **Type pinning.** The receiver ignores any type the sender implies. The served `Content-Type` comes only from the receiver's allowlist by extension, and the bytes must pass `SniffMatches` before they land. A frame naming a path that is not allow-listed on the receiver (SVG, HTML, a script, an executable, a note) is never stored: `fileAck skipped` cause `type`.
- **Serving.** Received files are ordinary book files served by `GET …/files/*path` with SPEC.md's headers: the exact type, `X-Content-Type-Options: nosniff`, `Content-Security-Policy: default-src 'none'; sandbox`, `Content-Disposition: inline`, `Cache-Control: private, no-cache`. A PDF that carries script runs in no origin with privileges, as for local uploads.
- **Paths.** The receiver validates every path itself (`ValidatePath`, `SafeJoin`, no symlinked leaf, no dot directory) and never trusts the sender's validation. A refused path is `federation.peer_denied` cause `file`.
- **Size.** The receiver refuses an announced size above its own `LUMI_MAX_FILE_MB` (`fileAck skipped` cause `too_large`, no transfer). A chunk past the announced size discards the partial (cause `integrity`).
- **Scan hook (optional, operator).** `LUMI_FILE_SCAN_CMD` is an absolute path to an executable. It runs without a shell, with an empty environment, the partial's path as its only argument, a 60 s timeout and at most 2 at a time.
  - Exit 0 means clean.
  - Exit 1 means rejected: the partial is deleted, `fileAck skipped` cause `scan`, audited.
  - Anything else (an error or a timeout) keeps the file out and retries with backoff for up to 24 h. The hook fails closed.

  Unset, nothing is scanned. Boot refuses a relative path or a file that is not executable. E10 applies the hook to files received from peers. Local uploads MAY adopt it later, under the same variable.

#### 14.8.8 Limits, quotas and causes

| Limit | Default | Where |
|---|---|---|
| File size | receiver's `LUMI_MAX_FILE_MB` (25) | announce checked before any transfer |
| Chunk / want | 64 KiB / 4 MiB | §14.8.3 |
| In flight | receiver: 2 paths per link; sender: 4 wants per link, 16 per server | over the limit the sender answers `busy` |
| Rate (sender) | 32 MiB/s per server (`LUMI_FEDERATION_FILE_MBPS`), at most a quarter of it per link | token bucket; note frames are never charged |
| Quota (receiver, per link) | 10 GiB (`LUMI_FEDERATION_FILE_QUOTA_MB`), overridden per peer by `trusted_servers.file_quota_mb`, for the books the trust covers (§22.7); 0 while that trust cannot be read | the sum of `size` of the link's `present` `in` rows; over it, new files are skipped (`quota`) |
| Partial lifetime | 24 h | §14.8.4 |

- Skip causes (`fileAck`, wire codes 1–6): `too_large`, `quota`, `type`, `integrity`, `scan`, `path`. At the announce, before any transfer, the receiver checks `path`, then `type` (its own allowlist), `too_large` and `quota`; at the last byte, the order of §14.8.4. A scan hook that errors or times out is not a skip: the file stays out, pending, while it is retried. The sender counts them per link for health. The receiver shows a skipped file as missing (`404`, as today). Clients already render a missing attachment; no new client state is required in E10.

#### 14.8.9 Capabilities, routes, admin and errors

- **No new user capability.**
  - Followers' users read received files with `note.read` and their folder level (§8.5 files row, enforced with home's rules from the control document).
  - E10b uploads use the existing `note.create`, `note.edit` and `note.delete` of the acting remote user, bounded by the link and trust ceilings (§14.8.12).
- **Per-link switch.** `vault_federations.files` (boolean, default on; decision D3). `PATCH /api/vaults/:vault/federations/:id {"files": bool}` needs `vault.federate` and a session (never `lpk_`). Errors: `400 invalid_body`, `403 forbidden`, `404 not_found`. It is audited `federation.files_set {federation_id, files}`. Turning the switch off removes nothing already received; it only stops new frames. To purge, unlink.
- **Admin.**
  - `PATCH /admin/v1/trusted-servers/{id}` accepts `file_quota_mb` (null = the server default; 0 = no files from this peer). This is not an access change, so it needs no step-up. It is audited `federation.trust.update`.
  - `GET /admin/v1/federation/health` adds per link: files and bytes in and out, pending fetches, `removing` count, skipped by cause and quota used.
- **Audit (new actions):**
  - `federation.file_rejected {peer_url, cause, sha256_prefix, size}`: integrity, scan, type and path failures. `sha256_prefix` is the first 12 hex characters.
  - `federation.file_quota {peer_url, used_bytes, quota_bytes}`, at most once per link per day.
  - `federation.files_set`.
  - Existing actions gain fields or causes: `federation.peer_denied` gains cause `file`, and `federation.erasure_lagging` gains `pending_file_deletes`.

  No payload holds a path, file name or note title (§16.1). Files that land are **not** audited one by one: the health counters cover the volume. The file write is logged in `vault_files` like any put.

#### 14.8.10 Migration (`0030_federation_files`, E10a)

- `federation_file_links(federation_id, direction, path, sha256, size, state, cause, updated_at)`, primary key `(federation_id, direction, path)`.
  - `direction ∈ {in, out}`.
  - `state ∈ {pending, present, skipped, removing}`.
  - Rows cascade with the link row.
  - It is the dedupe index, the "who holds this path" index for deletes and the sever list.
- `note_attachment_refs(vault_id, note_id, raw_target, kind, base_folder)`, `kind ∈ {wikilink, markdown, frontmatter}`. It is deleted with the note and rebuilt lazily for a book on its first link opening after the upgrade.
- `vault_federations.files boolean NOT NULL DEFAULT true`; `trusted_servers.file_quota_mb integer NULL`.
- An exact `down`. Partials live under the data directory, not in Postgres. Env: `LUMI_FEDERATION_FILE_MBPS`, `LUMI_FEDERATION_FILE_QUOTA_MB` and `LUMI_FILE_SCAN_CMD`, each checked at boot.

#### 14.8.11 Named tests and vectors

Server `internal/federation` unless noted:

- **Eligibility:** `TestFederation_AttachmentOnlyReferencedTravels`, `TestFederation_AttachmentOrphanNeverSent`, `TestFederation_AttachmentRestrictedNeverToUnentitledPeer`, `TestFederation_AttachmentReferencedOnlyByHiddenNoteNotSent`, `TestFederation_AttachmentPreProto4PeerGetsNoFileFrames`, `TestFederation_AttachmentSwitchOffSendsNothing`, `TestFederation_AttachmentSealedBookNoFrames`.
- **No oracle:** `TestFederation_AttachmentWantUnannouncedIsUniformUnavailable`, `TestFederation_AttachmentWantRecheckedAfterACLChange`, `TestFederation_AttachmentDedupeOnlyFromSameLink`.
- **Integrity and safety:** `TestFederation_AttachmentHashMismatchDiscarded`, `TestFederation_AttachmentSizeOverReceiverLimitSkipped`, `TestFederation_AttachmentSniffMismatchRejected`, `TestFederation_AttachmentNonAllowlistedPathNeverStored`, `TestFederation_AttachmentPathTraversalRefused`, `TestFederation_AttachmentScanHookRejectsAndFailsClosed`, `TestFederation_AttachmentServedWithPinnedType`.
- **Transport:** `TestFederation_AttachmentResumeFromPartial`, `TestFederation_AttachmentNoteFramesPreemptChunks`, `TestFederation_AttachmentBusyAndRateLimit`, `TestFederation_AttachmentQuotaSkipsAndAuditsOncePerDay`.
- **Lifecycle:** `TestFederation_AttachmentDeleteOnlyToHoldingLinks`, `TestFederation_AttachmentOfflineDeleteReconciledOnOpening`, `TestFederation_AttachmentRuleCreatedRemovesBeforeControl`, `TestFederation_AttachmentRenameDedupedNoTransfer`, `TestFederation_AttachmentHeldFolderNotFetchedUntilSettled`, `TestFederation_AttachmentSeverPurgesRestrictedKeepsOpen` (unlink, home revoke, trust revoke, promote sweep), `TestFederation_AttachmentSweepRetriesFailedPurge`, `TestFederation_AttachmentReplicaOwnFileBecomesConflictCopy`, `TestFederation_AttachmentErasureLaggingAudited`, `TestFederation_AttachmentMirrorIntegrityRefetches`.
- **Storage** (`internal/storage/pg`): `TestFederationFileLinks_RoundTripAndCascade`.
- **Wire** (`internal/federation`): `TestFederation_AttachmentFramesRoundTripAndCaps`.
- **Vectors** `spec/vectors/fedfiles` with a Go reference `spec/go/fedfiles` (stdlib only; landed 2026-12-18, before server code):
  - `eligibility.json`: book rules, the sent folders, the peer's subjects and levels, the follower's held folders and received paths, notes (path, body, frontmatter, hidden, deleted), files (path, hash), link proto, `files` switch, mode and seal → the eligible paths and, for each excluded path, one reason from `sealed|publish|proto|disabled|type|not_carried|unreferenced|held` (precedence in §14.8.1);
  - `refs.json`: note body and frontmatter plus a file list → resolved attachment paths, with the `links` resolver (`spec/vectors/links`) and no extension guessing;
  - `frames.json`: encode and decode of frames 13–19, the wire codes, the caps and the decode errors (`truncated`, `cap`, `invalid`);
  - `transfer.json`: the 64 KiB chunks of a want, the next want and the resume decision for a partial (24 h, still in the manifest, not longer than announced), and the receiver's checks in order with their `fileAck` outcome.

#### 14.8.12 Phasing

| Wave | Scope | Acceptance |
|---|---|---|
| E10a | Home → follower on replica and mirror links. Covers §14.8.1–§14.8.11: frames 13–19 on protocol 4, eligibility with references, integrity, dedupe within a link, resume, quotas, rate limits, the scan hook, deletes and erasure acks, reach changes, held folders, sever, mirror integrity, health, migration `0030_federation_files`, `spec/vectors/fedfiles`. | Two-server suite: an embedded image on home renders on the replica and the mirror, and a restricted one never reaches an unentitled peer. Deleting at home removes the file on the peer, and an offline peer catches up at reopening. Sever purges restricted files. A live keystroke's relay latency stays within PERF-BUDGETS while a 25 MiB file transfers. Opus review of the server diff. |
| E10b | Follower → home uploads on replica links. The follower announces its users' new files with the v3 acting-user header, and home wants them only if the acting user has `note.create` (`note.edit` to replace, `note.delete` for `fileRemove`) and `peerWrites(path)` within both ceilings. Otherwise `federation.peer_denied` cause `file`. Home checks size, quota (a per-link `in` quota on home), sniff and scan, lands the file through `files.Service.Put` with the remote actor (audited `file.put`/`file.delete` with `via: federation`), and fans it out to its other links by `E(L)`. Last write wins per path, as REST. | The same suite, both directions; a Viewer on the follower cannot upload; uploads under a folder the acting user cannot write are dropped and audited. |
| E10c | Reserved: attachments of published notes on publish mirrors and `/api/public/books/…`, never under a restricted folder. Needs its own public route review. | Only on request. |

Clients need no change for E10a: received files arrive as ordinary puts in `/changes` and `vault.head`. A client MAY later show "anexo ainda não sincronizado" / "attachment not synced yet" for a skipped or pending file. That copy would need pt-BR and English parity and a field the files list does not have yet.

#### 14.8.13 Owner decisions (2026-12-18, settled)

- **D1 Reference gating: adopted.** Only attachments referenced by a note the link carries travel (§14.8.1 rule 4), not every allow-listed file at a carried path. It narrows exposure from the shared `attachments/` folder (R14) and skips orphans. Accepted cost: an unreferenced file is absent from the peer's file list, and home keeps a reference index (`note_attachment_refs`).
- **D2 Transport: frames on the existing relay socket, adopted** (§14.8.2), not an HTTP pull with a short-lived capability. No new authenticated surface, no bearer token, no revocation gap. Accepted cost: one TCP stream shared with notes; a second socket with the same authentication stays open as a later option that does not change the frames.
- **D3 Per-link switch: on by default, existing links included**, once both sides speak protocol 4 (`vault_federations.files DEFAULT true` in `0030_federation_files`, §14.8.10). Attachments belong to the notes the link already shares, bounded by the folder and reference rules. A book that must not share files turns the switch off (`federation.files_set`, §14.8.9).

---

## 15. Admin API and panel additions

### 15.1 Routes (`/admin/v1`, same auth, cursor paging, `{"error","detail"}`; every call audited)

| Area | Routes |
|---|---|
| Org | `GET/POST/PATCH/DELETE /org`, `GET /org/members`, `PATCH /org/members/{user}`; several organizations: `/orgs…` and the `409 org_ambiguous` rule (§22.4) |
| Groups | `GET/POST /groups`, `GET /groups/tree`, `GET/PATCH/DELETE /groups/{id}`, `GET/PUT/DELETE /groups/{id}/members[/{user}]`, `POST /groups/{id}/parent`, `GET /users/{id}/groups` |
| Books | `GET/PUT/DELETE /vaults/{id}/grants[/{grant}]`, `GET/PUT/DELETE /vaults/{id}/folders[/{rule}]`, `POST /vaults/{id}/self-add`, `PATCH /vaults/{id}` (`kind`, `read_only`); people: `PUT/DELETE /vaults/{id}/members/{user}`, `GET /users/{id}/books` (SPEC-ADMIN §2.11, also without an organization) |
| Access | `GET /access/matrix?user=|group=|vault=` → rows `{user, vault, level, via, ceilings}` (no content, no paths) |
| Providers | `GET/POST /providers`, `GET/PATCH/DELETE /providers/{id}`, `POST /providers/{id}/test` (dry run: discovery, JWKS, a login in a popup through the BFF, shows the claims it would map, creates nothing), `GET/PUT/DELETE /providers/{id}/mappings[/{m}]`, `POST /users/{id}/identities`, `DELETE /users/{id}/identities/{iid}`; exchange clients (§9.12.2, `404` unless `LUMI_TOKEN_EXCHANGE=on`): `GET/POST /providers/{id}/exchange-clients`, `GET/PATCH/DELETE /providers/{id}/exchange-clients/{cid}`, `POST /providers/{id}/exchange-clients/{cid}/keys`, `DELETE …/keys/{kid}` |
| Access requests | `GET /sso/requests?state=pending|blocked&provider_id=&q=&cursor=&limit=` → `{items: [{id, provider: {id, slug, display_name, icon}, email, email_verified, domain, name, suggested_username, subject_hint, attempts, first_seen_at, last_seen_at, state, candidates: [{id, username, display_name}]}], next_cursor, pending_total}`; `POST /sso/requests/{id}/approve` → `{user: {id, username}}`, `…/link`, `…/block`, `…/unblock`; `DELETE /sso/requests/{id}` (§10.7). A provider gains `access_requests` and `rules`, replaced as a whole by `PATCH` |
| MFA | `POST /users/{id}/mfa/reset` |
| Federation | `GET/POST /trusted-servers`, `PATCH/DELETE /trusted-servers/{id}`, `POST /trusted-servers/{id}/repin` |
| Policies | `server_settings` rows (SPEC-ADMIN §3.9): `registration` (`open|invite-only`), `password_login`, `mfa`, `sso_session_ttl` (1 h–30 d, default 7 d), `audit_retention_days` (30–3650; stored in `organizations.audit_retention_days`, `GET/PUT /admin/v1/policies/audit_retention_days`, `409 org_required` without an organization), `org.default_role`, `allowed_email_domains` (informational, used by providers that opt in) |

- Changes that can give the actor access need a person: `PUT/DELETE /groups/{id}/members/{user}`, `PUT /vaults/{id}/grants`, `PUT/DELETE /vaults/{id}/members/{user}`, `POST /vaults/{id}/self-add`, `POST /sso/requests/{id}/link` and `POST /sso/requests/{id}/approve` with `group_ids` require an `lps_` panel session; an `lpa_` token gets `403 session_required`, so a self-join or a grant to one's own group is always attributed, audited and announced (§4.3, T5).
- The organization can also be set up and inspected from the host with `lumi-server org create` and `lumi-server org show` (§3.1).

### 15.2 Step-up required

Opening signup (`registration = open`), org create/delete, org owner/admin role changes, adding or removing a person of an organization (§22.4), adding a person to a book or widening or touching a sensitive direct role (SPEC-ADMIN §2.11), group delete and re-parent, any grant of a role containing `*`, `members.*`, `roles.*`, `vault.*`, `folder.manage` or `book.kind`, any change to an IdP-managed group's grants with such roles, folder rule create/delete, self-add, provider create/update/delete/enable/disable, making or removing an organization's sign-in link (§22.11), changes to a provider's `exchange_audiences` or `stable_subject`, exchange-client create/update/delete/enable/disable and key add/remove, mapping changes, identity pre-link/unlink, every decision on an access request (§10.7.4), MFA reset, password reset (§7.4), granting or removing `server_admin`, a change of a book's owning group, granting group `owner` in a group that owns books, removing a group member when that moves book ownership, `password_login`/`mfa` policy changes, trust approve/revoke/repin.

These need a person, not a token (`403 session_required` for `lpa_`): granting `server_admin`, resetting the password of a server admin, changing a book's owning group, creating an organization, setting a provider's `login_domains` (§22.11), and giving or taking away the org role `owner` or `admin` (raising, lowering or removing the person). Otherwise a token could make itself a person: promote an account it created, sign in as it and step up with the password it chose. It could also take an organization from the people who run it.

### 15.3 Panel pages (E3)

`organizacao`, `grupos` (tree with re-parent, members, grants, IdP badge), `acesso` (users × books matrix with the reason chain, filter, CSV), `provedores` (CRUD, mapping table, "Quem pode entrar" with the domain rules, "Testar login"; secrets shown only as "definido"), `pedidos` (access requests, with the pending count in the menu), `politicas` (password login, MFA, session TTLs, retention, default role). Keys in SPEC-KEYMAP §4.14. As built in E3, the provider create/edit and policies pages stay hidden until their admin routes exist.

---

## 16. Audit and LGPD

### 16.1 Audit actions (new)

`org.create|update|delete`, `org.member_role`, `org.member_add|member_remove` (§22.4), `org.login_link` (§22.11), `org.self_add`, `group.create|update|delete|reparent|self_join`, `group.member_add|member_remove|member_role`, `group.idp_sync` (counts only), `grant.create|update|delete`, `vault.kind_change`, `vault.read_only`, `vault.owner_auto_transfer`, `folder.rule.create|update|delete`, `auth.sso.login|login_failed|provision|link|unlink`, `auth.device.code|approve|deny|token`, `auth.mfa.enrol|remove|verify_failed|reset`, `admin.user.identity_prelink|password_set` (with the user notice of §7.4), `auth.step_up`, `policy.set` (old and new value), `idp.create|update|delete|test`, `idp.mapping.create|delete`, `sso.request.record` (a new row, or a try with the queue full), `sso.request.approve|link|block|unblock|delete` (`link` with the request and the user ids), `secrets.rotate`, `federation.trust.approve|update|revoke|repin|expire`, `federation.pause|resume` (§22.7), `federation.file_rejected`, `federation.file_quota`, `federation.files_set` (E10, §14.8.9), `cli.*` (break-glass), and the token-exchange actions of §9.12.10 (`auth.exchange.*`, `exchange_client.*`). Payloads hold ids, names, provider slugs, counts and reasons; never codes, tokens, secrets, claims beyond the subject's last 4 characters, note titles or paths.

### 16.2 Retention, exports, access history (E7)

With several organizations each row follows the organization it is about; rows of no organization follow the server's value and the acting person's organizations (§22.3).

- `audit_retention_days`: without an organization the existing `LUMI_AUDIT_RETENTION_DAYS` (default 90) stays authoritative; once an organization exists `organizations.audit_retention_days` applies (prefilled **365**, range 30–3650), edited with `GET/PUT /admin/v1/policies/audit_retention_days` (`409 org_required` without an organization). `access_history` follows the same retention.
- The prune is opt-in: it runs only when the operator sets `LUMI_AUDIT_PRUNE=on`, whatever the retention source (env, or the organization's `audit_retention_days`). Otherwise nothing is deleted and the server logs once at boot that the prune is disabled. When enabled it runs nightly in batches of 10 000 rows and writes `audit.prune {before, rows}` and `access_history.prune {before, rows}`. The `access_history` prune compacts what it removes into `baseline` rows, so replays stay correct.
- Audit export: `GET /admin/v1/audit/export?format=csv|ndjson`, SPEC-ADMIN §2.6, same filters and caps, itself audited; `ip_hash` is a per-export salted SHA-256.
- `access_history(id, at, actor_id, vault_id, subject_kind, subject_id, role_name, change, via)` is appended in the same transaction as every change to `vault_members`, `book_grants`, `group_members`, `groups.parent_id`, group create/delete, book kind, `org_members` and folder ACL rows. "Who had access to book X on date Y" replays it (`GET /admin/v1/access/history?vault=&at=`, `at` an RFC 3339 instant or a `YYYY-MM-DD` UTC day): `404` for a deleted book, `409 book_kind` when the book is or was personal in the window, `409 history_unavailable` with `history_starts_at` when the window ends before the history starts. On user erasure `actor_id` and `subject_id` of that user are set to NULL and the row is kept (as `audit_log`).

- **Retired note ids** (§8.7; from its migration on, not in the server yet). A note id comes from a title, so it may be personal data. After the tombstone is pruned (30 days) the server keeps only `sha256(key || id)`, with a random 32-byte key per book, next to the new id, the `crdt_epoch` and the time. The key is in the same database, so this is **pseudonymous** data, not anonymous: whoever has the database can test a guessed title. Purpose: to keep an old copy from opening a restricted note and, in a later version (§8.7), to keep the id from being given to another note. Kept while the note exists plus 180 days; the record and the key go with the book.

### 16.3 Data subject rights

- Export (`GET /api/users/me/export`, SPEC-ADMIN §2.9) adds: linked identities (provider, issuer, linked dates; no tokens), group memberships with sources, org role, MFA factor metadata (kind, name, created, last used; never secrets), access history rows about the user, consents, and the exchange clients that used the account (slug, display name, last use) with the provider of the identity's stable subject (§9.12.4).
- The export also says through which exchange client an account was created, and which client stated that the notice was accepted (§9.12.11, not built).
- **Erasure without a password (E9c, not built).** *Today* `DELETE /api/users/me` takes a password only (`400 password_required`), so an account that signs in only through a provider can export its data but cannot erase itself; an admin can erase it. The route MUST also accept, in place of the password, a session that came from an SSO sign-in at most 5 minutes ago:
  - the session's own `auth_method` is `sso:<slug>` and it is fresh (`FreshlyAuthenticated`). A session derived from it (device flow, device link) is not enough: a terminal approved a minute ago must not erase an account. An exchange or enrolment-only session never is. Every SSO session of the terminal is derived, so for an account without a password the terminal shows the web address where the account can be erased, and does not try;
  - when the account has a lumi factor, the factor as well (`{method, code}`), with the limits of §13.4;
  - otherwise `403 reauth_required`: the app sends the person to sign in with the provider again and comes back to the same screen;
  - the explicit confirmation on the screen stays, and is never skipped because the sign-in was recent. A provider may complete a sign-in in silence when its own session is still open, so a recent SSO sign-in does not prove that the person is there (residual R30);
  - the rest is unchanged: the sole-owner rules, the audit. An account with a usable password may use either way.
  - Tests: `TestDeleteMe_SSOOnly`, `TestDeleteMe_StaleSSORefused`, `TestDeleteMe_DerivedSessionRefused`, `TestDeleteMe_FactorAsked`, `TestExchange_CannotErase`.
- Erasure leaves a removal mark, a keyed hash, so that a backend cannot bring the person back (§9.12.11, not built; how long it stays is to be confirmed by the owner). It deletes `external_identities` (with their `stable_subject`), MFA factors, recovery codes, group memberships, org membership, pending device codes and SSO states of the user; personal books follow the existing sole-owner rules.
- First SSO sign-in records a consent row (`user_consents`, `kind = sso`, provider slug, ToS/privacy versions) and shows the operator's notice; data minimisation: the server stores `issuer`, `sub`, the verified email and display name, never the raw ID token or group claims (only the resulting memberships).
- Access requests of people without an account: §10.7.5. Linking or creating the account deletes the request, so an export has nothing to add.
- Org admins never see per-note data of anyone; the access matrix shows levels and sources only.

---

## 17. Tables and migrations

Numbers are assigned at merge by order (`scripts/check-migrations.sh`): `0020_enterprise_org`, `0021_enterprise_sso`, `0022_enterprise_mfa`, `0023_enterprise_retention`, `0024_session_auth_time`, `0025` (SSO with a lumi factor), `0026_enterprise_folders`, `0027_token_exchange`, `0028_enterprise_federation`. Each wave ships its migration with an exact `down`.

| Migration (name) | Wave | Contents |
|---|---|---|
| `enterprise_org` | E1 | `organizations` (singleton), `org_members`, `groups`, `group_members`, `book_grants`, `access_history`; `vaults.kind` (default `standard`), `vaults.owner_group_id`, `vaults.read_only` (default false); `vault_members.invited_by` and `invites.invitee_user_id` (LUMI-21, LUMI-26, §2). `vaults.archived_at` comes from SPEC-ADMIN A3 if not merged first (whoever merges first owns it). |
| `enterprise_sso` | E2 | `identity_providers` (incl. reserved `saml_metadata_xml`, `saml_entity_id`, `scim_enabled` NULL/false), `external_identities` (unique `(issuer, subject)`), `group_mappings`, `sso_states`, `device_codes`; device-link codes gain `kind` (`device`|`sso`) and a nullable issuer; `sessions.auth_method`, `sessions.root_auth_method`, `sessions.parent_ref`; `admin_tokens.auth_method`; `external_identities.confirmed_at` (pending pre-links); `users.email`, `users.email_verified_at`, `users.password_set` (default true), `users.scim_external_id` (reserved, NULL); `sso_link_tickets`; `server_settings` (created here). |
| `enterprise_mfa` | E4 | `mfa_factors`, `recovery_codes`; `sessions.restricted`, `sessions.step_up_at`, `admin_tokens.step_up_at`; `account_notices`. |
| `enterprise_retention` | E7 | prune indexes; `access_history` records group create/delete and book kind; `seed` rows for access facts older than the history. |
| `session_auth_time` | E2 fix | `sessions.root_authenticated_at` (also on device-link and device codes); `sso_pending_links`; `sso_states.link_session_ref`. |
| `enterprise_folders` | E5 | `folder_rules` (incl. reserved `sealed_keyring_id`), `folder_acl`; `note_tombstones.reason` (`deleted`|`hidden`|`rekeyed`), `note_tombstones.old_path`, `note_tombstones.new_id`. |
| `token_exchange` | E9 | `exchange_clients` (inline public `jwks`, never a secret), `exchange_replay` (SHA-256 keys only), `external_identities.stable_subject` (+ partial unique index on `(provider_id, stable_subject)`), `sessions.exchange_client_id` (`client = 'exchange'` iff set; deleting the client deletes its sessions). |
| next free number | E9e | `exchange_clients.provision`, `provision_per_minute`; proven `azp` values per client; `external_identities.subject` nullable (never without `stable_subject`), `reserved_stable_subject` and `stable_conflict` (both outside the unique index, with plain indexes), `created_via`; the stable subject on `sso_pending_links` and `sso_link_tickets`; `sso_access_requests.subject` nullable in the same way, `reserved_stable_subject`, `via_client_id`, `email_held`, `last_interactive_at`, unique `(provider_id, stable_subject)`; `user_consents.received_at`, `via`, `kid`, `jti`; `identity_removals` (HMAC, kind, issuer, time, key id), its sealed key (one row, with an id), and the missing-mark notes (id, issuer, time, accepted when and by whom) (§9.12.11). The `down` refuses while an identity or a request has no `subject`. E9c and E9d need no migration. |
| `enterprise_federation` | E6 | `trusted_servers` (incl. `pending_key`, `pending_key_at`, `retired_keys`); grant and ACL `remote_*` subjects become usable; `replicated_control_state.held_folders`; `federation_parked_notes`; `vault_federations.sever_hidden_at`; an index on `vault_federations (lower(rtrim(peer_url, '/')))`. |
| `federation_files` | E10a | `federation_file_links`, `note_attachment_refs`, `vault_federations.files` (default true), `trusted_servers.file_quota_mb` (§14.8.10). |
| `sso_access_requests` (`0031`) | hot wave, 2026-12-22 | `sso_access_requests`, the domain rules with their groups, `access_requests` on providers (§10.7). Additive. Migrations that are not published yet move up one number. |
| `retired_note_ids` (`0032`) | after E10 | `retired_note_id_keys`, `retired_note_ids`; an index on `notes (vault_id, crdt_epoch)` (§8.7, §16.2). Not in the server yet. |
| `desktop_client` (`0033`) | desktop client | `desktop` is a client kind of its own in `sessions` and `device_codes` (§11). It only widens two checks. Not in the server yet. |
| `multi_org` (`0034`) | M1 | `org_id` on `org_members`, `groups`, `group_members`, `book_grants`, `folder_acl`, `identity_providers`, `trusted_servers`; `vaults.owner_org_id`; slugs unique per organization; triggers that refuse a cross-organization reference; `identity_providers.listed`, `sso_login_domains`, `organizations.login_code`, `vault_federations.pause_reason` (§22.6). Raises `schema_floor` to 34. |
| `note_id_reuse` (`0035`) | after E10 | a note id used again after a delete, on federation links. Not in the server yet. |
| deleted books (`0036`) | after E10 | the end of a deleted book reaches a peer that missed the notice. Not in the server yet. |

**Going back to an earlier server** (not in the server yet): a server leaves a database that is ahead of its migrations as it is, but refuses to start when `min_version` in the table `schema_floor` is above its newest migration (`CheckSchemaFloor`). No table, or no row, means no floor. A migration that an older server must not run on creates the table or raises the floor, and its down file puts back what was there. A server that is already running is not stopped.

Env added by M1: `LUMI_MULTI_ORG` (`on`|`off`, default off, §22.5). Env added by E2–E7: `LUMI_SECRET_KEY[_FILE]`, `LUMI_SECRET_KEY_PREVIOUS` (one keyring for SSO and MFA, `internal/secretbox`), `LUMI_SSO_ALLOWED_CIDRS`, `LUMI_TRUSTED_PROXIES`, `LUMI_WEB_BASE_URL`, `LUMI_MFA_POLICY`, `LUMI_AUDIT_PRUNE`. Env added by E9: `LUMI_TOKEN_EXCHANGE` (`on`|`off`, default off; `on` needs `LUMI_PUBLIC_BASE_URL`), `LUMI_DEVICE_VERIFICATION_URI` (§11.6). Both are checked at boot, and an invalid value refuses to start.

---

## 18. Reserved: SAML 2.0 and SCIM 2.0 (not in v1)

- Routes reserved (they answer `404` until built and MUST NOT be used for anything else): `GET /api/auth/saml/:id/metadata`, `POST /api/auth/saml/:id/acs`, `/scim/v2/Users`, `/scim/v2/Groups`, `/scim/v2/ServiceProviderConfig`.
- Columns reserved: `identity_providers.kind = 'saml'`, `saml_metadata_xml`, `saml_entity_id`, `scim_enabled`; `users.scim_external_id`. SAML will resolve accounts through the same `external_identities (issuer = entity id, subject = NameID persistent)` and §10 rules; SCIM will write `org_members`, `group_members` (with a `scim` source) and disable accounts.

---

## 19. Rollout waves

Each wave is shippable alone, keeps §2, and carries its tests from §1.4.

| Wave | Content | Acceptance |
|---|---|---|
| E0 | This spec, amendments, vectors (`access`, `sso`, `device-flow`), Go reference | Review section below; `spec/go` green; no product code. |
| E1 | `enterprise_org`; `internal/orgs`, `internal/groups`; resolver (§6) behind `capguard.Resolver` and the federation-aware resolver; `access` payloads; grants routes; kinds; personal-book metadata only for admins; propagation (§6.7); admin org/groups/grants/matrix routes | `TestCompat_NoOrgGolden` passes; a user in a sub-group of a group granted Editor edits; the same user via a Viewer grant gets WS `4403` and REST `403`; deleting the group removes access and closes sockets within 5 s; matrix within 300 ms for 5 000 users; resolver passes `access/*.json`; p99 < 1 ms warm. |
| E2 | `enterprise_sso`; `internal/sso` (OIDC, GitHub, SSRF guard, secrets); JIT and mapping; device flow; `password_login` safeguards; admin provider routes; `deploy/README.md` callback note (`https://lumi-api.taildfba5.ts.net/api/auth/sso/<id>/callback`) | Fake Entra-like IdP: a new user signs in on the web, gets an account and mapped groups; a changed group claim updates grants on the next login; password login can be disabled only per §12; `lumi login --sso` completes; all `sso/*.json` and `device-flow/*.json` vectors pass. |
| E3 | Panel pages, `admin.*` keys (§15.3, SPEC-KEYMAP §4.14), step-up wiring | Every E1/E2 route reachable from a page; keyboard-only run of each page; Reduce Motion; hooks tests; Playwright at 390 and 1280 px against a mock API; adds the `admin` rows and cases for the five keys to `spec/vectors/keymap` (marker `ENT`) together with the runner change that honours `change` markers, then makes them gating. |
| E4 | `enterprise_mfa`; TOTP, WebAuthn, recovery, policy, step-up with factors; clients' enrolment screens | RFC 6238 vectors; replay; brute force; recovery single use; policy matrix incl. enrolment-only sessions; Opus review of the server diff. |
| E5 | `enterprise_folders`; the visibility filter on every §8.5 surface; opaque ids and re-keys; `/changes` `reason`; `4410`; rule routes; no restricted note on any federation link until E6. Ships only after the web and Apple `4410`/`reason` handling (§8.8) | `TestFolderACL_LeakMatrix` over every §8.5 row with timing-neutral 404s; route lint; moves in/out; folder rename; links and transclusion to hidden notes unresolved; search snippets and counts; Opus review. |
| E6 | `enterprise_federation`; trust, rotation, remote groups, per-frame attribution, folder ACL across links, revocation within 5 s | Two-server suite: group grant crosses; revoked peer cut within 5 s; rotation with overlap; forged and replayed control state refused; restricted notes never sent to unentitled peers; Opus review. |
| E7 | Retention setting and prune summary, NDJSON export, `access_history` report, LGPD export/erase additions | Export contains no content; history answers "who on date Y" for grants, groups and org changes; prune summary row. |
| E8 | Clients: SSO buttons, device-flow screen, access chip and read-only seal ("via grupo …"), group books on Início, restricted-folder lock and "sem acesso", groups in Pessoas, identities and MFA in settings; `4410` handling | Same keymap everywhere; pt-BR/en parity; web `shell.js` ≤ 180.4 KB with new code in lazy chunks; Reduce Motion; TUI goldens; replicas dropped on folder loss. |
| E9 | `token_exchange`; `POST /api/auth/exchange` (§9.12), exchange-client admin routes, the stable subject at SSO login, the route allow-list; `LUMI_DEVICE_VERIFICATION_URI` (§11.6); the Mac approval sheet (§11.7) | The fake IdP (§9.9) gains an access-token endpoint with pairwise `sub` per client and `tid`/`oid`; all of `sso/exchange.json` passes; the route lint and deny matrix pass; disable → sockets closed ≤ 5 s; p99 ≤ 25 ms warm; Opus review of the server diff. |
| E9b | Reserved: the nonce-bound step-up of §9.12.7 | Only when a concrete need appears, and only for book-grant acts. |
| E9c | Erasure without a password (§16.3). Stands alone; needed today by every SSO-only account | `TestDeleteMe_*`; web and Mac offer it to an account without a password; the terminal points to the web |
| E9d | The notice gate for accounts an admin approved, in both modes (§9.12.4). Stands alone | `TestExchange_ApprovedAccountNeedsNoticeFirst` |
| E9e | Accounts created through the exchange (§9.12.11), after E9c and E9d. First inside it: the stable subject on every path and the one order of locks | The tests of §9.12.11. Web, Apple and the panel show the origin, the notice at the first sign-in, `via_client` and `email_held` before an admin can turn it on |
| E10a–E10c | Attachments in federation (LUMI-348, §14.8.12): home → follower, then follower → home, publish reserved | §14.8.12. |
| M1–M4 | Several organizations on one server | §22.10 |

Dependency: E0 → E1 → (E3, E5, E6, E7, E8-access); E8's `4410`/`reason` handling (web, Apple) → E5; E0 → E2 → (E3 providers, E8-sso); E0 → E4. E2 → E9. E5 lands before any sealed-book work touches paths.

---

## 20. Status

| Piece | State |
|---|---|
| This spec, amendments, vectors, Go reference (E0) | done 2026-12-14 (review below) |
| E1 | done 2026-12-14 |
| E2 | done 2026-12-14; cut: panel SSO (§9.10), MFA check on device approval (§11), setting a password after SSO (§10.6) |
| E3 | done 2026-12-14; provider create/edit and policies pages hidden until their routes exist |
| E4 | done 2026-12-14: TOTP and recovery codes; WebAuthn not built |
| E5 | done 2026-12-15 (migration `0026_enterprise_folders`, Opus review: two leaks found and fixed before deploy); admin `PUT`/`DELETE` folders and the managers route done 2026-12-17 (LUMI-351) |
| E6 | done 2026-12-17 (migration `0028_enterprise_federation`; six Opus review rounds): trust and rotation with retired keys and the closed anonymous rotate route, remote groups and per-frame attribution, folder ACL across links with held folders and parked edits, sever hides, the health counters (§14). |
| E7 | done 2026-12-14 |
| E8 | partial 2026-12-14: web, Apple, TUI have `4410` + `reason`, the access seal, group books, SSO buttons, the TUI device flow; 2026-12-15 (v0.4.7, v0.4.8): MFA in settings, restricted-folder lock and "sem acesso", folder rename through the server route; not done: panes following a re-key on the web, identities in settings |
| E9 | done 2026-12-17, **off by default** (`LUMI_TOKEN_EXCHANGE`): migration `0027_token_exchange`, `POST /api/auth/exchange` and the exchange-client admin routes (§9.12), `LUMI_DEVICE_VERIFICATION_URI` (§11.6), the Mac approval sheet with the palette command `device-approve` and `lumi://device` (§11.7); vectors `sso/exchange.json`. Not done: `verification_uri_app`, the TUI host line and the `/api/info` verification origin (§11.6–§11.7), exchange sessions in the clients' session lists (§9.12.5 transparency), the changeset's `exchange_client_id` (SPEC-OPS §10.5). E9b (§9.12.7) reserved. |
| E9c (erasure without a password), E9d (notice gate) | spec written 2026-12-23; not built; they do not wait for E9e |
| E9e (accounts created through the exchange, §9.12.11) | spec written 2026-12-23, corrected after two security reviews the same day; not built, no vectors yet |
| E10 (attachments in federation, LUMI-348) | spec written 2026-12-18 (§14.8); owner decisions D1–D3 settled 2026-12-18 (§14.8.13); `spec/vectors/fedfiles` and `spec/go/fedfiles` landed; **E10a built 2026-12-18** (relay protocol 4, migration `0030_federation_files`; three Opus review rounds, the last clean). E10b (uploads from the follower) not built; E10c reserved |
| Domain rules, access requests, provider icons (§10.7) | spec written 2026-12-22, vectors `sso/rules.json`, Go `go/sso.Admit`; server and web in progress |
| M1–M4 (several organizations) | spec written 2026-12-21 (§22), vectors `access/tenancy.json`; not built |
| People and roles in books by a server admin | spec written 2026-12-21 (SPEC-ADMIN §2.11); not built |

---

## 21. Decisions

**Owner decisions (2026-12-07, settled):**

- **O1 Tenancy (revised by the owner 2026-12-21):** a server may hold several organizations, isolated from each other; a person may belong to several, with one role in each (§22). It replaces the 2026-12-07 decision "one organization per server; federation covers several companies". Federation stays the answer for organizations that must not share an operator (R18).
- **O2 Personal books:** org and server admins see metadata only; no break-glass in v1.
- **O3 "Pastas com segredo":** a server-enforced ACL now; operator-proof secrecy only through sealed books later; the ACL schema reserves `folder_rules.sealed_keyring_id` (§8.10).

**Token exchange and device flow (LUMI-342, LUMI-343; recommended defaults adopted 2026-12-15):** D1 `private_key_jwt` only, no client secrets (§9.12.2); D2 the nonce-bound step-up is deferred to E9b and v1 answers `403 exchange_forbidden` on every freshness-gated route (§9.12.7); D3 only the host operator sets the verification URI (§11.6).

**Accounts created through the exchange (owner 2026-12-23, §9.12.11):** off by default and turned on per client with step-up; only people a domain rule allows, never a server admin; no account without the accepted version of the notice and its time; an email that an account holds is never linked by the exchange; every creation audited with the client's name and limited per minute. It changes §9.12.1 item 5. After the security review (2026-12-23): an admin's approval never finishes a link, the user confirms it from a fresh session; Entra's `preferred_username` is enough for admission only, with the strict guest check. **To be confirmed by the owner:** the removal hash stays while a provider with that issuer exists, and then 12 months.

**Attachments in federation (LUMI-348, owner 2026-12-18):** D1 reference-gated eligibility; D2 frames on the existing relay socket; D3 the per-link `files` switch defaults on, existing links included (§14.8.13).

**Several organizations (recommended defaults adopted 2026-12-21, §22):** M-D1 one organization per person until session reach exists (§22.9); M-D2 `group` and `org` books take people, groups and grants of their own organization only (§22.2); M-D3 retention follows the organization a row is about, not the strictest of the person's (§22.3).

**Adopted defaults (brief §4, all accepted by the owner on 2026-12-07):** OIDC generic plus a GitHub adapter, SAML/SCIM later (§9, §18); local password stays, disable only with an SSO admin and CLI break-glass (§12); link by `(issuer, sub)`, email only verified + allow-listed + password (§10.1); depth 5, union then ceilings, no deny rules except restricted folders (§4, §6); org roles `owner/admin/member/guest`, org admins never read content (§3, §7); panel SSO only for existing server admins (§9.10); lumi's own device flow (§11); MFA policy values and TOTP + WebAuthn with the TUI on TOTP or the device flow (§13); secrets under `LUMI_SECRET_KEY`, refusal without it (§9.8); federation v2 additive, `LUMI_FEDERATION_OPERATORS` stays (§14); audit retention 365 (30–3650) once an org exists (§16.2); Tailscale callback URL documented in E2 (§19).

**Interpretations made by this spec (recorded so a later reader can revisit them):**

1. "Highest role" is computed as the **union** of the applicable roles' capabilities (§6.3).
2. There is no per-grant read-only flag; a read-only grant is a grant of `Viewer`, and the brief's `vaults.read_only_default` is the book-wide `vaults.read_only` (§6.1, §6.4).
3. Stored ACL levels are `read`/`write`; `none` is the computed default of a restricted folder (§8.2). Nested rules narrow (§8.3). The owner of a `standard`/`personal` book is on every allow-list; on `group`/`org` books nobody is implicitly, and a rule keeps at least one live `write` row (anti lock-out).
4. Owners of the owning group hold Admin on a group book; owners of ancestor groups do not (§6.2).
5. `personal` books are owner-only; sharing converts them to `standard` (§5.4).
6. Notes in restricted folders get opaque ids to remove the id-collision oracle (§8.7).
7. New close code `4410 access_lost` instead of reusing `4404`, because a deleted note may become a conflict copy and a hidden one must not (§8.8).
8. Org-admin powers are exercised through `/api/org/*` and `/api/groups/*`; the panel stays server-admin-only (§3.2).
9. Grant coverage: wildcard entries are structural and owner-only; exact entries are checked against the actor's effective set (§6.1). Invites and role changes keep today's check.
10. SSO, MFA and the device flow work without an organization; new payload fields appear only with one (§2).
11. The admin panel's `admin.*` rows for the enterprise pages land with E3, not E0 (SPEC-KEYMAP §4.14), because the panel's runner does not honour `change` markers yet.

---

## 22. Several organizations on one server (O1 revised 2026-12-21, normative)

A server holds any number of organizations. This section is the delta over §3–§18; where an older sentence says "the organization", read "the organization of that group, book, provider or person". A server with zero or one organization behaves as before, except for the following, which hold on every server, also with `LUMI_MULTI_ORG=off`:

- Federation invites and peer members follow §14.1. An owner who is outside the organization on their own book follows §22.2 rule 1.
- **A person, not a token** (§15.2): an `lpa_` token cannot create an organization, the first included, nor raise anyone to `owner` or `admin`, nor lower or remove one (`403 session_required`). A script that did so stops working (`TestOrg_CreateAndPromoteNeedAPerson`).
- **Folder rules** (§8.9): a person newly named in a rule must already reach the book (`422 user_not_found`), and the same subject twice is `422 invalid_acl`.
- **Copying a book to a guest** of the organization (`POST /api/vaults/:vault/copies`) answers `400 recipient_not_found`, like a name that does not exist (`TestMultiOrg_CopyToAGuestReadsLikeNobody`).
- **Removing a person** (`DELETE /admin/v1/orgs/{org}/members/{user}`, §22.1) works with one organization too.
- **Revoking a trust** is one transaction: the trust and the links it covers end together, or nothing does. Repeating the `DELETE` finishes what is left (§22.7).
- **The file quota is 0 while the peer's trust cannot be read**, or while the server cannot tell whether it covers the book. Before, the server's default held (`TestFed_QuotaWithoutReadingTheTrust`).
- **Old `trust_revoked` rows** of a book's audit, written without `org_id`, are no longer shown to its Admins from outside the organization (rule 1).
- **Idle transactions.** The database ends a transaction in which the server asked nothing for 60 s, on every connection. An `idle_in_transaction_session_timeout` the operator set on the database, the role or the connection URL wins (`TestNew_LimitsIdleTransactions`).
- **The way back.** The schema is `0034` with floor 34. To return to an earlier server, run `migrate down` with the **new** binary first (§22.6).

Signing in does not change there: with the flag `off` and at most one organization, the public provider list is whole and `POST /api/auth/sso/find` is `404` (§22.11).

> **In review (2026-12-22).** The pause of §22.7 ("When a book's organization changes") with its audit rows, its resume route, the read-only state of a paused followed book, the revoke in one transaction, the file quota of 0 while a trust cannot be read, the hidden old `trust_revoked` rows, the owner a followed book needs (§22.7), when a server admin sees `other_org` (§22.2 rule 4) and all of §22.11 describe server code that is still under security review and whose tests have not run yet. Names, codes and limits there may still change. The three points marked **Decided** in §22.11 do not.

### 22.1 Model

| Thing | Belongs to |
|---|---|
| Person | zero or more organizations, one role in each (waves M1 and M1b: at most one, enforced by an index that M2 drops) |
| Group | exactly one; slug unique inside it; a parent is always of the same organization |
| `group` / `org` book | exactly one (`vaults.owner_org_id`) |
| `standard` / `personal` book | a person, never an organization |
| Grant or folder row with a `group` or `org` subject | the subject's organization (`org_id`) |
| Identity provider and its mappings | exactly one (none only on a server without organizations) |
| Trusted server | exactly one organization; one live trust per peer URL on the server until M4 |

- **Creating.** `POST /admin/v1/orgs` never adds existing accounts to the new organization. Only the first organization of a server takes every account as `member`, as today (§3.1).
- **Accounts without an organization** become possible: accounts created without one once several exist, and people removed from theirs. They behave as on a server with no organization (§2): own `standard` and `personal` books and books shared with them directly. They see no directory and no groups, and receive no organization grant.
- **New accounts** (registration, admin create, invite with sign-up, CLI) join automatically only while exactly one organization exists. With several, the creating path names the organization or the account gets none. A forgotten organization therefore shows nothing instead of the first organization's directory.
- **Moving a person** is remove, then add. Nothing moves silently.
- **Removing a person from an organization** (`DELETE …/orgs/{org}/members/{user}`, step-up, new; also allowed with one organization) runs in one transaction: ownership of its `group` and `org` books moves per §5.3 to people of that organization (`409 org_in_use` when a book has no next owner); the person's group memberships, direct memberships and `user` folder rows in that organization's books go; grants and folder rows for that organization's subjects on the person's `standard` books go, and so do all `remote_*` ones there, because the organization's trust let them in (the peers get the next control state); identities of that organization's providers are deleted; the org role goes (`409 last_org_owner`). All their sessions end, and §6.7 applies. Their `standard` and `personal` books stay theirs. The unused invites the person created for that organization's books, for people and for federation, are revoked. Removals of one organization run one at a time, and a book never goes to somebody who is leaving at the same moment. The answer is `200 {"sign_in": "password"|"sso"|"none", "books_moved": n, "jit_return": bool, "federation_links": [{id, vault: {id, slug, name}, peer_url, mode, paused}]}`; `sign_in: "none"` means the account has no way left to sign in.
- **Taking out an `owner` or `admin` needs a person** with step-up: an `lpa_` token gets `403 session_required`, a panel session without step-up `428 step_up_required`. An `lpa_` token may still remove a `member` or `guest`. Lowering an owner or admin follows the same rule (§15.2). For both, the role checked is the one found inside the write, so a promotion made meanwhile counts.
- **Links they made stay, and are listed.** `federation_links` holds the active links that other servers made with this person's invites, on the organization's books and on the `standard` books of its people. A link serves the book, not the person, so the removal does not end it. The administrator reviews each one and revokes those that should not stay (R21). With several organizations the list also holds, with `paused: true`, the links of the person's own `standard` books that the removal paused (§22.7). A panel MUST show the list when it is not empty, and tell the paused ones apart. Tests: `TestMultiOrg_RemovalListsFederationLinks`, `TestMultiOrg_RemovalPausesTheirLinks`.
- **Removal does not keep anyone out.** `jit_return: true` means that an enabled provider of the organization creates accounts at sign-in (`jit`). The removal deleted the person's identity there, so their next sign-in may create a **new** account in the organization with `default_org_role`. The old account's access does not come back. To keep someone out, the administrator either blocks the person at the provider, or disables the account (`POST /admin/v1/users/{id}/disable`) **without** removing them: the identity stays linked to the disabled account, which cannot sign in. A panel MUST say so when `jit_return` is true.

### 22.2 Isolation rules (normative)

"Outside" means: of an organization the caller does not belong to. Only server admins see all.

1. **Same answer as nothing.** For anyone but a server admin, an outside organization, group, member or book answers exactly like one that does not exist (§8.6): `404 not_found`, or `422 unknown_group` where a body names it. No count, name or timing tells them apart; the one exception is a book slug conflict (R19). The check runs before any other check. On a `standard` book shared with someone from outside its owner's organization, that person is not told of its `group`, `org` or `remote_*` grants and folder rows, nor of notices and audit rows about them, even as book Admin. An edit of theirs keeps the folder rows they do not see. They can neither delete a rule that holds such rows nor move its prefix, not even to a subfolder (`403 folder_denied`), because that would open the folder or part of it. The server asks this again inside the write; when it cannot ask, a folder rename in a book with rules is refused, never let through. This holds on every route, a folder rename (`POST …/folders/rename`, §8.9) and the rename of a parent folder included. Taking a single note, or a subfolder's notes in one rename, out of such a rule stays allowed to someone with `folder.manage` and `write` level on it, as in §8.5 (R22). Test: `TestMultiOrg_OutsiderCannotOpenAFolder`. In the book's audit, rows about a `remote_group` or `remote_user` are hidden from them like those about a `group` or `org`, old rows without `org_id` included (`TestMultiOrg_AuditHidesRemoteSubjects`). When they name a trusted server, the answer is always `422 trust_required`. **An owner is never an outsider on their own book.** An owner who is not of the organization its rows come from still lists every grant and folder row, may keep them in an edit, and may delete any of them and any rule. A group is masked: a grant shows `subject_id: null`, `slug: ""` and a fixed name; a folder row shows a stand-in id that is stable inside that rule and works nowhere else. Such a row may stay or go, never come in: the owner cannot change its level, nor add one, remote ones included (`422 trust_required`). Test: `TestOrg_OwnerManagesTheirBookFromOutside`. **Rows of a former organization** (left on a book whose owner changed organization) are masked the same way for everyone except server admins, people of the book's current organization included. What decides is the row's own organization, not the reader's. The owner can delete them, and a folder row of this kind is marked `other_org: true` (`TestMultiOrg_FormerOrgsRowsAreMasked`; it ships with the server of this section).
2. **Directory.** `/api/org/members`, `/api/groups`, group members, mention and assignee suggestions, and every user picker return people and groups of the caller's organization only. Suggestions inside a book come from the people of that book.
3. **Subjects.** A `group` or `org` book takes `group` and `org` subjects (grants, folder rows, owning group) of its own organization only. A `standard` book takes those of its owner's organization only. The database refuses anything else. A grant or a remote folder row is written only if the book still belongs to the organization the check used. Both are compared inside the transaction, and the store refuses the write as `org_mismatch` when they differ; the public routes answer it like an unknown group (`422 unknown_group` for a grant, `422 group_not_found` for a folder rule), so it tells nothing about the move (`TestMultiOrg_RemoteRowAgainstTheOrgChecked`).
4. **People in books.** Direct members of a `group` or `org` book must belong to its organization, guests included. A non-member is `422 unknown_user` for a server admin (§2.11 of SPEC-ADMIN, after the account lookup), and the ordinary "no such person" answer elsewhere. `standard` books may be shared directly with anyone: that is the owner's own choice and shows only that book. **Leftover rows give nothing:** a direct role or an ownership of a `group` or `org` book held by someone outside its organization (left by an older binary or a restored backup) is ignored when access is resolved, for one person and in the matrix. A `group` or `org` row of a folder rule counts only when its organization is the book's current one. One left by a former organization gives nobody access, neither the former organization's people nor the current one's, and does not satisfy the anti lock-out of §8.2. It counts again if the book returns to that organization. In a rule's list it carries `other_org: true` (§8.9) and does not name the organization or the group (`TestMultiOrg_FormerOrgRowGivesNothing`). A **grant** to a `group` or `org` follows the same rule: with several organizations it counts only while its organization is the book's (the owner's, for a `standard` book). A leftover one gives nobody access, on one read, in the matrix and in the sources shown to an admin, raises nobody's limit on what they may hand out, and counts again if the book returns. It stays in the list with `other_org: true` (§6.1) until someone deletes it (`TestMultiOrg_LeftoverGrantGivesNothing`, `TestResolve_LeftoverGrantsGiveNothing`). A server admin gets that mark only when the server has several organizations: with one, the grant still gives access, and the mark would say the opposite (`TestMultiOrg_OtherOrgOnlyWithSeveral`). `user` rows follow §8.9; a book whose rules name a person from outside does not enter an organization (`409 org_mismatch`).
5. **Invites.** Accepting an invite to a `group` or `org` book: a new account joins that organization with its `default_role`; an existing account of that organization joins the book; any other account gets the answer of an unusable invite and the use is not spent. Federation invites follow §14.1. An invite to a `standard` book adds nobody to an organization when several exist. An invite addressed to a username keeps answering the same whether the account exists or not.
6. **Admin powers.** Org `owner` and `admin` act in their organization only: `/api/org/books` lists its `group` and `org` books plus the metadata of `standard` and `personal` books owned by people whose only organization it is; self-add and self-join work only inside it. With one organization the list is unchanged.
7. **Re-parent, kind change, transfer.** A group never changes organization. A book becomes `group` or `org` only in the owner's organization, and only when every direct member, grant and folder row fits rule 3 and rule 4 (`409 org_mismatch`, detail says how many do not). To move a book to another organization: make it `standard`, clear the old subjects, transfer it, then change the kind. A `standard` book with group or org subjects refuses a transfer to a person of another organization (`409 org_mismatch`). `remote_*` grants and folder rows count as misfits too whenever the book's organization, or its owner's for a `standard` book, changes: the former one's trust let them in (`TestMultiOrg_RemoteSubjectsHoldTheBookBack`).
8. **Resolver.** An `org` grant applies to people of the grant's organization, while that is the book's (rule 4). The direct and owner rows of a `group` or `org` book count only for that organization's people (rule 4). `Snapshot` keys roles by organization, and nothing in it answers "is this person in *the* org".
9. **Matrix, history, audit, exports.** Admin routes are server-admin only and may show all; each row names its organization and `?org=` filters. "Who had access on date Y" replays an `org` grant against that organization's members only (`access_history.via = 'org:<id>'`). A person's own export lists their organizations; it never names another person.
10. **Webhooks.** `webhook_destinations` applies per organization: a `group` or `org` book follows its own; a `standard` book follows its owner's. An organization subscription, when built (SPEC-EVENTS), carries an `org_id` and never sees another organization's books.
11. **SSO.** A provider signs in people of its organization only. JIT creates the account in it with `default_org_role`. A mapping's group must be of the same organization. An email offer (§10.1 step 3) and a link are made only for an account of that organization; anything else is `403 sso_not_provisioned`, with no hint that the account exists. An identity whose account is no longer in the provider's organization signs in nobody. This check starts when a second organization exists. Which providers a stranger is told of, and how a person finds theirs: §22.11.
12. **Federation.** §22.7.
13. **Errors never name another organization**, except to a server admin.

### 22.3 Policies: which value wins

- **MFA.** Each organization may set `mfa` (`organizations.mfa_policy`, NULL = the server's). The strictest of the server's value and the person's organizations' values applies, in the order `off < optional < required_for_admins < required`. `required_for_admins` of an organization covers its own owners and admins; the server's covers server admins and the owners and admins of any organization. Until M3 only the server's value exists and applies to everyone.
- **`password_login`, `sso_session_ttl`** stay server-wide.
- **Retention.** This deviates from "the strictest of the person's organizations": one organization's short setting must never erase another's evidence. A row about an organization, its groups or its books follows **that** organization's `audit_retention_days`. A row of no organization (sign-in, account, `standard` and `personal` books, server administration) follows the shortest of the server's value and the values of the acting person's organizations. A row with no acting person follows the server's value.
- The server's value is a new `server_settings` row `audit_retention_days`. While one organization exists it equals that organization's value and both change together through today's route. Creating a second organization sets it to the first one's value, whatever an older row says, so nothing is pruned earlier than the day before. Without an organization `LUMI_AUDIT_RETENTION_DAYS` stays authoritative.
- Until M3 stamps rows with their organization, the prune uses one value for every row. With one organization it is that organization's. With several it is the **longest** of theirs and the server's: late, never early.

### 22.4 Routes (additive)

**Admin** (`/admin/v1`, step-up as in §15.2; every write below needs it except a rename):

| Route | Notes |
|---|---|
| `GET /orgs` | `{items: [Org + {members, groups, books}], next_cursor}` |
| `POST /orgs` `{name, slug, default_role, audit_retention_days, owners?: [id or username], public_providers?: [id]}` | `201 Org`. `owners` may be empty when an organization already exists: the server admin runs it until an owner is set. Owners must belong to no organization (`409 already_in_org`). `409 org_exists` when the slug is taken, or when a second one is not enabled. `409 providers_public` on the second one (§22.11) |
| `GET/PATCH/DELETE /orgs/{org}` | as `/org`; delete is `409 org_in_use` while it has a group, `group` or `org` book, grant, folder row, provider or live trust |
| `GET /orgs/{org}/members` | as `/org/members` |
| `PUT /orgs/{org}/members/{user}` `{role}` | `201` added, `200` changed or unchanged; `409 already_in_org` until M2; `409 last_org_owner`; giving or taking away `owner` or `admin` needs a person (`403 session_required`) |
| `DELETE /orgs/{org}/members/{user}` | §22.1: `200 {sign_in, books_moved, jit_return, federation_links}`; `409 last_org_owner`, `409 org_in_use`; taking out an `owner` or `admin` needs a person |
| `GET/POST/DELETE /orgs/{org}/login-link` | §22.11: `200` / `201 {code, url}`, `204`; the `GET` needs no step-up |
| `POST /users` | gains `org_id?`, `org_role?` (`member`, `guest`, `admin`, `owner`; default the organization's `default_role`), written in the same transaction |
| `GET /groups`, `/groups/tree`, `/vaults`, `/users`, `/providers`, `/trusted-servers`, `/access/matrix`, `/audit` | gain `?org=`; items gain `org: {id, slug, name}` or `null` |
| `POST /groups`, `POST /providers`, `POST /trusted-servers`, `PATCH /vaults/{id}` (`kind: "org"`) | gain `org_id?` |

- **Today's singular routes** (`/org`, `/org/members[/{user}]`, `/policies/audit_retention_days`): with one organization, unchanged. With several, every method but `POST /org` answers `409 {"error":"org_ambiguous","detail":"use /admin/v1/orgs/{id}"}` and changes nothing. With none, as today. `POST /org` stays "create the first": `409 org_exists` when any exists.
- **A create without `org_id`**: one organization → that one. A sub-group takes its parent's. Several and none named → `409 org_ambiguous`. The server never picks.
- `GET /groups` without `?org=` returns all organizations' groups with `org` on each: a server admin may see them all, and an old panel keeps working.
- `/api/groups/:group` and the admin route take ids. Slugs are never a key across organizations.

**Clients** (`/api`):

- `GET /api/org`, `/api/org/members`, `/api/org/books`, self-add: the **caller's** organization, whatever the server holds. A caller in none: `404`, as on a server without one. This gives no hint about the others, and no client changes for M1.
- M2 adds `GET /api/orgs` (own organizations only: `{id, name, slug, my_role}`) and `/api/orgs/:org/{members,books,books/:vault/self-add}`. A caller in several gets `409 org_ambiguous` from the singular routes. `POST /api/vaults`, `PATCH /api/vaults/:vault` and `POST /api/groups` gain `org_id?`, needed only by a caller eligible in several. Groups, book `group` objects and `access` gain `org: {id, slug, name}`.

- `POST /api/vaults/:vault/federations/:id/resume` (`vault.federate`): §22.7. A link's object gains `pause_reason`: `org_changed` or `org_held`, absent for any other pause (`null` in the admin API).
- `POST /api/auth/sso/find` (public) and `sso_find` in `GET /api/info`: §22.11.

New codes: `org_ambiguous` (409), `org_mismatch` (409), `already_in_org` (409), `unknown_user` (422), `providers_public` (409), `login_domain_taken` (409), `public_mail_domain` (422). All others exist.

**Audit payloads**: every `org.*`, `group.*`, `grant.*`, `idp.*` and `federation.trust.*` row carries `org_id` from M1 on. A `vault.kind_change` row carries `org_id` and `old_org_id`; in the book's audit only people of every organization it names read it. New actions: `org.member_add`, `org.member_remove`, `org.login_link`, `federation.pause`, `federation.resume`.

### 22.5 Enabling

`LUMI_MULTI_ORG=on|off` (default `off`, checked at boot). `off` refuses only the creation of a second organization (`409 org_exists`); every isolation rule is active either way, so turning it `off` later never merges anything. `GET /admin/v1/status` reports `multi_org`. The panel hides "Nova organização" while it is off. The flag MUST stay `off` until the web and Apple clients have the two sign-in entries of §22.11: without them, people of an unlisted provider cannot sign in.

### 22.6 Migration `0034_multi_org`

Number: after `0033` (§17). It creates `schema_floor` with `min_version` 34, so an earlier server that checks the floor refuses to start on this schema.

- `organizations`: drop `singleton`; primary key `id`; `slug` unique.
- `org_members`: `org_id`; primary key `(org_id, user_id)`; unique index `org_members_one_org (user_id)` until M2.
- `groups`: `org_id`; unique `(org_id, slug)` and `(id, org_id)`; the parent key becomes `(parent_id, org_id) → groups(id, org_id)`, so a cross-organization parent cannot be stored.
- `group_members`: `org_id`; keys to `groups(id, org_id)` and `org_members(org_id, user_id)`, both cascading.
- `vaults.owner_org_id`: set exactly when the kind is `group` or `org`; `(owner_group_id, owner_org_id) → groups(id, org_id)`.
- `book_grants.org_id`, `folder_acl.org_id`: the subject's organization; a trigger refuses a subject outside the book's (`org_mismatch`).
- `identity_providers.org_id`, `trusted_servers.org_id`: NULL only without an organization; creating the first organization attaches those rows to it. A trigger keeps a mapping inside its provider's organization.
- `identity_providers.listed` (default true, so existing providers stay in the public list), `sso_login_domains(domain, provider_id, created_at)` with `domain` as primary key, and `organizations.login_code` (unique): §22.11.
- `vault_federations.pause_reason`: NULL, or `org_changed` or `org_held` on a paused link (§22.7). Down drops the column and the link stays paused, as if an administrator had paused it.
- `access_history`: `via 'org'` becomes `org:<id>`, and `org` subjects carry the id.
- `BEFORE INSERT` triggers fill a missing organization while exactly one exists and raise `org_ambiguous` otherwise, so a writer that forgets it fails instead of leaking, and an earlier server that does not check the floor yet, or is already running, still works on this schema with one organization.
- **Stop the old server first**, and any backup. The migration locks every table it rewrites in one statement. The 15 s limit is for each table's lock, not for the total, and a running server can hold them all. When a lock does not come it stops with `the database is in use; nothing was changed`. After that, or after losing a deadlock (`40P01`), nothing was changed and the schema is not left dirty: the next start tries again. Tests: `TestMultiOrg_MigrationLockTimeoutRetries`, `TestMultiOrg_MigrationDeadlockRetries`.
- `folder_acl` rows of deleted groups are dropped and the rule stays, so its folder stays closed until a manager is set. From then on deleting a group removes its rows.
- **Existing servers**: the organization becomes the first one with everything attached. No account, role, group, book, grant, route or payload changes. Accounts: every account already has a role, so none is left out.
- **Down** restores the old schema and refuses while more than one organization exists. `lumi-server migrate down` asks before it starts, so version, schema and floor stay as they were (`TestMultiOrg_DownRefusedWithSeveralOrgs`). Only the binary that brought `0034` has this check: an earlier one leaves the version marked dirty. So going back is: stop the server, `migrate down` with the new binary, then start the old one. Repairing a dirty version: `server/docs/ADMIN.md`.
- M3's migration adds `organizations.mfa_policy`, `audit_log.org_id` and `access_history.org_id` (filled by the writer, backfilled from the book and from payload `org_id`).

### 22.7 Federation (§14 keeps its meaning)

- A trust is made for one organization. Its `link` level lets book Admins of **that** organization link without an operator; everyone else falls back to `LUMI_FEDERATION_OPERATORS`. `remote_*` subjects of that peer are accepted only on books of that organization (its people's `standard` books included).
- **Slugs in `group@peer` are ambiguous once slugs are unique per organization.** The follower resolves an incoming slug only among the groups of the organization that holds its live trust in that home. With several organizations and no such trust it resolves no group. With one organization, as today. **A followed book is owned by one of the organization's people** (or is its `group` or `org` book) for that trust to serve it: on anybody else's book the trust does not hold, and `group@<this server>` gives nobody access (`TestFed_TrustOrgIsPerBook`). If it cannot be read whether the trust covers the book, that is an error, never a guess.
- **A trust rules only the links of the books it covers.** It covers the books of its organization, its people's `standard` books included; with one organization, every book. Its `ceiling`, `expires_at`, `allowed_subjects` for `user@peer` members and `file_quota_mb` apply to those links only. A link of another organization's book keeps its own ceiling and the server's default quota, as with a peer nobody trusts. A trust of no organization goes on limiting every link (`TestFed_TrustLimitsOnlyItsOrgsLinks`, `TestFed_TrustOfNoOrgRulesEveryLink`, `TestTrustScope_OneOrgCoversEveryBook`).
- **Revoking a trust ends the links it covers, and no other.** Another organization's links stay and its books get no audit row about it. The `federation.revoke` row of a link that ended says `reason: "trust_revoked"` and carries the trust's `org_id`. People outside the book's organization do not see it, nor older rows without `org_id` (rule 1). Tests: `TestFed_RevokedTrustLeavesOtherOrgsLinks`, `TestMultiOrg_RevokedTrustIsNotTold`.
- **In doubt, closed.** While the server cannot tell whose a book is, its link passes no capability and does not run. A revoke in that state is refused and changes nothing.
- **A revoke is all or nothing.** The trust and the links it covers end in one transaction (`TestFed_RevokeCutsAllOrNothing`). The server then looks once more for links made meanwhile. An error from that second look leaves the trust ended; repeating the `DELETE` cuts what is left, and answers `409 conflict` when nothing is left or when another live trust with the peer exists by then (`TestFed_RevokeFinishesTheJob`, `TestFed_OldTrustDoesNotCutTheNewOnes`).
- **When a book's organization changes**, the limits of the former organization's trust stop holding with nobody having decided that the peer may get what they held back. So, with several organizations:
  - **What counts as a change:** the owner of a `standard` book leaves or joins an organization, or hands the book to someone of another one or of none; the second organization is created, which ends the first one's trusts on every book outside it.
  - **Pause.** In the same transaction, every active link of the book that a live trust of the **former** organization covered is paused, with `pause_reason: "org_changed"` and two audit rows (below). A trust that has expired but was not revoked counts too. A link already paused by an administrator keeps that pause (on a followed book it becomes `org_held`, below), and a link with a peer the former organization did not trust goes on.
  - **No pause without a former organization.** The book of a person who joins their first one comes under its trusts at once (`TestMultiOrg_JoiningAppliesTheTrust`). With one organization nothing is paused, because its trusts cover every book; deleting the last but one therefore pauses nothing either.
  - **Afterwards**, in every direction, the book's sessions with its peers close and its control document is rebuilt, so the ceiling, expiry and `allowed_subjects` that hold now apply (`TestFed_BookOrgChangedClosesItsSessions`, `TestFed_BookOrgChangedRebuildsTheDocument`). The old document stops being valid in the same transaction as the change, so a server that stops before the rebuild never serves it again and rebuilds it when it is next asked for (`TestMultiOrg_RestartBetweenJoinAndRebuild`).
  - **Resume.** `POST /api/vaults/:vault/federations/:id/resume` answers `200` with the link. Whoever holds `vault.federate` on the book may do it, in a session of their own and not with an `lpk_` token. On a **followed** book only its owner may, and needs no capability for it; anyone else gets `403` (`TestFed_OnlyTheOwnerResumesAFollowedBook`). It ends an `org_changed` pause only: `409 conflict` for an administrator's pause, `org_held` included, and for a link that is not paused, `404 not_found` for a link of another book. It is audited `federation.resume`. A server admin resumes any kind in the panel, with `POST /admin/v1/federations/{id}/resume`; a pause set there is always an administrator's (`TestFed_ResumeOrgPaused`).
  - **A followed book is read-only while it waits.** The trust's ceiling ends with the change, and without this rule people could write here at once what the ceiling forbade, and send it home after a resume. So while a link of role `follower` waits (`org_changed` or `org_held`), everyone here only reads the book, its owner and Admins included (`TestFed_WaitingFollowedBookOnlyReads`). It is resumed only by the book's owner, in the app, or by a server admin, in the panel: its content belongs to the peer, perhaps joined only because of the former organization's trust.
  - **`org_held`** is a followed book that waits **and** that an administrator paused, before the change or during the wait. Only a server admin resumes it, and the book stays read-only until then. Without this second reason, the administrator's pause would erase the first and open the book for writing. Clients show it as waiting for the administrator (`TestMultiOrg_FollowedBookWaitsForItsOwner`).
  - **A waiting followed book cannot be unlinked by its owner.** Unlinking needs `vault.federate`, which the read-only state takes from everyone. The owner resumes the link first, or asks a server admin, who can revoke it in the panel at any time.
  - **Two audit rows.** Each link the change pauses writes `federation.pause` twice, in the same transaction (`TestMultiOrg_PauseIsToldToBothSides`):
    - one **on the book**, with the link and `reason: "org_changed"`. It names neither the organization nor the trust. It names who acted only when that person is a direct member of the book and not a server admin; otherwise it has no actor, because the change happened in an organization the book's readers may not know;
    - one **without a book**, for the former organization, with its `org_id`, the `trust_id`, the `federation_id` and the actor. It shows in `GET /admin/v1/audit?org=`.
    - A link that an administrator had already paused gets neither when it becomes `org_held`. The later `federation.resume` is on the book only: the link does not keep which organization it left.
  - **What the person is told.** Before resuming, a client MUST list the people of the peer who are members of the book and say that the old limits no longer apply to them. The server does not refuse.
  - **After it resumes**, the link follows the trust that covers the book now, or its own ceiling when there is none. Clients show why the link waits, and offer to resume it only to those who may.
  - **Known and accepted:** an owner who leaves the organization may resume the links of their own `standard` book at once. The book is theirs, they could already copy it, and the organization's grants and folder rows on it are gone (§22.1).
  - Tests: `TestMultiOrg_RemovalPausesTheirLinks`, `TestMultiOrg_TransferPausesTheLinks`, `TestMultiOrg_SecondOrgPausesOutsiders`.
- **The pinned key holds for every link with the peer**, whichever organization a book belongs to: the key is the peer's identity, not a permission. A rotation or a re-pin moves them all (`TestFed_PinnedKeyHoldsForEveryOrg`). In the admin's answer `links` counts the active links the trust covers, which a revoke ends; `links_key_mismatch` counts those of every organization.
- **One live trust per peer URL** (`409 trust_exists`), until M4. A second organization cannot make its own trust with the same peer: its book Admins link through `LUMI_FEDERATION_OPERATORS`, and its books take no `remote_*` subjects of that peer. Two organizations trusting the same peer need a qualified subject (`<org>/<group>@peer`) and a control-document change: wave M4.
- `trusted_servers.org_name` stays the peer's display name.
- Invites and peer members follow §14.1. Removing a person from an organization revokes the unused federation invites they made for its books (§22.1).

### 22.8 Threats

| # | Threat | Mitigation | Test |
|---|---|---|---|
| M-T1 | Directory search, mentions or group lists show another organization's people | §22.2 rules 1 and 2: the queries take the organization as a required argument | `TestMultiOrg_DirectoryIsolated`, `TestMultiOrg_GroupsIsolated` |
| M-T2 | An `org` grant reaches people of every organization | rule 8; `access/tenancy.json` | `TestMultiOrg_OrgGrantOwnMembersOnly` |
| M-T3 | A group is re-parented into, or granted by, another organization and inherits its grants | composite keys, triggers and service checks | `TestMultiOrg_ReparentAcrossRefused`, `TestMultiOrg_GrantForeignSubjectRefused`, `TestMultiOrg_SchemaRefusesCrossOrg` |
| M-T4 | An organization admin reads metadata of, or self-adds to, another's books | rule 6 | `TestMultiOrg_AdminBooksOwnOnly`, `TestMultiOrg_SelfAddForeignIs404` |
| M-T5 | Status, body, slug conflict or invite answer reveals the other organization | rules 1 and 5; slugs unique per organization | `TestMultiOrg_NoOracle` (byte comparison over every `/api/org*` and `/api/groups*` route), `TestMultiOrg_RemoteSubjectsTellOutsidersNothing`, `TestMultiOrg_KindChangeAuditKeepsToItsOrgs` |
| M-T6 | An invite or sign-up lands someone in the wrong organization | no automatic join with several; rule 5 | `TestMultiOrg_NewAccountJoinsNone`, `TestMultiOrg_InviteJoinsBookOrg`, `TestMultiOrg_InviteForeignAccountRefused` |
| M-T7 | An identity provider of one organization signs in as a person with access in another | rule 11; one organization per person until M2; from M2, §22.9 | `TestMultiOrg_ProviderForeignAccountRefused`, `TestMultiOrg_MappingForeignGroupRefused`, `TestMultiOrg_EmailOfferOwnOrgOnly` |
| M-T8 | `eng@peer` reaches the wrong organization's `eng` | §22.7 | `TestMultiOrg_RemoteGroupSlugScoped`, `TestMultiOrg_TrustJoinerScoped` |
| M-T9 | One organization's webhook allow-list or subscription covers another's books | rule 10 | `TestMultiOrg_WebhookHostsPerOrg` |
| M-T10 | Matrix, history or export mixes organizations | rule 9 | `TestMultiOrg_HistoryOrgScoped`, `TestMultiOrg_MatrixOrgScoped`, `TestMultiOrg_UserExportOwnOrgs` |
| M-T11 | A removed person keeps access through a direct role, a folder row, an identity or a session | §22.1 removal; a new account through JIT is R20 | `TestMultiOrg_RemoveMemberDropsEverything` (sockets closed within 5 s), `TestMultiOrg_OverlappingRemovalsKeepBooksInside` |
| M-T12 | One organization's retention erases another's evidence | §22.3 | `TestMultiOrg_RetentionNeverEarly`, `TestMultiOrg_RetentionOfTheOnlyOrg` (M1), `TestMultiOrg_RetentionPerRow` (M3) |
| M-T13 | A singular route silently acts on the first organization | `org_ambiguous`; no `LIMIT 1` or unfiltered read of `organizations` | `TestMultiOrg_SingularRoutesAmbiguous`; the lint `TestMultiOrg_NoUnscopedOrgQueries` over the SQL |
| M-T14 | A server with one organization changes behaviour | §22.6 | `TestCompat_OneOrgGolden` (every org, group, grant, matrix and invite route, before and after), `TestCompat_NoOrgGolden`, `TestMultiOrg_MigrationUpDown` |
| M-T15 | A person makes a federation invite, loses access, and a server of theirs still takes a whole copy of the book | §14.1: the author's access is checked at acceptance, inside the write; 30 days at most; removal revokes (§22.1) and lists the links already made (R21) | `TestAccept_RechecksTheInviter`, `TestAccept_AuthorLosesTheBookMeanwhile`, `TestMultiOrg_RemovalListsFederationLinks`, `TestFederationInvite_DiesWithTheInvitersAccess`, `TestMultiOrg_RemovalRevokesFederationInvites` |
| M-T16 | A stolen `lpa_` token removes or lowers the owners and admins of an organization | §15.2: a person with step-up, for the role found inside the write; the last owner stays | `TestOrg_LoweringSeesAPromotionMeanwhile`, `TestMultiOrg_RemovingAnAdminNeedsAPerson`, `TestMultiOrg_OrgAndItsAdminsNeedAPerson`, `TestOrg_CreateAndPromoteNeedAPerson` |
| M-T17 | A leftover direct or owner row lets an outsider into a `group` or `org` book, or a leftover grant lets a former organization's people into a book | rules 4 and 8: ignored on every read | `TestResolve_StrayRowsGiveNothing`, `TestMultiOrg_StrayRowsGiveNothing`, `TestResolve_LeftoverGrantsGiveNothing`, `TestMultiOrg_LeftoverGrantGivesNothing` |
| M-T18 | Folder rules used to test which accounts exist, or to open a folder closed to people the actor cannot see (rule deleted, or its prefix moved) | §8.9: one `user_not_found`; rule 1: `folder_denied` | `TestMultiOrg_FolderRulesNameOnlyPeopleOfTheBook`, `TestMultiOrg_OutsiderCannotOpenAFolder` |
| M-T19 | One organization's trust narrows, pauses or ends another organization's links, or tells that it exists | §22.7: a trust rules only the links of the books it covers | `TestFed_TrustLimitsOnlyItsOrgsLinks`, `TestFed_RevokedTrustLeavesOtherOrgsLinks`, `TestMultiOrg_RevokedTrustIsNotTold` |
| M-T20 | A book leaves an organization and its links go on without the trust's limits, so a peer gets what the ceiling, the expiry or the allowed subjects held back, or a followed book opens for writing here | §22.7: the links pause in the same transaction, until someone who may resumes them, after seeing whom that lets in; a followed book is read-only meanwhile | `TestMultiOrg_RemovalPausesTheirLinks`, `TestMultiOrg_TransferPausesTheLinks`, `TestMultiOrg_SecondOrgPausesOutsiders`, `TestFed_ResumeOrgPaused`, `TestFed_WaitingFollowedBookOnlyReads`, `TestMultiOrg_FollowedBookWaitsForItsOwner` |
| M-T21 | A stranger reads from the sign-in screen, or finds by trying, which organizations use the server | §22.11: unlisted providers, a random link code, opt-in domains, one answer for everything not found, rate limits | `TestMultiOrg_PublicRoutesHideUnlisted`, `TestMultiOrg_NewProviderIsNotPublic`, `TestMultiOrg_LoginLink`, `TestFind_OneAnswerForNothingFound`, `TestFind_LimitedAndAbsentWithOneOrg` |
| M-T22 | An e-mail domain is pointed at the wrong organization's provider, which then asks other people for their passwords and, with `jit`, makes them an account in the wrong organization | §22.11: only a server admin sets it, as a person with step-up; public mail refused; one provider per domain; a client MUST show the name found and ask before it goes to the provider | `TestMultiOrg_LoginDomains`, `TestLoginDomains` |

**Residual risks.** **R16** Usernames are unique on the server, so open registration still tells that a name is taken, as today. **R17** The display name of a listed provider is public, and that of an unlisted one is told to whoever has the link code or a login domain: choose names accordingly. **R18** A server admin sees and may act in every organization; organizations that must not share an operator need separate servers and federation. **R19** Book slugs are unique on the server, because the slug names the book's directory: `slug_taken` tells that some book uses it. The answer carries the code only, never the book, its organization or its owner. **R20** A person removed from an organization can come back with a new account while one of its providers creates accounts at sign-in and still accepts them. The answer warns (`jit_return`), and keeping them out is the administrator's act (§22.1). **R21** The author of a federation invite is checked when it is accepted, not afterwards: a link already made stays when that person leaves, until someone with `vault.federate` revokes it. Accepted, because the link serves the book. The mitigation is `federation_links` in the removal answer (§22.1). Of the links on the person's own `standard` books, which leave with them, it lists only those the removal paused, and losing only the book, not the organization, gives no such list: the book's Admins see its links in the book. **R22** Someone from outside the organization who has `folder.manage` and `write` level on a restricted folder can move a single note, or a subfolder's notes in one rename, out of it, even when its rule has rows they do not see (rule 1). Accepted, because that person can already read and copy those notes. **R23** Whoever tries a login domain that is set learns that somebody there uses this server; hence domains are opt-in (§22.11). **R24** An unlisted provider still leaves a hint that the server has some provider, never which: the device flow is available, and `password_login` other than `enabled` is told in `/api/info`. **R25** The list of public mail services is not complete and cannot be: the server admin who sets a domain answers for it being the organization's.

### 22.9 One person in several organizations (M2)

M2 may drop `org_members_one_org` only together with:

- the client routes and the organization picker of §22.4 on web, Apple and TUI;
- **session reach**: a session rooted in a provider of organization X reaches X's `group` and `org` books and the person's own and directly shared `standard` books, never another organization's `group` or `org` books or directory. A password session, with the factor the strictest policy asks, reaches them all. It is a ceiling in the resolver, `org_session`, checked on REST, tickets and feeds. Without it X's identity provider could open Y's books. Token-exchange sessions follow the same ceiling;
- strictest MFA (§22.3), and rule 6's "whose only organization it is" tested with a person in two;
- `lpk_` tokens inheriting the reach of the session that created them.

### 22.10 Waves

| Wave | Content | Size | Gate |
|---|---|---|---|
| **M1** | §22.6 migration; `Snapshot` by organization; every org query scoped; rules 1–13 for one organization per person; `/admin/v1/orgs…`, `org_id` on creates, removal; `LUMI_MULTI_ORG`; the pause of §22.7; signing in (§22.11) | **L**: about 25 server files, 2 000–3 000 lines with tests. Clients: none while the flag is `off`; web and Apple need the sign-in entries of §22.11 before it goes `on` | §22.8 M1 tests, `TestCompat_OneOrgGolden`, an independent security review of the diff |
| **M1b** | Panel: organization list and switcher, "Nova organização", members add and remove, organization on users, groups, providers and trusts; the sign-in settings of §22.11 | **M**: 6 pages | page tests, pt-BR/en, keyboard-only |
| **M2** | A person in several organizations (§22.9); drops `org_members_one_org` | **L**: server and all three clients | session-reach matrix; a second security review |
| **M3** | Per-organization MFA, per-row retention, `org_id` on audit and history, organization audit view | **M**: server and panel | strictest-wins table; prune per row |
| **M4** | Two organizations trusting one peer (qualified subjects, control document) | **M**, relay protocol bump | two-server suite |

M1 is shippable alone and safe with the flag `off`: the schema and the scoping go live and nothing visible changes. The flag goes `on` only after every M1 gate passes and web and Apple can sign people in through an unlisted provider (§22.11).

### 22.11 Signing in with several organizations

*In review: see the note at the start of §22.*

A sign-in screen that lists every provider tells any visitor which organizations use the server. With several organizations the public list therefore holds only the providers somebody chose to show, and a person reaches the others by their organization's link or by their e-mail domain.

**`listed` is not access control.** It hides names from strangers and nothing else. `GET /api/auth/sso/:id/start` works for whoever has the id of an enabled provider, listed or not. The provider, and rule 11, decide who signs in. No text, in a client or in the panel, may present an unlisted provider as protected.

**When it applies.** From the moment `LUMI_MULTI_ORG` is `on` or the server has more than one organization. Otherwise the public list shows every enabled provider whatever its `listed` says, so nobody loses the only way in, and `/find` answers `404 not_found` (`TestPublicProviders_UnlistedOnlyWithSeveral`).

**Going back to one organization.** With the flag `on` nothing changes: unlisted providers stay hidden and links keep working. With it `off`, the public list is whole again, so the unlisted providers of the organization that remains become public and login links stop leading anywhere. The server asks nothing; the panel warns of it before it deletes the last but one organization while the flag is `off`.

**Public list.** `GET /api/auth/sso/providers` and the list in `GET /api/info` return the enabled providers with `listed: true`.

- `/api/info` gains `sso_find: true` where `/find` answers; the field is absent elsewhere. Clients go by it, never by the number of providers.
- When no provider is listed and `password_login` is `enabled`, `/api/info` answers as a server without SSO, apart from `sso_find`.
- The device flow (§11) stays available with unlisted providers only.

**`listed`** is a field of the provider in the admin API.

- Providers that exist when `0034` runs stay listed.
- **Decided:** a provider created while the server has several organizations starts unlisted unless the request says `listed: true`. With one organization, or none, it starts listed.
- **Decided: the question about public providers must be answered.** Creating the **second** organization while any provider is listed, enabled or not, answers `409 {"error": "providers_public", "detail", "providers": [{id, slug, display_name}], "passwords_off": bool}` and creates nothing. `passwords_off: true` means that `password_login` is not `enabled`: with no provider public, people then get in only through the organization's link or a login domain, and the panel MUST say so before it accepts an empty list. The command line prints the same warning (`TestMultiOrg_PublicProvidersSaysPasswordsAreOff`). The caller repeats the request with `public_providers`, the ids that stay public; `[]` keeps none. The others become unlisted in the transaction that creates the organization, and the choice is in the `org.create` audit row. An id that is not in the list is a validation error. Without a listed provider, and from the third organization on, nothing is asked. A script that creates the second organization must send the field. On the command line it is `lumi-server org create --public-providers slug,slug|none` (`TestMultiOrg_SecondOrgAsksAboutPublicProviders`).

**The organization's link.** `POST /admin/v1/orgs/{org}/login-link` makes a random code of 144 bits and answers `201 {code, url}`. The organization has one link at a time: a new one stops the one before.

- `url` is `<web address>/#/entrar/<code>`. The code is in the fragment, which browsers send to no server. `url` is `null` when the server does not know its web address (`LUMI_WEB_BASE_URL`, or the first of `LUMI_ALLOWED_ORIGINS`).
- `GET` answers the same object, both fields `null` without a link. `DELETE` takes the link away (`204`). `POST` and `DELETE` need step-up.
- The audit row `org.login_link` says `new` or `removed` and never holds the code.
- The code leads to **all** enabled providers of the organization. It is no credential: it opens nothing by itself, and an organization may post it on its intranet.

**Login domains.** `login_domains` of a provider is the list of e-mail domains that lead to it, at most 16.

- It is opt-in and separate from `config.allowed_email_domains`, which rules who may sign in and never leads anybody to a provider.
- **Decided:** in v1 a domain leads to one provider of the server (`409 login_domain_taken`). An organization with two providers uses its link.
- Only a server admin sets it, as a person with step-up: an `lpa_` token that would change it gets `403 session_required`.
- A domain is an ASCII host name of two labels or more, lower-cased, an international one in its `xn--` form. Public mail services, and endings under which anyone registers names (`com.br`, `co.uk`), are `422 public_mail_domain` (R25).

**Finding a provider.** `POST /api/auth/sso/find` takes exactly one of `{"domain"}` and `{"code"}`, in the body so that neither reaches a URL or a log.

- It answers `200 {"providers": [{id, display_name}]}` with the enabled providers the value leads to, and never the organization or the provider's slug.
- **One answer for nothing.** An unknown or malformed value, a link that was replaced, a disabled provider and an organization without providers all answer `{"providers": []}` after the same query. A client says that it found nothing, without guessing why.
- **Never an e-mail address.** Clients send only what follows the `@`. A `domain` with an `@` is `400 invalid_body` before any lookup, like a body with both fields, neither, or an unknown one.
- `Cache-Control: no-store`. 10 requests per minute per client IP and 3 000 per minute on the whole server (`429 rate_limited`). Nothing is recorded.
- Tests: `TestFind_OneAnswerForNothingFound`, `TestFind_LimitedAndAbsentWithOneOrg`, `TestMultiOrg_PublicRoutesHideUnlisted`.

**What a client does with the answer (MUST).**

- **It never goes straight from `/find` to a provider.** It shows the `display_name` that came back and asks, also when there is only one. A domain set on the wrong provider would otherwise take the person to a stranger's password page, and with `jit` give them an account in the wrong organization.
- **It removes the code from the address and from the history at once**, before it calls `/find` (web: `history.replaceState`), and stores it nowhere.
- **When `/find` answers `404`**, `#/entrar/<code>` shows the ordinary sign-in screen with the public list, not an error: the server no longer keeps providers off it.

After the person confirms, the sign-in goes on as in §9.3 with that `id`.

**Clients.**

| Client | Needs |
|---|---|
| Web | The route `#/entrar/<code>`, which takes the code out of the address, posts it to `/find` and asks before going on. When `sso_find` is true, an entry "sign in with my organization" that asks for the e-mail address or its domain and sends the domain only. On the book's federation screen, the reason of the pause (`org_changed`, `org_held`), the peer's people and the resume button, on a followed book for its owner only (§22.7) |
| Apple | The same two entries (paste a link or a code, or type a domain), with the same question before the provider, and the same resume screen |
| TUI | Nothing for signing in: its device flow opens the web. Showing the reason of a pause is optional |
| Panel | `listed` and `login_domains` on the provider form; the organization's link (show, make another, remove); the `providers_public` question with its `passwords_off` warning; the warning on going back to one organization; `pause_reason` on links and `paused` in the removal answer |

---

## Review

An independent reviewer (2026-12-14) read this spec, the amendments, the vectors and the Go references against the brief, without the author's notes. It found 36 issues: 8 high, 20 medium, 8 low. All are resolved below; none needed an owner decision beyond O1–O3.

| # | Sev | Finding | Resolution |
|---|---|---|---|
| 1 | High | A server admin could read a personal book by setting the owner's password or pre-linking an identity. | §7.4: pre-links stay pending until the user confirms them; every admin credential action ends sessions and notifies the user; T4 extended; residual R8. Tests `TestAdmin_PrelinkNeedsUserConfirm`, `TestAdmin_CredentialResetNotifiesUser`. |
| 2 | High | Org admins could reach group books and folders by joining a group, with no self-add controls. | §4.3 self-join: step-up, audit `group.self_join`, notices; T5 extended; `TestGroups_AdminSelfJoinAuditedAndNotified`. |
| 3 | High | JIT on an unrestricted provider is open signup. | §9.1: JIT needs a restriction or a stepped-up `jit_unrestricted`; `422 jit_needs_restriction`; T27; `go/sso.ValidateConfig`; 3 new `linking.json` cases. |
| 4 | High | `GET /admin/v1/audit` already returns note paths and titles, contradicting §7.1. | §7.1: E1 strips paths, titles and ids from admin audit responses and exports; `TestAdmin_AuditPayloadHasNoPaths`. |
| 5 | High | `__Host-` cookie with `Path=/api/auth/sso` is invalid; `form_post` would drop the Lax cookie. | `Path=/`; `response_mode=query` pinned (§9.3, T12). |
| 6 | High | SSO-only accounts had no step-up path; panel `lps_` sessions had no step-up fields. | §13.4 fresh SSO re-authentication (`prompt=login`, `max_age=300`, `auth_time`); `admin_tokens.auth_method/step_up_at` (§17); `TestStepUp_SSOReauth`. |
| 7 | High | The five `admin` keymap rows would fail the panel runner, which ignores `change` markers. | Rows and cases removed from `spec/vectors/keymap`; the allocation stays normative in SPEC-KEYMAP §4.14 and the rows land in E3 with the runner change (§19, interpretation 11). |
| 8 | High | A hidden note's `404` looks like a deletion and turns unsent edits into a visible conflict copy; old web clients reconnect on `4410`. | `/changes` `deleted.reason` (`deleted|hidden|rekeyed`); clients read it before copying (§8.8, CRDT §5 corrected); E5 ships only after client handling (§19); residual R9. |
| 9 | Med | Existing title-id notes in a newly restricted folder kept their oracle ids. | §8.7: rule creation and widening re-key existing notes. |
| 10 | Med | Re-key mechanics undefined. | §8.7: frontmatter `id`, same epoch, tombstone `rekeyed` + `new_id`, close `4404` reason `rekeyed`. |
| 11 | Med | Rule update/delete lacked a level check. | §8.9 and SPEC.md: every write needs `write` level; hidden rule is `404`; `TestFolderACL_AdminCannotDeleteHiddenRule`. |
| 12 | Med | Parent rename/delete by an outsider was undefined. | §8.8: acts on visible notes only; `TestFolderACL_ParentRenameLeavesHiddenSubtree`. |
| 13 | Med | Conversion to personal too permissive. | §5.4: only from `standard`, no invites, rules or tokens. |
| 14 | Med | Automatic owners of group/org books inherited every restricted folder. | §8.3: owner implicit only on `standard`/`personal`; anti lock-out rule and admin manager route (§8.2); Go `FolderLevel` and `resolve.json` updated. |
| 15 | Med | Expanding wildcards in grant coverage changed behaviour and let roles reach future capabilities. | §6.1: wildcards structural and owner-only; exact entries against the effective set; invites unchanged; Go `AuthorizeGrant` and 3 new `grants.json` cases. |
| 16 | Med | Panel SSO lacked a BFF binding and trusted IdP MFA for admins. | §9.10: `__Host-lumi_admin_sso`, `allow_admin_login`, `trust_idp_mfa` ignored for admins. |
| 17 | Med | Derived sessions outlived their SSO root. | §9.8 `root_auth_method` and parent expiry cap; device approval needs recent auth (§11); T28. |
| 18 | Med | Per-IP limits meaningless behind the Tailscale sidecar. | §11.2 client-IP rule (`LUMI_TRUSTED_PROXIES`), per-user and global verify limits. |
| 19 | Med | Linking via a header on a browser navigation is impossible; MFA/confirm handoff undefined. | `POST …/link-start`; `#sso_pending` handoff to `link/confirm` or `mfa/verify` (§9.3). |
| 20 | Med | Password lockout blocked SSO; policy refusals could lock users. | §10.1, §12; Go `Resolve` and `linking.json` (locked user signs in by SSO). |
| 21 | Med | Restricted notes could cross federation between E5 and E6. | §8.5, §14.5, T23: no link carries them until E6; follower frames dropped. |
| 22 | Med | §8.5 missed revert, op replays, AI confirmations, guest grant listing. | Rows added; §6.1 guest listing. |
| 23 | Med | §2 and §5.5 disagreed on new fields without an org. | No new fields without an org (§2, §5.5). |
| 24 | Med | SSO/MFA availability without an org unclear. | §2 and §13.2: they work without an org. |
| 25 | Med | Org deletion left groups and grants dangling. | §3.1 `409 org_in_use`. |
| 26 | Med | Deleting one mapping cleared marks another mapping still justified. | §10.4; `mapping.json` case. |
| 27 | Med | Entra-only rules had no vendor field. | `config.vendor` (§9.1). |
| 28 | Med | Tenant/domain/org restrictions only checked at link time. | §9.6: checked on every login. |
| 29 | Low | Guests could hold `book.kind`. | §3.2: refused for guests. |
| 30 | Low | Reserved username list deferred to a list that does not exist. | §10.3: this list is authoritative. |
| 31 | Low | `via` identifier unclear. | Group slug (§5.5, access README). |
| 32 | Low | TUI deleting working-tree files could lose edits. | §8.8: TUI stops syncing and reports, never deletes. |
| 33 | Low | R2/R3 missed the `4410` and folders-event signals. | R2 extended. |
| 34 | Low | Retention changed silently on org creation; `access_history` retention undefined. | §3.1 explicit choice; §16.2. |
| 35 | Low | Unauthenticated `/start` writes rows unbounded. | §9.3 per-IP, global and live-state limits. |
| 36 | Low | CRDT §5 said socket cap 10; the server default is 32. | Corrected (pre-existing). |

After the fixes: `cd spec/go && gofmt -l . && go vet ./... && go test -count=1 ./...` green; vectors access 36/15/17, sso 42/28/17/13, device-flow 12/3/12.
