#!/bin/sh
# A line that was used already, and a new line on a computer whose container is gone but whose studio has an owner
here=$(mktemp -d); curl -fsSL https://my.arietta.studio/install -o "$here/install.sh"
mkdir -p "$HOME/first-setup"; real=$(command -v docker)
printf '#!/bin/sh\nif [ "$1" = run ]; then shift; exec "%s" run --add-host acme-v02.api.letsencrypt.org:127.0.0.1 "$@"; fi\nexec "%s" "$@"\n' "$real" "$real" >"$HOME/first-setup/docker"
chmod +x "$HOME/first-setup/docker"; ln -sf docker "$HOME/first-setup/D"; export PATH="$HOME/first-setup:$PATH"
code() { curl -fsSL https://my.arietta.studio/install/teams | grep -oE 'J1\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+' | head -n 1; }
one=$(code)
echo "── the line"; sh "$here/install.sh" "$one"
echo "── a second line while the first one's studio runs, which nobody owns"; sleep 20; sh "$here/install.sh" "$(code)"; echo "exit $? $(date)"
sleep 5; docker exec arietta python -c 'from studio import relay
print([(n["name"], n["online"]) for n in relay.nodes()])'; docker exec arietta sh -c "grep ^STUDIO_ID= /workspace/secrets/.env | cut -c1-14"
echo "── its container and files go, the line once more: $(date)"
docker exec arietta studio node leave || docker exec arietta python -c 'from studio import relay
for one in relay.nodes(): print("off the relay:", bool(relay.remove(one["name"])))'
docker rm -f arietta; docker volume rm arietta-work arietta-home
sh "$here/install.sh" "$one"; echo "exit $? $(date)"
echo "── a new line on the computer that waits"; sh "$here/install.sh" "$(code)"; echo "exit $?"
echo "── somebody owns it now, its container goes, a new line"
docker exec arietta python -c 'import json; p="/workspace/data/signup.json"; d=json.load(open(p)); d["owner"]={"telegram_id": 1}; json.dump(d, open(p, "w"))'
docker rm -f arietta; date; sh "$here/install.sh" "$(code)"; echo "exit $? $(date)"
