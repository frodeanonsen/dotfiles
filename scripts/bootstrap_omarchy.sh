#!/usr/bin/env bash
# Sets up an omarchy host from this repo, start to finish. Run it once after
# cloning to ~/.dotfiles, and again after pulling; every step is idempotent.
#
# What differs between machines is in config/omarchy/hosts/<hostname>/:
# home_links (extra links, read by link_config.sh), packages (extra
# packages, read by install_omarchy_packages.sh), units (extra user units)
# and system/ (root-owned files, read by install_omarchy_system.sh). A new
# machine needs no dir there to get the shared setup.
set -eu

dotfiles="${DOTFILES:-$HOME/.dotfiles}"
scripts="$dotfiles/scripts"
host="${DOTFILES_HOST:-$(hostname)}"
# uucp owns /dev/ttyUSB* and /dev/ttyACM* on arch (dialout elsewhere).
user_groups="uucp"
bashrc_line='[ -f ~/.dotfiles/config/bash/omarchy.bash ] && source ~/.dotfiles/config/bash/omarchy.bash'

if [ "${1:-}" = "--help" ] || [ "${1:-}" = "-h" ]; then
	echo "Usage: scripts/bootstrap_omarchy.sh [--help] [--dry-run] [--force] [--skip-root]"
	echo
	echo "Options:"
	echo "  --help, -h   Show this help message"
	echo "  --dry-run    Report what would change, touch nothing"
	echo "  --force      Let link_config.sh replace existing configs, backing them"
	echo "               up first; what a fresh omarchy install needs"
	echo "  --skip-root  Skip the package and system file steps, which need root"
	echo
	echo "Steps: link configs, hook config/bash/omarchy.bash into ~/.bashrc,"
	echo "install packages, install this host's system files, add the user to"
	echo "extra groups, start the ssh server, set up the vnc server, enable user units,"
	echo "switch the screensaver off, make iCloud Mail the mailto handler,"
	echo "install Brave Origin and make it the default browser, hook omazed into"
	echo "the theme and font switches, install the OmaControl shell plugin,"
	echo "re-render the theme templates."
	exit 0
fi

dry_run=false
force=false
skip_root=false
for arg in "$@"; do
	case "$arg" in
	--dry-run) dry_run=true ;;
	--force) force=true ;;
	--skip-root) skip_root=true ;;
	*)
		echo "unknown option: $arg" >&2
		echo "try: scripts/bootstrap_omarchy.sh --help" >&2
		exit 1
		;;
	esac
done

# A non-interactive shell (ssh without a tty) does not get omarchy's env, and
# without OMARCHY_PATH the theme commands look for themes under /themes. Same
# fallback as config/hypr/hyprland.lua.
export OMARCHY_PATH="${OMARCHY_PATH:-/usr/share/omarchy}"

if ! command -v omarchy >/dev/null 2>&1; then
	echo "omarchy not found; this script is for omarchy hosts" >&2
	exit 1
fi

step() {
	echo
	echo "== $1"
}

# Strips comments and blank lines from a one-entry-per-line list file.
read_list() {
	[ -f "$1" ] || return 0
	sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]].*//' "$1" | grep -v '^$' || true
}

pass_through=""
[ "$dry_run" = true ] && pass_through="--dry-run"

step "link configs ($host)"
link_args="$pass_through"
[ "$force" = true ] && link_args="$link_args --force"
# Stops here on conflicts, before anything is built on half-linked configs.
# shellcheck disable=SC2086
"$scripts/link_config.sh" $link_args

step "bash loader in ~/.bashrc"
if grep -qF 'config/bash/omarchy.bash' "$HOME/.bashrc" 2>/dev/null; then
	echo "ok, already sourced"
elif [ "$dry_run" = true ]; then
	echo "would append: $bashrc_line"
else
	printf '\n%s\n' "$bashrc_line" >>"$HOME/.bashrc"
	echo "appended to ~/.bashrc"
fi

if [ "$skip_root" = true ]; then
	step "packages and system files"
	echo "skipped; run these from a terminal later:"
	echo "  scripts/install_omarchy_packages.sh"
	echo "  scripts/install_omarchy_system.sh"
	echo "  sudo usermod -aG ${user_groups// /,} $USER"
