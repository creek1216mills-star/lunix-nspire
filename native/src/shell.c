/* Lunix native: shell (lsh 4.0) and command set.
 * Commands: help ls cd pwd cat echo mkdir rm cp mv touch wc head tail grep
 * uniq sort sha256sum crc32sum base64 hexdump df date uptime uname whoami free
 * ps ver neofetch tux about edit snake calc files save clear reboot poweroff
 * history true false
 */
#include "lunix.h"
#include <stdlib.h>

char g_action_arg[64];

typedef struct { char *s; int len, cap; } Buf;

static void bput(Buf *b, const char *s, int n)
{
  if (n <= 0) return;
  if (b->len + n + 1 > b->cap) {
    int nc = b->cap ? b->cap : 1024;
    char *p;
    while (nc < b->len + n + 1) nc *= 2;
    p = (char *)malloc((size_t)nc);
    if (!p) return;
    if (b->len > 0) lx_memcpy(p, b->s, (size_t)b->len);
    if (b->s) free(b->s);
    b->s = p;
    b->cap = nc;
  }
  lx_memcpy(b->s + b->len, s, (size_t)n);
  b->len += n;
  b->s[b->len] = 0;
}

static void bputs(Buf *b, const char *s) { bput(b, s, (int)lx_strlen(s)); }
static void bputc(Buf *b, char c) { bput(b, &c, 1); }
static void bputi(Buf *b, int v)
{
  char tmp[24];
  lx_snprintf(tmp, sizeof(tmp), "%d", v);
  bputs(b, tmp);
}

static void out_err(Buf *b, const char *cmd, const char *arg, const char *msg)
{
  bputs(b, "lsh: ");
  if (cmd) { bputs(b, cmd); bputs(b, ": "); }
  if (arg) { bputs(b, arg); bputs(b, ": "); }
  bputs(b, msg);
  bputc(b, '\n');
}

/* ---------- Term buffer ---------- */
static void term_line(Term *t, const char *s, int len)
{
  int idx;
  if (len > TERM_COLS - 1) len = TERM_COLS - 1;
  if (t->count < TERM_LINES) {
    idx = (t->head + t->count) % TERM_LINES;
    t->count++;
  } else {
    idx = t->head;
    t->head = (t->head + 1) % TERM_LINES;
  }
  if (len > 0) lx_memcpy(t->lines[idx], s, (size_t)len);
  t->lines[idx][len] = 0;
}

void term_push(Term *t, const char *s)
{
  int i = 0, start = 0;
  if (!s) return;
  while (s[i]) {
    if (s[i] == '\r') { i++; continue; }
    if (s[i] == '\n') {
      term_line(t, s + start, i - start);
      start = i + 1;
    } else if (i - start >= TERM_COLS - 1) {
      term_line(t, s + start, i - start);
      start = i;
    }
    i++;
  }
  if (i > start) term_line(t, s + start, i - start);
}

void term_clear(Term *t)
{
  t->head = 0;
  t->count = 0;
}

void term_init(Term *t)
{
  t->head = 0; t->count = 0; t->inputlen = 0; t->input[0] = 0;
  t->nhist = 0; t->histpos = 0;
  t->cwd = fs_resolve(0, "/home/user");
  if (t->cwd < 0) t->cwd = 0;
  term_push(t, "Lunix 4.0 (Steel Tux) - native edition");
  term_push(t, "Type 'help' for commands, 'about' for system info.");
}

/* ---------- helpers ---------- */
static void split_path(const char *path, char *parent, int pn, char *base, int bn)
{
  int i, slash = -1;
  for (i = 0; path[i]; i++) if (path[i] == '/') slash = i;
  if (slash < 0) {
    parent[0] = 0;
    lx_strlcpy(base, path, bn);
  } else if (slash == 0) {
    lx_strlcpy(parent, "/", pn);
    lx_strlcpy(base, path + 1, bn);
  } else {
    int n = slash < pn - 1 ? slash : pn - 1;
    int k;
    for (k = 0; k < n; k++) parent[k] = path[k];
    parent[n] = 0;
    lx_strlcpy(base, path + slash + 1, bn);
  }
}

static int open_file(Buf *o, Term *t, const char *cmd, const char *path, int *out_idx)
{
  int idx = fs_resolve(t->cwd, path);
  if (idx < 0) { out_err(o, cmd, path, "no such file or directory"); return 0; }
  if (g_fs[idx].isdir) { out_err(o, cmd, path, "is a directory"); return 0; }
  *out_idx = idx;
  return 1;
}

static const char *data_of(int idx)
{
  return g_fs[idx].data ? g_fs[idx].data : "";
}

static void fmt_size(char *out, int cap, int bytes)
{
  if (bytes < 1024) {
    char tmp[24];
    lx_snprintf(tmp, sizeof(tmp), "%d", bytes);
    lx_strlcpy(out, tmp, cap);
  } else if (bytes < 1024 * 1024) {
    char w[16], f[16];
    lx_snprintf(w, sizeof(w), "%d", bytes / 1024);
    lx_snprintf(f, sizeof(f), "%d", (bytes % 1024) * 10 / 1024);
    lx_strlcpy(out, w, cap); lx_append(out, cap, "."); lx_append(out, cap, f); lx_append(out, cap, "K");
  } else {
    lx_snprintf(out, cap, "%dM", bytes / (1024 * 1024));
  }
}

