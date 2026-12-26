<!-- vim: set expandtab filetype=markdown shiftwidth=2 softtabstop=2 tabstop=2 textwidth=120: -->

# hammerspoon configuration

![GitHub release (latest SemVer)](https://img.shields.io/github/v/release/vladdoster/hammerspoon-configuration)
[![Release](https://github.com/vladdoster/hammerspoon-configuration/actions/workflows/release.yml/badge.svg?branch=main)](https://github.com/vladdoster/hammerspoon-configuration/actions/workflows/release.yml)

My `~/.hammerspoon`. Nine hand-written Spoons, wired together in `init.lua` by a vendored copy of
[SpoonInstall](https://www.hammerspoon.org/Spoons/SpoonInstall.html).

Three of them lean on [yabai](https://github.com/koekeishiya/yabai) for anything that crosses a Mission Control Space,
because `hs.spaces.moveWindowToSpace()` has been a silent no-op since macOS 15. See [Requirements](#requirements).

## Features

| Spoon              | What it does                                                                                          |
| ------------------ | ----------------------------------------------------------------------------------------------------- |
| `BatteryMonitor`   | Menubar battery readout, plus spoken and on-screen alerts on charge and time left                     |
| `ClipboardHistory` | Searchable history of copied text, images and files that survives a restart; copies or types an entry |
| `DeminimizeWindow` | Restores a minimized window, onto the Space you are on when yabai is installed                        |
| `FocusBorder`      | Red border around the focused window, hidden while that window is fullscreen                          |
| `PictureInPicture` | Toggles the front Safari or Chrome tab's video into and out of Picture in Picture                     |
| `PinnedWindows`    | Menubar item for pinning windows: kept on top, locked size and position                               |
| `SummonWindow`     | Pulls a window from another Mission Control Space onto the current one                                |
| `VolumeControl`    | Steps the default output device's volume, with an on-screen readout                                   |
| `Yabai`            | Modal verb-then-noun grammar for Spaces and windows, with a which-key panel                           |

Six put an item in the menubar as shipped. `DeminimizeWindow` has one but leaves it off by default; `FocusBorder` and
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

Hyper is `cmd+alt+ctrl`. `PinnedWindows` and `SummonWindow` deliberately use `cmd+alt+shift` instead, to stay clear of
the hyper chords.

Hyper + `C` and hyper + `V` open the same chooser. `C` lists every entry, which can be text, an image or files copied in
Finder, and puts the pick on the clipboard for a manual paste. `V` lists text entries only, types the pick into the
front app as keystrokes and leaves the clipboard alone. Typing is refused while a password field has focus, because
secure input drops synthetic keys, and it is slow on a large entry, so copy those instead.

### The Yabai modal

hyper + `Y` is a leader rather than a command. It enters an `hs.hotkey.modal` where one key names the verb and one
further key names each operand that verb takes, so `f3` focuses Desktop 3 and `ma3` moves window `a` onto Space 3. A
panel lists what the next key can be, drawn after a fifth of a second so a sequence typed from memory never puts
anything on screen.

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

Spaces, displays and positions 1 to 9 answer to their number, which for a Space is the desktop number Mission Control
shows. From 10 up they get a letter, and so do fullscreen Spaces and windows, from the home row out. Anything that
cannot be picked, such as the Space a window is already on, is listed dimmed and keyless. The two send-to-display verbs
are omitted outright on a single-screen machine.

`esc` and `delete` pop one level and leave from the top, `/` hands the half-finished operation to the chooser (where a
long window title is easier to type than to hunt for), and five seconds of doing nothing leaves by itself. Every letter
and digit belongs to the modal while it is up, so a stray keystroke is swallowed and named in the panel rather than
reaching the window underneath.

Every binding is assigned in `init.lua`, so change a key there. The hyper modifiers come from `M.hyper` in
`ext/keybind.lua`, so editing that table moves every hyper chord at once. The `cmd+alt+shift` chords and the Console
toggle spell their modifiers out in `init.lua`.

The Spoons expose more actions than are bound here. `BatteryMonitor.toggleAudio`, `ClipboardHistory.togglePause` and
`clear`, `DeminimizeWindow.show`, `FocusBorder.toggle`, `PinnedWindows.unpinAll`, and `Yabai.show` and `hide` all ship
unbound; add them to the relevant `hotkeys` table in `init.lua` to reach them.

## Requirements

[Hammerspoon](https://www.hammerspoon.org/), running. Developed against Hammerspoon 1.1.1 on macOS 26.6.1. The window
Spoons need the Accessibility permission Hammerspoon prompts for on first launch.

### Browser setup, for Picture in Picture

`PictureInPicture` reaches the two browsers by completely different routes, because only one of them can be reached at
all. Both `requestPictureInPicture()` and `documentPictureInPicture.requestWindow()` refuse without a recent user
gesture, and JavaScript injected through an Apple Event has none.

**Safari** is the easy one. WebKit's `webkitSetPresentationMode` predates that rule, so one Apple Event does the whole
job. It needs `Settings > Developer > Allow JavaScript from Apple Events` turned on. The Developer pane appears after
you turn on `Settings > Advanced > Show features for web developers`, and older versions of Safari have the setting in
the Develop menu instead. macOS also asks once for permission to let Hammerspoon control Safari. That prompt is modal
and Apple Events are synchronous, so the very first toggle appears to hang Hammerspoon until you answer it; everything
after is instant.

**Chrome** cannot be driven from outside at all, so the Spoon does not try. Instead it forwards Chrome's own shortcut,
because invoking an extension action is a user gesture as far as the page is concerned. Install
[Picture-in-Picture Extension (by Google)](https://chromewebstore.google.com/detail/picture-in-picture-extens/hkgfoiooedgoejojocmhlaklaeopbecg)
and make sure the key at `chrome://extensions/shortcuts` matches `PictureInPicture.chromeShortcut`, which defaults to
the extension's own suggested `⌥P`. Chrome needs neither the Apple Events setting nor an Automation permission.

Consequences worth knowing:

- Nothing outside Chrome can tell whether the extension is installed. If it is missing, the page receives a plain `⌥P`,
  which can type `π` into a focused text field. The menubar menu names the shortcut it forwards, which is the only clue
  available.
- Chrome's Picture in Picture is a real Chrome window, unlike Safari's, which macOS hosts out of process in `PIPAgent`.
  It does not take focus when it opens, so the hotkey still toggles back out; but if you click the PiP window itself,
  the shortcut has no tab to act on and cannot close it. Click the page again, or use the PiP window's own control.
- A video inside a cross-origin `iframe` is unreachable in Safari. The Chrome extension has its own rules.

### yabai, for anything crossing a Space

`SummonWindow`, `DeminimizeWindow` and `Yabai` shell out to [yabai](https://github.com/koekeishiya/yabai) when it is
present. It is optional and its absence is never reported as an error, but the three degrade differently:

| Spoon              | Without yabai                                                                                                                              |
| ------------------ | ------------------------------------------------------------------------------------------------------------------------------------------ |
| `SummonWindow`     | Falls back to a slower rung that borrows the mouse pointer                                                                                 |
| `DeminimizeWindow` | Cannot place the window on your current Space; it reappears where it was minimized                                                         |
| `Yabai`            | Loses Reorder Space, Send Space to Display and, since macOS 15, Move Window to Space; the rest goes through Mission Control or `hs.window` |

yabai 7.1.25 and newer move a window between Spaces with System Integrity Protection left on. Creating, deleting and
reordering a Space, sending one to another display, and moving windows with an older yabai on macOS 15 or newer need its
scripting addition. That addition needs System Integrity Protection partially disabled:

```shell
# Apple Silicon, macOS 13 or newer
# Requires Filesystem Protections, Debugging Restrictions and NVRAM Protection to be disabled
# (printed warning can be safely ignored)
csrutil enable --without fs --without debug --without nvram
```

[yabai's own page](https://github.com/koekeishiya/yabai/wiki/Disabling-System-Integrity-Protection) has the command for
Intel. On Apple Silicon, `yabai --load-sa` also wants a boot argument. If you see
`yabai: missing required nvram boot-arg '-arm64e_preview_abi'`:

```shell
sudo nvram boot-args=-arm64e_preview_abi
```

`csrutil` runs in Recovery. The boot argument is set in a normal Terminal after that restart and needs one more restart.
Both weaken macOS security guarantees. Without them, the `Yabai` Spoon creates and deletes Spaces through Mission
Control and loses Reorder Space and Send Space to Display.

### SF Pro, for the menubar icons

Four of the menubar glyphs, and the bolt in the battery icon, are SF Symbols, drawn as private-use codepoints. They come
from [SF Pro](https://developer.apple.com/fonts/), which is a separate Apple download rather than part of macOS. Without
it:

- `ClipboardHistory`, `PictureInPicture` and `SummonWindow` show a missing-glyph box. Set `menubarTitle` (and, for
  `ClipboardHistory`, `menubarTitlePaused`) to any character you like instead.
- `PinnedWindows` shows one too, but its glyphs are file-local constants, so changing them means editing the Spoon.
- `BatteryMonitor` is unaffected until you charge: its icon is a drawn battery, and only the bolt laid inside it while
  charging is an SF Symbol.

## Install

Hammerspoon's first launch creates `~/.hammerspoon/Spoons/`, so cloning straight into `~/.hammerspoon` fails on a
non-empty directory. Clone elsewhere and swap it in:

```shell
git clone https://github.com/vladdoster/hammerspoon-configuration /tmp/hammerspoon-configuration
mv ~/.hammerspoon ~/.hammerspoon.bak
mv /tmp/hammerspoon-configuration ~/.hammerspoon
```

Load it from the Hammerspoon menubar icon, via `Reload Config`. Hyper + `R` does not work yet, because `init.lua` is
what binds it; it works on every reload after this one. A "Config loaded" notification on each reload is the only
success signal, so allow notifications for Hammerspoon.

`hs -c "hs.reload()"` needs one more step. The `require("hs.ipc")` at the top of `init.lua` loads the module the CLI
talks to, but the `hs` binary itself is a symlink into the app bundle. Create it with `hs.ipc.cliInstall()` from the
Hammerspoon console, which writes to `/usr/local` unless you pass a path, or symlink it somewhere on your `PATH`
yourself.

## Layout

| Path       | Purpose                                                                 |
| ---------- | ----------------------------------------------------------------------- |
| `init.lua` | The entire wiring: global settings, then one `use` call per Spoon       |
| `Spoons/`  | Nine first-party Spoons as source, plus a vendored `SpoonInstall.spoon` |
| `ext/`     | Two live modules and four dormant ones, see below                       |
| `Makefile` | Formatting, docs generation and a destructive `clean`                   |

Each Spoon carries a generated `docs.json`, registered with `hs.doc` at load. Between them the nine document about 110
configurable variables, which is the real reference for anything below.

`Spoons/SpoonInstall.spoon` is third-party, vendored from upstream. Leave it and its `docs.json` as shipped.

`ext/keybind.lua` (the hyper modifiers and a bind helper) and `ext/console.lua` (Console colors, font, log format and
toggle chord) are loaded. The Console uses [Server Mono](https://servermono.com) when it is installed and keeps its
stock font otherwise. `dockTime.lua` (a Dock-tile clock), `infoDisplay.lua` (Space indicator dots) and `sysStats.lua` (a
floating CPU/RAM/battery HUD) are kept but unwired, as is `spoons.lua`, an alternative loader that pulls third-party
Spoons through SpoonInstall. Requiring `dockTime`, `infoDisplay` or `spoons` starts them immediately as a side effect of
the `require`; only `sysStats` waits to be told.

## Customising

Spoon variables are set through the `config` table in `init.lua`, before `start()` runs:

```lua
use("FocusBorder", {
  config = { borderColor = { red = 0, green = 1, blue = 0, alpha = 0.9 }, borderWidth = 4 },
})
```

The same table takes `disable = true` to switch a Spoon off without deleting its line, and `loglevel = "debug"` to raise
one Spoon's verbosity. Errors and log output land in the Hammerspoon console, and most Spoons also show an on-screen
alert when an action fails. There is no test suite and nothing runs on push.

## Adding a Spoon

Three places encode the first-party Spoon list, and they must agree:

1. `KEEP_SPOONS` in the `Makefile`
1. The matching `!Spoons/<Name>.spoon` negation in `.gitignore`
1. A `use("<Name>", ...)` call in `init.lua`

Miss the first and `make clean` deletes your Spoon, since it removes every `Spoons/*.spoon` not named there. Miss the
second and git ignores it. Then run `make docs` to generate its `docs.json`.

## Gotchas

- **Reload is not free.** `hs.shutdownCallback` in `init.lua` stops only the three Spoons that would leave something
  behind: `BatteryMonitor`, `ClipboardHistory` and `SummonWindow`. Every `PinnedWindows` pin is dropped, because pins
  live only in memory, and any app-native "always on top" toggle it switched on is left on. A new Spoon that must save
  or undo something at quit has to be added to that list.
- **"Always on top" is emulated.** macOS gives no public API to set another app's window level, so `PinnedWindows`
  re-raises the window on every focus change and once a second, except while another window of the same app has the
  keyboard. It cannot hold a window above a *different* application; its `diagnose()` says so outright. Real
  always-on-top only happens where the app exposes its own menu toggle, which the Spoon hunts for via `floatHints`.
- **`FocusBorder` has no off switch as shipped.** No menubar item, and its `toggle` action is unbound. Stop it with
  `hs -c 'spoon.FocusBorder:stop()'` or bind `toggle` in `init.lua`.
- **The two `ignoreAlways` lines in `init.lua` must stay above the `use` calls.** They are read while `hs.window.filter`
  registers running applications, which happens the first time a Spoon activates a filter.
- **Hotkeys are global and always on.** There is no per-app gating, so each chord shadows the focused application's own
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
