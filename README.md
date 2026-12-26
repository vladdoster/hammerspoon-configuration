<!-- vim: set expandtab filetype=markdown shiftwidth=2 softtabstop=2 tabstop=2 textwidth=120: -->

# hammerspoon configuration

![GitHub release (latest SemVer)](https://img.shields.io/github/v/release/vladdoster/hammerspoon-configuration)
[![Release](https://github.com/vladdoster/hammerspoon-configuration/actions/workflows/release.yml/badge.svg?branch=main)](https://github.com/vladdoster/hammerspoon-configuration/actions/workflows/release.yml)

My `~/.hammerspoon`. Nine hand-written Spoons, wired together in `init.lua` by a vendored copy of
[SpoonInstall](https://www.hammerspoon.org/Spoons/SpoonInstall.html).

Three of them use [yabai](https://github.com/asmvik/yabai), when it is installed, to move windows between Mission
Control Spaces. Hammerspoon's own `hs.spaces.moveWindowToSpace()` reports success but has moved nothing since macOS 15.
See [what each Spoon loses without yabai](#yabai-for-moving-windows-between-spaces).

## Features

| Spoon              | What it does                                                                                          |
| ------------------ | ----------------------------------------------------------------------------------------------------- |
| `BatteryMonitor`   | Menubar battery readout, plus spoken and on-screen alerts on charge and time left                     |
| `ClipboardHistory` | Searchable history of copied text, images and files that survives a restart; copies or types an entry |
| `DeminimizeWindow` | Restores a minimized window, onto the Space you are on when yabai is installed                        |
| `FocusBorder`      | Red border around the focused window, hidden while that window is fullscreen                          |
| `PictureInPicture` | Toggles the front Safari or Chrome tab's video into and out of Picture in Picture                     |
| `PinnedWindows`    | Menubar item for pinning windows: kept on top, locked size and position                               |
| `SummonWindow`     | Pulls a window from another Space onto the current one; without yabai, this fails on macOS 27.4       |
| `VolumeControl`    | Steps the default output device's volume, with an on-screen readout                                   |
| `Yabai`            | Keyboard menu for creating, deleting and switching Spaces, and for moving windows                     |

Six put an item in the menubar by default. `DeminimizeWindow` has one that is off by default. `FocusBorder` and
`VolumeControl` have none.

## Hotkeys

| Keys                 | Action                             |
| -------------------- | ---------------------------------- |
| hyper + `R`          | Reload the config                  |
| hyper + `C`          | Show clipboard history             |
| hyper + `V`          | Type a clipboard entry             |
| hyper + `M`          | Restore a minimized window         |
| hyper + `Y`          | Enter the Space and window modal   |
| hyper + `Up`/`Down`  | Raise / lower output volume        |
| hyper + `P`          | Toggle Picture in Picture          |
| `cmd+alt+shift`+`P`  | Toggle pin on the focused window   |
| `cmd+alt+shift`+`S`  | Summon a window from another Space |
| `ctrl+alt+shift`+`H` | Toggle the Hammerspoon Console     |

Hyper is `cmd+alt+ctrl`. `PinnedWindows` and `SummonWindow` use `cmd+alt+shift` instead, to stay clear of the hyper
chords.

Hyper + `C` and hyper + `V` open the same chooser. `C` lists every entry, which can be text, an image or files copied in
Finder, and puts the pick on the clipboard for a manual paste. `V` lists text entries only, types the pick into the
front app as keystrokes and leaves the clipboard alone. `V` does not type into password fields, because macOS blocks it
there. Typing a large entry is slow, so use `C` for those.

### The Yabai modal

Press hyper + `Y`, then a key for the verb, then a key for each thing it applies to. `f3` focuses Desktop 3, and `ma3`
moves window `a` onto Desktop 3. A panel lists the available keys after a fifth of a second, so it stays hidden while
you type from memory.

| Key | Verb                   | Then                 |
| --- | ---------------------- | -------------------- |
| `f` | Focus Space            | Space                |
| `c` | Create Space           | display              |
| `d` | Delete Space           | Space                |
| `r` | Reorder Space          | Space, then position |
| `s` | Send Space to Display  | Space, then display  |
| `w` | Focus Window           | window               |
| `m` | Move Window to Space   | window, then Space   |
| `p` | Send Window to Display | window, then display |

`d` deletes the Space you pick without asking, even when it holds windows, because `init.lua` sets
`confirmWhenWindows = false`. The windows move to another Space. Remove that setting to be asked first.

Press 1 to 9 to pick a Space, display or position by its number. Spaces use the desktop numbers from Mission Control.
Everything else gets a letter, starting with the home row: windows, fullscreen Spaces, and numbers from 10 up. A row
that you cannot pick, such as the Space a window is already on, is dimmed and has no key. The two send-to-display verbs
appear only when you have more than one display.

`esc` and `delete` go back one level, and close the modal from the first one. `/` continues the operation in a
searchable list, which suits long window titles. The modal closes by itself after five seconds without a key. While the
modal is open, it catches every letter and digit. The panel names any key that does nothing.

Every binding is assigned in `init.lua`, so change a key there. The hyper modifiers come from `M.hyper` in
`ext/keybind.lua`, so editing that table moves every hyper chord at once. The `cmd+alt+shift` chords and the Console
toggle spell their modifiers out in `init.lua`.

The Spoons expose more actions than are bound here. `BatteryMonitor.toggleAudio`, `ClipboardHistory.togglePause` and
`clear`, `DeminimizeWindow.show`, `FocusBorder.toggle`, `PinnedWindows.unpinAll`, and `Yabai.show` and `hide` have no
key by default. To use one, add it to the relevant `hotkeys` table in `init.lua`.

## Requirements

- [Hammerspoon](https://www.hammerspoon.org/). This configuration was last tested with Hammerspoon 1.1.1 on macOS 27.4.
- The Accessibility permission, which Hammerspoon asks for on first launch. The window Spoons cannot work without it.
  You can turn it on later under **System Settings > Privacy & Security > Accessibility**.

yabai, the browser settings and SF Pro are optional. [Optional setup](#optional-setup) says what each one adds.

## Install

Hammerspoon creates `~/.hammerspoon` on its first launch, and `git clone` refuses a directory that is not empty. These
steps clone elsewhere and swap the result in, which keeps your existing configuration as `~/.hammerspoon.bak`.

1. Open Hammerspoon once and grant the Accessibility permission.

1. Clone the repository and swap it in:

   ```shell
   git clone https://github.com/vladdoster/hammerspoon-configuration /tmp/hammerspoon-configuration
   mv ~/.hammerspoon ~/.hammerspoon.bak
   mv /tmp/hammerspoon-configuration ~/.hammerspoon
   ```

1. Choose **Reload Config** from the Hammerspoon menubar icon. A "Config loaded" notification confirms that it worked,
   if notifications are allowed for Hammerspoon. If none appears, look for errors in the Hammerspoon Console.

From then on, hyper + `R` reloads the config.

To reload from a terminal with `hs -c "hs.reload()"`, first create the `hs` command: run `hs.ipc.cliInstall()` in the
Hammerspoon Console. It writes to `/usr/local` unless you pass another path.

## Optional setup

### Browser setup, for Picture in Picture

**Safari** needs two settings and one permission:

1. Turn on `Settings > Advanced > Show features for web developers`.
1. Turn on `Settings > Developer > Allow JavaScript from Apple Events`. Older versions of Safari have it in the Develop
   menu.
1. Press hyper + `P` with a video open, and allow Hammerspoon to control Safari when macOS asks. Hammerspoon stops
   responding until you answer.

**Chrome** needs an extension, but neither the Apple Events setting nor the permission:

1. Install
   [Picture-in-Picture Extension (by Google)](https://chromewebstore.google.com/detail/picture-in-picture-extens/hkgfoiooedgoejojocmhlaklaeopbecg).
1. Open `chrome://extensions/shortcuts` and check that its key matches `PictureInPicture.chromeShortcut`. Both default
   to `⌥P`.

The browsers differ because the standard Picture in Picture calls need a recent click or key press on the page. Safari
has an older call, `webkitSetPresentationMode`, that works without one. Chrome does not, but it accepts the shortcut of
an extension.

Limitations:

- Nothing outside Chrome can tell whether the extension is installed. If it is missing, the page receives a plain `⌥P`,
  which can type `π` into a focused text field. The menubar menu names the shortcut it forwards, which is the only clue
  available.
- Chrome's Picture in Picture is a real Chrome window, unlike Safari's, which macOS hosts out of process in `PIPAgent`.
  It does not take focus when it opens, so the hotkey can still close it. If you click the PiP window itself, the
  shortcut has no tab to act on. Click the page again, or use the control in the PiP window.
- A video inside a cross-origin `iframe` is unreachable in Safari. The Chrome extension has its own rules.

### yabai, for moving windows between Spaces

`SummonWindow`, `DeminimizeWindow` and `Yabai` run [yabai](https://github.com/asmvik/yabai) commands when it is
installed. Without it, each one loses something different:

| Spoon              | Without yabai                                                                                                                              |
| ------------------ | ------------------------------------------------------------------------------------------------------------------------------------------ |
| `SummonWindow`     | Tries to drag the window across with the mouse pointer. On macOS 27.4 the window stays behind, so summoning fails                          |
| `DeminimizeWindow` | Cannot place the window on your current Space. It reappears where it was minimized                                                         |
| `Yabai`            | Loses Reorder Space, Send Space to Display and, since macOS 15, Move Window to Space. The rest goes through Mission Control or `hs.window` |

yabai 7.1.25 and newer move a window between Spaces with System Integrity Protection left on, according to
[its changelog](https://github.com/asmvik/yabai/blob/master/CHANGELOG.md). The changelog lists fixes for macOS 27 after
7.1.25, and this configuration has not been tested with yabai on macOS 27.4.

#### Scripting addition

yabai needs its scripting addition to create, delete or reorder a Space, or to send one to another display. Versions
before 7.1.25 also need it to move windows on macOS 15 or newer. Setting it up weakens macOS security. If you skip it
and use yabai 7.1.25 or newer, you lose only Reorder Space and Send Space to Display. The `Yabai` Spoon can still create
and delete Spaces through Mission Control.

1. Restart into Recovery, open Terminal, and partially disable System Integrity Protection. This command is for Apple
   Silicon on macOS 13 or newer.
   [yabai's own page](https://github.com/asmvik/yabai/wiki/Disabling-System-Integrity-Protection) has the one for Intel.

   ```shell
   # Requires Filesystem Protections, Debugging Restrictions and NVRAM Protection to be disabled
   # (printed warning can be safely ignored)
   csrutil enable --without fs --without debug --without nvram
   ```

1. Restart normally and run `sudo yabai --load-sa`. On Apple Silicon it can stop with
   `yabai: missing required nvram boot-arg '-arm64e_preview_abi'`. If it does, set the boot argument, restart, and run
   `sudo yabai --load-sa` again:

   ```shell
   sudo nvram boot-args=-arm64e_preview_abi
   ```

### SF Pro, for the menubar icons

Four of the menubar glyphs, and the bolt in the battery icon, are SF Symbols, drawn as private-use codepoints. They come
from [SF Pro](https://developer.apple.com/fonts/), which is a separate Apple download rather than part of macOS. Without
it:

- `ClipboardHistory`, `PictureInPicture` and `SummonWindow` show a missing-glyph box. Set `menubarTitle` (and, for
  `ClipboardHistory`, `menubarTitlePaused`) to any character you like instead.
- `PinnedWindows` shows one too, but its glyphs are set inside the Spoon, so changing them means editing its code.
- `BatteryMonitor` is unaffected until you charge: its icon is a drawn battery, and only the bolt laid inside it while
  charging is an SF Symbol.

## Layout

| Path       | Purpose                                                                 |
| ---------- | ----------------------------------------------------------------------- |
| `init.lua` | The entire wiring: global settings, then one `use` call per Spoon       |
| `Spoons/`  | Nine first-party Spoons as source, plus a vendored `SpoonInstall.spoon` |
| `ext/`     | Two live modules and four dormant ones, see below                       |
| `Makefile` | Formatting, docs generation and a destructive `clean`                   |

Each Spoon carries a generated `docs.json`, registered with `hs.doc` at load. Together they document about 110 settings.
Use them as the reference for [Customising](#customising).

`Spoons/SpoonInstall.spoon` is third-party, vendored from upstream. Leave it and its `docs.json` as shipped.

| File in `ext/`    | Purpose                                                        | Loaded |
| ----------------- | -------------------------------------------------------------- | ------ |
| `keybind.lua`     | The hyper modifiers and a bind helper                          | yes    |
| `console.lua`     | Console colours, font, log format and toggle key               | yes    |
| `dockTime.lua`    | A clock on the Dock tile                                       | no     |
| `infoDisplay.lua` | Dots that show your Spaces                                     | no     |
| `sysStats.lua`    | A floating CPU, RAM and battery display                        | no     |
| `spoons.lua`      | A loader that installs third-party Spoons through SpoonInstall | no     |

The Console uses [Server Mono](https://servermono.com) when it is installed, and keeps its stock font otherwise.
Requiring `dockTime`, `infoDisplay` or `spoons` starts them at once. `sysStats` waits until you call `show()`.

## Customising

Spoon variables are set through the `config` table in `init.lua`, before `start()` runs:

```lua
use("FocusBorder", {
  config = { borderColor = { red = 0, green = 1, blue = 0, alpha = 0.9 }, borderWidth = 4 },
})
```

The same table takes `disable = true` to switch a Spoon off without deleting its line, and `loglevel = "debug"` to raise
one Spoon's verbosity. Errors and log output appear in the Hammerspoon Console, and most Spoons also show an on-screen
alert when an action fails. There is no test suite and nothing runs on push.

## Adding a Spoon

Three places encode the first-party Spoon list, and they must agree:

1. `KEEP_SPOONS` in the `Makefile`. Without it, `make clean` deletes your Spoon.
1. A `!Spoons/<Name>.spoon` line in `.gitignore`. Without it, git ignores your Spoon.
1. A `use("<Name>", ...)` call in `init.lua`. Without it, your Spoon does not load.

Then run `make docs` to generate its `docs.json`.

## Gotchas

- **Reload drops your pins.** Pins live only in memory, so a reload clears them. If the Spoon switched on an app's own
  "always on top" option, that stays on. For a new Spoon that must save or undo something at quit, add it to
  `hs.shutdownCallback` in `init.lua`.
- **"Always on top" is emulated.** A pinned window stays above *other* apps only if its own app has an "always on top"
  menu item. The Spoon looks for the exact titles in `floatHints`. Otherwise it can only raise the window above others
  of the same app, because macOS gives no public API to set another app's window level. It does this on every focus
  change and once a second, but not while another window of that app has the keyboard. `diagnose()` reports what works.
- **`FocusBorder` has no off switch by default.** It has no menubar item, and its `toggle` action has no key. Stop it
  with `hs -c 'spoon.FocusBorder:stop()'` or bind `toggle` in `init.lua`.
- **The two `ignoreAlways` lines in `init.lua` must stay above the `use` calls.** They are read while `hs.window.filter`
  registers running applications, which happens the first time a Spoon activates a filter.
- **Hotkeys are global and always on.** There is no per-app setting, so each chord overrides the focused app's own
  shortcut for as long as Hammerspoon runs. The single keys of the Yabai modal are bound only while the modal is up.
- **`init.lua` sets `hs.window.animationDuration = 0.1` globally**, which is half Hammerspoon's default and applies to
  every window move any Spoon makes.
- **`make format` rewrites this README.** It runs `mdformat --wrap 120` over every Markdown file except `CHANGELOG.md`,
  and it runs stylua over the Lua.

## Makefile targets

Run from the repository root; the Makefile uses zsh and relative paths.

| TARGET     | DESCRIPTION                                                        |
| ---------- | ------------------------------------------------------------------ |
| clean      | Delete every `Spoons/*.spoon` not in `KEEP_SPOONS`. Destructive    |
| docs       | Regenerate first-party `docs.json`. Needs the `hs` CLI and python3 |
| format     | Run `format-lua` and `format-md`                                   |
| format-lua | Format all Lua in place via stylua                                 |
| format-md  | Format every `.md` except `CHANGELOG.md` via mdformat. Needs `uvx` |
| help       | Display all Makefile targets                                       |

`VERSION` and `CHANGELOG.md` are written by the release workflow, which is `workflow_dispatch` only. The release badge
above therefore reports the last manually dispatched release, not the health of `main`.

## License

[MIT](LICENSE).
