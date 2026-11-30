#!/usr/bin/env bash
# Build chordlog and run it as a launchd agent, or remove it again.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
label=local.chordlog
bin=$HOME/.local/bin/chordlog
plist=$HOME/Library/LaunchAgents/$label.plist
state=$HOME/.local/state/chordlog
domain=gui/$(id -u)

case "${1:-}" in
install)
  mkdir -p "$(dirname "$bin")" "$(dirname "$plist")" "$state"
  chmod 700 "$state"

  # macOS ties the Input Monitoring grant to the exact binary, so a rebuild
  # means granting it again. Only build when something has changed.
  # A binary that isn't signed with the hardened runtime is never reused.
  if [ ! -x "$bin" ] || [ "$here/chordlog.swift" -nt "$bin" ] || [ "$here/setup.sh" -nt "$bin" ] ||
    ! codesign --display --verbose "$bin" 2>&1 | grep -q 'flags=.*runtime'; then
    # Build and sign under another name, so an unsigned binary is never at
    # the path that has the grant.
    new=$(mktemp "$bin.XXXXXX")
    swiftc -O "$here/chordlog.swift" -o "$new"
    # With the hardened runtime, DYLD_INSERT_LIBRARIES is ignored and only
    # Apple's libraries load. Without it, any process running as you could
    # start this binary with its own code inside and inherit the grant.
    # Without --identifier, the signature is named for the temporary file.
    codesign --force --sign - --identifier chordlog --options runtime "$new"
    chmod 700 "$new"
    mv -f "$new" "$bin"
    echo "Built $bin. Allow it in System Settings > Privacy & Security > Input Monitoring."
  fi

  cat >"$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key><array><string>$bin</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>30</integer>
  <key>ProcessType</key><string>Background</string>
  <key>Umask</key><integer>63</integer>
  <key>StandardErrorPath</key><string>$state/stderr.log</string>
</dict>
</plist>
EOF

  launchctl bootout "$domain/$label" 2>/dev/null || true
  launchctl bootstrap "$domain" "$plist"
  echo "chordlog is running. Events go to $state."
  ;;

uninstall)
  launchctl bootout "$domain/$label" 2>/dev/null || true
  rm -f "$bin" "$plist"
  echo "Removed chordlog. Two things are left:"
  echo "  - the log in $state"
  echo "  - the chordlog entry in System Settings > Privacy & Security > Input Monitoring"
  ;;

*)
  echo "usage: setup.sh install|uninstall" >&2
  exit 1
  ;;
esac
