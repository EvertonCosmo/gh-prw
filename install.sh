#!/usr/bin/env bash
# Install prw into ~/.local/bin. With --service, also start `prw watch` at login
# (systemd user service on Linux, launchd agent on macOS).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$HOME/.local/bin"
ln -sf "$here/prw" "$HOME/.local/bin/prw"
echo "installed: ~/.local/bin/prw"

[[ ${1:-} == --service ]] || { echo "tip: ./install.sh --service to run 'prw watch' at login"; exit 0; }

command -v gh >/dev/null || { echo "gh not found in PATH" >&2; exit 1; }
command -v jq >/dev/null || { echo "jq not found in PATH" >&2; exit 1; }
path="$HOME/.local/bin:$(dirname "$(command -v gh)"):$(dirname "$(command -v jq)"):/usr/local/bin:/usr/bin:/bin"
[[ -d /opt/homebrew/bin ]] && path="/opt/homebrew/bin:$path"

if [[ $(uname) == Darwin ]]; then
  plist="$HOME/Library/LaunchAgents/com.prw.watch.plist"
  mkdir -p "$(dirname "$plist")" "$HOME/Library/Logs"
  cat >"$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>com.prw.watch</string>
  <key>ProgramArguments</key><array><string>$here/prw</string><string>watch</string></array>
  <key>EnvironmentVariables</key><dict><key>PATH</key><string>$path</string></dict>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>$HOME/Library/Logs/prw.log</string>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/prw.log</string>
</dict></plist>
PLIST
  launchctl bootout "gui/$(id -u)/com.prw.watch" 2>/dev/null || true
  launchctl bootstrap "gui/$(id -u)" "$plist"
  echo "launchd agent loaded (log: ~/Library/Logs/prw.log)"
  command -v terminal-notifier >/dev/null || echo "tip: brew install terminal-notifier  (clickable notifications)"
else
  unit="$HOME/.config/systemd/user/prw.service"
  mkdir -p "$(dirname "$unit")"
  cat >"$unit" <<UNIT
[Unit]
Description=prw - GitHub PR notifications

[Service]
ExecStart=$here/prw watch
Environment=PATH=$path
Restart=on-failure
RestartSec=30

[Install]
WantedBy=default.target
UNIT
  systemctl --user daemon-reload
  systemctl --user enable --now prw.service
  echo "systemd user service enabled (logs: journalctl --user -u prw -f)"
fi
