#!/bin/sh
# Double-click to start Book Worms at home. Keep the window open, or close it to stop.
cd "$(dirname "$0")" || exit 1
PATH="$PATH:/usr/local/bin:/opt/homebrew/bin"
if ! command -v node >/dev/null; then
  echo "Book Worms at home needs Node.js. Install it from the page that just opened, then start this again."
  open "https://nodejs.org/en/download"
  exit 1
fi
# caffeinate keeps the Mac from falling asleep while this runs.
exec caffeinate -i node server.mjs
