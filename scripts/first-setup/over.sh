#!/bin/sh
# The test studio leaves the relay, and the computer is as it was
export PATH="$HOME/.arietta/bin:$PATH"
docker exec arietta python -c '
from studio import relay
print(len(relay.nodes()), "device(s) on the relay")
for one in relay.nodes():
    print("off the relay:", bool(relay.remove(one["name"])))' 2>&1 | tail -n 4
arietta uninstall --yes
echo "── what is left"; docker ps -a --format '{{.Names}}'; docker volume ls -q; docker image ls; ls -d "$HOME/.arietta" 2>&1
grep -l arietta "$HOME/.zshrc" "$HOME/.bashrc" 2>/dev/null; systemctl --user list-timers --all 2>/dev/null | grep arietta; true
