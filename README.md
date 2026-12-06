<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/branding/makaron-logo-dark.svg">
    <img src="assets/branding/makaron-logo.svg" alt="Makaron" width="460">
  </picture>
</p>

<h1 align="center">Focused macOS work environment</h1>

<p align="center">
A keyboard-driven macOS setup: native macOS desktops with tiling where you want it,<br>
one keyboard panel for every window and action, and the Ghostty terminal.
</p>

> **Why "Makaron"?** The name is the Polish word for "pasta", and it starts like "Mac".

![The Makaron panel: windows grouped by desktop on the left, desktops and system numbers on the right, key hints at the bottom](docs/images/makaron-panel.png)

> [!TIP]
> Press `⌥Space` anywhere. The Makaron panel lists every window on every desktop, the actions, and your system numbers. Type to find a window, press `↩` to go there, and press `?` for all shortcuts.

## Who it is for

- Keyboard-driven workers who switch desktops, find windows, and tile them without the mouse.
- People who want a small install. Makaron adds Homebrew, Ghostty, gum, and jq, and nothing else.

## Requirements

- macOS 27 or later on Apple Silicon. Makaron.app does not build on older systems or Intel Macs.
- Command Line Tools for Xcode: `xcode-select --install`.
- An internet connection and admin access for Homebrew and system settings.

## Install

```bash
curl -sL https://raw.githubusercontent.com/grzegorzbartman/makaron/main/install.sh | bash
```

Then open a new terminal and start Makaron:

```bash
makaron-ui-full
```

macOS asks two questions the first time:

1. Whether `codesign` may use the "makaron local signing" key. Choose **Always Allow**, so updates keep the permission.
2. For **Privacy & Security → Device Control and Data Access** (Accessibility). Turn on **Makaron**.

## What gets installed

### Makaron.app

The installer builds Makaron.app from the source in `app/` on your Mac, signs it with a local certificate, and adds a LaunchAgent. `makaron-ui-full` starts the app, and the LaunchAgent starts it at every login. It uses the desktops that macOS already has in Mission Control. It needs only the Accessibility permission.

