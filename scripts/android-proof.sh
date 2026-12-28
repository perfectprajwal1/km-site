#!/usr/bin/env bash
# Runs on the GitHub runner, with the emulator already booted by
# ReactiveCircus/android-emulator-runner. Pure adb: no LLM, no keys.
set -uo pipefail

OUT=android-proof.mp4
DEV=/sdcard/android-proof.mp4

# The runner image has no ffmpeg and no ffprobe, and the proof needs both: ffprobe for the
# stream facts, ffmpeg for the two still frames in the log.
if ! command -v ffprobe >/dev/null 2>&1; then
  echo "== installing ffmpeg"
  sudo apt-get update -qq >/dev/null 2>&1 || true
  sudo apt-get install -y -qq ffmpeg >/dev/null 2>&1 || echo "ffmpeg install failed"
fi
command -v ffprobe >/dev/null 2>&1 && echo "ffprobe present" || echo "ffprobe still missing"

echo "== device"
adb wait-for-device
adb shell getprop ro.build.version.release
adb shell wm size
adb shell wm density

echo "== packages"
for p in com.android.settings com.android.dialer com.android.calculator2 com.google.android.calculator com.android.contacts; do
  if adb shell pm list packages "$p" 2>/dev/null | grep -q "$p"; then echo "found $p"; else echo "missing $p"; fi
done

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

echo "== interaction 2: open the dialer and type a number"
# api-30 default has no calculator package, so the second interaction is the dialer, which
# AOSP does ship. tap_text presses the keypad by label; input text is the fallback that types
# into whatever field has focus.
adb shell am start -W -a android.intent.action.DIAL -d tel: >/dev/null 2>&1 || adb shell am start -W -a android.intent.action.DIAL >/dev/null 2>&1 || true
sleep 3
for d in 9 8 7; do python3 scripts/tap_text.py "$d" || true; sleep 1; done
adb shell input text 654 || true
sleep 2
adb shell input keyevent KEYCODE_BACK || true
sleep 1

echo "== stop recording"
# A file pulled while screenrecord is still writing has no moov atom, and that image has no
# pidof. Send SIGINT to the pid ps reports, then poll ps until it is gone; the 60 s time limit
# finalises the file on its own if the signal never lands.
adb shell 'for p in $(ps -A -o PID,NAME | grep screenrecord | awk "{print \$1}"); do kill -2 $p; done' 2>/dev/null || true
for i in $(seq 1 75); do
  if ! adb shell 'ps -A -o NAME' 2>/dev/null | grep -q screenrecord; then break; fi
  sleep 1
done
sleep 3
wait $REC_HOST_PID 2>/dev/null || true
sleep 2

echo "== pull"
adb pull "$DEV" "$OUT"
ls -l "$OUT"
for i in 1 2 3 4; do
  if ffprobe -v error -select_streams v:0 -show_entries stream=width,height "$OUT" >/dev/null 2>&1; then break; fi
  echo "== the file has no header yet, waiting 15 s and pulling again"
  sleep 15
  adb pull "$DEV" "$OUT" || true
done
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
