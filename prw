#!/usr/bin/env bash
# prw: GitHub pull request notifications in the terminal (uses the gh CLI login).
#
# Usage:
#   prw                 list unread PR notifications (same as `prw list`)
#   prw status          open PRs waiting for your review + your open PRs and their review state
#   prw watch [SEC]     poll every SEC seconds (default 60), desktop notification on new activity
#   prw read            mark all PR notifications as read
#   prw -h              help
#
# Needs: gh (logged in, `gh auth login`), jq. Works on Linux and macOS (bash 3.2+).
# Notifications: terminal-notifier / notify-send / osascript / Ghostty (OSC 777).
set -uo pipefail

STATE_DIR=${XDG_STATE_HOME:-$HOME/.local/state}/prw
SEEN=$STATE_DIR/seen

die() { echo "prw: $*" >&2; exit 1; }
command -v gh >/dev/null || die "gh not found"
command -v jq >/dev/null || die "jq not found"

# Unread PR notifications as JSON lines: id, updated, reason, repo, number, title, url, latest
pr_notifications() {
  gh api 'notifications?per_page=50' --jq '
    .[] | select(.subject.type == "PullRequest") | {
      id, updated: .updated_at, reason,
      repo: .repository.full_name,
      number: (.subject.url | split("/") | last),
      title: .subject.title,
      url: (.repository.html_url + "/pull/" + (.subject.url | split("/") | last)),
      latest: .subject.latest_comment_url
    } | @json'
}

reason_label() {
  case $1 in
    review_requested) echo "review requested" ;;
    author)           echo "your PR" ;;
    comment)          echo "comment" ;;
    mention|team_mention) echo "mentioned" ;;
    state_change)     echo "state changed" ;;
    ci_activity)      echo "CI" ;;
    assign)           echo "assigned" ;;
    *)                echo "$1" ;;
  esac
}

# "who: what" for the latest comment/review on a notification (empty if unknown)
latest_detail() {
  [[ -n $1 && $1 != null ]] || return 0
  gh api "$1" --jq '
    (.user.login // "?") + ": " +
    (if .state then (.state | ascii_downcase | gsub("_"; " ")) + " " else "" end) +
    ((.body // "") | gsub("\\s+"; " ") | .[0:120])' 2>/dev/null
}

cmd_list() {
  local rows
  rows=$(pr_notifications) || die "GitHub request failed"
  if [[ -z $rows ]]; then echo "No unread PR notifications."; return; fi
  while IFS= read -r r; do
    printf '\033[1m%-16s\033[0m %s#%s  %s\n   %s\n' \
      "$(reason_label "$(jq -r .reason <<<"$r")")" \
      "$(jq -r .repo <<<"$r")" "$(jq -r .number <<<"$r")" \
      "$(jq -r .title <<<"$r")" "$(jq -r .url <<<"$r")"
  done <<<"$rows"
}

cmd_status() {
  local q='
    query($review: String!, $mine: String!) {
      review: search(query: $review, type: ISSUE, first: 30) { nodes { ...pr } }
      mine:   search(query: $mine,   type: ISSUE, first: 30) { nodes { ...pr } }
    }
    fragment pr on PullRequest {
      number title url isDraft reviewDecision
      repository { nameWithOwner }
    }'
  gh api graphql -f query="$q" \
    -f review='is:pr is:open archived:false review-requested:@me' \
    -f mine='is:pr is:open archived:false author:@me' --jq '
    def line: "  \(.repository.nameWithOwner)#\(.number)  \(.title)\n    \(.url)";
    def state: if .isDraft then "draft"
      else ({"APPROVED":"approved","CHANGES_REQUESTED":"changes requested","REVIEW_REQUIRED":"review required"}[.reviewDecision // ""] // "no review needed") end;
    "Waiting for your review (\(.data.review.nodes | length)):",
    (.data.review.nodes[] | line),
    "",
    "Your open PRs (\(.data.mine.nodes | length)):",
    (.data.mine.nodes[] | "  [\(state)]" + (line | .[1:]))' \
    || die "GitHub request failed"
}

open_url() { if command -v open >/dev/null && [[ $(uname) == Darwin ]]; then open "$1"; else xdg-open "$1"; fi; }

# Desktop notification. Order: terminal-notifier (macOS, clickable), notify-send
# (Linux, clickable), osascript (macOS), terminal escape OSC 777 (Ghostty, etc.).
notify() { # notify TITLE BODY URL
  if command -v terminal-notifier >/dev/null; then
    terminal-notifier -title "$1" -message "$2" -open "$3" -group "prw-$3" >/dev/null 2>&1
  elif command -v notify-send >/dev/null; then
    ( a=$(notify-send -a prw -A open=Open "$1" "$2" 2>/dev/null)
      [[ $a == open ]] && open_url "$3" >/dev/null 2>&1 ) &
  elif command -v osascript >/dev/null; then
    osascript -e 'on run argv' -e 'display notification (item 2 of argv) with title (item 1 of argv)' \
      -e 'end run' "$1" "$2" >/dev/null 2>&1
  elif [[ -t 1 ]]; then
    printf '\033]777;notify;%s;%s\a' "$1" "${2//$'\n'/ }"
  fi
}

cmd_watch() {
  local interval=${1:-60} first=0 rows r id upd key title body
  [[ $interval =~ ^[0-9]+$ ]] || die "interval must be seconds"
  mkdir -p "$STATE_DIR"
  [[ -f $SEEN ]] || { first=1; : >"$SEEN"; }
  echo "prw: watching every ${interval}s (Ctrl+C to stop)"
  while :; do
    if rows=$(pr_notifications); then
      while IFS= read -r r; do
        [[ -n $r ]] || continue
        id=$(jq -r .id <<<"$r"); upd=$(jq -r .updated <<<"$r"); key="$id $upd"
        grep -qxF "$key" "$SEEN" && continue
        echo "$key" >>"$SEEN"
        (( first )) && continue   # first run: remember current state, don't spam
        title="$(reason_label "$(jq -r .reason <<<"$r")") · $(jq -r .repo <<<"$r")#$(jq -r .number <<<"$r")"
        body="$(jq -r .title <<<"$r")"
        detail=$(latest_detail "$(jq -r .latest <<<"$r")")
        [[ -n $detail ]] && body+=$'\n'"$detail"
        printf '%s  %s\n  %s\n  %s\n' "$(date +%H:%M)" "$title" "$body" "$(jq -r .url <<<"$r")"
        notify "$title" "$body" "$(jq -r .url <<<"$r")"
      done <<<"$rows"
      if (( first )); then
        echo "prw: $(grep -c . "$SEEN") existing notification(s) marked as seen"; first=0
      fi
      tail -n 500 "$SEEN" >"$SEEN.tmp" && mv "$SEEN.tmp" "$SEEN"
    else
      echo "prw: GitHub request failed, retrying" >&2
    fi
    sleep "$interval"
  done
}

cmd_read() {
  local ids n=0
  ids=$(gh api 'notifications?per_page=50' --jq '.[] | select(.subject.type == "PullRequest") | .id') \
    || die "GitHub request failed"
  for id in $ids; do gh api -X PATCH "notifications/threads/$id" --silent && n=$((n+1)); done
  echo "Marked $n PR notification(s) as read."
}

case ${1:-list} in
  list)   cmd_list ;;
  status) cmd_status ;;
  watch)  shift; cmd_watch "${1:-60}" ;;
  read)   cmd_read ;;
  -h|--help|help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//' ;;
  *) die "unknown command '$1' (see prw -h)" ;;
esac
