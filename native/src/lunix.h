/* Lunix 4.0 "Steel Tux" - native Ndless edition (C + ARM assembly)
 * Shared header: platform layer, file system, shell and utilities.
 */
#ifndef LUNIX_H
#define LUNIX_H

#include <stdint.h>
#include <stddef.h>

#define LX_VERSION  "4.0"
#define LX_CODENAME "Steel Tux"
#define LX_KERNEL   "4.0.0-lunix"
#define LX_W 320
#define LX_H 240
#define LX_DISK_FILE "lunix.fs"

/* Abstract keys (polled through plat_key). */
enum {
  LXK_ESC = 1, LXK_ENTER, LXK_TAB, LXK_BACKSPACE, LXK_DEL, LXK_SHIFT, LXK_CTRL,
  LXK_UP, LXK_DOWN, LXK_LEFT, LXK_RIGHT, LXK_SPACE, LXK_HOME, LXK_MENU,
  LXK_A, LXK_B, LXK_C, LXK_D, LXK_E, LXK_F, LXK_G, LXK_H, LXK_I, LXK_J, LXK_K,
  LXK_L, LXK_M, LXK_N, LXK_O, LXK_P, LXK_Q, LXK_R, LXK_S, LXK_T, LXK_U, LXK_V,
  LXK_W, LXK_X, LXK_Y, LXK_Z,
  LXK_0, LXK_1, LXK_2, LXK_3, LXK_4, LXK_5, LXK_6, LXK_7, LXK_8, LXK_9,
  LXK_DOT, LXK_PLUS, LXK_MINUS, LXK_MUL, LXK_DIV, LXK_COUNT
};

/* Shell actions returned by term_run() to the GUI. */
enum {
  LXACT_NONE = 0, LXACT_EDITOR, LXACT_SNAKE, LXACT_CALC, LXACT_FILES,
  LXACT_ABOUT, LXACT_SAVE, LXACT_REBOOT, LXACT_POWEROFF
};

/* ---- platform layer (plat_ndless.c or plat_host.c) ---- */
void     plat_init(void);
void     plat_quit(void);
void     plat_present(const uint16_t *fb);
int      plat_key(int k);
int      plat_shift(void);
int      plat_ctrl(void);
int      plat_touchpad(int *x, int *y, int *pressed);
void     plat_sleep_ms(int ms);
uint32_t plat_uptime_ms(void);
int      plat_save_file(const char *name, const void *data, int len);
int      plat_load_file(const char *name, void *data, int cap);
int      plat_file_exists(const char *name);
void     plat_hw_name(char *buf, int n);

/* ---- fast helpers (asm/fast.S on ARM, fast_c.c on the PC build) ---- */
void   lx_memcpy(void *dst, const void *src, size_t n);
void   lx_memset16(void *dst, uint16_t v, size_t count);
size_t lx_strlen(const char *s);

/* ---- crypto and encoding (sha.c) ---- */
void     sha256_hex(const uint8_t *data, size_t len, char out[65]);
void     base64_encode(const uint8_t *data, size_t len, char *out, int cap);
uint32_t crc32_calc(const uint8_t *data, size_t len);
int      lx_hexval(int c);
void     lx_strlcpy(char *dst, const char *src, int n);
int      lx_strcmp(const char *a, const char *b);
int      lx_strncmp(const char *a, const char *b, int n);
int      lx_snprintf(char *out, int cap, const char *fmt, ...);
void     lx_append(char *dst, int cap, const char *s);
void     lx_append_ch(char *dst, int cap, char c);

/* ---- file system (fs.c) ---- */
#define FS_MAX_NODES 96
#define FS_NAME_MAX  24
#define FS_MAX_FILE  (160 * 1024)

typedef struct {
  int used;
  int parent;
  int isdir;
  char name[FS_NAME_MAX];
  char *data;
  int size;
  int cap;
} FsNode;

extern FsNode g_fs[FS_MAX_NODES];

int        fs_init(void);        /* 1 = loaded from real file, 0 = fresh format */
int        fs_format(void);
int        fs_save(void);        /* 0 = ok */
int        fs_child(int dir, const char *name);
int        fs_resolve(int cwd, const char *path);
int        fs_mkdir(int dir, const char *name);
int        fs_remove(int idx);
int        fs_mkfile(int dir, const char *name, const char *data, int len);
int        fs_setdata(int idx, const char *data, int len, int append);
int        fs_rename(int idx, const char *newname);
int        fs_used_bytes(void);
void       fs_count(int *files, int *dirs);
const char *fs_base(int idx);
void       fs_path(int idx, char *out, int n);
const char *fs_err(int code);
#define FS_OK       0
#define FS_ENOENT  -1
#define FS_EEXIST  -2
#define FS_ENOTDIR -3
#define FS_EISDIR  -4
#define FS_EFULL   -5
#define FS_EBUSY   -6
#define FS_ENAME   -7
#define FS_EBIG    -8

/* ---- shell (shell.c) ---- */
#define TERM_LINES 80
#define TERM_COLS  110

typedef struct {
  char lines[TERM_LINES][TERM_COLS];
  int  head;      /* index of oldest line */
  int  count;     /* number of stored lines */
  char input[TERM_COLS];
  int  inputlen;
  int  cwd;
  char hist[8][TERM_COLS];
  int  nhist;
  int  histpos;
} Term;

extern char g_action_arg[64]; /* file argument for LXACT_EDITOR */

void term_init(Term *t);
void term_push(Term *t, const char *s);
int  term_run(Term *t, const char *cmd);
void term_clear(Term *t);

/* ---- GUI (gui.c) ---- */
int  lx_run(void);              /* whole session: 0 = power off, 1 = reboot */
void lx_begin(void);            /* reset state (used by lx_run and host tests) */
void lx_frame(void);            /* one input+draw step, no sleep or present */
int  lx_exited(void);           /* 1 after reboot/poweroff command */
int  lx_exit_code(void);        /* 0 poweroff, 1 reboot */
void gui_note_text(int x, int y, const char *s); /* host tests hook */

#endif
