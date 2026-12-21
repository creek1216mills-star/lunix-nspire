/* Lunix 4.0 "Steel Tux": native GUI.
 * RGB565 framebuffer 320x240, window manager, POST + boot log, apps:
 * Terminal, Files, Editor, Calculator, Snake, About/Settings.
 */
#include "lunix.h"
#include <stdlib.h>

extern const unsigned char lx_font[95][5];

#define RGB16(r,g,b) ((uint16_t)((((r) & 0xF8) << 8) | (((g) & 0xFC) << 3) | ((b) >> 3)))

typedef struct {
  uint16_t bg0, bg1, panel, edge, text, dim, accent, accent2, sel, winbg,
           titlebg, titlefg, red, blue, white, black;
} Theme;

static const Theme THEMES[2] = {
  { RGB16(10,36,30), RGB16(18,66,50), RGB16(6,22,18), RGB16(96,200,160),
    RGB16(232,246,238), RGB16(120,150,138), RGB16(80,225,165), RGB16(250,190,70),
    RGB16(34,104,80), RGB16(8,26,22), RGB16(44,150,112), 0xFFFF,
    RGB16(240,90,80), RGB16(90,160,240), 0xFFFF, 0x0000 },
  { RGB16(216,226,222), RGB16(240,246,242), RGB16(24,54,46), RGB16(20,90,70),
    RGB16(10,30,26), RGB16(80,104,96), RGB16(0,130,94), RGB16(180,110,0),
    RGB16(170,215,200), RGB16(250,252,250), RGB16(0,120,88), 0xFFFF,
    RGB16(200,40,40), RGB16(30,90,190), 0xFFFF, 0x0000 }
};

static const Theme *TH = &THEMES[0];
static uint16_t FB[LX_W * LX_H];

/* ---------------- framebuffer primitives ---------------- */
static void px(int x, int y, uint16_t c)
{
  if ((unsigned)x < LX_W && (unsigned)y < LX_H) FB[y * LX_W + x] = c;
}

static void fb_fill(int x, int y, int w, int h, uint16_t c)
{
  int yy;
  int x0 = x < 0 ? 0 : x, y0 = y < 0 ? 0 : y;
  int x1 = x + w > LX_W ? LX_W : x + w, y1 = y + h > LX_H ? LX_H : y + h;
  if (x1 <= x0 || y1 <= y0) return;
  for (yy = y0; yy < y1; yy++)
    lx_memset16(FB + yy * LX_W + x0, c, (size_t)(x1 - x0));
}

static void fb_frame(int x, int y, int w, int h, uint16_t c)
{
  fb_fill(x, y, w, 1, c);
  fb_fill(x, y + h - 1, w, 1, c);
  fb_fill(x, y, 1, h, c);
  fb_fill(x + w - 1, y, 1, h, c);
}

static void fb_clear(uint16_t c)
{
  lx_memset16(FB, c, (size_t)(LX_W * LX_H));
}

static void fb_text(int x, int y, const char *s, uint16_t c, int scale)
{
#ifdef LX_HOST
  const char *s0 = s;
#endif
  int cx = x;
  for (; *s; s++) {
    unsigned char ch = (unsigned char)*s;
    if (ch >= 32 && ch < 127) {
      const unsigned char *g = lx_font[ch - 32];
      int col, row;
      for (col = 0; col < 5; col++) {
        unsigned char bits = g[col];
        for (row = 0; row < 7; row++) {
          if (bits & (1 << row)) {
            if (scale <= 1) px(cx + col, y + row, c);
            else fb_fill(cx + col * scale, y + row * scale, scale, scale, c);
          }
        }
      }
    }
    cx += 6 * scale;
  }
#ifdef LX_HOST
  gui_note_text(x, y, s0);
#endif
}

static int fb_text_w(const char *s, int scale)
{
  return (int)lx_strlen(s) * 6 * scale;
}

static void fb_text_fit(int x, int y, int maxw, const char *s, uint16_t c, int scale)
{
  int n = 0;
  char tmp[80];
  int lim = maxw / (6 * scale);
  if (lim < 0) lim = 0;
  while (s[n] && n < lim && n < (int)sizeof(tmp) - 1) { tmp[n] = s[n]; n++; }
  tmp[n] = 0;
  fb_text(x, y, tmp, c, scale);
}

/* ---------------- input ---------------- */
static unsigned char kdown[LXK_COUNT], kprev[LXK_COUNT];
static int tp_x, tp_y, tp_prev;
static int tp_has;

static int key_char(int k, int shift, int ctrl)
{
  if (k >= LXK_A && k <= LXK_Z) return 'a' + (k - LXK_A) - (shift ? 32 : 0);
  if (k >= LXK_0 && k <= LXK_9) return '0' + (k - LXK_0);
  if (k == LXK_SPACE) return ' ';
  if (ctrl) {
    switch (k) {
      case LXK_D: return '>';
      case LXK_H: return '<';
      case LXK_P: return '|';
      case LXK_A: return '&';
      case LXK_E: return '=';
      case LXK_M: return '#';
      case LXK_Q: return '\'';
      case LXK_Z: return '$';
      default: break;
    }
  }
  switch (k) {
    case LXK_DOT: return shift ? ':' : '.';
    case LXK_PLUS: return shift ? ';' : '+';
    case LXK_MINUS: return shift ? '_' : '-';
    case LXK_MUL: return shift ? '?' : '*';
    case LXK_DIV: return shift ? '\\' : '/';
    default: break;
  }
  return 0;
}

/* ---------------- apps and windows ---------------- */
enum { AW_NONE = 0, AW_TERM, AW_FILES, AW_EDITOR, AW_CALC, AW_SNAKE, AW_ABOUT };
#define MAXWIN 5
#define GW 18
#define GH 12
#define CELL 10
#define MAXICONS 6
#define MAXBODY (GW * GH)

typedef struct {
  int used, type, x, y, w, h, z;
  /* terminal */
  Term term;
  /* files */
  int cwd, sel;
  /* editor */
  int node, cursor, dirty, saved;
  /* calculator */
  char input[48];
  long result;
  int err;
  /* snake */
  int sn_run, sn_over, sn_pause, sn_len, sn_score, sn_best, sn_dir, sn_food, sn_next;
  int sn_body[MAXBODY];
  /* about */
  int status;
} Win;

static Win W[MAXWIN];
static int g_focus = -1;
static int g_z;

/* boot state */
enum { ST_POST = 0, ST_BOOTLOG, ST_DESKTOP };
static int g_state = ST_POST;
static int g_frame = 0;
static uint32_t g_now, g_boot_t0;
static int g_post_len = 1400;
static int g_boot_loaded = 0;
static int g_quit = 0, g_exit_code = 0;
static int g_theme = 0;
static int g_icon_sel = 0;
static int g_last_icon = -1;
static uint32_t g_last_icon_ms = 0;
static uint32_t g_rng = 12345;

