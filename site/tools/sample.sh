#!/bin/bash
# Makes what the browser Studio plays out of the sample that comes with the app: the film, its small pictures, the
# narration in one file and the music. Run it when ../rolling-blood/app/sample.take has changed, then ./build.sh.
#
#   tools/sample.sh           all of it
#   tools/sample.sh film say  only those: strip, say, music or film
set -euo pipefail
cd "$(dirname "$0")/.."
take=../rolling-blood/app/sample.take; out=web/studio; work=../.build/studio-film
mkdir -p "$work"; rm -f "$work"/s[0-9][0-9].png
read -r long name < <(python3 -c "import json;t=json.load(open('$take/track.json'));print(t['seconds'],t['app'])")
last=$(ffprobe -v error -select_streams v -show_entries stream=duration -of csv=p=0 "$take/recording.mov")

# As wide as the frame shows of it at the sample's closest zoom. It begins anew every second, for moving about in it.
film() {
  nice ffmpeg -v error -y -i "$take/recording.mov" -an -vf scale=2352:1512:flags=lanczos -fps_mode passthrough -c:v libx264 -preset medium \
    -crf 24 -g 60 -keyint_min 60 -sc_threshold 0 -bf 2 -pix_fmt yuv420p -colorspace bt709 -color_primaries bt709 -color_trc bt709 \
    -movflags +faststart "$work/film.mp4"
  mv "$work/film.mp4" "$out/film.mp4"
}
# Twenty along the recording for the timeline, and one for the list of recordings.
strip() {
  local i t
  for i in {0..20}; do
    t=$(python3 -c "print(20 if $i == 20 else min($last - 0.1, ($i + 0.5) / 20 * $long))")
    ffmpeg -v error -y -ss "$t" -i "$take/recording.mov" -frames:v 1 \
      -vf "scale=336:224:force_original_aspect_ratio=increase:flags=lanczos,crop=336:224" "$work/s$(printf %02d "$i").png"
  done
  ffmpeg -v error -y -framerate 1 -i "$work/s%02d.png" -vf tile=7x3 -frames:v 1 -q:v 3 "$out/strip.jpg"
}
# Line N begins at N - 1 times eight seconds, which studio_says in studio/page.blood.part counts on. It is written twice
# as loud, for a browser plays nothing louder than it is.
say() {
  local f n in=() chain="" mix=""
  for f in "$take"/say-*.caf; do
    n=${f##*say-}; n=${n%.caf}
    python3 -c "import sys;sys.exit(float('$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$f")') > 7.5)" || { echo "$f is longer than 7.5 seconds"; exit 1; }
    chain+="[$((${#in[@]} / 2)):a]adelay=$(((n - 1) * 8000)):all=1[a$n];"; mix+="[a$n]"; in+=(-i "$f")
  done
  ffmpeg -v error -y "${in[@]}" -filter_complex "$chain${mix}amix=inputs=$((${#in[@]} / 2)):normalize=0,volume=2,alimiter=limit=0.97:level=false" -c:a aac -b:a 72k -movflags +faststart "$out/say.m4a"
}
# The one piece of music it has.
music() { ffmpeg -v error -y -i "$take/in-1.m4a" -vn -c:a aac -b:a 128k -movflags +faststart "$out/music.m4a"; }
for part in ${*:-strip say music film}; do $part; done
echo "$name, $long seconds"; ls -l "$out" | awk 'NF > 8 {print $5, $9}'