- **Menu bar item.** Shows the current desktop's name, or its number, and whether the desktop tiles. It can also show every desktop number with the current one filled, like SketchyBar did, and CPU, memory, and storage. Turn these on in the panel settings.
- **Makaron panel.** Opens with `⌥Space`, a click on the menu bar item, or Makaron in Spotlight. See [The Makaron panel](#the-makaron-panel).
- **Desktop names.** Press `⌘R` in the panel to name a desktop, for example "Development" or "Komunikacja". The name stays with the desktop when you reorder desktops in Mission Control.
- **Tiling per desktop.** Press `⌥⇧T` to tile the current desktop as dwindle or accordion, like Hyprland and AeroSpace do.
- **Move & Zoom.** Halves, thirds, and quarters for the focused window, like Moom, on desktops without tiling.
- **⌘⇥ window switcher.** One row per window, from every desktop.
- **Desktop keys.** `⌥1` to `⌥0` switch desktops. `⌥⇧1` to `⌥⇧0` move the focused window.

### Tools

- **Homebrew.** The installer adds it when it is missing.
- **Ghostty.** A fast terminal. Makaron does not manage its configuration. `⌥↩` opens a new window on the current desktop.
- **gum** and **jq.** Small command-line tools that the Makaron scripts use.

Makaron installs no other packages. Install the tools you want with Homebrew.

### System settings

The installer changes these macOS settings. `makaron-uninstall` puts back the values that it saved before the change.

- **Dock.** Hides automatically, with no delay and fast animations. Press `⌥Space` and choose **Show the Dock** to keep it visible. Pinned apps stay as they are.
- **Desktops.** Keep their order, so `⌥1` always goes to the same desktop. Each display has its own desktops.
- **Menu bar.** Visible on the desktop and hidden in full screen, because the Makaron item lives there.
- **Trackpad.** Tap to click. `makaron-ui-full` turns off Three Finger Drag, so three finger swipes switch desktops.
- **Keyboard and text.** Faster key repeat. No autocorrect, no automatic capitals, no smart quotes or dashes, and no accent popup when you hold a key.
- **Finder.** List view, hidden files shown, path bar and status bar, folders first, new windows open your home folder, search the current folder. The `~/Library` folder is visible.
- **Screenshots.** PNG without the window shadow, saved to `~/Desktop/Screenshots`.
- **Other.** No warning when you open a downloaded app for the first time (`LSQuarantine`). No `.DS_Store` files on network and USB drives. Expanded save and print dialogs. New documents save to your Mac, not to iCloud. Reduce transparency is on. Apple Intelligence is off.

Your Makaron settings live in `~/.config/makaron/makaron.conf`. Migrations update existing installs.

## The Makaron panel

Press `⌥Space`, click the menu bar item, or open Makaron from Spotlight. If Makaron is not running, Spotlight starts it. The panel opens in the middle of the screen. Your app keeps its focused window, so Move & Zoom actions from the panel act on that window. With an empty search, `↩` goes back to the window you used before, like a quick `⌘⇥`.

| Keys | What happens |
|---|---|
| Type | Search windows, apps, desktops, and actions. Accents do not matter, and letters in order match. |
| `↑` `↓`, `⌃N` `⌃P`, `⌃J` `⌃K` | Select a row |
| `↩` | Focus the window, or run the action |
| `⌘↩` | Bring the selected window to this desktop |
| `⌘1` to `⌘0` | Switch to a desktop |
| `⌘⇧1` to `⌘⇧0` | Move the selected window to a desktop |
| `⌘W` | Close the window |
| `⌘M` | Minimize the window, or restore it |
| `⌘Q` | Quit the window's app |
| `⌘T` | Turn tiling on or off for this desktop |
| `⌘R` | Name the desktop of the selected window, or this desktop. An empty name shows the number again. |
| `⌘N` | Add a desktop |
| `⇥` | Switch between Windows, Settings, and Keys |
| `⌘,` | Settings |
| `?` | All shortcuts |
| `esc` | Clear the search, go back, or close |

**Settings** (`⌘,`) choose what the menu bar item shows: every desktop number, CPU, memory, and storage. They set the ⌘⇥ options, show or hide the Dock, turn tiling on for this desktop, and name each desktop. Tiling and Move & Zoom always use the space that the Dock leaves free.

## Keyboard shortcuts

`⌥⇧/` opens the full list in the panel. The app builds the list from the same tables that it registers.

| Keys | What happens |
|---|---|
| `⌥Space` | Open the Makaron panel |
| `⌥1` to `⌥0` | Switch to desktop 1 to 10 |
| `⌥⇧1` to `⌥⇧0` | Move the focused window to desktop 1 to 10 |
| `⌥←` `⌥→` | Switch to the previous or next desktop |
| ``⌥` `` | Go back to the last desktop |
| `⌘⌥←` `⌘⌥→` | Move the focused window to the previous or next desktop |
| `⌥⇧T` | Turn tiling on or off for this desktop |
| `⌥↩` | Open a new terminal window |
| `⌘⇥` | Switch windows across all desktops |
| `⌃⌥` with an arrow or a letter | Move & Zoom on desktops without tiling. Focus the neighbor window on tiled desktops. |

Makaron never binds `⌥` with a, c, e, l, n, o, s, x, or z, because these keys type Polish letters. The Switch to Desktop shortcuts exist for desktops 1 to 10 only.

## Update

```bash
makaron-update
```

The command fetches the latest release, or `main` on the edge channel. It runs pending migrations, rebuilds Makaron.app when its source changed, and restarts it. The menu bar item shows an arrow when an update is available.

Updating from a version that installed optional packages, fonts, or `brew autoupdate` changes nothing on your Mac. Makaron stops installing them, and they stay installed.

Updating from a version with AeroSpace and SketchyBar runs a migration. The migration stops both apps, removes their Makaron configuration, and starts Makaron.app. Their Homebrew packages stay installed.

## Commands

| Command | What it does |
|---|---|
| `makaron` | Controls the running app, for example `makaron desktop 3`, `makaron tile on`, `makaron frame left-half`, `makaron name-desktop 2 Development`, `makaron list`, and `makaron help` |
| `makaron-ui-full` | Starts Makaron.app |
| `makaron-ui-stop` | Stops Makaron.app and gives the system ⌘⇥ back |
| `makaron-update` | Updates Makaron. `--stable` and `--edge` choose the channel. |
| `makaron-version` | Prints the installed version and channel |
| `makaron-doctor` | Checks the install. `--fix` repairs safe issues, and `--json` prints JSON. |
| `makaron-reinstall` | Reinstalls from scratch |
| `makaron-uninstall` | Removes Makaron |
| `makaron-migrate` | Runs pending migrations |
| `makaron-macos-config-reload` | Applies the macOS settings again |

## Troubleshooting

Run `makaron-doctor` first, then `makaron-doctor --fix`.

If clicks and keys do nothing, the Accessibility permission is missing or belongs to an older build. Reset it and start Makaron again:

```bash
tccutil reset Accessibility io.github.grzegorzbartman.makaron
```

```bash
makaron-ui-full
```

If the system ⌘⇥ stops working after a crash, give it back:

```bash
makaron restore
```

If the commands are missing, run `source ~/.zshrc`. If they are still missing, add `$HOME/.local/share/makaron/bin` to `PATH`.

If tiling ignores a second display, turn on **Desktop & Dock → Displays have separate Spaces** and log out.

## Files

| Path | Contents |
|---|---|
| `app/` | Makaron.app: Swift sources, tests, build, signing, and permission scripts |
| `src/` | Swift helpers for Dock autohide and menu bar autohide |
| `install/` | Installation scripts |
| `migrations/` | Timestamped migrations for existing installs |
| `templates/makaron.conf.default` | Default user configuration |
| `bin/` | Commands |

## User configuration

The installer creates `~/.config/makaron/makaron.conf`. Updates regenerate it from the template and keep your values. Most settings live in the panel under `⌘,`.

```bash
CPU_ALERT_THRESHOLD=80       # CPU turns red above this usage (%)
MEMORY_ALERT_THRESHOLD=80    # Memory turns red above this usage (%)
STORAGE_ALERT_THRESHOLD=90   # Storage turns red above this usage (%)
MAKARON_CHANNEL=stable       # Update channel: stable or edge
```

## Uninstall

```bash
makaron-uninstall
```

The command stops Makaron.app and gives the system ⌘⇥ back. It restores the macOS settings from the snapshot that the installer took, and it removes Makaron. Add `--dry-run` to see the plan first.

## Releases and update channels

Makaron ships as tagged releases named `vX.Y.Z`. `makaron-update` follows the **stable** channel by default.

```bash
makaron-update --edge
```

```bash
makaron-update --stable
```

The first command follows the latest `main`. The second goes back to releases.

## Contributing

Read [AGENTS.md](AGENTS.md) for the development rules. Then open a pull request from a feature branch.

## License

Makaron is licensed under the MIT License. See [LICENSE](LICENSE). Makaron.app in `app/` reuses window server declarations and the window focus record from [AltTab](https://github.com/lwouis/alt-tab-macos), so `app/` is licensed under the GPL-3.0. See [app/LICENSE](app/LICENSE).