else
	step "packages"
	# shellcheck disable=SC2086
	"$scripts/install_omarchy_packages.sh" $pass_through

	step "system files ($host)"
	# shellcheck disable=SC2086
	"$scripts/install_omarchy_system.sh" $pass_through

	step "groups"
	for group in $user_groups; do
		if id -nG "$USER" | tr ' ' '\n' | grep -qx "$group"; then
			echo "$group: ok, already a member"
		elif [ "$dry_run" = true ]; then
			echo "$group: would add $USER"
		else
			sudo usermod -aG "$group" "$USER"
			echo "$group: added $USER, takes effect at next login"
		fi
	done

	# Every host is reached over ssh (bodbook has no screen of its own in
	# daily use), so sshd must come up on boot and ufw must let port 22 in,
	# rate limited like omarchy-setup-security-sshd does. The authorized keys
	# are machine-local; a new host adds them with that omarchy command, which
	# also turns password logins off once a key is in place.
	step "ssh server"
	if systemctl is-enabled --quiet sshd && systemctl is-active --quiet sshd; then
		echo "sshd: ok, enabled and running"
	elif [ "$dry_run" = true ]; then
		echo "sshd: would enable and start"
	else
		sudo systemctl enable --now sshd
		echo "sshd: enabled and started"
	fi
	# The LAN gets in unlimited: ufw's limit is six new connections per 30 s
	# per source, and the other machines open ssh sessions in bursts (control
	# master, editors, bar scripts), after which ufw rejects the next login as
	# "connection refused". The rule goes first; ufw takes the first match.
	ufw_changed=false
	if sudo ufw status | grep -Eq '^22/tcp +ALLOW +192\.168\.0\.0/16'; then
		echo "ufw: ok, port 22 open for the lan"
	elif [ "$dry_run" = true ]; then
		echo "ufw: would allow 22/tcp from 192.168.0.0/16"
	else
		sudo ufw insert 1 allow from 192.168.0.0/16 to any port 22 proto tcp comment "ssh-lan" >/dev/null
		ufw_changed=true
		echo "ufw: port 22 open for the lan"
	fi
	if sudo ufw status | grep -Eq '^22/tcp +LIMIT'; then
		echo "ufw: ok, port 22 rate limited for the rest"
	elif [ "$dry_run" = true ]; then
		echo "ufw: would limit 22/tcp"
	else
		sudo ufw limit 22/tcp comment "omarchy-sshd" >/dev/null
		ufw_changed=true
		echo "ufw: port 22 rate limited for the rest"
	fi
	[ "$ufw_changed" = true ] && sudo ufw reload >/dev/null
	if [ ! -s "$HOME/.ssh/authorized_keys" ]; then
		echo "no ~/.ssh/authorized_keys yet; authorize a key with: omarchy-setup-security-sshd"
	fi

	# wayvnc.service (in config/omarchy/units) serves the Hyprland session on
	# 5900; only the LAN gets in.
	step "vnc firewall"
	if sudo ufw status | grep -Eq '^5900/tcp +ALLOW +192\.168\.0\.0/16'; then
		echo "ufw: ok, port 5900 open for the lan"
	elif [ "$dry_run" = true ]; then
		echo "ufw: would allow 5900/tcp from 192.168.0.0/16"
	else
		sudo ufw allow from 192.168.0.0/16 to any port 5900 proto tcp comment "vnc-lan" >/dev/null
		sudo ufw reload >/dev/null
		echo "ufw: port 5900 open for the lan"
	fi
fi

# wayvnc's config holds the password, so it is written here rather than linked
# from the repo, with a random password and a fresh RSA key (the RSA-AES
# security type, which TigerVNC's viewer speaks, encrypts the session). An
# existing config is left alone. Before the user units step, so wayvnc starts
# with it; without one it listens on localhost only.
step "vnc server config"
vnc_dir="$HOME/.config/wayvnc"
if [ -s "$vnc_dir/config" ]; then
	echo "ok, $vnc_dir/config exists"
elif [ "$dry_run" = true ]; then
	echo "would write $vnc_dir/config with a random password and an RSA key"
else
	mkdir -p "$vnc_dir"
	chmod 700 "$vnc_dir"
	[ -s "$vnc_dir/rsa_key.pem" ] || ssh-keygen -q -m pem -t rsa -N "" -f "$vnc_dir/rsa_key.pem"
	vnc_password="$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 20 || true)"
	(
		umask 077
		cat >"$vnc_dir/config" <<-EOF
			use_relative_paths=true
			address=0.0.0.0
			enable_auth=true
			username=$USER
			password=$vnc_password
			rsa_private_key_file=rsa_key.pem
		EOF
	)
	echo "wrote $vnc_dir/config; user $USER, the password is in that file"
fi

