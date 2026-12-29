#!/bin/sh
# arietta-installer
# Arietta Studio on this computer, in Docker (Linux; macOS with Docker Desktop or OrbStack; Windows with WSL2). Bot father
# serves it with its relay's address filled in, and a join code for a studio's main computer (hub) or one more
# computer of it (node):   curl -fsSL https://<relay>/install | sh -s -- <join code> [teams-<key>: no Telegram, teams.sh]
# It starts the studio with two volumes (your files), waits until it has joined, and keeps in ~/.arietta a copy of
# itself, the command arietta (update, logs, stop, start, models) and an updater (systemd, launchd or cron) that runs
# `install.sh --update --auto` every 15 minutes: the image the studio asked for (make update), nothing else.
# `arietta update` (install.sh --update) takes the newest release at once. Docker's default security settings. An
# Apple Silicon Mac's hub is asked about the native model runner (no terminal: no). On a terminal: colors (never with
# NO_COLOR) and a spinner for every wait. All in functions, started by the last line: nothing runs half-read.
set -eu

RELAY_URL="${RELAY_URL:-https://my.arietta.studio}"
IMAGE="${STUDIO_IMAGE:-ghcr.io/arietta-studio/studio:latest}"
DOCKER="${DOCKER:-docker}"
WAIT_SECONDS="${STUDIO_WAIT_SECONDS:-300}"
HERE="${STUDIO_HOME:-$HOME/.arietta}"
NAME="arietta"
LOG="$HERE/install.log" OUT="$HERE/last.log" # what this run's commands said (OUT: the last one); the screen: how far
# The Mac model runner (go-live M1, M2): its address, its folder, and the file that says it is installed (and, in its
# second line, which version); while that is there, every `docker run` tells the studio where the runner is.
MODELS_URL="http://host.docker.internal:7390"
MODELS_MARK="$HERE/mac-models"
MODELS_DIR="$HOME/Library/Application Support/studio-models"
MODELS_PLIST="$HOME/Library/LaunchAgents/studio.arietta.models.plist"
MODELS_PLIST_OLD="$HOME/Library/LaunchAgents/com.tconnection.studio-models.plist" # until 0.5
MODELS_FREE=12 # GB free on the disk before the updater brings its new version by itself (the voices are about 7)
ROOM=14 # GB free the first install needs: 4 to download, 9 unpacked (Dec 2026: 3.9 and 8.6), and some to work in
WINDOWS="${STUDIO_WINDOWS:-/mnt/c}" # Windows' disk, in WSL
TTY="${STUDIO_TTY:-/dev/tty}"                    # questions: the terminal, even through a pipe (curl | sh)
ZONE_LINK="${STUDIO_ZONE_LINK:-/etc/localtime}" # the time zone is the link's name under zoneinfo/

# ── How it looks ─────────────────────────────────────────────────────────────────────────────────────────
looks() {
	B="" D="" G="" Y="" R="" N="" LIVE="" SHOW="" STEPS=4
	if [ -t 1 ]; then LIVE=1; else return 0; fi
	[ -z "${NO_COLOR:-}" ] && [ "${TERM:-}" != dumb ] || return 0
	E=$(printf '\033')
	B="${E}[1m" D="${E}[2m" G="${E}[32m" Y="${E}[33m" R="${E}[31m" N="${E}[0m"
}
say() { printf '%s\n' "$*"; }
ok() { printf '   %s✔%s %s\n' "$G" "$N" "$*"; }
note() { printf '   %s%s%s\n' "$D" "$*" "$N"; }
warn() { printf '   %s!%s %s\n' "$Y" "$N" "$*"; }
fail() { wipe; printf '\n   %s✘ %s%s\n' "$R" "$*" "$N" >&2; exit 1; }
log() { printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"; }
step() { printf '\n%s%s/%s  %s  %s%s\n' "$B" "$1" "$STEPS" "$2" "$3" "$N"; }
wipe() { if [ -n "${LIVE:-}" ]; then printf '\r\033[K'; fi; }
clock() { if [ "$1" -lt 60 ]; then printf '%ss' "$1"; else printf '%sm %02ds' $(($1 / 60)) $(($1 % 60)); fi; }
gone() { ! kill -0 "$1" 2>/dev/null; }
every() { now=$(date +%s) && [ $((now - last)) -ge "$1" ] && last=$now; } # once in $1 seconds: a slow check's pace
# spin <limit> <label> <check...>: until the check succeeds, a spinner with the label, how far it got ($SHOW: a
# function, or nothing) and the time so far; 1 after <limit> seconds (0: none). took: the time it took.
spin() {
	limit=$1 label=$2 t0=$(date +%s) n=0 last=0
	shift 2
	[ -n "$LIVE" ] || note "… $label"
	until "$@"; do
		s=$(($(date +%s) - t0))
		if [ "$limit" -gt 0 ] && [ "$s" -ge "$limit" ]; then wipe && return 1; fi
		case $((n % 4)) in 0) f=◐ ;; 1) f=◓ ;; 2) f=◑ ;; *) f=◒ ;; esac
		[ -z "$LIVE" ] || printf '\r   %s %s %s(%s%s)%s\033[K' "$f" "$label" "$D" "$(${SHOW:-:})" "$(clock "$s")" "$N"
		n=$((n + 1))
		sleep 0.2 2>/dev/null || sleep 1
	done
	took=$(clock $(($(date +%s) - t0)))
	wipe
}
# doing <label> <command...>: the command in the background (its words: $OUT, $LOG) while spin shows. Its status.
doing() {
	what=$1 rc=0 && shift
	"$@" >"$OUT" 2>&1 &
	pid=$!
	spin 0 "$what" gone "$pid"
	wait "$pid" || rc=$?
	cat "$OUT" >>"$LOG"
	return "$rc"
}
# ask <question> [preset]: 0 for yes. A preset (yes or no, from the environment) answers; no terminal: no.
ask() {
	case "${2:-}" in [yY]*) return 0 ;; [nN]*) return 1 ;; esac
	if ! (: <"$TTY") 2>/dev/null; then note "$1 (no terminal to ask in: no)" && return 1; fi
	printf '   %s?%s %s %s[y/N]%s ' "$Y" "$N" "$1" "$D" "$N"
	answer=""
	read -r answer <"$TTY" || true
	case "$answer" in [yY]*) return 0 ;; *) return 1 ;; esac
}
# How to do it later: the arietta command, or the relay's script while this computer has no arietta.
later() {
	if [ -x "$HERE/bin/arietta" ]; then echo "arietta $1"; else echo "curl -fsSL $RELAY_URL/install | sh -s -- --$1"; fi
}

# ── A computer from before the name Arietta ──────────────────────────────────────────────────────────────
# Its studio was called tc-studio: the folder (renamed), the container (renamed_container, once Docker answers), the
# updater and the PATH line (old_updater) get the new name. Docker can't rename a volume: the files stay in theirs.
OLD="tc-studio"
volumes() {
	WORK=arietta-work HOMES=arietta-home
	if ! "$DOCKER" volume inspect "$WORK" >/dev/null 2>&1 && "$DOCKER" volume inspect "$OLD-work" >/dev/null 2>&1; then
		WORK="$OLD-work" HOMES="$OLD-home"
	fi
}
renamed() {
	if [ ! -d "$HOME/.$OLD" ] || [ -e "$HERE" ]; then return 0; fi
	mv "$HOME/.$OLD" "$HERE" && rm -rf "${HERE:?}/bin" "$HERE/install.sh" # their new versions: updater
}
renamed_container() {
	"$DOCKER" container inspect "$OLD" >/dev/null 2>&1 || return 0
	if "$DOCKER" container inspect "$NAME" >/dev/null 2>&1; then return 0; fi
	"$DOCKER" rename "$OLD" "$NAME" >/dev/null
	updater "$(platform)" >/dev/null 2>&1 || true
}
old_updater() {
	plist="$HOME/Library/LaunchAgents/com.t-connection.studio-update.plist"
	units="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
	if [ -f "$plist" ]; then launchctl unload "$plist" >/dev/null 2>&1 || true; fi
	if [ -f "$units/$OLD-update.timer" ]; then systemctl --user disable --now "$OLD-update.timer" >/dev/null 2>&1 || true; fi
	rm -f "$plist" "$units/$OLD-update.timer" "$units/$OLD-update.service"
	if crontab -l 2>/dev/null | grep -q "# $OLD-update\$"; then
		{ crontab -l 2>/dev/null | grep -v "# $OLD-update\$" || true; } | crontab - || true
	fi
	for rc in "$HOME/.zshrc" "$HOME/.bashrc"; do
		if grep -qs "# $OLD\$" "$rc"; then
			grep -v "# $OLD\$" "$rc" >"$rc.arietta" || true
			cat "$rc.arietta" >"$rc" && rm -f "$rc.arietta"
		fi
	done
}

