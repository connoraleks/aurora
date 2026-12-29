#!/bin/bash
# The iPhone check: builds the app with a phone's stack (Config/PhoneStack.xcconfig) and runs its
# tests on an iPhone Duo simulator. GitHub runs it on every pull request that touches ios/
# (.github/workflows/ios.yml) and the click-through on main (iphone-click.yml); it needs no keys and
# no signing, so it runs the same on any Mac.
#
#   ios/scripts/check.sh build        build the app and its tests
#   ios/scripts/check.sh test [...]   run them (extra arguments go to xcodebuild, e.g.
#                                     -only-testing:AuroraTests/StackUseTests)
#   ios/scripts/check.sh click [...]  use the app by tapping and typing (AuroraUITests); PART=2/5
#                                     does the second of five parts, SINCE=<commit> only the tests
#                                     whose own lines changed since that commit
#   ios/scripts/check.sh pictures     pictures of chosen screens on sample data, in $OUT/pictures
#   ios/scripts/check.sh reader       the reading engine's own tests, on the Mac itself
#   ios/scripts/check.sh prepare      only in a GitHub job, first: picks Xcode, and on Connor's Mac
#                                     makes a simulator for this job alone
#
# Env: OUT (where everything is written, default ios/build/check),
#      DEVICE (a simulator's name, default "iPhone Duo"), OS (its iOS, default the newest).
# Env for pictures, each a list with commas:
#      SCREENS (names from AuroraUITests/SampleScreens.swift, default all of them; "you:you-theme"
#        plays that ShowcaseDriver script first, to open a sheet; "reader::-readerChrome 0" adds
#        arguments for that picture alone),
#      THEMES (night, paper, or an app theme such as rain; default night),
#      FOLD (folded, unfolded, unfolded-tall for that turned upright; default folded. Unfolding
#        presses a button in Device Hub, so it takes over the pointer: for GitHub's Macs),
#      TEXT (normal, largest; default normal), PAGES (screenfuls down the page, default 1),
#      OPTIONS (more ShowcaseHarness arguments, with spaces, such as "-showcaseCovers").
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

# On Connor's Mac the whole job runs in a sandbox (mac-runner/sandbox.sb.in), and macOS won't start
# Xcode's and Swift's own ones inside it.
XCODE_INSIDE=() SWIFT_INSIDE=()
if [ "${CHECK_IN_SANDBOX:-}" = 1 ]; then
  XCODE_INSIDE=(-IDEPackageSupportDisableManifestSandbox=1 'OTHER_SWIFT_FLAGS=$(inherited) -disable-sandbox')
  SWIFT_INSIDE=(--disable-sandbox)
fi

app() {
  local scheme="$1"; shift
  xcodebuild "$@" -project Aurora.xcodeproj -scheme "$scheme" -configuration Debug \
    -destination "$DESTINATION" -xcconfig Config/PhoneStack.xcconfig \
    -derivedDataPath "$OUT/DerivedData" -clonedSourcePackagesDirPath "$OUT/SourcePackages" \
    -onlyUsePackageVersionsFromResolvedFile -skipPackagePluginValidation -skipMacroValidation \
    CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO ${XCODE_INSIDE[@]+"${XCODE_INSIDE[@]}"}
}

# Starts the simulator and waits until it has: a launch on one still starting up times out.
ready() {
  xcrun simctl list devices available -j | python3 -c '
import json, re, sys
name, os = sys.argv[1:]
version = lambda key: [int(n) for n in re.findall(r"\d+", key.split("iOS")[-1])]
found = [(version(key), d["udid"]) for key, ds in json.load(sys.stdin)["devices"].items() if "iOS" in key for d in ds if d["name"] == name]
if os != "latest": found = [f for f in found if f[0] == [int(n) for n in os.split(".")]]
print(max(found)[1] if found else "")' "${DEVICE:-iPhone Duo}" "${OS:-latest}" >"$OUT/simulator"
  [ -s "$OUT/simulator" ] || return 0
  xcrun simctl bootstatus "$(cat "$OUT/simulator")" -b >"$OUT/boot.log" 2>&1 || true
  # Or iOS may take what a test types for a hardware keyboard's, and from then on show only that
  # one's slim bar in place of its own keyboard.
  xcrun simctl spawn "$(cat "$OUT/simulator")" defaults write com.apple.keyboard.preferences AutomaticMinimizationEnabled -bool false >>"$OUT/boot.log" 2>&1 || true
}

