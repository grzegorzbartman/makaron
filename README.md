<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/branding/makaron-logo-dark.svg">
    <img src="assets/branding/makaron-logo.svg" alt="Makaron" width="460">
  </picture>
</p>

<h1 align="center">Focused macOS Work Environment</h1>

<p align="center">
A keyboard-driven macOS setup for focused work: native macOS desktops with tiling where you want it,<br>
a fast keyboard panel for every window and action, the Ghostty terminal, and developer tools in one step.
</p>

> **Why "Makaron"?** The name comes from the Polish word for "pasta", which sounds similar to "Mac" at the beginning - a playful nod to macOS while keeping a Polish identity.

> [!TIP]
> Press `⌥Space` anywhere. The Makaron panel lists every window on every desktop, every action, and your system numbers. Type to find anything, `↩` to go there, `?` for all shortcuts.

## Perfect For

- **Keyboard-driven workers** - Switch desktops, find windows, tile and resize without touching the mouse
- **Deep-work setups** - Native macOS desktops, no extra bar, one small menu bar item
- **Terminal users** - Ghostty plus fast CLI tools (fzf, btop, lazygit)
- **Developers** - Optional group with containers and language tooling

## Requirements

- macOS 27 or later on Apple Silicon (for Makaron.app)
- Command Line Tools for Xcode: `xcode-select --install`
- Internet connection and admin access for Homebrew packages and system settings

## Quick Installation

```bash
curl -sL https://raw.githubusercontent.com/grzegorzbartman/makaron/main/install.sh | bash
```

After installation, reload your shell or open a new terminal, then run `makaron-ui-full`. macOS asks once for
**Privacy & Security → Device Control and Data Access** (Accessibility) for Makaron.

## What Gets Installed

### Makaron.app
Built from source on your Mac (`app/`), signed with a local certificate so the permission survives updates, and
started by a LaunchAgent. It uses the desktops macOS already has (Mission Control), and needs only Accessibility.

