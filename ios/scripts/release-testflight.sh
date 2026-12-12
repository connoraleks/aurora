#!/bin/bash
# Build the iPhone app from origin/main, upload it to App Store Connect and hand it to testers.
#
#   ios/scripts/release-testflight.sh                 # build, upload, internal + external testers
#   ios/scripts/release-testflight.sh --internal-only # skip external groups and Beta App Review
#   ios/scripts/release-testflight.sh --dry-run       # check credentials and show what would happen
#   ios/scripts/release-testflight.sh --notes "..."   # write "What to Test" yourself
#   ios/scripts/release-testflight.sh --since <ref>   # notes from merged PRs since <ref>
#   ios/scripts/release-testflight.sh --distribute-only <build> # build already uploaded (e.g. by
#                                                     # Organizer): just do the TestFlight steps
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
set -euo pipefail

DRY_RUN=0; INTERNAL_ONLY=0; NOTES=""; SINCE=""; DISTRIBUTE_ONLY=""
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    --internal-only) INTERNAL_ONLY=1 ;;
    --notes) NOTES="$2"; shift ;;
    --since) SINCE="$2"; shift ;;
    --distribute-only) DISTRIBUTE_ONLY="$2"; shift ;;
    -h|--help) sed -n '2,23p' "$0"; exit 0 ;;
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
[ -f "$ASC_KEY_PATH" ] || { echo "No App Store Connect API key at $ASC_KEY_PATH" >&2; exit 1; }

asc() { xcrun swift "$SCRIPT_DIR/asc.swift" "$@"; }

echo "==> Checking App Store Connect access (key $ASC_KEY_ID)"
asc info

# Source: always a clean checkout of origin/main, so local edits never ship by accident.
git -C "$REPO" fetch --quiet origin main --tags
COMMIT="$(git -C "$REPO" rev-parse origin/main)"  # pinned: main can move while we build
SHA="${COMMIT:0:7}"
VERSION="$(git -C "$REPO" show origin/main:ios/Aurora.xcodeproj/project.pbxproj \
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

if [ -n "$DISTRIBUTE_ONLY" ]; then
  if [ "$DRY_RUN" = 1 ]; then echo "(dry run: would distribute build $DISTRIBUTE_ONLY)"; exit 0; fi
  asc distribute --build "$DISTRIBUTE_ONLY" --version "$VERSION" --notes-file "$NOTES_FILE" \
    $([ "$INTERNAL_ONLY" = 1 ] && echo --internal-only)
  exit 0
fi

BUILD="$(asc next-build-number)"
echo "==> Version $VERSION, build $BUILD, from origin/main $SHA"
if [ "$DRY_RUN" = 1 ]; then
  echo "(dry run: stopping before archive, upload and distribution)"
  exit 0
fi

# Clean worktree of origin/main with the Mac's secrets (Supabase key, entitlements, team).
WORK="$(mktemp -d /tmp/aurora-release.XXXXXX)"
git -C "$REPO" worktree add --quiet --detach "$WORK/src" origin/main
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
  "${AUTH[@]}" CURRENT_PROJECT_VERSION="$BUILD" DEVELOPMENT_TEAM="$TEAM_ID"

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
