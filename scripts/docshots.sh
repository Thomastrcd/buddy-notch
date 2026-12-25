#!/bin/bash
# Renders the docs screenshots from fictional demo data (the running app draws them) and copies them to docs/images.
set -euo pipefail
cd "$(dirname "$0")/.."
echo '{}' | python3 ~/.buddy-notch/buddy-send.py docshots
sleep 6
mkdir -p docs/images
rm -f docs/images/*.png
cp ~/.buddy-notch/run/docshots/*.png docs/images/
# Lossy palette compression: ~10x smaller, no visible change on UI shots.
if command -v pngquant >/dev/null; then pngquant --force --ext .png --quality 70-90 --strip docs/images/*.png; fi
ls docs/images
