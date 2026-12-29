#!/bin/sh
# The test studio leaves the relay, and the computer is as it was
export PATH="$HOME/.arietta/bin:$PATH"
D=$HOME/first-setup/D
$D exec arietta python -c '
from studio import relay
print(len(relay.nodes()), "device(s) on the relay")
for one in relay.nodes():
    print("off the relay:", bool(relay.remove(one["name"])))' 2>&1 | tail -n 4
arietta uninstall --yes
echo "── what is left"; $D ps -a --format '{{.Names}}'; $D volume ls -q; $D image ls; ls -d "$HOME/.arietta" 2>&1
grep -l arietta "$HOME/.zshrc" "$HOME/.bashrc" 2>/dev/null; systemctl --user list-timers --all 2>/dev/null | grep arietta; (cd /mnt/c 2>/dev/null && schtasks.exe /query /tn "Arietta Studio updates" 2>&1); true