# ── The studio's container ───────────────────────────────────────────────────────────────────────────────
# The one `docker run` that the install, the updater and --models use (CONTRACTS.md "The node"), with Docker's
# default security settings: only 127.0.0.1 can reach port 7443; the relay reaches the studio through its own
# encrypted connection. $1: the image; the rest: more options (the join code, on the first start only).
run_studio() {
	image="$1"
	shift
	if [ -f "$MODELS_MARK" ]; then set -- "$@" -e STUDIO_MODELS_URL="$MODELS_URL"; fi
	zone=$(host_timezone)
	if [ -n "$zone" ]; then set -- "$@" -e STUDIO_TIMEZONE="$zone"; fi
	volumes
	"$DOCKER" run -d --name "$NAME" --restart unless-stopped --shm-size 2g -p 127.0.0.1:7443:7443 \
		-v "$WORK":/workspace -v "$HOMES":/home/vscode -e RELAY_URL="$RELAY_URL" \
		-e STUDIO_COMPUTER_NAME="$(host_name)" \
		"$@" "$image" >/dev/null
}
# The computer's time zone, a name like Europe/Vilnius: a new studio's sign-up makes it the owner's
# (owner.timezone). Nothing when it can't be told; the assistant then asks the owner.
host_timezone() {
	found=$(readlink "$ZONE_LINK" 2>/dev/null || true)
	case "$found" in *zoneinfo/*) found=${found##*zoneinfo/} ;; *) return 0 ;; esac
	case "$found" in posix/* | right/*) found=${found#*/} ;; esac
	case "$found" in "" | *[!A-Za-z0-9_+/-]*) return 0 ;; esac
	printf '%s' "$found"
}
# What its owner calls this computer ("Ann's MacBook Air"): in Docker its own name would be a random id. An added
# computer joins under it (the studio makes it safe), and the studio's list of computers shows it.
host_name() {
	host=$(scutil --get ComputerName 2>/dev/null || uname -n 2>/dev/null || true)
	printf '%s' "${host%%.*}" | tr -cd "A-Za-z0-9 '_-"
}
platform() {
	case "$(uname -s)" in
	Darwin) echo mac ;;
	Linux) if grep -qi microsoft "${STUDIO_KERNEL:-/proc/version}" 2>/dev/null; then echo wsl; else echo linux; fi ;;
	*) echo other ;;
	esac
}
check_code() {
	[ -n "$1" ] || fail "No join code. Copy the whole command from bot father in Telegram and run it again."
	case "$1" in J1.*.*) ;; *) fail "That isn't a join code (it starts with J1.). Copy the whole command from bot father again." ;; esac
	case "$RELAY_URL" in https://* | http://*) ;; *) fail "This script has no relay address. Use the command bot father gave you." ;; esac
}
# What the code says; only the relay checks it. Its middle part is base64url JSON (sid, exp, role, type). ROLE: hub (a
# studio's main computer) or node (one more computer of it); SID: the studio's id.
read_code() {
	mid=${1#J1.}
	mid=$(printf '%s' "${mid%%.*}" | tr '_-' '/+')
	case $((${#mid} % 4)) in 2) mid="$mid==" ;; 3) mid="$mid=" ;; esac
	json=$(printf '%s' "$mid" | base64 -d 2>/dev/null) || json=$(printf '%s' "$mid" | base64 -D 2>/dev/null) || json=""
	case "$json" in *'"role":"node"'* | *'"role": "node"'*) ROLE=node ;; *) ROLE=hub ;; esac
	SID=$(printf '%s' "$json" | sed -n 's/.*"sid": *"\([a-z2-7]*\)".*/\1/p')
}
# Docker where this terminal doesn't see it. A Mac's: its folder is on the PATH of terminals opened after Docker came only.
# Windows': a new Docker Desktop has its connection to Ubuntu (WSL integration) switched off (4.103, Dec 2026), and `docker`
# there only says so; a terminal older than the connection may not use it. Its docker.exe works from Ubuntu either way: the
# studio's files are in Docker's volumes, so no command has a path of this side in it.
find_docker() {
	[ "$DOCKER" = docker ] || return 0
	if command -v docker >/dev/null 2>&1 && { [ "$1" != wsl ] || docker info >/dev/null 2>&1; }; then return 0; fi
	case "$1" in
	mac) set -- "$HOME/.docker/bin/docker" /usr/local/bin/docker /Applications/Docker.app/Contents/Resources/bin/docker "$HOME/.orbstack/bin/docker" /opt/homebrew/bin/docker ;;
	wsl) set -- "$(command -v docker.exe)" "$WINDOWS"/Users/*/AppData/Local/Programs/DockerDesktop/resources/bin/docker.exe "$WINDOWS/Program Files/Docker/Docker/resources/bin/docker.exe" ;;
	*) return 0 ;;
	esac
	for found in "$@"; do
		if [ -x "$found" ]; then DOCKER=$found PATH="$PATH:${found%/*}" && return 0; fi
	done
}
check_docker() {
	find_docker "$1"
	if ! command -v "$DOCKER" >/dev/null 2>&1; then
		case "$1" in
		mac) fail "Docker isn't installed. Install Docker Desktop (docker.com/products/docker-desktop) or OrbStack (orbstack.dev), open it once, then run this command again." ;;
		wsl) fail "Docker isn't installed. Install Docker Desktop on Windows (docker.com/products/docker-desktop), open it once, skip its sign-in, then run this command again." ;;
		*) fail "Docker isn't installed. Install it with Docker's own script:
     curl -fsSL https://get.docker.com | sudo sh
     sudo usermod -aG docker \$USER
     Then log out and back in, and run this command again. (Other ways: docs.docker.com/engine/install)" ;;
		esac
	fi
	if doing "Checking Docker" "$DOCKER" info; then
		if [ "$1" = wsl ] && ! "$DOCKER" info -f '{{.OperatingSystem}}' 2>/dev/null | grep -qi desktop; then
			warn "Docker runs inside this Linux, and Windows stops it when the last window of it closes: your studio stops too."
			note "With Docker Desktop for Windows it works on: docker.com/products/docker-desktop"
		fi
		return 0
	fi
	case "$(cat "$OUT")" in *"ermission denied"*) fail "Docker says permission denied. Run: sudo usermod -aG docker \$USER, log out and back in, then run this command again." ;; esac
	# Docker Desktop (or OrbStack) that isn't open: open it in front (the first time it asks to accept its terms, and offers
	# a sign-in nobody needs), and wait for it, up to 5 minutes
	if open_docker "$1"; then
		note "Opening Docker. If it asks: accept its terms, and skip its sign-in."
		if spin 300 "Starting Docker" docker_up; then return 0; fi
	fi
	case "$1" in
	linux) fail "Docker isn't running. Start it (sudo systemctl start docker), then run this command again." ;;
	*) fail "Docker isn't running. Open Docker Desktop (or OrbStack), accept its terms and skip its sign-in if it asks, wait until it's ready, then run this command again." ;;
	esac
}
open_docker() {
	case "$1 $DOCKER" in
	"mac "*) { open -a Docker || open -a OrbStack; } >/dev/null 2>&1 ;;
	"wsl "*.exe) "$DOCKER" desktop start >/dev/null 2>&1 </dev/null & ;;
	*) return 1 ;;
	esac
}
docker_up() { every 3 && "$DOCKER" info >/dev/null 2>&1; }
running() { [ "$("$DOCKER" container inspect -f '{{.State.Running}}' "$NAME" 2>/dev/null || echo false)" = true ]; }
# Joined: the node has traded the code for its studio key (kept in /workspace/secrets/.env).
joined() { "$DOCKER" exec "$NAME" sh -c 'grep -q "^STUDIO_KEY=" /workspace/secrets/.env' >/dev/null 2>&1; }
# The studio of this line, not the one that was here before (its key is there until the new code is traded)
this_studio() { [ -z "$SID" ] || "$DOCKER" exec "$NAME" sh -c "grep -q '^STUDIO_ID=$SID\$' /workspace/secrets/.env" >/dev/null 2>&1; }
# Nobody's yet: it joined, and bot father restarted before it knew its owner (it keeps nothing), so its setup began anew.
nobodys() { [ "$("$DOCKER" exec "$NAME" sh -c 'cd /workspace && [ -f data/signup.json ] && ! grep -q "\"owner\"" data/signup.json && ! grep -q "^TELEGRAM_BOT_TOKEN=" secrets/.env && echo nobodys' 2>/dev/null)" = nobodys ]; }
check_free() {
	"$DOCKER" container inspect "$NAME" >/dev/null 2>&1 || return 0
	# an earlier try that was made and never started: nothing in it
	if [ "$("$DOCKER" container inspect -f '{{.State.Status}}' "$NAME" 2>/dev/null || true)" = created ]; then "$DOCKER" rm -f "$NAME" >/dev/null && return 0; fi
	if running && { ! joined || nobodys; }; then # an earlier try whose code never worked (expired, or the relay restarted)
		note "Replacing the studio that was still waiting to join (its files stay)."
		"$DOCKER" rm -f "$NAME" >/dev/null
		return 0
	fi
	volumes
	if teams_again; then exit 0; fi
	fail "A studio already runs on this computer (one computer runs one studio). To update it: $(later update). To start over with a new studio: arietta uninstall (it says what it deletes, and asks first), then run this command again."
}
# The disk Docker keeps the studio on: its own folder on Linux; a Mac's and Windows' Docker has a disk of its own that
# grows on the home's (Windows: on C:). A disk that can't be told, or an image that is here already: no check.
free_kb() { df -Pk "$1" 2>/dev/null | sed -n '$s/^.* \([0-9][0-9]*\)  *[0-9][0-9]*% .*$/\1/p'; }
check_room() {
	if "$DOCKER" image inspect "$IMAGE" >/dev/null 2>&1; then return 0; fi
	disk=""
	case "$1" in linux) disk=$("$DOCKER" info -f '{{.DockerRootDir}}' 2>/dev/null) || true ;; wsl) disk=/mnt/c ;; esac
	[ -d "$disk" ] || disk=$HOME
	free=$(free_kb "$disk") && free=$((${free:-0} / 1048576))
	if [ "$free" -eq 0 ] || [ "$free" -ge "$ROOM" ]; then return 0; fi
	fail "Not enough room: your studio needs about $ROOM GB of free disk to start with, and this computer has $free GB. Free some space (20 GB is comfortable), then run this command again."
}
no_room() { ! grep -qi 'no space left' "$OUT" || fail "Docker's disk is full. Free some space (docker system prune clears what Docker no longer uses; Docker Desktop: also Settings > Resources > Disk), then run this command again."; }
# Docker's own progress, tidied: how many of the image's parts are here
parts() {
	all=$(grep -c -e ': Pulling fs layer' -e ': Already exists' "$OUT" 2>/dev/null) || true
	got=$(grep -c -e ': Pull complete' -e ': Already exists' "$OUT" 2>/dev/null) || true
	[ "${all:-0}" -eq 0 ] || printf '%s of %s parts · ' "${got:-0}" "$all"
}
pull() {
	SHOW=parts
	tries=1
	until doing "${2:-Downloading about 4 GB (5 to 15 minutes the first time)}" "$DOCKER" pull "$1"; do
		if [ "$tries" -lt 3 ] && ! grep -qi -e denied -e unauthorized -e 'not found' -e 'no space left' "$OUT"; then
			tries=$((tries + 1)) && note "The connection broke. Trying again, from where it was."
			sleep "${STUDIO_RETRY_SECONDS:-5}" && continue
		fi
		SHOW=""
		tail -n 3 "$OUT" >&2
		no_room
		if grep -q -e denied -e unauthorized -e 'not found' "$OUT"; then
			fail "GitHub's registry didn't give the download. It needs no sign-in, and an old one is in the way: run docker logout ghcr.io, then this command again."
		fi
		fail "Couldn't download the studio. Check the internet connection, then run the same command again: it goes on from where it was."
	done
	SHOW=""
}
start() {
	volumes
	for volume in "$WORK" "$HOMES"; do
		if "$DOCKER" volume inspect "$volume" >/dev/null 2>&1; then note "Using the studio files already here ($volume)."; else "$DOCKER" volume create "$volume" >/dev/null; fi
	done
	set -- -e STUDIO_JOIN_CODE="$1" ${CHAT:+-e STUDIO_CHAT="$CHAT"}
	doing "Starting" run_studio "$IMAGE" "$@" && return 0
	"$DOCKER" rm -f "$NAME" >/dev/null 2>&1 || true # (made but never started: it would be in the way of the next try)
	tail -n 3 "$OUT" >&2
	no_room
	case "$(cat "$OUT")" in *"already allocated"* | *"already in use"* | *"not available"*) fail "Another program on this computer uses port 7443, which your studio needs. Close it (or restart the computer), then run this command again." ;; esac
	fail "The studio didn't start (above). Run the same command again. $AGAIN"
}
join_check() {
	every 3 || return 1
	if ! running; then
		wipe
		"$DOCKER" logs --tail 20 "$NAME" >&2 2>&1 || true
		fail "The studio stopped while starting (its last lines are above). $AGAIN"
	fi
	if said "join code cannot be used any more"; then
		fail "This line no longer works: a line is good for one hour and one computer, and ends when our server restarts. $AGAIN It goes fast now: the download is here already."
	fi
	joined || return 1
	this_studio && return 0
	said "STUDIO_JOIN_CODE is not needed" && BEFORE=yes # (its files were still here, and somebody owns it: it goes on)
}
said() { "$DOCKER" logs "$NAME" 2>&1 | grep -q "$1"; } # (the container is new: these are this start's lines)
wait_joined() {
	if spin "$WAIT_SECONDS" "Connecting to your studio" join_check; then
		if [ -n "$BEFORE" ]; then ok "The studio that was on this computer before runs again"
		elif [ "$ROLE" = node ]; then ok "This computer is in your studio ($took)"; else ok "Connected ($took)"; fi
		return 0
	fi
	warn "Not joined yet after $((WAIT_SECONDS / 60)) minutes. It keeps trying by itself."
	note "To see what it does: docker logs -f $NAME"
	return 1
}

# ── Updates (go-live B3) ─────────────────────────────────────────────────────────────────────────────────
newer() { [ "$("$DOCKER" container inspect -f '{{.Image}}' "$NAME")" != "$("$DOCKER" image inspect -f '{{.Id}}' "$1")" ]; }
engine() { "$DOCKER" exec "$NAME" python -m studio.run repoupdate state 2>/dev/null | sed -n 's/.*"running": *"\([0-9][^"+]*\).*/\1/p'; }
up_check() { every 2 && joined; }
# Waiting until it does nothing, starting it from another image, and going back when that doesn't work: install/restart.sh.
# ── The studio again from another image ──────────────────────────────────────────────────────────────────────
# Part of install.sh: bot father puts it in where that says __RESTART__.
# A new image can fail in two ways: Docker can't start it, or it starts and ends again and again (Docker starts it each
# time, so `docker run` said it was fine). Either way the one before runs again, and the updater leaves the new one
# alone for a day: it would stop the studio every 15 minutes for nothing. A person's arietta update tries it at once.
FAILED="$HERE/update-failed"            # <image id> <when>
STEADY="${STUDIO_STEADY_SECONDS:-60}" # how long a new image is watched; the third time it ends is enough

# The image tag the studio asked for (make update), or nothing (also while it works); only one of $IMAGE's own tags.
ASK="studio node update-wanted"
wanted_tag() {
	# shellcheck disable=SC2086 # a command and its words
	wanted=$("$DOCKER" exec "$NAME" $ASK 2>/dev/null | tail -n 1 | tr -d '\r') || wanted=""
	tag="${wanted#"${IMAGE%:*}":}"
	case "$tag" in "") return 0 ;; *[!A-Za-z0-9._-]*) log "the studio asked for \"$wanted\": not an image tag of ${IMAGE%:*}" >&2 && return 1 ;; esac
	[ "${#tag}" -le 64 ] || { log "the studio asked for a tag longer than 64 characters" >&2 && return 1; }
	printf '%s\n' "$tag"
}
# 0 when the studio works on nothing, asked every 5 seconds; else $works says on what, a line each. "hold": and it starts
# nothing new as long as this asks (2 hours at most; an older studio only answers).
idle() {
	every 5 || return 1
	hold="${1:-}" && [ $((now - ${t0:-$now})) -lt 7200 ] || hold=""
	# shellcheck disable=SC2086 # a word or nothing
	works=$("$DOCKER" exec "$NAME" python -m studio.run repoupdate busy $hold 2>/dev/null | tr -d '\r\033' | sed -n 's/^busy: *//p')
	[ -z "$works" ]
}
# "worker w-1, the call and 2 more"
works_on() {
	printf '%s\n' "$works" | {
		read -r one && { read -r two || two=""; } && more=0
		while read -r _; do more=$((more + 1)); done
		printf '%s%s' "$one" "${two:+, $two}"
		[ "$more" = 0 ] || printf ' and %s more' "$more"
	}
}
working() { printf '%s · ' "$(works_on)"; }
go_on() { "$DOCKER" exec "$NAME" python -m studio.run repoupdate go-on >/dev/null 2>&1 || true; } # new work may start again
# Until the studio is done with what it works on now, with a person at the terminal: finish <what Ctrl-C does> <what it
# says then>. After Ctrl-C the studio starts new work again at once.
finish() {
	last=0 put_off=$2
	! idle hold || return 0
	trap 'wipe; go_on; note "$put_off"; exit 130' INT TERM HUP
	[ -n "$LIVE" ] || note "Your studio works on: $(works_on)"
	SHOW=working
	spin 0 "Waiting for your studio to finish (Ctrl-C: $1)" idle hold
	SHOW="" && trap - INT TERM HUP
}
# The download took a while: the studio may work again (the assistant answers, a call). 0 as soon as nothing works, looking
# for 5 minutes; 1: it still works, and the image is here for the next look.
quiet() {
	tries="${STUDIO_QUIET_TRIES:-60}" last=0
	until idle; do
		tries=$((tries - 1)) && [ "$tries" -gt 0 ] || return 1
		sleep 5
	done
}
# The studio from <image> [options], the same way: 0. A new image that doesn't work: back to the one before (1), or
# nothing runs (2).
restart() {
	old=$("$DOCKER" container inspect -f '{{.Image}}' "$NAME")
	"$DOCKER" rm -f "$NAME" >/dev/null
	if run_studio "$@" && steady "$old"; then rm -f "$FAILED" && return 0; fi
	"$DOCKER" image inspect -f "{{.Id}} $(date +%s)" "$1" >"$FAILED" 2>/dev/null || true
	"$DOCKER" rm -f "$NAME" >/dev/null 2>&1 || true # (made but not started, it keeps the name the one before needs)
	shift
	run_studio "$old" "$@" && return 1
	return 2
}
# 1 when the image that runs now ends again and again. The same image as before (<old>): nothing to watch.
steady() {
	[ "$("$DOCKER" container inspect -f '{{.Image}}' "$NAME" 2>/dev/null)" != "$1" ] || return 0
	since=$(date +%s)
	while [ $(($(date +%s) - since)) -lt "$STEADY" ]; do
		ended=$("$DOCKER" container inspect -f '{{.RestartCount}}' "$NAME" 2>/dev/null) || ended=0
		[ "${ended:-0}" -lt 3 ] || return 1
		sleep 2
	done
}
# <image> is the one that didn't work here, less than 20 hours ago (the studio asks again the next night).
failed_today() {
	read -r id at 2>/dev/null <"$FAILED" || return 1
	[ "$id" = "$("$DOCKER" image inspect -f '{{.Id}}' "$1")" ] && [ $(($(date +%s) - ${at:-0})) -lt 72000 ]
}
# A studio that couldn't start at its last update (its port was taken, say) is made but never ran: another try.
never_started() {
	[ "$("$DOCKER" container inspect -f '{{.State.Status}}' "$NAME" 2>/dev/null)" = created ] || return 0
	"$DOCKER" start "$NAME" >/dev/null 2>&1 && log "✔ the studio runs again"
}
# --update --auto (the updater): only the image the studio asked for, and once that runs, the Mac's voice tools that
# belong to it; one log line when something happens.
update_auto() {
	"$DOCKER" container inspect "$NAME" >/dev/null 2>&1 || exit 0
	never_started || exit 1
	tag=$(wanted_tag) || exit 1
	[ -n "$tag" ] || { models_auto; exit 0; }
	image="${IMAGE%:*}:$tag" rc=0
	if ! "$DOCKER" pull "$image" >/dev/null 2>&1; then
		log "couldn't download $image (offline, or an old sign-in is in the way: docker logout ghcr.io); next try in 15 minutes"
		exit 1
	fi
	newer "$image" || exit 0 # it runs already (the studio clears its wish when it sees nothing newer came)
	! failed_today "$image" || exit 0
	quiet || { log "$image is here; your studio is working, so it restarts later (next look in 15 minutes)" && exit 0; }
	restart "$image" || rc=$?
	case $rc in
	0) log "✔ updated: the studio runs $image" ;;
	1) log "$image didn't work here: back to the one before, which runs again (next try in a day at the earliest)" && exit 1 ;;
	*) log "the studio couldn't start again; next try in 15 minutes (docker start $NAME says why)" && exit 1 ;;
	esac
}
# --update (a person): the image the studio asked for, else the newest release, at once; the studio starts again
# only when it is newer. It also brings this computer's updater and arietta up to date.
update_now() {
	"$DOCKER" container inspect "$NAME" >/dev/null 2>&1 || fail "There's no studio on this computer yet: run the install command from bot father first."
	mkdir -p "$HERE" && : >"$LOG" && printf '\n  %s🔄 Updating your studio%s\n' "$B" "$N"
	updater "$(platform)" >/dev/null 2>&1 || true
	running || fail "Your studio is stopped: start it first (arietta start), then update it."
	joined || fail "Your studio hasn't joined yet: update it once it's in (bot father writes to you then)."
	ASK="python -m studio.run repoupdate wanted" # (also while it works: this waits for that, below)
	tag=$(wanted_tag) || fail "Your studio asked for an image that isn't one of ours: nothing changed."
	image="${IMAGE%:*}:${tag:-latest}" rc=0
	before=$(engine) || true
	pull "$image" "Looking for a newer version"
	if ! newer "$image"; then
		ok "You have the newest version already${before:+ ($before)}.$(models_old || echo " Nothing to do.")"
		models_update
		return 0
	fi
	ok "Downloaded the new version ($took)"
	finish "update later" "The new version is downloaded. To go on: $(later update)"
	doing "Switching to it" restart "$image" || rc=$?
	[ "$rc" != 1 ] || fail "The new version didn't work here, so your studio runs the one before again. Details: $LOG"
	[ "$rc" = 0 ] || fail "Your studio couldn't start again. Try: docker start $NAME, or write /help to bot father."
	spin 120 "Starting your studio again" up_check || warn "It is still starting: give it a minute."
	after=$(engine) || true
	ok "Updated${after:+ to $after}${before:+ (it was $before)}. Your files and settings stay as they were."
	models_update
}
# The updater (every 15 minutes) and the arietta command: install/updates.sh.
# ── Updates by themselves, and the arietta command ───────────────────────────────────────────────────────────────
# Part of install.sh: bot father puts it in where that says __UPDATES__. The scheduler of this computer (systemd, launchd,
# cron or Windows' own) runs `install.sh --update --auto` from ~/.arietta every 15 minutes.
TASK="Arietta Studio updates" # its name in Windows' Task Scheduler
# A copy of this script, for the updater: the file itself, or the relay's /install when it came through a pipe or is
# that copy already (arietta update). Not the whole script (offline, an error page): the copy that is there stays.
save_copy() {
	mkdir -p "$HERE" && new="$HERE/install.sh.new"
	if [ "$0" != "$HERE/install.sh" ] && [ -f "$0" ] && whole_script "$0"; then
		cp "$0" "$new"
	else
		curl -fsSL --max-time 60 "$RELAY_URL/install" -o "$new" 2>/dev/null || rm -f "$new"
	fi
	if whole_script "$new"; then mv "$new" "$HERE/install.sh"; else rm -f "$new"; fi
	[ -f "$HERE/install.sh" ]
}
whole_script() { grep -qs '^# arietta-installer' "$1" && [ "$(tail -n 1 "$1")" = 'main "$@"' ]; }
# arietta: the person's one short command (install/arietta.sh: status, start, stop, restart, logs, update, models,
# shell, uninstall), in $HERE/bin, on the PATH of new terminals (a line in the shell's rc file). $1: docker's path.
command_line() {
	mkdir -p "$HERE/bin"
	# shellcheck disable=SC2016 # the ${...} are arietta's own: docker's path and this folder, unless set
	printf '#!/bin/sh\nDOCKER="${DOCKER:-%s}" STUDIO_HOME="${STUDIO_HOME:-%s}"\n' "$1" "$HERE" >"$HERE/bin/arietta"
	cat >>"$HERE/bin/arietta" <<'ARIETTA'
#!/bin/sh
# arietta: Arietta Studio on this computer, from a terminal. Bot father serves install.sh with this file inside it;
# install.sh puts it in ~/.arietta/bin, on the PATH of new terminals, with docker's path in front of it.
#   arietta status | start | stop | restart | logs | update | setup | models | shell | uninstall [--yes] | help
# update, setup and models are install.sh's (--update, --setup, --models); the rest is here. A stop or restart that would end
# the studio's work asks first; uninstall asks for the word "delete" (--yes: no question, for scripts).
set -u

HERE="${STUDIO_HOME:-$HOME/.arietta}"
NAME="arietta"
IMAGE="${STUDIO_IMAGE:-ghcr.io/arietta-studio/studio:latest}"
DOCKER="${DOCKER:-docker}"
TTY="${STUDIO_TTY:-/dev/tty}"
PLIST="$HOME/Library/LaunchAgents/studio.arietta.update.plist"
UNITS="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
MODELS_DIR="$HOME/Library/Application Support/studio-models"

looks() {
	B="" D="" G="" Y="" R="" N=""
	[ -t 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-}" != dumb ] || return 0
	E=$(printf '\033')
	B="${E}[1m" D="${E}[2m" G="${E}[32m" Y="${E}[33m" R="${E}[31m" N="${E}[0m"
}
title() { printf '\n  %s%s%s\n\n' "$B" "$*" "$N"; }
ok() { printf '   %s✔%s %s\n' "$G" "$N" "$*"; }
note() { printf '   %s%s%s\n' "$D" "$*" "$N"; }
warn() { printf '   %s!%s %s\n' "$Y" "$N" "$*"; }
wait_note() { printf '   ⏳ %s…\n' "$*"; }
fail() { printf '   %s✘ %s%s\n' "$R" "$*" "$N" >&2; exit 1; }
# ask <question>: 0 for yes. --yes answers yes; with no terminal to ask in: no.
ask() {
	[ "$YES" = no ] || return 0
	if ! (: <"$TTY") 2>/dev/null; then note "$1 (no terminal to ask in: no; arietta $CMD --yes to go on)" && return 1; fi
	printf '   %s?%s %s %s[y/N]%s ' "$Y" "$N" "$1" "$D" "$N"
	answer=""
	read -r answer <"$TTY" || true
	case "$answer" in [yY]*) return 0 ;; *) return 1 ;; esac
}