static int just(int k) { return kdown[k] && !kprev[k]; }

static int find_window(int type)
{
  int i;
  for (i = 0; i < MAXWIN; i++) if (W[i].used && W[i].type == type) return i;
  return -1;
}

static void snake_reset(Win *w);

static Win *open_app(int type)
{
  int i, slot = -1;
  i = find_window(type);
  if (i >= 0) {
    slot = i;
    W[slot].z = ++g_z;
    g_focus = slot;
    return &W[slot];
  }
  for (i = 0; i < MAXWIN; i++) if (!W[i].used) { slot = i; break; }
  if (slot < 0) {
    slot = 0;
    for (i = 1; i < MAXWIN; i++) if (W[i].used && W[i].z < W[slot].z) slot = i;
  }
  {
    Win *w = &W[slot];
    {
      unsigned char *p = (unsigned char *)w;
      unsigned int n = sizeof(Win);
      while (n--) *p++ = 0;
    }
    w->used = 1;
    w->type = type;
    w->z = ++g_z;
    w->node = -1;
    switch (type) {
      case AW_TERM:  w->x = 8;  w->y = 22; w->w = 304; w->h = 196; term_init(&w->term); g_boot_loaded = 1; break;
      case AW_FILES: w->x = 14; w->y = 26; w->w = 196; w->h = 180; w->cwd = fs_resolve(0, "/home/user"); break;
      case AW_EDITOR: w->x = 56; w->y = 28; w->w = 250; w->h = 178; break;
      case AW_CALC:  w->x = 76; w->y = 36; w->w = 214; w->h = 150; break;
      case AW_SNAKE: w->x = 46; w->y = 20; w->w = 228; w->h = 196; snake_reset(w); break;
      case AW_ABOUT: w->x = 36; w->y = 26; w->w = 248; w->h = 186; break;
      default: break;
    }
    g_focus = slot;
    return w;
  }
}

static Win *focused(void)
{
  if (g_focus >= 0 && g_focus < MAXWIN && W[g_focus].used) return &W[g_focus];
  return 0;
}

static void close_window(int i)
{
  if (i < 0 || i >= MAXWIN || !W[i].used) return;
  if (W[i].type == AW_EDITOR) fs_save();
  W[i].used = 0;
  if (W[g_focus].used == 0 || g_focus == i) {
    int best = -1, bz = -1, k;
    for (k = 0; k < MAXWIN; k++) if (W[k].used && W[k].z > bz) { bz = W[k].z; best = k; }
    g_focus = best;
  }
}

static void cycle_focus(void)
{
  int order[MAXWIN], n = 0, i, j, cur = -1;
  for (i = 0; i < MAXWIN; i++) if (W[i].used) order[n++] = i;
  for (i = 1; i < n; i++) {
    int v = order[i]; j = i - 1;
    while (j >= 0 && W[order[j]].z < W[v].z) { order[j + 1] = order[j]; j--; }
    order[j + 1] = v;
  }
  for (i = 0; i < n; i++) if (order[i] == g_focus) cur = i;
  if (cur < 0) { if (n > 0) { g_focus = order[0]; W[g_focus].z = ++g_z; } }
  else if (cur + 1 < n) { g_focus = order[cur + 1]; W[g_focus].z = ++g_z; }
  else g_focus = -1;
}

/* ---------------- editor helpers ---------------- */
static int ed_reserve(int idx, int need)
{
  int nc;
  char *p;
  if (need + 1 <= g_fs[idx].cap) return 1;
  nc = g_fs[idx].cap ? g_fs[idx].cap * 2 : 128;
  while (nc < need + 1) nc *= 2;
  p = (char *)malloc((size_t)nc);
  if (!p) return 0;
  if (g_fs[idx].size > 0) lx_memcpy(p, g_fs[idx].data, (size_t)g_fs[idx].size);
  if (g_fs[idx].data) free(g_fs[idx].data);
  g_fs[idx].data = p;
  g_fs[idx].cap = nc;
  return 1;
}

static void ed_insert(Win *w, int pos, char c)
{
  int idx = w->node;
  if (idx < 0 || g_fs[idx].size >= FS_MAX_FILE) return;
  if (!ed_reserve(idx, g_fs[idx].size + 1)) return;
  if (pos > g_fs[idx].size) pos = g_fs[idx].size;
  if (pos < 0) pos = 0;
  {
    int i;
    for (i = g_fs[idx].size; i > pos; i--) g_fs[idx].data[i] = g_fs[idx].data[i - 1];
    g_fs[idx].data[pos] = c;
    g_fs[idx].size++;
    g_fs[idx].data[g_fs[idx].size] = 0;
  }
  w->cursor = pos + 1;
  w->dirty = 1;
}

static void ed_backspace(Win *w)
{
  int idx = w->node, i;
  if (idx < 0 || w->cursor <= 0 || g_fs[idx].size == 0) return;
  for (i = w->cursor - 1; i < g_fs[idx].size - 1; i++) g_fs[idx].data[i] = g_fs[idx].data[i + 1];
  g_fs[idx].size--;
  g_fs[idx].data[g_fs[idx].size] = 0;
  w->cursor--;
  w->dirty = 1;
}

static void ed_del(Win *w)
{
  int idx = w->node, i;
  if (idx < 0 || w->cursor >= g_fs[idx].size) return;
  for (i = w->cursor; i < g_fs[idx].size - 1; i++) g_fs[idx].data[i] = g_fs[idx].data[i + 1];
  g_fs[idx].size--;
  g_fs[idx].data[g_fs[idx].size] = 0;
  w->dirty = 1;
}

static int open_editor_path(const char *path, int cwd)
{
  int idx = fs_resolve(cwd, path);
  if (idx < 0) {
    /* create new file in the parent directory */
    char par[96], base[FS_NAME_MAX];
    int i, slash = -1, pidx, r;
    for (i = 0; path[i]; i++) if (path[i] == '/') slash = i;
    if (slash < 0) { par[0] = 0; lx_strlcpy(base, path, sizeof(base)); }
    else if (slash == 0) { lx_strlcpy(par, "/", sizeof(par)); lx_strlcpy(base, path + 1, sizeof(base)); }
    else {
      for (i = 0; i < slash && i < (int)sizeof(par) - 1; i++) par[i] = path[i];
      par[i] = 0;
      lx_strlcpy(base, path + slash + 1, sizeof(base));
    }
    pidx = fs_resolve(cwd, par[0] ? par : ".");
    if (pidx < 0 || !g_fs[pidx].isdir) return -1;
    r = fs_mkfile(pidx, base, "", 0);
    if (r < 0) return -1;
    idx = r;
  }
  if (g_fs[idx].isdir) return -1;
  {
    Win *w = open_app(AW_EDITOR);
    w->node = idx;
    w->cursor = g_fs[idx].size;
    w->dirty = 0;
    w->saved = 1;
  }
  return 0;
}

