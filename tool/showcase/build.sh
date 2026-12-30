#!/bin/bash
# From the repository root on macOS. Recut the trailer from versioned stills with --video-only.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=build/showcase
mkdir -p "$work" docs/media tool/showcase/frames
case "${1:-}" in
  "")
    if [[ -z "${SHOWCASE_FONT:-}" ]]; then
      fonts=(/System/Library/AssetsV2/com_apple_MobileAsset_Font*/*/AssetData/PingFang.ttc)
      if [[ -f "${fonts[0]}" ]]; then export SHOWCASE_FONT="${fonts[0]}"; fi
    fi
    flutter test --dart-define=SHOWCASE=true test/showcase_test.dart
    for shot in shelf mobile search reader bookmarks; do
      ffmpeg -loglevel error -y -i "$work/$shot.png" -frames:v 1 -pix_fmt yuvj444p -q:v 2 "docs/media/$shot.jpg"
    done
    for shot in desktop selection editor spread blue picker album organize online chapters download sources bt-search bt-select bt-task sync sync-options settings; do
      ffmpeg -loglevel error -y -i "$work/$shot.png" -frames:v 1 -pix_fmt yuvj444p -q:v 3 "tool/showcase/frames/$shot.jpg"
    done
    ;;
  --video-only) ;;
  *) echo "Usage: $0 [--video-only]" >&2; exit 2 ;;
esac
swiftc -O -module-cache-path "$work/swift-cache" tool/showcase/Trailer.swift tool/showcase/Motion.swift tool/showcase/Soundtrack.swift -o "$work/trailer"
"$work/trailer" | ffmpeg -v error -y -f rawvideo -pixel_format bgra -video_size 1920x1080 -framerate "$("$work/trailer" --fps)" -i - \
  -f f32le -ar 48000 -ac 2 -i "$work/stereo.f32" \
  -f ffmetadata -i "$work/chapters.txt" -map 0:v -map 1:a -map_metadata 2 -map_chapters 2 \
  -c:v libx264 -preset fast -crf 19 -pix_fmt yuv420p -movflags +faststart \
  -c:a aac -b:a 192k "$work/comic-reader.mp4"
mv "$work/comic-reader.mp4" docs/media/comic-reader.mp4
