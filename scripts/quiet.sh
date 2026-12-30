#!/usr/bin/env bash
# Runs something in a log that everybody can read: it says nothing, always ends well, and always takes the same time.
#
#   scripts/quiet.sh <seconds> <command> [...]
exec >/dev/null 2>&1
timeout "$1" "${@:2}"
sleep $(($1 > SECONDS ? $1 - SECONDS : 0))
exit 0
