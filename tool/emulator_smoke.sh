#!/usr/bin/env bash
# Installs the APK on the running emulator, opens the app, and fails if it
# crashes or closes. Saves a screenshot and the log next to the build output.
set -u
APK=$(ls $1 | head -1)
OUT=$2
PKG=id.uwais.secondbrain
adb install -r "$APK" || exit 1
adb logcat -c
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1
sleep 25
adb exec-out screencap -p > "$OUT/android-screenshot-1.png"
PID=$(adb shell pidof $PKG | tr -d '\r')
adb logcat -d > "$OUT/android-logcat.txt"
if [ -z "$PID" ]; then echo "App is not running after launch"; grep -E "FATAL|AndroidRuntime" "$OUT/android-logcat.txt" | head -40; exit 1; fi
if grep -q "FATAL EXCEPTION" "$OUT/android-logcat.txt"; then echo "Crash found"; grep -A20 "FATAL EXCEPTION" "$OUT/android-logcat.txt" | head -40; exit 1; fi
# Open the create menu (tap near the floating button) and the AI tab to exercise navigation.
SIZE=$(adb shell wm size | sed 's/.*: //' | tr -d '\r'); W=${SIZE%x*}; H=${SIZE#*x}
adb shell input tap $((W*4/5)) $((H*8/10)); sleep 3
adb exec-out screencap -p > "$OUT/android-screenshot-2.png"
adb shell input keyevent KEYCODE_BACK; sleep 1
adb shell input tap $((W*7/10)) $((H*96/100)); sleep 3
adb exec-out screencap -p > "$OUT/android-screenshot-3.png"
adb logcat -d > "$OUT/android-logcat.txt"
if grep -q "FATAL EXCEPTION" "$OUT/android-logcat.txt"; then echo "Crash found"; grep -A20 "FATAL EXCEPTION" "$OUT/android-logcat.txt" | head -40; exit 1; fi
PID=$(adb shell pidof $PKG | tr -d '\r')
[ -n "$PID" ] || { echo "App closed during navigation"; exit 1; }
grep -E "flutter|E/flutter" "$OUT/android-logcat.txt" | grep -iE "error|exception" | head -20 || true
echo "Emulator smoke test passed (pid $PID)"
