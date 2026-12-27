#!/bin/bash
# After each job on the Mac: what it left running goes, then its simulator and all it built.
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
set +e

# A stopped job leaves xcodebuild running: the runner can't tell that Apple's programs are the job's.
# They are in its process group, with the runner itself, which started this script.
keep=" " pid=$$
while [ "${pid:-1}" -gt 1 ]; do
  keep="$keep$pid "
  pid="$(ps -o ppid= -p "$pid" | tr -d ' ')"
done
for pid in $(pgrep -g 0); do
  case "$keep" in *" $pid "*) ;; *) kill -9 "$pid" 2>/dev/null ;; esac
done

xcrun simctl list devices -j | /usr/bin/python3 -I -c '
import json, sys
for devices in json.load(sys.stdin)["devices"].values():
    for device in devices:
        if device["name"].startswith("GitHub check"): print(device["udid"])' | while read -r simulator; do
  xcrun simctl shutdown "$simulator" 2>/dev/null
  xcrun simctl delete "$simulator"
done
[ -n "$GITHUB_WORKSPACE" ] && rm -rf "$GITHUB_WORKSPACE/ios/build"
echo "$(df -g /System/Volumes/Data | awk 'END { print $4 }') GB free."
