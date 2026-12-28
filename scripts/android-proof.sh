#!/usr/bin/env bash
# Runs on the GitHub runner, with the emulator already booted by
# ReactiveCircus/android-emulator-runner. Pure adb: no LLM, no keys.
set -uo pipefail

OUT=android-proof.mp4
DEV=/sdcard/android-proof.mp4

echo "== device"
adb wait-for-device
adb shell getprop ro.build.version.release
adb shell wm size
adb shell wm density

# Unlock / dismiss keyguard so the recording shows the launcher, not a lock screen.
adb shell input keyevent KEYCODE_WAKEUP || true
adb shell input keyevent 82 || true
adb shell wm dismiss-keyguard || true
sleep 2

echo "== start recording"
adb shell rm -f "$DEV" || true
adb shell screenrecord --bit-rate 8000000 --time-limit 60 "$DEV" &
REC_HOST_PID=$!
sleep 3

echo "== interaction 1: open Settings and scroll"
adb shell am start -W -a android.intent.action.MAIN -n com.android.settings/.Settings || true
sleep 2
adb shell input swipe 540 1600 540 500 300 || true
sleep 1
adb shell input swipe 540 1600 540 500 300 || true
sleep 1
adb shell input keyevent KEYCODE_BACK || true
sleep 1

echo "== interaction 2: 7 + 8 = on the stock calculator"
CALC=""
for p in com.android.calculator2 com.google.android.calculator; do
  if adb shell monkey -p "$p" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; then CALC="$p"; break; fi
done
echo "calculator package: ${CALC:-none}"
if [ -n "$CALC" ]; then
  sleep 3
  python3 scripts/tap_text.py 7 || true
  python3 scripts/tap_text.py + || true
  python3 scripts/tap_text.py 8 || true
  python3 scripts/tap_text.py = || true
  sleep 2
fi

echo "== stop recording"
# SIGINT is what makes screenrecord finalise the mp4 header. Try pidof, then
# pkill/killall, and if none of them work just wait for the 60 s time-limit to
# expire so the file is always valid.
adb shell 'kill -2 $(pidof screenrecord)' 2>/dev/null || true
adb shell pkill -INT screenrecord 2>/dev/null || true
adb shell killall -INT screenrecord 2>/dev/null || true
for i in $(seq 1 70); do
  if [ -z "$(adb shell pidof screenrecord 2>/dev/null | tr -d '\r')" ]; then break; fi
  sleep 1
done
wait $REC_HOST_PID 2>/dev/null || true
sleep 2

echo "== pull"
adb pull "$DEV" "$OUT"
ls -l "$OUT"
if command -v ffprobe >/dev/null 2>&1; then
  ffprobe -v error -select_streams v:0 \
    -show_entries stream=width,height,r_frame_rate,avg_frame_rate,nb_frames:format=duration \
    -of default=noprint_wrappers=1 "$OUT" || true
else
  echo "ffprobe not on runner; inspect the artifact locally"
fi

# Two stills, base64'd into the public job log, so the recording can be checked
# without an authenticated artifact download.
if command -v ffmpeg >/dev/null 2>&1; then
  for t in 4 14; do
    ffmpeg -y -v error -ss "$t" -i "$OUT" -frames:v 1 -vf scale=720:-1 -q:v 4 "/tmp/frame_${t}s.jpg" || true
    if [ -f "/tmp/frame_${t}s.jpg" ]; then
      echo "== FRAME ${t}s BASE64 BEGIN"
      base64 -w0 "/tmp/frame_${t}s.jpg"
      echo
      echo "== FRAME ${t}s BASE64 END"
    fi
  done
else
  echo "ffmpeg not on runner; no stills"
fi
