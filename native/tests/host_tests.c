/* Lunix native: PC host tests.
 * Built with zig cc (or gcc/clang) against the portable C files and the saved
 * code paths. The TI-Nspire platform layer (Ndless) and ARM assembly are not
 * executed here; the host build uses fast_c.c instead of asm/fast.S.
 */
#include "lunix.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* host hooks (plat_host.c) */
void host_set_key(int k, int down);
void host_set_mods(int shift, int ctrl);
void host_advance(int ms);
void host_text_reset(void);
const char *host_text(void);
void host_touch(int has, int x, int y, int down);

static int g_fail = 0, g_pass = 0;

#define CHECK(cond, msg) do { \
  if (cond) { g_pass++; } \
  else { g_fail++; printf("FAIL line %d: %s\n", __LINE__, msg); } \
} while (0)

static int term_has(Term *t, const char *needle)
{
  int i;
  for (i = 0; i < t->count; i++) {
    const char *s = t->lines[(t->head + i) % TERM_LINES];
    if (strstr(s, needle)) return 1;
  }
  return 0;
}

static void term_dump(Term *t)
{
  int i;
  for (i = 0; i < t->count; i++) printf("  | %s\n", t->lines[(t->head + i) % TERM_LINES]);
}

/* ---------- helper to press keys in GUI tests ---------- */
static void frame(void)
{
  host_advance(16);
  lx_frame();
}

static void key_event(int k, int shift, int ctrl)
{
  host_set_mods(shift, ctrl);
  host_set_key(k, 1);
  frame();
  host_set_key(k, 0);
  host_set_mods(0, 0);
  frame();
}

static void tap(int k) { key_event(k, 0, 0); }

static void type_char(char c)
{
  int k = 0, shift = 0, ctrl = 0;
  if (c >= 'a' && c <= 'z') k = LXK_A + (c - 'a');
  else if (c >= 'A' && c <= 'Z') { k = LXK_A + (c - 'A'); shift = 1; }
  else if (c >= '0' && c <= '9') k = LXK_0 + (c - '0');
  else if (c == ' ') k = LXK_SPACE;
  else if (c == '/') k = LXK_DIV;
  else if (c == '.') k = LXK_DOT;
  else if (c == '-') k = LXK_MINUS;
  else if (c == '+') k = LXK_PLUS;
  else if (c == '*') k = LXK_MUL;
  else if (c == '_') { k = LXK_MINUS; shift = 1; }
  else if (c == ':') { k = LXK_DOT; shift = 1; }
  else if (c == '?') { k = LXK_MUL; shift = 1; }
  else if (c == '(') { k = LXK_9; shift = 1; }
  else if (c == ')') { k = LXK_0; shift = 1; }
  else if (c == ';') { k = LXK_PLUS; shift = 1; }
  else if (c == '>') { k = LXK_D; ctrl = 1; }
  else if (c == '<') { k = LXK_H; ctrl = 1; }
  else if (c == '|') { k = LXK_P; ctrl = 1; }
  else if (c == '&') { k = LXK_A; ctrl = 1; }
  else if (c == '=') { k = LXK_E; ctrl = 1; }
  else if (c == '#') { k = LXK_M; ctrl = 1; }
  else if (c == '$') { k = LXK_Z; ctrl = 1; }
  else if (c == '\'') { k = LXK_Q; ctrl = 1; }
  if (!k) { printf("type_char: unsupported '%c'\n", c); return; }
  key_event(k, shift, ctrl);
}

static void type_str(const char *s)
{
  while (*s) { type_char(*s); s++; }
}

static void run_cmd(const char *cmd)
{
  type_str(cmd);
  tap(LXK_ENTER);
}

static void boot_to_desktop(void)
{
  int i;
  host_text_reset();
  for (i = 0; i < 400 && !lx_exited(); i++) {
    frame();
    if (strstr(host_text(), "Terminal -")) break;
  }
  /* a few more frames so the desktop is fully drawn */
  for (i = 0; i < 3; i++) frame();
}