/* ---------------- snake ---------------- */
static int sn_rand(int n)
{
  g_rng = g_rng * 1103515245u + 12345u;
  return (int)((g_rng >> 16) % (unsigned)n);
}

static void snake_reset(Win *w)
{
  int i;
  w->sn_len = 4;
  w->sn_score = 0;
  w->sn_dir = 1; /* 0 up, 1 right, 2 down, 3 left */
  w->sn_run = 1;
  w->sn_over = 0;
  w->sn_pause = 0;
  for (i = 0; i < 4; i++) w->sn_body[i] = 6 * GW + (8 - i);
  w->sn_food = 2 * GW + 3;
  w->sn_next = (int)g_now + 200;
}

static int snake_hits(Win *w, int cell, int ignore_tail)
{
  int i, lim = w->sn_len - (ignore_tail ? 1 : 0);
  for (i = 0; i < lim; i++) if (w->sn_body[i] == cell) return 1;
  return 0;
}

static void snake_step(Win *w)
{
  int head = w->sn_body[0];
  int hx = head % GW, hy = head / GW;
  int nx = hx, ny = hy, i;
  switch (w->sn_dir) {
    case 0: ny--; break;
    case 1: nx++; break;
    case 2: ny++; break;
    default: nx--; break;
  }
  if (nx < 0 || nx >= GW || ny < 0 || ny >= GH) { w->sn_over = 1; w->sn_run = 0; return; }
  {
    int cell = ny * GW + nx;
    if (snake_hits(w, cell, 1)) { w->sn_over = 1; w->sn_run = 0; return; }
    if (cell == w->sn_food) {
      if (w->sn_len < MAXBODY) w->sn_len++;
      w->sn_score += 10;
      if (w->sn_score > w->sn_best) w->sn_best = w->sn_score;
      {
        int tries = 0, f;
        do { f = sn_rand(GW * GH); tries++; } while (snake_hits(w, f, 0) && tries < 500);
        w->sn_food = f;
      }
    }
    for (i = w->sn_len - 1; i > 0; i--) w->sn_body[i] = w->sn_body[i - 1];
    w->sn_body[0] = cell;
  }
  {
    int interval = 180 - w->sn_score / 5;
    if (interval < 70) interval = 70;
    w->sn_next = (int)g_now + interval;
  }
}

/* ---------------- calculator ---------------- */
static const char *c_p;
static int c_err;
static long c_expr(void);

static void c_skip(void) { while (*c_p == ' ') c_p++; }

static long c_factor(void)
{
  long v = 0;
  c_skip();
  if (*c_p == '-') { c_p++; return -c_factor(); }
  if (*c_p == '+') { c_p++; return c_factor(); }
  if (*c_p == '(') {
    c_p++;
    v = c_expr();
    c_skip();
    if (*c_p == ')') c_p++; else c_err = 1;
    return v;
  }
  if (*c_p < '0' || *c_p > '9') { c_err = 1; return 0; }
  while (*c_p >= '0' && *c_p <= '9') { v = v * 10 + (*c_p - '0'); c_p++; }
  return v;
}

static long c_term(void)
{
  long v = c_factor();
  for (;;) {
    c_skip();
    if (*c_p == '*') { c_p++; v = v * c_factor(); }
    else if (*c_p == '/') { long d; c_p++; d = c_factor(); if (d == 0) { c_err = 1; return 0; } v = v / d; }
    else if (*c_p == '%') { long d; c_p++; d = c_factor(); if (d == 0) { c_err = 1; return 0; } v = v % d; }
    else break;
  }
  return v;
}

static long c_expr(void)
{
  long v = c_term();
  for (;;) {
    c_skip();
    if (*c_p == '+') { c_p++; v = v + c_term(); }
    else if (*c_p == '-') { c_p++; v = v - c_term(); }
    else break;
  }
  return v;
}

static int calc_eval(const char *s, long *out)
{
  c_p = s; c_err = 0;
  *out = c_expr();
  c_skip();
  if (*c_p != 0) c_err = 1;
  return c_err ? 0 : 1;
}

/* ---------------- menus and desktop ---------------- */
static const char *ICON_NAMES[MAXICONS] = { "Files", "Terminal", "Editor", "Calc", "Snake", "About" };
static const int ICON_TYPE[MAXICONS] = { AW_FILES, AW_TERM, AW_EDITOR, AW_CALC, AW_SNAKE, AW_ABOUT };
static const char *ICON_GLYPH[MAXICONS] = { "F", ">_", "E", "=", "S", "i" };

static void icon_rect(int i, int *x, int *y, int *w, int *h)
{
  int col = i % 3, row = i / 3;
  *x = 12 + col * 78;
  *y = 26 + row * 58;
  *w = 66;
  *h = 48;
}

static int quick_get(void)
{
  int idx = fs_resolve(0, "/etc/lunix.conf");
  const char *s;
  int i;
  if (idx < 0 || g_fs[idx].isdir) return 0;
  s = g_fs[idx].data ? g_fs[idx].data : "";
  for (i = 0; s[i]; i++) {
    if (lx_strncmp(s + i, "quickboot=1", 11) == 0) return 1;
  }
  return 0;
}

static void quick_set(int on)
{
  int idx = fs_resolve(0, "/etc");
  static const char q1[] = "quickboot=1\n";
  static const char q0[] = "quickboot=0\n";
  if (idx < 0) return;
  fs_mkfile(idx, "lunix.conf", on ? q1 : q0, on ? 12 : 12);
}

static char *title_of(Win *w, char *buf, int n)
{
  char path[96];
  switch (w->type) {
    case AW_TERM:
      fs_path(w->term.cwd, path, sizeof(path));
      lx_snprintf(buf, n, "Terminal - %s", path);
      break;
    case AW_FILES: {
      int f = 0, d = 0;
      fs_count(&f, &d);
      fs_path(w->cwd, path, sizeof(path));
      lx_snprintf(buf, n, "Files - %s", path);
      break;
    }
    case AW_EDITOR:
      lx_snprintf(buf, n, "Edit: %s%s", w->node >= 0 ? fs_base(w->node) : "?", w->dirty ? " *" : "");
      break;
    case AW_CALC: lx_strlcpy(buf, "Calculator", n); break;
    case AW_SNAKE: lx_strlcpy(buf, "Snake", n); break;
    case AW_ABOUT: lx_strlcpy(buf, "About Lunix", n); break;
    default: lx_strlcpy(buf, "Window", n); break;
  }
  return buf;
}

