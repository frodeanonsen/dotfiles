#!/usr/bin/env bash
# Symlinks the tool configs in config/ into ~/.config.
#
# This machine (omarchy) does not use nix, so the links that
# linux/*-configuration.nix declares via home.file are made here instead.
set -eu

dotfiles="${DOTFILES:-$HOME/.dotfiles}"
src_dir="$dotfiles/config"
dst_dir="${XDG_CONFIG_HOME:-$HOME/.config}"
backup_dir="$dst_dir/.dotfiles-backup/$(date +%Y%m%d%H%M%S)"

# <name in ~/.config>:<dir under config/>
#
# Only real XDG config dirs belong here. The other config/* dirs are shell
# topic dirs (aliases.zsh, env.fish, ...) sourced straight from $DOTFILES by
# zsh/zshrc and fish/conf.d/config.fish, and macos-only tools (aerospace,
# sketchybar, skhd, yabai, iterm) have no target on linux.
#
# Deliberately absent: alacritty, ghostty, kitty. Not in use on this host,
# and the live omarchy versions of those are the ones that work here.
links="
atuin:atuin
fish:fish
lazygit:lazygit
nix:nix
nvim:lazyvim
ohmyposh:ohmyposh
starship:starship
tmux:tmux
toolkit:toolkit
wezterm:wezterm
zed:zed
zellij:zellij
"

