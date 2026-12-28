/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#include <stdint.h>
#include <string.h>

/* LLUDP message fields are little endian, even on unaligned boundaries. */
static inline uint32_t
read16(const uint8_t *p)
{
  return p[0] | (p[1] << 8);
}

static inline uint32_t
read32(const uint8_t *p)
{
  return read16(p) | (read16(p + 2) << 16);
}

static inline float
readFloat(const uint8_t *p)
{
  uint32_t bits = read32(p);
  float value;

  memcpy(&value, &bits, 4);
  return value;
}

static inline void
write32(uint8_t *p, uint32_t value)
{
  int i;

  for (i = 0; i < 4; i++)
    p[i] = value >> (8 * i);
}

static inline void
writeFloat(uint8_t *p, float value)
{
  uint32_t bits;

  memcpy(&bits, &value, 4);
  write32(p, bits);
}