/* ---------------- app input handlers ---------------- */
static void term_handle(Win *w, int shift, int ctrl)
{
  Term *t = &w->term;
  int k, c;
  for (k = 1; k < LXK_COUNT; k++) {
    if (!just(k)) continue;
    if (k == LXK_BACKSPACE) {
      if (t->inputlen > 0) t->input[--t->inputlen] = 0;
    } else if (k == LXK_ENTER) {
      char shown[TERM_COLS + 16];
      int action;
      if (t->inputlen == 0) { term_push(t, "lunix$ "); continue; }
      lx_snprintf(shown, sizeof(shown), "lunix$ %s", t->input);
      term_push(t, shown);
      action = term_run(t, t->input);
      t->inputlen = 0;
      t->input[0] = 0;
      if (action == LXACT_EDITOR) {
        if (open_editor_path(g_action_arg, t->cwd) != 0) term_push(t, "edit: cannot open file");
      } else if (action == LXACT_SNAKE || action == LXACT_CALC || action == LXACT_FILES || action == LXACT_ABOUT) {
        open_app(action == LXACT_SNAKE ? AW_SNAKE : action == LXACT_CALC ? AW_CALC : action == LXACT_FILES ? AW_FILES : AW_ABOUT);
      } else if (action == LXACT_REBOOT) {
        g_quit = 1; g_exit_code = 1;
      } else if (action == LXACT_POWEROFF) {
        g_quit = 1; g_exit_code = 0;
      }
    } else if (k == LXK_UP || k == LXK_DOWN) {
      int lo = t->nhist > 8 ? t->nhist - 8 : 0;
      if (t->nhist > 0) {
        if (k == LXK_UP) {
          if (t->histpos > lo) t->histpos--;
        } else {
          if (t->histpos < t->nhist - 1) t->histpos++;
        }
        if (t->histpos >= lo && t->histpos < t->nhist) {
          lx_strlcpy(t->input, t->hist[t->histpos % 8], TERM_COLS);
          t->inputlen = (int)lx_strlen(t->input);
        } else if (k == LXK_DOWN && t->histpos >= t->nhist) {
          t->input[0] = 0; t->inputlen = 0;
        }
      }
    } else if (k == LXK_CTRL && ctrl) {
      /* CTRL+U clears the input line */
      if (just(LXK_U)) { t->input[0] = 0; t->inputlen = 0; }
    } else {
      c = key_char(k, shift, ctrl);
      if (c && t->inputlen < TERM_COLS - 2) {
        t->input[t->inputlen++] = (char)c;
        t->input[t->inputlen] = 0;
      }
    }
  }
}

static int files_ids(int cwd, int *ids, int max)
{
  int i, n = 0;
  for (i = 1; i < FS_MAX_NODES && n < max; i++) {
    if (g_fs[i].used && g_fs[i].parent == cwd) ids[n++] = i;
  }
  for (i = 1; i < n; i++) {
    int v = ids[i], j = i - 1;
    while (j >= 0) {
      int a = ids[j], cmp;
      if (g_fs[a].isdir != g_fs[v].isdir) cmp = g_fs[a].isdir ? -1 : 1;
      else cmp = lx_strcmp(g_fs[a].name, g_fs[v].name);
      if (cmp <= 0) break;
      ids[j + 1] = ids[j];
      j--;
    }
    ids[j + 1] = v;
  }
  return n;
}

static void files_open_sel(Win *w, int *ids, int n)
{
  int id;
  if (w->sel < 0 || w->sel >= n) return;
  id = ids[w->sel];
  if (g_fs[id].isdir) {
    w->cwd = id;
    w->sel = 0;
  } else {
    if (open_editor_path(fs_base(id), w->cwd) != 0) {
      /* file name may collide when resolved relative to cwd: found already, so open directly */
      Win *e = open_app(AW_EDITOR);
      e->node = id;
      e->cursor = g_fs[id].size;
      e->dirty = 0;
    }
  }
}

static void files_handle(Win *w)
{
  int ids[FS_MAX_NODES];
  int n = files_ids(w->cwd, ids, FS_MAX_NODES);
  if (w->sel >= n) w->sel = n > 0 ? n - 1 : 0;
  if (just(LXK_UP) && w->sel > 0) w->sel--;
  if (just(LXK_DOWN) && w->sel + 1 < n) w->sel++;
  if (just(LXK_ENTER)) files_open_sel(w, ids, n);
  if (just(LXK_BACKSPACE) || just(LXK_LEFT)) {
    if (w->cwd > 0 && g_fs[w->cwd].parent >= 0) {
      w->cwd = g_fs[w->cwd].parent;
      w->sel = 0;
    }
  }
}

static void editor_handle(Win *w, int shift, int ctrl)
{
  int k, c;
  if (w->node < 0) return;
  if (w->cursor > g_fs[w->node].size) w->cursor = g_fs[w->node].size;
  for (k = 1; k < LXK_COUNT; k++) {
    if (!just(k)) continue;
    if (k == LXK_LEFT) { if (w->cursor > 0) w->cursor--; }
    else if (k == LXK_RIGHT) { if (w->cursor < g_fs[w->node].size) w->cursor++; }
    else if (k == LXK_BACKSPACE) ed_backspace(w);
    else if (k == LXK_DEL) ed_del(w);
    else if (k == LXK_ENTER) ed_insert(w, w->cursor, '\n');
    else {
      c = key_char(k, shift, ctrl);
      if (c) ed_insert(w, w->cursor, (char)c);
    }
  }
}

static void calc_handle(Win *w, int shift)
{
  int k;
  size_t len;
  for (k = 1; k < LXK_COUNT; k++) {
    char c = 0;
    if (!just(k)) continue;
    len = lx_strlen(w->input);
    if (k == LXK_BACKSPACE) {
      if (len > 0) w->input[len - 1] = 0;
      continue;
    }
    if (k == LXK_ENTER) {
      w->err = !calc_eval(w->input, &w->result);
      continue;
    }
    if (k >= LXK_0 && k <= LXK_9) {
      if (shift && k == LXK_9) c = '(';
      else if (shift && k == LXK_0) c = ')';
      else c = (char)('0' + (k - LXK_0));
    }
    else if (k == LXK_PLUS) c = '+';
    else if (k == LXK_MINUS) c = '-';
    else if (k == LXK_MUL) c = '*';
    else if (k == LXK_DIV) c = '/';
    if (c && len < sizeof(w->input) - 1) {
      w->input[len] = c;
      w->input[len + 1] = 0;
    }
  }
}