docker_on() { "$DOCKER" info >/dev/null 2>&1 || fail "Docker isn't running. Open Docker, then try again."; }
exists() { "$DOCKER" container inspect "$NAME" >/dev/null 2>&1; }
need() { exists || fail "There's no studio on this computer. To set one up: /start in bot father, on Telegram."; }
running() { [ "$("$DOCKER" container inspect -f '{{.State.Running}}' "$NAME" 2>/dev/null || echo false)" = true ]; }
joined() { "$DOCKER" exec "$NAME" sh -c 'grep -q "^STUDIO_KEY=" /workspace/secrets/.env' >/dev/null 2>&1; }
version() { "$DOCKER" exec "$NAME" python -m studio.run repoupdate state 2>/dev/null | sed -n 's/.*"running": *"\([0-9][^"+]*\).*/\1/p'; }
updates_on() { [ -f "$PLIST" ] || [ -f "$HERE/update" ] || [ -f "$UNITS/arietta-update.timer" ] || crontab -l 2>/dev/null | grep -q '# arietta-update$'; }
# What the studio is doing that a stop would end (workers, an account's agent, a call): one line, or nothing
working() {
	running || return 0
	"$DOCKER" exec "$NAME" python -m studio.run repoupdate busy 2>/dev/null | sed -n 's/^busy: //p' | tr '\n' ',' |
		sed 's/,$//; s/,/, /g'
}
careful() {
	work=$(working)
	[ -n "$work" ] || return 0
	warn "Your studio is working right now ($work): this ends that work."
	ask "Go on anyway?" || { note "Nothing changed." && exit 1; }
}