- **Menu bar item** - The current desktop's name (or number) and whether it tiles. Optionally CPU, memory, and storage.
- **Desktop names** - Name a desktop "Development" or "Komunikacja" with `⌘R` in the panel. The name follows the desktop when you reorder desktops in Mission Control.
- **Makaron panel** (`⌥Space` or a click on the item) - Windows grouped by desktop, actions, settings, shortcuts,
  CPU history, memory, storage, and uptime. Everything works from the keyboard. See [The panel](#the-panel).
- **Tiling per desktop** (`⌥⇧T`) - Dwindle or accordion, like Hyprland and AeroSpace.
- **Move & Zoom** - Moom-style halves, thirds, and quarters on desktops without tiling.
- **⌘⇥ window switcher** - One row per window, from every desktop.
- **Desktop keys** - `⌥1`-`⌥0` switch, `⌥⇧1`-`⌥⇧0` move the focused window, `⌥←` `⌥→` step through desktops.

### Productivity Tools
- **Ghostty** - Fast, modern terminal emulator (configuration stays user-managed); `⌥↩` opens a window
- **btop** - System resource monitor
- **Upsun CLI** - Upsun command-line tool

### Development Tools (optional)
- **Docker Desktop**, **DDEV**, **Composer**, **LazyDocker**, **LazyGit**, **Node.js**, **pipx**

### System Configuration
- **macOS Settings** - Fast Dock animations, desktops kept in order, separate desktops per display
- **Migration System** - Safe, incremental configuration updates
- **User Config** - `~/.config/makaron/makaron.conf`

## The Panel

Press `⌥Space` (or click the menu bar item). The panel opens in the middle of the screen without taking focus
from your app, so Move & Zoom actions still act on your window. With an empty search, `↩` goes back to the window
you used before, like a quick `⌘⇥`.

| Keys | What happens |
|---|---|
| type | Search windows, apps, desktops, and actions; accents do not matter, letters in order match |
| `↑` `↓`, `⌃N` `⌃P`, `⌃J` `⌃K` | Select |
| `↩` | Focus the window, or run the action |
| `⌘↩` | Bring the selected window to this desktop |
| `⌘1`-`⌘0` | Switch to a desktop |
| `⌘⇧1`-`⌘⇧0` | Move the selected window to a desktop |
| `⌘W` `⌘M` `⌘Q` | Close, minimize or restore the window, quit its app |
| `⌘T` | Tile this desktop on or off |
| `⌘R` | Name the desktop of the selected window (or this one); empty shows its number again |
| `⌘N` | New desktop |
| `⇥` | Windows, Settings, Keys |
| `⌘,` / `?` | Settings / shortcuts |
| `esc` | Clear the search, go back, close |

**Settings** (`⌘,`) toggle the numbers in the menu bar, the ⌘⇥ options, the Dock, and tiling for this desktop.
The Dock can be visible or hidden: tiling and Move & Zoom always use the space it leaves.

## Keyboard Shortcuts

`⌥⇧/` opens the full list in the panel. It is built from the same tables the app registers.

| Keys | What happens |
|---|---|
| `⌥Space` | Makaron panel |
| `⌥1`-`⌥0` / `⌥⇧1`-`⌥⇧0` | Switch to desktop / move the window to desktop |
| `⌥←` `⌥→`, `⌥`` ` | Previous / next desktop, back to the last one |
| `⌥⇧T` | Tile this desktop on or off |
| `⌥↩` | New terminal window |
| `⌘⇥` | Window switcher, all desktops |
| `⌃⌥` + arrows, letters | Move & Zoom (desktops without tiling), focus neighbors (tiled desktops) |

`⌥` is never bound to a, c, e, l, n, o, s, x, or z, which type Polish letters. macOS creates desktops in Mission
Control or with `⌘N` in the panel; the Switch to Desktop shortcuts exist for desktops 1 to 10.

## Updates

```bash
makaron-update
```

Fetches the latest release (or `main` on the edge channel), runs pending migrations, rebuilds Makaron.app when its
source changed, and restarts it. The menu bar item shows an arrow when an update is available.

## Commands

- **`makaron`** - Command line for the running app: `makaron desktop 3`, `makaron tile on`, `makaron frame left-half`, `makaron name-desktop 2 Development`, `makaron list`, `makaron keys`, `makaron help`
- **`makaron-ui-full`** / **`makaron-ui-stop`** - Start or stop Makaron.app (stop gives the system ⌘⇥ back)
- **`makaron-update`** - Update (`--stable` / `--edge` persist the channel)
- **`makaron-version`** - Installed version and update channel
- **`makaron-doctor`** - Health check with safe repairs (`--fix`, `--json`)
- **`makaron-reinstall`** / **`makaron-uninstall`** - Reinstall from scratch / remove everything
- **`makaron-migrate`** - Run pending migrations
- **`makaron-select-packages`** - Choose optional packages again
- **`makaron-macos-config-reload`** - Apply macOS settings again

## Troubleshooting

- **Health check**: `makaron-doctor`, then `makaron-doctor --fix`
- **Clicks and keys do nothing**: the Accessibility permission is missing or belongs to an older build. Reset it:

```bash
tccutil reset Accessibility io.github.grzegorzbartman.makaron
```

```bash
makaron-ui-full
```

- **The system ⌘⇥ stopped working after a crash**: `makaron restore`
- **Commands are missing**: `source ~/.zshrc`, or add `$HOME/.local/share/makaron/bin` to `PATH`
- **Tiling ignores a second display**: turn on **Desktop & Dock → Displays have separate Spaces** and log out

## Files

- `app/` - Makaron.app sources (Swift, built with `swiftc`), tests, build and signing scripts
- `src/` - Small Swift helpers: Dock autohide, menu bar autohide
- `install/` - Modular installation scripts
- `migrations/` - Timestamped migrations for existing installs
- `templates/makaron.conf.default` - Default user configuration
- `bin/` - Commands

## User Configuration

`~/.config/makaron/makaron.conf` is created on install and regenerated from the template on update; your values
win. Most settings live in the panel (`⌘,`).

```bash
CPU_ALERT_THRESHOLD=80       # CPU turns red above this usage (%)
MEMORY_ALERT_THRESHOLD=80    # Memory turns red above this usage (%)
STORAGE_ALERT_THRESHOLD=90   # Storage turns red above this usage (%)
MAKARON_CHANNEL=stable       # Update channel: stable | edge
```

## Uninstall

```bash
makaron-uninstall
```

Stops Makaron.app, gives the system ⌘⇥ back, restores macOS settings from the snapshot taken at install time, and
removes Makaron. `--dry-run` shows the plan first.

## Releases and Update Channels

Makaron ships as tagged releases (`vX.Y.Z`). `makaron-update` follows the **stable** channel by default.

```bash
makaron-update --edge     # follow latest main
makaron-update --stable   # back to releases
```

## Contributing

Read [AGENTS.md](AGENTS.md) for the development rules, then open a pull request from a feature branch.

## License

Makaron is licensed under the MIT License - see [LICENSE](LICENSE). Makaron.app (`app/`) reuses window server
declarations and the window focus record from [AltTab](https://github.com/lwouis/alt-tab-macos), so `app/` is
licensed under the GPL-3.0 - see [app/LICENSE](app/LICENSE).
