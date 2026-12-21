# Lunix 4.0 "Steel Tux"

A tiny Unix-like Linux distro for the TI-Nspire.

Lunix 4.0 is the **native edition**: a compiled C99 + ARM assembly program
for Ndless (`native/`), with its own RGB565 framebuffer GUI, keypad and
touchpad input, and a real calculator file disk (`lunix.fs`, CRC32-checked).
Windows: Terminal, Files, Editor, Calculator, Snake, About. Shell commands:
40+ (`sha256sum`, `crc32sum`, `base64`, `hexdump`, `grep`, `sort`, `cp`,
`mv`, `rm -r`, `df`, `ps`, `neofetch`, redirects, chains, history).

- Native sources, build and test notes: [`native/README.md`](native/README.md)
- Build: `cd native && make` with the Ndless SDK (`nspire-gcc`, `nspire-as`,
  `nspire-ld`, `genzehn`, `make-prg`) -> `lunix.tns`
- Host tests: `cd native && make test HOST_CC=gcc` (75 checks)
- Status: host tests pass; all C files and `fast.S` compile/assemble for
  ARM926EJ-S; final Ndless link, `.tns` packaging and on-device run are
  still to do (no Ndless SDK or calculator here). No prebuilt `.tns` yet.

## Lua edition: Lunix 3.0 "Big Tux"

The original one-file Lua edition stays here: `lunix.lua` is a tiny
Unix-like Linux distro for the TI-Nspire, written in **one Lua file**.

Lunix turns a TI-Nspire CX (or CX II / computer software) into a small
desktop computer: it starts with a BIOS POST and a bootloader, boots a
kernel log and init services, asks for a login, starts a desktop
session, and gives you a root filesystem, a shell, a package manager,
and a window manager, all inside a single TI-Nspire Lua document.

```
lunix.lua        1 file, about 236 KB, ASCII only, Lua 5.1 compatible
RAM disk         64 MB file system budget
Saved image      up to ~240 KB in TI variables lnosc, lnos1..lnos40
UI               318 x 212 window (TI-Nspire page), mouse or touchpad
```

## Features

### Unix-like system
- **Login screen** with two accounts: `user / user` and `root / root`.
  Passwords are stored as hashes in `/etc/shadow`, and `passwd` changes them.
- **Root filesystem** with Unix permissions (owner, group, other; `rwx` bits):
  `/bin /dev /etc /home /proc /sbin /tmp /usr /var`.
- **`/proc` and `/dev`** virtual files: `/proc/version`, `/proc/cpuinfo`,
  `/proc/meminfo`, `/proc/uptime`, `/proc/loadavg`, `/proc/mounts`,
  `/dev/null`, `/dev/zero`, `/dev/random`.
- **Processes**: `init`, `udevd`, `syslogd`, `klogd`, `login`, `lde`, and
  one `sh` per terminal window. See them with `ps`; stop one with `kill`.
- **Boot and shutdown**: `reboot`, `reboot bios`, `reboot recovery`,
  `poweroff`, `halt`, `shutdown`, `logout`.

### Startup (BIOS, bootloader, init)
1. **BIOS POST**: `Lunix BIOS v3.0` runs a memory test (65536K), detects
   the RAM disk and shows the disk image size. `B` or `DEL` (backspace)
   opens **BIOS Setup**, `ESC` opens the bootloader, any other key skips
   to boot.
2. **BIOS Setup** (classic blue screen, keyboard or mouse): Quick Boot,
   Memory Test, Boot Menu and Default Boot (Normal / Recovery).
   `S` saves and restarts, `D` loads defaults, `ESC` exits without
   saving. Settings are stored in TI variable `lnbios` (like CMOS).
3. **Bootloader**: `Lunix Bootloader 3.0` with a 3 second countdown:
   normal boot, recovery mode (root desktop with a root Terminal),
   BIOS Setup, reload the saved disk image (`lnosc`), or power off.
4. **Kernel boot log** (Linux `dmesg` style) and **init**: starts `udevd`,
   `syslogd`, `klogd`, mounts `/proc` `/dev` `/tmp`, then `tty1::respawn:/bin/login`.