typedef struct { const char *p; int len; } Slice;

static void slice_out(Buf *b, Slice s) { bput(b, s.p, s.len); }

/* Returns next line (without newline); advances *pos. */
static Slice next_line(const char *data, int size, int *pos)
{
  Slice s;
  int start = *pos;
  while (*pos < size && data[*pos] != '\n') (*pos)++;
  s.p = data + start;
  s.len = *pos - start;
  if (s.len > 0 && s.p[s.len - 1] == '\r') s.len--;
  if (*pos < size && data[*pos] == '\n') (*pos)++;
  return s;
}

static int slice_cmp(Slice a, Slice b)
{
  int m = a.len < b.len ? a.len : b.len;
  int c = lx_strncmp(a.p, b.p, m);
  if (c != 0) return c;
  return a.len - b.len;
}

/* ---------- commands ---------- */
static void cmd_help(Buf *o, Term *t, int argc, char **argv)
{
  (void)t; (void)argc; (void)argv;
  bputs(o,
    "Lunix lsh 4.0 commands:\n"
    " files:  ls cd pwd cat echo mkdir rm cp mv touch wc head tail grep\n"
    "         uniq sort sha256sum crc32sum base64 hexdump df\n"
    " system: date uptime uname whoami free ps ver neofetch tux about save\n"
    "         clear reboot poweroff history true false\n"
    " apps:   files edit <file> snake calc\n"
    " notes:  > >> redirect; ; chains; \"quoted args\"\n"
    " keys:   DIVIDE=/ MULTIPLY=* MINUS=- PLUS=+ DOT=.\n"
    "         SHIFT+MINUS=_ SHIFT+DOT=: SHIFT+MUL=?\n"
    "         CTRL+D=> CTRL+H=< CTRL+P=| CTRL+A=& CTRL+E==\n"
    "         CTRL+M=# CTRL+Q=' CTRL+Z=$\n");
}

static void cmd_ls(Buf *o, Term *t, int argc, char **argv)
{
  int idx, i, n = 0, j, k;
  int ids[FS_MAX_NODES];
  const char *path = argc > 1 ? argv[1] : ".";
  idx = fs_resolve(t->cwd, path);
  if (idx < 0) { out_err(o, "ls", path, "no such file or directory"); return; }
  if (!g_fs[idx].isdir) {
    char sz[24];
    fmt_size(sz, sizeof(sz), g_fs[idx].size);
    bputs(o, g_fs[idx].name); bputc(o, ' '); bputs(o, sz); bputc(o, '\n');
    return;
  }
  for (i = 1; i < FS_MAX_NODES; i++) if (g_fs[i].used && g_fs[i].parent == idx) ids[n++] = i;
  for (i = 1; i < n; i++) {
    int v = ids[i];
    j = i - 1;
    while (j >= 0) {
      int a = ids[j], b = v, cmp;
      if (g_fs[a].isdir != g_fs[b].isdir) cmp = g_fs[a].isdir ? -1 : 1;
      else cmp = lx_strcmp(g_fs[a].name, g_fs[b].name);
      if (cmp <= 0) break;
      ids[j + 1] = ids[j];
      j--;
    }
    ids[j + 1] = v;
  }
  for (i = 0; i < n; i++) {
    int id = ids[i];
    if (g_fs[id].isdir) {
      bputs(o, "d "); bputs(o, g_fs[id].name); bputs(o, "/\n");
    } else {
      char sz[24];
      fmt_size(sz, sizeof(sz), g_fs[id].size);
      bputs(o, "- ");
      for (k = (int)lx_strlen(g_fs[id].name); k < 16; k++) bputc(o, ' ');
      bputs(o, g_fs[id].name); bputc(o, ' '); bputs(o, sz); bputc(o, '\n');
    }
  }
  if (n == 0) bputs(o, "(empty)\n");
}

static void cmd_cd(Buf *o, Term *t, int argc, char **argv)
{
  const char *path = argc > 1 ? argv[1] : "/home/user";
  int idx = fs_resolve(t->cwd, path);
  if (idx < 0) { out_err(o, "cd", path, "no such file or directory"); return; }
  if (!g_fs[idx].isdir) { out_err(o, "cd", path, "not a directory"); return; }
  t->cwd = idx;
}

static void cmd_pwd(Buf *o, Term *t, int argc, char **argv)
{
  char p[160];
  (void)argc; (void)argv;
  fs_path(t->cwd, p, sizeof(p));
  bputs(o, p); bputc(o, '\n');
}

static void cmd_cat(Buf *o, Term *t, int argc, char **argv)
{
  int i;
  if (argc < 2) { out_err(o, "cat", 0, "missing file"); return; }
  for (i = 1; i < argc; i++) {
    int idx;
    if (!open_file(o, t, "cat", argv[i], &idx)) continue;
    bput(o, data_of(idx), g_fs[idx].size);
    if (g_fs[idx].size > 0 && g_fs[idx].data[g_fs[idx].size - 1] != '\n') bputc(o, '\n');
  }
}