step "user units"
units="$(read_list "$dotfiles/config/omarchy/units") $(read_list "$dotfiles/config/omarchy/hosts/$host/units")"
[ "$dry_run" = true ] || systemctl --user daemon-reload
for unit in $units; do
	if systemctl --user is-enabled --quiet "$unit" 2>/dev/null && systemctl --user is-active --quiet "$unit"; then
		echo "$unit: ok, enabled and running"
	elif [ "$dry_run" = true ]; then
		echo "$unit: would enable and start"
	else
		systemctl --user enable --now "$unit"
		echo "$unit: enabled and started"
	fi
done

# The omarchy screensaver runs a ttfx animation in a terminal on every monitor,
# busy enough to spin up the fans; the frode.display-off shell plugin blanks
# the screens instead, so the screensaver stays switched off.
step "screensaver off"
if omarchy-toggle-enabled screensaver-off; then
	echo "ok, already off"
elif [ "$dry_run" = true ]; then
	echo "would run: omarchy-toggle screensaver-off on"
else
	omarchy-toggle screensaver-off on
	echo "switched off"
fi

step "mailto handler"
if [ "$(xdg-mime query default x-scheme-handler/mailto)" = "icloud-mail.desktop" ]; then
	echo "ok, already icloud-mail.desktop"
elif [ "$dry_run" = true ]; then
	echo "would set icloud-mail.desktop"
else
	xdg-mime default icloud-mail.desktop x-scheme-handler/mailto
	echo "set to icloud-mail.desktop"
fi

# Brave Origin comes from omarchy's own repository (brave-origin-bin, built
# for x86_64 and aarch64). `omarchy install browser` installs it and also
# writes the chromium flags, the policy dir and the widevine link, so it is
# not in config/omarchy/packages. `omarchy default browser` sets it in
# mimeapps.list; hyprland-mimeapps.list keeps routing links through
# omarchy-browser.desktop, which launches whatever is set there.
step "default browser"
if [ "$(omarchy-default-browser)" = "brave-origin" ]; then
	echo "ok, already brave-origin"
elif [ "$dry_run" = true ]; then
	command -v brave-origin >/dev/null 2>&1 || echo "would run: omarchy-install-browser brave-origin"
	echo "would run: omarchy-default-browser brave-origin"
elif ! command -v brave-origin >/dev/null 2>&1 && [ "$skip_root" = true ]; then
	echo "brave origin is not installed and --skip-root is set; later run:"
	echo "  omarchy-install-browser brave-origin && omarchy-default-browser brave-origin"
else
	command -v brave-origin >/dev/null 2>&1 || omarchy-install-browser brave-origin
	omarchy-default-browser brave-origin
	echo "set to brave-origin"
fi

# omazed (aur/omazed in config/omarchy/packages) generates a Zed theme from
# the current omarchy theme. `omazed setup` drops its hooks into
# ~/.config/omarchy/hooks/theme-set.d and font-set.d and syncs once. The
# generated themes/omazed.json lands in config/zed (linked whole) and is
# gitignored; settings.json keeps "theme": "Omazed". The font hook rewrites
# settings.json through jq, which strips its comments.
step "zed theme sync"
if [ -x "$HOME/.config/omarchy/hooks/theme-set.d/omazed" ]; then
	echo "ok, omazed hook in place"
elif ! command -v omazed >/dev/null 2>&1; then
	echo "omazed not installed; after scripts/install_omarchy_packages.sh run: omazed setup"
elif [ "$dry_run" = true ]; then
	echo "would run: omazed setup"
else
	omazed setup
	echo "set up"
fi

# OmaControl (settings window, tray gear) is a git shell plugin, cloned into
# ~/.config/omarchy/plugins by `omarchy plugin add`; `omarchy plugin update`
# keeps it current. shell.json already has it in the tray, so no --enable,
# which would rewrite the linked shell.json. It writes hypr/omacontrol.lua
# on first change; hyprland.lua loads that only when it exists.
step "omacontrol"
omacontrol_url="https://github.com/twiking/omacontrol.git"
if [ -d "$HOME/.config/omarchy/plugins/io.github.twiking.omacontrol" ]; then
	echo "ok, already installed"
elif [ "$dry_run" = true ]; then
	echo "would run: omarchy plugin add $omacontrol_url --yes"
else
	omarchy plugin add "$omacontrol_url" --yes
	echo "installed; restart the shell to load it: omarchy restart shell"
fi

# The themed/*.tpl files only turn into real configs when the theme is
# rendered; without this the starship prompt config does not exist yet.
step "theme templates"
if [ "$dry_run" = true ]; then
	echo "would run: omarchy theme refresh"
else
	omarchy theme refresh
	echo "refreshed"
fi

echo
echo "done. open a new terminal to pick up the bash config."
