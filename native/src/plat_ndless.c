/* Lunix native: TI-Nspire (Ndless) platform layer.
 * LCD: libndls lcd_init / lcd_blit (SCR_320x240_565).
 * Input: keypad + touchpad (isKeyPressed / touchpad_scan).
 * Storage: newlib fopen on the calculator file system, file "lunix.fs"
 * in the Ndless documents directory (get_documents_dir()).
 */
#include "lunix.h"
#include <libndls.h>
#include <stdio.h>

static uint32_t g_up_ms;

static const t_key *key_of(int k)
{
  switch (k) {
    case LXK_ESC: return &KEY_NSPIRE_ESC;
    case LXK_ENTER: return &KEY_NSPIRE_ENTER;
    case LXK_TAB: return &KEY_NSPIRE_TAB;
    case LXK_BACKSPACE: return &KEY_NSPIRE_DEL;
    case LXK_DEL: return &KEY_NSPIRE_DEL;
    case LXK_SHIFT: return &KEY_NSPIRE_SHIFT;
    case LXK_CTRL: return &KEY_NSPIRE_CTRL;
    case LXK_UP: return &KEY_NSPIRE_UP;
    case LXK_DOWN: return &KEY_NSPIRE_DOWN;
    case LXK_LEFT: return &KEY_NSPIRE_LEFT;
    case LXK_RIGHT: return &KEY_NSPIRE_RIGHT;
    case LXK_SPACE: return &KEY_NSPIRE_SPACE;
    case LXK_HOME: return &KEY_NSPIRE_HOME;
    case LXK_MENU: return &KEY_NSPIRE_MENU;
    case LXK_A: return &KEY_NSPIRE_A;
    case LXK_B: return &KEY_NSPIRE_B;
    case LXK_C: return &KEY_NSPIRE_C;
    case LXK_D: return &KEY_NSPIRE_D;
    case LXK_E: return &KEY_NSPIRE_E;
    case LXK_F: return &KEY_NSPIRE_F;
    case LXK_G: return &KEY_NSPIRE_G;
    case LXK_H: return &KEY_NSPIRE_H;
    case LXK_I: return &KEY_NSPIRE_I;
    case LXK_J: return &KEY_NSPIRE_J;
    case LXK_K: return &KEY_NSPIRE_K;
    case LXK_L: return &KEY_NSPIRE_L;
    case LXK_M: return &KEY_NSPIRE_M;
    case LXK_N: return &KEY_NSPIRE_N;
    case LXK_O: return &KEY_NSPIRE_O;
    case LXK_P: return &KEY_NSPIRE_P;
    case LXK_Q: return &KEY_NSPIRE_Q;
    case LXK_R: return &KEY_NSPIRE_R;
    case LXK_S: return &KEY_NSPIRE_S;
    case LXK_T: return &KEY_NSPIRE_T;
    case LXK_U: return &KEY_NSPIRE_U;
    case LXK_V: return &KEY_NSPIRE_V;
    case LXK_W: return &KEY_NSPIRE_W;
    case LXK_X: return &KEY_NSPIRE_X;
    case LXK_Y: return &KEY_NSPIRE_Y;
    case LXK_Z: return &KEY_NSPIRE_Z;
    case LXK_0: return &KEY_NSPIRE_0;
    case LXK_1: return &KEY_NSPIRE_1;
    case LXK_2: return &KEY_NSPIRE_2;
    case LXK_3: return &KEY_NSPIRE_3;
    case LXK_4: return &KEY_NSPIRE_4;
    case LXK_5: return &KEY_NSPIRE_5;
    case LXK_6: return &KEY_NSPIRE_6;
    case LXK_7: return &KEY_NSPIRE_7;
    case LXK_8: return &KEY_NSPIRE_8;
    case LXK_9: return &KEY_NSPIRE_9;
    case LXK_DOT: return &KEY_NSPIRE_PERIOD;
    case LXK_PLUS: return &KEY_NSPIRE_PLUS;
    case LXK_MINUS: return &KEY_NSPIRE_MINUS;
    case LXK_MUL: return &KEY_NSPIRE_MULTIPLY;
    case LXK_DIV: return &KEY_NSPIRE_DIVIDE;
    default: return 0;
  }
}

void plat_init(void)
{
  g_up_ms = 0;
  set_cpu_speed(CPU_SPEED_150MHZ);
  lcd_init(SCR_320x240_565);
}

void plat_quit(void)
{
  lcd_init(SCR_TYPE_INVALID);
}

void plat_present(const uint16_t *fb)
{
  lcd_blit((void *)fb, SCR_320x240_565);
}

int plat_key(int k)
{
  const t_key *t = key_of(k);
  if (!t) return 0;
  return isKeyPressed(*t) ? 1 : 0; /* the macro adds the & itself */
}

int plat_shift(void)
{
  return isKeyPressed(KEY_NSPIRE_SHIFT) ? 1 : 0;
}

int plat_ctrl(void)
{
  return isKeyPressed(KEY_NSPIRE_CTRL) ? 1 : 0;
}

int plat_touchpad(int *x, int *y, int *pressed)
{
  touchpad_report_t r;
  if (!is_touchpad) return 0;
  if (!touchpad_scan(&r)) return 0;
  *x = (int)r.x;
  *y = (int)r.y;
  *pressed = r.pressed ? 1 : 0;
  return 1;
}

void plat_sleep_ms(int ms)
{
  if (ms <= 0) return;
  msleep((unsigned)ms);
  g_up_ms += (uint32_t)ms;
}

uint32_t plat_uptime_ms(void)
{
  return g_up_ms;
}

static void disk_path(char *out, int n, const char *name)
{
  const char *dir = get_documents_dir();
  if (!dir || !dir[0]) dir = "/documents";
  lx_snprintf(out, n, "%s/%s", dir, name);
}

int plat_load_file(const char *name, void *data, int cap)
{
  char path[160];
  FILE *f;
  int n;
  disk_path(path, sizeof(path), name);
  f = fopen(path, "rb");
  if (!f) f = fopen(name, "rb");
  if (!f) return -1;
  n = (int)fread(data, 1, (size_t)cap, f);
  fclose(f);
  return n;
}

int plat_save_file(const char *name, const void *data, int len)
{
  char path[160];
  FILE *f;
  int ok;
  disk_path(path, sizeof(path), name);
  f = fopen(path, "wb");
  if (!f) f = fopen(name, "wb");
  if (!f) return 0;
  ok = (int)fwrite(data, 1, (size_t)len, f) == len;
  if (fclose(f) != 0) ok = 0;
  return ok ? 1 : 0;
}

int plat_file_exists(const char *name)
{
  char path[160];
  FILE *f;
  disk_path(path, sizeof(path), name);
  f = fopen(path, "rb");
  if (!f) f = fopen(name, "rb");
  if (!f) return 0;
  fclose(f);
  return 1;
}

void plat_hw_name(char *buf, int n)
{
  if (is_cx2) lx_strlcpy(buf, "TI-Nspire CX II", n);
  else if (has_colors) lx_strlcpy(buf, "TI-Nspire CX", n);
  else lx_strlcpy(buf, "TI-Nspire", n);
}

int main(void)
{
  int r;
  do {
    r = lx_run();
  } while (r == 1); /* reboot loops, poweroff exits */
  return 0;
}
