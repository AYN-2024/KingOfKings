#!/bin/bash
# Installs the app on the emulator, opens it, plays a few taps, and keeps screenshots + a recording.
# Taps are in screen pixels for a Pixel 6 (1080 x 2400, the page is 411 x 914 pt; 1 pt = 2.625 px).
set -x
mkdir -p shots
# let the fresh emulator settle, and keep system pop-ups out of the way of the taps
sleep 25
adb shell settings put secure immersive_mode_confirmations confirmed
adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS
adb shell input keyevent KEYCODE_HOME
sleep 5
adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS
adb install -r out/KingOfKings-TopView.apk
adb shell wm size; adb shell wm density
adb shell screenrecord --time-limit 75 --bit-rate 4000000 /sdcard/play.mp4 &
REC=$!
sleep 1
adb shell am start -W -n com.kingofkings.topview/.Main
sleep 8
adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS
sleep 1
adb exec-out screencap -p > shots/1-launch-help.png
adb shell input tap 955 462      # Close the help sheet
sleep 2
adb exec-out screencap -p > shots/2-battlefield.png
adb shell input tap 129 2331     # first card
sleep 1
adb shell input tap 362 2331     # second card
sleep 10
adb exec-out screencap -p > shots/3-units-built.png
adb shell input tap 541 1181     # tap ground (move order if something is selected)
sleep 15
adb exec-out screencap -p > shots/4-playing.png
sleep 30
adb exec-out screencap -p > shots/5-later.png
wait $REC
adb pull /sdcard/play.mp4 shots/emulator-play.mp4
adb shell dumpsys package com.kingofkings.topview | grep -E "versionName|versionCode" > shots/installed.txt
adb logcat -d | grep -iE "chromium|console|AndroidRuntime" | tail -60 > shots/log.txt
pidof_ok=$(adb shell pidof com.kingofkings.topview)
echo "app process: $pidof_ok" >> shots/installed.txt
test -n "$pidof_ok"
