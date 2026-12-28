#!/usr/bin/env bash
# Runs on the GitHub runner with the emulator already booted by
# ReactiveCircus/android-emulator-runner. Pure adb, no LLM, no keys.
#
# Take 3: same display (540x960), same 80 ms swipe-taps and pacing as take 2,
# which gave clean taps and 6.7 fps. The one change is the dialer: take 2's
# digits never landed because the Phone app opens on its Favourites tab with
# the keypad behind a floating button, so the digit labels were not on screen.
# type_number.py opens the keypad, prints the live UI tree so the key labels
# are visible in the log, taps the digits and then reads the number field back.
set -uo pipefail

OUT=android-proof.mp4
DEV=/sdcard/android-proof.mp4

echo "== device"
adb wait-for-device
adb shell getprop ro.build.version.release
adb shell wm size
adb shell wm density

echo "== display down to 540x960"
adb shell wm size 540x960
adb shell wm density 240
adb shell settings put global window_animation_scale 0 || true
adb shell settings put global transition_animation_scale 0 || true
adb shell settings put global animator_duration_scale 0 || true
sleep 3
adb shell wm size

echo "== home, unlocked"
adb shell input keyevent KEYCODE_WAKEUP || true
adb shell wm dismiss-keyguard || true
adb shell input keyevent KEYCODE_HOME || true
sleep 3

echo "== start recording"
adb shell rm -f "$DEV" || true
adb shell screenrecord --bit-rate 4000000 --time-limit 40 "$DEV" &
REC=$!
sleep 3

echo "== tap test: single tap on the home-screen Phone icon"
python3 scripts/tap_text.py Phone
sleep 3
if python3 scripts/tap_text.py --check-menu; then echo "TAP_TEST_CLEAN"; else echo "TAP_TEST_MENU_PRESENT"; fi
sleep 1

echo "== Settings, then scroll the list"
adb shell am start -W -a android.intent.action.MAIN -n com.android.settings/.Settings >/dev/null 2>&1 || true
sleep 3
adb shell input swipe 270 720 270 320 600 || true
sleep 2
adb shell input swipe 270 720 270 320 600 || true
sleep 2

echo "== Dialer, keypad, type 987 654"
python3 scripts/type_number.py 987654
sleep 1

echo "== stop recording"
adb shell pkill -INT screenrecord 2>/dev/null || true
sleep 3
wait $REC 2>/dev/null || true
sleep 2

echo "== pull"
adb pull "$DEV" "$OUT"
ls -l "$OUT"
if command -v ffprobe >/dev/null 2>&1; then
  ffprobe -v error -select_streams v:0 \
    -show_entries stream=width,height,avg_frame_rate,nb_frames:format=duration,size \
    -of default=noprint_wrappers=1 "$OUT" || true
else
  echo "ffprobe not on runner"
fi