static void cmd_echo(Buf *o, Term *t, int argc, char **argv)
{
  int i;
  (void)t;
  for (i = 1; i < argc; i++) {
    if (i > 1) bputc(o, ' ');
    bputs(o, argv[i]);
  }
  bputc(o, '\n');
}

static void cmd_mkdir(Buf *o, Term *t, int argc, char **argv)
{
  int i;
  if (argc < 2) { out_err(o, "mkdir", 0, "missing operand"); return; }
  for (i = 1; i < argc; i++) {
    char base[FS_NAME_MAX], par[96];
    int pidx, r;
    split_path(argv[i], par, sizeof(par), base, sizeof(base));
    pidx = fs_resolve(t->cwd, par[0] ? par : ".");
    if (pidx < 0) { out_err(o, "mkdir", argv[i], "no such file or directory"); continue; }
    r = fs_mkdir(pidx, base);
    if (r < 0) out_err(o, "mkdir", argv[i], fs_err(r));
  }
}

static void cmd_rm(Buf *o, Term *t, int argc, char **argv)
{
  int i, rec = 0, start = 1;
  if (argc > 1 && lx_strcmp(argv[1], "-r") == 0) { rec = 1; start = 2; }
  if (argc <= start) { out_err(o, "rm", 0, "missing operand"); return; }
  for (i = start; i < argc; i++) {
    int idx = fs_resolve(t->cwd, argv[i]);
    if (idx < 0) { out_err(o, "rm", argv[i], "no such file or directory"); continue; }
    if (idx == 0) { out_err(o, "rm", argv[i], "cannot remove /"); continue; }
    if (g_fs[idx].isdir && !rec) { out_err(o, "rm", argv[i], "is a directory (use -r)"); continue; }
    fs_remove(idx);
    if (t->cwd >= FS_MAX_NODES || !g_fs[t->cwd].used) t->cwd = 0;
  }
}

static void copy_node(Buf *o, Term *t, int src, const char *dstpath)
{
  int dst, parent, r;
  char base[FS_NAME_MAX], par[96];
  if (g_fs[src].isdir) { out_err(o, "cp", fs_base(src), "directories not supported"); return; }
  dst = fs_resolve(t->cwd, dstpath);
  if (dst >= 0 && g_fs[dst].isdir) {
    r = fs_mkfile(dst, fs_base(src), data_of(src), g_fs[src].size);
    if (r < 0) out_err(o, "cp", dstpath, fs_err(r));
    return;
  }
  split_path(dstpath, par, sizeof(par), base, sizeof(base));
  parent = fs_resolve(t->cwd, par[0] ? par : ".");
  if (parent < 0) { out_err(o, "cp", dstpath, "no such file or directory"); return; }
  if (dst >= 0) r = fs_setdata(dst, data_of(src), g_fs[src].size, 0);
  else r = fs_mkfile(parent, base, data_of(src), g_fs[src].size);
  if (r < 0) out_err(o, "cp", dstpath, fs_err(r));
}

static void cmd_cp(Buf *o, Term *t, int argc, char **argv)
{
  int src;
  if (argc < 3) { out_err(o, "cp", 0, "usage: cp src dst"); return; }
  src = fs_resolve(t->cwd, argv[1]);
  if (src < 0) { out_err(o, "cp", argv[1], "no such file or directory"); return; }
  copy_node(o, t, src, argv[2]);
}

static void cmd_mv(Buf *o, Term *t, int argc, char **argv)
{
  int src, dst, r, pidx;
  char base[FS_NAME_MAX], par[96];
  if (argc < 3) { out_err(o, "mv", 0, "usage: mv src dst"); return; }
  src = fs_resolve(t->cwd, argv[1]);
  if (src < 0) { out_err(o, "mv", argv[1], "no such file or directory"); return; }
  if (src == 0) { out_err(o, "mv", argv[1], "cannot move /"); return; }
  dst = fs_resolve(t->cwd, argv[2]);
  if (dst >= 0 && g_fs[dst].isdir) {
    if (fs_child(dst, fs_base(src)) >= 0) { out_err(o, "mv", argv[2], "target exists"); return; }
    if (dst == src || dst == g_fs[src].parent) return;
    g_fs[src].parent = dst;
    return;
  }
  split_path(argv[2], par, sizeof(par), base, sizeof(base));
  pidx = fs_resolve(t->cwd, par[0] ? par : ".");
  if (pidx < 0) { out_err(o, "mv", argv[2], "no such file or directory"); return; }
  if (dst == src) return;
  if (dst >= 0) {
    if (g_fs[src].isdir || g_fs[dst].isdir) { out_err(o, "mv", argv[2], "target exists"); return; }
    r = fs_setdata(dst, data_of(src), g_fs[src].size, 0);
    if (r != FS_OK) { out_err(o, "mv", argv[2], fs_err(r)); return; }
    fs_remove(src);
    return;
  }
  r = fs_rename(src, base);
  if (r != FS_OK) { out_err(o, "mv", argv[2], fs_err(r)); return; }
  g_fs[src].parent = pidx;
}

