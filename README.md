# CheatSheet

A tiny macOS menu bar app for keeping shortcut cheat sheets close at hand.

The first pass includes shortcut sets for tmux, Terminal, iTerm2, Finder, and VS Code. When Terminal-like apps are frontmost, the popover prioritizes tmux shortcuts so it is useful while learning tmux.

The current build also has a `Suggested` mode that tries to pull native shortcuts from the frontmost macOS app's menus and blend those with related curated sheets like tmux. Live app shortcuts require macOS Accessibility access and are cached locally in `~/Library/Caches/CheatSheet/shortcut-cache.json`.

## Run during development

```sh
make run
```

## Build a macOS menu bar app bundle

```sh
make app
open .build/CheatSheet.app
```

The app runs as an accessory app, so it appears in the menu bar without a Dock icon.

## Add your own shortcuts

Create `~/.cheatsheet/shortcuts.json` with the same shape as `Sources/CheatSheet/Resources/shortcuts.json`. User-defined groups are merged after the built-in groups, so you can add personal tools without changing the app source.
