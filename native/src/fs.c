/* Lunix native: in-RAM file system with real persistence.
 * The whole tree is saved to a real file on the calculator (lunix.fs),
 * so data survives power off and is not limited to a Lua variable.
 */
#include "lunix.h"
#include <stdlib.h>

FsNode g_fs[FS_MAX_NODES];
static unsigned char g_image[200 * 1024];

#define DISK_MAGIC "LXFS4"

static void zero_node(int i)
{
  g_fs[i].used = 0;
  g_fs[i].parent = -1;
  g_fs[i].isdir = 0;
  g_fs[i].name[0] = 0;
  g_fs[i].data = 0;
  g_fs[i].size = 0;
  g_fs[i].cap = 0;
}

static int alloc_node(void)
{
  int i;
  for (i = 1; i < FS_MAX_NODES; i++) {
    if (!g_fs[i].used) { zero_node(i); g_fs[i].used = 1; return i; }
  }
  return -1;
}

static int valid_name(const char *s)
{
  int n = 0;
  if (!s || !s[0]) return 0;
  if (s[0] == '.' && (s[1] == 0 || (s[1] == '.' && s[2] == 0))) return 0;
  while (s[n]) {
    if (s[n] == '/' || n >= FS_NAME_MAX - 1) return 0;
    n++;
  }
  return 1;
}

int fs_child(int dir, const char *name)
{
  int i;
  if (dir < 0 || dir >= FS_MAX_NODES || !g_fs[dir].used || !g_fs[dir].isdir) return -1;
  for (i = 1; i < FS_MAX_NODES; i++) {
    if (g_fs[i].used && g_fs[i].parent == dir && lx_strcmp(g_fs[i].name, name) == 0)
      return i;
  }
  return -1;
}

static int add_node(int dir, const char *name, int isdir, const char *data, int len)
{
  int idx;
  if (dir < 0 || dir >= FS_MAX_NODES || !g_fs[dir].used || !g_fs[dir].isdir) return FS_ENOTDIR;
  if (!valid_name(name)) return FS_ENAME;
  if (fs_child(dir, name) >= 0) return FS_EEXIST;
  if (isdir && len > 0) return FS_EISDIR;
  if (len > FS_MAX_FILE) return FS_EBIG;
  idx = alloc_node();
  if (idx < 0) return FS_EFULL;
  g_fs[idx].parent = dir;
  g_fs[idx].isdir = isdir;
  lx_strlcpy(g_fs[idx].name, name, FS_NAME_MAX);
  if (!isdir && len > 0) {
    g_fs[idx].data = (char *)malloc((size_t)len + 1);
    if (!g_fs[idx].data) { zero_node(idx); return FS_EFULL; }
    lx_memcpy(g_fs[idx].data, data, (size_t)len);
    g_fs[idx].data[len] = 0;
    g_fs[idx].size = len;
    g_fs[idx].cap = len + 1;
  }
  return idx;
}

int fs_mkdir(int dir, const char *name)
{
  return add_node(dir, name, 1, 0, 0);
}

int fs_mkfile(int dir, const char *name, const char *data, int len)
{
  int idx = fs_child(dir, name);
  if (idx >= 0) {
    if (g_fs[idx].isdir) return FS_EISDIR;
    return fs_setdata(idx, data, len, 0);
  }
  return add_node(dir, name, 0, data, len);
}

int fs_setdata(int idx, const char *data, int len, int append)
{
  int need;
  char *p;
  if (idx <= 0 || idx >= FS_MAX_NODES || !g_fs[idx].used) return FS_ENOENT;
  if (g_fs[idx].isdir) return FS_EISDIR;
  if (append) need = g_fs[idx].size + len;
  else need = len;
  if (need > FS_MAX_FILE) return FS_EBIG;
  if (need + 1 > g_fs[idx].cap) {
    p = (char *)malloc((size_t)need + 1);
    if (!p) return FS_EFULL;
    if (append && g_fs[idx].size > 0) lx_memcpy(p, g_fs[idx].data, (size_t)g_fs[idx].size);
    if (g_fs[idx].data) free(g_fs[idx].data);
    g_fs[idx].data = p;
    g_fs[idx].cap = need + 1;
  }
  if (!append) g_fs[idx].size = 0;
  if (len > 0) {
    lx_memcpy(g_fs[idx].data + g_fs[idx].size, data, (size_t)len);
    g_fs[idx].size += len;
  }
  if (g_fs[idx].data) g_fs[idx].data[g_fs[idx].size] = 0;
  return FS_OK;
}

