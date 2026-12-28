#!/bin/bash
# Films the clips the welcome and the site show, and cuts them. What is done in front of the camera and
# what is done to the recordings after is all in the scripts beside this one, which Rolling runs; this
# only starts what they film and joins what comes out.
#
#   app/film/film.sh BINARY shoot      films hills.js, loop.js and studio.js into .build/film/raw
#   app/film/film.sh BINARY cut        makes the nine clips with clips.js, then app/bento.take for the
#                                      welcome, and a file for each in .build/film/site for the site
#   app/film/film.sh BINARY cut zoom   only that one anew, and then the same
#   app/film/film.sh BINARY try zoom   only that one, into .build/film/clips
#   app/film/film.sh BINARY join       only the joining
#   app/film/film.sh BINARY sample     films longway.js and makes app/sample.take, which comes with Rolling,
#                                      with sample.js and the music score.swift writes
#   app/film/film.sh BINARY sample cut only the making, from the last film of it
#   app/film/film.sh BINARY ride       films ride.js and makes .build/film/ride.mp4 with ridecut.js
#   app/film/film.sh BINARY ride cut   only the making, from the last film of it
#
#   +----------------+-----------------+
#   | agent          | studio          |    each 708 by 560 pixels, or 1464 across, over 224 left
#   +----------------+-----------------+    for its name, with 48 between them. welcome.blood has
#      600 pixels of nothing, so that       the same numbers in points, which are half as many.
#      only one part is ever in view
#   +----------------+--------+--------+
#   | zoom           | camera | words  |
#   +--------+-------+--------+--------+
#   | scenes | cuts  | script | ask    |
#   +--------+-------+--------+--------+
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); app=$(dirname "$here"); root=$(dirname "$app")
rolling=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); what=$2; shift 2
work="$root/.build/film"; raw="$work/raw"; mkdir -p "$work/app" "$work/clips" "$work/site" "$raw"
long=8
# The cards' own ground, which is SLATE in the kit, as Rolling writes it into a video.
ground=090608
clips="agent studio zoom camera words scenes cuts script ask"

# Films a script, and only once that worked puts it in the place of the last one, which is kept.
film() {
  local name=$1 at; at=$(date +%s); shift
  HOME="${VOICES:-$HOME}" CFFIXED_USER_HOME="${VOICES:-$HOME}" "$rolling" run "$here/$name.js" "$@" --no-video --out "$work/$name-$at.take"
  [ ! -e "$raw/$name.take" ] || mv "$raw/$name.take" "$work/$name-before-$at.take"
  mv "$work/$name-$at.take" "$raw/$name.take"
}

