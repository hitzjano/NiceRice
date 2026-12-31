#!/bin/bash
# Restores the state from before the first NiceRice installation.
set -Eeuo pipefail
REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "$REPO/lib/common.sh"
export PYTHONDONTWRITEBYTECODE=1
PACKAGES=0 STATE=

usage() {
  cat <<'H'
Usage: ./uninstall.sh [options]

  --with-packages   also remove the packages that install.sh added
  --state NAME      use a specific backup (default: the oldest one)
  -h, --help        show this help
H
}
while (( $# )); do
  case $1 in
    --with-packages) PACKAGES=1 ;;
    --state) STATE=${2:?Name of the backup is missing}; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die "Unknown option: $1" ;;
  esac
  shift
done
trap 'die "Error in line $LINENO at: $BASH_COMMAND"' ERR
(( EUID != 0 )) || die "Run this as a normal user."

available=()
for d in "$BACKUPS"/*/; do [[ -f ${d}complete ]] && available+=("$(basename "$d")"); done
(( ${#available[@]} )) || die "No backup found in $BACKUPS."
STATE=${STATE:-${available[0]}}
old=$BACKUPS/$STATE
[[ -f $old/complete ]] || die "There is no backup $STATE. Available: ${available[*]}"
session

step "Setting the current state aside"
aside=$DATA/before-uninstall/$(date +%Y%m%d-%H%M%S)
mkdir -p "$aside"
backup "$aside"
info "$aside"

step "Restoring files ($STATE)"
quit_app plank
quit_app nicerice-wallpa   # process names are cut off after 15 characters
quit_window_memory
quit_app xfce4-panel
for d in "${FILES[@]}"; do
  rm -rf -- "${HOME:?}/$d"   # a full copy is in $aside
  if [[ -e $old/home/$d || -L $old/home/$d ]]; then
    mkdir -p "$HOME/$(dirname "$d")"
    cp -a "$old/home/$d" "$HOME/$d"
  fi
done
fc-cache -f

step "Restoring settings"
python3 "$REPO/lib/xfconf.py" restore "$old/xfconf"
while IFS=$'\t' read -r k v; do gsettings set org.gnome.desktop.interface "$k" "$v"; done < "$old/gsettings.tsv"
if [[ -f $aside/plank.tsv ]]; then
  gsettings reset-recursively "$PLANK"
  if [[ -f $old/plank.tsv ]]; then
    while IFS=$'\t' read -r k v; do gsettings set "$PLANK" "$k" "$v"; done < "$old/plank.tsv"
  fi
fi
start_app xfce4-panel
if [[ -f $HOME/.config/autostart/plank.desktop ]]; then start_app plank; fi
if [[ -f $HOME/.config/autostart/window-memory.desktop ]]; then start_app python3 ~/.local/bin/window-memory.py; fi

if [[ -f $POLICY.nicerice ]]; then
  step "Resetting LibreWolf policies"
  if [[ -f $POLICY.before-nicerice ]]; then sudo mv "$POLICY.before-nicerice" "$POLICY"; else sudo rm -f "$POLICY"; fi
  sudo rm -f "$POLICY.nicerice"
fi

mapfile -t packages < <(cat "$BACKUPS"/*/packages-new.txt | grep . | sort -u || true)
if (( ${#packages[@]} )); then
  step "Packages"
  if (( PACKAGES )); then
    sudo apt-get remove "${packages[@]}"
  else
    info "install.sh added these packages, they stay installed."
    info "Remove them with: sudo apt remove ${packages[*]}"
  fi
fi

# A later installation should start with a fresh backup
mkdir -p "$DATA/old-backups"
mv "$BACKUPS"/* "$DATA/old-backups/"
echo
echo "Done. Please log out and back in once."
echo "All backups are still in $DATA."