5. **Login** -> desktop session (`lde`).

### Services
`service --status-all` lists `udevd`, `syslogd`, `klogd`. As root:
`service syslogd stop`, `service syslogd start`, `service klogd restart`,
`service udevd status`. Stopped or started services show in `ps` and the
Monitor app.

### Package manager (`pkg`, also `apt`)
A repository with 7 packages: `cowsay`, `fortune`, `hello`, `factor`,
`primes` (depends on `factor`), `tux`, `matrix`.

```
pkg list [installed|available]   list packages and status
pkg search TEXT                  search name, description or section
pkg info NAME                    details, version, depends, status
pkg files NAME                   files of a package
pkg update                       fetch the package index (lunix/main)
pkg install NAME...              install (pulls dependencies too)
pkg remove NAME                  remove (refuses to break dependencies)
pkg upgrade                      upgrade installed packages
pkg clean                        clean the package cache
apt ...                          alias of pkg
```

Install as root (`su root`), or log in as root. Output uses apt style
lines (`Reading package lists... Done`, `Get:1 lunix/main ...`,
`Unpacking ...`, `Setting up ... done`). Installed files: `/bin/<cmd>`,
`/usr/share/doc/<name>/README`, `/usr/share/doc/<name>/copyright`,
`/usr/share/fortune/quotes.txt`. Package database: `/var/lib/pkg/list`,
`/var/lib/pkg/status`, `/var/lib/pkg/info/<name>.list`, index in
`/var/lib/pkg/lists/main`, sources in `/etc/pkg/sources.list`.
The **Packages** desktop app does install / remove / update with the mouse
or keys (`ENTER`/`I` install, `R` remove, `U` update), and needs the
session user to be root.

### Shell (`lsh`)
- Pipes `|`, redirection `>` `>>` `<`, comments `#`.
- Command lists with `;`, `&&` and `||` (POSIX / ash rules: `false || echo hi`).
- Globs: `*` and `?` expand against the current folder (`cat *.txt`).
- Tilde: `~` and `~/path` mean `$HOME`.
- Variables: `$USER`, `$HOME`, `$?`, `export`, `unset`, `env`, `set`.
  `$?` works after each command of a list (`false; echo $?` prints 1).
  Quoted text is kept: `'$HOME'` and `'*.txt'` are not expanded.
- Shell scripts: `sh hello.sh` (a demo script is in `/home/user`).
- Tab completion for command names and file paths.
- Command history with the up/down arrows.
- 91 commands (plus 7 more from installed packages):

  `adduser apt base64 cat cd chmod chown cksum clear cls copy cp cut date
  del deluser df dir dmesg du echo edit env exit export expr false file
  find free grep halt head help hexdump history hostname id kill logout ls
  lsblk man md md5sum mkdir mount mv neofetch nl passwd pkg poweroff printf
  ps pwd rd reboot rev rm rmdir runlevel sed seq service set setres
  sha256sum sh shutdown sort stat su tac tail theme touch tr tree true
  type uname uniq unset uptime ver wallpaper wc which who whoami`

- `neofetch` prints the penguin and system info (kernel, BIOS, packages).

### Desktop (LDE 3.0)
- **Window manager**: overlapping windows, focus, drag the title bar to
  move, drag the bottom-right corner to resize, minimize / maximize / close
  buttons, double-click a title bar to maximize.
- **Fullscreen**: the maximize button (or a double click on the title bar)
  makes the window fill the whole screen. The panel is hidden while a
  window is fullscreen. Click the button again to go back.
- **Snap (like Windows Aero Snap)**: drag a window by its title bar and
  drop it on the top edge to make it fullscreen, or on the left / right
  edge to tile it to half of the screen.
- **Shutdown button**: the power icon at the right end of the panel, next
  to the uptime clock. A click opens a small box with **Shut down** and
  **Cancel**. `ENTER` or `Y` shuts down; `ESC` or `N` cancels.
