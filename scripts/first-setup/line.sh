#!/bin/sh
# What a new person does: takes the line from the install page and pastes it into a terminal. Prints nothing secret: the
# code works once, and the studio it makes is taken off the relay again at the end (over.sh).
# Its docker keeps this test studio away from Let's Encrypt, so it uses none of the weekly certificates.
# install.sh next to this file: the installer to try, instead of the one my.arietta.studio gives.
set -eu
here=$(cd "$(dirname "$0")" && pwd) real=$(command -v docker || true) name=docker
if grep -qi microsoft /proc/version 2>/dev/null && ! docker info >/dev/null 2>&1; then
	name=docker.exe
	real=$(ls /mnt/c/Users/*/AppData/Local/Programs/DockerDesktop/resources/bin/docker.exe 2>/dev/null | head -n 1)
fi
mkdir -p "$HOME/first-setup"
if [ -n "$real" ]; then
	printf '#!/bin/sh\nif [ "$1" = run ]; then shift; exec "%s" run --add-host acme-v02.api.letsencrypt.org:127.0.0.1 "$@"; fi\nexec "%s" "$@"\n' "$real" "$real" >"$HOME/first-setup/$name"
	chmod +x "$HOME/first-setup/$name"; ln -sf "$HOME/first-setup/$name" "$HOME/first-setup/D"
	PATH="$HOME/first-setup:$PATH"
fi
code=$(curl -fsSL https://my.arietta.studio/install/teams | grep -oE 'J1\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+' | head -n 1)
[ -n "$code" ] || { echo "the page gave no line"; exit 1; }
if [ -f "$here/install.sh" ]; then cat "$here/install.sh"; else curl -fsSL https://my.arietta.studio/install; fi | sh -s -- "$code"
[ ! -f "$here/install.sh" ] || cp "$here/install.sh" "$HOME/.arietta/install.sh" # (it took the live one for the updater)
