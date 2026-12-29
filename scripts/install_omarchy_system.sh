#!/usr/bin/env bash
# Installs system-level files onto an omarchy host: everything below
# config/omarchy/system/ (every host) and config/omarchy/hosts/<hostname>/system/
# (this host) is copied to the same path under /. A path in both comes from
# the host's tree.
#
# The shared tree is what every machine wants (keyd's Mac Option letters, the
# SpaceMouse udev rule); the host trees are fixes for one machine's hardware.
# DOTFILES_HOST overrides the hostname, for a dry run of another host.
#
# These are root-owned files outside ~/.config, so they cannot be symlinked
# the way link_config.sh does it. Idempotent: unchanged files are skipped.
# Needs root: from a terminal that is a sudo password prompt, without one it
# is a pkexec dialog.
set -eu

dotfiles="${DOTFILES:-$HOME/.dotfiles}"
host="${DOTFILES_HOST:-$(hostname)}"
shared_root="$dotfiles/config/omarchy/system"
src_root="$dotfiles/config/omarchy/hosts/$host/system"

if [ "${1:-}" = "--help" ] || [ "${1:-}" = "-h" ]; then
	echo "Usage: scripts/install_omarchy_system.sh [--help] [--dry-run]"
	echo
	echo "Options:"
	echo "  --help, -h   Show this help message"
	echo "  --dry-run    Report what would be copied, touch nothing"
	echo
	echo "Copies $shared_root/<path> and"
	echo "$src_root/<path> to /<path> for every file, then reloads udev"
	echo "rules and re-triggers power_supply events so new rules take effect; a"
	echo "changed udev rule also re-triggers hidraw devices."
	echo "A changed NetworkManager drop-in reloads NetworkManager; a changed"
	echo "Limine drop-in rebuilds the boot image (takes effect after a reboot); a"
	echo "changed modprobe.d file rebuilds the boot image too, and its hid_apple"
	echo "options are also written to the live module parameters; a changed"
	echo "t2fand.conf restarts t2fanrd; a changed keyd config enables keyd and"
	echo "reloads it; a changed systemd unit reloads systemd; a changed"
	echo "touchbar-fn script or unit enables and restarts that service; a changed journald"
	echo "drop-in restarts journald; a changed logind drop-in reloads logind; a"
	echo "changed UPower drop-in restarts upower."
	echo "An /etc/pacman.d/options-*.conf file gets an Include line in the [options]"
	echo "section of /etc/pacman.conf when that line is missing."
	exit 0
fi

dry_run=false
for arg in "$@"; do
	case "$arg" in
	--dry-run) dry_run=true ;;
	*)
		echo "unknown option: $arg" >&2
		echo "try: scripts/install_omarchy_system.sh --help" >&2
		exit 1
		;;
	esac
done

# Published path -> source file; the host tree is read last so it wins.
declare -A src_of
for root in "$shared_root" "$src_root"; do
	[ -d "$root" ] || continue
	while IFS= read -r src; do
		src_of["${src#"$root"}"]="$src"
	done < <(find "$root" -type f)
done

if [ "${#src_of[@]}" -eq 0 ]; then
	echo "no system files for $host, nothing to install"
	exit 0
fi

as_root() {
	if [ "$(id -u)" = 0 ]; then
		"$@"
	elif [ -t 0 ]; then
		sudo "$@"
	else
		pkexec "$@"
	fi
}

# /etc/pacman.d/options-*.conf only counts once /etc/pacman.conf includes it
# from [options]. Checked on every run, also for an unchanged file, because
# omarchy-refresh-pacman rewrites pacman.conf and drops the line.
pacman_include_missing() {
	case "$1" in
	/etc/pacman.d/options-*.conf) ! grep -qxF "Include = $1" /etc/pacman.conf 2>/dev/null ;;
	*) return 1 ;;
	esac
}

