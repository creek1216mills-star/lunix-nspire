# Changelog

## 4.0 "Steel Tux" (2026-12-21)

Native remake: Lunix is now a compiled TI-Nspire program (Ndless, C99 +
ARM assembly) in `native/`, not a Lua file. The Lua edition 3.0 "Big Tux"
(`lunix.lua`) stays in the repository.

### Added
- **Native platform layer** (`native/src/plat_ndless.c`): RGB565
  framebuffer through `lcd_init`/`lcd_blit`, keypad keys via
  `isKeyPressed`, touchpad pointer via `touchpad_scan`, 150 MHz CPU speed,
  real calculator file storage (`lunix.fs` via `get_documents_dir()`).
- **ARM assembly** (`native/asm/fast.S`): `lx_memcpy` (8-word ldm/stm
  blocks), `lx_memset16` (16-byte pixel fill stores), `lx_strlen`.
- **Real file system**: in-RAM tree with real persistence to `lunix.fs`,
  CRC32-checked image, 160 KB per file, 96 nodes, automatic fresh format
  when the saved image is damaged.
- **Native GUI**: POST screen, boot log, desktop wallpaper and icons,
  window manager (focus, close boxes, touchpad or keypad), status panel.
- **Apps**: Terminal (lsh 4.0), Files, Editor, Calculator (integer),
  Snake (real-time), About/Settings (dark/light theme, quick boot, save).
- **Shell commands**: 40+ words, including `sha256sum`, `crc32sum`,
  `base64`, `hexdump`, `grep`, `sort`, `uniq`, `head`, `tail`, `wc`,
  `cp`, `mv`, `rm -r`, `df`, `ps`, `neofetch`, `tux`, `about`, `edit`,
  `snake`, `calc`, `files`, `save`, `reboot`, `poweroff`, plus `>` `>>`
  redirection, `;` chains, quoting and command history.
- **SHA-256, CRC32, Base64, own mini snprintf** (`native/src/sha.c`),
  5x7 bitmap font (`native/src/font.c`).
- **PC host test build** (`native/src/plat_host.c`, `native/src/fast_c.c`,
  `native/tests/host_tests.c`): 75 checks, all pass.

### Build status
- PC host tests: 75 passed, 0 failed.
- All C files compile cleanly for ARM926EJ-S with clang (zig cc),
  including the Ndless platform layer against the real Ndless SDK
  headers; `asm/fast.S` assembles for ARM926EJ-S.
- Not done: final Ndless link (`nspire-ld`) and `.tns` packaging
  (no Ndless SDK host tools here), and no run on calculator hardware or
  emulator. No prebuilt `.tns` is attached to this release.

### Changed
- Version strings for this release: `Lunix 4.0 "Steel Tux"`,
  `4.0.0-lunix`, lsh 4.0. New version name at every release.
- Repository layout: new `native/` folder (sources, Makefile, tests,
  README). `lunix.lua` remains the Lua 3.0 edition.

## 3.0 "Big Tux" (2026-12-21)

### Added
- **Real startup chain**: BIOS POST (memory test, drive detect, hints),
  **BIOS Setup** (Quick Boot, Memory Test, Boot Menu, Default Boot;
  saved in TI variable `lnbios`), **Lunix Bootloader 3.0** (normal boot,
  recovery mode with a root Terminal, BIOS Setup, reload saved disk image
  `lnosc`, power off; 3 second countdown), kernel boot log, init.
- **Services**: `service` command (`--status-all`, `start`, `stop`,
  `restart`, `status`) for `udevd`, `syslogd` and `klogd`. They start at
  boot and show in `ps` and Monitor.
- **Full package manager**: repository with 7 packages (`cowsay`,
  `fortune` 1.1, `hello`, `factor`, `primes`, `tux`, `matrix`),
  dependencies (installing `primes` pulls `factor`), `pkg update`,
  `upgrade`, `info`, `files`, `search`, `clean`, package database in
  `/var/lib/pkg` (names, versions, file manifests, index), apt style
  output, and an `apt` alias.
- **Packages app** (GUI package manager): 10th desktop app, list with
  versions, sections and installed markers, Install / Remove / Update
  buttons, keys `ENTER`/`I`, `R`, `U`, `ESC`; asks for a root session.
- New commands: `apt`, `service`, `runlevel`, `lsblk`, package commands
  `hello`, `factor`, `primes`, `tux`, `matrix` (plus `cowsay`/`fortune`).
- `reboot bios` and `reboot recovery` start the BIOS setup or the
  recovery shell directly.
- Settings and neofetch show the BIOS and package count.

### Changed
- `reboot` and power on now always go through POST and the bootloader.
- Version strings now read `Lunix 3.0 "Big Tux"` and `3.0.0-lunix`.
  (New version name at every release, see AGENTS.md.)
- Desktop icons now use a 3 x 4 grid for the 10 apps.
- Boot messages and `/etc/os-release`, README text, `neofetch` updated.

## 2.0 "Real Boy" (2026-12-21)

### Added
- **Themes** (mint, ocean, amber, violet) and **wallpapers** (aurora,
  sunset, grid). Pick them in Settings > Theme & wallpaper (key `A`,
  click or keys `1`-`4`, `5`-`7`, `T`, `W`) or in the shell with `theme`
  and `wallpaper`. They are saved in `/etc/lde.conf` and kept on reload.
