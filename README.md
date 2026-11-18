# prw

GitHub pull request notifications in the terminal. Uses your `gh` login, so
there's no token to manage. Linux and macOS.

## Needs

- `gh` (`gh auth login`), `jq`
- Notifications (first one found is used):
  - `terminal-notifier` (macOS, click opens the PR): `brew install terminal-notifier`
  - `notify-send` (Linux, "Open" button opens the PR)
  - `osascript` (macOS built-in, no click action)
  - Ghostty / any terminal supporting OSC 777 (when `prw watch` runs in a tab)

## Install

    ./install.sh             # command only
    ./install.sh --service   # + run `prw watch` at login (systemd on Linux, launchd on macOS)
    ./uninstall.sh

## Use

    prw                # unread PR notifications
    prw status         # PRs waiting for your review + your open PRs (approved / changes requested / ...)
    prw watch [SEC]    # poll (default 60s), notify on new activity
    prw read           # mark PR notifications read

`watch` shows: review requested, reviews/comments on your PRs (who + state +
first line), mentions, state changes. First run marks existing notifications as
seen so it doesn't spam you. State lives in `~/.local/state/prw/seen`.