# Waits for an app's window, and prints its number.
shown() {
  local n window
  for n in $(seq 120); do
    sleep 0.25
    window=$("$rolling" windows --json 2>/dev/null | python3 -I -c 'import json,sys
for w in json.load(sys.stdin):
    if w["app"] == sys.argv[1]: print(w["id"]); break' "$1" || true)
    [ -z "$window" ] || { echo "$window"; return; }
  done
  echo "$1 didn't open" >&2; return 1
}

# Films a script in Longway, opened anew for it.
longway() {
  # Larger than usual, as the scripts say, so that what is gone in close to stays sharp.
  [ "$work/app/Longway" -nt "$here/Longway.swift" ] || swiftc -O -swift-version 5 -module-name Longway "$here/Longway.swift" -o "$work/app/Longway"
  Z=1.4 "$work/app/Longway" & walked=$!; trap 'kill $walked 2>/dev/null || true' EXIT
  shown Longway >/dev/null; sleep 1.5; film "$1"
  kill $walked; trap - EXIT
}

# Films the Studio on a copy of the ride, while a title and a camera move come from the command line. It
# has a home of its own, so nobody's recordings or settings are touched.
studio() (
  export HOME="$work/home-$(date +%s)"
  take="$HOME/Documents/Rolling/Longway.take"; support="$HOME/Library/Application Support/Rolling"
  mkdir -p "$HOME/Documents/Rolling" "$support"; cp -R "$raw/hills.take" "$take"
  echo '{"welcomed":true,"zoom":2.0,"folds":["Background"]}' > "$support/settings.json"
  "$rolling" edit "$take" --do "const from = Math.max(0.1, video().clicks[0].at - 1.9); cut(from + 10.6, video().seconds); cut(0, from); zoom({ clicks: 'off' }); zoom({ from: 1.6, to: 4.4, scale: 1.8, x: 240, y: 300 }); look({ shader: 'blood', padding: 0.12 })" >/dev/null
  "$rolling" studio >/dev/null 2>&1 & open=$!
  agent=""; trap 'kill $open $agent 2>/dev/null || true' EXIT
  window=$(shown "$(basename "$rolling")")
  sleep 1.5
  said() { grep -rq contours "$take" --include='*.txt' --include='*.json'; }
  ( until said; do sleep 0.05; done; while said; do sleep 0.05; done
    sleep 0.5; "$rolling" title "$take" "Sunday hills" --font "Chainsaw Carnage" --weight regular --at 0.3 --for 2.4
    sleep 0.6; "$rolling" camera "$take" --from 5 --to 8 --angle left ) >/dev/null 2>&1 & agent=$!
  film studio --set window="$window"
)

# Makes a clip out of a copy of the recording it is cut from: clip NAME RECORDING [part]
clip() {
  local at="$work/clips/$1${3:-}"
  mkdir -p "$at.take"; cp -R "$raw/$2.take/." "$at.take/"; rm -f "$at.take/edit.json" "$at.take/look.txt"
  "$rolling" edit "$at.take" "$here/clips.js" --set clip="$1" --set part="${3:-0}" >/dev/null
  "$rolling" render "$at.take" "$at.mp4" --sound off --voice off --force | tail -1
}

# Rolling asks, is let, and goes on. The question keeps itself out of recordings, so ask.swift draws it, and it is
# laid over the window it is about, which stands still and in the dark until then. Nothing is darker
# than the cards' own ground, or its edge would show.
ask() {
  local at="$work/clips/ask-parts" tall=500 left=150 top=30 said=3.6
  mkdir -p "$at"; clip ask hills; mv "$work/clips/ask.mp4" "$at/after.mp4"
  [ "$work/app/ask" -nt "$here/ask.swift" ] || swiftc -O "$here/ask.swift" -o "$work/app/ask"
  "$work/app/ask" "${ROLLING_APP:-/Applications/Rolling.app}" "$at"
  # The pointer comes up to Allow for an Hour, and its tip is five points into its picture.
  local k="(1-pow(1-clip((t-1.7)/1.2,0,1),3))"
  ffmpeg -v error -y -i "$at/after.mp4" -loop 1 -framerate 60 -t $long -i "$at/ask.png" -loop 1 -framerate 60 -t $long -i "$at/pressed.png" \
    -loop 1 -framerate 60 -t $long -i "$at/pointer.png" -filter_complex "[0]fps=60,tpad=start_mode=clone:start_duration=$said:stop_mode=clone:stop_duration=$long,trim=duration=$long,setpts=PTS-STARTPTS,scale=in_color_matrix=bt709,format=gbrp,split[lit][dim];
      [dim]lutrgb=r=val*0.34:g=val*0.34:b=val*0.34,format=gbrap,fade=t=in:st=0.35:d=0.3:alpha=1,fade=t=out:st=$said:d=0.35:alpha=1[dark];
      [1]scale=-2:$tall:flags=lanczos,format=gbrap,fade=t=in:st=0.45:d=0.2:alpha=1,fade=t=out:st=$said:d=0.2:alpha=1[question];
      [2]scale=-2:$tall:flags=lanczos,format=gbrap[pressed];
      [3]scale=44:-2:flags=lanczos,format=gbrap,fade=t=in:st=1.5:d=0.2:alpha=1,fade=t=out:st=$said:d=0.2:alpha=1[pointer];
      [lit][dark]overlay=format=gbrp[a];[a][question]overlay=$left:$top:format=gbrp[b];
      [b][pressed]overlay=$left:$top:format=gbrp:enable='between(t,3.25,3.45)'[c];
      [c][pointer]overlay=x='620+(396-620)*$k':y='545+(424-545)*$k':format=gbrp,lutrgb=r=max(val\,11):g=max(val\,8):b=max(val\,10),scale=out_color_matrix=bt709:out_range=tv,format=yuv420p[v]" \
    -map "[v]" -t $long -c:v hevc_videotoolbox -b:v 40M -tag:v hvc1 -colorspace bt709 -color_primaries bt709 -color_trc bt709 "$work/clips/ask.mp4"
}

make() {
  case $1 in
    studio) clip studio studio;;
    script) clip script loop;;
    ask) ask;;
    scenes) for part in 0 1 2 3; do clip scenes hills $part; done
      ffmpeg -v error -y -i "$work/clips/scenes0.mp4" -i "$work/clips/scenes1.mp4" -i "$work/clips/scenes2.mp4" -i "$work/clips/scenes3.mp4" \
        -filter_complex "[0][1][2][3]concat=n=4:v=1:a=0" -c:v hevc_videotoolbox -b:v 40M -tag:v hvc1 "$work/clips/scenes.mp4";;
    *) clip "$1" hills;;
  esac
}

