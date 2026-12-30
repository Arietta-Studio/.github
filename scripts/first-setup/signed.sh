#!/bin/sh
# Is what the line installed exactly the release that was signed? With "change": something changes the studio's program on this
# computer; the studio notices it, and "arietta update" puts the signed one back.
D="$HOME/first-setup/D"
export PATH="$HOME/.arietta/bin:$PATH"
bad=0
check() { if [ "$2" = "$3" ]; then echo "ok: $1"; else echo "::error::$1: '$2' is not '$3'"; bad=1; fi; }
engine() { $D exec -w / arietta /opt/studio/venv/bin/python -I -m studio.run enginecheck "$@" 2>&1 | tail -n 1 | tr -d '\r'; }
said=$(curl -fsSL https://my.arietta.studio/install/release | sed -n 1p | tr -d '\r')
echo "the server says: $said"
case "$said" in sha256:*) ;; *) echo "::error::the server names no signed release"; bad=1 ;; esac
image=$($D inspect -f '{{.Image}}' arietta | tr -d '\r')
echo "the studio runs: $($D inspect -f '{{.Config.Image}}' arietta | tr -d '\r') $image"
$D image inspect -f '{{range .RepoDigests}}{{println .}}{{end}}' "$image" | tr -d '\r'
check "the image that runs is the signed one" "$($D image inspect -f '{{range .RepoDigests}}{{println .}}{{end}}' "$image" | tr -d '\r' | grep -c "@$said")" 1
check "the studio's own look at the newest release" "$(engine image latest)" "$said"
check "the studio's own look at its program" "$(engine state)" ours
check "the installer that is kept here is the signed one" "$($D exec -i -w / arietta /opt/studio/venv/bin/python -I -m studio.run enginecheck installer <"$HOME/.arietta/install.sh" | tail -n 1 | tr -d '\r')" ours
if [ "${1:-}" = change ]; then
	$D exec -u root -w / arietta /opt/studio/venv/bin/python -I -c 'from studio import enginecheck; f = enginecheck.folders()[0] / "brand.yaml"; f.write_text(f.read_text() + "# changed\n"); print("changed:", f)'
	check "a changed program is noticed" "$(engine state)" changed
	arietta update
	sleep 20
	check "and put back by an update" "$(engine state)" ours
	arietta status
fi
exit "$bad"
