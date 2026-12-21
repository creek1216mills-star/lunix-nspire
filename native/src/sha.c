/* Lunix native: small string helpers, SHA-256, Base64, CRC32.
 * Written for portability: no libc string functions, only our own helpers,
 * so the same code runs on newlib (TI-Nspire) and on the PC test build.
 */
#include "lunix.h"
#include <stdarg.h>

void lx_strlcpy(char *dst, const char *src, int n)
{
  int i = 0;
  if (n <= 0) return;
  while (src[i] && i < n - 1) { dst[i] = src[i]; i++; }
  dst[i] = 0;
}

int lx_strcmp(const char *a, const char *b)
{
  while (*a && *a == *b) { a++; b++; }
  return (int)(unsigned char)*a - (int)(unsigned char)*b;
}

int lx_strncmp(const char *a, const char *b, int n)
{
  while (n > 0 && *a && *a == *b) { a++; b++; n--; }
  if (n == 0) return 0;
  return (int)(unsigned char)*a - (int)(unsigned char)*b;
}

void lx_append(char *dst, int cap, const char *s)
{
  int n = (int)lx_strlen(dst);
  int i = 0;
  if (n >= cap) return;
  while (s[i] && n < cap - 1) { dst[n++] = s[i++]; }
  dst[n] = 0;
}

void lx_append_ch(char *dst, int cap, char c)
{
  int n = (int)lx_strlen(dst);
  if (n >= cap - 1) return;
  dst[n] = c;
  dst[n + 1] = 0;
}

/* Tiny snprintf: %s %c %d %u %x %X %% with optional 'l' and zero-padded width. */
static void put_uint(char *out, int cap, int *pos, unsigned long v, int base, int upper, int neg, int width, int zero)
{
  char tmp[24];
  int n = 0, len;
  const char *dig = upper ? "0123456789ABCDEF" : "0123456789abcdef";
  if (v == 0) tmp[n++] = '0';
  while (v) { tmp[n++] = dig[v % (unsigned)base]; v /= (unsigned)base; }
  if (neg) tmp[n++] = '-';
  len = n;
  if (!zero) {
    int pad = width - len;
    while (pad-- > 0 && *pos < cap - 1) out[(*pos)++] = ' ';
  }
  if (zero) {
    int pad = width - len;
    if (neg) out[(*pos)++] = '-';
    while (pad-- > 0 && *pos < cap - 1) out[(*pos)++] = '0';
    if (neg) n--;
  }
  while (n > 0 && *pos < cap - 1) out[(*pos)++] = tmp[--n];
}

int lx_snprintf(char *out, int cap, const char *fmt, ...)
{
  va_list ap;
  int pos = 0;
  if (cap <= 0) return 0;
  va_start(ap, fmt);
  while (*fmt && pos < cap - 1) {
    int zero = 0, width = 0, islong = 0;
    if (*fmt != '%') { out[pos++] = *fmt++; continue; }
    fmt++;
    if (*fmt == '%') { out[pos++] = '%'; fmt++; continue; }
    if (*fmt == '0') { zero = 1; fmt++; }
    while (*fmt >= '0' && *fmt <= '9') { width = width * 10 + (*fmt - '0'); fmt++; }
    if (*fmt == 'l') { islong = 1; fmt++; }
    if (*fmt == 's') {
      const char *s = va_arg(ap, const char *);
      if (!s) s = "(null)";
      while (*s && pos < cap - 1) out[pos++] = *s++;
    } else if (*fmt == 'c') {
      out[pos++] = (char)va_arg(ap, int);
    } else if (*fmt == 'd') {
      long v = islong ? va_arg(ap, long) : (long)va_arg(ap, int);
      if (v < 0) put_uint(out, cap, &pos, (unsigned long)(-v), 10, 0, 1, width, zero);
      else put_uint(out, cap, &pos, (unsigned long)v, 10, 0, 0, width, zero);
    } else if (*fmt == 'u') {
      unsigned long v = islong ? va_arg(ap, unsigned long) : (unsigned long)va_arg(ap, unsigned int);
      put_uint(out, cap, &pos, v, 10, 0, 0, width, zero);
    } else if (*fmt == 'x' || *fmt == 'X') {
      unsigned int v = va_arg(ap, unsigned int);
      put_uint(out, cap, &pos, (unsigned long)v, 16, *fmt == 'X', 0, width, zero);
    }
    if (*fmt) fmt++;
  }
  va_end(ap);
  out[pos] = 0;
  return pos;
}

