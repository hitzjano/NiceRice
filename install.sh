#!/bin/bash
# NiceRice: sets up Debian 13 with Xfce (X11).
set -Eeuo pipefail
REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "$REPO/lib/common.sh"
export PYTHONDONTWRITEBYTECODE=1

# Pinned versions of third-party sources
DRACULA_URL=https://github.com/dracula/gtk.git
DRACULA_COMMIT=71640b9456110f3bac2130d0b387a3154a9fb4d2
FRAME_URL=https://github.com/iamabhas/dotfiles.git
FRAME_COMMIT=f3407eb9a722da77427aa21501247671e1af1616
ICONS_URL=https://github.com/harpoonwithaz/YAMIS-Cosmic.git
ICONS_COMMIT=8e6ef019906b7bc6910683360e3ea6130ef8039f
FONT_URL=https://github.com/JetBrains/JetBrainsMono/releases/download/v2.242/JetBrainsMono-2.242.zip
FONT_SHA256=4e315b4ef176ce7ffc971b14997bdc8f646e3d1e5b913d1ecba3a3b10b4a1a9f

ICON_COLOR=34a3ac
LIBREWOLF=1 APPS=1

usage() {
  cat <<'H'
Usage: ./install.sh [options]

  --without-librewolf   do not install LibreWolf and its add-ons
  --without-apps        do not install the extra programs (btop, ncdu)
  -h, --help            show this help

Without options everything is installed. The look is always included.
H
}

for a in "$@"; do
  case $a in
    --without-librewolf) LIBREWOLF=0 ;;
    --without-apps) APPS=0 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die "Unknown option: $a" ;;
  esac
done

TEMP=
trap '[[ -z $TEMP ]] || rm -rf -- "$TEMP"' EXIT
trap 'die "Error in line $LINENO at: $BASH_COMMAND
        Fix the cause and simply start the script again.
        ./uninstall.sh takes you back to the saved state."' ERR

# ---------------------------------------------------------------- Checks
step "Checking requirements"
(( EUID != 0 )) || die "Run this as a normal user, not as root and not with sudo."
# shellcheck source=/dev/null
source /etc/os-release
[[ ${ID:-} == debian && ${VERSION_ID:-} == 13 ]] || die "Made for Debian 13, found: ${PRETTY_NAME:-unknown}."
for p in xfce4-session xfconf-query xfwm4; do
  command -v "$p" >/dev/null || die "Xfce is missing ($p). Install it with: sudo apt install task-xfce-desktop"
done
command -v sudo >/dev/null || die "sudo is missing. Run as root: apt install sudo && /usr/sbin/adduser $USER sudo, then log out and back in."
# sudo -v alone asks for a password even if commands run without one (cloud images)
sudo -n true 2>/dev/null || sudo -v || die "No sudo rights. Run as root: /usr/sbin/adduser $USER sudo, then log out and back in."

read_list() { grep -vE '^[[:space:]]*(#|$)' "$1"; }
installed() { [[ $(dpkg-query -W -f '${db:Status-Status}' "$1" 2>/dev/null) == installed ]]; }