changed=""
includes=""
while IFS= read -r rel; do
	src="${src_of[$rel]}"
	if pacman_include_missing "$rel"; then
		includes="$includes $rel"
	fi
	if [ -f "$rel" ] && cmp -s "$src" "$rel"; then
		echo "$rel"
		if pacman_include_missing "$rel"; then
			echo "    up to date, but not included from /etc/pacman.conf, will add"
		else
			echo "    ok, up to date"
		fi
		continue
	fi
	echo "$rel"
	if [ -f "$rel" ]; then
		echo "    differs, will replace"
	else
		echo "    missing, will install"
	fi
	changed="$changed $rel"
done < <(printf '%s\n' "${!src_of[@]}" | sort)

if [ -z "$changed" ] && [ -z "$includes" ]; then
	echo
	echo "nothing to do"
	exit 0
fi

if [ "$dry_run" = true ]; then
	echo
	echo "dry run, nothing installed"
	exit 0
fi

# One root invocation for the whole batch, so a single password prompt.
script="set -e"
reload_nm=false
rebuild_boot=false
restart_fans=false
reload_keyd=false
reload_units=false
restart_journald=false
trigger_hidraw=false
reload_logind=false
restart_upower=false
restart_touchbar=false
apply_hid_apple=""
for rel in $changed; do
	src="${src_of[$rel]}"
	mode=$(stat -c '%a' "$src")
	script="$script; install -D -m $mode '$src' '$rel'"
	case "$rel" in
	/etc/NetworkManager/*) reload_nm=true ;;
	/etc/limine-entry-tool.d/*) rebuild_boot=true ;;
	/etc/modprobe.d/*)
		rebuild_boot=true
		grep -q '^options hid_apple ' "$src" && apply_hid_apple="$src"
		;;
	/etc/t2fand.conf) restart_fans=true ;;
	/etc/keyd/*) reload_keyd=true ;;
	/etc/systemd/system/touchbar-fn.service)
		reload_units=true
		restart_touchbar=true
		;;
	/etc/systemd/system/*) reload_units=true ;;
	/usr/local/bin/touchbar-fn) restart_touchbar=true ;;
	/etc/systemd/journald.conf.d/*) restart_journald=true ;;
	/etc/udev/rules.d/*) trigger_hidraw=true ;;
	/etc/systemd/logind.conf.d/*) reload_logind=true ;;
	/etc/UPower/*) restart_upower=true ;;
	esac
done
for rel in $includes; do
	script="$script; sed -i '/^\\[options\\]/a Include = $rel' /etc/pacman.conf"
done
script="$script; udevadm control --reload; udevadm trigger --subsystem-match=power_supply --action=change"
[ "$trigger_hidraw" = true ] && script="$script; udevadm trigger --subsystem-match=hidraw --action=change"
[ "$reload_nm" = true ] && script="$script; nmcli general reload"
[ "$rebuild_boot" = true ] && script="$script; limine-mkinitcpio"
# hid_apple parameters are writable at runtime, so no reboot needed for them.
if [ -n "$apply_hid_apple" ]; then
	for opt in $(sed -n 's/^options hid_apple //p' "$apply_hid_apple"); do
		script="$script; echo '${opt#*=}' > /sys/module/hid_apple/parameters/${opt%%=*}"
	done
fi
[ "$restart_fans" = true ] && script="$script; systemctl restart t2fanrd"
# A running keyd is told to reload; a stopped one reads the new file on start.
# `keyd reload` right after `enable --now` races the socket, hence the order.
[ "$reload_keyd" = true ] && script="$script; if systemctl is-active --quiet keyd; then keyd reload; fi; systemctl enable --now keyd"
# sleep.conf.d drop-ins need no reload: systemd-sleep reads them on each suspend.
[ "$reload_units" = true ] && script="$script; systemctl daemon-reload"
[ "$restart_touchbar" = true ] && script="$script; systemctl enable touchbar-fn; systemctl restart touchbar-fn"
[ "$restart_journald" = true ] && script="$script; systemctl restart systemd-journald"
# logind re-reads its config on reload; sessions stay up, unlike a restart.
[ "$reload_logind" = true ] && script="$script; systemctl reload systemd-logind"
# upower reads its config only at startup.
[ "$restart_upower" = true ] && script="$script; systemctl restart upower"
as_root sh -c "$script"

echo
echo "installed:$changed"
[ -z "$includes" ] || echo "included from /etc/pacman.conf:$includes"
