# Changelog

## 1.1 "Real Boy" (2026-12-21)

### Added
- Tab completion in the Terminal (command names and file paths).
- `sort [-r] [-n]` and `uniq [-c]` shell commands.
- Window position clamping in `on.resize`, so windows stay on screen when
  the page size changes.
- README, license, and changelog; project published as a git repository.

### Changed
- Version strings now read `Lunix 1.1 "Real Boy"` and `1.1.0-lunix`.

## 1.0 "Tux Jr." (2026-12-21)

First release.

- Single-file Unix-like Linux distro for TI-Nspire (Lua 5.1).
- Boot log, login screen, desktop session, shutdown screen.
- Window manager: overlapping windows, move, resize, maximize,
  minimize, taskbar, start menu, desktop icons, mouse pointer.
- Root filesystem with Unix permissions and a 64 MB RAM disk.
- `/proc` and `/dev` virtual files; `/etc/passwd`, `/etc/shadow`,
  `/etc/os-release` and friends.
- Shell with pipes, redirection, variables, scripts, and ~50 commands.
- Package manager (`pkg install cowsay`, `pkg install fortune`).
- Apps: Files, Editor, Calculator, Terminal, Paint, Settings.
- Chunked persistence to TI-Nspire variables `lnosc`, `lnos1..lnos40`.

### Earlier
- "LunaOS" was a first prototype (apps, simple filesystem, single window).
  It was replaced by Lunix 1.0.