# <path under $HOME>:<path under config/>
#
# Single files linked straight into $HOME, for tools that keep runtime state
# next to their config. ~/.claude also holds history, sessions and
# credentials, so linking the whole dir would drag that into the repo.
#
# ~/.config/hypr is omarchy's dir: it also holds files omarchy owns and
# rewrites (hyprsunset.conf, xdph.conf, upgrade backups), so only the user
# override files that hyprland.lua requires are linked, one by one.
# The omarchy/bin scripts are what those hypr bindings call; they go into
# ~/.local/bin, which omarchy already puts on PATH. The timed theme switch
# runs from systemd user units; scripts/bootstrap_omarchy.sh enables the ones
# listed in omarchy/units. wayvnc.service is the VNC server each host is
# remote controlled through; its config and password are in ~/.config/wayvnc,
# outside the repo, written by scripts/bootstrap_omarchy.sh.
# bt-agent.service.d makes omarchy's pairing agent wait for bluetoothd at
# login instead of skipping itself for good when it starts first.
# omarchy/applications holds web app launchers that would otherwise be
# created by `omarchy webapp install`, with their icons in omarchy/icons.
# The icloud-mail launcher declares the mailto mime type;
# scripts/bootstrap_omarchy.sh makes it the default handler.
# omarchy/shell.json is the omarchy shell's user config (bar layout, idle
# lock and screensaver timeouts). The shell also writes to it, from
# `omarchy bar` and its settings panel; it saves through the symlink, so those
# changes show up in the repo as a diff.
# omarchy/hooks/post-update.d/relink-dotfiles re-runs this script at the end of
# `omarchy update`, for the adopt list below.
# omarchy/hooks/pre-refresh-pacman.d/artcraft-repo puts the ArtCraft
# repository back into /etc/pacman.conf when `omarchy refresh pacman` has
# rewritten it, by running scripts/install_artcraft_repo.sh.
# omarchy/applications/slack.desktop shadows the packaged launcher to start
# Slack with --enable-wayland-ime. Electron on Wayland otherwise takes keys
# without an input method or a compose table, and keyd's Alt+a arrives as
# "02t" instead of å. Follow the packaged file's other fields when it changes.
# omarchy/XCompose is the compose table; it pulls in keyd's unicode sequences,
# which the per-host keyd config (Alt+a = å) needs to produce a character.
# omarchy/plugins holds user plugins for the omarchy shell, linked one dir per
# plugin. frode.battery-suspend suspends after 15 minutes of idle on battery
# (3 below 10% charge), except on bodbook, which has to stay reachable;
# frode.display-off turns the displays off after 15 minutes of idle in place of
# the screensaver; frode.kbd-backlight turns the keyboard backlight off after
# 30 seconds of idle. Each is switched on by its entry in shell.json's plugins list.
# omarchy/hooks/theme-set.d/kbd-backlight sets the keyboard backlight to 80% on
# a light theme and 20% on a dark one; a no-op without a backlight.
# frode.workspaces is a clone of the bar's omarchy.workspaces widget that
# always shows all ten workspaces; the stock one shows 1-5 and adds 6-10 only
# while they hold a window. It is switched on by replacing omarchy.workspaces
# in shell.json's bar layout (`omarchy plugin clone` did that).
# frode.airplay is a bar widget that mirrors the screen to an AirPlay receiver
# with doubletake (AUR); it hides itself where doubletake is not installed.
# omarchy/extensions/omarchy-menu.jsonc adds it to omarchy's Share menu.
# frode.remote is a bar widget that opens another machine's screen with gliff;
# the machines are the "hosts" of its entry in shell.json. The same menu file
# adds it to omarchy's Trigger menu.
# 51-bluez-codecs.conf is the bluetooth codec list for wireplumber. In
# PipeWire 1.6 the headset (HFP) codecs are in it too, so it names cvsd, msbc
# and lc3_swb besides sbc; with sbc only, a headset mic falls back to 8kHz
# CVSD. ~/.config/wireplumber also holds omarchy's a2dp autoconnect file, so
# only this one is linked.
# herdr/config.toml is linked as a single file because ~/.config/herdr also
# holds the server sockets, logs and session state.
# git/gitconfig carries the identity, difft as diff.external and an include of
# ~/.gitconfig.local for what stays off the repo (a work email per dir); it
# names ~/.gitignore as the excludes file. Omarchy's ~/.config/git/config
# stays its own file and git reads both, ~/.gitconfig winning on a clash.
home_links="
.gitconfig:git/gitconfig
.gitignore:git/gitignore
.config/herdr/config.toml:herdr/config.toml
.claude/settings.json:claude/settings.json
.claude/statusline.sh:claude/statusline.sh
.claude/CLAUDE.md:claude/CLAUDE.md
.config/omarchy/themed/starship.toml.tpl:omarchy/themed/starship.toml.tpl
.config/omarchy/shell.json:omarchy/shell.json
.config/omarchy/hooks/post-update.d/relink-dotfiles:omarchy/hooks/post-update.d/relink-dotfiles
.config/omarchy/hooks/pre-refresh-pacman.d/artcraft-repo:omarchy/hooks/pre-refresh-pacman.d/artcraft-repo
.config/omarchy/hooks/theme-set.d/kbd-backlight:omarchy/hooks/theme-set.d/kbd-backlight
.config/omarchy/extensions/omarchy-menu.jsonc:omarchy/extensions/omarchy-menu.jsonc
.config/omarchy/plugins/frode.airplay:omarchy/plugins/frode.airplay
.config/omarchy/plugins/frode.battery-suspend:omarchy/plugins/frode.battery-suspend
.config/omarchy/plugins/frode.display-off:omarchy/plugins/frode.display-off
.config/omarchy/plugins/frode.kbd-backlight:omarchy/plugins/frode.kbd-backlight
.config/omarchy/plugins/frode.remote:omarchy/plugins/frode.remote
.config/omarchy/plugins/frode.workspaces:omarchy/plugins/frode.workspaces
.config/hypr/hyprland.lua:hypr/hyprland.lua
.config/hypr/input.lua:hypr/input.lua
.config/hypr/bindings.lua:hypr/bindings.lua
.config/hypr/looknfeel.lua:hypr/looknfeel.lua
.config/hypr/autostart.lua:hypr/autostart.lua
.local/bin/theme-mode-toggle:omarchy/bin/theme-mode-toggle
.local/bin/clamshell-follow:omarchy/bin/clamshell-follow
.local/bin/vpn-toggle:omarchy/bin/vpn-toggle
.config/systemd/user/theme-mode-auto.service:omarchy/systemd/user/theme-mode-auto.service
.config/systemd/user/theme-mode-auto.timer:omarchy/systemd/user/theme-mode-auto.timer
.config/systemd/user/wayvnc.service:omarchy/systemd/user/wayvnc.service
.config/systemd/user/bt-agent.service.d/wait-for-bluetoothd.conf:omarchy/systemd/user/bt-agent.service.d/wait-for-bluetoothd.conf
.local/share/applications/icloud-mail.desktop:omarchy/applications/icloud-mail.desktop
.local/share/applications/slack.desktop:omarchy/applications/slack.desktop
.local/share/icons/hicolor/256x256/apps/icloud-mail.png:omarchy/icons/icloud-mail.png
.config/wireplumber/wireplumber.conf.d/51-bluez-codecs.conf:wireplumber/wireplumber.conf.d/51-bluez-codecs.conf
.XCompose:omarchy/XCompose
"

# <path under $HOME>
#
# Linked files that a tool on the machine rewrites, and may replace instead of
# writing through the symlink: omarchy's migrations edit shell.json with jq
# and `mv` the result over it, which leaves a regular file where the link was
# and the repo copy a version behind. For these the live file is the newer
# one, so it is copied into the repo and linked again rather than reported as
# a conflict. Only for a file this script linked before (see $state_file): on
# a fresh install the file in the way is omarchy's stock one, and that still
# takes --force.
adopt="
.config/omarchy/shell.json
"

# The targets this script has linked, one per line; what tells a link that was
# replaced apart from a file that was never ours.
state_file="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/linked"

