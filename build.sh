#!/bin/bash
# Build Buddy Notch with its Info.plist embedded (needed for Calendar / Reminders permissions).
# Usage: ./build.sh [--install | --app]
#   --install  copies it to ~/.buddy-notch and restarts the LaunchAgent (dev setup)
#   --app      builds the shareable "Buddy Notch.app" and build/BuddyNotch.dmg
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
if security find-identity -p codesigning | grep -q "Buddy Notch"; then
    # macOS ties granted permissions to this identifier + certificate: keep both stable.
    codesign -f -s "Buddy Notch" -i app.buddynotch.dev build/buddy-notch 2>/dev/null
else
    echo "warning: no 'Buddy Notch' certificate, ad-hoc signature (permissions asked again after each build)"
fi
# Fan helper: small root daemon for fan control, installed from the app (admin password once).
xcrun swiftc -O src/Shared/SMC.swift src/FanHelper/main.swift -o build/buddy-fan-helper
if security find-identity -p codesigning | grep -q "Buddy Notch"; then
    codesign -f -s "Buddy Notch" -i app.buddynotch.fanhelper build/buddy-fan-helper 2>/dev/null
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
    mkdir -p ~/.buddy-notch/hooks && cp hooks/*.json ~/.buddy-notch/hooks/   # "Brancher" reads its templates here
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

if [[ "${1:-}" == "--app" ]]; then
    VERSION="${VERSION:-1.0.0}"
    APP="build/Buddy Notch.app"
    rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/icons" "$APP/Contents/Resources/hooks"
    # macOS 26 minimum (Liquid Glass APIs); Apple silicon.
    xcrun swiftc -O -wmo -target arm64-apple-macos26.0 "${SOURCES[@]}" -o "$APP/Contents/MacOS/BuddyNotch"
    xcrun swiftc -O -target arm64-apple-macos26.0 src/Shared/SMC.swift src/FanHelper/main.swift -o "$APP/Contents/Resources/buddy-fan-helper"
    PL="$APP/Contents/Info.plist"
    cp src/Info.plist "$PL"
    plutil -replace CFBundleIdentifier -string app.buddynotch.BuddyNotch "$PL"
    plutil -replace CFBundleExecutable -string BuddyNotch "$PL"
    plutil -replace CFBundlePackageType -string APPL "$PL"
    plutil -replace CFBundleIconFile -string AppIcon "$PL"
    plutil -replace CFBundleShortVersionString -string "$VERSION" "$PL"
    plutil -replace CFBundleVersion -string "$(git rev-list --count HEAD 2>/dev/null || echo 1)" "$PL"
    plutil -replace LSMinimumSystemVersion -string 26.0 "$PL"
    plutil -replace LSUIElement -bool true "$PL"
    plutil -replace NSHumanReadableCopyright -string "Buddy Notch" "$PL"
    cp src/hook.sh src/buddy-send.py "$APP/Contents/Resources/"
    chmod +x "$APP/Contents/Resources/hook.sh" "$APP/Contents/Resources/buddy-send.py"
    cp src/icons/* "$APP/Contents/Resources/icons/"
    cp hooks/*.json "$APP/Contents/Resources/hooks/"
    ICONSET="build/AppIcon.iconset"; rm -rf "$ICONSET"
    xcrun swift scripts/make-icon.swift "$ICONSET"
    iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
    # Same certificate on every release keeps the friends' macOS permissions across updates.
    if security find-identity -p codesigning | grep -q "Buddy Notch"; then SIGN="Buddy Notch"; else SIGN="-"; fi
    codesign -f -s "$SIGN" -i app.buddynotch.fanhelper "$APP/Contents/Resources/buddy-fan-helper"
    codesign -f -s "$SIGN" "$APP"
    codesign --verify --deep --strict "$APP"
    # Disk image: the app + a link to Applications, to drag it in.
    STAGE="build/dmg"; rm -rf "$STAGE" build/BuddyNotch.dmg; mkdir -p "$STAGE"
    cp -R "$APP" "$STAGE/"; ln -s /Applications "$STAGE/Applications"
    hdiutil create -quiet -volname "Buddy Notch" -srcfolder "$STAGE" -ov -format UDZO build/BuddyNotch.dmg
    rm -rf "$STAGE"
    echo "built $APP and build/BuddyNotch.dmg (v$VERSION, signed: $SIGN)"
fi
