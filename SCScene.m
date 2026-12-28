/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import "SCScene.h"
#import "SCWire.h"
#include <math.h>

typedef struct
{
  const uint8_t *data;
  int offset, limit;
  BOOL failed;
} BitStream;

/* Low byte first, high bit first within each group of up to eight bits. */
static unsigned
bits(BitStream *s, int count)
{
  unsigned result = 0;
  int shift = 0;

  if (s->offset + count > s->limit)
    {
      s->failed = YES;
      return 0;
    }
  while (count)
    {
      int width = MIN(8, count);
      unsigned byte = 0;
      int i;

      for (i = 0; i < width; i++)
        {
          int k = s->offset++;

          byte = 2 * byte + ((s->data[k / 8] >> (7 - k % 8)) & 1);
        }
      result |= byte << shift;
      count -= width;
      shift += 8;
    }
  return result;
}

/* Expand the land layer's zigzag coefficients and apply a separable IDCT. */
static void
land(SCScene *scene, const uint8_t *p, int n)
{
  float basis[16][16];
  int x, y, k;
  BitStream stream;

  if (n < 7 || p[0] != 'L' || read16(p + 1) > n - 3 || p[5] != 16)
    return;
  stream = (BitStream){p + 3, 32, read16(p + 1) * 8, NO};
  for (x = 0; x < 16; x++)
    for (k = 0; k < 16; k++)
      basis[x][k] = k ? cos((2 * x + 1) * k * M_PI / 32) : M_SQRT1_2;
  while (!stream.failed)
    {
      int quant = bits(&stream, 8);
      uint32_t raw;
      float offset, factor, range;
      float freq[16][16] = {{0}}, temp[16][16] = {{0}};
      int patch, px, py, d;
      BOOL end = NO;

      if (quant == 97 || stream.failed)
        return;
      raw = bits(&stream, 32);
      memcpy(&offset, &raw, 4);
      range = bits(&stream, 16);
      factor = range / (8 * (1 << ((quant >> 4) + 2)));
      patch = bits(&stream, 10);
      px = patch >> 5;
      py = patch & 31;
      if (px >= 16 || py >= 16 || !isfinite(offset) || fabs(offset) > 65536)
        return;
      for (d = 0; d <= 30 && !end; d++)
        for (k = MAX(0, d - 15); k <= MIN(15, d); k++)
          {
            int sign;

            if (!bits(&stream, 1))
              continue;
            if (!bits(&stream, 1))
              {
                end = YES;
                break;
              }
            sign = bits(&stream, 1) ? -1 : 1;
            x = d % 2 ? d - k : k;
            y = d - x;
            freq[y][x] = sign * (1 + 2 * d)
                       * (int)bits(&stream, (quant & 15) + 2);
          }
      if (stream.failed)
        return;
      for (y = 0; y < 16; y++)
        for (x = 0; x < 16; x++)
          for (k = 0; k < 16; k++)
            temp[y][x] += basis[y][k] * freq[k][x];
      for (y = 0; y < 16; y++)
        for (x = 0; x < 16; x++)
          {
            float sum = 0;

            for (k = 0; k < 16; k++)
              sum += temp[y][k] * basis[x][k];
            scene->heights[16 * py + y][16 * px + x] =
              offset + range * 0.5f + factor * sum;
          }
      scene->patches[py][px] = YES;
      scene->dirty = scene->landDirty = YES;
    }
}

static BOOL
skipField(const uint8_t **cursor, const uint8_t *end, int width)
{
  const uint8_t *p = *cursor;
  int length;

  if (end - p < width)
    return NO;
  length = width == 1 ? *p : read16(p);
  if (end - p < width + length)
    return NO;
  *cursor += width + length;
  return YES;
}

static void
vector(float *v, const uint8_t *p)
{
  int i;

  for (i = 0; i < 3; i++)
    v[i] = readFloat(p + 4 * i);
}

void
SCPosition(const SCObject *obj, double t, float *out)
{
  float fraction = MIN(1., MAX(0., (t - obj->updated) * 10));
  int i;

  for (i = 0; i < 3; i++)
    out[i] = obj->previous[i] * (1 - fraction) + obj->position[i] * fraction;
}

static void
extras(SCObject *obj, const uint8_t *p, const uint8_t *end)
{
  int count;

  if (p >= end)
    return;
  count = *p++;
  while (count--)
    {
      uint32_t size;
      int type;

      if (end - p < 6)
        return;
      type = read16(p);
      size = read32(p + 2);
      p += 6;
      if (size > end - p)
        return;
      if ((type == 0x30 || type == 0x60) && size >= 17)
        {
          memcpy(obj->sculpt, p, 16);
          obj->sculptType = p[16] & 7;
        }
      p += size;
    }
}