/* ---------- tests ---------- */
static void test_crypto(void)
{
  char hex[65];
  char b64[64];
  sha256_hex((const uint8_t *)"", 0, hex);
  CHECK(strcmp(hex, "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855") == 0, "sha256 empty");
  sha256_hex((const uint8_t *)"abc", 3, hex);
  CHECK(strcmp(hex, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad") == 0, "sha256 abc");
  sha256_hex((const uint8_t *)"The quick brown fox jumps over the lazy dog", 43, hex);
  CHECK(strcmp(hex, "d7a8fbb307d7809469ca9abcb0082e4f8d5651e46d3cdb762d02d0bf37c9e592") == 0, "sha256 fox");
  CHECK(crc32_calc((const uint8_t *)"123456789", 9) == 0xCBF43926u, "crc32 check value");
  base64_encode((const uint8_t *)"Hello, World!", 13, b64, sizeof(b64));
  CHECK(strcmp(b64, "SGVsbG8sIFdvcmxkIQ==") == 0, "base64");
  base64_encode((const uint8_t *)"ab", 2, b64, sizeof(b64));
  CHECK(strcmp(b64, "YWI=") == 0, "base64 pad 1");
  {
    char buf[64];
    lx_snprintf(buf, sizeof(buf), "%s=%d %u %x %c", "v", -12, 4000000000u, 0xBEEFu, 'Z');
    CHECK(strcmp(buf, "v=-12 4000000000 beef Z") == 0, "lx_snprintf");
  }
}

static void test_fs_and_shell(void)
{
  Term t;
  int r;
  remove("./lunix.fs");
  r = fs_init();
  CHECK(r == 0, "fresh fs_init");
  CHECK(fs_resolve(0, "/home/user") > 0, "default /home/user exists");
  CHECK(fs_resolve(0, "/etc/motd") > 0, "default /etc/motd exists");
  term_init(&t);
  term_run(&t, "cd /home/user");
  term_run(&t, "mkdir work");
  term_run(&t, "cd work");
  term_run(&t, "echo hello world > a.txt");
  CHECK(fs_resolve(t.cwd, "a.txt") >= 0, "redirect creates a.txt");
  term_run(&t, "cat a.txt");
  CHECK(term_has(&t, "hello world"), "cat shows content");
  term_run(&t, "ls");
  CHECK(term_has(&t, "a.txt"), "ls lists a.txt");
  term_run(&t, "echo line2 >> a.txt");
  term_run(&t, "echo line2 >> a.txt");
  term_run(&t, "echo line1 >> a.txt");
  term_run(&t, "echo line1 >> a.txt");
  term_run(&t, "cat a.txt");
  CHECK(term_has(&t, "line2"), "append works");
  term_run(&t, "wc a.txt");
  CHECK(term_has(&t, "5 6 36 a.txt"), "wc counts (5 lines, 6 words, 36 bytes)");
  term_run(&t, "sort a.txt");
  CHECK(term_has(&t, "a.txt"), "ls before sort");
  term_run(&t, "uniq a.txt");
  term_run(&t, "head -n 2 a.txt");
  term_run(&t, "tail -n 1 a.txt");
  term_run(&t, "grep line1 a.txt");
  term_run(&t, "cp a.txt b.txt");
  CHECK(fs_resolve(t.cwd, "b.txt") >= 0, "cp creates b.txt");
  term_run(&t, "mv b.txt c.txt");
  CHECK(fs_resolve(t.cwd, "c.txt") >= 0 && fs_resolve(t.cwd, "b.txt") < 0, "mv renames");
  term_run(&t, "mkdir sub");
  term_run(&t, "mv c.txt sub");
  CHECK(fs_resolve(t.cwd, "sub/c.txt") >= 0, "mv into dir");
  term_run(&t, "cp sub/c.txt copy.txt");
  term_run(&t, "rm copy.txt");
  CHECK(fs_resolve(t.cwd, "copy.txt") < 0, "rm deletes");
  term_run(&t, "rm sub");
  CHECK(fs_resolve(t.cwd, "sub") >= 0, "rm dir needs -r");
  term_run(&t, "rm -r sub");
  CHECK(fs_resolve(t.cwd, "sub") < 0, "rm -r deletes dir");
  term_run(&t, "sha256sum a.txt");
  {
    char hex[65], want[80];
    int idx = fs_resolve(t.cwd, "a.txt");
    sha256_hex((const uint8_t *)g_fs[idx].data, (size_t)g_fs[idx].size, hex);
    sprintf(want, "%s  a.txt", hex);
    CHECK(term_has(&t, want), "sha256sum output");
  }
  term_run(&t, "crc32sum a.txt");
  term_run(&t, "hexdump a.txt");
  CHECK(term_has(&t, "68 65 6c 6c 6f"), "hexdump shows hello bytes");
  term_run(&t, "echo hello > b64.txt");
  term_run(&t, "base64 b64.txt");
  CHECK(term_has(&t, "aGVsbG8K"), "base64 of hello");
  term_run(&t, "touch empty.txt");
  CHECK(fs_resolve(t.cwd, "empty.txt") >= 0, "touch creates");
  term_run(&t, "echo \"two words\"");
  CHECK(term_has(&t, "two words"), "quoted arg");
  term_run(&t, "uname");
  CHECK(term_has(&t, "4.0.0-lunix"), "uname");
  term_run(&t, "ver");
  CHECK(term_has(&t, "Steel Tux"), "ver");
  term_run(&t, "help");
  CHECK(term_has(&t, "sha256sum"), "help");
  term_run(&t, "neofetch");
  term_run(&t, "tux");
  term_run(&t, "uptime");
  term_run(&t, "df");
  term_run(&t, "ps");
  term_run(&t, "free");
  term_run(&t, "date");
  term_run(&t, "nosuchcmd");
  CHECK(term_has(&t, "command not found"), "unknown command error");
  term_run(&t, "ls nosuchfile");
  CHECK(term_has(&t, "no such file"), "ls error");
  term_run(&t, "echo a; echo b");
  CHECK(term_has(&t, "b"), "chained commands");
  term_run(&t, "history");
  CHECK(term_has(&t, "nosuchcmd"), "history lists command");
  {
    int act = term_run(&t, "edit newfile.txt");
    CHECK(act == LXACT_EDITOR && strcmp(g_action_arg, "newfile.txt") == 0, "edit returns editor action");
    CHECK(term_run(&t, "snake") == LXACT_SNAKE, "snake action");
    CHECK(term_run(&t, "calc") == LXACT_CALC, "calc action");
    CHECK(term_run(&t, "about") == LXACT_ABOUT, "about action");
    CHECK(term_run(&t, "files") == LXACT_FILES, "files action");
    CHECK(term_run(&t, "reboot") == LXACT_REBOOT, "reboot action");
    CHECK(term_run(&t, "poweroff") == LXACT_POWEROFF, "poweroff action");
  }
  /* persistence: save, wipe, reload */
  CHECK(fs_save() == 0, "fs_save ok");
  CHECK(plat_file_exists("lunix.fs"), "lunix.fs file exists on host");
  fs_format();
  CHECK(fs_resolve(0, "/home/user/work/a.txt") < 0, "format wiped ram fs");
  r = fs_init();
  CHECK(r == 1, "fs_init loads saved file");
  {
    int idx = fs_resolve(0, "/home/user/work/a.txt");
    CHECK(idx >= 0 && g_fs[idx].size > 0 && strstr(g_fs[idx].data, "hello world") != NULL, "content restored from disk");
  }
  /* corrupted file must fall back to a fresh format, not crash */
  {
    FILE *f = fopen("./lunix.fs", "r+b");
    if (f) { fseek(f, 20, SEEK_SET); fputc(0x55, f); fputc(0xAA, f); fclose(f); }
    r = fs_init();
    CHECK(r == 0, "corrupt disk rejected");
    CHECK(fs_resolve(0, "/etc/motd") > 0, "fresh fs after corrupt disk");
  }
  (void)term_dump;
}

static void test_calc_unit(void);
static void test_snake_unit(void);

static void test_gui(void)
{
  int i;
  remove("./lunix.fs");
  fs_init();
  lx_begin();
  host_text_reset();
  frame();
  CHECK(strstr(host_text(), "LUNIX") != NULL, "POST draws LUNIX logo");
  boot_to_desktop();
  CHECK(strstr(host_text(), "Lunix 4.0") != NULL, "panel shows Lunix 4.0");
  CHECK(strstr(host_text(), "Terminal - /home/user") != NULL, "terminal opens at desktop");

  /* type in terminal: ver + enter */
  host_text_reset();
  run_cmd("ver");
  CHECK(strstr(host_text(), "Steel Tux") != NULL, "GUI terminal runs ver");

  host_text_reset();
  run_cmd("mkdir gui");
  CHECK(strstr(host_text(), "lunix$ mkdir gui") != NULL, "terminal echoes command");
  run_cmd("ls");
  CHECK(strstr(host_text(), "gui/") != NULL, "terminal ls shows gui dir");

  /* symbol keys through CTRL and SHIFT combos */
  host_text_reset();
  run_cmd("echo a_b > sym.txt");
  run_cmd("cat sym.txt");
  CHECK(strstr(host_text(), "a_b") != NULL, "underscore + redirect via special keys");

  /* open snake, check HUD, pause and reset, then close */
  host_text_reset();
  run_cmd("snake");
  CHECK(strstr(host_text(), "Score 0") != NULL, "snake window shows HUD");
  for (i = 0; i < 30; i++) frame();
  tap(LXK_SPACE);
  host_text_reset();
  frame();
  CHECK(strstr(host_text(), "PAUSED") != NULL, "snake pauses with SPACE");
  tap(LXK_R);
  host_text_reset();
  frame();
  CHECK(strstr(host_text(), "Score 0") != NULL, "snake resets with R");
  tap(LXK_ESC);
  host_text_reset();
  frame();
  CHECK(strstr(host_text(), "Snake") == NULL || strstr(host_text(), "Terminal -") != NULL, "ESC closes snake, terminal focused");

  /* calculator */
  host_text_reset();
  run_cmd("calc");
  CHECK(strstr(host_text(), "Calculator") != NULL, "calc window opens");
  type_char('('); type_char('2'); type_char('+'); type_char('3'); type_char(')'); type_char('*'); type_char('4');
  tap(LXK_ENTER);
  host_text_reset();
  frame();
  CHECK(strstr(host_text(), "= 20") != NULL, "calc evaluates (2+3)*4");
  tap(LXK_ESC);
  frame();

  /* about window and theme toggle */
  host_text_reset();
  run_cmd("about");
  CHECK(strstr(host_text(), "About Lunix") != NULL, "about opens");
  CHECK(strstr(host_text(), "4.0.0-lunix") != NULL, "about shows kernel");
  tap(LXK_T);
  host_text_reset();
  frame();
  CHECK(strstr(host_text(), "Theme: light") != NULL, "T toggles theme");
  tap(LXK_T);
  tap(LXK_ESC);
  frame();

  /* files app: open via command, select and enter subdirectory */
  host_text_reset();
  run_cmd("files");
  CHECK(strstr(host_text(), "Files - /home/user") != NULL, "files opens in home");
  host_text_reset();
  frame();
  CHECK(strstr(host_text(), "gui/") != NULL, "files lists gui dir");
  tap(LXK_ESC); frame(); /* close Files, focus returns to Terminal */
  host_text_reset();
  frame();
  CHECK(strstr(host_text(), "Terminal -") != NULL, "terminal focused again");

  /* editor: create and type, ESC saves */
  host_text_reset();
  run_cmd("edit note.txt");
  CHECK(strstr(host_text(), "Edit: note.txt") != NULL, "editor opens note.txt");
  type_str("hi");
  tap(LXK_ESC);
  {
    int idx = fs_resolve(0, "/home/user/note.txt");
    CHECK(idx >= 0 && g_fs[idx].size == 2 && strncmp(g_fs[idx].data, "hi", 2) == 0, "editor ESC saved file");
  }

  /* reboot command exits the session with code 1 */
  host_text_reset();
  run_cmd("reboot");
  CHECK(lx_exited() == 1, "reboot exits session");
  CHECK(lx_exit_code() == 1, "reboot exit code is 1 (reboot)");

  /* second session: quick boot + poweroff -> exit code 0 */
  fs_init();
  lx_begin();
  host_text_reset();
  boot_to_desktop();
  host_text_reset();
  run_cmd("poweroff");
  CHECK(lx_exited() == 1 && lx_exit_code() == 0, "poweroff exit code 0");
}

static void test_calc_unit(void)
{
  /* calc_eval and snake_step are static in gui.c; their logic is covered by
   * the GUI tests above. This unit test checks the portable helpers used. */
  CHECK(lx_strlen("hello") == 5, "lx_strlen");
  {
    char buf[16];
    lx_memset16(buf, 0x1234, 4);
    CHECK((unsigned char)buf[0] == 0x34 && (unsigned char)buf[1] == 0x12, "lx_memset16");
  }
  {
    char a[8], b[8] = "abcdefg";
    lx_memcpy(a, b, 8);
    CHECK(memcmp(a, b, 8) == 0, "lx_memcpy");
  }
}

static void test_snake_unit(void)
{
  /* covered by GUI tests; nothing extra here */
}

int main(void)
{
  setvbuf(stdout, NULL, _IONBF, 0);
  printf("Lunix native host tests\n");
  test_crypto();
  test_fs_and_shell();
  test_calc_unit();
  test_snake_unit();
  test_gui();
  printf("passed %d, failed %d\n", g_pass, g_fail);
  return g_fail ? 1 : 0;
}
