<!-- vim: set expandtab filetype=markdown shiftwidth=2 softtabstop=2 tabstop=2 textwidth=120: -->

# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A Hammerspoon configuration (`~/.hammerspoon`), published as `vladdoster/hammerspoon-configuration`. Everything is Lua
running inside Hammerspoon: there is no build step. The feedback loop is edit, `make check test`, reload the config
(hyper+R or `hs -c "hs.reload()"`), then check the Hammerspoon console. "Hyper" is cmd+alt+ctrl, defined in
`ext/keybind.lua`.

## Commands

- `make format` - runs `format-lua` (stylua over every `.lua`) then `format-md` (mdformat over every `.md` except
  `CHANGELOG.md`, via `uvx`, so it needs `uv` installed). The flags pinned in the `Makefile` are the only formatting
  authority; there is no stylua.toml, editorconfig or mdformat config. Read them there rather than trusting a copy.
- `make check` - `luac -p` and `stylua --check` over every `.lua`. Changes nothing.
- `make test` - runs every `tests/*_test.lua` in plain `lua`, without Hammerspoon. `tests/fake_hs.lua` stands in for
  `hs` and has a fake clock. A bug fix in a Spoon comes with a test that fails without it.
- `make doctor` - checks inside the live Hammerspoon that the macOS internals the Spoons rely on still work. Run it
  after a macOS or Hammerspoon update. It opens Mission Control for a moment.
- `make docs` - regenerate `docs.json` for first-party Spoons. Requires Hammerspoon running with the `hs` CLI available:
  `init.lua` loads `hs.ipc`, but the binary itself comes from a one-time `hs.ipc.cliInstall()`. Also needs python3,
  which sorts keys for stable diffs.
- `make clean` - destructive: deletes every `Spoons/*.spoon` directory not listed in `KEEP_SPOONS` (removes SpoonInstall
  downloads).
- `hs -c "<lua>"` - run Lua inside the live Hammerspoon instance. It waits until stdin closes, so add `</dev/null` in a
  script.
- `hs.reload()` tears down `hs.ipc`, so for several seconds afterwards `hs -c` returns empty output with exit 0 rather
  than an error, and `make docs` fails with `genJSON produced nothing`. Re-probe until `hs -c "return 'alive'"` answers
  before believing a failure.

`.github/workflows/check.yml` runs `make check` and `make test` on every pull request and on pushes to `main`. The
shared lint job covers Markdown and shell, and runs only in the release workflow. Releases are manual
`workflow_dispatch` runs of `.github/workflows/release.yml`, which calls reusable workflows from `vladdoster/.github`.
`VERSION` and `CHANGELOG.md` are updated by that release flow (`ci:` commits); never bump them in feature commits.

## Architecture

`init.lua` is the entire wiring: it loads the vendored `SpoonInstall.spoon`, registers each first-party Spoon through
its local `use(...)` wrapper around `spoon.SpoonInstall:andUse(...)` with its hotkeys, and binds hyper+R to
`hs.reload()`. It also hides the Dock icon, because macOS keeps the windows of an app with one out of fullscreen Spaces,
and sets `hs.shutdownCallback` to stop the Spoons that would leave something behind. Hotkey assignments live in
`init.lua`, not inside Spoons; Spoons only expose `bindHotkeys(mapping)` specs.

### Spoons/ (the real code)

The first-party Spoons (BatteryMonitor, ClipboardHistory, DeminimizeWindow, FocusBorder, PictureInPicture,
PinnedWindows, SummonWindow, VolumeControl, Yabai) plus `SpoonInstall.spoon`, which is vendored upstream: do not edit it
by hand, and leave its `docs.json` as shipped. Each first-party Spoon follows the standard Spoon shape: an `obj` table
with `name`/`version`/`author`/`license` metadata, `obj.logger`, documented config variables, and
`start()`/`stop()`/`bindHotkeys()`.

- Spoons are deliberately self-contained. Duplication between them is intentional; do not extract shared modules.
  `tests/yabai_run_test.lua` holds the three copies of `yabaiRun()` to the same behavior, so fix a bug in all of them.
- `make docs` skips SpoonInstall, but `format-lua` does not: `LUA_FILES` sweeps the whole tree, so the vendored source
  has already been reformatted and an upstream re-pull will conflict on it.
- LuaDoc `---` blocks are the source for the generated `docs.json`. After changing them or a Spoon's public API, run
  `make docs`; never hand-edit `docs.json`.
- Two places encode the first-party Spoon list and must stay in sync: the `!Spoons/*.spoon` negations in `.gitignore`
  and the `use` calls in `init.lua`. The Makefile reads `KEEP_SPOONS` from `.gitignore`, so a Spoon missing there is a
  Spoon `make clean` deletes.

### yabai (optional)

`DeminimizeWindow`, `SummonWindow` and `Yabai` use `yabai` when it is installed. Without it, `Yabai` presses the buttons
in Mission Control, `DeminimizeWindow` restores through Accessibility and cannot choose a Space, and `SummonWindow` only
offers to go to the window. Its drag is off in `init.lua`, because the window stays behind on macOS 27.4.

yabai answers queries over its socket with no special privileges, but creating, deleting and reordering Spaces goes
through its scripting addition, a separate install. A machine can list Spaces through yabai and still fail to destroy
one, so check the result of every mutation and fall back where a fallback exists. Reordering a Space has none.

### ext/

`init.lua` requires both modules: `ext/keybind.lua` (hyper modifier plus a bind helper) and `ext/console.lua` (Console
style, log line format and a toggle hotkey).

`ext/console.lua` writes log lines as `[name] message`. It uses `debug` upvalues to replace the writer that all
`hs.logger` instances share and the sink behind `print()`. Styled text skips the Console's 0.2 s output buffer, so the
module holds its output until that buffer is empty. If a Hammerspoon update renames those upvalues, output keeps the
stock format and the Console shows one warning.

## Conventions

### Git commits

- Conventional commits: `<type>(<scope>): <subject>`, 50-char imperative subject, atomic. Always commit with
  `--signoff`; never add a `Co-authored-by` trailer.

### Code comments

- Plain `--` comments: one line, no trailing period. LuaDoc `---` blocks are prose and exempt.