/* Compose transforms without scaling child offsets. Limit cyclic links. */
static void
rotate(float *v, const float *q, float w)
{
  float t[3];
  int i;

  for (i = 0; i < 3; i++)
    t[i] = 2 * (q[(i+1)%3]*v[(i+2)%3] - q[(i+2)%3]*v[(i+1)%3]);
  for (i = 0; i < 3; i++)
    v[i] += w*t[i] + q[(i+1)%3]*t[(i+2)%3] - q[(i+2)%3]*t[(i+1)%3];
}

static float
scalar(const float *q)
{
  return sqrtf(MAX(0, 1-q[0]*q[0]-q[1]*q[1]-q[2]*q[2]));
}

BOOL
SCWorldObject(SCScene *scene, SCObject *obj)
{
  int depth = 0;

  while (obj->parent)
    {
      NSNumber *key = [NSNumber numberWithUnsignedInt: obj->parent];
      const SCObject *root = [[scene->objects objectForKey: key] bytes];
      float *b = obj->rotation;
      const float *a;
      float w, s, q[3], sign;
      int i;

      if (!root || ++depth > 12)
        return NO;
      if (root->kind == 47)
        {
          float height = root->scale[2];
          float offset[3] = {0,0,.15*height};

          switch (obj->attachment)
            {
              case 2: case 11: case 12: case 15: case 16: case 17:
                offset[2] = .41*height;
                break;
              case 5: case 6:
                offset[1] = (obj->attachment == 5 ? .16 : -.16)*height;
                offset[2] = -.11*height;
                break;
              case 7: case 8:
                offset[1] = (obj->attachment == 7 ? .05 : -.05)*height;
                offset[2] = -.45*height;
                break;
              case 9:
                offset[0] = -.1*height;
                break;
              default:
                break;
            }
          for (i = 0; i < 3; i++)
            {
              obj->position[i] += offset[i];
              obj->previous[i] += offset[i];
            }
        }
      a = root->rotation;
      w = scalar(a);
      s = scalar(b);
      sign = w*s < a[0]*b[0] + a[1]*b[1] + a[2]*b[2] ? -1 : 1;
      rotate(obj->position, a, w);
      rotate(obj->previous, a, w);
      for (i = 0; i < 3; i++)
        {
          obj->position[i] += root->position[i];
          obj->previous[i] += root->position[i];
          q[i] = sign * (w*b[i] + s*a[i] + a[(i+1)%3]*b[(i+2)%3]
                        - a[(i+2)%3]*b[(i+1)%3]);
        }
      memcpy(b, q, sizeof(q));
      obj->parent = root->parent;
    }
  return YES;
}

/* Return the closest bounding box hit along a unit ray. */
NSNumber *
SCRay(SCScene *scene, const float *origin, const float *dir, float *limit,
      BOOL solidOnly)
{
  NSEnumerator *keys = [scene->objects keyEnumerator];
  NSNumber *key, *hit = nil;

  while ((key = [keys nextObject]))
    {
      SCObject obj;
      float start = 0, end = *limit;
      int i;

      [[scene->objects objectForKey: key] getBytes: &obj];
      if (obj.local || (solidOnly && (obj.kind == 47 || obj.parent))
          || !SCWorldObject(scene, &obj))
        continue;
      for (i = 0; i < 3; i++)
        {
          float diff = obj.position[i] - origin[i];
          float half = obj.scale[i] * .5;

          if (fabsf(dir[i]) < .00001)
            {
              if (fabsf(diff) > half)
                break;
              continue;
            }
          start = MAX(start, diff/dir[i] - half/fabsf(dir[i]));
          end = MIN(end, diff/dir[i] + half/fabsf(dir[i]));
          if (start > end)
            break;
        }
      if (i == 3 && start > .01 && start < *limit)
        {
          hit = key;
          *limit = start;
        }
    }
  return hit;
}

static int
shape(int path, int profile)
{
  profile &= 15;
  if (path == 0x20 && profile == 5)
    return SCBall;
  if (path == 0x10 && profile == 0)
    return SCCylinder;
  if (path == 0x10 && profile >= 2 && profile <= 4)
    return SCPrism;
  return SCBox;
}

