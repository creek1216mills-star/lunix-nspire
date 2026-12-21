# Lunix 4.0 "Steel Tux" - native edition

Lunix 4.0 is a native TI-Nspire program (Ndless, C99 + ARM assembly).
It replaces the one-file Lua edition with a compiled ARM program that
draws its own RGB565 framebuffer, reads the keypad and touchpad, and keeps
its disk in a real calculator file.

The Lua edition (`lunix.lua`, 3.0 "Big Tux") stays in the repository.

## What is new compared to the Lua edition

- **Native speed**: compiled C + ARM assembly (`asm/fast.S`: fast copy,
  fast 16-bit pixel fill, strlen), no Lua VM, 320x240 RGB565 framebuffer
  through `lcd_init` / `lcd_blit`.
- **Real storage**: the Lunix disk is saved to `lunix.fs` in the Ndless
  documents directory (`get_documents_dir()`), not to a Lua variable.
  160 KB per file, CRC32-checked image, automatic fallback to a fresh
  format if the file is damaged. Bad data never bricks the boot.
- **Real window GUI**: window manager with focus, close boxes, touchpad
  pointer (on CX / CX II) and keypad control.
- **Apps**: Terminal, Files, Editor, Calculator, Snake, About/Settings.
- **Shell (lsh 4.0)**: over 40 command words, including `sha256sum`,
  `crc32sum`, `base64`, `hexdump`, `grep`, `sort`, `uniq`, `head`, `tail`,
  `wc`, `cp`, `mv`, `rm -r`, `df`, `uptime`, `ps`, `neofetch`, redirection
  `>` `>>`, and `;` command chains.
- **POST + boot log** on every start, quick boot option in About.
- **Themes**: dark (default) and light, toggle with `T` in About.

## Controls

Desktop:

- Arrows: select icon, Enter: open. Keys `1`..`6`: open Files, Terminal,
  Editor, Calculator, Snake, About.
- `TAB`: switch window. `Esc`: close focused window.
- Touchpad: click a window to focus, click `x` to close, double-click an
  icon to open it.

Terminal / Editor / Calculator / Files / Snake keys:

- `DIVIDE` `/`, `MULTIPLY` `*`, `MINUS` `-`, `PLUS` `+`, `PERIOD` `.`
- `SHIFT`+`MINUS` `_`, `SHIFT`+`PERIOD` `:`, `SHIFT`+`MULTIPLY` `?`,
  `SHIFT`+`PLUS` `;`
- `CTRL`+`D` `>`, `CTRL`+`H` `<`, `CTRL`+`P` `|`, `CTRL`+`A` `&`,
  `CTRL`+`E` `=`, `CTRL`+`M` `#`, `CTRL`+`Q` `'`, `CTRL`+`Z` `$`
- Terminal: `Up`/`Down` history, `Enter` run, `Esc` closes the window.
- Editor: arrows move the cursor, `DEL` is backspace, `Esc` saves and closes.
- Files: arrows select, `Enter` opens, `DEL`/`Left` goes up.
- Calculator: integer math, `SHIFT`+`9` `(`, `SHIFT`+`0` `)`, `Enter` `=`.
- Snake: arrows turn, `Space` pause/restart, `R` reset. Real-time ticks
  from the millisecond timer.

## Build

Requirements: the Ndless SDK (nightly prebuilt package or source build).
Put its `bin` directory in `PATH`.

```sh
cd native
make          # -> lunix.tns
```

Copy `lunix.tns` to the calculator and open it. Ndless must be installed
and running. The first start creates `lunix.fs` with a small default tree
(`/home/user/readme.txt`, `/etc/motd`, `/etc/passwd`, ...).

## PC host tests

The portable C core (file system, shell, SHA-256, Base64, CRC32, GUI
state machine, boot, apps) compiles for the PC with `src/plat_host.c` and
`src/fast_c.c` and is checked by `tests/host_tests.c`:

```sh
cd native
make test HOST_CC=gcc        # or clang, or: zig cc
```

## Build status and limits

Checked in this workspace (no Ndless SDK installed here):

- PC host build: **75 checks passed, 0 failed** (SHA-256/CRC32/Base64
  vectors, file system create/read/copy/move/remove, disk save + reload,
  corrupt disk fallback, shell commands, redirects, chains, history,
  boot to desktop, terminal input and special keys, Snake HUD/pause/reset,
  Calculator, About/theme, Files, Editor save, reboot = exit code 1,
  poweroff = exit code 0).
- Every C file was also compiled for ARM (ARM926EJ-S, `-marm`, C99) with
  clang (zig cc) and `-Wall -Wextra`, including `src/plat_ndless.c`
  against the real Ndless SDK headers (`libndls.h`, `keys.h`,
  `syscall-decls.h`), with no warnings.
- `asm/fast.S` was assembled for ARM926EJ-S without errors.

Not checked here:

- The final Ndless link (`nspire-ld` with `libndls`, `libsyscalls`) and
  the `genzehn` / `make-prg` packaging to `.tns` were not run, because
  the Ndless SDK host tools and prebuilt ARM libraries are not installed
  in this workspace. No prebuilt `.tns` is included in this release.
- No TI-Nspire hardware or emulator was available: LCD colors, touchpad
  coordinates, `fopen` paths and real speed are untested on device.

Other limits:

- No real-time clock driver: `date` reports boot time; the panel shows
  uptime. Battery and Wi-Fi are not used.
- Single user (`user`), no login screen and no file permissions.
- Without a touchpad (classic TI-Nspire) use the keypad only.
