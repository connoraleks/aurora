#!/bin/bash
# Sets this Mac up to run the repository's iPhone checks, or takes that away again. What it
# installs and why: README.md beside this file.
#
#   install.sh            set it up (again, to renew it after a change here)
#   install.sh status     is it on, and what GitHub sees
#   install.sh pause      stop taking checks; "resume" starts again
#   install.sh uninstall  remove everything it installed
#
# Needs gh, signed in as the repository's owner.
set -euo pipefail
REPO=connoraleks/aurora
PLACE=/Users/Shared/aurora-checks # not in the home folder: its name would be in the public logs
NAME=connors-mac
AGENT=com.connoraleks.aurora-checks
PLIST="$HOME/Library/LaunchAgents/$AGENT.plist"
HERE="$(cd "$(dirname "$0")" && pwd)"

start() { launchctl bootstrap "gui/$(id -u)" "$PLIST"; }
stop() {
  launchctl bootout "gui/$(id -u)/$AGENT" 2>/dev/null || return 0
  while pgrep -f "$PLACE/runner/bin/Runner.Listener" >/dev/null; do sleep 1; done
}
token() { gh api -X POST "repos/$REPO/actions/runners/$1-token" --jq .token; }

case "${1:-install}" in
  install)
    # Nobody else's pull request starts anything before the owner has said yes to it.
    gh api -X PUT "repos/$REPO/actions/permissions/fork-pr-contributor-approval" -f approval_policy=all_external_contributors
    stop
    mkdir -p "$PLACE/runner" "$PLACE/hooks"
    chmod 700 "$PLACE"
    cd "$PLACE/runner"
    if [ ! -x config.sh ]; then
      release="$(gh api repos/actions/runner/releases/latest)"
      file="$(jq -r '.assets[].name | select(test("^actions-runner-osx-arm64-[0-9.]+\\.tar\\.gz$"))' <<<"$release")"
      sum="$(jq -r --arg file "$file" '.assets[] | select(.name == $file) | .digest' <<<"$release")"
      curl -fsSL -o "../$file" "$(jq -r --arg file "$file" '.assets[] | select(.name == $file) | .browser_download_url' <<<"$release")"
      [ "sha256:$(shasum -a 256 "../$file" | cut -d' ' -f1)" = "$sum" ] || { echo "The download isn't what GitHub published." >&2; rm "../$file"; exit 1; }
      tar xzf "../$file"
      rm "../$file"
    fi
    rm -f "$PLACE"/hooks/*
    cp "$HERE/job-started.sh" "$HERE/job-completed.sh" "$PLACE/hooks/"
    sed "s|@HOME@|$HOME|g" "$HERE/sandbox.sb.in" >"$PLACE/hooks/sandbox.sb"
    chmod 500 "$PLACE"/hooks/*.sh
    # A check can't rewrite what guards the Mac, nor how the runner starts.
    cat >>"$PLACE/hooks/sandbox.sb" <<EOF
(deny file-write* (subpath "$PLACE/hooks") (literal "$PLACE/runner/.env") (literal "$PLACE/runner/.path"))
(deny file-write* (subpath "$HOME/Library/LaunchAgents"))
EOF
    # Only this label: a job asking for "self-hosted" doesn't get here.
    [ -f .runner ] || ./config.sh --unattended --url "https://github.com/$REPO" --token "$(token registration)" \
      --name "$NAME" --labels aurora-mac --no-default-labels --replace
    printf '%s\n' "ACTIONS_RUNNER_HOOK_JOB_STARTED=$PLACE/hooks/job-started.sh" \
      "ACTIONS_RUNNER_HOOK_JOB_COMPLETED=$PLACE/hooks/job-completed.sh" CHECK_IN_SANDBOX=1 LANG=en_US.UTF-8 >.env
    echo "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin" >.path
    mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs/$AGENT"
    cat >"$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$AGENT</string>
  <key>ProgramArguments</key><array>
    <string>/usr/bin/sandbox-exec</string><string>-f</string><string>$PLACE/hooks/sandbox.sb</string>
    <string>$PLACE/runner/runsvc.sh</string>
  </array>
  <key>WorkingDirectory</key><string>$PLACE/runner</string>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>StandardOutPath</key><string>$HOME/Library/Logs/$AGENT/out.log</string>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/$AGENT/error.log</string>
  <key>EnvironmentVariables</key><dict><key>ACTIONS_RUNNER_SVC</key><string>1</string></dict>
  <key>ProcessType</key><string>Interactive</string>
</dict></plist>
EOF
    cp bin/runsvc.sh runsvc.sh
    chmod +x runsvc.sh
    start
    echo "This Mac takes the iPhone checks now, one at a time."
    ;;
  status)
    launchctl print "gui/$(id -u)/$AGENT" 2>/dev/null | grep -E "^\s*(state|pid) =" || echo "It isn't running."
    gh api "repos/$REPO/actions/runners" --jq '.runners[] | "\(.name): \(.status), busy: \(.busy), labels: \([.labels[].name] | join(", "))"'
    ;;
  pause) stop; echo "Paused until the next login, or: $0 resume" ;;
  resume) start ;;
  uninstall)
    stop
    rm -f "$PLIST"
    if [ -f "$PLACE/runner/.runner" ]; then (cd "$PLACE/runner" && ./config.sh remove --token "$(token remove)"); fi
    rm -rf "$PLACE" "$HOME/Library/Logs/$AGENT"
    echo "Gone. New checks go to GitHub's Macs after a three-minute wait; to skip that, see README.md."
    ;;
  *) awk 'NR > 1 { if (!/^#/) exit; print }' "$0"; exit 2 ;;
esac
