#!/bin/sh
# After the install: what runs, what the person's command says, whether updates come by themselves
D="$HOME/first-setup/D"
sleep 20
export PATH="$HOME/.arietta/bin:$PATH"
echo "── arietta status"; arietta status
echo "── the containers"; $D ps -a --format '{{.Names}} {{.Image}} {{.Status}}'
echo "── its last lines"; $D logs --tail 40 arietta 2>&1 | sed -E 's#(https://[^ ]*/setup)[^ ]*#\1/…#g'
echo "── on the relay"; $D exec arietta python -c 'from studio import relay; print(relay.nodes()); print(relay.hub_url().split("//")[1][:3] + "...")' 2>&1 | tail -n 4
echo "── memory"; $D stats --no-stream --format '{{.Name}} {{.MemUsage}} {{.CPUPerc}}' arietta
echo "── the scheduler"; (systemctl --user list-timers --all 2>&1; loginctl show-user "$(id -un)" -p Linger 2>&1; crontab -l 2>&1; launchctl list 2>/dev/null | grep arietta; (cd /mnt/c 2>/dev/null && schtasks.exe /query /tn "Arietta Studio updates" /v /fo list | grep -E "Next|Last|To Run|Repeat: Every")) | head -30
echo "── what the scheduler would run, as it runs it"
if systemctl --user start arietta-update.service 2>/dev/null; then systemctl --user status arietta-update.service --no-pager 2>&1 | tail -8; fi
if [ -f "$HOME/.arietta/update" ]; then cat "$HOME/.arietta/update"; (cd /mnt/c && schtasks.exe /run /tn "Arietta Studio updates"); sleep 10; (cd /mnt/c && schtasks.exe /query /tn "Arietta Studio updates" /v /fo list | grep -E "Last"); fi
[ ! -f "$HOME/.arietta/update" ] || { sed 's#/bin/sh "#/bin/sh -x "#' "$HOME/.arietta/update" | sh; tail -n 12 "$HOME/.arietta/update.log"; : >"$HOME/.arietta/update.log"; }
echo "── its log"; cat "$HOME/.arietta/update.log" 2>&1
echo "── a stop, a start, a restart, an update"; arietta stop --yes; arietta start; sleep 15; arietta restart --yes; sleep 20; arietta update; arietta status
echo "── the rc files"; tail -n 2 "$HOME/.zshrc" "$HOME/.bashrc" 2>/dev/null; true