int lx_hexval(int c)
{
  if (c >= '0' && c <= '9') return c - '0';
  if (c >= 'a' && c <= 'f') return c - 'a' + 10;
  if (c >= 'A' && c <= 'F') return c - 'A' + 10;
  return -1;
}

/* ---------------- SHA-256 ---------------- */
static const uint32_t K256[64] = {
  0x428a2f98u,0x71374491u,0xb5c0fbcfu,0xe9b5dba5u,0x3956c25bu,0x59f111f1u,0x923f82a4u,0xab1c5ed5u,
  0xd807aa98u,0x12835b01u,0x243185beu,0x550c7dc3u,0x72be5d74u,0x80deb1feu,0x9bdc06a7u,0xc19bf174u,
  0xe49b69c1u,0xefbe4786u,0x0fc19dc6u,0x240ca1ccu,0x2de92c6fu,0x4a7484aau,0x5cb0a9dcu,0x76f988dau,
  0x983e5152u,0xa831c66du,0xb00327c8u,0xbf597fc7u,0xc6e00bf3u,0xd5a79147u,0x06ca6351u,0x14292967u,
  0x27b70a85u,0x2e1b2138u,0x4d2c6dfcu,0x53380d13u,0x650a7354u,0x766a0abbu,0x81c2c92eu,0x92722c85u,
  0xa2bfe8a1u,0xa81a664bu,0xc24b8b70u,0xc76c51a3u,0xd192e819u,0xd6990624u,0xf40e3585u,0x106aa070u,
  0x19a4c116u,0x1e376c08u,0x2748774cu,0x34b0bcb5u,0x391c0cb3u,0x4ed8aa4au,0x5b9cca4fu,0x682e6ff3u,
  0x748f82eeu,0x78a5636fu,0x84c87814u,0x8cc70208u,0x90befffau,0xa4506cebu,0xbef9a3f7u,0xc67178f2u
};

static uint32_t rotr(uint32_t x, int n) { return (x >> n) | (x << (32 - n)); }

typedef struct {
  uint32_t h[8];
  uint32_t w[64];
  uint64_t bits;
  uint8_t  buf[64];
  int      blen;
} Sha256;

static void sha_block(Sha256 *s, const uint8_t *p)
{
  int i;
  uint32_t a, b, c, d, e, f, g, h;
  for (i = 0; i < 16; i++)
    s->w[i] = ((uint32_t)p[i * 4] << 24) | ((uint32_t)p[i * 4 + 1] << 16) |
              ((uint32_t)p[i * 4 + 2] << 8) | (uint32_t)p[i * 4 + 3];
  for (i = 16; i < 64; i++) {
    uint32_t s0 = rotr(s->w[i - 15], 7) ^ rotr(s->w[i - 15], 18) ^ (s->w[i - 15] >> 3);
    uint32_t s1 = rotr(s->w[i - 2], 17) ^ rotr(s->w[i - 2], 19) ^ (s->w[i - 2] >> 10);
    s->w[i] = s->w[i - 16] + s0 + s->w[i - 7] + s1;
  }
  a = s->h[0]; b = s->h[1]; c = s->h[2]; d = s->h[3];
  e = s->h[4]; f = s->h[5]; g = s->h[6]; h = s->h[7];
  for (i = 0; i < 64; i++) {
    uint32_t S1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
    uint32_t ch = (e & f) ^ (~e & g);
    uint32_t t1 = h + S1 + ch + K256[i] + s->w[i];
    uint32_t S0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
    uint32_t maj = (a & b) ^ (a & c) ^ (b & c);
    uint32_t t2 = S0 + maj;
    h = g; g = f; f = e; e = d + t1;
    d = c; c = b; b = a; a = t1 + t2;
  }
  s->h[0] += a; s->h[1] += b; s->h[2] += c; s->h[3] += d;
  s->h[4] += e; s->h[5] += f; s->h[6] += g; s->h[7] += h;
}

