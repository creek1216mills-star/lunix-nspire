# Project rules for Lunix

## Publish every change (standing user rule)

After every change to this repository, commit and push it to GitHub.
Do not wait for the user to ask.

- Remote: `origin` = https://github.com/creek1216mills-star/lunix-nspire
  (public). Branch: `main`.
- Bump the version in `lunix.lua`, update `CHANGELOG.md` and `README.md`
  when behavior changes, then commit, push `main`, and push a tag
  `vX.Y.Z`.
- Never print GitHub tokens or credentials.
- Delete temporary test files before the commit.

## Code rules

- `lunix.lua` is one file, ASCII only, Lua 5.1 (TI-Nspire Lua API).
- No `io`, `os`, `debug`, `bit32`, `goto` or `//` integer division.
- Use float math for 32-bit numbers (see the hash section) so the code
  gives the same result on Lua 5.1 (TI) and Lua 5.3 (computer).
- Test with a temporary Lua VM harness (stub `on`, `platform`, `timer`,
  `var`, `gc`); do not commit the harness.