# ---------------------------------------------------------------- Packages
step "Installing packages"
mapfile -t packages < <(read_list "$REPO/packages/look.txt")
(( ${#packages[@]} )) || die "packages/look.txt is empty. The download of this repo is incomplete."
if (( APPS )); then mapfile -t -O "${#packages[@]}" packages < <(read_list "$REPO/packages/apps.txt"); fi
if (( LIBREWOLF )); then packages+=(extrepo); fi

apt_get() { sudo env DEBIAN_FRONTEND=noninteractive apt-get -q "$@"; }
new=()
for p in "${packages[@]}"; do installed "$p" || new+=("$p"); done
apt_get update || die "apt-get update failed. Check the network and /etc/apt/sources.list."
if (( ${#new[@]} )); then
  info "New: ${new[*]}"
  apt_get install -y "${new[@]}"
else
  info "All packages are already there."
fi

if (( LIBREWOLF )); then
  step "Installing LibreWolf"
  if ! installed librewolf; then
    sudo extrepo enable librewolf
    apt_get update
    apt_get install -y librewolf
    new+=(librewolf)
  fi
  # A file in /etc replaces the shipped one completely, so merge both
  sudo mkdir -p "$(dirname "$POLICY")"
  if sudo test -f "$POLICY" && ! sudo test -f "$POLICY.nicerice"; then
    sudo cp -a "$POLICY" "$POLICY.before-nicerice"
  fi
  TEMP=$(mktemp -d)
  python3 "$REPO/lib/policies.py" "$TEMP/policies.json" \
    /usr/share/librewolf/distribution/policies.json "$POLICY.before-nicerice" "$REPO/librewolf/policies.json"
  sudo install -m 644 "$TEMP/policies.json" "$POLICY"
  sudo touch "$POLICY.nicerice"
  rm -rf -- "$TEMP"; TEMP=
fi

# ---------------------------------------------------------------- Backup
session
state=$BACKUPS/$(date +%Y%m%d-%H%M%S)
step "Backing up the current state"
mkdir -p "$state"
printf '%s\n' "${new[@]}" > "$state/packages-new.txt"
backup "$state"
info "$state"

# ---------------------------------------------------------------- Downloads
TEMP=$(mktemp -d)
fetch_commit() { # URL COMMIT TARGET [PATH]: Git verifies the content through the commit hash
  git init -q "$3"
  # The filter saves a lot for a single folder, but fetches file by file
  git -C "$3" fetch -q --depth 1 ${4:+--filter=blob:none} "$1" "$2"
  git -C "$3" checkout -q FETCH_HEAD -- "${4:-.}"
}
up_to_date() { [[ -f $1/.nicerice && $(< "$1/.nicerice") == "$2" ]]; }

step "Themes"
mkdir -p ~/.themes
theme_state=$DRACULA_COMMIT-$(sha256sum "$REPO/lib/recolor.py" | cut -c1-12)
if up_to_date ~/.themes/Dracula-Blue "$theme_state"; then
  info "Dracula-Blue is up to date."
else
  info "Downloading and recolouring Dracula, this takes a moment ..."
  fetch_commit "$DRACULA_URL" "$DRACULA_COMMIT" "$TEMP/dracula"
  python3 "$REPO/lib/recolor.py" "$TEMP/dracula" "$TEMP/Dracula-Blue"
  echo "$theme_state" > "$TEMP/Dracula-Blue/.nicerice"
  rm -rf ~/.themes/Dracula-Blue
  mv "$TEMP/Dracula-Blue" ~/.themes/
fi
if up_to_date ~/.themes/border-only "$FRAME_COMMIT"; then
  info "border-only is up to date."
else
  fetch_commit "$FRAME_URL" "$FRAME_COMMIT" "$TEMP/frame" xfce/border-only
  echo "$FRAME_COMMIT" > "$TEMP/frame/xfce/border-only/.nicerice"
  rm -rf ~/.themes/border-only
  mv "$TEMP/frame/xfce/border-only" ~/.themes/
fi

step "Icons"
icons=$HOME/.local/share/icons/YAMIS-Cyan
icons_state=$ICONS_COMMIT-$ICON_COLOR-1   # raise the last number when the steps below change
if up_to_date "$icons" "$icons_state"; then
  info "YAMIS-Cyan is up to date."
else
  info "Downloading and colouring YAMIS ..."
  fetch_commit "$ICONS_URL" "$ICONS_COMMIT" "$TEMP/icons"
  rm -rf "$TEMP/icons/.git" "$TEMP/icons/assets"
  # Real files only, sed -i would turn the many links into copies
  find "$TEMP/icons" -type f -name '*.svg' -exec sed -i "s/#d8dee9/#$ICON_COLOR/gI" {} +
  sed -i 's/^Name=.*/Name=YAMIS-Cyan/' "$TEMP/icons/index.theme"
  # Names that Xfce looks for and YAMIS does not have
  link() { [[ -e $TEMP/icons/$2 ]]; ln -s "../../$2" "$TEMP/icons/apps/scalable/$1.svg"; }
  link nicerice-menu categories/scalable/applications-all-symbolic.svg
  link xfsm-lock preferences/scalable/system-lock-screen.svg
  link xfsm-logout apps/scalable/system-log-out.svg
  link xfsm-reboot apps/scalable/system-reboot.svg
  link xfsm-shutdown apps/scalable/system-shutdown.svg
  link xfsm-suspend apps/scalable/system-suspend.svg
  link xfsm-hibernate apps/scalable/system-hibernate.svg
  echo "$icons_state" > "$TEMP/icons/.nicerice"
  mkdir -p "$(dirname "$icons")"
  rm -rf "$icons"
  mv "$TEMP/icons" "$icons"
fi

step "Mouse cursor"
cursors=$HOME/.icons/NiceRice-Cursor   # libXcursor does not look in ~/.local/share/icons
cursors_state=$(sha256sum "$REPO/lib/cursors.py" | cut -c1-12)
if up_to_date "$cursors" "$cursors_state"; then
  info "NiceRice-Cursor is up to date."
else
  python3 "$REPO/lib/cursors.py" "$TEMP/cursors"
  echo "$cursors_state" > "$TEMP/cursors/.nicerice"
  mkdir -p ~/.icons
  rm -rf "$cursors"
  mv "$TEMP/cursors" "$cursors"
fi

step "Font"
fonts=$HOME/.local/share/fonts/nicerice
if up_to_date "$fonts" "$FONT_SHA256"; then
  info "JetBrains Mono is up to date."
else
  curl -fsSL --retry 3 -o "$TEMP/font.zip" "$FONT_URL"
  echo "$FONT_SHA256  $TEMP/font.zip" | sha256sum -c --quiet - ||
    die "The checksum of the font does not match. The download was discarded."
  mkdir -p "$fonts"
  python3 - "$TEMP/font.zip" "$fonts" <<'P'
import pathlib, sys, zipfile
z, target = zipfile.ZipFile(sys.argv[1]), pathlib.Path(sys.argv[2])
for n in ("fonts/ttf/JetBrainsMono-Regular.ttf", "OFL.txt"):
    (target / n.rsplit("/", 1)[-1]).write_bytes(z.read(n))
P
  echo "$FONT_SHA256" > "$fonts/.nicerice"
  fc-cache -f "$fonts"
fi

# ---------------------------------------------------------------- Files
step "Shell and terminal"
mkdir -p ~/.local/bin ~/.config/{nicerice,gtk-3.0,autostart} ~/.local/share/applications
install -m 644 "$REPO/config/zshrc" ~/.zshrc
install -m 644 "$REPO/config/bashrc" ~/.config/nicerice/bashrc
if ! grep -qF '# >>> NiceRice >>>' ~/.bashrc 2>/dev/null; then
  # shellcheck disable=SC2016  # $HOME should only expand when bash starts
  printf '\n%s\n%s\n%s\n' '# >>> NiceRice >>>' \
    '[ -f "$HOME/.config/nicerice/bashrc" ] && . "$HOME/.config/nicerice/bashrc"' \
    '# <<< NiceRice <<<' >> ~/.bashrc
fi
install -m 644 "$REPO/bin/debian-spin.py" ~/.local/share/debian-spin.py
install -m 755 "$REPO/bin/nicerice-dock" "$REPO/bin/nicerice-wallpaper" ~/.local/bin/
ln -sfn /usr/bin/batcat ~/.local/bin/bat
install -m 644 "$REPO/config/gtk.css" ~/.config/gtk-3.0/gtk.css
# Older versions started the terminal at a fixed position, window-memory.py does that now
rm -f ~/.local/bin/nicerice-terminal
if grep -qs '^Exec=.*/nicerice-terminal$' ~/.local/share/applications/xfce4-terminal.desktop; then
  rm -f ~/.local/share/applications/xfce4-terminal.desktop
fi

if (( APPS )) && [[ ! -e ~/.config/btop/btop.conf ]]; then
  mkdir -p ~/.config/btop
  install -m 644 "$REPO/config/btop.conf" ~/.config/btop/btop.conf
fi

# ---------------------------------------------------------------- Xfce
step "Xfce settings"
# The terminal starts close to the default window size, so it hardly jumps when
# window-memory.py places it. One cell is 8x20 pixels with JetBrains Mono 11 at 90 DPI.
geometry=$(xrandr --query | python3 -c '
import json, re, sys
size = json.load(open(sys.argv[1]))
screens = re.findall(r" connected (primary )?(\d+)x(\d+)\+", sys.stdin.read())
_, w, h = max(screens, key=lambda s: bool(s[0]), default=("", 1920, 1080))
print("%dx%d" % (max(80, int(w) * size["width"] / 8), max(24, (int(h) - 26) * size["height"] / 20)))
' "$REPO/config/window-size.json")
subst=("HOME=$HOME" "GEOMETRY=$geometry")
info "Terminal: $geometry"
# A running panel would write its old values back
quit_app xfce4-panel
python3 "$REPO/lib/xfconf.py" apply "$REPO/config/xfconf.json" "${subst[@]}"
start_app xfce4-panel
gsettings set org.gnome.desktop.interface color-scheme prefer-dark
gsettings set org.gnome.desktop.interface gtk-theme Dracula-Blue
gsettings set org.gnome.desktop.interface icon-theme YAMIS-Cyan
gsettings set org.gnome.desktop.interface font-name 'JetBrains Mono 10'

step "Window memory"
install -m 644 "$REPO/config/window-size.json" ~/.config/nicerice/window-size.json
install -m 755 "$REPO/bin/window-memory.py" "$REPO/bin/center-window.py" ~/.local/bin/
install -m 644 "$REPO/config/window-memory.desktop" ~/.config/autostart/window-memory.desktop
quit_window_memory
start_app python3 ~/.local/bin/window-memory.py

step "Wallpaper"
images=$DATA/wallpaper
mkdir -p "$images"
if [[ -z $(find "$images" -maxdepth 1 -type f -print -quit) ]]; then
  find "$REPO/wallpaper" -maxdepth 1 -type f ! -name '*.md' -exec cp {} "$images/" \;
else
  info "Keeping the existing image in $images."
fi
~/.local/bin/nicerice-wallpaper
cat > ~/.config/autostart/nicerice-wallpaper.desktop <<D
[Desktop Entry]
Type=Application
Name=NiceRice Wallpaper
Comment=Sets the wallpaper on newly connected monitors as well
Exec=$HOME/.local/bin/nicerice-wallpaper --watch
OnlyShowIn=XFCE;
D
quit_app nicerice-wallpa   # process names are cut off after 15 characters
start_app ~/.local/bin/nicerice-wallpaper --watch

step "Dock"
quit_app plank
dock=$HOME/.config/plank/dock1/launchers
mkdir -p "$dock" ~/.local/share/plank/themes/Clear ~/.local/lib/nicerice
install -m 644 "$REPO/config/plank-clear.theme" ~/.local/share/plank/themes/Clear/dock.theme
gcc -O2 -fPIC -shared -o ~/.local/lib/nicerice/plank-dot.so "$REPO/src/plank-dot.c"
pin() { printf '[PlankDockItemPreferences]\nLauncher=%s\n' "$2" > "$dock/$1.dockitem"; }
# Plank's own menu only opens with a right click
cat > ~/.local/share/applications/nicerice-menu.desktop <<'D'
[Desktop Entry]
Type=Application
Name=Applications
Exec=xfdesktop --menu
Icon=nicerice-menu
NoDisplay=true
StartupNotify=false
D
pin menu "file://$HOME/.local/share/applications/nicerice-menu.desktop"
pin xfce4-terminal file:///usr/share/applications/xfce4-terminal.desktop
pin thunar file:///usr/share/applications/thunar.desktop
while IFS=$'\t' read -r k v; do gsettings set "$PLANK" "$k" "$v"; done < "$REPO/config/plank.tsv"
gsettings set "$PLANK" dock-items "['menu.dockitem', 'xfce4-terminal.dockitem', 'thunar.dockitem']"
printf '[Desktop Entry]\nType=Application\nName=Plank\nExec=%s\n' "$HOME/.local/bin/nicerice-dock" > ~/.config/autostart/plank.desktop
start_app ~/.local/bin/nicerice-dock

if (( LIBREWOLF )); then
  step "Setting up LibreWolf"
  lw=$HOME/.config/librewolf/librewolf/librewolf.overrides.cfg
  if [[ ! -e $lw ]]; then
    mkdir -p "$(dirname "$lw")"
    install -m 644 "$REPO/librewolf/librewolf.overrides.cfg" "$lw"
  fi
  xdg-mime default librewolf.desktop x-scheme-handler/http x-scheme-handler/https text/html application/xhtml+xml
  # Without this description Xfce hangs when another program opens a link
  mkdir -p ~/.config/xfce4 ~/.local/share/xfce4/helpers
  install -m 644 "$REPO/librewolf/xfce-helper.desktop" ~/.local/share/xfce4/helpers/librewolf.desktop
  touch ~/.config/xfce4/helpers.rc
  sed -i '/^WebBrowser=/d' ~/.config/xfce4/helpers.rc
  echo WebBrowser=librewolf >> ~/.config/xfce4/helpers.rc
fi

# ---------------------------------------------------------------- Check
step "Check"
trap - ERR
set +e
missing=0
# shellcheck disable=SC2329  # report() calls the check functions indirectly
{
report() { # NAME COMMAND...
  local name=$1; shift
  if "$@" >/dev/null; then printf '    %-22s %sOK%s\n' "$name" "$G" "$N"
  else printf '    %-22s %sMISSING%s\n' "$name" "$R" "$N"; missing=1; fi
}
packages_ok() { local p; for p in "${packages[@]}"; do installed "$p" || { info "missing: $p" >&2; return 1; }; done; }
xf() { python3 "$REPO/lib/xfconf.py" check "$REPO/config/xfconf.json" "$1" "${subst[@]}"; }
shell_ok() { cmp -s "$REPO/config/zshrc" ~/.zshrc && zsh -n ~/.zshrc && grep -qF 'NiceRice' ~/.bashrc; }
logo_ok() { cmp -s "$REPO/bin/debian-spin.py" ~/.local/share/debian-spin.py && command -v fastfetch; }
themes_ok() { [[ -f ~/.themes/Dracula-Blue/gtk-3.20/gtk.css && -f ~/.themes/border-only/xfwm4/themerc && -d /usr/share/icons/Papirus-Dark && -e $icons/apps/scalable/nicerice-menu.svg ]]; }
cursor_ok() { up_to_date "$cursors" "$cursors_state" && [[ -s $cursors/cursors/left_ptr && -s $cursors/cursors/xterm ]]; }
font_ok() { [[ $(fc-match -f '%{family}' 'JetBrains Mono') == 'JetBrains Mono'* ]]; }
running() { local _; for _ in {1..30}; do pgrep -u "$UID" -x "$1" && return 0; sleep 0.1; done; return 1; }
wallpaper_ok() {
  local m p
  while read -r m; do
    p=$(xfconf-query -c xfce4-desktop -p "/backdrop/screen0/monitor$m/workspace0/last-image") && [[ -f $p && $p == "$images"/* ]] || return 1
  done < <(xrandr --query | awk '/ connected/ {print $1}')
}
window_memory_ok() {
  [[ -f ~/.config/autostart/window-memory.desktop && -f ~/.local/bin/center-window.py ]] || return 1
  cmp -s "$REPO/config/window-size.json" ~/.config/nicerice/window-size.json && python3 -c 'import Xlib' || return 1
  sleep 1   # long enough to notice a crash right after the start
  [[ $(window_memory_pids | wc -l) == 1 ]]
}
dock_ok() { [[ $(gsettings get "$PLANK" theme) == "'Clear'" ]] && running plank && grep -q plank-dot.so "/proc/$(pgrep -u "$UID" -o -x plank)/maps"; }
librewolf_ok() { installed librewolf && [[ -f ~/.local/share/xfce4/helpers/librewolf.desktop ]] && python3 -c 'import json,sys; e=json.load(open(sys.argv[1]))["policies"]["ExtensionSettings"]; sys.exit("addon@darkreader.org" not in e)' "$POLICY"; }
}

report "Packages" packages_ok
report "Shell" shell_ok
report "Logo" logo_ok
report "Themes and icons" themes_ok
report "Mouse cursor" cursor_ok
report "Font" font_ok
report "Appearance" xf xsettings
report "Windows" xf xfwm4
report "Shortcuts" xf xfce4-keyboard-shortcuts
report "Terminal" xf xfce4-terminal
report "Desktop" xf xfce4-desktop
report "Panel" xf xfce4-panel
report "Panel running" running xfce4-panel
report "Wallpaper" wallpaper_ok
report "Window memory" window_memory_ok
report "Dock" dock_ok
if (( LIBREWOLF )); then report "LibreWolf" librewolf_ok; fi

echo
if (( missing )); then
  echo "At least one area is missing. Run ./install.sh again or look at the messages above."
else
  echo "Done. Please log out and back in once so that everything takes effect."
fi
echo "Back to the old state: $REPO/uninstall.sh"
exit "$missing"