static void snake_handle(Win *w)
{
  if (just(LXK_UP) && w->sn_dir != 2) w->sn_dir = 0;
  if (just(LXK_RIGHT) && w->sn_dir != 3) w->sn_dir = 1;
  if (just(LXK_DOWN) && w->sn_dir != 0) w->sn_dir = 2;
  if (just(LXK_LEFT) && w->sn_dir != 1) w->sn_dir = 3;
  if (just(LXK_R)) { int best = w->sn_best; snake_reset(w); w->sn_best = best; }
  if (just(LXK_SPACE)) {
    if (w->sn_over) { int best = w->sn_best; snake_reset(w); w->sn_best = best; }
    else w->sn_pause = !w->sn_pause;
  }
  if (w->sn_run && !w->sn_pause && !w->sn_over && (int)g_now >= w->sn_next) snake_step(w);
}

static void about_handle(Win *w)
{
  if (just(LXK_T)) {
    g_theme = g_theme ? 0 : 1;
    TH = &THEMES[g_theme];
    w->status = 1;
  }
  if (just(LXK_Q)) {
    quick_set(quick_get() ? 0 : 1);
    w->status = 2;
  }
  if (just(LXK_S)) {
    w->status = fs_save() == 0 ? 3 : 4;
  }
}

/* ---------------- drawing: boot ---------------- */
static void draw_post(void)
{
  int elapsed = (int)(g_now - g_boot_t0);
  int pct = elapsed * 100 / g_post_len;
  int i, bar;
  if (pct > 100) pct = 100;
  fb_clear(RGB16(4, 14, 12));
  /* logo box */
  fb_fill(96, 26, 128, 42, RGB16(10, 40, 32));
  fb_frame(96, 26, 128, 42, TH->accent);
  fb_text(112, 34, "LUNIX", TH->accent, 3);
  fb_text(196, 50, "4.0", TH->accent2, 2);
  fb_text(88, 76, "Steel Tux - native edition", TH->text, 1);
  fb_text(88, 86, "C + ARM assembly for TI-Nspire", TH->dim, 1);
  /* POST lines */
  for (i = 0; i < 5; i++) {
    static const char *lines[5] = {
      "CPU: ARM native core ........ OK",
      "Memory: flat native buffers .. OK",
      "Display: 320x240 RGB565 ...... OK",
      "Storage: lunix.fs ............ OK",
      "Input: keypad + touchpad ..... OK"
    };
    if (pct >= 12 + i * 17) fb_text(40, 104 + i * 10, lines[i], TH->text, 1);
  }
  /* progress bar */
  fb_frame(40, 162, 240, 10, TH->edge);
  bar = (236 * pct) / 100;
  if (bar > 0) fb_fill(42, 164, bar, 6, TH->accent);
  {
    char buf[32];
    lx_snprintf(buf, sizeof(buf), "POST %d%%", pct);
    fb_text(134, 176, buf, TH->dim, 1);
  }
  fb_text(56, 204, "Press any key to skip POST", TH->dim, 1);
}

static void draw_bootlog(void)
{
  static const char *lines[7] = {
    "Lunix 4.0.0-lunix booting",
    "kernel: native C + ARM assembly",
    "fb0: 320x240 RGB565 framebuffer",
    "input: keypad + touchpad",
    "lsh: ready",
    "fs: loading /etc/motd",
    "starting desktop..."
  };
  int elapsed = (int)(g_now - g_boot_t0);
  int show = elapsed / 70;
  int i;
  if (show > 7) show = 7;
  fb_clear(RGB16(2, 8, 6));
  for (i = 0; i < show; i++) {
    fb_text(10, 12 + i * 12, lines[i], i == 0 ? TH->accent : TH->text, 1);
    if (i == 5) {
      int idx = fs_resolve(0, "/etc/motd");
      if (idx >= 0 && !g_fs[idx].isdir && g_fs[idx].size > 0) {
        char first[44];
        int n = 0;
        while (n < 43 && n < g_fs[idx].size && g_fs[idx].data[n] != '\n') { first[n] = g_fs[idx].data[n]; n++; }
        first[n] = 0;
        fb_text(22, 12 + 6 * 12, first, TH->dim, 1);
      }
    }
  }
  fb_text(10, 222, "lunix 4.0 native", TH->dim, 1);
}

/* ---------------- drawing: desktop and windows ---------------- */
static void draw_wallpaper(void)
{
  int y;
  int mid = 70;
  for (y = 0; y < LX_H; y++) {
    uint16_t c;
    if (y < mid) c = TH->bg0;
    else if (y < 160) c = TH->bg1;
    else c = TH->bg0;
    lx_memset16(FB + y * LX_W, c, LX_W);
  }
}

static void draw_icon(int i)
{
  int x, y, w, h;
  icon_rect(i, &x, &y, &w, &h);
  int sel = (g_icon_sel == i && g_focus < 0);
  int bx = x + (w - 30) / 2;
  int by = y + 4;
  fb_fill(bx, by, 30, 26, sel ? TH->sel : TH->panel);
  fb_frame(bx, by, 30, 26, sel ? TH->accent2 : TH->accent);
  fb_text(bx + 6, by + 8, ICON_GLYPH[i], sel ? TH->accent2 : TH->accent, 1);
  {
    int lw = fb_text_w(ICON_NAMES[i], 1);
    fb_text(x + (w - lw) / 2, y + 34, ICON_NAMES[i], TH->text, 1);
  }
}

static void draw_panel(void)
{
  char buf[64];
  int up = (int)(g_now / 1000);
  fb_fill(0, 224, LX_W, 16, TH->panel);
  fb_fill(0, 224, LX_W, 1, TH->edge);
  fb_text(6, 229, "Lunix 4.0", TH->accent, 1);
  lx_snprintf(buf, sizeof(buf), "up %02d:%02d:%02d", up / 3600, (up / 60) % 60, up % 60);
  fb_text(244, 229, buf, TH->text, 1);
}

static void draw_pointer(void)
{
  if (!tp_has) return;
  /* arrow pointer */
  int x = tp_x, y = tp_y;
  px(x, y, TH->white); px(x, y + 1, TH->white); px(x, y + 2, TH->white); px(x, y + 3, TH->white);
  px(x, y + 4, TH->white); px(x, y + 5, TH->white); px(x + 1, y + 1, TH->white);
  px(x + 1, y + 2, TH->white); px(x + 1, y + 3, TH->white); px(x + 1, y + 4, TH->white);
  px(x + 2, y + 2, TH->white); px(x + 2, y + 3, TH->white); px(x + 3, y + 4, TH->white);
  px(x + 3, y + 5, TH->white); px(x + 4, y + 5, TH->white); px(x + 4, y + 6, TH->white);
  px(x + 5, y + 6, TH->white);
}