if [ "$what" = shoot ]; then
  for one in ${*:-hills loop studio}; do if [ "$one" = studio ]; then studio; else longway "$one"; fi; done
  exit
fi

# Writes a piece of music, unless it is there: score NAME and what score.swift takes.
score() {
  local at="$work/$1"; shift
  [ ! -e "$at.m4a" ] || return 0
  [ "$work/app/score" -nt "$here/score.swift" ] || swiftc -O "$here/score.swift" -o "$work/app/score"
  "$work/app/score" "$at.wav" "$@"
  ffmpeg -v error -y -i "$at.wav" -c:a aac_at -b:a 160k "$at.m4a"
}

if [ "$what" = ride ]; then
  [ "${1:-}" = cut ] || longway ride
  score ride-score --intro 0 --app 4 --plucks 12 --full 18 --break 28 --back 34 --end 42 --length 47 --accents 4,30,42
  made="$work/ride-$(date +%s).take"; cp -Rc "$raw/ride.take" "$made"
  export HOME="${VOICES:-$HOME}" CFFIXED_USER_HOME="${VOICES:-$HOME}"
  "$rolling" edit "$made" "$here/ridecut.js" --set music="$work/ride-score.m4a"
  "$rolling" render "$made" "$work/ride.mp4" --force
  exit
fi

if [ "$what" = sample ]; then
  if [ "${1:-}" != cut ]; then
    longway longway
  fi
  score score --intro 0 --app 4 --plucks 14 --full 24 --break 34 --back 42 --end 52 --length 57 --accents 4,47,52
  made="$work/sample-$(date +%s).take"; cp -R "$raw/longway.take" "$made"
  mv "$made/before.png" "$work/sample-before.png" 2>/dev/null || true
  # Filmed that large it takes hundreds of megabytes, and this comes with the app. The moments the pictures
  # were taken at stay as they are.
  ffmpeg -v error -y -i "$raw/longway.take/recording.mov" -map 0:v -map '0:a?' -fps_mode passthrough -enc_time_base:v demux \
    -c:v hevc_videotoolbox -q:v "${QUALITY:-57}" -g 240 -tag:v hvc1 -c:a copy "$made/smaller.mov"
  mv "$made/smaller.mov" "$made/recording.mov"
  # VOICES is a home folder whose Rolling has Kokoro's files, if yours hasn't.
  HOME="${VOICES:-$HOME}" CFFIXED_USER_HOME="${VOICES:-$HOME}" "$rolling" edit "$made" "$here/sample.js" --set music="$work/score.m4a" >/dev/null
  # The mark tells Rolling it is the one that came with it, and whoever opens it has nothing of ours to undo.
  touch "$made/sample"; mv "$made/undo.json" "$work/sample-undo.json"
  mv "$app/sample.take" "$work/sample-before-$(date +%s).take"; mv "$made" "$app/sample.take"
  exit
