#!/bin/bash
# After each job on the Mac: its simulator and everything it built go.
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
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