# What only one machine should get is in omarchy/hosts/<hostname>/home_links,
# same format, # comments allowed: hypr/monitors.lua, which names that
# machine's panel and outputs, and links for hardware quirks such as
# homebook's bt-autoreconnect. A host without that file gets the shared links
# only. DOTFILES_HOST overrides the hostname, for a dry run of another host.
host="${DOTFILES_HOST:-$(hostname)}"
host_links_file="$src_dir/omarchy/hosts/$host/home_links"
host_links=""
if [ -f "$host_links_file" ]; then
	host_links=$(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$host_links_file" | grep -v '^$' || true)
fi

dry_run=false
force=false
quiet=false

if [ "${1:-}" = "--help" ] || [ "${1:-}" = "-h" ]; then
	echo "Usage: scripts/link_config.sh [--help] [--dry-run] [--force] [--quiet]"
	echo
	echo "Options:"
	echo "  --help, -h   Show this help message"
	echo "  --dry-run    Report what would change, touch nothing"
	echo "  --force      Replace existing files, backing them up first"
	echo "  --quiet      Leave out the links that are already correct"
	echo
	echo "Without --force, anything already present in ~/.config that is not"
	echo "already the right symlink is left alone and reported as a conflict."
	echo "The exception is a file a tool replaced its link with (shell.json, after"
	echo "an omarchy migration): its content is copied into the repo and it is"
	echo "linked again. --force puts the repo copy back instead."
	echo "Backups go to \$XDG_CONFIG_HOME/.dotfiles-backup/<timestamp>/."
	exit 0
fi

for arg in "$@"; do
	case "$arg" in
	--dry-run) dry_run=true ;;
	--force) force=true ;;
	--quiet) quiet=true ;;
	*)
		echo "unknown option: $arg" >&2
		echo "try: scripts/link_config.sh --help" >&2
		exit 1
		;;
	esac
done

linked=0
skipped=0
conflicts=0
adopted=0

# Moves an existing path aside into the timestamped backup dir.
back_up() {
	target="$1"
	if [ "$dry_run" = true ]; then
		echo "    would back up to $backup_dir/$(basename "$target")"
		return
	fi
	mkdir -p "$backup_dir"
	mv "$target" "$backup_dir/"
	echo "    backed up to $backup_dir/$(basename "$target")"
}

make_link() {
	src="$1"
	target="$2"
	if [ "$dry_run" = true ]; then
		echo "    would link $target -> $src"
		return
	fi
	ln -s "$src" "$target"
	echo "    linked $target -> $src"
}

# Notes a target as linked by this script.
remember() {
	[ "$dry_run" = true ] && return
	grep -qxF "$1" "$state_file" 2>/dev/null && return
	mkdir -p "$(dirname "$state_file")"
	echo "$1" >>"$state_file"
}

# True for a regular file on the adopt list that this script linked before.
adoptable() {
	[ -f "$1" ] && [ ! -L "$1" ] || return 1
	grep -qxF "$1" "$state_file" 2>/dev/null || return 1
	for entry in $adopt; do
		[ "$HOME/$entry" = "$1" ] && return 0
	done
	return 1
}

[ "$dry_run" = true ] && echo "dry run, nothing will be changed"
if [ "$quiet" = false ]; then
	echo "$src_dir -> $dst_dir"
	echo
fi

[ "$dry_run" = true ] || mkdir -p "$dst_dir"

