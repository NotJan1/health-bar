#!/bin/bash
#
# Builds Resources/AppIcon.icns from a source image.
#
#   ./scripts/make-icon.sh artwork.png          use the image as-is
#   ./scripts/make-icon.sh artwork.png 80       keep the central 80% first
#
# The optional second argument crops inward from the centre before scaling,
# which tightens artwork that carries a lot of empty margin — at 16x16 every
# wasted pixel of padding costs legibility.
#
set -euo pipefail

SOURCE="${1:-}"
CROP_PERCENT="${2:-100}"

if [ -z "$SOURCE" ] || [ ! -f "$SOURCE" ]; then
  echo "usage: $0 <path-to-image> [crop-percent]" >&2
  exit 1
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RESOURCES="$ROOT/Resources"
WORK="$(mktemp -d)"
ICONSET="$WORK/AppIcon.iconset"
mkdir -p "$ICONSET" "$RESOURCES"

WIDTH=$(sips -g pixelWidth "$SOURCE" | awk '/pixelWidth/{print $2}')
HEIGHT=$(sips -g pixelHeight "$SOURCE" | awk '/pixelHeight/{print $2}')
echo "==> source ${WIDTH}x${HEIGHT}"

# Square it off so no size ends up stretched, then crop inward if asked.
SHORT=$(( WIDTH < HEIGHT ? WIDTH : HEIGHT ))
SIDE=$(( SHORT * CROP_PERCENT / 100 ))
sips -c "$SIDE" "$SIDE" "$SOURCE" --out "$WORK/cropped.png" >/dev/null
echo "==> cropped to ${SIDE}x${SIDE} (${CROP_PERCENT}% of $SHORT)"

# Work from a 1024 master so every size downsamples from the same source.
sips -s format png -z 1024 1024 "$WORK/cropped.png" --out "$WORK/master.png" >/dev/null

# macOS wants both @1x and @2x for every size in the iconset.
for SIZE in 16 32 128 256 512; do
  sips -s format png -z "$SIZE" "$SIZE" "$WORK/master.png" \
    --out "$ICONSET/icon_${SIZE}x${SIZE}.png" >/dev/null
  DOUBLE=$(( SIZE * 2 ))
  sips -s format png -z "$DOUBLE" "$DOUBLE" "$WORK/master.png" \
    --out "$ICONSET/icon_${SIZE}x${SIZE}@2x.png" >/dev/null
done

iconutil --convert icns "$ICONSET" --output "$RESOURCES/AppIcon.icns"
echo "==> wrote $RESOURCES/AppIcon.icns ($(du -h "$RESOURCES/AppIcon.icns" | cut -f1))"
echo "Now run ./scripts/build-app.sh to bundle it."