static void remove_tree(int idx)
{
  int i;
  for (i = 1; i < FS_MAX_NODES; i++) {
    if (g_fs[i].used && g_fs[i].parent == idx) remove_tree(i);
  }
  if (g_fs[idx].data) free(g_fs[idx].data);
  zero_node(idx);
}

int fs_remove(int idx)
{
  if (idx <= 0 || idx >= FS_MAX_NODES || !g_fs[idx].used) return FS_ENOENT;
  remove_tree(idx);
  return FS_OK;
}

int fs_rename(int idx, const char *newname)
{
  if (idx <= 0 || idx >= FS_MAX_NODES || !g_fs[idx].used) return FS_ENOENT;
  if (!valid_name(newname)) return FS_ENAME;
  if (fs_child(g_fs[idx].parent, newname) >= 0) return FS_EEXIST;
  lx_strlcpy(g_fs[idx].name, newname, FS_NAME_MAX);
  return FS_OK;
}

int fs_resolve(int cwd, const char *path)
{
  char tmp[96];
  char part[FS_NAME_MAX];
  int cur = 0;
  int i = 0, n = 0;
  if (!path || !path[0]) return cwd;
  if (path[0] == '/') cur = 0;
  else cur = (cwd >= 0 && cwd < FS_MAX_NODES && g_fs[cwd].used) ? cwd : 0;
  while (path[i] && n < (int)sizeof(tmp) - 1) {
    if (path[i] == '/' && i > 0 && path[i - 1] == '/') { i++; continue; }
    tmp[n++] = path[i++];
  }
  tmp[n] = 0;
  i = 0;
  while (i < n) {
    int k = 0;
    if (tmp[i] == '/') { i++; continue; }
    while (i < n && tmp[i] != '/' && k < FS_NAME_MAX - 1) part[k++] = tmp[i++];
    part[k] = 0;
    if (lx_strcmp(part, ".") == 0) continue;
    if (lx_strcmp(part, "..") == 0) {
      if (g_fs[cur].parent >= 0) cur = g_fs[cur].parent;
      continue;
    }
    cur = fs_child(cur, part);
    if (cur < 0) return -1;
  }
  return cur;
}

int fs_used_bytes(void)
{
  int i, total = 0;
  for (i = 0; i < FS_MAX_NODES; i++)
    if (g_fs[i].used && !g_fs[i].isdir) total += g_fs[i].size;
  return total;
}

void fs_count(int *files, int *dirs)
{
  int i, f = 0, d = 0;
  for (i = 0; i < FS_MAX_NODES; i++) {
    if (!g_fs[i].used) continue;
    if (g_fs[i].isdir) d++; else f++;
  }
  if (files) *files = f;
  if (dirs) *dirs = d;
}

const char *fs_base(int idx)
{
  if (idx < 0 || idx >= FS_MAX_NODES || !g_fs[idx].used) return "";
  return g_fs[idx].name;
}

void fs_path(int idx, char *out, int n)
{
  char tmp[160];
  int cur = idx;
  int guard = 0;
  if (n <= 0) return;
  out[0] = 0;
  if (idx == 0) { lx_strlcpy(out, "/", n); return; }
  tmp[0] = 0;
  while (cur > 0 && g_fs[cur].used && guard++ < 16) {
    char piece[FS_NAME_MAX + 2];
    piece[0] = '/';
    lx_strlcpy(piece + 1, g_fs[cur].name, FS_NAME_MAX);
    /* prepend */
    {
      char buf[160];
      lx_strlcpy(buf, piece, sizeof(buf));
      lx_append(buf, sizeof(buf), tmp);
      lx_strlcpy(tmp, buf, sizeof(tmp));
    }
    cur = g_fs[cur].parent;
  }
  lx_strlcpy(out, tmp[0] ? tmp : "/", n);
}

