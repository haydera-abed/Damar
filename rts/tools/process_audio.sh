#!/bin/sh
# تجهيز أصوات اللعبة من ملفات MP3 المولَّدة: قص الصمت في البداية، توحيد مستوى الصوت، وتحويلها إلى OGG.
# الاستخدام:  sh tools/process_audio.sh
# المصدر: assets/audio/{music,sfx,voice}/*.mp3  ->  الناتج: assets/audio/{music,sfx,voice}/*.ogg
set -e
cd "$(dirname "$0")/../assets/audio"

for f in sfx/*.mp3 voice/*.mp3; do
	[ -f "$f" ] || continue
	out="${f%.mp3}.ogg"
	case "$f" in
		*_loop.mp3)
			# الحلقات: بلا قص، مع تلاشٍ قصير عند الطرفين ليكون التكرار ناعماً
			d=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$f")
			ffmpeg -y -v error -i "$f" -ac 1 -ar 44100 \
				-af "afade=t=in:d=0.08,afade=t=out:st=$(echo "$d - 0.08" | bc):d=0.08,loudnorm=I=-18:TP=-1.5" \
				-c:a libvorbis -q:a 4 "$out" ;;
		*)
			ffmpeg -y -v error -i "$f" -ac 1 -ar 44100 \
				-af "silenceremove=start_periods=1:start_threshold=-50dB,loudnorm=I=-16:TP=-1.0" \
				-c:a libvorbis -q:a 4 "$out" ;;
	esac
done

for f in music/*.mp3; do
	[ -f "$f" ] || continue
	ffmpeg -y -v error -i "$f" -ac 2 -ar 44100 -af "loudnorm=I=-18:TP=-1.5" -c:a libvorbis -q:a 3 "${f%.mp3}.ogg"
done
echo done
