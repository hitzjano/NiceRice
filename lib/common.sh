# shellcheck shell=bash
# Shared functions and paths for install.sh, uninstall.sh and update.sh
# shellcheck disable=SC2034  # used by the scripts that source this file

DATA=$HOME/.local/share/nicerice
BACKUPS=$DATA/backups
PLANK=net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/
POLICY=/etc/librewolf/policies/policies.json
CHANNELS=(xfwm4 xsettings xfce4-keyboard-shortcuts xfce4-desktop xfce4-terminal xfce4-panel)
GSETTINGS=(gtk-theme icon-theme font-name color-scheme)

# Everything install.sh creates or changes in the home folder
FILES=(
  .zshrc
  .bashrc
  .config/nicerice
  .config/btop/btop.conf
  .config/gtk-3.0/gtk.css
  .config/mimeapps.list
  .config/xfce4/helpers.rc
  .config/plank/dock1/launchers
  .config/autostart/plank.desktop
  .config/autostart/nicerice-wallpaper.desktop
  .config/autostart/window-memory.desktop
  .config/librewolf/librewolf/librewolf.overrides.cfg
  .local/bin/bat
  .local/bin/center-window.py
  .local/bin/nicerice-dock
  .local/bin/nicerice-terminal   # only in older versions
  .local/bin/nicerice-wallpaper
  .local/bin/window-memory.py
  .local/lib/nicerice
  .local/share/applications/nicerice-menu.desktop
  .local/share/applications/xfce4-terminal.desktop   # only in older versions
  .local/share/debian-spin.py
  .local/share/fonts/nicerice
  .local/share/icons/YAMIS-Cyan
  .local/share/nicerice/wallpaper
  .local/share/xfce4/helpers/librewolf.desktop
  .local/share/plank/themes/Clear
  .local/state/window-memory.json
  .icons/NiceRice-Cursor
  .themes/Dracula-Blue
  .themes/border-only
)

if [[ -t 1 ]]; then F=$'\e[1;36m' R=$'\e[1;31m' G=$'\e[1;32m' N=$'\e[0m'; else F='' R='' G='' N=''; fi
step() { printf '\n%s==> %s%s\n' "$F" "$*" "$N"; }
info() { printf '    %s\n' "$*"; }
die() { printf '\n%sAborted:%s %s\n' "$R" "$N" "$*" >&2; exit 1; }

# Connect to the desktop session, even when the script runs over SSH
session() {
  local uid; uid=$(id -u)
  # Over SSH programs would think they run in a text console, Plank refuses to start
  local pid v
  if pid=$(pgrep -u "$uid" -o -x xfce4-session); then
    while IFS= read -r -d '' v; do
      case $v in XDG_SESSION_TYPE=*|XDG_*DESKTOP=*|XDG_MENU_PREFIX=*|XDG_DATA_DIRS=*|XDG_CONFIG_DIRS=*|DESKTOP_SESSION=*) export "${v?}" ;; esac
    done < "/proc/$pid/environ"
  fi
  export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$uid}
  if [[ -z ${DBUS_SESSION_BUS_ADDRESS:-} && -S $XDG_RUNTIME_DIR/bus ]]; then
    export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus
  fi
  if [[ -z ${DISPLAY:-} ]] && pgrep -u "$uid" -x xfce4-session >/dev/null; then
    export DISPLAY=:0
  fi
  if [[ -z ${DISPLAY:-} || -z ${DBUS_SESSION_BUS_ADDRESS:-} ]] || ! xrandr --query >/dev/null 2>&1; then
    die "No desktop session found. Log in to Xfce (X11) first and open a terminal there."
  fi
}

# Stop one of the user's desktop programs and wait until it is gone
quit_app() {
  local uid; uid=$(id -u)
  pgrep -u "$uid" -x "$1" >/dev/null || return 0
  if [[ $1 == xfce4-panel ]]; then xfce4-panel --quit >/dev/null 2>&1 || true
  else pkill -u "$uid" -x "$1" || true; fi
  for _ in {1..50}; do pgrep -u "$uid" -x "$1" >/dev/null || return 0; sleep 0.1; done
  pkill -u "$uid" -x "$1" || true
  sleep 0.5
}
# The process name of Python scripts is just "python3", so look at the command line
window_memory_pids() { pgrep -u "$(id -u)" -f '^([^ ]*/)?python3 [^ ]*/\.local/bin/window-memory\.py$'; }
quit_window_memory() {
  local pids; pids=$(window_memory_pids) || return 0
  # shellcheck disable=SC2086  # one argument per process
  kill $pids 2>/dev/null || true
  for _ in {1..50}; do window_memory_pids >/dev/null || return 0; sleep 0.1; done
  die "window-memory.py does not stop (process $pids)."
}
start_app() { setsid -f "$@" >/dev/null 2>&1 </dev/null; }

# backup FOLDER: current state of all affected files and settings
backup() {
  local target=$1 d k xml=${XDG_CONFIG_HOME:-$HOME/.config}/xfce4/xfconf/xfce-perchannel-xml
  mkdir -p "$target/home" "$target/xfconf"
  : > "$target/new.txt"
  for d in "${FILES[@]}"; do
    if [[ -e $HOME/$d || -L $HOME/$d ]]; then
      mkdir -p "$target/home/$(dirname "$d")"
      cp -a "$HOME/$d" "$target/home/$d"
    else
      echo "$d" >> "$target/new.txt"
    fi
  done
  sleep 12   # xfconfd writes changes to disk only after a few seconds
  for k in "${CHANNELS[@]}"; do
    [[ -f $xml/$k.xml ]] && cp -a "$xml/$k.xml" "$target/xfconf/"
  done
  for k in "${GSETTINGS[@]}"; do
    printf '%s\t%s\n' "$k" "$(gsettings get org.gnome.desktop.interface "$k")"
  done > "$target/gsettings.tsv"
  if [[ $(gsettings list-relocatable-schemas) == *net.launchpad.plank.dock.settings* ]]; then
    gsettings list-recursively "$PLANK" | cut -d' ' -f2- | sed 's/ /\t/' > "$target/plank.tsv"
  fi
  date +%F_%T > "$target/complete"
}
