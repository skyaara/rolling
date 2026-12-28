#!/bin/bash
# Makes the two clips that only the site has, out of the ride that ../rolling-blood/app/film/film.sh films. The
# others in web/clips are that script's, by the same numbers, but for its 7 and 8, which are 9 and 10 here.
#
#   tools/film.sh ROLLING HILLS.take WORK    writes 2 (the zoom) and 8 (the feedback) into web/clips
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); rolling=$1; ride=$2; work=$3; clips="$here/../web/clips"
long=8; ground=090608
mkdir -p "$work"

copy() { mkdir -p "$work/$1.take"; cp -R "$ride/." "$work/$1.take/"; rm -f "$work/$1.take/edit.json" "$work/$1.take/look.txt"; }

# As film.sh ends a clip: it dips to the cards' colour where it starts over, and has room at its foot.
ends="fade=t=in:d=0.35:color=0x$ground,fade=t=out:st=7.65:d=0.35:color=0x$ground,pad=iw:ih+180:0:0:0x$ground,format=yuv420p"
save() {
  ffmpeg -v error -y -i "$work/$1.mov" -c copy -movflags +faststart "$clips/$1.mp4"
  ffmpeg -v error -y -ss 3 -i "$clips/$1.mp4" -frames:v 1 -vf "scale=in_color_matrix=bt709:out_color_matrix=bt601:out_range=pc,format=yuvj420p" -q:v 2 "$clips/$1.jpg"
}
h264=(-an -c:v libx264 -preset slow -profile:v high -crf 20 -g 120 -colorspace bt709 -color_primaries bt709 -color_trc bt709)

zoom() {
  copy zoom
  "$rolling" edit "$work/zoom.take" "$work/zoom.js" >/dev/null
  "$rolling" render "$work/zoom.take" "$work/zoom.mp4" --sound off --voice off --force >/dev/null
  ffmpeg -v error -y -i "$work/zoom.mp4" -vf "fps=60,scale=708:560,setsar=1,tpad=stop_mode=clone:stop_duration=$long,trim=duration=$long,setpts=PTS-STARTPTS,$ends" "${h264[@]}" "$work/2.mov"
  save 2
}

# The sheet and the frame are what Rolling hands back for these very commands. The sheet's frames are shown one after
# another, and then the one that was asked for grows out of its place among them.
feedback() {
  copy feedback; copy said
  "$rolling" edit "$work/feedback.take" "$work/changes.js" --sheet "$work/all.png" >/dev/null
  "$rolling" render "$work/feedback.take" --frame 6.9 --output "$work/one.png" --force >/dev/null
  "$rolling" edit "$work/said.take" "$work/said.js" >/dev/null
  "$rolling" render "$work/said.take" "$work/said.mp4" --sound off --voice off --force >/dev/null
  local w=161 h=91 left=32 top=150 i x y chain last=base
  chain="[0:v]fps=60,scale=708:560,format=gbrp[base];[1:v]scale=$((w * 4)):$((h * 3)):flags=lanczos,format=gbrp,split=12"
  for i in {0..11}; do chain+="[c$i]"; done
  for i in {0..11}; do
    x=$((i % 4 * w)); y=$((i / 4 * h))
    chain+=";[c$i]crop=$w:$h:$x:$y[t$i];[$last][t$i]overlay=$((left + x)):$((top + y)):format=gbrp:enable='gte(t,1.1+$i*0.12)'[o$i]"; last=o$i
  done
  # From the tenth frame's place to all of the room, in half a second.
  local k="(1-pow(1-clip((t-4.7)/0.55,0,1),3))"
  chain+=";[2:v]format=gbrp,scale=w='2*round(($w+($w*3)*$k)/2)':h='2*round(($h+(362-$h)*$k)/2)':eval=frame:flags=lanczos[one]"
  chain+=";[$last][one]overlay=x='$left+$w*(1-$k)':y='$top+$h*2*(1-$k)':format=gbrp:enable='gte(t,4.7)',scale=out_color_matrix=bt709:out_range=tv,$ends[v]"
  ffmpeg -v error -y -i "$work/said.mp4" -loop 1 -framerate 60 -t $long -i "$work/all.png" -loop 1 -framerate 60 -t $long -i "$work/one.png" \
    -filter_complex "$chain" -map "[v]" -t $long "${h264[@]}" "$work/8.mov"
  save 8
}
# A script can only use what is in its own folder.
cp "$here"/film/*.js "$here/../../rolling-blood/app/film/shared.js" "$work/"
zoom & one=$!; feedback; wait $one
ls -l "$clips" | awk 'NF > 8 {print $5, $9}'
