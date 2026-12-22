---
name: babysit-pr
description: Loop on a PR the user names until it has no high or medium review findings, every thread is resolved and CI is green, for at most 20 rounds. Each round runs pull-comments on new comments and triages CI failures, under a scope guard that refuses findings instead of growing the PR. After a merge, watches the post-merge workflows and links the Publish packages PR. Use for "babysit this PR", "loop on the code review comments", "watch CI", "keep an eye on the review".
allowed-tools: Bash(bash ${CLAUDE_SKILL_DIR}/watcher.sh *), Bash(bash ${CLAUDE_SKILL_DIR}/settled.sh *)
metadata:
  visibility: exported
---

# Babysit PR

Loop on one PR while the user is away. Invoking this skill is standing approval to fix, commit, push (`--force-with-lease` only after a rebase onto main; otherwise new commits and a plain push), reply on bot threads and resolve them, and rerun flaky checks, for this PR only.

**The goal is no high or medium findings.** The way loops have failed before is by chasing findings: each fix added a mechanism, the mechanism drew new findings, and PRs grew from a dozen files to over a hundred. Refusing a comment is a normal outcome. Growing the PR is not.

## 1. Start

1. Use the PR number the user named. If they named several, loop on each one; never let one PR's loop stand in for another's.
2. Work in that PR's worktree (`.claude/worktrees/<branch>`; create it if missing).
3. Note the PR's file count (`gh pr view <N> --json files --jq '.files|length'`) as the starting size.
4. Seed the watcher state, then run the first round on what's already there:

```bash
bash ${CLAUDE_SKILL_DIR}/watcher.sh seed <owner/repo> <N> <scratchpad>/babysit/<owner>-<repo>-<N>.seen
```

## 2. A round

1. Run `pull-comments` on the new comments, as written there (scope gate, fixes, push, resolve, human sentences).
2. Triage CI on the current head:
   - **Caused by the PR:** read the failed log (`gh run view <run-id> --log-failed`), reproduce locally, fix under pull-comments' rules.
   - **Flaky:** no tie to the diff, doesn't reproduce. Rerun once per check per head (`gh run rerun <run-id> --failed`).
   - **Broken on main too, or infra:** don't fix here. Tell the user, with the run on main that shows it.
   - **Informational or superseded:** ignore.
3. Post a short summary in chat: findings and their outcome, the sha pushed, CI state.

A fix to a CI failure counts as a round. A rerun doesn't.

## 3. Watch

Arm two `Monitor`s, each with `timeout_ms: 1800000`:

- comments: `bash ${CLAUDE_SKILL_DIR}/watcher.sh watch <owner/repo> <N> <state-file>`
- CI: `bash ${CLAUDE_SKILL_DIR}/watcher.sh ci <owner/repo> <N>`

Re-arm silently when one times out. A watcher can miss comments while it's down, so on every wake run `settled.sh` too, which recounts the unresolved threads across all pages. Keep one pair of watchers per PR, spawn no subagents for fixes, and stop every watcher when the loop ends.

## 4. Stop

After each round and each CI completion:

```bash
bash ${CLAUDE_SKILL_DIR}/settled.sh <owner/repo> <N>
```

- `settled`: every thread resolved, CI green, the review bots ran on the head. Done. Report and stop.
- `paused`: the rest is clean, but a review bot didn't review the head because of its budget. Some bots can be rerun from their check (for example a "Review anyway" button); a spend limit needs a team admin. Tell the user once and stop, rather than waiting.
- `not settled`: keep looping. An unresolved human thread is the user's to close; report it and don't wait on it.

Also stop, and report what's left, when any of these holds:

- 20 rounds have run on this PR.
- 3 rounds in a row each drew new high or medium findings on code the loop itself added. Propose a split or a set of refusals instead of round 4.
- The PR's file count has passed its starting size plus a few. Say which fixes grew it.

## 5. After merge

When a watcher reports the PR merged, stop the review watchers and run the `post-merge` skill on it. It watches the post-merge workflows, the Publish packages PR and any manual deploys, and removes the PR's worktree and local branch.

## 6. Report

End with: rounds used out of 20, commits pushed, threads resolved, findings refused (with reasons), CI reruns and the final CI state, the `settled.sh` result, and any human sentences still waiting on the user.
