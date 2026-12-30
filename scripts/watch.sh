#!/usr/bin/env bash
# Is everything there that a new person needs? Looked at from outside: when the whole server is down, the bot on it cannot say so.
#
#   scripts/watch.sh        the website, the server with its bot, the installer, and how old the public list of certificates is;
#                           three tries, a minute apart, before it says no
#
# .github/workflows/watch.yml runs it about four times an hour. It asks only public pages, and knows and keeps nothing about anybody.
set -uo pipefail

SITE="${SITE:-https://arietta.studio}" SERVER="${SERVER:-https://my.arietta.studio}" TRIES="${TRIES:-3}" WAIT="${WAIT:-60}"
LIST="${LIST:-https://raw.githubusercontent.com/arietta-studio/.github/certificates/list.json}" # (where studios read it)

get() { curl -fsS --proto '=https,http' --connect-timeout 10 --max-time 20 "$1"; }

look() {
	local page health
	page="$(get "$SITE/" 2>&1)" && [[ "$page" == *"@AriettaStudioBot"* || "$page" == *"t.me/AriettaStudioBot"* ]] ||
		echo "The website $SITE does not open: ${page:0:200}"
	if health="$(get "$SERVER/api/health" 2>&1)"; then
		python3 - "$health" <<'PY'
import json, sys

try:
    said = json.loads(sys.argv[1])
except ValueError:
    said = {}
for key, what in (("headscale", "Studios cannot find their computers (headscale)"), ("rules", "The private network's rules are not set (rules)"),
                  ("botfather", "The bot @AriettaStudioBot does not answer (botfather)")):
    if said.get(key) is not True:
        print(what)
PY
		page="$(get "$SERVER/install" 2>&1)" && [[ "$page" == "#!/bin/sh"*"arietta-installer"* ]] ||
			echo "The installer $SERVER/install does not open: ${page:0:200}"
	else
		echo "The server $SERVER does not answer: ${health:0:200}"
	fi
	get "$LIST" 2>/dev/null | python3 -c '
import datetime, json, sys

try:
    at = datetime.datetime.fromisoformat(json.load(sys.stdin)["at"].replace("Z", "+00:00"))
    hours = (datetime.datetime.now(datetime.timezone.utc) - at).total_seconds() / 3600
    if hours > 4:
        print(f"The public list of certificates is {hours:.0f} hours old")
except (ValueError, KeyError, TypeError):
    print("The public list of certificates does not open")
'
}

for try in $(seq "$TRIES"); do
	wrong="$(look)"
	[ -n "$wrong" ] || { echo "Everything answers."; exit 0; }
	echo "Try $try of $TRIES:"$'\n'"$wrong"
	[ "$try" = "$TRIES" ] || sleep "$WAIT"
done
while IFS= read -r line; do echo "::error::$line"; done <<<"$wrong"
exit 1
