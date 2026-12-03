# -*- coding: utf-8 -*-
"""Smoke check of the agent routes (T036, T108): an agent that follows AGENTS.md or the
OpenCode skill reaches the card, `context-file`, a patch tool and `check-fixture`
without a full-file read, and the one compiler entry point answers a real query.

Usage:  python scripts/check_agent_routes.py

Checks, each naming the file and the missing item on failure:
  * AGENTS.md routes to the card, context-file, patch/plan-*, check-fixture and the
    digests, and points at the skill.
  * .opencode/skills/neper/SKILL.md has `name`/`description` frontmatter and routes
    to the same five things.
  * Every repository path either names exists; every compiler command the skill
    names is a command the card lists as verified.
  * `scripts/neper` (or `scripts/neper.ps1` on Windows) answers a `context-file`
    query, so the command line the card and the skill show runs as written.
"""
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
REQUIRED = ["llm-neper-card.md", "context-file", "check-fixture", "digest"]
PATCH_ANY = ["patch.exe", "tools/patch", "plan-"]


def read(rel):
    return (ROOT / rel).read_text(encoding="utf-8")


def query_through_entry_point():
    """Run the context-file line the card shows through the one entry point (T108)."""
    args = ["context-file", "lib/e/crypto/hash.e", "--symbol", "e.crypto.hash.sha256"]
    if os.name == "nt":
        shell = shutil.which("pwsh") or shutil.which("powershell")
        if not shell:
            return "no PowerShell to run scripts/neper.ps1"
        command = [shell, "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
                   str(ROOT / "scripts" / "neper.ps1")] + args
    else:
        command = ["bash", str(ROOT / "scripts" / "neper")] + args
    try:
        result = subprocess.run(command, cwd=str(ROOT), capture_output=True, text=True, timeout=600)
    except (OSError, subprocess.TimeoutExpired) as problem:
        return "scripts/neper did not answer: %s" % problem
    if result.returncode != 0:
        return "scripts/neper exited %d: %s" % (result.returncode, (result.stderr or result.stdout).strip()[:300])
    if '"record":"subject"' not in result.stdout or "e.crypto.hash.sha256" not in result.stdout:
        return "scripts/neper context-file answered without the expected subject"
    return None


def main():
    problems = []

    def need(where, text, items):
        for item in items:
            if item not in text:
                problems.append("%s does not route to %s" % (where, item))

    agents = read("AGENTS.md")
    need("AGENTS.md", agents, REQUIRED)
    if not any(p in agents for p in PATCH_ANY):
        problems.append("AGENTS.md does not route to a patch tool")
    need("AGENTS.md", agents, [".opencode/skills/neper/SKILL.md"])

    skill_path = ROOT / ".opencode" / "skills" / "neper" / "SKILL.md"
    if not skill_path.exists():
        problems.append(".opencode/skills/neper/SKILL.md is missing")
    else:
        skill = skill_path.read_text(encoding="utf-8")
        front = re.match(r"^---\n(.*?)\n---\n", skill, re.S)
        if not front or not re.search(r"^name:\s*neper\s*$", front.group(1), re.M) or "description:" not in front.group(1):
            problems.append("the skill lacks `name: neper` and `description:` frontmatter")
        need("the skill", skill, REQUIRED)
        if not any(p in skill for p in PATCH_ANY):
            problems.append("the skill does not route to a patch tool")
        card = read("docs/llm-neper-card.md")
        verified = set(re.findall(r"^\| `([a-z-]+)` \| verified \|$", card, re.M))
        for command in set(re.findall(r"`((?:context|uses|explain|check)-file|plan-[a-z-]+-file|apply-plan)`", skill)):
            if command not in verified:
                problems.append("the skill names `%s`, which the card does not list as verified" % command)
        for path in set(re.findall(r"`((?:docs|scripts|tools)/[A-Za-z0-9_./-]+)`", skill + agents)):
            if "<" in path or "*" in path:
                continue
            if not (ROOT / path).exists():
                problems.append("a route names %s, which does not exist" % path)

    entry = query_through_entry_point()
    if entry:
        problems.append(entry)

    if problems:
        for p in problems:
            print("check_agent_routes: " + p, file=sys.stderr)
        return 1
    print("agent routes ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