status() {
	title "✨ Arietta Studio"
	if ! exists; then
		note "No studio on this computer. To set one up: /start in bot father, on Telegram."
	elif running; then
		v=$(version)
		if joined; then ok "Running${v:+ · version $v} · connected"; else warn "Running${v:+ · version $v}, not connected yet"; fi
		work=$(working)
		[ -z "$work" ] || note "Working on: $work"
	else
		warn "Stopped. To start it: arietta start"
	fi
	if updates_on; then ok "Updates: on, they come by themselves"; else warn "Updates: off. To turn them on: arietta update"; fi
	[ ! -f "$HERE/mac-models" ] || ok "Voice on this Mac: on"
	printf '\n'
	note "Every command: arietta help"
}

# act <docker command> <what it says while it waits> <what it says after>
act() {
	need
	wait_note "$2"
	"$DOCKER" "$1" "$NAME" >/dev/null 2>&1 || fail "Docker couldn't $1 it. What it said: docker logs --tail 20 $NAME"
	ok "$3"
}

uninstall() {
	title "🗑  Remove Arietta Studio from this computer"
	note "This deletes, on this computer only:"
	note "  • your studio and its files here: videos, audio, its keys and sign-ins"
	note "  • its updates, the voice tools on a Mac, and this arietta command"
	note "What your studio saved to GitHub stays there."
	printf '\n'
	if [ "$YES" = no ]; then
		if ! (: <"$TTY") 2>/dev/null; then note "No terminal to ask in: nothing removed (arietta uninstall --yes removes it all)." && exit 1; fi
		printf '   %s?%s Type %sdelete%s to remove everything: ' "$Y" "$N" "$B" "$N"
		answer=""
		read -r answer <"$TTY" || true
		[ "$answer" = delete ] || { note "Nothing removed." && exit 1; }
	fi
	wait_note "Removing your studio"
	"$DOCKER" exec "$NAME" studio node leave >/dev/null 2>&1 || true # (the relay keeps nothing of this computer)
	"$DOCKER" rm -f "$NAME" >/dev/null 2>&1 || true
	"$DOCKER" volume rm arietta-work arietta-home >/dev/null 2>&1 || true
	"$DOCKER" volume rm tc-studio-work tc-studio-home >/dev/null 2>&1 || true # a studio from before the name Arietta
	images=$("$DOCKER" image ls -q "${IMAGE%:*}" 2>/dev/null | sort -u)
	# shellcheck disable=SC2086 # one image id a word
	[ -z "$images" ] || "$DOCKER" image rm -f $images >/dev/null 2>&1 || true
	ok "Your studio and its files are gone"
	if [ -f "$PLIST" ]; then launchctl unload "$PLIST" >/dev/null 2>&1 || true; fi
	rm -f "$PLIST"
	if [ -f "$UNITS/arietta-update.timer" ]; then
		systemctl --user disable --now arietta-update.timer >/dev/null 2>&1 || true
		rm -f "$UNITS/arietta-update.timer" "$UNITS/arietta-update.service"
		systemctl --user daemon-reload >/dev/null 2>&1 || true
	fi
	[ ! -f "$HERE/update" ] || schtasks.exe /delete /f /tn "Arietta Studio updates" </dev/null >/dev/null 2>&1 || true
	if crontab -l 2>/dev/null | grep -q '# arietta-update$'; then
		crontab -l 2>/dev/null | grep -v '# arietta-update$' | crontab - || true
	fi
	ok "Its updates are off"
	uv=$(command -v uv 2>/dev/null || echo "$HOME/.local/bin/uv")
	if [ -x "$uv" ] && "$uv" tool list 2>/dev/null | grep -q '^arietta-studio-models'; then
		wait_note "Removing the voice tools"
		"$("$uv" tool dir --bin)/studio-models" uninstall >/dev/null 2>&1 || true
		"$uv" tool uninstall arietta-studio-models >/dev/null 2>&1 || true
	fi
	if [ -d "$MODELS_DIR" ] || [ -f "$HERE/mac-models" ]; then rm -rf "$MODELS_DIR" && ok "The voice tools are gone"; fi
	for rc in "$HOME/.zshrc" "$HOME/.bashrc"; do
		if grep -qs '# arietta$' "$rc"; then
			grep -v '# arietta$' "$rc" >"$rc.arietta" || true
			cat "$rc.arietta" >"$rc" && rm -f "$rc.arietta"
		fi
	done
	rm -rf "$HERE"
	ok "arietta is gone"
	printf '\n  %s🎉 Done: nothing of your studio is left on this computer.%s\n' "$B" "$N"
	printf '  👉 To start fresh: /start in bot father, on Telegram.\n'
	printf '  💡 Was this one more computer of a studio? Ask your assistant to stop using it.\n\n'
}