static void draw_win_frame(Win *w)
{
  char title[80];
  int focus = (focused() == w);
  title_of(w, title, sizeof(title));
  fb_fill(w->x, w->y, w->w, w->h, TH->winbg);
  fb_fill(w->x, w->y, w->w, 14, TH->titlebg);
  if (focus) fb_fill(w->x, w->y, 3, 14, TH->accent2);
  fb_text_fit(w->x + 6, w->y + 4, w->w - 24, title, TH->titlefg, 1);
  /* close box */
  fb_fill(w->x + w->w - 13, w->y + 3, 9, 8, TH->red);
  fb_text(w->x + w->w - 12, w->y + 4, "x", TH->white, 1);
  fb_frame(w->x, w->y, w->w, w->h, focus ? TH->edge : TH->dim);
}

static void draw_term_content(Win *w)
{
  Term *t = &w->term;
  int x0 = w->x + 4, y0 = w->y + 18;
  int cols = (w->w - 8) / 6;
  int rows = (w->h - 22) / 8;
  int i, k, total = 0, first, row = 0, prompt_len = 6;
  char prompt[] = "lunix$ ";
  if (cols < 8) cols = 8;
  if (rows < 2) rows = 2;
  /* count wrapped rows including input row */
  for (i = 0; i < t->count; i++) {
    int len = (int)lx_strlen(t->lines[(t->head + i) % TERM_LINES]);
    total += (len == 0) ? 1 : (len + cols - 1) / cols;
  }
  total += (prompt_len + t->inputlen + cols - 1) / cols;
  first = total > rows ? total - rows : 0;
  for (i = 0; i < t->count; i++) {
    const char *s = t->lines[(t->head + i) % TERM_LINES];
    int len = (int)lx_strlen(s), off = 0;
    do {
      int chunk = len - off;
      char tmp[TERM_COLS + 1];
      int n;
      if (chunk > cols) chunk = cols;
      if (row >= first) {
        n = chunk;
        if (n > 0) lx_memcpy(tmp, s + off, (size_t)n);
        tmp[n] = 0;
        fb_text(x0, y0 + (row - first) * 8, tmp, TH->text, 1);
      }
      off += chunk;
      row++;
    } while (off < len);
  }
  /* input row with prompt */
  {
    char seg[TERM_COLS + 16];
    int len = prompt_len + t->inputlen;
    int off = 0, r = row;
    for (k = 0; k < len; k++) seg[k] = k < prompt_len ? prompt[k] : t->input[k - prompt_len];
    seg[len] = 0;
    while (off < len) {
      int n = len - off;
      char chunk[TERM_COLS + 1];
      if (n > cols) n = cols;
      lx_memcpy(chunk, seg + off, (size_t)n);
      chunk[n] = 0;
      if (r >= first && r < first + rows) fb_text(x0, y0 + (r - first) * 8, chunk, TH->accent, 1);
      off += n;
      r++;
    }
    {
      int crow = row + len / cols;
      int ccol = len % cols;
      if (crow >= first && crow < first + rows) fb_fill(x0 + ccol * 6, y0 + (crow - first) * 8 + 7, 5, 1, TH->accent2);
    }
  }
}

static void draw_files_content(Win *w)
{
  int ids[FS_MAX_NODES];
  int n = files_ids(w->cwd, ids, FS_MAX_NODES);
  int x0 = w->x + 4, y0 = w->y + 18;
  int rows = (w->h - 24) / 9;
  int first = 0, i;
  if (rows < 1) rows = 1;
  if (w->sel >= rows) first = w->sel - rows + 1;
  for (i = first; i < n && i < first + rows; i++) {
    int id = ids[i], y = y0 + (i - first) * 9;
    char line[80];
    if (i == w->sel) fb_fill(x0 - 2, y - 1, w->w - 6, 9, TH->sel);
    if (g_fs[id].isdir) {
      lx_snprintf(line, sizeof(line), "%s/", g_fs[id].name);
    } else {
      int sz = g_fs[id].size;
      char s[16];
      if (sz < 1024) lx_snprintf(s, sizeof(s), "%d", sz);
      else lx_snprintf(s, sizeof(s), "%dK", sz / 1024);
      lx_snprintf(line, sizeof(line), "%s  %s", g_fs[id].name, s);
    }
    fb_text(x0, y, line, i == w->sel ? TH->white : (g_fs[id].isdir ? TH->accent : TH->text), 1);
  }
  if (n == 0) fb_text(x0, y0, "(empty)", TH->dim, 1);
  fb_text(x0, w->y + w->h - 10, "Enter open  Back up  Esc close", TH->dim, 1);
}

static void draw_editor_content(Win *w)
{
  int x0 = w->x + 4, y0 = w->y + 18;
  int cols = (w->w - 8) / 6;
  int rows = (w->h - 24) / 8;
  const char *s = (w->node >= 0 && g_fs[w->node].data) ? g_fs[w->node].data : "";
  int size = w->node >= 0 ? g_fs[w->node].size : 0;
  int cur = w->cursor, cur_row = 0, cur_col = 0;
  int i, row = 0, col = 0, first;
  char line[130];
  if (cols < 4) cols = 4;
  if (rows < 1) rows = 1;
  for (i = 0; i < cur && i < size; i++) {
    if (s[i] == '\n') { cur_row++; cur_col = 0; }
    else {
      cur_col++;
      if (cur_col >= cols) { cur_row++; cur_col = 0; }
    }
  }
  first = cur_row >= rows ? cur_row - rows + 1 : 0;
  for (i = 0; i <= size; i++) {
    char c = i < size ? s[i] : 0;
    if (c == '\n' || c == 0 || col >= cols) {
      if (row >= first && row < first + rows) {
        line[col < 129 ? col : 129] = 0;
        fb_text(x0, y0 + (row - first) * 8, line, TH->text, 1);
      }
      row++;
      col = 0;
      if (c == 0) break;
      if (c == '\n') continue;
    }
    if (col < 129) line[col] = c;
    col++;
  }
  if (cur_row >= first && cur_row < first + rows) {
    int cy = y0 + (cur_row - first) * 8;
    fb_fill(x0 + cur_col * 6, cy + 7, 5, 1, TH->accent2);
  }
  fb_text(x0, w->y + w->h - 10, "Esc saves and closes", TH->dim, 1);
}