static void cmd_touch(Buf *o, Term *t, int argc, char **argv)
{
  int i;
  if (argc < 2) { out_err(o, "touch", 0, "missing operand"); return; }
  for (i = 1; i < argc; i++) {
    int idx = fs_resolve(t->cwd, argv[i]);
    char base[FS_NAME_MAX], par[96];
    int pidx, r;
    if (idx >= 0) { if (g_fs[idx].isdir) out_err(o, "touch", argv[i], "is a directory"); continue; }
    split_path(argv[i], par, sizeof(par), base, sizeof(base));
    pidx = fs_resolve(t->cwd, par[0] ? par : ".");
    if (pidx < 0) { out_err(o, "touch", argv[i], "no such file or directory"); continue; }
    r = fs_mkfile(pidx, base, "", 0);
    if (r < 0) out_err(o, "touch", argv[i], fs_err(r));
  }
}

static void cmd_wc(Buf *o, Term *t, int argc, char **argv)
{
  int i, total_l = 0, total_w = 0, total_b = 0;
  if (argc < 2) { out_err(o, "wc", 0, "missing file"); return; }
  for (i = 1; i < argc; i++) {
    int idx, j, lines = 0, words = 0, inw = 0;
    if (!open_file(o, t, "wc", argv[i], &idx)) continue;
    for (j = 0; j < g_fs[idx].size; j++) {
      char c = g_fs[idx].data[j];
      if (c == '\n') lines++;
      if (c == ' ' || c == '\t' || c == '\n' || c == '\r') inw = 0;
      else if (!inw) { inw = 1; words++; }
    }
    bputi(o, lines); bputc(o, ' '); bputi(o, words); bputc(o, ' ');
    bputi(o, g_fs[idx].size); bputc(o, ' '); bputs(o, argv[i]); bputc(o, '\n');
    total_l += lines; total_w += words; total_b += g_fs[idx].size;
  }
  if (argc > 2) {
    bputi(o, total_l); bputc(o, ' '); bputi(o, total_w); bputc(o, ' ');
    bputi(o, total_b); bputs(o, " total\n");
  }
}

static int count_lines(const char *data, int size)
{
  int pos = 0, n = 0;
  while (pos < size) { next_line(data, size, &pos); n++; }
  return n;
}

static void cmd_head(Buf *o, Term *t, int argc, char **argv)
{
  int n = 10, argi = 1;
  if (argc > 2 && lx_strcmp(argv[1], "-n") == 0) {
    const char *p = argv[2];
    n = 0;
    while (*p >= '0' && *p <= '9') { n = n * 10 + (*p - '0'); p++; }
    argi = 3;
  }
  if (argc <= argi) { out_err(o, "head", 0, "missing file"); return; }
  for (; argi < argc; argi++) {
    int idx, pos = 0, c = 0;
    if (!open_file(o, t, "head", argv[argi], &idx)) continue;
    while (pos < g_fs[idx].size && c < n) {
      Slice s = next_line(data_of(idx), g_fs[idx].size, &pos);
      slice_out(o, s); bputc(o, '\n'); c++;
    }
  }
}

static void cmd_tail(Buf *o, Term *t, int argc, char **argv)
{
  int n = 10, argi = 1;
  if (argc > 2 && lx_strcmp(argv[1], "-n") == 0) {
    const char *p = argv[2];
    n = 0;
    while (*p >= '0' && *p <= '9') { n = n * 10 + (*p - '0'); p++; }
    argi = 3;
  }
  if (argc <= argi) { out_err(o, "tail", 0, "missing file"); return; }
  for (; argi < argc; argi++) {
    int idx, pos = 0, total, skip;
    if (!open_file(o, t, "tail", argv[argi], &idx)) continue;
    total = count_lines(data_of(idx), g_fs[idx].size);
    skip = total > n ? total - n : 0;
    while (pos < g_fs[idx].size) {
      Slice s = next_line(data_of(idx), g_fs[idx].size, &pos);
      if (skip > 0) { skip--; continue; }
      slice_out(o, s); bputc(o, '\n');
    }
  }
}

static int contains(const char *hay, int hlen, const char *needle, int nlen)
{
  int i, j;
  if (nlen == 0) return 1;
  for (i = 0; i + nlen <= hlen; i++) {
    for (j = 0; j < nlen && hay[i + j] == needle[j]; j++) {}
    if (j == nlen) return 1;
  }
  return 0;
}

static void cmd_grep(Buf *o, Term *t, int argc, char **argv)
{
  int i;
  if (argc < 3) { out_err(o, "grep", 0, "usage: grep pattern file..."); return; }
  for (i = 2; i < argc; i++) {
    int idx, pos = 0, lineno = 0;
    if (!open_file(o, t, "grep", argv[i], &idx)) continue;
    while (pos < g_fs[idx].size) {
      Slice s = next_line(data_of(idx), g_fs[idx].size, &pos);
      lineno++;
      if (contains(s.p, s.len, argv[1], (int)lx_strlen(argv[1]))) {
        if (argc > 3) { bputi(o, lineno); bputc(o, ':'); }
        slice_out(o, s); bputc(o, '\n');
      }
    }
  }
}