- **Snake** game app (9 apps in a 3 x 3 icon grid). Arrows turn, `SPACE`
  starts / pauses, `R` resets, score and best are shown. Apps can now
  have a `tick` function called from `on.timer`.
- **Aero style snap**: drop a dragged window on the top edge for
  fullscreen, or the left / right edge to tile it to half of the screen.
- Shell: `&&` and `||` command lists, `*` / `?` globbing, `~` home
  expansion, comments with `#`, and `$?` updated after every command.
- New commands: `sed` (basic `s/old/new/[g]`, `-n`, `p`), `man` (manual
  pages), `file` (file type by magic bytes), `theme`, `wallpaper`.
- 7 Settings rows: Save disk image, Change resolution, Theme & wallpaper,
  Format disk, Log out, Reboot, Power off.

### Fixed
- `#` starts a comment only at a word boundary (`echo a#b` keeps `#b`).
- Quoted text is not expanded: `echo '*.txt'` and `echo '$HOME'` keep the
  literal text (double quotes still expand variables).
- Globs of folders print no trailing slash (`echo /home/*` -> `/home/user`).
- Settings cannot be made too short for its 7 rows.
- Snake keeps fractional step time (the speed-up per food works) and
  ignores repeated same-direction key presses.

### Changed
- Settings window layout adjusted for the new rows and appearance panel.
- Version strings now read `Lunix 2.0 "Real Boy"` and `2.0.0-lunix`.

## 1.4 "Real Boy" (2026-12-21)

### Added
- Real hash and checksum tools, ported from the standards and real
  projects into Lua: `sha256sum` (FIPS 180-4 / RFC 6234), `md5sum`
  (RFC 1321), `cksum` (POSIX CRC-32, FreeBSD cksum) and `base64`
  (RFC 4648, `-d` to decode).
- GNU coreutils style commands: `seq`, `tr`, `cut`, `tac`, `nl`, `printf`
  (`%s %d %x %05d`, escapes, format reuse), `expr` (integer math,
  comparisons, `length`, `substr`), `true`, `false`.
- util-linux style commands: `rev`, `hexdump -C`.
- Windows cmd.exe style aliases: `ver`, `cls`, `dir`, `type`, `copy`,
  `del`, `md`, `rd`.
- Linux `/proc` formats: new `/proc/stat` and `/proc/cmdline`, and
  `/proc/meminfo` changed to the Linux field names and order
  (`MemTotal`, `MemFree`, `MemAvailable`, `Buffers`, `Cached`, ...).
- `/etc/inittab` (sysvinit format, `tty1::respawn:/bin/login`) and
  `/etc/nsswitch.conf`. The boot log now shows the inittab respawn line.

### Changed
- The 32-bit hash and CRC code uses plain float math, so it works on
  Lua 5.1 (TI-Nspire) and on Lua 5.3 computers.
- Version strings now read `Lunix 1.4 "Real Boy"` and `1.4.0-lunix`.

## 1.3 "Real Boy" (2026-12-21)

### Added
- Fullscreen: the maximize button (or double-click on the title bar) makes
  a window fill the whole screen and hides the panel. Click again to leave.
- Shutdown button: a power icon at the right end of the panel. It opens a
  small box with Shut down and Cancel (`ENTER`/`Y` = shut down,
  `ESC`/`N` = cancel).
- User accounts: `adduser NAME` (root only) asks for a password two times,
  creates `/home/NAME` with the right owner, and adds the account to
  `/etc/passwd`, `/etc/shadow` and `/etc/group` (uid 1001+).
- `deluser NAME` (root only) removes a user account. It refuses to delete
  `root`, `user`, or the user that is logged in.
- The login screen now lists all account names from `/etc/passwd`, and
  Settings shows the number of user accounts.

### Changed
- Version strings now read `Lunix 1.3 "Real Boy"` and `1.3.0-lunix`.
- Panel layout: uptime clock moved left to make room for the shutdown
  button.

## 1.2 "Real Boy" (2026-12-21)

### Added
- Custom resolution: `Settings > Change resolution` (`R`) and the new
  `setres [WxH|auto]` shell command. The logical screen (250x185 to
  476x316) is scaled and centred in the real window. The setting is saved
  in `/etc/lde.conf` and survives reboot and saved images.
- **Monitor** app: process list, memory bar, `k` kill, `r` refresh.
- **Logs** app: kernel log viewer with scroll, `g` top, `s` save to
  `~/dmesg.log`.
- More Settings listings: kernel and Lua version, user and memory, disk
  usage and file counts, saved image size and process count, screen
  resolution, window size and uptime.
- Settings rows for Change resolution, Log out, Reboot and Power off
  (click rows or use `S`, `R`, `F`).
- Custom resolution prompt: type `WxH` or `auto`.

### Changed
- All drawing, text, icons, menus, windows and mouse input now go through
  a scale and offset transform, so every app works at any resolution.
- Desktop icons use 3 columns and fit up to 8 apps; the start menu is
  adaptive when the page is short.
- Paint picks its cell size from the window width, so it works in small
  windows; minimum size is now 150 x 120.
- Version strings now read `Lunix 1.2 "Real Boy"` and `1.2.0-lunix`.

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