static void draw_calc_content(Win *w)
{
  int x0 = w->x + 8, y0 = w->y + 22;
  char line[80];
  fb_text(x0, y0, "Integer calculator", TH->dim, 1);
  fb_text(x0, y0 + 14, ">", TH->accent, 2);
  fb_text(x0 + 18, y0 + 14, w->input, TH->text, 2);
  {
    int cx = x0 + 18 + fb_text_w(w->input, 2);
    fb_fill(cx, y0 + 14, 2, 14, TH->accent2);
  }
  if (w->err) fb_text(x0, y0 + 42, "= error", TH->red, 2);
  else {
    lx_snprintf(line, sizeof(line), "= %ld", w->result);
    fb_text(x0, y0 + 42, line, TH->accent2, 2);
  }
  fb_text(x0, y0 + 72, "digits + - * / % ( )", TH->dim, 1);
  fb_text(x0, y0 + 82, "SHIFT+9=(  SHIFT+0=)", TH->dim, 1);
  fb_text(x0, y0 + 92, "Enter =   Backspace", TH->dim, 1);
}

static void draw_snake_content(Win *w)
{
  int gx = w->x + (w->w - GW * CELL) / 2;
  int gy = w->y + 26;
  int i, x, y;
  char buf[48];
  fb_fill(gx - 2, gy - 2, GW * CELL + 4, GH * CELL + 4, TH->panel);
  fb_frame(gx - 2, gy - 2, GW * CELL + 4, GH * CELL + 4, TH->edge);
  for (y = 0; y < GH; y++) {
    for (x = 0; x < GW; x++) {
      uint16_t c = ((x + y) & 1) ? TH->winbg : TH->panel;
      fb_fill(gx + x * CELL + 1, gy + y * CELL + 1, CELL - 2, CELL - 2, c);
    }
  }
  {
    int fx = w->sn_food % GW, fy = w->sn_food / GW;
    fb_fill(gx + fx * CELL + 2, gy + fy * CELL + 2, CELL - 4, CELL - 4, TH->accent2);
  }
  for (i = w->sn_len - 1; i >= 0; i--) {
    int c = w->sn_body[i];
    int sx = c % GW, sy = c / GW;
    if (i == 0) fb_fill(gx + sx * CELL + 1, gy + sy * CELL + 1, CELL - 2, CELL - 2, TH->accent2);
    else fb_fill(gx + sx * CELL + 2, gy + sy * CELL + 2, CELL - 4, CELL - 4, TH->accent);
  }
  lx_snprintf(buf, sizeof(buf), "Score %d  Best %d", w->sn_score, w->sn_best);
  fb_text(w->x + 6, w->y + 18, buf, TH->text, 1);
  if (w->sn_pause) fb_text(gx + 40, gy + 54, "PAUSED - SPACE", TH->accent2, 1);
  if (w->sn_over) {
    fb_text(gx + 28, gy + 48, "GAME OVER", TH->red, 2);
    fb_text(gx + 30, gy + 68, "SPACE / R = restart", TH->text, 1);
  }
  fb_text(w->x + 6, w->y + w->h - 10, "Arrows move  Space pause  R reset", TH->dim, 1);
}

static void draw_about_content(Win *w)
{
  int x0 = w->x + 8, y0 = w->y + 20;
  char line[80], hw[40];
  int up = (int)(g_now / 1000), files, dirs;
  plat_hw_name(hw, sizeof(hw));
  fs_count(&files, &dirs);
  fb_text(x0, y0, "Lunix " LX_VERSION " (" LX_CODENAME ")", TH->accent, 1);
  fb_text(x0, y0 + 11, "Kernel " LX_KERNEL " native", TH->text, 1);
  lx_snprintf(line, sizeof(line), "Build: C + ARM assembly (.S)");
  fb_text(x0, y0 + 22, line, TH->text, 1);
  lx_snprintf(line, sizeof(line), "Host: %s", hw);
  fb_text(x0, y0 + 33, line, TH->text, 1);
  lx_snprintf(line, sizeof(line), "Uptime: %02d:%02d:%02d", up / 3600, (up / 60) % 60, up % 60);
  fb_text(x0, y0 + 44, line, TH->text, 1);
  lx_snprintf(line, sizeof(line), "Disk: %d B, %d files, %d dirs", fs_used_bytes(), files, dirs);
  fb_text(x0, y0 + 55, line, TH->text, 1);
  fb_text(x0, y0 + 70, "Apps: Terminal Files Editor Calc Snake", TH->dim, 1);
  fb_text(x0, y0 + 81, "Keys: TAB switch  Esc close", TH->dim, 1);
  fb_text(x0, y0 + 92, "T theme   Q quick boot   S save disk", TH->dim, 1);
  {
    char q[40];
    lx_snprintf(q, sizeof(q), "Theme: %s   Quick boot: %s", g_theme ? "light" : "dark", quick_get() ? "ON" : "OFF");
    fb_text(x0, y0 + 108, q, TH->accent2, 1);
  }
  if (w->status == 1) fb_text(x0, y0 + 122, "theme changed", TH->accent, 1);
  else if (w->status == 2) fb_text(x0, y0 + 122, "quick boot saved to /etc/lunix.conf", TH->accent, 1);
  else if (w->status == 3) fb_text(x0, y0 + 122, "disk saved to lunix.fs", TH->accent, 1);
  else if (w->status == 4) fb_text(x0, y0 + 122, "save failed", TH->red, 1);
  else fb_text(x0, y0 + 122, "Lunix 4.0 series name: Steel Tux", TH->dim, 1);
}

static void draw_window(Win *w)
{
  draw_win_frame(w);
  switch (w->type) {
    case AW_TERM: draw_term_content(w); break;
    case AW_FILES: draw_files_content(w); break;
    case AW_EDITOR: draw_editor_content(w); break;
    case AW_CALC: draw_calc_content(w); break;
    case AW_SNAKE: draw_snake_content(w); break;
    case AW_ABOUT: draw_about_content(w); break;
    default: break;
  }
}

static void draw_desktop(void)
{
  int i, j;
  draw_wallpaper();
  for (i = 0; i < MAXICONS; i++) draw_icon(i);
  /* sort windows by z (display order) */
  {
    int order[MAXWIN], n = 0;
    for (i = 0; i < MAXWIN; i++) if (W[i].used) order[n++] = i;
    for (i = 1; i < n; i++) {
      int v = order[i]; j = i - 1;
      while (j >= 0 && W[order[j]].z > W[v].z) { order[j + 1] = order[j]; j--; }
      order[j + 1] = v;
    }
    for (i = 0; i < n; i++) draw_window(&W[order[i]]);
  }
  draw_panel();
  draw_pointer();
}

