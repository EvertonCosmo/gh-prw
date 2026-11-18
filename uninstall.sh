#!/usr/bin/env bash
# Remove the prw symlink and the login service.
set -uo pipefail
rm -f "$HOME/.local/bin/prw"
if [[ $(uname) == Darwin ]]; then
  launchctl bootout "gui/$(id -u)/com.prw.watch" 2>/dev/null
  rm -f "$HOME/Library/LaunchAgents/com.prw.watch.plist"
else
  systemctl --user disable --now prw.service 2>/dev/null
  rm -f "$HOME/.config/systemd/user/prw.service"
  systemctl --user daemon-reload
fi
echo "prw removed (state kept in ~/.local/state/prw)"
