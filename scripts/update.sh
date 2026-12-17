#!/bin/bash
# Run by the update LaunchAgent at login and every hour, and by naimer-keyboard update (NOW=1: at once, the keyboard
# switched off and on again by naimer-keyboard). Looks for a new release once a day (20 hours after the last look that
# found the newest release) and installs it when its version is higher than the one installed. A release that had to
# wait because the keyboard was in use is put in place first, once it is off or nobody has typed for 5 minutes.
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/common.sh"
if ! take_lock; then
    [[ -z ${NOW:-} ]] && exit 0
    die "The keyboard is being installed or updated now; run $(naimer_cmd) update again once that has finished"
fi
if [[ -z ${NOW:-} ]]; then
    [[ -f $SUPPORT/updates-off ]] && exit 0
    # a waiting release that cannot go in now (its check failed this time) does not keep a newer one out
    ( finish_pending ) || say "$(date '+%F %T') the release waiting to be put in place was not put in place"
    # once a day: a check within 20 hours of the last one that found the newest release is skipped
    [[ -n $(find "$SUPPORT/last-update-check" -mmin -1200 2>/dev/null) ]] && exit 0
    # at login the network may not be up yet: a few tries over about two minutes
    for i in 1 2 3 4 5 6 7 8; do
        if online; then break; fi
        if (( i < 8 )); then sleep 15; fi
    done
else
    # naimer-keyboard update: now, whatever the keyboard's state (it switched it off; an app too busy to say is not waited for)
    FORCE=1 finish_pending
fi
tag=$(latest_release)
if [[ -z $tag ]]; then
    say "$(date '+%F %T') the newest release could not be read (no network?)"
    [[ -z ${NOW:-} ]] && exit 0
    exit 1
fi
touch "$SUPPORT/last-update-check"
installed=$(cat "$SUPPORT/installed-release" 2>/dev/null || echo v0.0.0)
if ! newer "${tag#v}" "${installed#v}"; then
    say "$(date '+%F %T') $installed is the newest release"
    exit 0
fi
# a release that failed here is not tried again by the update job; naimer-keyboard update (NOW) tries it again
if [[ -z ${NOW:-} && $tag == "$(awk '{print $1; exit}' "$SUPPORT/bad-release" 2>/dev/null)" ]]; then
    say "$(date '+%F %T') $tag is not installed on this Mac ($(cut -d' ' -f2- "$SUPPORT/bad-release")); a newer release will be, and $(naimer_cmd) update tries it again"
    exit 0
fi
if [[ $tag == "$(cat "$SUPPORT/staged-release" 2>/dev/null)" ]]; then
    say "$(date '+%F %T') $tag is ready and is put in place once the keyboard is off or the Mac has had no key press, click or mouse move for 5 minutes (checked every hour)"
    exit 0
fi
say "$(date '+%F %T') updating to $tag"
FORCE=${NOW:-} fetch_release "$tag"
