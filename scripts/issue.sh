#!/usr/bin/env bash
# The mail to us. GitHub sends nobody one about a run that another run started, but it does about an issue.
#
#   scripts/issue.sh open "<title>"     an issue for the owner, while none of ours with this title is open
#   scripts/issue.sh close "<title>"    it is well again
set -euo pipefail

AT="repos/$GITHUB_REPOSITORY" RUN="$GITHUB_SERVER_URL/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID"
export TITLE="$2"
ours="$(gh api "$AT/issues?state=open&per_page=100&creator=github-actions%5Bbot%5D" --jq '.[] | select(.title == env.TITLE) | .number')"

case "$1" in
open)
	if [ -n "$ours" ]; then echo "It is open already"; exit 0; fi
	gh api -X POST "$AT/issues" -f title="$TITLE" -f body="What happened: $RUN" -f "assignees[]=Gincioks" --jq .html_url
	;;
close)
	for number in $ours; do
		gh api -X POST "$AT/issues/$number/comments" -f body="It is well again: $RUN" --jq .html_url
		gh api -X PATCH "$AT/issues/$number" -f state=closed --jq .state
	done
	;;
esac
