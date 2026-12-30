#!/usr/bin/env bash
# The next run of a workflow, asked for by the run before it: GitHub starts a scheduled one hours late, or never.
#
#   scripts/again.sh <this workflow's file> <the other one's>
#
# The job that runs this waits a quarter of an hour before, in the environment "later" (Settings → Environments: its wait timer, 15
# minutes), and no computer runs meanwhile. Only the newest run goes on, so there is one chain, however many were started by hand or
# by the schedule. The other workflow of this kind is started too when it has stood still for two hours. To stop one, switch it off
# (Actions → its name → ... → Disable workflow).
set -euo pipefail

AT="repos/$GITHUB_REPOSITORY/actions" STILL="${STILL:-7200}"

ask() { # GitHub, three times: one lost answer must not end the chain
	local wait
	for wait in 5 30; do gh api "$@" && return; sleep "${WAIT:-$wait}"; done
	gh api "$@"
}
newest() { ask "$AT/workflows/$1/runs?per_page=1" --jq ".workflow_runs[0].$2 // empty"; }
start() {
	local state
	state="$(ask "$AT/workflows/$1" --jq .state)"
	if [ "$state" != active ]; then echo "$1 is switched off"; return; fi
	ask -X POST "$AT/workflows/$1/dispatches" -f ref="$GITHUB_REF_NAME"
	echo "$1 is started"
}
since() { echo $(($(date +%s) - $(date -d "$1" +%s))); }

last="$(newest "$1" id)"
if [ "$last" != "$GITHUB_RUN_ID" ]; then echo "A newer run goes on"; exit 0; fi
began="$(ask "$AT/runs/$GITHUB_RUN_ID" --jq .run_started_at)"
if [ "$(since "$began")" -lt 600 ]; then
	echo '::error::It did not wait: the environment "later" has no wait timer. No next run, or one would chase the other.'
	exit 1
fi
start "$1"

last="$(newest "$2" created_at)"
if [ -z "$last" ] || [ "$(since "$last")" -gt "$STILL" ]; then start "$2"; fi
