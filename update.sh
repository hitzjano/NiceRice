#!/bin/bash
# Takes over changes from this configured machine into the repo.
# Nothing is committed or uploaded.
set -Eeuo pipefail
REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "$REPO/lib/common.sh"
export PYTHONDONTWRITEBYTECODE=1
trap 'die "Error in line $LINENO at: $BASH_COMMAND"' ERR

case ${1:-} in
  "") ;;
  -h|--help) echo "Usage: ./update.sh   (takes over changes from this machine into the repo, no commit)"; exit 0 ;;
  *) die "Unknown option: $1" ;;
esac
(( EUID != 0 )) || die "Run this as a normal user."
session
TEMP=$(mktemp -d)
mkdir "$TEMP/probe"
trap 'rm -rf -- "$TEMP"' EXIT

# Check a copy first, then write to the repo
take() { # SOURCE TARGET-IN-REPO
  local source=$1 target=$REPO/$2 probe
  [[ -f $source ]] || { info "not present here: ${source/#$HOME/\~}"; return 0; }
  if cmp -s "$source" "$target"; then return 0; fi
  probe=$TEMP/probe/$(basename "$2")
  cp "$source" "$probe"
  if "$REPO/lib/check-privacy.sh" "$probe" > "$TEMP/matches"; then
    install -m "$(stat -c %a "$target" 2>/dev/null || echo 644)" "$probe" "$target"
    info "taken over: $2"
  else
    info "${R}NOT taken over${N}, personal data in ${source/#$HOME/\~}:"
    cut -d: -f1,3- "$TEMP/matches" | sed 's/^/      /'
  fi
}

step "Files"
take ~/.zshrc config/zshrc
take ~/.config/nicerice/bashrc config/bashrc
take ~/.config/gtk-3.0/gtk.css config/gtk.css
take ~/.local/share/debian-spin.py bin/debian-spin.py
take ~/.local/bin/nicerice-dock bin/nicerice-dock
take ~/.local/bin/nicerice-wallpaper bin/nicerice-wallpaper
# The remembered positions in ~/.local/state/window-memory.json are personal and stay out
take ~/.local/bin/window-memory.py bin/window-memory.py
take ~/.local/bin/center-window.py bin/center-window.py
take ~/.config/autostart/window-memory.desktop config/window-memory.desktop
take ~/.config/nicerice/window-size.json config/window-size.json
take ~/.local/share/plank/themes/Clear/dock.theme config/plank-clear.theme

step "Xfce settings"
cp "$REPO/config/xfconf.json" "$TEMP/xfconf.json"
python3 "$REPO/lib/xfconf.py" collect "$TEMP/xfconf.json" | sed 's/^/    /'
take "$TEMP/xfconf.json" config/xfconf.json

step "Dock"
if [[ $(gsettings list-relocatable-schemas) == *net.launchpad.plank.dock.settings* ]]; then
  while IFS=$'\t' read -r k _; do
    printf '%s\t%s\n' "$k" "$(gsettings get "$PLANK" "$k")"
  done < "$REPO/config/plank.tsv" > "$TEMP/plank.tsv"
  take "$TEMP/plank.tsv" config/plank.tsv
  info "Pinned: $(gsettings get "$PLANK" dock-items)"
  info "To pin other programs, add them with 'pin' in install.sh."
fi

step "Wallpaper"
image=$(find "$DATA/wallpaper" -maxdepth 1 -type f -printf '%T@ %p\n' 2>/dev/null | sort -rn | head -n 1 | cut -d' ' -f2- || true)
if [[ -n $image ]] && ! find "$REPO/wallpaper" -type f -exec cmp -s {} "$image" \; -print | grep -q .; then
  info "New image: $(basename "$image")"
  info "Only include it if you made it yourself or it has a free licence."
  answer=n
  [[ ! -t 0 ]] || read -rp "    Add it to the repo? [y/N] " answer
  if [[ $answer == [yY]* ]]; then
    take "$image" "wallpaper/$(basename "$image")"
    info "Delete the old image in wallpaper/ yourself, otherwise all of them get installed."
  fi
else
  info "Unchanged."
fi

step "LibreWolf add-ons"
take ~/.config/librewolf/librewolf/librewolf.overrides.cfg librewolf/librewolf.overrides.cfg
# Only the add-on list is read, nothing else from the profile
python3 - "$REPO/librewolf/policies.json" <<'P'
import json, pathlib, sys
file = pathlib.Path(sys.argv[1])
d = json.loads(file.read_text())
wanted = d["policies"]["ExtensionSettings"]
present = {}
for f in pathlib.Path.home().glob(".config/librewolf/librewolf/*/extensions.json"):
    for a in json.loads(f.read_text())["addons"]:
        if a["type"] == "extension" and a["location"] == "app-profile" and a["active"]:
            present[a["id"]] = (a["defaultLocale"].get("name"), a.get("sourceURI") or "")
for i, (name, source) in present.items():
    if i in wanted:
        continue
    if not source.startswith("https://addons.mozilla.org/"):
        print(f"    NOT taken over, not from addons.mozilla.org: {name}")
        continue
    wanted[i] = {"install_url": f"https://addons.mozilla.org/firefox/downloads/latest/{i}/latest.xpi",
               "installation_mode": "normal_installed"}
    print(f"    new: {name}")
if present:
    for i in wanted.keys() - present.keys():
        print(f"    not installed here, but stays in the repo: {i}")
file.write_text(json.dumps(d, indent=2, ensure_ascii=False) + "\n")
P

step "Programs"
# Hints only: you decide whether a package belongs in the repo
known=$TEMP/known
{ cat "$REPO"/packages/*.txt | grep -v '^#'
  dpkg-query -W -f '${Priority} ${Package}\n' | awk '$1 ~ /required|important|standard/ {print $2}'
  zgrep -hE '^Commandline: apt-get .*(APT::Status-Fd|--no-remove)' /var/log/apt/history.log* 2>/dev/null | tr ' ' '\n'
} | sort -u > "$known" || true
apt-mark showmanual | sort -u | comm -23 - "$known" | grep -vE '^(task-|lib|linux-image|grub|firmware)' > "$TEMP/new" || true
if [[ -s $TEMP/new ]]; then
  info "Installed manually and not in the repo:"
  sed 's/^/      /' "$TEMP/new"
  info "Add the ones you want to packages/apps.txt, the others to packages/ignore.txt."
else
  info "Nothing new."
fi

step "Checking for personal data"
if "$REPO/lib/check-privacy.sh"; then info "${G}Nothing found.${N}"
else die "Matches in the repo, see above. Clean up before committing."; fi

echo
git -C "$REPO" status --short 2>/dev/null || true
echo "Done. Review with 'git diff', then commit yourself."
