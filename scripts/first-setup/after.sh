#!/bin/sh
# After the install: what runs, what the person's command says, whether updates come by themselves
D="docker"
sleep 20
export PATH="$HOME/.arietta/bin:$PATH"
echo "── arietta status"; arietta status
echo "── the containers"; $D ps -a --format '{{.Names}} {{.Image}} {{.Status}}'
echo "── its last lines"; $D logs --tail 40 arietta 2>&1 | sed -E 's#(https://[^ ]*/setup)[^ ]*#\1/…#g'
echo "── on the relay"; $D exec arietta python -c 'from studio import relay; print(relay.nodes()); print(relay.hub_url().split("//")[1][:3] + "...")' 2>&1 | tail -n 4
echo "── memory"; $D stats --no-stream --format '{{.Name}} {{.MemUsage}} {{.CPUPerc}}' arietta
echo "── the scheduler"; (systemctl --user list-timers --all 2>&1; loginctl show-user "$(id -un)" -p Linger 2>&1; crontab -l 2>&1; launchctl list 2>/dev/null | grep arietta) | head -20
echo "── what the scheduler would run, as it runs it"
if systemctl --user start arietta-update.service 2>/dev/null; then systemctl --user status arietta-update.service --no-pager 2>&1 | tail -8; fi
echo "── a stop, a start, a restart, an update"; arietta stop --yes; arietta start; sleep 15; arietta restart --yes; sleep 20; arietta update; arietta status
echo "── the rc files"; tail -n 2 "$HOME/.zshrc" "$HOME/.bashrc" 2>/dev/null
