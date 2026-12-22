#!/usr/bin/env bash
# usage: settled.sh <owner/repo> <pr-number>
# Prints one line:
#   settled                   every thread resolved, CI green, the review bots ran on the head
#   paused\t<reason>          all of that, but a review bot is paused on a budget and didn't review the head
#   not settled\t<reason>     something is still open
set -uo pipefail

repo=$1 pr=$2
owner=${repo%%/*} name=${repo##*/}

# Checks that are a bot reviewing the PR rather than CI.
BOT_REVIEW_CHECKS='review agent|copilot|bugbot|cursor|coderabbit|code review'

head=$(gh pr view "$pr" -R "$repo" --json headRefOid --jq .headRefOid 2>/dev/null) ||
  { echo "not settled	could not read the PR"; exit 1; }

checks=$(gh pr checks "$pr" -R "$repo" --json name,bucket,workflow 2>/dev/null)
if [ -z "$checks" ] || [ "$checks" = "[]" ]; then
  echo "not settled	no checks reported on the head yet"; exit 0
fi
bots=$(jq -r --arg re "$BOT_REVIEW_CHECKS" \
  '[.[] | select(.bucket == "pending") | select((.name + " " + .workflow) | test($re; "i")) | .name] | join(", ")' <<<"$checks")
if [ -n "$bots" ]; then
  echo "not settled	bot review still running: $bots"; exit 0
fi

# Copilot runs as a requested reviewer, not a check, until its review lands.
bot_requests=$(gh api graphql -f query="query { repository(owner:\"$owner\", name:\"$name\") { pullRequest(number:$pr) {
  reviewRequests(first: 20) { nodes { requestedReviewer { __typename ... on Bot { login } } } } } } }" \
  --jq '[.data.repository.pullRequest.reviewRequests.nodes[].requestedReviewer | select(.__typename == "Bot") | .login] | join(", ")') ||
  { echo "not settled	could not read review requests"; exit 1; }
if [ -n "$bot_requests" ]; then
  echo "not settled	bot review still running: $bot_requests"; exit 0
fi

pending=$(jq -r '[.[] | select(.bucket == "pending") | .name] | join(", ")' <<<"$checks")
if [ -n "$pending" ]; then
  echo "not settled	checks still running: $pending"; exit 0
fi
failed=$(jq -r '[.[] | select(.bucket == "fail" or .bucket == "cancel") | .name] | join(", ")' <<<"$checks")
if [ -n "$failed" ]; then
  echo "not settled	checks not green: $failed"; exit 0
fi

# Every handled thread gets resolved, so any unresolved thread is still open. Paginated: PRs pass 100 threads.
open=$(gh api graphql --paginate -f query="query(\$endCursor: String) { repository(owner:\"$owner\", name:\"$name\") { pullRequest(number:$pr) {
  reviewThreads(first: 100, after: \$endCursor) { pageInfo { hasNextPage endCursor }
    nodes { isResolved comments(first: 1) { nodes { url } } } } } } }" \
  --jq '.data.repository.pullRequest.reviewThreads.nodes[] | select(.isResolved | not) | .comments.nodes[0].url') ||
  { echo "not settled	could not read review threads"; exit 1; }
if [ -n "$open" ]; then
  echo "not settled	$(wc -l <<<"$open" | tr -d ' ') unresolved review thread(s), first: $(head -1 <<<"$open")"; exit 0
fi

paused=()
limited=$(gh api "repos/$repo/commits/$head/check-runs" --paginate \
  --jq '.check_runs[] | select(.name | test("'"$BOT_REVIEW_CHECKS"'"; "i")) | select((.output.title // "") | test("cost limit|spend limit|budget"; "i")) | .name' 2>/dev/null)
[ -n "$limited" ] && paused+=("$(paste -sd, - <<<"$limited") skipped the review on a cost limit; it may offer a rerun on its check")
bugbot=$(gh api "repos/$repo/issues/$pr/comments" --paginate \
  --jq '[.[] | select(.user.login == "cursor[bot]") | .body] | last // ""' 2>/dev/null)
grep -qi "spend limit" <<<"$bugbot" && paused+=("Bugbot is paused on its spend limit")
if [ ${#paused[@]} -gt 0 ]; then
  reason=$(printf '%s; ' "${paused[@]}")
  printf 'paused\t%s\n' "${reason%; }"; exit 0
fi

echo "settled"
