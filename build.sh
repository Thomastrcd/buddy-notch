#!/bin/bash
# Build Buddy Notch with its Info.plist embedded (needed for Calendar / Reminders permissions).
# Usage: ./build.sh [--install]   (--install copies it to ~/.buddy-notch and restarts the LaunchAgent)
set -euo pipefail
cd "$(dirname "$0")"
plutil -lint src/Info.plist >/dev/null
# Every Swift file under src/BuddyNotch (top-level code only in App/main.swift), whole-module optimized.
SOURCES=()
while IFS= read -r f; do SOURCES+=("$f"); done < <(find src/BuddyNotch src/Shared -name '*.swift' | sort)
xcrun swiftc -O -wmo "${SOURCES[@]}" -o build/buddy-notch \
    -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker src/Info.plist
# Stable signature (identifier + certificate) so macOS keeps the Calendar / Reminders / Desktop
# permissions across rebuilds; ad-hoc signatures are identified by their hash, which changes every build.
if security find-identity -p codesigning | grep -q "Encoche Dev"; then
    # The identifier keeps its pre-rename value on purpose: macOS ties granted permissions to it.
    codesign -f -s "Encoche Dev" -i local.copilot-notch.daemon build/buddy-notch 2>/dev/null
else
    echo "warning: no 'Encoche Dev' certificate, ad-hoc signature (permissions asked again after each build)"
fi
# Fan helper: small root daemon for fan control, installed from the app (admin password once).
xcrun swiftc -O src/Shared/SMC.swift src/FanHelper/main.swift -o build/buddy-fan-helper
if security find-identity -p codesigning | grep -q "Encoche Dev"; then
    codesign -f -s "Encoche Dev" -i app.buddynotch.fanhelper build/buddy-fan-helper 2>/dev/null
fi
echo "built build/buddy-notch, build/buddy-fan-helper"
if [ "${1:-}" = "--install" ]; then
    mkdir -p ~/.buddy-notch/icons ~/.buddy-notch/run ~/Library/Logs/BuddyNotch
    chmod 700 ~/.buddy-notch ~/.buddy-notch/run   # private: socket, secrets, debug captures
    # Copy under a temporary name, then rename over the old binary: a fresh file the kernel has
    # never seen. Overwriting in place gets the new process killed (OS_REASON_CODESIGNING).
    cp build/buddy-notch ~/.buddy-notch/.buddy-notch.new
    mv -f ~/.buddy-notch/.buddy-notch.new ~/.buddy-notch/buddy-notch
    cp build/buddy-fan-helper ~/.buddy-notch/buddy-fan-helper
    cp src/hook.sh src/buddy-send.py ~/.buddy-notch/
    chmod +x ~/.buddy-notch/hook.sh ~/.buddy-notch/buddy-send.py   # agent hooks run hook.sh directly
    cp src/icons/* ~/.buddy-notch/icons/
    codesign --verify ~/.buddy-notch/buddy-notch
    # Note: macOS refuses the first launchd spawn of a new binary ("Launch Constraint Violation");
    # launchd retries after ThrottleInterval (5 s) and that one runs. Harmless, so no workaround.
    # LaunchAgent (start at login, restart after a crash), with this user's home filled in.
    AGENT=~/Library/LaunchAgents/app.buddynotch.agent.plist
    sed "s|__HOME__|$HOME|g" src/app.buddynotch.agent.plist > "$AGENT.new"
    if ! cmp -s "$AGENT.new" "$AGENT"; then
        mv "$AGENT.new" "$AGENT"
        launchctl bootout "gui/$(id -u)/app.buddynotch.agent" 2>/dev/null || true
        launchctl bootstrap "gui/$(id -u)" "$AGENT"
    else
        rm "$AGENT.new"
    fi
    launchctl kickstart -k "gui/$(id -u)/app.buddynotch.agent"
    echo "installed and restarted"
fi
