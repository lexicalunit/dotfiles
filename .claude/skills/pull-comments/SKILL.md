---
name: pull-comments
description: One pass over a PR's review feedback. Pull every comment and thread (paginated), resolve outdated threads, refuse findings that would widen the PR's scope, verify and fix the real high and medium ones with the smallest change, resolve what's handled, and hand the user a sentence for each human comment. Use for "check the PR comments", "address the review feedback", "what did the reviewers say", "fix the code review comments".
metadata:
  visibility: exported
---

# Pull Comments

One pass over a PR's feedback, done without asking. The scope of the PR is the constraint that matters most: a review comment never gets to grow the PR.

Rules for the whole skill:

- Act on a clear call without asking. Ask the user only when the options really differ in scope or risk and there's no clear preference.
- Never post on, or resolve, a human's comment. The user answers humans themselves.
- Never request reviewers, approve, or submit a review.

## 1. Pull everything, paginated

Work on the PR number the user named, in its worktree (`.claude/worktrees/<branch>`; create it if missing). Never substitute another PR.

Read all three REST surfaces and the threads. Every call paginates: PRs here pass 100 threads, and an unpaginated read has reported "clean" when it wasn't.

```bash
gh api --paginate "repos/{owner}/{repo}/pulls/{N}/comments?per_page=100"   # inline
gh api --paginate "repos/{owner}/{repo}/pulls/{N}/reviews?per_page=100"    # review bodies
gh api --paginate "repos/{owner}/{repo}/issues/{N}/comments?per_page=100"  # issue comments
gh api graphql --paginate -f query='query($endCursor:String){ repository(owner:"OWNER",name:"REPO"){ pullRequest(number:N){
  reviewThreads(first:100, after:$endCursor){ pageInfo{hasNextPage endCursor}
    nodes{ id isResolved isOutdated path line comments(first:1){ nodes{ databaseId author{login} body } } } } } } }'
```

Report the unresolved count after pagination. Review bodies can hold findings with no thread (for example a summary listing "open issues"), so read them too.

When the args name specific comment IDs (babysit-pr passes each new batch this way), work only those, but read each one's whole thread.

## 2. Resolve outdated threads

An unresolved outdated thread is about code that has since changed. Check in one look that the current code doesn't still have the problem. If it doesn't, resolve the thread with no reply. If it does, treat it as live.

## 3. Sort the live findings

- **High:** 🔴, "Risk: High", or for Copilot (which has no scale) a defect that breaks the PR's own goal on a real path.
- **Medium:** 🟡, or a real defect on a path users reach.
- **Low or informational:** nits, recap links, changeset notices, budget notices, summaries of the inline findings.

The goal is no high or medium findings. Low ones are fixed only if trivial; otherwise resolve them.

## 4. Scope gate, before anything else

Refuse a finding if the fix would do any of these:

- add a new mechanism: a fence, marker check, lease, lock, index or sweep
- touch files outside the PR's current set, or more than a handful of files
- change behavior other routes or clients rely on, such as a response shape
- need a schema change, migration or infra change

A refusal is a one- or two-sentence reply naming what the fix would take and that it's outside this PR, then resolve the thread. If the gap matters, it belongs in the design doc's remaining work, not in the PR. Don't write "out of scope" alone: say what it would touch.

## 5. Verify

A bot reviews a diff without the codebase or the PR's intent. Treat each claim as a hypothesis.

- Read the code in the working tree. A comment's `diff_hunk` can be stale.
- Trace a real path to the failure, or write a test that fails on the current code. If you can't show it, it's a false positive.
- Judge the defect and the suggested remedy separately. Bots are often right about the problem and wrong about the fix.
- A finding that asks to restore what the PR deliberately removed is a false positive.

## 6. Fix

The smallest change that removes the defect, in code the PR already touches, plus the test that covers it. No refactors, no extras the bot hinted at, and no comment explaining the fix. If a fix changes something the PR description or a tech spec states, update that text in the same commit.

## 7. Push

1. Add each fix as a new commit on top. Don't amend, squash or rebuild commits already pushed: the user reviews a PR's change history. Rebase onto the latest `origin/main` (a stacked PR onto its parent) only when the branch is behind it.
2. Run the repo's format and lint scripts (from its `package.json`, `AGENTS.md` or `CLAUDE.md`, through its tool version manager if it uses one). Revert anything the formatter changed outside the files this PR touches.
3. Run tsc and the tests for the files touched.
4. Commit only your own files, by path, ending with the session's attribution lines.
5. Push. Pushing is the default; don't ask. Use a plain `git push`, and `--force-with-lease` only when a rebase rewrote the branch.
6. Update the PR body to describe the branch as it now stands. Delete caveats the push resolved, keep the design-doc links, and add no out-of-scope section.

## 8. Close the threads

Only after the push lands.

- **Bot, fixed:** resolve, no reply.
- **Bot, false positive or refused:** one-sentence reply with the evidence, then resolve.
- **Human:** don't reply or resolve. Fix it if the fix passes the scope gate. Then give the user one short sentence they can append to the comment, in a plain fenced code block: what changed and the sha, or why the code stays. If the comment's premise is wrong, say so plainly, with the line that shows it.

Reply with `gh api -X POST "repos/{owner}/{repo}/pulls/{N}/comments/{id}/replies" -f body=...` and resolve with the `resolveReviewThread` mutation. Write replies per `~/.claude/writing-style.md`: no "Good catch", disagree outright.

## 9. Report

A short list: what was fixed (with the sha), what was refused and why, how many outdated threads were resolved, the unresolved count after pagination, and each human sentence in its own code block.
