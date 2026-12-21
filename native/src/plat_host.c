/* Lunix native: PC host platform layer for automated tests.
 * Key states, time, touchpad, and files are scripted by tests/host_tests.c.
 * The saved disk file goes to the current directory (tests run in a temp dir).
 */
#include "lunix.h"
#include <stdio.h>
#include <string.h>

static unsigned char host_keys[LXK_COUNT];
static int host_shift, host_ctrl;
static uint32_t host_ms;
static int host_tp_has, host_tp_x, host_tp_y, host_tp_down;

#define TXT_LOG_SIZE 262144
static char host_text_buf[TXT_LOG_SIZE];
static int host_text_len;

void host_set_key(int k, int down)
{
  if (k > 0 && k < LXK_COUNT) host_keys[k] = down ? 1 : 0;
}

void host_set_mods(int shift, int ctrl)
{
  host_shift = shift ? 1 : 0;
  host_ctrl = ctrl ? 1 : 0;
}

void host_advance(int ms) { host_ms += (uint32_t)ms; }

void host_touch(int has, int x, int y, int down)
{
  host_tp_has = has;
  host_tp_x = x;
  host_tp_y = y;
  host_tp_down = down;
}

void host_text_reset(void)
{
  host_text_len = 0;
  host_text_buf[0] = 0;
}

const char *host_text(void) { return host_text_buf; }

void gui_note_text(int x, int y, const char *s)
{
  (void)x; (void)y;
  if (!s) return;
  while (*s && host_text_len < TXT_LOG_SIZE - 2) {
    if (*s != '\n') host_text_buf[host_text_len++] = *s;
    s++;
  }
  host_text_buf[host_text_len++] = '\n';
  host_text_buf[host_text_len] = 0;
}

void plat_init(void) { host_ms = 0; }
void plat_quit(void) {}
void plat_present(const uint16_t *fb) { (void)fb; }

int plat_key(int k) { return (k > 0 && k < LXK_COUNT) ? host_keys[k] : 0; }
int plat_shift(void) { return host_shift; }
int plat_ctrl(void) { return host_ctrl; }

int plat_touchpad(int *x, int *y, int *pressed)
{
  *x = host_tp_x;
  *y = host_tp_y;
  *pressed = host_tp_down;
  return host_tp_has;
}

void plat_sleep_ms(int ms) { if (ms > 0) host_ms += (uint32_t)ms; }
uint32_t plat_uptime_ms(void) { return host_ms; }

static void host_path(char *out, int n, const char *name)
{
  lx_snprintf(out, n, "./%s", name);
}

int plat_load_file(const char *name, void *data, int cap)
{
  char path[128];
  FILE *f;
  int n;
  host_path(path, sizeof(path), name);
  f = fopen(path, "rb");
  if (!f) return -1;
  n = (int)fread(data, 1, (size_t)cap, f);
  fclose(f);
  return n;
}

int plat_save_file(const char *name, const void *data, int len)
{
  char path[128];
  FILE *f;
  int ok;
  host_path(path, sizeof(path), name);
  f = fopen(path, "wb");
  if (!f) return 0;
  ok = (int)fwrite(data, 1, (size_t)len, f) == len;
  if (fclose(f) != 0) ok = 0;
  return ok ? 1 : 0;
}

int plat_file_exists(const char *name)
{
  char path[128];
  FILE *f;
  host_path(path, sizeof(path), name);
  f = fopen(path, "rb");
  if (!f) return 0;
  fclose(f);
  return 1;
}

void plat_hw_name(char *buf, int n)
{
  lx_strlcpy(buf, "PC test host (x86-64)", n);
}