usage() {
	title "✨ arietta: your studio on this computer"
	printf '   %-22s %s\n' \
		"arietta status" "Is it running? Its version and updates" \
		"arietta start" "Start it" \
		"arietta stop" "Stop it, until you start it again" \
		"arietta restart" "Stop it and start it again" \
		"arietta logs" "What it is doing right now (Ctrl-C stops watching)" \
		"arietta update" "The newest version, now (it also comes by itself)" \
		"arietta setup" "Your studio's set-up page again (a studio in Microsoft Teams)" \
		"arietta models" "Voice on this Mac (Apple Silicon)" \
		"arietta shell" "A terminal inside your studio (for experts)" \
		"arietta uninstall" "Remove your studio and everything of it from this computer"
	printf '\n'
}

main() {
	looks
	CMD="${1:-help}" YES=no
	case "${2:-}" in --yes | -y) YES=yes ;; esac
	case "$CMD" in
	help | -h | --help) usage && return 0 ;;
	update | setup | models)
		[ -f "$HERE/install.sh" ] || fail "This computer's install script is missing: run the install command from bot father again."
		export DOCKER # (it may be one this terminal doesn't see by its name)
		exec /bin/sh "$HERE/install.sh" "--$CMD"
		;;
	status | start | stop | restart | logs | shell | uninstall) docker_on ;;
	*) usage && return 2 ;;
	esac
	case "$CMD" in
	status) status ;;
	start) act start "Starting your studio" "Your studio runs." ;;
	stop) need && careful && act stop "Stopping your studio (up to 10 seconds)" "Your studio is stopped. To start it again: arietta start" ;;
	restart) need && careful && act restart "Restarting your studio (up to 10 seconds)" "Your studio runs again." ;;
	logs) need && note "Ctrl-C stops watching (your studio keeps running)." && exec "$DOCKER" logs -f --tail 50 "$NAME" ;;
	shell)
		need
		running || fail "Your studio is stopped. To start it: arietta start"
		exec "$DOCKER" exec -it -u vscode -w /workspace "$NAME" bash -l
		;;
	uninstall) uninstall ;;
	esac
}