# Links $2 -> $1, handling the already-linked, in-the-way and
# identical-content cases. Works for both dirs and single files. $3 is the
# name to report it under.
link_one() {
	src="$1"
	target="$2"

	if [ "$quiet" = true ] && [ -e "$src" ] && [ -L "$target" ] && [ "$(readlink "$target")" = "$src" ]; then
		remember "$target"
		skipped=$((skipped + 1))
		return
	fi
	echo "$3"

	if [ ! -e "$src" ]; then
		echo "    MISSING source $src, skipping"
		conflicts=$((conflicts + 1))
		return
	fi

	# Already pointing where we want it.
	if [ -L "$target" ] && [ "$(readlink "$target")" = "$src" ]; then
		echo "    ok, already linked"
		remember "$target"
		skipped=$((skipped + 1))
		return
	fi

	[ "$dry_run" = true ] || mkdir -p "$(dirname "$target")"

	# A link into the repo that points somewhere else is one of ours from
	# before the source moved; repoint it, there is nothing to back up.
	if [ -L "$target" ]; then
		case "$(readlink "$target")" in
		"$dotfiles"/*)
			echo "    stale link to $(readlink "$target"), relinking"
			[ "$dry_run" = true ] || rm "$target"
			make_link "$src" "$target"
			remember "$target"
			linked=$((linked + 1))
			return
			;;
		esac
	fi

	# Nothing in the way. A dangling symlink counts as in the way, hence -L.
	if [ ! -e "$target" ] && [ ! -L "$target" ]; then
		make_link "$src" "$target"
		remember "$target"
		linked=$((linked + 1))
		return
	fi

	# Identical content is not worth a backup or a prompt.
	if [ ! -L "$target" ] && diff -r "$target" "$src" >/dev/null 2>&1; then
		echo "    identical content, converting to symlink"
		[ "$dry_run" = true ] || rm -rf "$target"
		make_link "$src" "$target"
		remember "$target"
		linked=$((linked + 1))
		return
	fi

	# A tool replaced our link with its own rewrite of the file: keep what it
	# wrote. The repo copy it replaces goes to the backup dir, in case it had
	# changes the live file never saw (a pull since the link broke).
	if [ "$force" = false ] && adoptable "$target"; then
		echo "    link was replaced by a file that differs, adopting it into the repo"
		if [ "$dry_run" = true ]; then
			echo "    would back up $src to $backup_dir/$(basename "$src").repo"
			echo "    would copy $target over $src"
		else
			mkdir -p "$backup_dir"
			cp "$src" "$backup_dir/$(basename "$src").repo"
			cat "$target" >"$src"
			rm "$target"
			echo "    repo copy backed up to $backup_dir/$(basename "$src").repo"
		fi
		make_link "$src" "$target"
		linked=$((linked + 1))
		adopted=$((adopted + 1))
		return
	fi

	if [ "$force" = false ]; then
		echo "    CONFLICT: $target exists and differs, left alone"
		echo "    diff -ru '$target' '$src'"
		echo "    re-run with --force to replace it"
		conflicts=$((conflicts + 1))
		return
	fi

	back_up "$target"
	make_link "$src" "$target"
	remember "$target"
	linked=$((linked + 1))
}

for entry in $links; do
	name="${entry%%:*}"
	source_name="${entry##*:}"
	link_one "$src_dir/$source_name" "$dst_dir/$name" "$name"
done

xcompose_before=$(readlink "$HOME/.XCompose" 2>/dev/null || true)
for entry in $home_links; do
	name="${entry%%:*}"
	source_name="${entry##*:}"
	link_one "$src_dir/$source_name" "$HOME/$name" "~/$name"
done

if [ "$quiet" = true ]; then
	:
elif [ -n "$host_links" ]; then
	echo
	echo "host $host"
else
	echo
	echo "host $host: no $host_links_file, shared links only"
fi
for entry in $host_links; do
	name="${entry%%:*}"
	source_name="${entry##*:}"
	link_one "$src_dir/$source_name" "$HOME/$name" "~/$name"
done

# fcitx5 reads the compose table once, at start, so one that was running
# before ~/.XCompose pointed here keeps composing from the old table and
# keyd's Alt+a comes out as "02t". Only a changed link is caught; after an
# edit to the table, run `omarchy restart xcompose` by hand.
if [ "$(readlink "$HOME/.XCompose" 2>/dev/null || true)" != "$xcompose_before" ] &&
	command -v omarchy >/dev/null 2>&1 && pgrep -u "$(id -u)" -x fcitx5 >/dev/null 2>&1; then
	if omarchy restart xcompose >/dev/null 2>&1; then
		echo "restarted fcitx5 to load the new ~/.XCompose"
	else
		echo "could not restart fcitx5; run: omarchy restart xcompose" >&2
	fi
fi

# The clean filter .gitattributes names for config/claude/settings.json: git
# stores it without the "model" key /model writes and the "enabledPlugins"
# key `claude plugin install` writes, so switching models or installing a
# plugin leaves no diff. Filters live in .git/config, which is not versioned, hence here.
# The smudge side is a no-op, so a checkout keeps whatever model and plugins are set.
filter_clean='jq --indent 2 "del(.model, .enabledPlugins)"'
if [ "$(git -C "$dotfiles" config --get filter.claude-settings.clean 2>/dev/null)" != "$filter_clean" ]; then
	if [ "$dry_run" = true ]; then
		echo "would set the claude-settings git filter in $dotfiles/.git/config"
	else
		git -C "$dotfiles" config filter.claude-settings.clean "$filter_clean"
		git -C "$dotfiles" config filter.claude-settings.smudge cat
		echo "set the claude-settings git filter in $dotfiles/.git/config"
	fi
fi

[ "$quiet" = true ] || echo
echo "$linked linked, $skipped already correct, $conflicts conflicts"
if [ "$adopted" -gt 0 ]; then
	echo "$adopted adopted from the machine: review with git -C $dotfiles diff, then commit"
fi

if [ "$conflicts" -gt 0 ] && [ "$force" = false ]; then
	echo "resolve the conflicts above, or re-run with --force"
	exit 1
fi
