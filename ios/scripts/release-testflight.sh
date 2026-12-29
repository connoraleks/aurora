#!/bin/bash
# Build the iPhone app from main, upload it to App Store Connect and hand it to testers.
#
#   ios/scripts/release-testflight.sh                 # build, upload, internal + external testers
#   ios/scripts/release-testflight.sh --internal-only # skip external groups and Beta App Review
#   ios/scripts/release-testflight.sh --dry-run       # check credentials and show what would happen
#   ios/scripts/release-testflight.sh --notes "..."   # write "What to Test" yourself
#   ios/scripts/release-testflight.sh --since <ref>   # notes from merged PRs since <ref>
#   ios/scripts/release-testflight.sh --distribute-only <build> # build already uploaded (e.g. by
#                                                     # Organizer): just do the TestFlight steps
#   ios/scripts/release-testflight.sh --commit <sha>  # build this commit of main, the one that was
#                                                     # tested, although main has moved on
#   ios/scripts/release-testflight.sh --whats-new     # just draft an in-app "What's new" entry
#   ios/scripts/release-testflight.sh --symbols <archive> # just send Sentry an archive's symbols
#
# The in-app "What's new" sheet (src/domain/whats-new/) shows a release only to builds made
# after it went live, so each build gets AURORA_SOURCE_DATE (its commit's time) in Info.plist.
# When merged PRs aren't covered by an entry yet, this prints a draft to trim and add.
#
# "What to Test" is written from the pull requests merged since the last build this script
# uploaded (it tags each one testflight/<version>-<build> and pushes the tag).
#
# One-time setup, in ~/.appstoreconnect/aurora.env (all optional, defaults shown):
#   ASC_KEY_ID=TL75U299P7
#   ASC_ISSUER_ID=deade9e5-fd9f-49d3-9df2-35494fd4b14b
#   ASC_KEY_PATH=~/.appstoreconnect/private_keys/AuthKey_$ASC_KEY_ID.p8
# The key must have the Admin role: Xcode's cloud signing (no distribution certificate on the
# Mac) refuses any other role.
#
# Crash reports reach Sentry as numbers. Each build's symbols (its dSYMs, kept in the archive)
# turn them into names and lines, so they are sent there after archiving. One-time setup, which
# opens a page to approve and stores the sign-in in ~/.config/sentry (never in this repository):
#   npx -y sentry@4.9.0 auth login --scope project:read --scope org:read --scope project:releases
# Not signed in, the release goes on and says how to send them later.
set -euo pipefail

DRY_RUN=0; INTERNAL_ONLY=0; NOTES=""; SINCE=""; ONLY_COMMIT=""; DISTRIBUTE_ONLY=""; WHATS_NEW_ONLY=0; SYMBOLS_ONLY=""
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    --whats-new) WHATS_NEW_ONLY=1 ;;
    --internal-only) INTERNAL_ONLY=1 ;;
    --notes) NOTES="$2"; shift ;;
    --since) SINCE="$2"; shift ;;
    --commit) ONLY_COMMIT="$2"; shift ;;
    --distribute-only) DISTRIBUTE_ONLY="$2"; shift ;;
    --symbols) SYMBOLS_ONLY="$2"; shift ;;
    -h|--help) sed -n '2,34p' "$0"; exit 0 ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
  shift
done

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$SCRIPT_DIR/../.." && pwd)"

# Credentials
[ -f "$HOME/.appstoreconnect/aurora.env" ] && . "$HOME/.appstoreconnect/aurora.env"
export ASC_KEY_ID="${ASC_KEY_ID:-TL75U299P7}"
export ASC_ISSUER_ID="${ASC_ISSUER_ID:-deade9e5-fd9f-49d3-9df2-35494fd4b14b}"
export ASC_KEY_PATH="${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_$ASC_KEY_ID.p8}"
export ASC_APP_ID="${ASC_APP_ID:-6845326440}"
TEAM_ID="${TEAM_ID:-Y2Y36HTY46}"
asc() { xcrun swift "$SCRIPT_DIR/asc.swift" "$@"; }

# Sends an archive's symbols to Sentry. Sending the same ones twice does no harm.
send_symbols() {
  echo "==> Sending symbols to Sentry, so its crash reports can be read"
  if [ ! -d "$1/dSYMs" ]; then echo "    No dSYMs folder in $1" >&2; return 1; fi
  DO_NOT_TRACK=1 npx -y sentry@4.9.0 debug-files upload connor-aleksandrowicz/bookworms-ios "$1/dSYMs" --type dsym --wait
}
if [ -n "$SYMBOLS_ONLY" ]; then send_symbols "$SYMBOLS_ONLY"; exit; fi

