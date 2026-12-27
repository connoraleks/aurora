#!/bin/bash
# GitHub's runner starts this copy of it on the Mac before anything else of a job, and nothing in
# the repository can change that. It turns away code that isn't ours: the repository is public, so
# anyone can send a pull request whose workflow asks for this Mac.
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

OURS="connoraleks/aurora"
ROOM=12 # GB a check needs free, with some to spare

# GitHub's runner starts this with "bash -e", where a command that fails would end it too early.
set +e

# Failing isn't enough: a step marked "always" would still run. The job's own process is what
# started this, and without it nothing more runs.
refuse() {
  echo "::error::$1"
  sleep 1 # for the message to get through
  kill -9 "$PPID"
  exit 1
}

from="$GITHUB_REPOSITORY"
if [ "$GITHUB_EVENT_NAME" = pull_request ]; then
  from="$(/usr/bin/plutil -extract pull_request.head.repo.full_name raw -o - "$GITHUB_EVENT_PATH" 2>/dev/null)"
fi
case "$GITHUB_EVENT_NAME" in pull_request | push | workflow_dispatch) ;; *) refuse "This Mac doesn't run jobs for $GITHUB_EVENT_NAME." ;; esac
[ "$GITHUB_REPOSITORY" = "$OURS" ] && [ "$from" = "$OURS" ] && [ "$GITHUB_ACTOR" = "${OURS%%/*}" ] ||
  refuse "This Mac only runs code from $OURS itself."

# The logs are public.
echo "::add-mask::$(id -un)"
echo "::add-mask::$(hostname)"

free="$(df -g /System/Volumes/Data | awk 'END { print $4 }')"
if [ "$free" -lt "$ROOM" ]; then
  echo "::error::Only $free GB free on this Mac and a check needs $ROOM. GitHub's Mac takes it."
  exit 1
fi

# Awake until the job ends. (A closed lid still puts it to sleep.)
caffeinate -i -w "$PPID" >/dev/null 2>&1 &
echo "$free GB free."
