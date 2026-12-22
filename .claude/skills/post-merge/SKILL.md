---
name: post-merge
description: After the user merges a PR, work out from the current workflow files which workflows the merge should trigger, watch them to the end, explain any failure and rerun it once if it's transient, say when the release PR will appear, and say what needs a manual deploy, when and how. Use for "I merged X", "X is merged, watch the workflows", "post-merge", "watch the deploy".
allowed-tools: Bash(python3 ${CLAUDE_SKILL_DIR}/expected.py *)
---

# Post-merge

Watch everything a merged PR sets off, and tell the user what's left for them to do. Invoking this skill is standing approval to rerun failed workflow runs for this merge, once per run. It is not approval to dispatch a deploy, apply Terraform, or merge the release PR: those are the user's.

## 1. Work out what should run

Workflow config changes over time, so read it fresh on every merge instead of relying on what you remember:

1. Get the merge commit and the changed files: `gh pr view <N> --json mergeCommit,mergedAt,files,baseRefName`.
2. `git fetch` the repo, then run `python3 ${CLAUDE_SKILL_DIR}/expected.py <repo-dir> <merge-sha> <base-branch>`. It reads `.github/workflows/` as of the merge commit and prints:
   - `push`: workflows whose `on.push` branch and `paths` filters match the merge.
   - `chained`: workflows that run after one of those through `workflow_run` (for example, an apply after a plan, or a binaries build after a package release). They start only when the upstream run finishes, so they show up late.
   - `manual` and `manual?`: dispatch-only workflows that reference a changed path, or build a Dockerfile without naming one. For each `manual?`, read the Dockerfile to see whether it ships the changed code; a root `Dockerfile` that copies the whole repo may ship any change.
   - `unparsed`: a workflow file the script couldn't read. Read it yourself.
3. Compare with what actually started: `gh run list --repo <owner/repo> --commit <merge-sha> --json databaseId,name,event,status,conclusion`. A `push` workflow that never started is worth a look (a `paths` glob the script reads differently, or a disabled workflow); say so rather than guess.

## 2. Watch

Arm one `Monitor` (`timeout_ms: 1800000`) that polls `gh run list --commit <merge-sha>` every 30s, prints each run as it completes, and exits once every run is complete and the expected `chained` runs have appeared and finished. Re-arm silently on timeout. Report each completion in a line or two as it lands, not just at the end.

Things that look like failures but aren't:

- **Cancelled by concurrency.** Many workflows use `cancel-in-progress`, so a later push to the branch cancels this merge's run. Check that a newer run of the same workflow started (`gh run list --workflow <name> --limit 3`) and that its commit contains this merge (`git merge-base --is-ancestor <merge-sha> <newer-sha>`). If so, report it as superseded and watch the newer run instead.
- **Run names lie.** A run named `<user> is deploying to prod` can be several different workflows. Name the workflow file, not the run title.

## 3. Failures

For each failed run:

1. Read the failed log: `gh run view <run-id> --log-failed`, and find the first real error.
2. Classify it:
   - **Transient:** registry or network timeouts, `socket hang up`, GCP credential or token fetch errors, a runner lost or out of disk, rate limits, a flaky test that has nothing to do with the diff. Rerun the failed jobs once: `gh run rerun <run-id> --failed`. If it fails again the same way, stop and report.
   - **Caused by the merge:** tie it to a changed file. Report the cause and the fix; don't push a fix to main without the user's say-so.
   - **Broken on main already:** the same workflow failed the same way on an earlier main commit (`gh run list --workflow <name> --branch main --limit 5`). Report it with that earlier run's link; it isn't this merge's problem.
3. Tell the user: which workflow, the error in a sentence, the class, and what you did.

## 4. release PR

Find the release workflow by searching for `changesets/action` in the workflows, and read its `title` (the release PR's title) and triggers. If there's none, skip this section.

- If the merged PR added a `.changeset/*.md` (other than `README.md` or `config.json`), that release run opens or updates the release PR (head `changeset-release/<base-branch>`) when it finishes. If the run was cancelled by a newer push, the newer run does it. Tell the user to expect it at the end of that run, then link it once it exists: `gh pr list --head changeset-release/main --state open`.
- If the merged PR was the release PR itself, the release run publishes the packages, and then any `chained` workflows run. Report the published versions from the release run's log.
- If there's no changeset, say no release PR is expected.

## 5. Manual deploys

For each `manual` or `manual?` workflow that ships the changed code:

1. Check whether a later deploy already shipped it. Find the latest successful run of that workflow (`gh run list --workflow <file> --status success --limit 1 --json headSha,createdAt`) and test `git merge-base --is-ancestor <merge-sha> <deployed-sha>`.
2. If it hasn't shipped, tell the user:
   - **What:** the workflow and why the merge needs it.
   - **When:** once the merge's own post-merge runs are green, since a dispatch deploys the tip of main, which includes this merge and everyone else's merged work since the last deploy. Name any other undeployed merges you notice in `git log <deployed-sha>..origin/main --oneline -- <path>` if they look risky.
   - **How:** the exact command, with inputs read from the workflow's `workflow_dispatch.inputs`. For example: `gh workflow run <file> -f <input>=<value>`, with every required input. If the work has a tracker or rollout doc, put the deploy step there too.
3. Don't dispatch it yourself unless the user asks. If they run it, watch that run the same way, then confirm the merge is live: the deployed run's `headSha` contains the merge commit.

## 5a. Recommend post-deploy

Once the merge's code is running in production (an automatic deploy finished, or the user's manual one did), recommend running the `post-deploy` skill when the change can fail at runtime: a service, worker, cron, queue consumer, API route, migration, infra change or anything behind a flag. Skip the recommendation for docs, tests, CI config and internal dashboards with nothing behind them. Say in one line what post-deploy would watch for this merge, for example "post-deploy would check the new endpoint's error logs and its outcome counter".

## 6. Other checks

- **Terraform:** if Terraform Apply ran, read its log for the resources it changed and report anything destroyed or replaced.
- **Linked issues:** if the PR body closes a Jira ticket or GitHub issue, confirm it closed.
- **Local cleanup:** remove the PR's worktree and local branch after checking for uncommitted or unpushed work.
- **Trackers:** if the work has a tracker or rollout doc the user keeps, update it with the merge and anything still pending (deploys, follow-ups).

## 7. Report

End with one short list: each workflow and its result (passed, failed and why, rerun, superseded), the release PR (link, expected, or not expected), manual deploys still needed with their command, whether to run `post-deploy` and on what, and anything waiting on the user.