const char *fs_err(int code)
{
  switch (code) {
    case FS_OK: return "ok";
    case FS_ENOENT: return "no such file or directory";
    case FS_EEXIST: return "file exists";
    case FS_ENOTDIR: return "not a directory";
    case FS_EISDIR: return "is a directory";
    case FS_EFULL: return "disk full or too many files";
    case FS_EBUSY: return "busy";
    case FS_ENAME: return "bad name";
    case FS_EBIG: return "file too large";
    default: return "error";
  }
}

int fs_format(void)
{
  int i, r;
  static const char *motd = "Welcome to Lunix 4.0 (Steel Tux)\nNative C edition for TI-Nspire.\n";
  static const char *passwd = "root:x:0:0:root:/root\nuser:x:1000:1000:Lunix User:/home/user\n";
  static const char *readme =
    "Lunix 4.0 Native - quick help\n"
    "\n"
    "Type 'help' in Terminal for commands.\n"
    "Type 'help' for commands; SHIFT and CTRL combos give symbols.\n"
    "  DIVIDE=/  MULTIPLY=*  MINUS=-  PLUS=+\n"
    "  SHIFT+MINUS=_  SHIFT+DOT=:  SHIFT+MUL=?\n"
    "  CTRL+D=>  CTRL+H=<  CTRL+P=|  CTRL+A=&\n"
    "  CTRL+E==  CTRL+M=#  CTRL+Q='  CTRL+Z=$\n"
    "\n"
    "Try: ls, cat readme.txt, sha256sum readme.txt\n"
    "The disk is saved to the real file lunix.fs\n";
  for (i = 0; i < FS_MAX_NODES; i++) zero_node(i);
  g_fs[0].used = 1;
  g_fs[0].isdir = 1;
  g_fs[0].parent = -1;
  lx_strlcpy(g_fs[0].name, "/", FS_NAME_MAX);
  r = fs_mkdir(0, "home");
  if (r >= 0) r = fs_mkdir(r, "user");
  fs_mkdir(0, "etc");
  fs_mkdir(0, "root");
  fs_mkdir(0, "tmp");
  fs_mkdir(0, "var");
  r = fs_resolve(0, "/var");
  if (r >= 0) fs_mkdir(r, "log");
  r = fs_resolve(0, "/home/user");
  if (r >= 0) fs_mkfile(r, "readme.txt", readme, (int)lx_strlen(readme));
  r = fs_resolve(0, "/etc");
  if (r >= 0) {
    fs_mkfile(r, "motd", motd, (int)lx_strlen(motd));
    fs_mkfile(r, "passwd", passwd, (int)lx_strlen(passwd));
  }
  return FS_OK;
}