static void sha_init(Sha256 *s)
{
  s->h[0] = 0x6a09e667u; s->h[1] = 0xbb67ae85u; s->h[2] = 0x3c6ef372u; s->h[3] = 0xa54ff53au;
  s->h[4] = 0x510e527fu; s->h[5] = 0x9b05688cu; s->h[6] = 0x1f83d9abu; s->h[7] = 0x5be0cd19u;
  s->bits = 0;
  s->blen = 0;
}

static void sha_update(Sha256 *s, const uint8_t *p, size_t n)
{
  size_t i;
  s->bits += (uint64_t)n * 8u;
  for (i = 0; i < n; i++) {
    s->buf[s->blen++] = p[i];
    if (s->blen == 64) { sha_block(s, s->buf); s->blen = 0; }
  }
}

static void sha_final(Sha256 *s, uint8_t out[32])
{
  uint64_t bits = s->bits;
  uint8_t pad = 0x80;
  int i;
  sha_update(s, &pad, 1);
  pad = 0;
  while (s->blen != 56) sha_update(s, &pad, 1);
  for (i = 7; i >= 0; i--) {
    uint8_t b = (uint8_t)(bits >> (i * 8));
    s->buf[s->blen++] = b;
  }
  sha_block(s, s->buf);
  s->blen = 0;
  for (i = 0; i < 8; i++) {
    out[i * 4]     = (uint8_t)(s->h[i] >> 24);
    out[i * 4 + 1] = (uint8_t)(s->h[i] >> 16);
    out[i * 4 + 2] = (uint8_t)(s->h[i] >> 8);
    out[i * 4 + 3] = (uint8_t)(s->h[i]);
  }
}

void sha256_hex(const uint8_t *data, size_t len, char out[65])
{
  static const char hex[] = "0123456789abcdef";
  Sha256 s;
  uint8_t d[32];
  int i;
  sha_init(&s);
  sha_update(&s, data, len);
  sha_final(&s, d);
  for (i = 0; i < 32; i++) {
    out[i * 2] = hex[d[i] >> 4];
    out[i * 2 + 1] = hex[d[i] & 15];
  }
  out[64] = 0;
}

/* ---------------- Base64 ---------------- */
void base64_encode(const uint8_t *data, size_t len, char *out, int cap)
{
  static const char tbl[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  int pos = 0;
  size_t i = 0;
  while (i + 2 < len && pos + 4 < cap) {
    uint32_t v = ((uint32_t)data[i] << 16) | ((uint32_t)data[i + 1] << 8) | data[i + 2];
    out[pos++] = tbl[(v >> 18) & 63];
    out[pos++] = tbl[(v >> 12) & 63];
    out[pos++] = tbl[(v >> 6) & 63];
    out[pos++] = tbl[v & 63];
    i += 3;
  }
  if (i < len && pos + 4 < cap) {
    uint32_t v = (uint32_t)data[i] << 16;
    if (i + 1 < len) v |= (uint32_t)data[i + 1] << 8;
    out[pos++] = tbl[(v >> 18) & 63];
    out[pos++] = tbl[(v >> 12) & 63];
    out[pos++] = (i + 1 < len) ? tbl[(v >> 6) & 63] : '=';
    out[pos++] = '=';
  }
  if (pos < cap) out[pos] = 0;
}

/* ---------------- CRC32 (IEEE, same as zip/png) ---------------- */
uint32_t crc32_calc(const uint8_t *data, size_t len)
{
  uint32_t crc = 0xFFFFFFFFu;
  size_t i;
  int b;
  for (i = 0; i < len; i++) {
    crc ^= data[i];
    for (b = 0; b < 8; b++)
      crc = (crc >> 1) ^ (0xEDB88320u & (uint32_t)(-(int32_t)(crc & 1)));
  }
  return ~crc;
}