main "$@"
ARIETTA
	chmod +x "$HERE/bin/arietta"
	shell="${SHELL:-sh}" line="export PATH=\"$HERE/bin:\$PATH\" # arietta"
	for rc in "$HOME/.zshrc" "$HOME/.bashrc"; do
		if [ -f "$rc" ] || [ "$rc" = "$HOME/.${shell##*/}rc" ]; then
			grep -qs '# arietta$' "$rc" || printf '\n%s\n' "$line" >>"$rc"
		fi
	done
}
# Windows puts Ubuntu to sleep a few seconds after its last window closes, and every scheduler in Ubuntu with it (tried on
# WSL 3.0, Dec 2026); the studio itself runs on, in Docker Desktop. So Windows' own scheduler wakes Ubuntu for a look, while
# this person is signed in to Windows. conhost --headless: no window comes up.
updater_windows() {
	command -v schtasks.exe >/dev/null 2>&1 && [ -n "${WSL_DISTRO_NAME:-}" ] || return 1
	printf '#!/bin/sh\n# Windows starts this every 15 minutes (Task Scheduler: %s)\nDOCKER="%s" /bin/sh "%s" --update --auto >>"%s/update.log" 2>&1\n' \
		"$TASK" "$1" "$2" "$HERE" >"$HERE/update"
	(cd "$WINDOWS" 2>/dev/null; schtasks.exe /create /f /tn "$TASK" /sc minute /mo 15 \
		/tr "conhost.exe --headless wsl.exe -d $WSL_DISTRO_NAME -u $(id -un) -- /bin/sh $HERE/update") </dev/null >>"$LOG" 2>&1 || return 1
	units="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
	if [ -f "$units/arietta-update.timer" ]; then # (from before: one updater is enough)
		systemctl --user disable --now arietta-update.timer >/dev/null 2>&1 || true
		rm -f "$units/arietta-update.timer" "$units/arietta-update.service"
	fi
	how="Windows' Task Scheduler: $TASK, every 15 minutes; log: $HERE/update.log"
}
updater_systemd() {
	command -v systemctl >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1 || return 1
	units="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
	mkdir -p "$units"
	printf '[Unit]\nDescription=Arietta Studio: the update the studio asked for\n\n[Service]\nType=oneshot\nEnvironment="DOCKER=%s"\nExecStart=/bin/sh "%s" --update --auto\n' \
		"$1" "$2" >"$units/arietta-update.service"
	printf '[Unit]\nDescription=Arietta Studio: updates, every 15 minutes\n\n[Timer]\nOnBootSec=5min\nOnUnitActiveSec=15min\n\n[Install]\nWantedBy=timers.target\n' \
		>"$units/arietta-update.timer"
	systemctl --user daemon-reload >/dev/null 2>&1 &&
		systemctl --user enable --now arietta-update.timer >/dev/null 2>&1 || return 1
	# Without lingering, user timers stop when you log out; allowed for yourself on most systems.
	loginctl enable-linger "$(id -un)" >/dev/null 2>&1 || true
	how="systemd: arietta-update.timer, every 15 minutes"
	case "$(loginctl show-user "$(id -un)" -p Linger 2>/dev/null)" in
	*=no) hint="They come while you are signed in to this computer. To get them always: sudo loginctl enable-linger $(id -un)" ;;
	esac
}
updater_launchd() {
	command -v launchctl >/dev/null 2>&1 || return 1
	mkdir -p "$HOME/Library/LaunchAgents"
	plist="$HOME/Library/LaunchAgents/studio.arietta.update.plist"
	cat >"$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>Label</key><string>studio.arietta.update</string>
  <key>ProgramArguments</key><array><string>/bin/sh</string><string>$2</string><string>--update</string><string>--auto</string></array>
  <key>EnvironmentVariables</key><dict><key>DOCKER</key><string>$1</string>
    <key>PATH</key><string>$(dirname "$1"):/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin</string></dict>
  <key>StartInterval</key><integer>900</integer><key>RunAtLoad</key><true/>
  <key>StandardOutPath</key><string>$HERE/update.log</string><key>StandardErrorPath</key><string>$HERE/update.log</string></dict></plist>
EOF
	launchctl unload "$plist" >/dev/null 2>&1 || true
	launchctl load -w "$plist" >/dev/null 2>&1 || return 1
	how="launchd, every 15 minutes; log: $HERE/update.log"
}
updater_cron() {
	command -v crontab >/dev/null 2>&1 || return 1
	line="*/15 * * * * DOCKER='$1' /bin/sh '$2' --update --auto >>'$HERE/update.log' 2>&1 # arietta-update"
	{ crontab -l 2>/dev/null | grep -v '# arietta-update$' || true; printf '%s\n' "$line"; } | crontab - || return 1
	how="cron, every 15 minutes; log: $HERE/update.log"
}
updater() {
	docker_path=$(command -v "$DOCKER") updates=yes hint=""
	if save_copy; then
		old_updater
		command_line "$docker_path"
		set -- "$1" "$docker_path" "$HERE/install.sh"
		if { [ "$1" = mac ] && updater_launchd "$2" "$3"; } || { [ "$1" = wsl ] && updater_windows "$2" "$3"; } ||
			{ [ "$1" != mac ] && updater_systemd "$2" "$3"; } ||
			updater_cron "$2" "$3"; then
			ok "On: your studio keeps itself up to date"
			note "($how)"
			[ -z "$hint" ] || note "$hint"
			return 0
		fi
	fi
	updates=no && warn "No scheduler here: update now and then with $(later update)"
}

