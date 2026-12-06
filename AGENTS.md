# AGENTS.md

## What Is Makaron

Makaron is a macOS desktop environment manager for focused, keyboard-driven work. Its core is **Makaron.app**
(`app/`), built from source on the user's Mac: a menu bar item, the keyboard-driven Makaron panel (`⌥Space`),
tiling per desktop, Move & Zoom, and the ⌘⇥ window switcher, all on the **native macOS desktops (Spaces)** that
Mission Control manages. Around it Makaron installs Homebrew, gum, jq, Ghostty, and macOS
settings, and keeps them current with `makaron-update` and migrations.

Makaron once ran AeroSpace and SketchyBar. Migration `1796555143.sh` replaced them; `stop_legacy_ui` in
`bin/makaron-ui-helpers` keeps AeroSpace from coming back (its login item) and Makaron.app quits AeroSpace if it
starts anyway, because AeroSpace keeps every window on one macOS Space.

## General Guidelines
- Read this file for context before making changes.
- Ask 2-6 clarifying questions before implementing changes when requirements are unclear.
- If something doesn't work after 2-3 iterations, search Google using MCP Playwright.

## Contribution Workflow (Default)
Unless the user says otherwise, every change follows this flow:
- Never commit directly to `main`. Create a feature branch first (e.g. `feat/...`, `fix/...`).
- Before committing, run the pre-commit review (`.agents/skills/pre-commit-review/SKILL.md`):
  - Read this file, then `git status` and `git diff`.
  - Check for breakage risk for both new and existing users (the `makaron-update` path and `migrations/` folder).
  - Check that new keyboard shortcuts don't conflict with Polish characters (lowercase and uppercase: ą, ć, ę, ł, ń, ó, ś, ź, ż, Ą, Ć, Ę, Ł, Ń, Ó, Ś, Ź, Ż).
