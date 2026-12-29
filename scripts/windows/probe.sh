#!/bin/sh
# What Ubuntu in WSL can do with Docker Desktop: probe.sh off (its integration is off: through docker.exe) or on.
echo "PATH: $PATH"; command -v docker.exe docker
D=$(ls /mnt/c/Users/*/AppData/Local/Programs/DockerDesktop/resources/bin/docker.exe "/mnt/c/Program Files/Docker/Docker/resources/bin/docker.exe" 2>/dev/null | head -n 1); echo "found: $D"
[ "$1" = off ] || D=$(command -v docker)
ls -l "$D"; "$D" info -f '{{.OperatingSystem}} {{.ServerVersion}}' | od -c | tail -n 3
time "$D" run --rm alpine sh -c 'echo "a \"b\" $HOME" '"'one two'"'; echo "^x\"y\"$"; printf "%s\n" "{{.Id}}"'
echo "── by systemd"; systemd-run --user --wait --pipe -q "$D" version -f '{{.Server.Version}}'; echo "status $?"
echo "── by systemd, with the PATH of a terminal"; systemd-run --user --wait --pipe -q --setenv=PATH="$PATH" "$D" pull -q alpine; echo "status $?"
echo "── a pull by systemd, as the updater does"; systemd-run --user --wait --pipe -q "$D" pull -q alpine; echo "status $?"
cat ~/.docker/config.json /mnt/c/Users/*/.docker/config.json 2>/dev/null