int fs_save(void)
{
  int i;
  int total = 18;
  unsigned char *buf;
  unsigned char *p;
  unsigned int crc;
  for (i = 0; i < FS_MAX_NODES; i++) {
    if (!g_fs[i].used) continue;
    total += 1 + 1 + 1 + FS_NAME_MAX + 4 + (g_fs[i].isdir ? 0 : g_fs[i].size);
  }
  buf = (unsigned char *)malloc((size_t)total);
  if (!buf) return -1;
  p = buf;
  lx_memcpy(p, DISK_MAGIC, 5); p[5] = 0; p += 8;
  for (i = 0; i < 8; i++) *p++ = 0;
  /* header: 8 byte magic, then 8 bytes reserved; payload follows */
  for (i = 0; i < FS_MAX_NODES; i++) {
    if (!g_fs[i].used) continue;
    *p++ = 1;
    *p++ = (unsigned char)(g_fs[i].parent + 1);
    *p++ = (unsigned char)g_fs[i].isdir;
    {
      int k;
      for (k = 0; k < FS_NAME_MAX; k++) *p++ = (unsigned char)(k < (int)lx_strlen(g_fs[i].name) ? g_fs[i].name[k] : 0);
    }
    {
      unsigned int sz = (unsigned int)(g_fs[i].isdir ? 0 : g_fs[i].size);
      *p++ = (unsigned char)(sz & 255);
      *p++ = (unsigned char)((sz >> 8) & 255);
      *p++ = (unsigned char)((sz >> 16) & 255);
      *p++ = (unsigned char)((sz >> 24) & 255);
      if (!g_fs[i].isdir && sz) { lx_memcpy(p, g_fs[i].data, sz); p += sz; }
    }
  }
  *p++ = 0; /* end marker */
  crc = crc32_calc(buf + 16, (size_t)(p - buf - 16));
  /* store crc in the 8 reserved bytes after the magic */
  buf[8]  = (unsigned char)(crc & 255);
  buf[9]  = (unsigned char)((crc >> 8) & 255);
  buf[10] = (unsigned char)((crc >> 16) & 255);
  buf[11] = (unsigned char)((crc >> 24) & 255);
  {
    int ok = plat_save_file(LX_DISK_FILE, buf, (int)(p - buf));
    free(buf);
    return ok ? 0 : -1;
  }
}

int fs_init(void)
{
  int n, i;
  unsigned char *p, *end;
  unsigned int crc, want;
  fs_format();
  n = plat_load_file(LX_DISK_FILE, g_image, (int)sizeof(g_image));
  if (n < 20) return 0;
  if (g_image[0] != 'L' || g_image[1] != 'X' || g_image[2] != 'F' || g_image[3] != 'S' || g_image[4] != '4')
    return 0;
  crc = (unsigned int)g_image[8] | ((unsigned int)g_image[9] << 8) |
        ((unsigned int)g_image[10] << 16) | ((unsigned int)g_image[11] << 24);
  want = crc32_calc(g_image + 16, (size_t)(n - 16));
  if (crc != want) return 0;
  for (i = 0; i < FS_MAX_NODES; i++) zero_node(i);
  p = g_image + 16;
  end = g_image + n;
  while (p < end && *p == 1) {
    int idx = -1, k;
    int parent, isdir, size;
    char name[FS_NAME_MAX];
    p++;
    if (p + 1 + 1 + FS_NAME_MAX + 4 > end) { fs_format(); return 0; }
    parent = (int)*p++ - 1;
    isdir = (int)*p++;
    for (k = 0; k < FS_NAME_MAX; k++) name[k] = (char)*p++;
    name[FS_NAME_MAX - 1] = 0;
    size = (int)((unsigned int)p[0] | ((unsigned int)p[1] << 8) |
                 ((unsigned int)p[2] << 16) | ((unsigned int)p[3] << 24));
    p += 4;
    if (size < 0 || size > FS_MAX_FILE || p + size > end) { fs_format(); return 0; }
    if (parent == -1) {
      idx = 0;
      zero_node(0);
      g_fs[0].used = 1;
      g_fs[0].isdir = 1;
      g_fs[0].parent = -1;
      lx_strlcpy(g_fs[0].name, "/", FS_NAME_MAX);
    } else {
      idx = alloc_node();
      if (idx < 0) { fs_format(); return 0; }
      g_fs[idx].parent = parent;
      g_fs[idx].isdir = isdir;
      lx_strlcpy(g_fs[idx].name, name, FS_NAME_MAX);
    }
    if (!isdir && size > 0) {
      g_fs[idx].data = (char *)malloc((size_t)size + 1);
      if (!g_fs[idx].data) { fs_format(); return 0; }
      lx_memcpy(g_fs[idx].data, p, (size_t)size);
      g_fs[idx].data[size] = 0;
      g_fs[idx].size = size;
      g_fs[idx].cap = size + 1;
    }
    p += isdir ? 0 : size;
  }
  if (!g_fs[0].used) { fs_format(); return 0; }
  return 1;
}
