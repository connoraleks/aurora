#!/bin/sh
# Draws the Book and stats, Cover and Bookshelf widgets at every size, and every widget side by side in a few app
# themes, into PNGs (default: /tmp/aurora-widget-previews), without Xcode's canvas or a phone. Compiles the widget extension's own sources with
# scripts/WidgetPreviews.swift into a small tool and runs it on a simulator.
#
#   ios/scripts/render-widgets.sh [output folder]
set -eu
cd "$(dirname "$0")/.."

OUT="${1:-/tmp/aurora-widget-previews}"
BUILD="$(mktemp -d)"
SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)"
PLATFORM="$(xcrun --sdk iphonesimulator --show-sdk-platform-path)"

# A booted simulator if there is one, else boot the first available iPhone.
UDID="$(xcrun simctl list devices booted | grep -oE '[0-9A-F]{8}-[0-9A-F-]{27}' | head -1 || true)"
if [ -z "$UDID" ]; then
  UDID="$(xcrun simctl list devices available | grep 'iPhone' | grep -oE '[0-9A-F]{8}-[0-9A-F-]{27}' | head -1)"
  xcrun simctl bootstatus "$UDID" -b
fi

# Everything in the extension except its @main bundle.
SOURCES="$(ls Shared/*.swift AuroraWidgets/*.swift | grep -v AuroraWidgetsBundle.swift)"
# shellcheck disable=SC2086
xcrun --sdk iphonesimulator swiftc -parse-as-library -Onone -D DEBUG \
  -target "$(uname -m)-apple-ios17.0-simulator" -sdk "$SDK" \
  -plugin-path "$PLATFORM/Developer/usr/lib/swift/host/plugins" \
  $SOURCES scripts/WidgetPreviews.swift scripts/CoverWidgetPreviews.swift scripts/WidgetThemeSheets.swift -o "$BUILD/widget-previews"

mkdir -p "$OUT"
xcrun simctl spawn "$UDID" "$BUILD/widget-previews" "$OUT" "$PWD/Aurora/Resources/Fonts"
rm -rf "$BUILD" "$OUT/covers"
echo "$OUT"