fi

[ "$what" = join ] || for c in ${*:-$clips}; do make "$c"; done
[ "$what" != try ] || exit 0

# Each runs for as long as the others, dips to the cards' own colour where it starts over, and in the
# welcome does that at a time of its own.
in=(); join=""; n=0
for c in $clips; do
  in+=(-i "$work/clips/$c.mp4")
  wide=708; case $c in studio|agent|zoom) wide=1464;; esac
  even="fps=60,scale=$wide:560,setsar=1,tpad=stop_mode=clone:stop_duration=$long,trim=duration=$long,setpts=PTS-STARTPTS,fade=t=in:d=0.35:color=0x$ground,fade=t=out:st=$(echo "$long - 0.35" | bc):d=0.35:color=0x$ground"
  join+="[$n:v]$even,split[a$n][b$n];"
  s=$((n % long))
  if [ $s = 0 ]; then join+="[b$n]nullsink;[a$n]null[t$n];"; else
    join+="[a$n]trim=start=$s,setpts=PTS-STARTPTS[c$n];[b$n]trim=duration=$s,setpts=PTS-STARTPTS[d$n];[c$n][d$n]concat=n=2:v=1:a=0[t$n];"; fi
  # The site's have more room at the foot, and start at the start.
  ffmpeg -v error -y -i "$work/clips/$c.mp4" -vf "$even,pad=iw:ih+180:0:0:0x$ground,format=yuv420p" -an -c:v libx264 -preset slow -profile:v high -crf 20 -g 120 -movflags +faststart "$work/site/$n.mp4"
  # The still before it plays is what stands there longest. A picture has other numbers for its colours.
  ffmpeg -v error -y -ss 3 -i "$work/site/$n.mp4" -frames:v 1 -vf "scale=in_color_matrix=bt709:out_color_matrix=bt601:out_range=pc,format=yuvj420p" -q:v 2 "$work/site/$n.jpg"
  n=$((n + 1))
done
side="pad=iw+48:ih:0:0:black"; foot="pad=iw:ih+224:0:0:0x$ground"
for i in 0 2 3 5 6 7; do join+="[t$i]$side[u$i];"; done
join+="[u0][t1]hstack=2,$foot,pad=iw:ih+600:0:0:black[x];[u2][u3][t4]hstack=3,$foot,pad=iw:ih+48:0:0:black[y];[u5][u6][u7][t8]hstack=4,$foot[z];[x][y][z]vstack=3,trim=duration=$long,format=yuv420p[v]"
take="$app/bento.take"; mkdir -p "$take"
ffmpeg -v error -y "${in[@]}" -filter_complex "$join" -map "[v]" -an -c:v hevc_videotoolbox -q:v "${QUALITY:-52}" -g 60 -tag:v hvc1 -colorspace bt709 -color_primaries bt709 -color_trc bt709 "$take/recording.mov"
panes=""; for p in "0 0 732" "756 0 732" "0 692 732" "756 692 354" "1134 692 354" "0 1108 354" "378 1108 354" "756 1108 354" "1134 1108 354"; do set -- $p; panes+=",{\"x\":$1.0,\"y\":$2.0,\"w\":$3.0,\"h\":392.0}"; done
cat > "$take/track.json" <<JSON
{"app":"Rolling","width":1488.0,"height":1500.0,"seconds":$long.0,"samples":[],"captions":[],"panes":[${panes:1}],"dense":2.0}
JSON
ls -l "$take" "$work/site" | awk 'NF > 8 {print $5, $9}'