# ── The Mac model runner and a studio in Teams: install/mac-models.sh and teams.sh go here, as bot father serves this ──
# ── The Mac model runner (go-live M1, M2): Apple Silicon only, if the owner wants it ─────────────────────────
# Part of install.sh: bot father puts it in where that says __MAC_MODELS__.
# A small native service that hears and speaks (and, if wanted, draws) with MLX on the Mac's GPU, on 127.0.0.1:7390,
# sandboxed to its own folder. Its wheel comes in the studio's image; uv installs it.
apple_silicon() { [ "$(uname -s)" = Darwin ] && [ "$(uname -m)" = arm64 ]; }
# 0 when the runner was installed just now (the studio must start again to learn its address), 1 otherwise.
mac_runner() {
	apple_silicon || return 1
	if models_old; then models_update && return 1; fi
	if [ -f "$MODELS_MARK" ]; then ok "Installed already (studio-models status), and your studio uses it." && return 1; fi
	models_size
	note "Your assistant hears voice notes and speaks much faster, on this Mac's own chip."
	[ "${ROLE:-}" != node ] || note "Worth it here if this Mac may take over when your main computer is off."
	note "About $size GB, downloaded once. Private: sandboxed, and it never goes online after that."
	if ! ask "Add it?" "${STUDIO_MAC_MODELS:-}"; then note "Skipped. To add it later: $(later models)" && return 1; fi
	images=""
	if ask "Pictures too (about 24 GB more)?" "${STUDIO_MAC_IMAGES:-}"; then images="--images"; fi
	models_get
}
# About how many GB the models take: the assistant's own voices come on a Mac with 16 GB of memory or more
models_size() {
	size=2
	if [ "$(sysctl -n hw.memsize 2>/dev/null || echo 0)" -ge 17179869184 ]; then size=9; fi
}
# The tools and their models ($images: --images, or nothing), then the mark: 0, or 1 when something went wrong. What is
# there already is not downloaded again, and a runner that runs starts again with the new version.
models_get() {
	rc=0
	models_size
	[ -z "$images" ] || size=$((size + 24))
	UV=$(command -v uv 2>/dev/null || echo "$HOME/.local/bin/uv")
	if [ ! -x "$UV" ] && ! doing "Getting uv (the tool that installs it)" get_uv; then
		warn "Couldn't get uv (astral.sh/uv). Your studio works without the runner; to add it later: $(later models)" && return 1
	fi
	doing "Installing the voice tools" models_tools || rc=$?
	if [ "$rc" = 3 ]; then note "This studio version brings no model runner yet: nothing installed." && return 1; fi
	[ "$rc" = 0 ] || { tail -n 4 "$OUT" >&2 && warn "Couldn't install it (above). Your studio works without it; try again: $(later models)" && return 1; }
	ok "Voice tools installed ($took)"
	export HF_HUB_DISABLE_PROGRESS_BARS=1 HF_HUB_VERBOSITY=error PYTHONUNBUFFERED=1 # our own progress, not theirs
	SHOW=fetched
	# shellcheck disable=SC2086 # $images is one option or nothing
	doing "Downloading the voice models" "$("$UV" tool dir --bin)/studio-models" install $images || rc=$?
	SHOW=""
	[ "$rc" = 0 ] || { tail -n 4 "$OUT" >&2 && warn "The model runner didn't start (above). Your studio works without it; try again: $(later models)" && return 1; }
	ok "Voice models ready ($took)"
	mkdir -p "$HERE" && printf '%s\n%s\n' "$MODELS_URL" "$(printf '%s\n' "$HERE"/wheels/*.whl | wheel_version)" >"$MODELS_MARK"
}
wheel_version() { sed -n 's/^.*arietta_studio_models-\([^/]*\)-py3-none-any\.whl$/\1/p' | tail -n 1; }
# The runner is here, and the studio that runs brings another version of it ($want): 0
models_old() {
	[ -f "$MODELS_MARK" ] && apple_silicon || return 1
	want=$("$DOCKER" exec "$NAME" ls /opt/studio/wheels 2>/dev/null | wheel_version) || want=""
	[ -n "$want" ] && [ "$want" != "$(sed -n 2p "$MODELS_MARK")" ]
}
# That version, from the image the studio runs, with pictures if this Mac has them; no question: the owner said yes once
models_renew() {
	IMAGE=$("$DOCKER" container inspect -f '{{.Image}}' "$NAME") images=""
	if grep -qs -e '<string>--images</string>' "$MODELS_PLIST" "$MODELS_PLIST_OLD"; then images="--images"; fi
	models_get
}
# After an update by hand (and in --models)
models_update() {
	models_old || return 0
	printf '\n  %s🎤 The voice on this Mac, version %s%s\n' "$B" "$want" "$N"
	finish "do it later" "Your studio works as before. To go on: $(later models)"
	models_renew || true
	go_on
}
# In --update --auto: one log line; never during a call or a job, and never the last of the disk
models_auto() {
	last=0
	if ! models_old || ! idle; then return 0; fi
	free=$(free_kb "$HOME")
	if [ "${free:-0}" -lt $((MODELS_FREE * 1048576)) ]; then
		log "the voice on this Mac waits for $MODELS_FREE GB of free space (version $want)"
	elif models_renew >/dev/null 2>&1; then
		log "✔ the voice on this Mac: version $want"
	else
		log "couldn't bring the voice on this Mac to version $want (offline?); next try in 15 minutes"
	fi
}
get_uv() { command -v curl >/dev/null && curl -LsSf https://astral.sh/uv/install.sh | UV_NO_MODIFY_PATH=1 sh && [ -x "$UV" ]; }
# The runner's tools: its wheel out of the studio's image (3: there is none), installed by uv with the Python the
# wheel asks for (uv fetches it when the Mac has an older one: 3.11 is common).
models_tools() {
	wheel=$(mac_runner_wheel) || return 3
	py=$(unzip -p "$wheel" '*.dist-info/METADATA' 2>/dev/null | sed -n 's/^Requires-Python: *[>=~]* *\([0-9][0-9.]*\).*/\1/p') || py=""
	# The runner under its name from before Arietta: two tools can't both own the command studio-models
	if "$UV" tool list 2>/dev/null | grep -q '^tconnection-studio-models'; then "$UV" tool uninstall tconnection-studio-models; fi
	UV_PYTHON_DOWNLOADS=automatic "$UV" tool install --python "${py:-3.12}" "${wheel}[mac]"
}
# How far the models' download got (the size of their folder); then that the runner starts
fetched() {
	if grep -q '^▸ Started' "$OUT" 2>/dev/null; then printf 'starting it · ' && return 0; fi
	du -sk "$MODELS_DIR/models" 2>/dev/null | {
		read -r kb _ && printf '%s.%s of about %s GB · ' $((kb / 1048576)) $((kb % 1048576 * 10 / 1048576)) "$size"
	} || true
}
# The studio again, now with the runner's address (M2): the same image, volumes and options. $@: the join code,
# when the studio has not traded it yet.
models_restart() {
	"$DOCKER" container inspect "$NAME" >/dev/null 2>&1 || return 0
	image=$("$DOCKER" container inspect -f '{{.Config.Image}}' "$NAME")
	doing "Starting your studio again with it (its files stay)" restart "$image" "$@" || fail "The studio couldn't start again. Run: $(later models)"
	ok "Your studio uses the model runner"
}
# --models: the Mac step on its own, any time after the install.
models_step() {
	apple_silicon || fail "The model runner is for Apple Silicon Macs only."
	mkdir -p "$HERE" && : >"$LOG" && printf '\n  %s🎤 Voice on this Mac%s\n' "$B" "$N"
	check_docker mac
	# The runner's wheel from the image the studio runs: it matches the studio's engine
	if "$DOCKER" container inspect "$NAME" >/dev/null 2>&1; then IMAGE=$("$DOCKER" container inspect -f '{{.Config.Image}}' "$NAME"); fi
	mac_runner || return 0
	if "$DOCKER" container inspect "$NAME" >/dev/null 2>&1 && ! joined; then
		note "Your studio hasn't joined yet: it gets the runner's address when it starts again (an update, or $(later models))."
		return 0
	fi
	models_restart
}
# The runner's wheel, out of the studio's image into $HERE/wheels; prints its path.
mac_runner_wheel() {
	rm -rf "$HERE/wheels" && mkdir -p "$HERE/wheels"
	box=$("$DOCKER" create "$IMAGE") || return 1
	copied=no found=""
	if "$DOCKER" cp "$box:/opt/studio/wheels/." "$HERE/wheels/" >/dev/null 2>&1; then copied=yes; fi
	"$DOCKER" rm "$box" >/dev/null 2>&1 || true
	[ "$copied" = yes ] || return 1
	for wheel in "$HERE"/wheels/arietta_studio_models-*-py3-none-any.whl; do if [ -f "$wheel" ]; then found="$wheel"; fi; done
	[ -n "$found" ] && printf '%s\n' "$found"
}
# ── A studio for Microsoft Teams, without Telegram ───────────────────────────────────────────────────────────────
# Part of install.sh: bot father puts it in where that says __TEAMS__.
# The page https://<relay>/install/teams gives the line, with teams-<key> after the join code. The studio then asks its
# owner everything on its own page (name, work email, Microsoft bot): opened here, in this computer's browser.
AGAIN="Ask bot father for a new code with /start, or write /help."
check_chat() {
	case "$CHAT" in
	"") return 0 ;;
	*[!A-Za-z0-9_-]*) ;;
	teams-*) if [ "${#CHAT}" -eq 28 ]; then AGAIN="Open $RELAY_URL/install/teams for a new line." && return 0; fi ;;
	esac
	fail "The end of the line is missing. Copy the whole line again: $RELAY_URL/install/teams"
}
# The address of the studio's own page, once it answers from outside ($1: how many seconds it may take). It is a key to that
# page, so it goes to the screen and the browser only, never into a log. Nothing: a studio on Telegram.
# Only an address of that form: on Windows a browser is opened by a program that would run what stands behind an & in it.
page_link() {
	"$DOCKER" exec "$NAME" studio node setup-link --wait "$1" 2>/dev/null |
		grep -E '^https://[A-Za-z0-9.-]+(:[0-9]+)?/setup#t=[A-Za-z0-9._~-]+$' | tail -n 1
}
page_ready() {
	if [ -z "${asked:-}" ]; then
		(umask 077 && page_link 180 >"$HERE/page.new"; mv "$HERE/page.new" "$HERE/page") 2>/dev/null &
		asked=$!
	fi
	gone "$asked"
}
# In this computer's browser; 1 when there is none here (a server, over SSH): the address is on the screen
browse() {
	[ -z "${SSH_CONNECTION:-}" ] || return 1
	case "$(platform)" in
	mac) open "$1" ;;
	wsl) (cd /mnt/c && cmd.exe /c start "" "$1") ;;
	*) if [ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then return 1; else xdg-open "$1"; fi ;;
	esac >/dev/null 2>&1
}
setup_page() {
	asked="" && rm -f "$HERE/page" "$HERE/page.new"
	spin 240 "Opening your studio's own page" page_ready || true
	page=$(cat "$HERE/page" 2>/dev/null) || page=""
	rm -f "$HERE/page" "$HERE/page.new"
	[ -n "$page" ] || return 1
	if browse "$page"; then
		say "  👉 Go on in your browser: your studio's own page is open there."
		say "     Nothing opened? Open this address yourself:"
	else
		say "  👉 Go on in your browser. Open your studio's own page, on any computer:"
	fi
	say "     ${B}$page${N}"
	say "     It is only for you: whoever has the address can open the page."
}
teams_summary() {
	say "  ${B}🎉 All set: your studio runs on this computer.${N}"
	if [ "$1" = yes ] && setup_page; then return 0; fi
	say "  👉 It is still connecting. In a few minutes, run in a new terminal window: ${B}arietta setup${N}"
}
# The same line again on a computer whose studio waits for its owner: its page, instead of "a studio already runs"
teams_again() {
	[ -n "$CHAT" ] && [ "$ROLE" = hub ] && running && [ -n "$(page_link 0)" ] || return 1
	ok "Your studio is on this computer already."
	say "" && setup_page && say ""
}
# --setup (arietta setup): that page again, for as long as the sign-up takes, and later for another bot or a new secret
setup_again() {
	"$DOCKER" container inspect "$NAME" >/dev/null 2>&1 || fail "There's no studio on this computer yet. To set one up: $RELAY_URL/install/teams"
	running || fail "Your studio is stopped: start it first (arietta start)."
	mkdir -p "$HERE" && printf '\n'
	joined || fail "Your studio is still connecting. Try again in a few minutes."
	setup_page || fail "This page is for a studio in Microsoft Teams only. Yours is on Telegram: go on in the chat with your bot."
	printf '\n'
}

