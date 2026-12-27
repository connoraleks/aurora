# iPhone checks on Connor's Mac

GitHub has few free Macs, so checks waited an hour or more. This makes the Mac one that GitHub can
hand the "iPhone" and folded "iPhone pictures" jobs to, one at a time. GitHub's Macs are the backup.

```sh
ios/scripts/mac-runner/install.sh            # set up, or renew after changing something here
ios/scripts/mac-runner/install.sh status
ios/scripts/mac-runner/install.sh pause      # and resume
ios/scripts/mac-runner/install.sh uninstall  # removes all of it, here and at GitHub
```

**What it installs**

- `/Users/Shared/aurora-checks`: GitHub's own runner program, and our two scripts it runs before and
  after each job.
- `~/Library/LaunchAgents/com.connoraleks.aurora-checks.plist`: starts it at login. Logs are in
  `~/Library/Logs/com.connoraleks.aurora-checks`.
- At GitHub: a runner named `connors-mac` with the label `aurora-mac`, and the setting that every
  outside contributor's workflow waits for the owner's approval.

**What keeps the Mac safe.** The repository is public, and GitHub advises against runners on one's
own computer for those, because a stranger's pull request can carry a workflow that asks for it.

- `job-started.sh` runs first in every job, from its installed copy, and ends the job unless the
  code comes from this repository and the owner started it.
- Such a workflow doesn't even start before the owner approves it.
- `sandbox.sb` keeps checks out of the home folder: keychain, App Store Connect key, sign-ins,
  documents, other projects. It is a second wall, not a prison: what a simulator runs is outside it.
- Making the repository's `aurora-mac` jobs use secrets would undo some of this. They use none.

**What it costs.** A job uses about 11 GB and needs 15 free, or it goes to GitHub's Macs. Its simulator ("GitHub
check ...") and everything it built are deleted when it ends. The Mac stays awake during a job, but a
closed lid still puts it to sleep; the check then starts again on GitHub's Macs.

**Who decides** which Mac a job asks for: `.github/scripts/iphone-line.mjs`. To send everything to
GitHub's Macs again for good, have its `pick` always answer `GITHUBS`.
