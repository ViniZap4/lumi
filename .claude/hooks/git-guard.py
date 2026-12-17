#!/usr/bin/env python3
"""PreToolUse hook for Bash: enforces two owner rules on git and release commands.

1. No Co-Authored-By trailer and no "Generated with Claude Code" line in a
   commit, tag, PR or release, ever.
2. Nothing that writes or publishes history between Mon-Fri 08:00-19:00 or
   01:00-07:00 on any day (America/Sao_Paulo). A commit, merge, rebase or tag
   passes inside a window only when the same command sets both
   GIT_AUTHOR_DATE and GIT_COMMITTER_DATE; pushes, PRs and releases always
   wait, because the CI run and the release page would show the time.

Exit 2 blocks the call and shows stderr to Claude; exit 0 lets the normal
permission flow decide. LUMI_GUARD_NOW="<isoweekday> <hour>" fakes the clock.
Tests: python3 .claude/hooks/test_git_guard.py
"""
from __future__ import annotations

import json
import os
import re
import sys
from datetime import datetime
from zoneinfo import ZoneInfo

# git, then global options (-C dir, -c key=value, --flag[=v]), then the subcommand.
GIT = r"\bgit(?:\s+(?:-[Cc]\s+(?:'[^']*'|\"[^\"]*\"|\S*?(?:'[^']*'|\"[^\"]*\")?\S*)|--?[A-Za-z][\w-]*(?:=\S+)?))*\s+"
WRITE = re.compile(GIT + r"(commit|merge|rebase|cherry-pick|revert|am|tag|push)\b")
PUBLISH = re.compile(GIT + r"push\b|\bgh\s+(?:release|pr)\s+create\b|\btea\s+releases?\s+create\b")
TAG_READ = re.compile(GIT + r"tag(?:\s+(?:-l|--list|-n\d*|--contains|--points-at|--sort\S*)\b|\s*$|\s*[;&|)])")
ATTRIBUTION = re.compile(r"co-authored-by|generated with \[?claude", re.I)
HEREDOC = re.compile(r"<<-?\s*(['\"]?)(\w+)\1[^\n]*\n.*?\n\s*\2\s*(?=\n|$)", re.S)
QUOTED = re.compile(r"'[^']*'|\"(?:[^\"\\]|\\.)*\"")


def code_only(cmd: str) -> str:
    """Drops heredoc bodies and quoted strings, so text that merely mentions
    git (a file written with cat <<EOF, an echo, a JSON payload) is not taken
    for a git command. The attribution check still reads the full command."""
    return QUOTED.sub("''", HEREDOC.sub("", cmd))


def window(now: str) -> str | None:
    dow, hour = (int(x) for x in now.split())
    if 1 <= hour < 7:
        return "01:00-07:00 (any day)"
    if dow <= 5 and 8 <= hour < 19:
        return "Mon-Fri 08:00-19:00"
    return None


def check(cmd: str, now: str) -> str | None:
    """Returns the block reason, or None to let the command through."""
    code = code_only(cmd)
    writes = [m.group(1) for m in WRITE.finditer(code)]
    publishes = bool(PUBLISH.search(code))
    if not writes and not publishes:
        return None
    if writes and set(writes) == {"tag"} and not publishes and TAG_READ.search(code):
        return None
    if ATTRIBUTION.search(cmd):
        return ("Blocked: lumi commits, tags, PRs and releases carry no Co-Authored-By "
                "or Claude attribution (owner rule). Remove it and retry.")
    w = window(now)
    if w is None:
        return None
    if publishes:
        return (f"Blocked: no push, PR or release during {w} (America/Sao_Paulo): the CI run "
                "and the release would show the time. Allowed: Mon-Fri 19:00-01:00, "
                "weekends 07:00-01:00. Leave it for the coordinator.")
    if "GIT_AUTHOR_DATE=" in cmd and "GIT_COMMITTER_DATE=" in cmd:
        return None
    return (f"Blocked: no git commit/tag during {w} (America/Sao_Paulo). Leave the work "
            "uncommitted for the coordinator, or set GIT_AUTHOR_DATE and GIT_COMMITTER_DATE "
            "to an allowed time in the same command (parent <= child; submodule commits "
            "before the umbrella bump).")


def main() -> int:
    try:
        cmd = json.load(sys.stdin).get("tool_input", {}).get("command") or ""
    except (ValueError, AttributeError):
        return 0
    now = os.environ.get("LUMI_GUARD_NOW") or datetime.now(ZoneInfo("America/Sao_Paulo")).strftime("%u %H")
    reason = check(cmd, now)
    if reason:
        print(reason, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