static void cmd_uniq(Buf *o, Term *t, int argc, char **argv)
{
  int idx, pos = 0, have = 0;
  Slice prev = { "", 0 };
  if (argc < 2) { out_err(o, "uniq", 0, "missing file"); return; }
  if (!open_file(o, t, "uniq", argv[1], &idx)) return;
  while (pos < g_fs[idx].size) {
    Slice s = next_line(data_of(idx), g_fs[idx].size, &pos);
    if (!have || slice_cmp(s, prev) != 0) { slice_out(o, s); bputc(o, '\n'); }
    prev = s; have = 1;
  }
}

static void cmd_sort(Buf *o, Term *t, int argc, char **argv)
{
  int idx, pos = 0, i, j, n = 0, cap;
  Slice *lines;
  if (argc < 2) { out_err(o, "sort", 0, "missing file"); return; }
  if (!open_file(o, t, "sort", argv[1], &idx)) return;
  cap = count_lines(data_of(idx), g_fs[idx].size) + 1;
  lines = (Slice *)malloc(sizeof(Slice) * (size_t)cap);
  if (!lines) { out_err(o, "sort", 0, "out of memory"); return; }
  while (pos < g_fs[idx].size) {
    Slice s = next_line(data_of(idx), g_fs[idx].size, &pos);
    if (n < cap) lines[n++] = s;
  }
  for (i = 1; i < n; i++) {
    Slice v = lines[i];
    j = i - 1;
    while (j >= 0 && slice_cmp(lines[j], v) > 0) { lines[j + 1] = lines[j]; j--; }
    lines[j + 1] = v;
  }
  for (i = 0; i < n; i++) { slice_out(o, lines[i]); bputc(o, '\n'); }
  free(lines);
}

static void cmd_sha256sum(Buf *o, Term *t, int argc, char **argv)
{
  int i;
  if (argc < 2) { out_err(o, "sha256sum", 0, "missing file"); return; }
  for (i = 1; i < argc; i++) {
    int idx;
    char hex[65];
    if (!open_file(o, t, "sha256sum", argv[i], &idx)) continue;
    sha256_hex((const uint8_t *)data_of(idx), (size_t)g_fs[idx].size, hex);
    bputs(o, hex); bputs(o, "  "); bputs(o, argv[i]); bputc(o, '\n');
  }
}

static void cmd_crc32sum(Buf *o, Term *t, int argc, char **argv)
{
  int i;
  if (argc < 2) { out_err(o, "crc32sum", 0, "missing file"); return; }
  for (i = 1; i < argc; i++) {
    int idx;
    char hex[16];
    if (!open_file(o, t, "crc32sum", argv[i], &idx)) continue;
    lx_snprintf(hex, sizeof(hex), "%08x", crc32_calc((const uint8_t *)data_of(idx), (size_t)g_fs[idx].size));
    bputs(o, hex); bputs(o, "  "); bputs(o, argv[i]); bputc(o, '\n');
  }
}

static void cmd_base64(Buf *o, Term *t, int argc, char **argv)
{
  int i;
  if (argc < 2) { out_err(o, "base64", 0, "missing file"); return; }
  for (i = 1; i < argc; i++) {
    int idx, cap;
    char *enc;
    if (!open_file(o, t, "base64", argv[i], &idx)) continue;
    cap = (g_fs[idx].size / 3 + 1) * 4 + 4;
    enc = (char *)malloc((size_t)cap);
    if (!enc) { out_err(o, "base64", 0, "out of memory"); return; }
    base64_encode((const uint8_t *)data_of(idx), (size_t)g_fs[idx].size, enc, cap);
    bputs(o, enc); bputc(o, '\n');
    free(enc);
  }
}

static void cmd_hexdump(Buf *o, Term *t, int argc, char **argv)
{
  int idx, i, j, n = 0;
  if (argc < 2) { out_err(o, "hexdump", 0, "missing file"); return; }
  if (!open_file(o, t, "hexdump", argv[1], &idx)) return;
  if (argc > 2) { const char *p = argv[2]; while (*p >= '0' && *p <= '9') { n = n * 10 + (*p - '0'); p++; } }
  if (n <= 0) n = g_fs[idx].size;
  if (n > g_fs[idx].size) n = g_fs[idx].size;
  for (i = 0; i < n; i += 16) {
    char line[100], tmp[8];
    lx_snprintf(tmp, sizeof(tmp), "%04x", i);
    lx_strlcpy(line, tmp, sizeof(line));
    for (j = 0; j < 16; j++) {
      if (i + j < n) { lx_snprintf(tmp, sizeof(tmp), " %02x", (unsigned char)g_fs[idx].data[i + j]); lx_append(line, sizeof(line), tmp); }
      else lx_append(line, sizeof(line), "   ");
      if (j == 7) lx_append(line, sizeof(line), " ");
    }
    lx_append(line, sizeof(line), " |");
    for (j = 0; j < 16 && i + j < n; j++) {
      unsigned char c = (unsigned char)g_fs[idx].data[i + j];
      lx_append_ch(line, sizeof(line), (c >= 32 && c < 127) ? (char)c : '.');
    }
    lx_append(line, sizeof(line), "|\n");
    bputs(o, line);
  }
}