/* ---------------- desktop input ---------------- */
static int win_at(int x, int y)
{
  int i, best = -1, bz = -1;
  for (i = 0; i < MAXWIN; i++) {
    if (!W[i].used) continue;
    if (x >= W[i].x && x < W[i].x + W[i].w && y >= W[i].y && y < W[i].y + W[i].h) {
      if (W[i].z > bz) { bz = W[i].z; best = i; }
    }
  }
  return best;
}

static void desktop_click(int x, int y, uint32_t now)
{
  int wi = win_at(x, y);
  if (wi >= 0) {
    Win *w = &W[wi];
    /* close box */
    if (x >= w->x + w->w - 13 && x < w->x + w->w - 4 && y >= w->y + 3 && y < w->y + 11) {
      close_window(wi);
      return;
    }
    g_focus = wi;
    w->z = ++g_z;
    if (w->type == AW_FILES) {
      int ids[FS_MAX_NODES];
      int n = files_ids(w->cwd, ids, FS_MAX_NODES);
      int rows = (w->h - 24) / 9;
      int first = w->sel >= rows ? w->sel - rows + 1 : 0;
      int row = (y - (w->y + 18)) / 9;
      int idx = first + row;
      if (row >= 0 && row < rows && idx >= 0 && idx < n) {
        if (w->sel == idx) files_open_sel(w, ids, n);
        else w->sel = idx;
      }
    }
    return;
  }
  /* desktop icons */
  {
    int i, ix, iy, iw, ih;
    for (i = 0; i < MAXICONS; i++) {
      icon_rect(i, &ix, &iy, &iw, &ih);
      if (x >= ix && x < ix + iw && y >= iy && y < iy + ih) {
        if (g_last_icon == i && now - g_last_icon_ms < 500) {
          g_icon_sel = i;
          if (i == 2) open_editor_path("/home/user/readme.txt", 0);
          else open_app(ICON_TYPE[i]);
          g_last_icon = -1;
        } else {
          g_icon_sel = i;
          g_last_icon = i;
          g_last_icon_ms = now;
        }
        return;
      }
    }
  }
}

static void desktop_keys(void)
{
  int i;
  if (just(LXK_LEFT) && g_icon_sel % 3 > 0) g_icon_sel--;
  if (just(LXK_RIGHT) && g_icon_sel % 3 < 2 && g_icon_sel + 1 < MAXICONS) g_icon_sel++;
  if (just(LXK_UP) && g_icon_sel >= 3) g_icon_sel -= 3;
  if (just(LXK_DOWN) && g_icon_sel + 3 < MAXICONS) g_icon_sel += 3;
  if (just(LXK_ENTER)) {
    if (g_icon_sel == 2) open_editor_path("/home/user/readme.txt", 0);
    else open_app(ICON_TYPE[g_icon_sel]);
    return;
  }
  for (i = 1; i <= MAXICONS; i++) {
    if (just(LXK_0 + i)) {
      if (i == 3) open_editor_path("/home/user/readme.txt", 0);
      else open_app(ICON_TYPE[i - 1]);
      return;
    }
  }
}

static void desktop_tick(int shift, int ctrl)
{
  Win *f = focused();
  if (just(LXK_TAB)) { cycle_focus(); return; }
  if (just(LXK_ESC)) {
    if (g_focus >= 0) { close_window(g_focus); return; }
  }
  if (f) {
    switch (f->type) {
      case AW_TERM: term_handle(f, shift, ctrl); break;
      case AW_FILES: files_handle(f); break;
      case AW_EDITOR: editor_handle(f, shift, ctrl); break;
      case AW_CALC: calc_handle(f, shift); break;
      case AW_SNAKE: snake_handle(f); break;
      case AW_ABOUT: about_handle(f); break;
      default: break;
    }
    if (g_focus >= 0 && W[g_focus].used) f = &W[g_focus];
    else f = 0;
  } else {
    desktop_keys();
  }
}

/* ---------------- main loop pieces ---------------- */
static int tp_click_flag = 0;

static void poll_input(void)
{
  int k;
  int pr = 0;
  for (k = 1; k < LXK_COUNT; k++) kdown[k] = plat_key(k) ? 1 : 0;
  tp_has = plat_touchpad(&tp_x, &tp_y, &pr);
  tp_click_flag = tp_has && pr && !tp_prev;
  tp_prev = pr;
}

void lx_begin(void)
{
  int i;
  g_state = ST_POST;
  g_frame = 0;
  g_quit = 0;
  g_exit_code = 0;
  g_focus = -1;
  g_z = 0;
  g_theme = 0;
  TH = &THEMES[0];
  g_icon_sel = 0;
  g_last_icon = -1;
  g_theme = 0;
  for (i = 0; i < MAXWIN; i++) W[i].used = 0;
  for (i = 0; i < LXK_COUNT; i++) { kdown[i] = 0; kprev[i] = 0; }
  tp_prev = 0;
  g_now = plat_uptime_ms();
  g_boot_t0 = g_now;
  g_rng = (uint32_t)(g_now ^ 0x5A17u) | 1u;
  g_post_len = quick_get() ? 450 : 1400;
}

void lx_frame(void)
{
  int shift = plat_shift() ? 1 : 0;
  int ctrl = plat_ctrl() ? 1 : 0;
  int k, any = 0;
  g_now = plat_uptime_ms();
  poll_input();
  for (k = 1; k < LXK_COUNT; k++) if (kdown[k]) any = 1;
  if (g_state == ST_POST) {
    int elapsed = (int)(g_now - g_boot_t0);
    draw_post();
    if (elapsed >= g_post_len || (any && elapsed > 150)) {
      g_state = ST_BOOTLOG;
      g_boot_t0 = g_now;
    }
  } else if (g_state == ST_BOOTLOG) {
    int elapsed = (int)(g_now - g_boot_t0);
    draw_bootlog();
    if (elapsed >= 7 * 70 + 300 || (any && elapsed > 200)) {
      g_state = ST_DESKTOP;
      /* auto-open a terminal on first boot like a shell console */
      if (find_window(AW_TERM) < 0) open_app(AW_TERM);
    }
  } else {
    if (tp_click_flag) desktop_click(tp_x, tp_y, g_now);
    if (!g_quit) desktop_tick(shift, ctrl);
    draw_desktop();
  }
  for (k = 1; k < LXK_COUNT; k++) kprev[k] = kdown[k];
  g_frame++;
}

int lx_exited(void) { return g_quit; }
int lx_exit_code(void) { return g_exit_code; }

int lx_run(void)
{
  int r;
  plat_init();
  fs_init();
  lx_begin();
  while (!g_quit) {
    lx_frame();
    plat_present(FB);
    plat_sleep_ms(12);
  }
  r = g_exit_code;
  fs_save();
  plat_quit();
  return r;
}
