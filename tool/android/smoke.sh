#!/usr/bin/env bash
set -euo pipefail
apk=$1
package=id.alumniconnect.alumni_connect
adb wait-for-device
adb install -r "$apk"
adb shell pm grant "$package" android.permission.POST_NOTIFICATIONS
adb shell am start -W -n "$package/.MainActivity"
for attempt in $(seq 1 12); do
  if adb shell uiautomator dump /sdcard/alumni-window.xml >/dev/null 2>&1; then
    if adb exec-out cat /sdcard/alumni-window.xml | grep -F 'Masuk ke FAM FAALUJA'; then
      adb shell dumpsys notification | grep 'fam_activity' >/dev/null
      exit 0
    fi
  fi
  sleep 2
done
echo "The release APK did not show the login screen on the Android emulator." >&2
exit 1