/* Find the packed path and profile after optional compressed fields. */
static int
compressedShape(SCObject *obj, const uint8_t *p, const uint8_t *end,
                unsigned flags)
{
  int count, i;

  if (flags & 128)
    {
      if (end - p < 12)
        return SCBox;
      p += 12;
    }
  if (flags & 32)
    {
      if (end - p < 4)
        return SCBox;
      obj->parent = read32(p);
      p += 4;
    }
  if (flags & 3)
    return SCBox;
  for (i = 0; i < 2; i++)
    if (flags & (i ? 512 : 4))
      {
        const uint8_t *zero = memchr(p, 0, end - p);

        if (!zero || end - zero < (i ? 1 : 5))
          return SCBox;
        p = zero + (i ? 1 : 5);
      }
  if (flags & 8)
    {
      if (end - p < 86)
        return SCBox;
      p += 86;
    }
  if (p == end)
    return SCBox;
  extras(obj, p, end);
  count = *p++;
  while (count--)
    {
      if (end - p < 6 || read32(p + 2) > end - p - 6)
        return SCBox;
      p += 6 + read32(p + 2);
    }
  if (flags & 16)
    {
      if (end - p < 25)
        return SCBox;
      p += 25;
    }
  if (flags & 256)
    {
      const uint8_t *zero = memchr(p, 0, end - p);

      if (!zero)
        return SCBox;
      p = zero + 1;
    }
  if (end - p >= 43 && read32(p + 23) >= 16)
    memcpy(obj->texture, p + 27, 16);
  return end - p >= 23 ? shape(p[0], p[16]) : SCBox;
}

@implementation SCScene

- (id) init
{
  self = [super init];
  if (self)
    {
      objects = [[NSMutableDictionary alloc] init];
      appearances = [[NSMutableDictionary alloc] init];
      animations = [[NSMutableDictionary alloc] init];
      motions = [[NSMutableDictionary alloc] init];
      starts = [[NSMutableDictionary alloc] init];
      textures = [[NSMutableDictionary alloc] init];
      assets = [[NSMutableDictionary alloc] init];
      simulatorSun = reflections = YES;
      dayLength = 14400;
      phase = 1.1;
      drawDistance = 192;
      center[0] = center[1] = 128;
      center[2] = 25;
      water = 20;
      pitch = .24;
      distance = 5.2;
    }
  return self;
}

- (void) dealloc
{
  DESTROY(localID);
  DESTROY(selected);
  DESTROY(appearances);
  DESTROY(animations);
  DESTROY(assets);
  DESTROY(motions);
  DESTROY(starts);
  DESTROY(textures);
  DESTROY(objects);
  DEALLOC;
}

/* Camera centre and an orthonormal at/left/up basis for AgentUpdate. */
- (void) camera: (float *)camera time: (double)t
{
  float angle = heading + orbit;
  float x = cosf(angle), y = sinf(angle), cp = cosf(pitch), sp = sinf(pitch);
  const SCObject *obj = localID
    ? [[objects objectForKey: localID] bytes] : NULL;
  int i;

  SCObject world;

  if (obj && (world = *obj, SCWorldObject(self, &world)))
    SCPosition(&world, t, camera);
  else
    memcpy(camera, center, sizeof(center));
  camera[2] += .38;
  camera[3] = x * cp;
  camera[4] = y * cp;
  camera[5] = -sp;
  camera[6] = -y;
  camera[7] = x;
  camera[8] = 0;
  camera[9] = x * sp;
  camera[10] = y * sp;
  camera[11] = cp;
  {
    float dir[] = {-camera[3], -camera[4], -camera[5]};
    float limit = distance;

    if (SCRay(self, camera, dir, &limit, YES))
      limit = MAX(.15, limit - .2);
    for (i = 0; i < 3; i++)
      camera[i] += limit * dir[i];
  }
}