- Run `tests/run.sh` (makaron.conf regeneration, self-contained migrations; each test runs in a throwaway `HOME`) and the app checks in [Makaron.app](#makaronapp-app). CI runs `tests/run.sh` on `macos-latest` after compiling every `src/*.swift`, and builds and tests `app/` on `xcode-27`.
- Push the branch and open a Pull Request, then return the PR link to the user.

## Releasing

Full runbook: `docs/RELEASING.md`. Short version:
- Versions are git tags (`vX.Y.Z`), no VERSION file. `makaron-update` on the default `stable` channel resets the installed repo to the latest tag; `edge` follows `origin/main`.
- Semver: **patch** = bug fixes; **minor** = features, new `makaron.conf` variables, migrations; **major** = breaking changes or manual steps required.
- Cut a release after the PR merges and CI is green on `main`:

```bash
gh release create vX.Y.Z --target main --generate-notes
```

- Verify on an installed machine: `makaron-update` should show the new tag as target, then `Already up to date` on a second run; `makaron-version` prints the tag.
- Never tag a commit that predates the channel-aware `makaron-update` (stable users reset to that tag would lose the channel mechanism). Tag only current `main`.
- Merging a PR does NOT ship it to stable users - only tagging does. Batch merged PRs into a release deliberately.

## Code Style
- Short, concise shell scripts - no verbose comments.
- DRY and SOLID principles.
- Commit frequently with single-line messages when the user asks for commits.

## Installation & Updates
- Support both fresh installs and updates.
- Install scripts handle their own symlinks - detect and fix wrong targets automatically.
- Scripts must be idempotent.

### Helper Functions (`install/helpers.sh`)
Use these helpers in install scripts - they handle idempotency and errors gracefully:

```bash
# For GUI apps (casks) - skips if already in /Applications
install_cask "cask-name" "App Name"

# For CLI tools - continues on failure
install_formula "formula" "Display Name" "command-to-check"

# For critical CLI tools - exits on failure with CLT fix instructions
install_formula_critical "formula" "Display Name" "command-to-check"
```

**Important:** Never use `exit` in sourced scripts - use `return` instead, or the entire installation will stop.

**Tap trust:** Homebrew >= 6.0 will not load a non-official tap until it is trusted. Always pass the tap-qualified name (`user/tap/name`) to the install helpers - they call `brew_trust` for you, and Homebrew also self-trusts a qualified install. Short names from a third-party tap silently fail. External tap commands (e.g. `brew autoupdate`) cannot self-trust and need an explicit `brew trust --command user/tap/command`.

**Homebrew paths:** Always use `$(brew --prefix)` instead of hardcoded paths like `/opt/homebrew` - supports Apple Silicon, Intel, and local installs.

### Swift Helpers (`src/`)
Two single-file helpers, compiled by `install/desktop/makaron-app.sh` (`swiftc -O -o bin/makaron-<name> src/<name>.swift`), binaries gitignored:

- `dock.swift` (`bin/makaron-dock status|on|off|heal`) sets Dock autohide through the private `CoreDockSetAutoHideEnabled` (what System Events uses), so it needs no Automation permission. `heal`: autohide on but a Dock-side inset in `NSScreen.visibleFrame` -> re-toggle.
- `menubar.swift` (`bin/makaron-menubar always|desktop|fullscreen|never|status`) sets menu bar autohide the way System Settings does: `_HIHideMenuBar` + `AppleMenuBarVisibleInFullscreen`, `com.apple.controlcenter AutoHideMenuBarOption`, the SkyLight flag, then the distributed notifications. Makaron keeps the menu bar visible on the desktop ("In Full Screen Only"), because its item lives there.

---

## Makaron.app (`app/`)

### Hard rules
1. **One permission, Accessibility** (macOS 27: **Privacy & Security → Device Control and Data Access**). Never add screen capture, camera, microphone, or audio input APIs, and never add `NS…UsageDescription` keys. `app/check-permissions.sh` enforces it in CI. CoreAudio is not used; reading the output volume would be allowed, opening an input is not.
2. **Never need SIP disabled.** Desktop switching presses the user's **Switch to Desktop N** shortcut; moving a window to another desktop drags it by the title bar while pressing that shortcut. Do not call `CGSManagedDisplaySetCurrentSpace` or inject into the Dock.
3. **Always give the system ⌘⇥ back.** `setSystemCommandTab(enabled: false)` outlives the process. `atexit`, the SIGTERM/SIGINT/SIGHUP handlers in `main.swift`, **Disable**, `makaron restore`, `makaron-ui-stop`, and `makaron-uninstall` turn it back on. A new exit path must too.
4. **Keep the ⌘⇥ event tap callback fast and free of side effects** (`SwitcherKeys.swallows`): no I/O, no logging, no AX calls. Swallow only ⌘⇥ and ⌘⇧⇥, and the session keys while a session is active; never `flagsChanged`. Keep the `tapDisabledByTimeout` re-enable.
5. **macOS 27 on Apple Silicon only.** No `#available` checks.
6. **No dependencies and no build system.** `app/build.sh` compiles `app/src/*.swift` with `swiftc` (AppKit, SwiftUI for the panel, SkyLight).
7. **Everything on the main thread.** The only exception is the git update check in `Updater.swift`.
8. **Private APIs only in `app/src/Private.swift`.** Name who else uses a new one (AltTab, AeroSpace, yabai, Hammerspoon).
9. **Never change `CFBundleIdentifier`** (`io.github.grzegorzbartman.makaron`). macOS keys the permission to it.
10. **Tunable values in `app/src/Config.swift`.**
11. **Never bind ⌥ with a, c, e, l, n, o, s, x, or z.** On a Polish keyboard they type ą ć ę ł ń ó ś ź ż. A test checks every registered combo. Tiling keys are registered only while the current desktop tiles.
12. **Look like macOS, work from the keyboard.** Every panel action has a key, and the footer names the keys for the selected row.
13. **License:** `app/` reuses AltTab code and is GPL-3.0 (`app/LICENSE`); the rest of the repo is MIT.

### Code map
| File | Responsibility |
|---|---|
| `main.swift` | Entry point, `list`, `keys`, `restore`, CLI dispatch, log, exit handlers, permission prompt |
| `CLI.swift` | Usage, `Command(arguments:)`, sending a command to the running app, the `Shortcuts` table |
| `Controller.swift` | Refresh loop, the status item and panel, `Command` dispatch, key bindings per desktop, `PanelHost` |
| `StatusItem.swift` | The menu bar item: tiling symbol, desktop number, optional CPU/memory/storage, update arrow |
| `Panel.swift` | Panel model, rows, `Fuzzy` search, keyboard handling, actions (non-activating key panel) |
| `PanelView.swift` | The SwiftUI views of the panel |
| `Updater.swift` | Update check (stable tag or edge `origin/main`), running update and doctor in Ghostty |
| `Switcher*.swift` | The ⌘⇥ switcher: event tap, panel, window list across desktops |
| `Hotkeys.swift` | Carbon `RegisterEventHotKey` for a list of `KeyCombo`s |
| `Tiling.swift` / `Tiler.swift` | Pure dwindle/accordion tree; tiled desktops, `AXObserver` per app, drag to swap or resize |
| `WindowFrame.swift` | Work area (`visibleFrame`: menu bar and a visible Dock excluded), Moom gap math, setting frames |
| `Spaces.swift` | Model: `Display` → `Space` → `SpaceWindow`, read from the window server |
| `Windows.swift` | Focus a window, titles, press **Switch to Desktop N**, move a window by dragging |
| `MissionControl.swift` | Add a desktop by pressing Mission Control's Add Desktop button |
| `Stats.swift` | CPU, memory, storage numbers that match Activity Monitor and Finder |
| `Apps.swift` | App names, new Ghostty window |
| `Private.swift` | SkyLight, HIServices, and CoreDock declarations |
| `tests/main.swift` | Spaces model, frames, tiling tree, CLI, shortcuts, search, status item |

### Facts learned the hard way
Verified on macOS 27.2.x. Do not "fix" them away.

- **Reading Spaces needs no permission.** `CGSCopyManagedDisplaySpaces` lists Spaces per display; `CGSCopyWindowsWithOptionsAndTags` with option `0x2` lists the visible windows of one Space and drops phantom windows. A full read takes about 20 ms.
- **A Space's UUID is stable** across restarts and across reordering in Mission Control; its id and number are not. Anything stored per desktop is keyed by UUID: tiling (`~/.config/makaron/tiling`) and names (`~/.config/makaron/desktop-names`, `UUID<TAB>name`, `DesktopNames` in `Spaces.swift`).
- **Fronting a process does not switch to a window on another Space**, and AX gives no element for it. `Controller.focus` presses **Switch to Desktop N** and focuses on `activeSpaceDidChangeNotification`, with a 1 s fallback. The ⌘⇥ switcher finds other-Space elements through `_AXUIElementCreateWithRemoteToken` (AltTab's brute force) and raising one switches Space.
- **macOS creates the Switch to Desktop N shortcut of a new desktop turned off, or not at all.** `Windows.turnOnDesktopShortcuts` adds the missing ones as Ctrl+N and applies them with `CGSSetSymbolicHotKeyValue`/`Enabled`.
- **The autohidden menu bar is drawn by MenuBarAgent at window level 25** and covers any window below that level. A custom top bar under it was unclickable; that is why Makaron uses a menu bar item and a panel, not its own bar.
- **A non-activating panel takes the keyboard without activating Makaron** (`KeyPanel.canBecomeKey`), so the user's focused window stays focused and Move & Zoom from the panel acts on it. The panel reads keys with a local event monitor, not a text field.
- **Opening Makaron from Spotlight or Finder opens the panel.** A running app gets the reopen event (`applicationShouldHandleReopen`). A new launch gets "open application", which AppKit also sends itself at every launch, so `AppDelegate` skips it when `XPC_SERVICE_NAME` equals the LaunchAgent label (the start at login).
- **Activating Ghostty jumps to a desktop with a Ghostty window.** `Apps.newTerminal` posts ⌘N to Ghostty's pid in the background and activates it once the new window is on this desktop. Apple Events would need Automation.
- **The Dock posts a screen parameters change when it shows or hides,** so `Controller.relayout` re-tiles with the new `visibleFrame`.
- **Tiling assumes "Displays have separate Spaces"**; `macos_settings.sh` sets `spans-displays` false and the doctor warns otherwise.
- **The permission is tied to the signature.** `app/signing-cert.sh` creates "makaron local signing" so updates keep the grant; an ad-hoc build loses it. A stale entry looks granted but is not: `tccutil reset Accessibility io.github.grzegorzbartman.makaron`. `makaron-app.sh` resets it when the designated requirement changes.
- **`CGRect(x: 1 / 2, ...)` is integer division.** Write Move & Zoom fractions through `unit(_:_:_:_:)` in `Config.swift`.
- **AeroSpace registers its own login item** while its config says `start-at-login = true` and drops it on a config load that says false; `stop_legacy_ui` leaves a stub `~/.aerospace.toml` with false.

### How to verify a change
```bash
SWIFT_FLAGS=-warnings-as-errors app/build.sh
app/test.sh
app/check-permissions.sh
app/build/Makaron.app/Contents/MacOS/Makaron list
app/build/Makaron.app/Contents/MacOS/Makaron keys
```
A live run from `app/build` is safe: stop the installed copy first (`makaron-ui-stop`), and `pkill -f app/build/Makaron.app` afterwards (SIGTERM gives ⌘⇥ back). You cannot see the screen or press keys: check windows with `CGWindowListCopyWindowInfo`, the status item through `AXExtrasMenuBar`, and ask the human for the rest.

---

## User Commands (`bin/`)
All commands are in `bin/` and added to `$PATH` during install.

- `makaron` - Command line for the running app (`desktop`, `move-to-desktop`, `frame`, `tile`, `terminal`, `name-desktop`, `panel`, `shortcuts`, `list`, `keys`, `restore`). Commands go to the app as a distributed notification, so they work without Accessibility in the shell.
- `makaron-ui-full` / `makaron-ui-stop` - Start Makaron.app (LaunchAgent `io.github.grzegorzbartman.makaron`, enabled) or stop it (disabled, so it stays off at login). Mode persisted in `~/.local/state/makaron/ui-mode`.
- `makaron-ui-helpers` - Shared library: UI mode state, start/stop of the app, `stop_legacy_ui`, menu bar and Dock helpers.
- `makaron-update` - Resets the installed repo to the latest release tag (`stable`, default) or `origin/main` (`edge`), runs migrations, rebuilds Makaron.app when `app/` changed (tree hash in `~/.local/state/makaron/app-build`), restarts it in full mode. `--stable`/`--edge` persist `MAKARON_CHANNEL`.
- `makaron-version`, `makaron-reinstall`, `makaron-macos-config-reload`, `makaron-migrate`.
- `makaron-doctor` - Repo, version, helpers, makaron.conf, Makaron.app installed and running, Accessibility hint from the log, AeroSpace/SketchyBar off, separate Spaces. `--fix` builds and starts the app and stops the legacy UI; `--json`.
- `makaron-uninstall` - Stops the app, gives ⌘⇥ back, restores defaults from `~/.local/state/makaron/defaults-snapshot/`, removes the app, LaunchAgent, symlinks, PATH, repo. Flags: `-y`, `--keep-packages`, `--dry-run`.

### macOS Settings Per Mode
- **Full**: Three Finger Drag off (three finger swipes switch desktops), menu bar visible on the desktop. The Dock stays as the user set it; the panel toggles it.
- **Stop**: Three Finger Drag on, menu bar visible on the desktop.
- Restart Dock only via `_restart_dock`, never bare `killall Dock`: launchd may not respawn a Dock that exits 0.

---

## Install Flow

```text
curl -sL install.sh | bash
       |
   install.sh         # Git clone/pull, then runs main.sh FROM FILE (not pipe)
       |
   install/main.sh    # Sources all.sh, sets up PATH in .zshrc/.bashrc, chmod +x bin/
       |
   install/all.sh     # mandatory.sh -> macos_settings.sh -> migrations.sh
       |
       |-- install/mandatory.sh      # helpers, makaron-conf, brew, gum, jq,
       |                             # desktop/makaron-app.sh (helpers, certificate, build, ~/Applications, LaunchAgent),
       |                             # terminal/ghostty.sh
```

**Key detail**: `install.sh` runs `bash "$MAKARON_PATH/install/main.sh"` from file, not piped stdin - this allows interactive `read` prompts and gum UI in install scripts. A fresh install marks every migration done (`install/migrations.sh`), so whatever a migration sets up must also happen in the install scripts.

Makaron installs only what it needs: Homebrew, gum, jq, Ghostty, and Makaron.app. It installs no optional packages, fonts, or `brew autoupdate`. Older installs keep what they have; `makaron-uninstall` still removes the packages listed in a legacy `~/.config/makaron/packages.conf`.

## Ghostty Configuration

Makaron installs Ghostty but does not manage `~/.config/ghostty`.

## Directory Structure

```text
makaron/
├── app/                    # Makaron.app: src/, tests/, Info.plist, Resources/, build/test/signing/permission scripts
├── bin/                    # User commands (added to PATH)
├── install/                # Installation scripts (desktop/makaron-app.sh, terminal/ghostty.sh)
├── migrations/             # Timestamped migration scripts
├── src/                    # Swift helpers compiled to bin/
├── templates/              # makaron.conf.default
├── tests/                  # tests/run.sh + test_*.sh (throwaway HOME per file)
└── install.sh              # Bootstrap (clone + call main.sh)
```

User system: `~/.local/share/makaron/` (repo), `~/Applications/Makaron.app`, `~/Library/LaunchAgents/io.github.grzegorzbartman.makaron.plist`, `~/Library/Logs/Makaron.log`, `~/.config/makaron/` (`makaron.conf`, `tiling`), `~/.local/state/makaron/` (`ui-mode`, `app-build`, `migrations/`, `defaults-snapshot/`).

- **Dev repo**: your clone, where you edit code. **Installed repo**: `~/.local/share/makaron/`. Never test by editing the installed repo and then running `makaron-update`.

## User Configuration

`templates/makaron.conf.default` is copied to `~/.config/makaron/makaron.conf` on install; `install/makaron-conf.sh` regenerates it on update (template structure, user values win, unknown variables kept in "User-defined settings"). Most settings live in the panel (UserDefaults of the app). Read a conf value in Swift with `Config.setting("KEY")`, in bash by sourcing the file, always with a fallback.

```bash
STORAGE_ALERT_THRESHOLD=90
CPU_ALERT_THRESHOLD=80
MEMORY_ALERT_THRESHOLD=80
MAKARON_CHANNEL=stable                  # stable | edge
```

## Migration System

### Overview
Database-style migrations provide safe, incremental config updates.

### State Tracking
- **Completed**: Empty file in `~/.local/state/makaron/migrations/`
- **Skipped**: Empty file in `~/.local/state/makaron/migrations/skipped/`
- **Pending**: No file in either location

### When to Create Migrations
- Bug fixes for existing installations
- Moving/renaming config files
- Breaking changes needing gradual rollout
- Adding new software to install scripts (existing users won't get it via update)

### When NOT to Create
- New features not affecting existing installs
- Changes only in `install.sh`
- Documentation updates

### Commands
```bash
makaron-migrate           # Run pending migrations
```

### Migration Template
```bash
#!/bin/bash
# Migration: [Title]
# [Description]

set -e
error_exit() { echo -e "\033[31mERROR: Migration failed!\033[0m" >&2; exit 1; }
trap error_exit ERR

echo "Running migration: [Title]"
MAKARON_PATH="${MAKARON_PATH:-$HOME/.local/share/makaron}"

# Check if already applied (idempotent)
if [ condition ]; then
    echo "Already applied, skipping"
    exit 0
fi

# Migration logic here

echo "Migration completed successfully"
```

### Key Patterns
```bash
# Use helpers for installing software (preferred)
if [ -f "$MAKARON_PATH/install/helpers.sh" ]; then
    source "$MAKARON_PATH/install/helpers.sh"
    install_formula "package" "Display Name" "command"
fi

# Source install script with check
if [ -f "$MAKARON_PATH/install/path/script.sh" ]; then
    source "$MAKARON_PATH/install/path/script.sh"
fi

# Graceful service restart
killall ServiceName 2>/dev/null || true
```

### Testing Migrations
1. Syntax: `bash -n migrations/TIMESTAMP.sh`
2. Run manually, verify idempotency (run twice)
3. Test with missing dependencies

## Troubleshooting

- `makaron-doctor` / `makaron-doctor --fix` / `--json`.
- Clicks and keys do nothing: stale Accessibility entry, `tccutil reset Accessibility io.github.grzegorzbartman.makaron`, then `makaron-ui-full`.
- System ⌘⇥ dead after a crash: `makaron restore`.
- Migration not running: `ls ~/.local/state/makaron/migrations/`, remove its state file, `makaron-migrate`.
- `makaron-update` fails on git state: re-run `curl -sL https://raw.githubusercontent.com/grzegorzbartman/makaron/main/install.sh | bash`.
