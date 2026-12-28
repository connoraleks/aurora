#!/bin/bash
# Runs the trial on the emulator that's up and leaves pictures and measurements in out/.
set -uo pipefail
cd "$(dirname "$0")"; mkdir -p out; A=live.bookworms.trial
for k in window_animation_scale transition_animation_scale animator_duration_scale; do adb shell settings put global $k 0; done
adb shell settings put secure immersive_mode_confirmations confirmed; adb shell settings put global hide_error_dialogs 1; adb shell svc power stayon true; adb shell input keyevent 82
adb install -r -g app/build/outputs/apk/release/app-release.apk; adb logcat -G 8M; adb logcat -c
open() { adb shell am force-stop $A; adb shell am start -W -n $A/.MainActivity "$@" >/dev/null; }
wait_for() { for _ in $(seq 40); do adb logcat -d -s trial | grep -q "$1" && return; sleep 0.5; done; echo "never saw: $1"; }
shot() { adb exec-out screencap -p > "out/$1.png"; }
n=0; for t in paper sepia night; do for c in none 0.35 -0.35; do
  adb logcat -c; x=(); [ $c = none ] || x=(--ef curl $c --ef curlY 0.7); open --es theme $t --ei chapter 7 "${x[@]}"; wait_for "counted the whole book"; sleep 2; shot "$t-curl$c"
done; done
adb logcat -c; open --es book alice --es theme sepia --ei offset 9000 --ez bars true; wait_for "counted the whole book"; sleep 2; shot alice-bars
adb logcat -c; open --es theme paper --ei chapter 7; wait_for "counted the whole book"; sleep 2
read -r W H < <(adb shell wm size | grep -oE '[0-9]+x[0-9]+' | tail -1 | tr x ' ')
turns() { for _ in 1 2 3 4 5 6; do adb shell input tap $((W*9/10)) $((H/2)); sleep 1; done; for _ in 1 2; do adb shell input tap $((W/12)) $((H/2)); sleep 1; done
  for _ in 1 2 3; do adb shell input swipe $((W*9/10)) $((H*3/4)) $((W/6)) $((H*3/5)) 500; sleep 1.2; done; adb shell input swipe $((W/8)) $((H*3/4)) $((W*8/10)) $((H*3/4)) 400; sleep 1; }
turns; adb logcat -d -s trial > out/turns.txt; shot after-turns
# Forward and back over the same pages, quickly: every page has to have its picture.
adb logcat -c; for x in 90 90 90 90 8 8 8 8 8 8 90 90; do adb shell input tap $((W*x/100)) $((H/2)); sleep 0.4; done; sleep 2; adb logcat -d -s trial > out/quick.txt; shot after-quick
adb shell screenrecord --time-limit 14 --bit-rate 6000000 /sdcard/turn.mp4 & sleep 1; turns; wait; adb pull /sdcard/turn.mp4 out/ >/dev/null
for b in moby-dick alice; do adb logcat -c; open --es book $b --ei check 60; wait_for CHECK; for _ in $(seq 40); do adb logcat -d -s trial | grep -q CHECK && break; sleep 1; done; adb logcat -d -s trial | grep -E 'CHECK|isn.t|starts at|runs to|opens page' >> out/check.txt; done
adb shell appops set $A PROJECT_MEDIA allow
for p in all none; do adb logcat -c; adb shell am force-stop $A; adb shell am start -W -n $A/.SoundActivity --es auto $p >/dev/null; sleep 9; adb logcat -d -s trial > "out/sound-$p.txt"; shot "sound-$p"; adb logcat -d | grep -E "AndroidRuntime|MediaProjection" | tail -20 >> "out/sound-$p.txt"; done
adb shell getprop ro.build.version.release > out/phone.txt; adb shell wm size >> out/phone.txt; adb shell wm density >> out/phone.txt; adb logcat -d -b crash > out/crash.txt
cat out/*.txt | cut -c1-300
! grep -h -E 'NO PICTURE|CHECK .* [1-9][0-9]* wrong' out/*.txt && [ ! -s out/crash.txt ]