if [ "$WHATS_NEW_ONLY" = 0 ]; then
  [ -f "$ASC_KEY_PATH" ] || { echo "No App Store Connect API key at $ASC_KEY_PATH" >&2; exit 1; }
  echo "==> Checking App Store Connect access (key $ASC_KEY_ID)"
  asc info
fi

# Source: always a clean checkout of a commit on main, so local edits never ship by accident.
git -C "$REPO" fetch --quiet origin main --tags
# Pinned: main can move while we build.
COMMIT="$(git -C "$REPO" rev-parse --verify "${ONLY_COMMIT:-origin/main}^{commit}")"
git -C "$REPO" merge-base --is-ancestor "$COMMIT" origin/main || { echo "$ONLY_COMMIT isn't on main" >&2; exit 1; }
SHA="${COMMIT:0:7}"
VERSION="$(git -C "$REPO" show "$COMMIT:ios/Aurora.xcodeproj/project.pbxproj" \
  | sed -n 's/.*MARKETING_VERSION = \(.*\);/\1/p' | head -1)"

# What to Test
NOTES_FILE="$(mktemp)"
if [ -n "$NOTES" ]; then
  printf '%s\n' "$NOTES" > "$NOTES_FILE"
else
  if [ -z "$SINCE" ]; then
    SINCE="$(git -C "$REPO" tag --list 'testflight/*' --sort=-creatordate | head -1)"
  fi
  RANGE="${SINCE:+$SINCE..}$COMMIT"
  LIMIT=40; [ -z "$SINCE" ] && LIMIT=15  # no earlier tag: just the latest changes
  {
    echo "What's new in this build:"
    # One line per merged PR: its title (the merge commit's body), or else the PR's last commit.
    git -C "$REPO" log --first-parent --format='%H' "$RANGE" | head -"$LIMIT" | while read -r c; do
      subject="$(git -C "$REPO" log -1 --format=%s "$c")"
      if [[ "$subject" =~ ^Merge\ pull\ request\ \#([0-9]+) ]]; then
        title="$(git -C "$REPO" log -1 --format=%b "$c" | sed -n '/./{p;q;}')"
        [ -n "$title" ] || title="$(git -C "$REPO" log -1 --no-merges --format=%s "$c^2")"
        echo "- $title (#${BASH_REMATCH[1]})"
      elif [[ "$subject" != Merge* ]]; then
        echo "- $subject"
      fi
    done
    echo
    echo "Something off? Take a screenshot in the app to send feedback through TestFlight."
  } > "$NOTES_FILE"
fi
echo "==> What to Test:"; sed 's/^/    /' "$NOTES_FILE"

# In-app "What's new": is there an entry for what merged since the newest one went live?
WHATS_NEW_DIR="src/domain/whats-new"
LIVE_TIMES="$(git -C "$REPO" grep -h 'liveAt: "' "$COMMIT" -- "$WHATS_NEW_DIR" 2>/dev/null | sed -n 's/.*liveAt: "\(.*\)".*/\1/p' | sort || true)"
LAST_LIVE="$(tail -1 <<< "$LIVE_TIMES")"
UNCOVERED="$(git -C "$REPO" log --first-parent --format='%H' ${LAST_LIVE:+--since="$LAST_LIVE"} "$COMMIT" | head -15 | while read -r c; do
  subject="$(git -C "$REPO" log -1 --format=%s "$c")"
  if [[ "$subject" =~ ^Merge\ pull\ request\ \#([0-9]+) ]]; then
    title="$(git -C "$REPO" log -1 --format=%b "$c" | sed -n '/./{p;q;}')"
    [ -n "$title" ] || title="$(git -C "$REPO" log -1 --no-merges --format=%s "$c^2")"
    echo "$title (#${BASH_REMATCH[1]})"
  fi
done || true)"
if [ -n "$UNCOVERED" ]; then
  echo "==> No in-app \"What's new\" entry covers these yet. If any are big, add a file for them:"
  echo "    $WHATS_NEW_DIR/$(date -u +%Y-%m-%d)-<what it is about>.ts (3-6 highlights; leave fixes out). Draft:"
  echo "    import type { WhatsNewEntry } from \"../whats-new\";"
  echo
  echo "    export default {"
  echo "      liveAt: \"$(TZ=UTC git -C "$REPO" log -1 --date=format-local:%Y-%m-%dT%H:%M:%SZ --format=%cd "$COMMIT")\","
  echo "      items: ["
  while IFS= read -r line; do
    printf '        // %s\n        { title: "", how: "", icon: "star", action: { label: "", to: "home" }, feature: "" },\n' "$line"
  done <<< "$UNCOVERED"
  echo "      ],"
  echo "    } satisfies WhatsNewEntry;"
fi
# An entry dated after this commit would never show in this build: the app only shows what
# went live before its code was taken (AURORA_SOURCE_DATE below). That is a placeholder time
# left in, so stop here rather than ship a build that hides its own features.
BUILT_AT="$(TZ=UTC git -C "$REPO" log -1 --date=format-local:%Y-%m-%dT%H:%M:%SZ --format=%cd "$COMMIT")"
AHEAD="$(awk -v built="$BUILT_AT" '$0 > built' <<< "$LIVE_TIMES")"
if [ -n "$AHEAD" ]; then
  echo "==> $WHATS_NEW_DIR has entries dated after this commit ($BUILT_AT), so this build would never show them:"
  echo "$AHEAD" | sed 's/^/      liveAt: /'
  echo "    Set each liveAt to when its pull request merged, merge that, and run this again."
  [ "$DRY_RUN" = 1 ] || [ "$WHATS_NEW_ONLY" = 1 ] || exit 1
fi
[ "$WHATS_NEW_ONLY" = 1 ] && exit 0

if [ -n "$DISTRIBUTE_ONLY" ]; then
  if [ "$DRY_RUN" = 1 ]; then echo "(dry run: would distribute build $DISTRIBUTE_ONLY)"; exit 0; fi
  asc distribute --build "$DISTRIBUTE_ONLY" --version "$VERSION" --notes-file "$NOTES_FILE" \
    $([ "$INTERNAL_ONLY" = 1 ] && echo --internal-only)
  exit 0
fi

BUILD="$(asc next-build-number)"
echo "==> Version $VERSION, build $BUILD, from main $SHA"
if [ "$DRY_RUN" = 1 ]; then
  echo "(dry run: stopping before archive, upload and distribution)"
  exit 0
fi

# Clean worktree of that commit with the Mac's secrets (Supabase key, entitlements, team).
WORK="$(mktemp -d /tmp/aurora-release.XXXXXX)"
git -C "$REPO" worktree add --quiet --detach "$WORK/src" "$COMMIT"
trap 'git -C "$REPO" worktree remove --force "$WORK/src" >/dev/null 2>&1 || true' EXIT
cp "$REPO/ios/Config/Secrets.xcconfig" "$WORK/src/ios/Config/Secrets.xcconfig"

AUTH=(-allowProvisioningUpdates -authenticationKeyPath "$ASC_KEY_PATH"
      -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")

# Archive where Xcode's Organizer can see it, so a failed upload can still be sent by hand.
ARCHIVES="$HOME/Library/Developer/Xcode/Archives/$(date +%Y-%m-%d)"
mkdir -p "$ARCHIVES"
ARCHIVE="$ARCHIVES/Book Worms $VERSION ($BUILD) $SHA.xcarchive"

echo "==> Archiving (a few minutes)"
xcodebuild archive -quiet \
  -project "$WORK/src/ios/Aurora.xcodeproj" -scheme Aurora -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$ARCHIVE" \
  "${AUTH[@]}" CURRENT_PROJECT_VERSION="$BUILD" DEVELOPMENT_TEAM="$TEAM_ID" \
  AURORA_SOURCE_DATE="$(git -C "$REPO" log -1 --format=%ct "$COMMIT")"

if ! send_symbols "$ARCHIVE"; then
  SYMBOLS_LATER=1
fi

cat > "$WORK/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>uploadSymbols</key><true/>
  <key>testFlightInternalTestingOnly</key><false/>
</dict></plist>
PLIST

echo "==> Uploading to App Store Connect"
if ! xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$WORK/export" \
     -exportOptionsPlist "$WORK/ExportOptions.plist" "${AUTH[@]}"; then
  echo "Upload failed. The archive is in Xcode's Organizer: Distribute App -> TestFlight & App Store," >&2
  echo "then run: ios/scripts/release-testflight.sh --distribute-only $BUILD" >&2
  exit 1
fi

TAG="testflight/$VERSION-$BUILD"
git -C "$REPO" tag "$TAG" "$COMMIT"
git -C "$REPO" push --quiet origin "$TAG" || echo "(couldn't push tag $TAG; kept it locally)"

echo "==> Handing build $BUILD to TestFlight testers"
asc distribute --build "$BUILD" --version "$VERSION" --notes-file "$NOTES_FILE" \
  $([ "$INTERNAL_ONLY" = 1 ] && echo --internal-only)

if [ "${SYMBOLS_LATER:-0}" = 1 ]; then
  echo "==> NOT DONE: Sentry didn't get this build's symbols, so its crash reports can't be read yet."
  echo "    Sign in (npx -y sentry@4.9.0 auth login), then run:"
  echo "    ios/scripts/release-testflight.sh --symbols \"$ARCHIVE\""
fi
