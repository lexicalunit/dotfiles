#!/usr/bin/env bash
# usage: watch.sh seed|watch <owner/repo> <pr-number> <state-file> [interval-seconds]
#        watch.sh ci <owner/repo> <pr-number> [interval-seconds]
set -uo pipefail

mode=$1 repo=$2 pr=$3 state=${4:-} interval=${5:-60}
pend="$state.pending"

me=$(gh api user --jq .login) || { echo "watch error: gh is not authenticated"; exit 1; }

snapshot() {
  gh api --paginate "repos/$repo/pulls/$pr/comments?per_page=100" |
    jq -r --arg me "$me" '.[] | select(.user.login != $me) |
      "inline:\(.id)\tinline comment \(.id) by \(.user.login) at \(.path):\(.line // .original_line // "?")\(if .in_reply_to_id then " (reply to \(.in_reply_to_id))" else "" end): \(.body | gsub("\\s+"; " ") | .[0:140])"' || return 1
  gh api --paginate "repos/$repo/pulls/$pr/reviews?per_page=100" |
    jq -r --arg me "$me" '.[] | select(.user.login != $me) | select((.body // "") != "" or .state != "COMMENTED") |
      "review:\(.id)\treview \(.id) by \(.user.login), \(.state): \((.body // "") | gsub("\\s+"; " ") | .[0:140])"' || return 1
  gh api --paginate "repos/$repo/issues/$pr/comments?per_page=100" |
    jq -r --arg me "$me" '.[] | select(.user.login != $me) |
      "issue:\(.id)\tissue comment \(.id) by \(.user.login): \(.body | gsub("\\s+"; " ") | .[0:140])"' || return 1
}

flush() {
  [ -s "$pend" ] || return 0
  echo "$(wc -l < "$pend" | tr -d ' ') new on $repo#$pr:"
  cut -f2- "$pend"
  cut -f1 "$pend" >> "$state"
  : > "$pend"
}

if [ "$mode" = ci ]; then
  interval=${4:-60}
  sha="" prev="" done_for="" fails=0
  while true; do
    st=$(gh pr view "$pr" -R "$repo" --json state,headRefOid --jq '.state + " " + .headRefOid' 2>/dev/null) || st=""
    case "${st%% *}" in
      MERGED | CLOSED)
        echo "$repo#$pr is ${st%% *}, CI watch ended"
        exit 0
        ;;
    esac
    head=${st#* }
    if [ -n "$head" ] && [ "$head" != "$sha" ]; then
      [ -n "$sha" ] && echo "new head ${head:0:10} on $repo#$pr, watching its checks"
      sha=$head prev="" done_for=""
    fi

    checks=$(gh pr checks "$pr" -R "$repo" --json name,bucket,link 2>/dev/null)
    if [ -z "$checks" ]; then
      fails=$((fails + 1))
      [ "$fails" -eq 5 ] && echo "ci warning: 5 check polls in a row failed on $repo#$pr, still retrying"
      sleep "$interval"
      continue
    fi
    fails=0

    cur=$(printf '%s' "$checks" | jq -r '.[] | select(.bucket == "fail" or .bucket == "cancel") | "\(.bucket): \(.name) \(.link)"' | sort)
    comm -13 <(printf '%s\n' "$prev") <(printf '%s\n' "$cur") | sed '/^$/d'
    prev=$cur

    pending=$(printf '%s' "$checks" | jq '[.[] | select(.bucket == "pending")] | length')
    if [ "$pending" = 0 ] && [ "$done_for" != "$sha" ]; then
      total=$(printf '%s' "$checks" | jq length)
      bad=$(printf '%s' "$checks" | jq '[.[] | select(.bucket == "fail" or .bucket == "cancel")] | length')
      echo "CI done for ${sha:0:10} on $repo#$pr: $total checks, $bad failed or cancelled"
      done_for=$sha
    fi
    sleep "$interval"
  done
fi

if [ "$mode" = seed ]; then
  mkdir -p "$(dirname "$state")"
  snap=$(snapshot) || { echo "seed error: could not read comments on $repo#$pr"; exit 1; }
  printf '%s\n' "$snap" | cut -f1 | sed '/^$/d' > "$state"
  : > "$pend"
  echo "seeded $(wc -l < "$state" | tr -d ' ') existing comments on $repo#$pr"
  exit 0
fi

[ -f "$state" ] || { echo "watch error: no state file at $state, run seed first"; exit 1; }
touch "$pend"
fails=0

while true; do
  if snap=$(snapshot 2>/dev/null); then
    fails=0
    new=$(printf '%s\n' "$snap" |
      awk -F'\t' 'FILENAME == ARGV[1] { seen[$1] = 1; next } $1 != "" && !($1 in seen)' <(cat "$state" "$pend") -)
    if [ -n "$new" ]; then
      printf '%s\n' "$new" >> "$pend"
    else
      flush
    fi
  else
    fails=$((fails + 1))
    [ "$fails" -eq 5 ] && echo "watch warning: 5 GitHub polls in a row failed on $repo#$pr, still retrying"
  fi

  st=$(gh pr view "$pr" -R "$repo" --json state --jq .state 2>/dev/null) || st=""
  case "$st" in
    MERGED | CLOSED)
      flush
      echo "$repo#$pr is $st, watch ended"
      exit 0
      ;;
  esac

  sleep "$interval"
done