# Folds or unfolds the simulator. Device Hub can take minutes to open, so it presses until it worked:
# unfolded, the outer screen (display 1) is black, which makes a tiny picture.
pose() {
  local size now
  ready
  open -a "$(xcode-select -p)/../Applications/DeviceHub.app"
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    sleep 20
    swift scripts/fold-simulator.swift "$1"
    sleep 5
    xcrun simctl io "$(cat "$OUT/simulator")" screenshot --display=1 "$OUT/outer.png" >/dev/null 2>&1 || continue
    size="$(stat -f %z "$OUT/outer.png")"
    if [ "$size" -lt 100000 ]; then now=unfolded; else now=folded; fi
    if [ "$now" = "$1" ]; then echo "The simulator is $1."; return 0; fi
  done
  echo "The simulator didn't get $1 (the outer screen's picture has ${size:-no} bytes)." >&2
  screencapture -x "$OUT/pictures/device-hub.png" || true
  return 1
}

# Turns the unfolded simulator upright.
turn() {
  for _ in 1 2 3; do
    swift scripts/fold-simulator.swift turned
    sleep 8
    xcrun simctl io "$(cat "$OUT/simulator")" screenshot --display=3 "$OUT/inner.png" >/dev/null 2>&1 || continue
    sips -g pixelWidth -g pixelHeight "$OUT/inner.png" | awk '/Width/ {w=$2} /Height/ {h=$2} END {exit !(h > w)}' && return 0
  done
  echo "The simulator didn't turn upright." >&2
  return 1
}

# The app's crashes since the simulator was made ready, on that simulator: a Mac can have others
# running. The runner's own don't count.
crash_reports() {
  find ~/Library/Logs/DiagnosticReports -name "Aurora-*.ips" -newer "$OUT/simulator" \
    -exec grep -l "$(cat "$OUT/simulator")" {} + 2>/dev/null || true
}