- (void) readMessage: (int)message bytes: (const uint8_t *)p size: (int)n
{
  const uint8_t *end = p + n;
  int count;

  if (message == 11)
    {
      land(self, p, n);
      return;
    }
  if (message == 16 && n > 0)
    {
      count = *p++;
      while (count-- && end - p >= 4)
        {
          NSNumber *key = [NSNumber numberWithUnsignedInt: read32(p)];

          if ([key isEqual: localID])
            DESTROY(localID);
          [objects removeObjectForKey: key];
          p += 4;
          dirty = YES;
        }
      return;
    }
  if (n < 11)
    return;
  p += 10;
  count = *p++;
  while (count--)
    {
      SCObject obj = {0};
      NSNumber *key;
      int i, size;

      if (message == 13)
        {
          const uint8_t *block;

          if (end - p < 6)
            return;
          size = read16(p + 4);
          block = p + 6;
          if (size < 84 || end - block < size)
            return;
          p = block + size;
          key = [NSNumber numberWithUnsignedInt: read32(block + 16)];
          obj.kind = block[20];
          obj.attachment = (block[21] << 4) | (block[21] >> 4);
          obj.material = block[26];
          vector(obj.scale, block + 28);
          vector(obj.position, block + 40);
          vector(obj.rotation, block + 52);
          memcpy(obj.uuid, block, 16);
          obj.local = obj.kind == 47 && !memcmp(block, agent, 16);
          obj.shape = compressedShape(&obj, block + 84, p, read32(block + 64));
        }
      else if (message == 12)
        {
          const uint8_t *motion;

          if (end - p < 41)
            return;
          key = [NSNumber numberWithUnsignedInt: read32(p)];
          memcpy(obj.uuid, p + 5, 16);
          obj.kind = p[25];
          obj.attachment = (p[4] << 4) | (p[4] >> 4);
          obj.local = obj.kind == 47 && !memcmp(p + 5, agent, 16);
          obj.material = p[26];
          vector(obj.scale, p + 28);
          size = p[40];
          motion = p + 41;
          if (end - motion < size + 31)
            return;
          p = motion + size;
          obj.parent = read32(p);
          obj.shape = shape(p[8], p[9]);
          p += 31;
          if (end - p >= 18 && read16(p) >= 16)
            memcpy(obj.texture, p + 2, 16);
          /* Texture, animation, name, data, text, colour, media, particles,
             extra parameters, sound and joint fields. */
          if (!skipField(&p, end, 2) || !skipField(&p, end, 1)
              || !skipField(&p, end, 2) || !skipField(&p, end, 2)
              || !skipField(&p, end, 1) || end - p < 4)
            return;
          p += 4;
          if (!skipField(&p, end, 1) || !skipField(&p, end, 1)
              || p >= end || end - p < 1 + *p)
            return;
          extras(&obj, p + 1, p + 1 + *p);
          if (!skipField(&p, end, 1) || end - p < 66)
            return;
          p += 66;
          if (size == 60 || size == 76)
            {
              vector(obj.position, motion + size - 60);
              vector(obj.rotation, motion + size - 24);
            }
          else if (size == 32 || size == 48)
            {
              motion += size - 32;
              for (i = 0; i < 3; i++)
                {
                  obj.position[i] = (read16(motion + i * 2) / 65535.f - .25f)
                                  * (i == 2 ? 1024 : 512);
                  obj.rotation[i] = read16(motion + 18 + i * 2) / 32767.5 - 1;
                }
            }
          else
            continue;
        }
      else if (message == 15)
        {
          const uint8_t *block;
          NSData *old;

          if (p >= end)
            return;
          block = p + 1;
          size = *p;
          if (size < 18 || !skipField(&p, end, 1) || !skipField(&p, end, 2))
            return;
          key = [NSNumber numberWithUnsignedInt: read32(block)];
          old = [objects objectForKey: key];
          if (!old || (block[5] && size < 34))
            continue;
          [old getBytes: &obj];
          size -= block[5] ? 22 : 6;
          block += block[5] ? 22 : 6;
          vector(obj.position, block);
          if (size >= 32)
            {
              float sign = read16(block + 30) < 32768 ? -1 : 1;

              for (i = 0; i < 3; i++)
                obj.rotation[i] = sign * (read16(block + 24 + 2 * i)
                                           / 32767.5 - 1);
            }
        }
      else
        return;
      obj.sitting = obj.parent && obj.kind == 47;
      for (i = 0; i < 3; i++)
        if (!(fabs(obj.position[i]) < 65536 && obj.scale[i] > 0
              && obj.scale[i] <= 4096 && fabs(obj.rotation[i]) <= 1))
          break;
      if (i == 3 && ([objects count] < 16384 || [objects objectForKey: key]))
        {
          const SCObject *old = [[objects objectForKey: key] bytes];

          obj.updated = [NSDate timeIntervalSinceReferenceDate];
          memcpy(obj.previous, obj.position, sizeof(obj.position));
          if (obj.kind == 47 && old && old->kind == 47)
            {
              float step = hypotf(obj.position[0] - old->position[0],
                                  obj.position[1] - old->position[1]);

              if (step < 5 && fabs(obj.position[2] - old->position[2]) < 5)
                {
                  SCPosition(old, obj.updated, obj.previous);
                  obj.walkingUntil = step > .005 ? obj.updated + .23
                                                 : old->walkingUntil;
                }
            }
          if (obj.local)
            {
              ASSIGN(localID, key);
              SCObject resolved = obj;

              if (SCWorldObject(self, &resolved))
                memcpy(center, resolved.position, sizeof(center));
            }
          else if ([localID isEqual: key])
            DESTROY(localID);
          [objects setObject: [NSData dataWithBytes: &obj length: sizeof(obj)]
                     forKey: key];
          dirty = YES;
        }
    }
}

@end