# ── The install ──────────────────────────────────────────────────────────────────────────────────────────
summary() {
	say ""
	if [ "$ROLE" = node ] && [ -z "$BEFORE" ]; then
		say "  ${B}🎉 Done: this computer is part of your studio now.${N}"
		say "  👉 In a minute your assistant asks you in your chat what it may do:"
		say "     take over when your main computer is off, share the work, or only lend its power."
	elif [ -n "$BEFORE" ]; then
		say "  ${B}🎉 Your studio from before runs again on this computer: its files were still here.${N}"
		say "  👉 Go on in the chat with your own bot. For a new studio instead: arietta uninstall, then a new line."
	elif [ -n "$CHAT" ]; then teams_summary "$1"
	elif [ "$1" = yes ]; then
		say "  ${B}🎉 All set: your studio runs on this computer.${N}"
		say "  👉 Next: go back to Telegram. Bot father is writing to you there."
	else
		say "  ${B}⏳ Almost there: your studio is still connecting.${N}"
		say "  👉 Bot father writes to you in Telegram as soon as it's in."
	fi
	say "  💡 Keep this computer on: your studio works while you're away."
	[ "$where" = linux ] || say "  🐳 After a restart it runs once Docker is open. Docker can open by itself: its Settings, General, Start when you sign in"
	[ "$updates" = no ] || say "  🔄 Updates come by themselves. Sooner: ask your assistant, or run $(later update)"
	say "  💻 Start, stop, restart or remove it: arietta help (in a new terminal window)"
	say ""
}
main() {
	looks
	case "${1:-}" in --*) find_docker "$(platform)" ;; esac
	case "${1:-} ${2:-}" in
	"--update --auto") update_auto; return 0 ;;
	"--update "*) renamed; renamed_container; update_now; return 0 ;;
	"--models "*) renamed; renamed_container; models_step; return 0 ;;
	"--setup "*) setup_again; return 0 ;;
	esac
	code="${1:-}" CHAT="${2:-}" BEFORE=""
	check_code "$code" && check_chat
	read_code "$code"
	where=$(platform)
	[ "$where" != other ] || fail "This installer is for Linux, macOS and Windows with WSL2. On Windows, run it in your WSL terminal."
	renamed
	mkdir -p "$HERE" && : >"$LOG"
	if apple_silicon; then STEPS=5; fi
	printf '\n  %s✨ Arietta Studio%s\n' "$B" "$N"
	if [ "$ROLE" = node ]; then say "  ➕ Adding this computer to your studio."; else say "  Setting up your studio on this computer."; fi
	step 1 🐳 "Docker"
	check_docker "$where"
	ok "Docker is ready"
	renamed_container
	check_free
	check_room "$where"
	step 2 📦 "Getting your studio"
	[ "$ROLE" = node ] || note "Meanwhile, have two sign-ins ready: GitHub (free) and your assistant's AI: Claude (a paid plan, Pro or higher), or an API key from OpenAI or LITIT Inference."
	pull "$IMAGE"
	ok "Downloaded ($took)"
	if [ "$ROLE" = node ]; then step 3 🔗 "Joining your studio"; else step 3 🚀 "Starting your studio"; fi
	start "$code"
	joined=yes && wait_joined || joined=no
	step 4 🔄 "Updates"
	updater "$where" || updates=no # (whatever goes wrong there: the studio runs, and the person hears the rest)
	if [ "$STEPS" = 5 ]; then
		step 5 🎤 "Voice on this Mac (optional)"
		if mac_runner; then
			if joined; then models_restart; else models_restart -e STUDIO_JOIN_CODE="$code" ${CHAT:+-e STUDIO_CHAT="$CHAT"}; fi
		fi
	fi
	summary "$joined"
}

main "$@"
