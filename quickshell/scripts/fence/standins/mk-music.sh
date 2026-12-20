#!/bin/sh
# test music for the sealed session (media-deck-1212): three made-up tones with tags and a plain cover. Nothing real.
D="$HOME/Music/Night Bench"; mkdir -p "$D"; cd "$D" || exit 1
ffmpeg -nostdin -loglevel error -y -f lavfi -i "color=c=0x2b1233:s=600x600" -frames:v 1 cover.jpg
i=1
for t in "Low Hum:196:200" "Second Wave:262:245" "Long Fade:147:187"; do
  n=${t%%:*}; r=${t#*:}; f=${r%%:*}; d=${r#*:}
  ffmpeg -nostdin -loglevel error -y -f lavfi -i "sine=frequency=$f:duration=$d" -i cover.jpg -map 0:a -map 1:v -c:a libmp3lame -q:a 7 -c:v copy -id3v2_version 3 \
    -metadata title="$n" -metadata artist="Proof Tones" -metadata album="Night Bench" -metadata track="$i" -metadata date=2026 -metadata genre=Ambient \
    -metadata:s:v title="Album cover" -metadata:s:v comment="Cover (front)" "0$i - $n.mp3"
  i=$((i+1))
done
ls -la "$D"
