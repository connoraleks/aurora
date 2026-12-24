#!/bin/bash
# The iPhone check: builds the app with a phone's stack (Config/PhoneStack.xcconfig) and runs its
# tests on an iPhone Duo simulator. GitHub runs it on every pull request that touches ios/
# (.github/workflows/ios.yml); it needs no keys and no signing, so it runs the same on any Mac.
#
#   ios/scripts/check.sh build        build the app and its tests
#   ios/scripts/check.sh test [...]   run them (extra arguments go to xcodebuild, e.g.
#                                     -only-testing:AuroraTests/StackUseTests)
#   ios/scripts/check.sh reader       the reading engine's own tests, on the Mac itself
#
# Env: OUT (where everything is written, default ios/build/check),
#      DEVICE (a simulator's name, default "iPhone Duo"), OS (its iOS, default the newest).
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="${OUT:-$PWD/build/check}"
DESTINATION="platform=iOS Simulator,name=${DEVICE:-iPhone Duo},OS=${OS:-latest}"
mkdir -p "$OUT"

# Everything goes to a log; only what went wrong and the totals are shown.
quietly() {
  local log="$OUT/$1.log"; shift
  if "$@" >"$log" 2>&1; then return 0; fi
  echo "Failed. From $log:" >&2
  grep -E "error:|fatal|Fatal|crash|Crash|\*\* .* \*\*|Testing failed|Undefined symbol|failed with exit" "$log" | sort -u | head -60 >&2 || true
  tail -25 "$log" >&2
  return 1
}

app() {
  xcodebuild "$@" -project Aurora.xcodeproj -scheme Aurora -configuration Debug \
    -destination "$DESTINATION" -xcconfig Config/PhoneStack.xcconfig \
    -derivedDataPath "$OUT/DerivedData" -clonedSourcePackagesDirPath "$OUT/SourcePackages" \
    -onlyUsePackageVersionsFromResolvedFile -skipPackagePluginValidation -skipMacroValidation \
    CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO
}

case "${1:-}" in
  build)
    quietly build app build-for-testing
    # The whole point of this build, so make sure it took.
    size="$(otool -l "$OUT/DerivedData/Build/Products/Debug-iphonesimulator/Aurora.app/Aurora" | awk '/LC_MAIN/{m=1} m&&/stacksize/{print $2; exit}')"
    [ "$size" = "1032192" ] || { echo "The app was built with a stack of ${size:-?} bytes, not a phone's 1032192." >&2; exit 1; }
    echo "Built, with a phone's 1008 KB stack."
    ;;
  test)
    shift
    rm -rf "$OUT/Tests.xcresult"
    status=0
    quietly test app test-without-building -resultBundlePath "$OUT/Tests.xcresult" -parallel-testing-enabled NO "$@" || status=$?
    [ -d "$OUT/Tests.xcresult" ] && xcrun xcresulttool get test-results summary --path "$OUT/Tests.xcresult" >"$OUT/summary.json" || true
    exit $status
    ;;
  reader)
    quietly reader swift test --package-path Packages/ReaderKit
    grep -E "Executed [0-9]+ tests" "$OUT/reader.log" | tail -1
    ;;
  *) sed -n '2,15p' "$0"; exit 2 ;;
esac
