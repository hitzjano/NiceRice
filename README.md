# NiceRice

One command turns a fresh Debian 13 with Xfce into this:

![Desktop with panel, dock and wallpaper](docs/images/desktop.png)

![Centered terminal with the spinning Debian logo](docs/images/terminal.gif)

![Centered file manager](docs/images/files.png)

![Tiled windows with btop, fastfetch and lazygit](docs/images/tiling.png)

## Installation

You need Debian 13, Xfce on X11 and a user with `sudo` rights. Log in to the desktop, open a terminal and run:

```bash
sudo apt install -y git && git clone https://github.com/hitzjano/NiceRice.git ~/NiceRice && ~/NiceRice/install.sh
```

Then log out and back in once.

| Option | Effect |
|---|---|
| *(none)* | install everything |
| `--without-librewolf` | skip LibreWolf and its add-ons |
| `--without-apps` | skip `btop` and `ncdu` |

You can run the script as often as you like. Before changing anything it saves the current state to `~/.local/share/nicerice/backups/`. Time zone, language, keyboard and power settings stay untouched. At the end it prints `OK` or `MISSING` for each area.

If Debian says "is not in the sudoers file", run this as root and log in again: `/usr/sbin/adduser USERNAME sudo`

## What you get

- **Shell:** zsh in the Xfce terminal with grey suggestions (Tab accepts them), a Tab menu and syntax highlighting. Your login shell stays bash.
- **Terminal:** custom colours, slightly transparent, and a Debian logo that spins next to fastfetch until you first press Enter
- **Xfce:** Dracula-Blue theme, border-only window frames, single-colour cyan icons, JetBrains Mono font, a slim transparent top panel, 4 workspaces
- **Mouse cursor:** cyan border like the active window, see-through dark inside. A plain rectangle over text, and a hand that closes while you drag a window.
- **Windows:** programs open centered at a default size. After that each program remembers its size, position, maximized and fullscreen state.
- **Files:** Thunar with the same background and transparency as the terminal
- **Dock:** Plank with its own transparent theme, always visible. The first icon opens the application menu. The dot below the active program rises a little.
- **LibreWolf:** default browser with uBlock Origin, Dark Reader and nightTab
- **Programs:** `btop` with matching colours, `ncdu`

`lazygit` in the screenshot is not installed by default. Get it with `sudo apt install lazygit`.

### Shortcuts

| Keys | Effect |
|---|---|
| Super + ← / → | left / right half |
| Super + ↑ / ↓ | maximise / minimise |
| Super + Alt + ← / → | top left / top right quarter |
| Super + Alt + ↓ / ↑ | bottom left / bottom right quarter |
| Super + C | center the window and reset it to the default size |
| Super + T | terminal |
| Super + E | files |
| Super + R | run a program |

Windows also tile when you drag them to the screen edge. xfwm4 remembers only one key per action, so these shortcuts replace the defaults (Super + numpad, Alt + F9, Alt + F10).

## Changing the wallpaper

Put an image into `~/.local/share/nicerice/wallpaper/` and run `nicerice-wallpaper`. The newest image is used on all monitors and workspaces, including monitors you connect later and remote desktop (RDP) sessions. An image chosen in the Xfce settings is kept at login.

## Changing the window size

- **Default size:** set `width` and `height` in `config/window-size.json` (fractions of the free screen area) and run `./install.sh` again. New programs and Super + C both use it.
- **Forget all positions:** `pkill -f window-memory.py; rm ~/.local/state/window-memory.json`, then log out and back in.
- **Leave a program alone:** add its window class in lower case to `IGNORE` in `bin/window-memory.py` and run `./install.sh` again.

## Changing the icon colour

Set `ICON_COLOR` in `install.sh` and run it again. Programs without a YAMIS icon keep their coloured Papirus icon.

## Changing the mouse cursor

`lib/cursors.py` draws the cursors during installation. Colours, border width (`LINE`) and `OPACITY` are at the top, followed by the shapes: `BEAM` is the rectangle over text, `HAND` the link cursor, `CLOSING` the hand while dragging. Run `./install.sh` again after a change, then log out and back in.

## Changing the dock

- **Hide it automatically:** `gsettings set net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/ hide-mode auto`. The dock then only appears when the mouse touches the middle of the bottom edge.
- **Rising dot:** Plank has no setting for this, so `src/plank-dot.c` is compiled during installation and loaded into Plank. `RISE` is the height, `ActiveTime` in `config/plank-clear.theme` the speed. Without `~/.local/lib/nicerice/plank-dot.so` Plank starts with its normal look.

## Manual steps

- **nightTab:** the start page lives in the browser profile. Export it in the nightTab settings under "Data" on the old machine and import it on the new one.
- **LibreWolf settings:** put your own values into `~/.config/librewolf/librewolf/librewolf.overrides.cfg`.
- **LibreWolf policies:** `/etc/librewolf/policies/policies.json` contains the shipped policies plus the add-ons. Run `./install.sh` again after major LibreWolf updates to pick up new defaults.

## Going back

```bash
~/NiceRice/uninstall.sh                   # restore files and settings
~/NiceRice/uninstall.sh --with-packages   # also remove the packages that were added
```

This restores the state from before the first installation. The current state is saved first, so nothing gets lost.

## Taking changes back into the repo

On a machine set up with NiceRice, `./update.sh` reads the current settings and writes them to the repo. Values containing a user name, host name, home path, IP, email address or key are rejected and shown. Nothing is committed. `lib/check-privacy.sh` searches the whole repo at any time.

## Sources and licences

Themes, icons and the font are not part of this repo. They are downloaded during installation, pinned to a fixed version where possible.

| What | Source | Licence |
|---|---|---|
| Dracula GTK (base for Dracula-Blue, recoloured locally) | [dracula/gtk](https://github.com/dracula/gtk), commit `71640b9` | GPL-3.0 |
| border-only (window frames) | [iamabhas/dotfiles](https://github.com/iamabhas/dotfiles), commit `f3407eb` | none stated |
| JetBrains Mono 2.242 | [JetBrains/JetBrainsMono](https://github.com/JetBrains/JetBrainsMono) | OFL-1.1 |
| YAMIS icons (recoloured locally) | [harpoonwithaz/YAMIS-Cosmic](https://github.com/harpoonwithaz/YAMIS-Cosmic), commit `8e6ef01`, based on [YAMIS by Dirn](https://bitbucket.org/dirn-typo/yet-another-monochrome-icon-set) | GPL-3.0 |
| Papirus icons, Plank, other packages | Debian 13 | see `/usr/share/doc/PACKAGE/copyright` |
| LibreWolf | [librewolf.net](https://librewolf.net), via `extrepo` | MPL-2.0 |
| Add-ons | [addons.mozilla.org](https://addons.mozilla.org) | see each add-on page |
| Wallpaper `Adam_ASCII.svg` | ASCII image after Michelangelo's "Creation of Adam" (public domain), glyphs from JetBrains Mono | glyphs OFL-1.1 |
| Debian logo as ASCII art | [Debian](https://www.debian.org/logos/) | LGPL-3.0+ or CC-BY-SA-3.0 |

The code in this repo is licensed under [MIT](LICENSE). NiceRice is not an official Debian project.
