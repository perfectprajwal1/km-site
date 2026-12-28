#!/usr/bin/env bash
# Runs on the GitHub runner with the emulator already booted by
# ReactiveCircus/android-emulator-runner. Pure adb, no LLM, no keys.
#
# Take 2 changes, both aimed at the two defects seen in take 1:
#  - taps are sent as `input swipe x y x y 80`, i.e. a press held for exactly
#    80 ms. A plain `input tap` on a slow emulator can stretch the gap between
#    the down and the up into a long press, which is what popped the menus.
#  - the display is set to 540x960 before recording, so screenrecord captures
#    native pixels with no scaling and the software renderer has ~4.5x fewer
#    pixels to push. Every screen change gets a settle pause, and no more than
#    one action is issued per 1.5-2 s.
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
adb shell screenrecord --bit-rate 4000000 --time-limit 45 "$DEV" &
REC=$!
sleep 3

echo "== tap test: single tap on the home-screen Phone icon"
python3 scripts/tap_text.py Phone
sleep 3
if python3 scripts/tap_text.py --check-menu; then echo "TAP_TEST_CLEAN"; else echo "TAP_TEST_MENU_PRESENT"; fi
adb shell input keyevent KEYCODE_HOME || true
sleep 2

echo "== Settings, then scroll the list"
adb shell am start -W -a android.intent.action.MAIN -n com.android.settings/.Settings >/dev/null 2>&1 || true
sleep 3
adb shell input swipe 270 720 270 320 600 || true
sleep 2
adb shell input swipe 270 720 270 320 600 || true
sleep 2

echo "== Dialer, then type 987 654"
adb shell monkey -p com.android.dialer -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 \
  || adb shell am start -a android.intent.action.DIAL >/dev/null 2>&1 || true
sleep 3
python3 scripts/tap_text.py 9 8 7 6 5 4 --gap 1.4
sleep 2
if python3 scripts/tap_text.py --check-menu; then echo "DIALER_CLEAN"; else echo "DIALER_MENU_PRESENT"; fi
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
