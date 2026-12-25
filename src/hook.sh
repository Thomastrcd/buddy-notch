#!/bin/bash
DIR="$(cd "$(dirname "$0")" && pwd)"
SOCK="${BUDDY_SOCK:-$DIR/run/buddy-notch.sock}"
SEND="$DIR/buddy-send.py"
MODE="${1:-show}"

# If daemon isn't running, exit silently
[ -S "$SOCK" ] || exit 0
[ -f "$SEND" ] || exit 0

if [ "$MODE" = "ask" ]; then
    # Blocking — wait for user response
    cat | python3 "$SEND" "$@"
else
    # Fire and forget
    cat | python3 "$SEND" "$@" &
fi
exit 0
