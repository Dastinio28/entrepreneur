#!/usr/bin/env bash
# Measures and normalises the recorded sounds (Kenney CC0 clips) in place. See LEVELS.md.
# Usage: bash normalize.sh            (run from client/assets/audio; needs ffmpeg + ffprobe on PATH)
# Loudness of a short clip = integrated LUFS of the clip looped to 6 s (the clip is far shorter than
# the 400 ms gating block, so a single pass would report silence).
# Gain = target - measured, then a fast limiter keeps the true peak at or below -1 dBTP.
set -euo pipefail
UI_TARGET=-20
STEP_TARGET=-24
LIMIT=0.84   # linear sample-peak ceiling (about -1.5 dBFS) so the true peak stays under -1 dBTP

measure() { # file -> "I peak"
  local f=$1 dts
  dts=$(ffprobe -v error -select_streams a:0 -show_entries stream=duration_ts -of csv=p=0 "$f")
  ffmpeg -nostats -i "$f" -af "aloop=loop=-1:size=$dts,atrim=0:6,ebur128=peak=true" -f null - 2>&1 | tr '\r' '\n' |
    awk '/Summary/{s=1} s' | awk '/^ +I:/{i=$2} /^ +Peak:/{p=$2} END{print i, p}'
}

normalise() { # file target
  local f=$1 target=$2 i p gain tmp
  read -r i p < <(measure "$f")
  gain=$(awk -v t="$target" -v i="$i" 'BEGIN{printf "%.2f", t-i}')
  tmp="$f.tmp.ogg"
  ffmpeg -nostats -loglevel error -y -i "$f" -af "volume=${gain}dB,alimiter=limit=$LIMIT:attack=0.1:release=10:level=disabled" -c:a libvorbis -q:a 6 "$tmp"
  mv "$tmp" "$f"
  read -r i p < <(measure "$f")
  printf '%-40s gain %+6.2f dB -> %6.1f LUFS, true peak %5.1f dBTP\n' "$f" "$gain" "$i" "$p"
}

for f in ui/*.ogg; do normalise "$f" "$UI_TARGET"; done
for f in footsteps/*.ogg; do normalise "$f" "$STEP_TARGET"; done
