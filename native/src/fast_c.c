/* Portable versions of the fast helpers (PC build and tests).
 * On the TI-Nspire the same symbols come from asm/fast.S (ARM code).
 */
#include "lunix.h"

void lx_memcpy(void *dst, const void *src, size_t n)
{
  unsigned char *d = (unsigned char *)dst;
  const unsigned char *s = (const unsigned char *)src;
  while (n--) *d++ = *s++;
}

void lx_memset16(void *dst, uint16_t v, size_t count)
{
  uint16_t *d = (uint16_t *)dst;
  while (count--) *d++ = v;
}

size_t lx_strlen(const char *s)
{
  size_t n = 0;
  while (s[n]) n++;
  return n;
}