# What each failed test did last, with the screen it was on, and why the app closed if it crashed.
# The saved log has it all, but not everyone who looks into a failure can download that.
# A wait asks the same three things every second: said once, so the steps before it still fit.
last_steps() {
  awk '
    /^Test Case .* started/ { n = 0; said[0] = said[1] = said[2] = "" }
    { words = $0; sub(/^ *t = *[0-9.]+s */, "", words) }
    words != $0 && (words == said[0] || words == said[1] || words == said[2]) { next }
    { said[n % 3] = words; line[n++ % 25] = $0 }
    /error: -\[/ { print "Before it failed:"; for (i = (n > 25 ? n - 25 : 0); i < n; i++) print substr(line[i % 25], 1, 200) }
  ' "$OUT/$1.log"
  crash_reports | head -3 | while read -r report; do
    echo "Crash report $(basename "$report"):"
    tail -n +2 "$report" | python3 -c '
import json, sys
crash = json.load(sys.stdin)
print(crash.get("procLaunch"), crash.get("exception"), crash.get("termination"))
thread = next((t for t in crash.get("threads", []) if t.get("triggered")), {"frames": []})
for frame in thread["frames"][:25]: print("  ", frame.get("symbol", "?"), frame.get("sourceFile", ""), frame.get("sourceLine", ""))' || true
  done
}

# The tests to start once more, when the Mac and not our app is what failed: on a slow one Xcode
# sometimes can't start or stop an app at all. Prints nothing when any test failed for another
# reason or the app crashed; those stay failed.
mac_trouble() {
  local log="$OUT/$1.log" words='Failed to terminate com\.connoraleks\.aurora|Timed out while launching application via Xcode'
  # The click-through runner, an app of its own, can crash before it begins a test.
  if ! grep -q "^Test Case .* started" "$log"; then
    grep -q "AuroraUITests-Runner .*while preparing to run tests" "$log" && echo all
    return 0
  fi
  if crash_reports | grep -q . || grep "error: -\[" "$log" | grep -qvE "$words"; then return 0; fi
  sed -nE "s/^Test Case '-\[([A-Za-z]+)\.([A-Za-z]+) ([A-Za-z0-9_]+)\]' failed.*/-only-testing:\1\/\2\/\3/p" "$log" | sort -u
}

# Runs a scheme's tests; the results go to <name>.xcresult and their totals to <name>.json.
run() {
  local scheme="$1" name="$2" status=0 again; shift 2
  rm -f "$OUT/$name-first.log"
  tests "$scheme" "$name" "$@" || status=$?
  if [ $status != 0 ]; then
    last_steps "$name" || true
    again="$(mac_trouble "$name" || true)"
    if [ -n "$again" ]; then
      echo "The Mac couldn't start or stop the app, or the runner crashed. Once more: $again"
      cp "$OUT/$name.log" "$OUT/$name-first.log"
      status=0
      # shellcheck disable=SC2086 # one argument for each test
      if [ "$again" = all ]; then tests "$scheme" "$name" "$@" || status=$?; else tests "$scheme" "$name" "$@" $again || status=$?; fi
      [ $status = 0 ] || last_steps "$name" || true
    fi
  fi
  [ -d "$OUT/$name.xcresult" ] && xcrun xcresulttool get test-results summary --path "$OUT/$name.xcresult" >"$OUT/$name.json" || true
  return $status
}

tests() {
  local scheme="$1" name="$2"; shift 2
  rm -rf "$OUT/$name.xcresult"
  ready
  quietly "$name" app "$scheme" test-without-building -resultBundlePath "$OUT/$name.xcresult" -parallel-testing-enabled NO "$@"
}

# Part $1 of $2 of the click-through, as arguments for xcodebuild. The first is testEveryScreenOpens
# alone, which takes as long as ten others, and the rest are dealt out to the other parts.
part_of() {
  awk -v part="$1" -v of="$2" '
    /class [A-Za-z]+: XCTestCase/ { match($0, /[A-Za-z]+: XCTestCase/); class = substr($0, RSTART, RLENGTH - 12) }
    /^ *func test[A-Za-z0-9_]+\(/ && class != "PictureTests" {
      match($0, /test[A-Za-z0-9_]+/); test = substr($0, RSTART, RLENGTH)
      mine = test == "testEveryScreenOpens" ? 1 : 2 + dealt++ % (of - 1)
      if (mine == part) print "-only-testing:AuroraUITests/" class "/" test
    }' AuroraUITests/*.swift
}

# The click-through tests with a changed line since commit $1, as arguments for xcodebuild. A change to
# something they share isn't one test's, so that's left to the whole click-through.
changed_since() {
  local file=AuroraUITests/ClickThroughTests.swift
  { git diff -U0 "$1" -- $file | sed -nE 's/^@@ .* \+([0-9]+)(,([0-9]+))? @@.*/changed \1 \3/p'; cat $file; } | awk '
    !file && /^changed / { for (i = 0; i < ($3 == "" || $3 == 0 ? 1 : $3); i++) changed[$2 + i] = 1; next }
    { file = 1; line++ }
    /^ *func test[A-Za-z0-9_]+\(/ { match($0, /test[A-Za-z0-9_]+/); test = substr($0, RSTART, RLENGTH) }
    line in changed && test != "" && !(test in said) { said[test] = 1; print "-only-testing:AuroraUITests/ClickThroughTests/" test }
    /^    }$/ { test = "" }'
}

# Takes a picture of display $1 whenever PictureTests asks for one.
camera() {
  while sleep 0.2; do
    [ -f "$OUT/camera/ask" ] || continue
    xcrun simctl io "$(cat "$OUT/simulator")" screenshot --display="$1" "$OUT/camera/taking.png" >"$OUT/camera.log" 2>&1 &&
      mv "$OUT/camera/taking.png" "$OUT/camera/look.png" || true
    rm -f "$OUT/camera/ask"
  done
}

# A test that hangs fails by itself after 15 minutes, and the next one starts.
LIMIT=(-test-timeouts-enabled YES -default-test-execution-time-allowance 900)

case "${1:-}" in
  prepare)
    if [ "${RUNNER_ENVIRONMENT:-}" = github-hosted ]; then
      echo "DEVELOPER_DIR=/Applications/Xcode_27.2.app/Contents/Developer" >>"$GITHUB_ENV"
    else
      # Other work uses the Mac's "iPhone Duo". mac-runner/job-completed.sh deletes this one.
      own="GitHub check $GITHUB_RUN_ID"
      xcrun simctl create "$own" "iPhone Duo"
      echo "DEVICE=$own" >>"$GITHUB_ENV"
    fi
    ;;
  build)
    quietly build app Aurora build-for-testing
    quietly build-click app AuroraUITests build-for-testing
    # The whole point of this build, so make sure it took.
    size="$(otool -l "$OUT/DerivedData/Build/Products/Debug-iphonesimulator/Aurora.app/Aurora" | awk '/LC_MAIN/{m=1} m&&/stacksize/{print $2; exit}')"
    [ "$size" = "1032192" ] || { echo "The app was built with a stack of ${size:-?} bytes, not a phone's 1032192." >&2; exit 1; }
    echo "Built, with a phone's 1008 KB stack."
    ;;
  test) shift; run Aurora Tests "${LIMIT[@]}" "$@" ;;
  click)
    shift; status=0 only=""
    if [ -n "${PART:-}" ]; then only="$(part_of "${PART%/*}" "${PART#*/}")"; fi
    if [ -n "${SINCE:-}" ]; then
      only="$(changed_since "$SINCE")"
      [ -n "$only" ] || { echo "None of these tests changed."; exit 0; }
      echo "$only"
    fi
    # shellcheck disable=SC2086 # one argument for each test
    run AuroraUITests Clicks -skip-testing:AuroraUITests/PictureTests "${LIMIT[@]}" $only "$@" || status=$?
    # How long each one took: this is the slowest part of the check.
    grep -ohE "ClickThroughTests [a-zA-Z]+\]' (passed|failed) \([0-9.]+ seconds\)" "$OUT"/Clicks*.log | sed "s/ClickThroughTests //; s/\]'//" || true
    grep -h "^Launched again for" "$OUT"/Clicks*.log || true
    exit $status
    ;;
  pictures)
    # xcodebuild hands a TEST_RUNNER_ setting to the tests without the prefix.
    export TEST_RUNNER_PICTURES_SCREENS="${SCREENS:-}" TEST_RUNNER_PICTURES_THEMES="${THEMES:-}" TEST_RUNNER_PICTURES_TEXT="${TEXT:-}"
    export TEST_RUNNER_PICTURES_PAGES="${PAGES:-}" TEST_RUNNER_PICTURES_OPTIONS="${OPTIONS:-}"
    export TEST_RUNNER_PICTURES_OUT="$OUT"
    status=0 posed=folded # the simulator starts folded
    rm -rf "$OUT/pictures" "$OUT/camera"; mkdir "$OUT/pictures" "$OUT/camera"
    for fold in $(tr ',' ' ' <<<"${FOLD:-folded}"); do
      if [ "${fold%-tall}" != "$posed" ]; then
        pose "${fold%-tall}" || { status=1; continue; }
        posed="${fold%-tall}"
      fi
      if [ "$fold" = unfolded-tall ]; then turn || status=1; fi
      # The Duo's outer screen is display 1, the inner one 3. Only the one in use is lit.
      if [ "$posed" = unfolded ]; then camera 3 & else camera 1 & fi
      export TEST_RUNNER_PICTURES_FOLD="$fold"
      run AuroraUITests "Pictures-$fold" -only-testing:AuroraUITests/PictureTests || status=$?
      kill %% && wait %% 2>/dev/null || true
      # Started again, it's folded and the right way up.
      if [ "$fold" = unfolded-tall ]; then xcrun simctl shutdown "$(cat "$OUT/simulator")"; posed=folded; fi
    done
    ls "$OUT/pictures"
    exit $status
    ;;
  reader)
    quietly reader swift test --package-path Packages/ReaderKit ${SWIFT_INSIDE[@]+"${SWIFT_INSIDE[@]}"}
    grep -E "Executed [0-9]+ tests" "$OUT/reader.log" | tail -1
    ;;
  *) awk 'NR > 1 { if (!/^#/) exit; print }' scripts/check.sh; exit 2 ;;
esac