- **Panel**: start menu button, task buttons for open windows, uptime tray.
- **Desktop icons**: click to select, click again to open (or `ENTER`).
- **Mouse and touchpad**: works on TI-Nspire CX II touchpad and in
  TI-Nspire computer software. Touch gestures map to mouse events.
- **Apps**:
  - **Files** - browse, create, rename, delete files and folders.
  - **Editor** - text editor with Save button and status line.
  - **Calculator** - expression evaluator (`sqrt sin cos tan ln log pi ans ...`).
  - **Terminal** - the `lsh` shell.
  - **Paint** - draw with the mouse, 50 x 25 grid, 6 colours, save/load.
  - **Snake** - the classic game. Arrows turn, `SPACE` starts / pauses,
    `R` resets. It shows score and best; walls and the tail are deadly.
    The game ticks from `on.timer`, so it keeps running while other windows
    are open.
  - **Monitor** - process list, memory bar, `k` kills the selected process,
    `r` refreshes.
  - **Logs** - kernel log viewer, scroll with arrows or mouse, `g` jumps to
    the top, `s` saves the log to `~/dmesg.log`.
  - **Settings** - system info (kernel, user, memory, disk, image, screen,
    window, uptime, processes), save disk image, change resolution, theme
    and wallpaper picker, format disk (root only), log out, reboot, power
    off.
  - **Packages** - package manager with the mouse: list of repository
    packages with version, section and installed marker; Install, Remove
    and Update buttons; description and status line at the bottom.

### Themes and wallpapers
Open **Settings > Theme & wallpaper** (key `A`), or use the Terminal:

```
theme            show the current theme
theme ocean      set a theme: mint, ocean, amber, violet
wallpaper        show the current wallpaper
wallpaper sunset set a wallpaper: aurora, sunset, grid
```

A theme changes the accent colours, the selection colour and the sky
colours of the aurora wallpaper. The wallpaper can also be **aurora**
(night sky, stars, crescent moon), **sunset** (warm sky, sun, hills) or
**grid** (retro neon grid with mountains). Both are stored in
`/etc/lde.conf` (`theme=...`, `wallpaper=...`) and are kept after reboot
and in the saved disk image. In Settings, click an item or press `1`-`4`
for a theme, `5`-`7` for a wallpaper, `T` / `W` to cycle, `ESC` to go back.

### Custom resolution
TI-Lua cannot resize the host window, so Lunix uses a logical resolution
that is scaled and centred in the real window (for example 424 x 282 shows
at 75% on a 318 x 212 page, which gives more room on a TI-Nspire CX II).
Change it in **Settings > Change resolution** (`R`), or in the Terminal:

```
setres          show the current resolution
setres 424x282  set a custom resolution
setres auto     fit the real window (default)
```

The allowed range is 250 x 185 to 476 x 316. The choice is stored in
`/etc/lde.conf` (`resolution=auto` or `resolution=WxH`) and is kept after
a reboot and in the saved disk image. App windows, the start menu, icons
and the mouse are all scaled to match.

## Based on real projects

Lunix is not a copy of any operating system. It is one Lua file. But its
tools, files and output formats follow real open-source projects and
standards, and the algorithms are re-implemented in Lua from them:

- **Linux kernel**: `/proc/version`, `/proc/cpuinfo`, `/proc/meminfo`,
  `/proc/stat`, `/proc/loadavg`, `/proc/cmdline`, `/proc/mounts` and
  `/proc/filesystems` use the Linux field names, order and text format.
  Boot messages use the Linux `dmesg` style. `/etc/os-release` and
  `/etc/fstab` use the standard Linux formats.
- **sysvinit / BusyBox init**: `/etc/inittab` uses the sysvinit table
  format, with `tty1::respawn:/bin/login`.
- **GNU coreutils and BusyBox**: command names, options and output
  formats for `seq`, `tr`, `cut`, `tac`, `nl`, `printf`, `md5sum`,
  `sha256sum`, `expr`, `true`, `false`, `sed` (basic `s/old/new/[g]`
  with Lua patterns), `man` (manual page layout), `file` (type by magic
  bytes like the BSD `file` database) (`md5sum` prints
  `<hex>  <name>`, `printf` handles `%05d`, `%x`, `\n`, `\t` and format
  reuse, `expr` sets the exit status).
