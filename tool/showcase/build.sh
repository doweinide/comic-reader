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
    for shot in detail shelf mobile search reader bookmarks shelf-compact shelf-list shelf-zoom shelf-list-large bookmark-grid; do
      ffmpeg -loglevel error -y -i "$work/$shot.png" -frames:v 1 -pix_fmt yuvj444p -q:v 2 "docs/media/$shot.jpg"
    done
    # Use the reader's actual pointer-drag frames, then pause on the editor.
    {
      printf 'file desktop.png\nduration 0.72\n'
      for i in {1..12}; do printf 'file drag-%s.png\nduration 0.08\n' "$i"; done
      printf 'file selection.png\nduration 1.20\nfile editor.png\n'
    } > "$work/selection.ffconcat"
    ffmpeg -loglevel error -y -f concat -i "$work/selection.ffconcat" \
      -filter_complex "scale=768:-2:flags=lanczos,split[a][b];[a]palettegen[p];[b][p]paletteuse=dither=bayer:bayer_scale=3" \
      -fps_mode vfr -loop 0 -final_delay 220 docs/media/selection.gif
    for shot in desktop selection editor spread blue picker album organize online chapters download sources bt-search bt-select bt-task sync sync-options settings; do
      ffmpeg -loglevel error -y -i "$work/$shot.png" -frames:v 1 -pix_fmt yuvj444p -q:v 3 "tool/showcase/frames/$shot.jpg"
    done
    ;;
  --video-only) ;;
  *) echo "Usage: $0 [--video-only]" >&2; exit 2 ;;
esac
swiftc -O -module-cache-path "$work/swift-cache" tool/showcase/Trailer.swift tool/showcase/Motion.swift tool/showcase/Soundtrack.swift -o "$work/trailer"
fps=$("$work/trailer" --fps)
for lang in zh en ja; do
  export TRAILER_LANG="$lang"
  name="comic-reader-$lang.mp4"
  if [[ "$lang" == zh ]]; then name=comic-reader.mp4; fi
  echo "生成 $name"
  # Prepare metadata before FFmpeg opens its inputs. All cuts share one soundtrack.
  "$work/trailer" --prepare
  "$work/trailer" | ffmpeg -v error -y -f rawvideo -pixel_format bgra -video_size 1920x1080 -framerate "$fps" -i - \
    -f f32le -ar 48000 -ac 2 -i "$work/stereo.f32" \
    -f ffmetadata -i "$work/chapters.txt" -map 0:v -map 1:a -map_metadata 2 -map_chapters 2 \
    -c:v libx264 -preset fast -crf 19 -pix_fmt yuv420p -movflags +faststart \
    -c:a aac -b:a 192k "$work/$name"
  mv "$work/$name" "docs/media/$name"
done
