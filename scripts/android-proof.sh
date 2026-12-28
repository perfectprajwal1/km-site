#!/usr/bin/env bash
# Runs on the GitHub runner, with the emulator already booted by
# ReactiveCircus/android-emulator-runner. Pure adb: no LLM, no keys.
#
# The numbers that prove the recording are also written to $GITHUB_STEP_SUMMARY, which renders
# on the public run page, so they can be read without the job log.
set -uo pipefail

OUT=android-proof.mp4
DEV=/sdcard/android-proof.mp4
NOTES=/tmp/proof-notes.txt
: > "$NOTES"

note() { echo "$@" | tee -a "$NOTES"; }

# The runner image has no ffmpeg and no ffprobe, and the proof needs both: ffprobe for the
# stream facts, ffmpeg for the two still frames in the log.
if ! command -v ffprobe >/dev/null 2>&1; then
  note "== installing ffmpeg"
  sudo apt-get update -qq >/dev/null 2>&1 || true
  sudo apt-get install -y -qq ffmpeg >/dev/null 2>&1 || note "ffmpeg install failed"
fi
command -v ffprobe >/dev/null 2>&1 && note "ffprobe present" || note "ffprobe still missing"

note "== device"
adb wait-for-device
note "release: $(adb shell getprop ro.build.version.release | tr -d '\r')"
note "wm size: $(adb shell wm size | tr -d '\r')"
note "wm density: $(adb shell wm density | tr -d '\r')"

# The default skin is 320x640, which is too small to read a tutorial in. Put the display at a
# phone-sized frame before recording; screenrecord follows the display size.
adb shell wm size 720x1280 || true
adb shell wm density 320 || true
sleep 2
note "wm size now: $(adb shell wm size | tr -d '\r')"
note "wm density now: $(adb shell wm density | tr -d '\r')"

note "== packages"
for p in com.android.settings com.android.dialer com.android.calculator2 com.google.android.calculator com.android.contacts; do
  if adb shell pm list packages "$p" 2>/dev/null | grep -q "$p"; then note "found $p"; else note "missing $p"; fi
done

# Unlock / dismiss keyguard so the recording shows the launcher, not a lock screen.
adb shell input keyevent KEYCODE_WAKEUP || true
adb shell input keyevent 82 || true
adb shell wm dismiss-keyguard || true
sleep 2

# No signals anywhere: the recorder stops itself at its own time limit and finalises the mp4,
# and the host-side adb process returns only then. 25 s is the whole recording, so the two
# interactions are kept tight to fit inside it.
LIMIT=25
note "== start recording, time limit ${LIMIT}s"
adb shell rm -f "$DEV" || true
adb shell screenrecord --bit-rate 8000000 --time-limit "$LIMIT" "$DEV" &
REC_HOST_PID=$!
sleep 2

note "== interaction 1: open Settings and scroll"
adb shell am start -W -a android.intent.action.MAIN -n com.android.settings/.Settings >/dev/null 2>&1 || true
sleep 1
adb shell input swipe 540 1600 540 500 300 || true
sleep 1
adb shell input swipe 540 1600 540 500 300 || true
sleep 1
adb shell input keyevent KEYCODE_BACK || true
sleep 1

note "== interaction 2: open the dialer and type a number"
adb shell am start -W -a android.intent.action.DIAL -d tel: >/dev/null 2>&1 || adb shell am start -W -a android.intent.action.DIAL >/dev/null 2>&1 || true
sleep 2
for d in 9 8 7; do python3 scripts/tap_text.py "$d" 2>&1 | tee -a "$NOTES" || true; sleep 0.7; done
adb shell input text 654 >/dev/null 2>&1 || true
note "typed 654 through input text"
sleep 1
adb shell input keyevent KEYCODE_BACK || true

note "== waiting for the recorder to finalise"
wait $REC_HOST_PID 2>/dev/null || true
sleep 2

note "== pull"
adb pull "$DEV" "$OUT" 2>&1 | tail -2 | tee -a "$NOTES"
ls -l "$OUT" | tee -a "$NOTES"
for i in 1 2 3 4; do
  if ffprobe -v error -select_streams v:0 -show_entries stream=width,height "$OUT" >/dev/null 2>&1; then break; fi
  note "== the file has no header yet, waiting 15 s and pulling again"
  sleep 15
  adb pull "$DEV" "$OUT" >/dev/null 2>&1 || true
done
if command -v ffprobe >/dev/null 2>&1; then
  ffprobe -v error -select_streams v:0 \
    -show_entries stream=width,height,r_frame_rate,avg_frame_rate,nb_frames:format=duration \
    -of default=noprint_wrappers=1 "$OUT" 2>&1 | tee -a "$NOTES" || true
else
  note "ffprobe not on runner; inspect the artifact locally"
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

if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  {
    echo "## Android emulator proof"
    echo
    echo '```'
    cat "$NOTES"
    echo '```'
  } >> "$GITHUB_STEP_SUMMARY"
fi
