---
name: agent-brief
description: Write the brief for a round of parallel lumi specialist agents (PO orchestration) - one scratch round brief with the hard rules and shared recipes, plus a short per-agent task brief. Use before spawning server/web/tui/apple/spec/writer agents.
argument-hint: "<round goal> [repos: server web tui apple spec site]"
---

# Agent brief for: $ARGUMENTS

The coordinator acts as PO: it splits work by repo, writes tight briefs, runs independent agents in one message, spot-checks their critical claims and commits after review. Use the project subagents (`server`, `web`, `tui`, `apple`, `spec`, `writer`, `reviewer-security`): they already carry the hard rules, so the per-agent brief only needs the task. For a `general-purpose` agent, paste the round brief's hard rules in full.

## 1. Round brief (one file, `$S/ROUND-BRIEF.md` in the session scratchpad)

Write it once per round and point every agent at it. Template:

```markdown
# Round brief, <weekday> <YYYY-MM-DD> (lumi)

Repo: /Users/vinizap/Projects/personal/lumi (umbrella + submodules). Read CLAUDE.md first.

## Hard rules
- NO git writes: no commit, stash, checkout, reset or branch. `git diff` and `git status` are fine. The coordinator commits after 19:00.
- One agent per repo, working in the main checkout. Don't edit another agent's repo.
- Never launch GUI apps (no `open`, osascript, simulators). Mac checks use `swift test` and offscreen renders only.
- Disk is limited. Delete `.build`, `.swiftpm`, DerivedData, generated `Lumi.xcodeproj`, `dist` and temp dirs when done.
- lumi is an independent product. Never name a customer or outside organisation in code, specs, comments or tests.
- No Co-Authored-By or any Claude attribution anywhere.
- Pillars, in order: Security/LGPD, performance, DX, scale, UX, UI, QA. Security-critical code needs named tests.
- Copy is pt-BR and English with parity. Server error codes are never translated.
- UI work: keyboard-only audit (visible cursor on load, no focus loss, `f` hints cover every clickable, `?` lists keys, the legend shows keys); pane views over modals; motion never blocks input.
- Deadline: report by <HH:MM> with what is done, what is not, and the exact test commands you ran.

## Server tests
Use the `server-tests` skill (colima Postgres `lumi-ent-pg` on :55432, one database per agent: <names>).

## Specs and decisions
- <normative spec sections this round implements>
- <owner decisions adopted, e.g. "recommended defaults D1–D3">
```

Adjust the git line when the owner asked agents to commit (then: conventional commits with module scope, push to both remotes, only in the allowed hours, no trailers).

## 2. Per-agent brief (in the Agent call)

Keep it under ~25 lines:
- **Read first:** `$S/ROUND-BRIEF.md`, then the spec sections (file + §).
- **Goal:** one sentence; the LUMI issue keys it closes.
- **Scope:** the repo and the paths it may change; what is explicitly out of scope (and which other agent owns it).
- **Already known / ruled out:** facts the coordinator verified, so the agent doesn't redo them.
- **Done means:** tests named and green (exact commands), vectors gating (`changes_for` drops via the `keymap-gate` skill if keys changed), pt-BR/en catalogs updated, cleanup done.
- **Report:** files changed, test commands and results, open questions (max 2–3 hard-to-reverse decisions; adopt the spec's recommended defaults for the rest).

## 3. During the round

- Run a disk check during big batches (`df -h ~`, alert under 8 GB).
- Afterwards: one `writer` (Sonnet) agent updates `docs/BACKLOG.md` and the project book (`project-book` skill); the coordinator commits only after reviewing every diff.