static void cmd_df(Buf *o, Term *t, int argc, char **argv)
{
  int files, dirs, used = fs_used_bytes();
  char sz[24], line[96];
  (void)t; (void)argc; (void)argv;
  fs_count(&files, &dirs);
  fmt_size(sz, sizeof(sz), used);
  lx_strlcpy(line, "disk lunix.fs: ", sizeof(line));
  lx_append(line, sizeof(line), sz); lx_append(line, sizeof(line), " used, ");
  lx_snprintf(sz, sizeof(sz), "%d", files); lx_append(line, sizeof(line), sz); lx_append(line, sizeof(line), " files, ");
  lx_snprintf(sz, sizeof(sz), "%d", dirs); lx_append(line, sizeof(line), sz); lx_append(line, sizeof(line), " dirs\n");
  bputs(o, line);
}

static void cmd_uptime(Buf *o, Term *t, int argc, char **argv)
{
  unsigned long ms = (unsigned long)plat_uptime_ms();
  unsigned long s = ms / 1000;
  char n[24];
  (void)t; (void)argc; (void)argv;
  bputs(o, "up ");
  lx_snprintf(n, sizeof(n), "%lu", s / 3600); bputs(o, n); bputs(o, "h ");
  lx_snprintf(n, sizeof(n), "%lu", (s / 60) % 60); bputs(o, n); bputs(o, "m ");
  lx_snprintf(n, sizeof(n), "%lu", s % 60); bputs(o, n); bputs(o, "s\n");
}

static void cmd_date(Buf *o, Term *t, int argc, char **argv)
{
  unsigned long s = (unsigned long)plat_uptime_ms() / 1000;
  char n[100];
  (void)t; (void)argc; (void)argv;
  lx_snprintf(n, sizeof(n), "boot + %lu s (this target has no RTC driver)\n", s);
  bputs(o, n);
}

static void cmd_uname(Buf *o, Term *t, int argc, char **argv)
{
  (void)t; (void)argc; (void)argv;
  bputs(o, "Lunix nspire 4.0.0-lunix #1 armv5te native\n");
}

static void cmd_whoami(Buf *o, Term *t, int argc, char **argv)
{
  (void)t; (void)argc; (void)argv;
  bputs(o, "user\n");
}

static void cmd_free(Buf *o, Term *t, int argc, char **argv)
{
  int files, dirs;
  char line[100];
  (void)t; (void)argc; (void)argv;
  fs_count(&files, &dirs);
  lx_strlcpy(line, "RAM: flat native buffers (framebuffer 150K, font, shell)\n", sizeof(line));
  bputs(o, line);
  lx_snprintf(line, sizeof(line), "Disk: %d bytes in %d files, %d dirs\n",
              fs_used_bytes(), files, dirs);
  bputs(o, line);
}

static void cmd_ps(Buf *o, Term *t, int argc, char **argv)
{
  (void)t; (void)argc; (void)argv;
  bputs(o, "  PID  NAME      STATE\n"
           "    1  kernel    running\n"
           "   10  desktop   running\n"
           "   20  lsh       running\n");
}

static void cmd_ver(Buf *o, Term *t, int argc, char **argv)
{
  (void)t; (void)argc; (void)argv;
  bputs(o, "Lunix " LX_VERSION " (" LX_CODENAME ") - lsh 4.0\n");
}

static void cmd_tux(Buf *o, Term *t, int argc, char **argv)
{
  (void)t; (void)argc; (void)argv;
  bputs(o, "    .--.\n"
           "   |o_o |\n"
           "   |:_/ |\n"
           "  //   \\ \\\n"
           " (|     | )\n"
           "/'\\_   _/`\\\n"
           "\\___)=(___/\n");
}

static void cmd_neofetch(Buf *o, Term *t, int argc, char **argv)
{
  char hw[40];
  char line[100];
  int files, dirs;
  (void)t; (void)argc; (void)argv;
  plat_hw_name(hw, sizeof(hw));
  fs_count(&files, &dirs);
  bputs(o, "  .--.   user@nspire\n");
  bputs(o, " |o_o |  OS:      Lunix " LX_VERSION " " LX_CODENAME " (native)\n");
  bputs(o, " |:_/ |  Kernel:  " LX_KERNEL "\n");
  lx_snprintf(line, sizeof(line), "//   \\ \\  Host:    %s\n", hw);
  bputs(o, line);
  bputs(o, "(|     | ) Shell:   lsh 4.0\n");
  lx_snprintf(line, sizeof(line), "/'\\_   _/`\\ Disk:    %d files, %d bytes\n", files, fs_used_bytes());
  bputs(o, line);
  bputs(o, "\\___)=(___/ UI:      native RGB565 framebuffer\n");
}

