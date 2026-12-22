#!/usr/bin/env python3
"""List the workflows a merge commit should trigger, read from the workflow
files as they are at that commit.

Usage: python3 expected.py <repo-dir> <merge-sha> [default-branch]

Prints three sections:
  push      workflows whose `on.push` matches the branch and changed paths
  chained   workflows triggered by `workflow_run` on one of those
  manual    dispatch-only workflows that reference a changed path, so the
            change may need a manual deploy
  manual?   dispatch-only workflows that build a Dockerfile without naming a
            package path; read the Dockerfile to see whether it ships the change
"""

import re
import subprocess
import sys

import yaml


def git(repo, *args):
    return subprocess.run(
        ["git", "-C", repo, *args], check=True, capture_output=True, text=True
    ).stdout


def glob_re(pattern):
    out, i = "", 0
    while i < len(pattern):
        c = pattern[i]
        if pattern.startswith("**/", i):
            out += "(?:.*/)?"
            i += 3
            continue
        if pattern.startswith("**", i):
            out += ".*"
            i += 2
            continue
        if c == "*":
            out += "[^/]*"
        elif c == "?":
            out += "[^/]"
        else:
            out += re.escape(c)
        i += 1
    return re.compile(out + r"\Z")


def filter_match(patterns, value):
    """GitHub filter semantics: later patterns win, `!` negates."""
    matched = False
    for p in patterns:
        neg = p.startswith("!")
        if glob_re(p[1:] if neg else p).match(value):
            matched = not neg
    return matched


def push_matches(push, branch, files):
    if push is None:
        return True
    if not isinstance(push, dict):
        return True
    if "branches" in push and not filter_match(push["branches"], branch):
        return False
    if "branches-ignore" in push and filter_match(push["branches-ignore"], branch):
        return False
    if "paths" in push and not any(filter_match(push["paths"], f) for f in files):
        return False
    if "paths-ignore" in push and all(
        filter_match(push["paths-ignore"], f) for f in files
    ):
        return False
    return True


def triggers(doc):
    # PyYAML reads the bare key `on` as True.
    on = doc.get("on", doc.get(True))
    if isinstance(on, str):
        return {on: None}
    if isinstance(on, list):
        return {k: None for k in on}
    return on or {}


def main():
    repo, sha = sys.argv[1], sys.argv[2]
    branch = sys.argv[3] if len(sys.argv) > 3 else "main"
    files = git(repo, "diff", "--name-only", f"{sha}^1", sha).split()
    names = [
        p
        for p in git(repo, "ls-tree", "--name-only", sha, ".github/workflows/").split()
        if p.endswith((".yml", ".yaml"))
    ]
    workflows = {}
    for path in names:
        text = git(repo, "show", f"{sha}:{path}")
        try:
            doc = yaml.safe_load(text) or {}
        except yaml.YAMLError as e:
            print(f"unparsed\t{path}\t{e}".replace("\n", " "))
            continue
        workflows[path] = (doc.get("name", path), triggers(doc), text)

    pushed = []
    for path, (name, on, _) in workflows.items():
        if "push" in on and push_matches(on["push"], branch, files):
            pushed.append(name)
            print(f"push\t{name}\t{path}")

    seen = set(pushed)
    frontier = list(pushed)
    while frontier:
        upstream = frontier.pop()
        for path, (name, on, _) in workflows.items():
            run = on.get("workflow_run") if isinstance(on, dict) else None
            if isinstance(run, dict) and upstream in (run.get("workflows") or []):
                if name not in seen:
                    seen.add(name)
                    frontier.append(name)
                    print(f"chained\t{name}\t{path}\t(after {upstream})")

    for path, (name, on, text) in workflows.items():
        if set(on) - {"workflow_dispatch"} or "workflow_dispatch" not in on:
            continue
        refs = {
            r.strip("./")
            for r in re.findall(r"[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)+/?", text)
        }
        hits = sorted(
            r for r in refs if r and any(f == r or f.startswith(r + "/") for f in files)
        )
        dockerfiles = sorted(set(re.findall(r"(?<![\w-])(?:file|dockerfile):\s*([^\s]+)", text, re.I)))
        if hits:
            print(f"manual\t{name}\t{path}\treferences {', '.join(hits)}")
        elif dockerfiles:
            print(f"manual?\t{name}\t{path}\tbuilds {', '.join(dockerfiles)}; read it to see what it ships")

    tops = sorted({f.split("/")[0] if "/" not in f.split("/", 1)[-1] else "/".join(f.split("/")[:2]) for f in files})
    print(f"changed\t{len(files)} files\t{', '.join(tops)}")


if __name__ == "__main__":
    main()
