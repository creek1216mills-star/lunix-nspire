# Project rules for Lunix

## Publish every change (standing user rule)

After every change to this repository, commit and push it to GitHub.
Do not wait for the user to ask.

- Remote: `origin` = https://github.com/creek1216mills-star/lunix-nspire
  (public). Branch: `main`.
- Bump the version in `lunix.lua`, update `CHANGELOG.md` and `README.md`
  when behavior changes, then commit, push `main`, and push a tag
  `vX.Y.Z`.
- **Change the version name (codename) at every release.** Each release
  gets a new number AND a new name, for example 1.0 "Tux Jr.", 2.0
  "Real Boy". Change it in all version strings in `lunix.lua` (header,
  `K.version`, boot banner, login and desktop title, Settings title,
  `LDE` and `lsh` labels), the `README.md` title, the `CHANGELOG.md`
  heading, and the GitHub release title. Do not reuse the old name.
  Names used so far: 1.0 "Tux Jr.", 1.1 to 2.0 "Real Boy", 3.0 "Big Tux",
  4.0 "Steel Tux".
- Make a GitHub release for every tag: title `Lunix X.Y "Name"`, notes
  from the `CHANGELOG.md` section, and the `lunix.lua` asset from that
  tag. The newest release must be marked latest.
- Never print GitHub tokens or credentials.
- Delete temporary test files before the commit.

## Native edition rules (`native/`)

- Native Lunix is C99 (`native/src/*.c`) plus ARM assembly (`native/asm/fast.S`).
- Keep the platform layer split: `plat_ndless.c` (calculator) and
  `plat_host.c` (PC tests). Core and GUI code must stay portable C.
- Build with `cd native && make` (Ndless SDK) -> `lunix.tns`.
- Test with `cd native && make test HOST_CC=gcc` (host tests, must pass).
- No committed build output: `*.o`, `*.tns`, `*.elf`, test binaries, `lunix.fs`.
- Do not claim on-device behavior unless it was run on a calculator.

## Code rules (Lua edition)

- `lunix.lua` is one file, ASCII only, Lua 5.1 (TI-Nspire Lua API).
- No `io`, `os`, `debug`, `bit32`, `goto` or `//` integer division.
- Use float math for 32-bit numbers (see the hash section) so the code
  gives the same result on Lua 5.1 (TI) and Lua 5.3 (computer).
- Test with a temporary Lua VM harness (stub `on`, `platform`, `timer`,
  `var`, `gc`); do not commit the harness.