static void cmd_noop(Buf *o, Term *t, int argc, char **argv)
{
  (void)o; (void)t; (void)argc; (void)argv;
}

static int run_command(Buf *o, Term *t, int argc, char **argv, int *action)
{
  const char *c = argv[0];
  *action = LXACT_NONE;
  if (lx_strcmp(c, "help") == 0) cmd_help(o, t, argc, argv);
  else if (lx_strcmp(c, "ls") == 0 || lx_strcmp(c, "dir") == 0) cmd_ls(o, t, argc, argv);
  else if (lx_strcmp(c, "cd") == 0) cmd_cd(o, t, argc, argv);
  else if (lx_strcmp(c, "pwd") == 0) cmd_pwd(o, t, argc, argv);
  else if (lx_strcmp(c, "cat") == 0) cmd_cat(o, t, argc, argv);
  else if (lx_strcmp(c, "echo") == 0) cmd_echo(o, t, argc, argv);
  else if (lx_strcmp(c, "mkdir") == 0) cmd_mkdir(o, t, argc, argv);
  else if (lx_strcmp(c, "rm") == 0) cmd_rm(o, t, argc, argv);
  else if (lx_strcmp(c, "cp") == 0) cmd_cp(o, t, argc, argv);
  else if (lx_strcmp(c, "mv") == 0) cmd_mv(o, t, argc, argv);
  else if (lx_strcmp(c, "touch") == 0) cmd_touch(o, t, argc, argv);
  else if (lx_strcmp(c, "wc") == 0) cmd_wc(o, t, argc, argv);
  else if (lx_strcmp(c, "head") == 0) cmd_head(o, t, argc, argv);
  else if (lx_strcmp(c, "tail") == 0) cmd_tail(o, t, argc, argv);
  else if (lx_strcmp(c, "grep") == 0) cmd_grep(o, t, argc, argv);
  else if (lx_strcmp(c, "uniq") == 0) cmd_uniq(o, t, argc, argv);
  else if (lx_strcmp(c, "sort") == 0) cmd_sort(o, t, argc, argv);
  else if (lx_strcmp(c, "sha256sum") == 0) cmd_sha256sum(o, t, argc, argv);
  else if (lx_strcmp(c, "crc32sum") == 0) cmd_crc32sum(o, t, argc, argv);
  else if (lx_strcmp(c, "base64") == 0) cmd_base64(o, t, argc, argv);
  else if (lx_strcmp(c, "hexdump") == 0) cmd_hexdump(o, t, argc, argv);
  else if (lx_strcmp(c, "df") == 0) cmd_df(o, t, argc, argv);
  else if (lx_strcmp(c, "uptime") == 0) cmd_uptime(o, t, argc, argv);
  else if (lx_strcmp(c, "date") == 0) cmd_date(o, t, argc, argv);
  else if (lx_strcmp(c, "uname") == 0) cmd_uname(o, t, argc, argv);
  else if (lx_strcmp(c, "whoami") == 0) cmd_whoami(o, t, argc, argv);
  else if (lx_strcmp(c, "free") == 0) cmd_free(o, t, argc, argv);
  else if (lx_strcmp(c, "ps") == 0) cmd_ps(o, t, argc, argv);
  else if (lx_strcmp(c, "ver") == 0) cmd_ver(o, t, argc, argv);
  else if (lx_strcmp(c, "tux") == 0) cmd_tux(o, t, argc, argv);
  else if (lx_strcmp(c, "neofetch") == 0) cmd_neofetch(o, t, argc, argv);
  else if (lx_strcmp(c, "about") == 0) { cmd_noop(o, t, argc, argv); *action = LXACT_ABOUT; }
  else if (lx_strcmp(c, "files") == 0) *action = LXACT_FILES;
  else if (lx_strcmp(c, "snake") == 0) *action = LXACT_SNAKE;
  else if (lx_strcmp(c, "calc") == 0) *action = LXACT_CALC;
  else if (lx_strcmp(c, "edit") == 0) {
    if (argc < 2) { out_err(o, "edit", 0, "usage: edit file"); return 1; }
    lx_strlcpy(g_action_arg, argv[1], sizeof(g_action_arg));
    *action = LXACT_EDITOR;
  }
  else if (lx_strcmp(c, "reboot") == 0) *action = LXACT_REBOOT;
  else if (lx_strcmp(c, "poweroff") == 0 || lx_strcmp(c, "halt") == 0) *action = LXACT_POWEROFF;
  else if (lx_strcmp(c, "true") == 0) cmd_noop(o, t, argc, argv);
  else if (lx_strcmp(c, "false") == 0) return 1;
  else {
    out_err(o, c, 0, "command not found");
    return 127;
  }
  return 0;
}

