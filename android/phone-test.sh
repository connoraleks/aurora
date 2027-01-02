#!/bin/bash
# The app on the phone that is plugged in or simulated, against a local Supabase (needs Docker) and
# a local copy of the website, which looks books up in a made-up catalog (e2e/outside-world.mjs):
# android/phone/src/main has the tests. It has to be a phone simulated on this computer, because
# the tests find both where such a phone sees the computer (10.0.2.2).
#
# It takes the app off the phone when it's done, and leaves Supabase running (`npx supabase stop`).
# It uses the build of the website that is already there with SKIP_BUILD=1.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$PATH:${ANDROID_HOME:?Set ANDROID_HOME to the Android SDK}/platform-tools"

# As in e2e/run.sh, and what tells the app of a new message: only the parts the app talks to, with every migration.
npx supabase start --exclude studio,imgproxy,edge-runtime,logflare,vector,postgres-meta,supavisor >/dev/null
npx supabase migration up >/dev/null
# These are the same on every machine and open nothing but this local copy.
eval "$(npx supabase status --output env 2>/dev/null | grep -E '^(API_URL|PUBLISHABLE_KEY|SECRET_KEY)=')"
export API_URL PUBLISHABLE_KEY SECRET_KEY AURORA_SUPABASE_URL="$API_URL" AURORA_SUPABASE_KEY="$PUBLISHABLE_KEY"
export AURORA_WEBSITE=http://127.0.0.1:3000
export NEXT_PUBLIC_SUPABASE_URL="$API_URL" NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY="$PUBLISHABLE_KEY"
export SUPABASE_SECRET_KEY="$SECRET_KEY" NEXT_PUBLIC_SITE_URL="$AURORA_WEBSITE" NEXT_TELEMETRY_DISABLED=1

website=
if [ -z "${SKIP_BUILD:-}" ]; then
  npm run build &
  website=$!
fi
if [ -n "${ONLY_PREPARE:-}" ]; then
  android/gradlew -p android --console=plain -q :app:assembleDebug :phone:assembleDebug
  [ -z "$website" ] || wait "$website"
  exit
fi
[ -z "$website" ] || wait "$website"
NODE_OPTIONS="--import $PWD/e2e/outside-world.mjs" node node_modules/next/dist/bin/next start -p 3000 &
website=$!
trap 'kill $website 2>/dev/null || true' EXIT
for _ in $(seq 60); do
  curl -fso /dev/null http://127.0.0.1:3000/sign-in && break
  kill -0 $website || exit 1
  sleep 1
done

adb wait-for-device
# Nothing moves or asks on its own while the tests look.
for scale in window_animation_scale transition_animation_scale animator_duration_scale; do adb shell settings put global $scale 0; done
adb shell settings put secure autofill_service null
adb shell settings put global hide_error_dialogs 1

# On a line of its own, so it stops here when they couldn't be made.
readers=$(node android/phone/reader.mjs)
read -ra reader <<<"$readers"
android/gradlew -p android --console=plain :phone:connectedDebugAndroidTest "${reader[@]}" "$@"
