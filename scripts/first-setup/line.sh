#!/bin/sh
# What a new person does: takes the line from the install page and pastes it into a terminal. Prints nothing secret: the
# code works once, and the studio it makes is taken off the relay again at the end (over.sh).
# Its docker keeps this test studio away from Let's Encrypt, so it uses none of the weekly certificates.
set -eu
real=$(command -v docker || true)
mkdir -p "$HOME/first-setup"
printf '#!/bin/sh\nif [ "$1" = run ]; then shift; exec "%s" run --add-host acme-v02.api.letsencrypt.org:127.0.0.1 "$@"; fi\nexec "%s" "$@"\n' "${real:-docker}" "${real:-docker}" >"$HOME/first-setup/docker"
chmod +x "$HOME/first-setup/docker"
[ -z "$real" ] || export DOCKER="$HOME/first-setup/docker"
code=$(curl -fsSL https://my.arietta.studio/install/teams | grep -oE 'J1\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+' | head -n 1)
[ -n "$code" ] || { echo "the page gave no line"; exit 1; }
curl -fsSL https://my.arietta.studio/install | sh -s -- "$code"