/* Parse and run one simple command. Returns action code (LXACT_*), or -1 on error. */
static int run_simple(Term *t, const char *cmdline)
{
  char tokbuf[TERM_COLS];
  int tokpos = 0;
  char *argv[20];
  int argc = 0, i = 0;
  int redir_idx = -1, append = 0;
  char redir_path[64];
  Buf o;
  int action = LXACT_NONE;

  redir_path[0] = 0;
  /* split into tokens, honour "..." and '...' */
  while (cmdline[i] && argc < 19) {
    int q = 0, start;
    while (cmdline[i] == ' ' || cmdline[i] == '\t') i++;
    if (!cmdline[i]) break;
    if (cmdline[i] == '"' || cmdline[i] == '\'') { q = cmdline[i]; i++; }
    start = tokpos;
    while (cmdline[i]) {
      if (q) { if (cmdline[i] == q) { i++; break; } }
      else if (cmdline[i] == ' ' || cmdline[i] == '\t') break;
      if (tokpos < TERM_COLS - 1) tokbuf[tokpos++] = cmdline[i];
      i++;
    }
    tokbuf[tokpos++] = 0;
    argv[argc++] = tokbuf + start;
  }
  if (argc == 0) return LXACT_NONE;

  /* output redirection: > file or >> file (must be last args) */
  for (i = 0; i < argc; i++) {
    if (lx_strcmp(argv[i], ">") == 0 || lx_strcmp(argv[i], ">>") == 0) {
      append = argv[i][1] == '>';
      if (i + 1 < argc) {
        char base[FS_NAME_MAX], par[96];
        int pidx, r;
        lx_strlcpy(redir_path, argv[i + 1], sizeof(redir_path));
        split_path(redir_path, par, sizeof(par), base, sizeof(base));
        pidx = fs_resolve(t->cwd, par[0] ? par : ".");
        if (pidx < 0) { term_push(t, "lsh: redirect: no such directory"); return -1; }
        r = fs_child(pidx, base);
        if (r < 0) r = fs_mkfile(pidx, base, "", 0);
        if (r < 0) { term_push(t, "lsh: redirect: cannot create file"); return -1; }
        redir_idx = r;
      }
      argc = i;
      break;
    } else if (lx_strcmp(argv[i], "<") == 0) {
      term_push(t, "lsh: '<' input redirect is not supported");
      return -1;
    }
  }
  if (argc == 0) {
    if (redir_idx >= 0) fs_setdata(redir_idx, "", 0, 0);
    return LXACT_NONE;
  }

  o.s = 0; o.len = 0; o.cap = 0;
  {
    int rc = run_command(&o, t, argc, argv, &action);
    (void)rc;
  }
  if (redir_idx >= 0 && action == LXACT_NONE) {
    int r = fs_setdata(redir_idx, o.s ? o.s : "", o.len, append);
    if (r != FS_OK) {
      Buf e;
      e.s = 0; e.len = 0; e.cap = 0;
      out_err(&e, "redirect", redir_path, fs_err(r));
      if (e.s) { term_push(t, e.s); free(e.s); }
    }
  } else if (o.s && o.len > 0) {
    term_push(t, o.s);
  }
  if (o.s) free(o.s);
  return action;
}

/* Run a full input line, handling ';' chains. Returns the last action code. */
int term_run(Term *t, const char *cmd)
{
  char line[TERM_COLS];
  int i, start = 0, action = LXACT_NONE, len;
  if (!cmd || !cmd[0]) return LXACT_NONE;
  lx_strlcpy(line, cmd, sizeof(line));
  len = (int)lx_strlen(line);
  if (t->nhist == 0 || lx_strcmp(t->hist[(t->nhist - 1) % 8], line) != 0) {
    lx_strlcpy(t->hist[t->nhist % 8], line, TERM_COLS);
    t->nhist++;
  }
  t->histpos = t->nhist;
  for (i = 0; i <= len; i++) {
    if (line[i] == ';' || line[i] == 0) {
      char part[TERM_COLS];
      int n = i - start, k;
      if (n > TERM_COLS - 1) n = TERM_COLS - 1;
      for (k = 0; k < n; k++) part[k] = line[start + k];
      part[n] = 0;
      while (n > 0 && (part[0] == ' ' || part[0] == '\t')) { for (k = 0; k < n; k++) part[k] = part[k + 1]; n--; }
      while (n > 0 && (part[n - 1] == ' ' || part[n - 1] == '\t')) part[--n] = 0;
      if (n > 0) {
        if (lx_strcmp(part, "clear") == 0) {
          term_clear(t);
        } else if (lx_strcmp(part, "save") == 0) {
          if (fs_save() == 0) term_push(t, "saved to lunix.fs");
          else term_push(t, "lsh: save failed");
        } else if (lx_strcmp(part, "history") == 0) {
          int h, lo = t->nhist > 8 ? t->nhist - 8 : 0;
          for (h = lo; h < t->nhist; h++) {
            char row[TERM_COLS + 16];
            lx_snprintf(row, sizeof(row), "%d  %s", h + 1, t->hist[h % 8]);
            term_push(t, row);
          }
        } else {
          int a = run_simple(t, part);
          if (a >= 0) action = a;
        }
        if (action == LXACT_REBOOT || action == LXACT_POWEROFF) break;
      }
      if (line[i] == 0) break;
      start = i + 1;
    }
  }
  return action;
}