- **util-linux**: `rev` and `hexdump -C` (canonical hex + ASCII dump).
- **RFC 6234 / FIPS 180-4**: SHA-256. **RFC 1321**: MD5.
  **RFC 4648**: base64. **POSIX cksum** (FreeBSD `usr.bin/cksum`):
  CRC-32 table and algorithm.
- **Windows cmd.exe**: `ver`, `cls`, `dir`, `type`, `copy`, `del`, `md`,
  `rd` work as aliases of the Unix tools.

The checksum and hash commands are checked against the real test vectors
(`sha256sum` of `abc` is `ba7816bf...20015ad`, `md5sum` of `abc` is
`900150983cd24fb0d6963f7d28e17f72`, `cksum` of `abc` is `1219131554 3`).

## Install

1. Open TI-Nspire computer software or TI-Nspire Script Editor.
2. Make a new document, then choose **Insert > Script Editor > New script**.
3. Paste the whole content of `lunix.lua` into the script and save.
4. The page runs the script. Send the `.tns` document to the calculator
   with TI-Nspire software or the USB link.

The script needs TI-Nspire OS 3.x or newer (Lua 5.1 API). It uses only
`platform`, `timer`, `var`, and the `gc` drawing API. No `io`, `os`, or
`debug` library is needed.

## Controls

| Input | Desktop | Window |
| --- | --- | --- |
| Arrow keys | move icon selection | app keys |
| ENTER | open selected icon | accept / open |
| ESC | open start menu | back / close / clear (app key) |
| Mouse click | select icon (click again opens) | focus window, buttons |
| Mouse drag | - | move title bar, resize corner |

Login screen: `TAB` moves between the name and password boxes, `ENTER`
logs in. Shutdown screen: `ENTER` starts again.

## Accounts and permissions

| User | Password | Home | Notes |
| --- | --- | --- | --- |
| `user` | `user` | `/home/user` | normal user |
| `root` | `root` | `/root` | full access |

Files created by `user` are owned by `user`. System folders like `/etc`
and `/etc/shadow` are read-only for `user`. Use `su root` in a terminal to
become root (it asks for the root password).

### User accounts
- `adduser NAME` (as root) makes a new account. It asks for the password
  two times, creates `/home/NAME`, and adds lines to `/etc/passwd`,
  `/etc/shadow` and `/etc/group`. New accounts get uid 1001, 1002, ...
- New accounts can log in on the login screen. The login screen lists all
  account names.
- `deluser NAME` (as root) removes an account. It refuses to delete
  `root`, `user`, or the user that is logged in. The home folder is kept.
- `passwd NAME` (as root) changes the password of any account.

## Limits

- The file system lives in RAM, up to 64 MB.
- Saved data is stored in TI variables `lnosc` and `lnos1..lnos40`
  (6000 chars each), so the saved image is at most about 240 KB.
  The system tells you if the image is too big to save.
- TI-Lua has no wall clock, so times show uptime.
- No network and no real hardware drivers (this is a userland on top of
  the TI-Lua API, not a kernel that replaces TI-Nspire OS).

## Testing

The OS is written in Lua 5.1 style so it runs on TI-Nspire OS 3.x.
During development it is tested on a PC with a Lua VM and stubbed
`on`, `platform`, `timer`, `var`, and `gc` objects. Those checks cover
POST, BIOS setup, bootloader, recovery mode, init services, login,
permissions, pipes, `pkg` (install, dependencies, remove, upgrade,
files), the Packages app, windows, mouse drag, taskbar, menu, logout,
reboot, poweroff, disk image save and reload.

It has **not** been run on real TI-Nspire hardware by the author. Issues
with fonts, layout, or API behavior on a real calculator are welcome.

## Changelog

See [CHANGELOG.md](CHANGELOG.md).

## License

MIT License. See [LICENSE](LICENSE).
