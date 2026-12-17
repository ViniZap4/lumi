#!/usr/bin/env python3
"""Tests for git-guard.py: runs the hook as Claude Code does (JSON on stdin)."""
import json
import os
import subprocess
import sys

HOOK = os.path.join(os.path.dirname(os.path.abspath(__file__)), "git-guard.py")
WED_10, WED_20, SAT_10, SUN_03 = "3 10", "3 20", "6 10", "7 03"
CRED = "git -c credential.helper= -c credential.helper='!gh auth git-credential' push origin main"
DATES = "GIT_AUTHOR_DATE='2026-12-17T20:10:00-0300' GIT_COMMITTER_DATE='2026-12-17T20:10:00-0300' "

CASES = [  # (now, command, expected exit code)
    (WED_10, "git status && git diff", 0),
    (WED_10, "git log --oneline -5", 0),
    (WED_10, "git tag -l 'v0.4*'", 0),
    (WED_10, "git tag", 0),
    (WED_10, "go test ./... 2>&1 | grep -v commit", 0),
    (WED_10, "echo 'push the button'", 0),
    (WED_10, "git commit -m 'feat(web): x'", 2),
    (WED_10, "git -C site commit -qam 'chore(site): v0.4.9 downloads'", 2),
    (WED_10, DATES + "git commit -m 'feat(web): x'", 0),
    (WED_10, DATES + "git tag -a v0.5.0 -m v0.5.0", 0),
    (WED_10, CRED, 2),
    (WED_10, "git push gitea main", 2),
    (WED_10, "gh release create v0.5.0 -R ViniZap4/lumi --notes-file n.md", 2),
    (WED_10, "tea releases create --login gitea --repo lumi/lumi --tag v0.5.0", 2),
    (WED_10, DATES + "git commit -m 'fix: push handler'", 0),
    (WED_20, "git commit -m 'feat(web): x' && " + CRED, 0),
    (SAT_10, "git push gitea main", 0),
    (SUN_03, "git commit -m x", 2),
    (SUN_03, "git push origin main", 2),
    (WED_20, "git commit -m 'x\n\nCo-Authored-By: Claude <noreply@anthropic.com>'", 2),
    (SAT_10, "gh pr create --body 'Generated with [Claude Code](https://claude.com/claude-code)'", 2),
    (WED_20, "git commit -m 'docs: mention co-authored-by policy'", 2),
    # Text that only mentions git: heredoc bodies, echo arguments, JSON payloads.
    (WED_10, "echo '{\"tool_input\":{\"command\":\"git commit -m x\"}}' | python3 hook.py", 0),
    (WED_10, "cat > SKILL.md <<'EOF'\nThen git commit and git push to both remotes.\nEOF\nwc -l SKILL.md", 0),
    (WED_10, "git log --grep='git push'", 0),
    (WED_10, "cat > n.md <<EOF\ntext\nEOF\ngit push gitea main", 2),
    (WED_10, "git -c credential.helper= -c credential.helper=\"!gh auth git-credential\" push origin main", 2),
    (WED_20, "cat > m.txt <<'EOF'\nCo-Authored-By: x\nEOF\ngit commit -F m.txt", 2),
]


def run(now: str, cmd: str) -> int:
    payload = json.dumps({"hook_event_name": "PreToolUse", "tool_name": "Bash", "tool_input": {"command": cmd}})
    env = dict(os.environ, LUMI_GUARD_NOW=now)
    return subprocess.run([sys.executable, HOOK], input=payload, text=True, env=env, capture_output=True).returncode


def main() -> int:
    bad = 0
    for now, cmd, want in CASES:
        got = run(now, cmd)
        if got != want:
            bad += 1
            print(f"FAIL now={now} want={want} got={got}: {cmd!r}")
    garbage = subprocess.run([sys.executable, HOOK], input="not json", text=True, capture_output=True).returncode
    if garbage != 0:
        bad += 1
        print("FAIL: malformed stdin must exit 0")
    print(f"{len(CASES) + 1 - bad}/{len(CASES) + 1} passed")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
