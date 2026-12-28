/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import "SCAssets.h"
#import "SCProtocol.h"
#import "SCWire.h"
#include <openjpeg.h>
#include <zlib.h>
#include <arpa/inet.h>
#include <math.h>

typedef struct
{
  const unsigned char *data;
  size_t size, offset;
} Reader;

static OPJ_SIZE_T
readImage(void *buf, OPJ_SIZE_T count, void *context)
{
  Reader *r = context;

  count = MIN(count, r->size - r->offset);
  if (!count)
    return (OPJ_SIZE_T)-1;
  memcpy(buf, r->data + r->offset, count);
  r->offset += count;
  return count;
}

static OPJ_BOOL
seekImage(OPJ_OFF_T offset, void *context)
{
  Reader *r = context;

  if (offset < 0 || offset > r->size)
    return OPJ_FALSE;
  r->offset = offset;
  return OPJ_TRUE;
}

static OPJ_OFF_T
skipImage(OPJ_OFF_T offset, void *context)
{
  Reader *r = context;

  if (offset < 0 || offset > r->size - r->offset)
    return -1;
  r->offset += offset;
  return offset;
}

NSData *
SCDecodeTexture(NSData *data)
{
  Reader reader = {[data bytes], [data length], 0};
  opj_dparameters_t options;
  opj_image_t *image = NULL;
  opj_stream_t *stream;
  opj_codec_t *codec;
  NSMutableData *result = nil;
  SCImage *out;
  unsigned w, h, x, y, c;

  if (reader.size < 12)
    return nil;
  stream = opj_stream_default_create(OPJ_TRUE);
  codec = opj_create_decompress(reader.data[0] == 255 ? OPJ_CODEC_J2K
                                                       : OPJ_CODEC_JP2);
  opj_stream_set_user_data(stream, &reader, NULL);
  opj_stream_set_user_data_length(stream, reader.size);
  opj_stream_set_read_function(stream, readImage);
  opj_stream_set_skip_function(stream, skipImage);
  opj_stream_set_seek_function(stream, seekImage);
  opj_set_default_decoder_parameters(&options);
  if (!opj_setup_decoder(codec, &options)
      || !opj_read_header(stream, codec, &image)
      || !image->numcomps || image->numcomps > 4
      || image->x1 > 4096 || image->y1 > 4096
      || !opj_decode(codec, stream, image))
    goto done;
  for (c = 0; c < image->numcomps; c++)
    if (!image->comps[c].data || !image->comps[c].w || !image->comps[c].h
        || image->comps[c].prec > 16 || !image->comps[c].prec)
      goto done;
  w = MIN(1024, image->comps[0].w);
  h = MIN(1024, image->comps[0].h);
  result = [NSMutableData dataWithLength: sizeof(SCImage) + w*h*4];
  out = [result mutableBytes];
  out->width = w;
  out->height = h;
  for (y = 0; y < h; y++)
    for (x = 0; x < w; x++)
      for (c = 0; c < 4; c++)
        {
          unsigned index = image->numcomps <= 2 && c < 3 ? 0 : c;
          int value = 255;

          if (c == 3 && image->numcomps == 2)
            index = 1;
          if (index < image->numcomps)
            {
              opj_image_comp_t *comp = image->comps + index;

              value = comp->data[((h-1-y)*comp->h/h)*comp->w + x*comp->w/w];
              if (comp->sgnd)
                value += 1 << (comp->prec - 1);
              value = value * 255 / ((1 << comp->prec) - 1);
            }
          out->pixels[(y*w+x)*4+c] = value;
        }
done:
  opj_image_destroy(image);
  opj_destroy_codec(codec);
  opj_stream_destroy(stream);
  return result;
}

static const uint8_t *
take(Reader *r, size_t n)
{
  const uint8_t *p;

  if (n > r->size - r->offset)
    return NULL;
  p = r->data + r->offset;
  r->offset += n;
  return p;
}

static int
number(Reader *r)
{
  const uint8_t *p = take(r, 4);
  uint32_t v;

  if (!p)
    return -1;
  memcpy(&v, p, 4);
  return ntohl(v);
}

/* Binary LLSD containers are counted and carry an explicit end marker. */
static id
binary(Reader *r, int depth)
{
  const uint8_t *p = take(r, 1);
  int count, i;
  unsigned char type;
  id result;

  if (!p || depth > 16)
    return nil;
  type = *p;
  switch (type)
    {
      case 'i':
        return [NSNumber numberWithInt: number(r)];
      case 'r':
        {
          uint64_t bits = 0;
          double value;

          if (!(p = take(r, 8)))
            return nil;
          for (i = 0; i < 8; i++)
            bits = bits * 256 + p[i];
          memcpy(&value, &bits, 8);
          return isfinite(value) ? [NSNumber numberWithDouble: value] : nil;
        }
      case 'b': case 'k': case 's': case 'u':
        count = type == 'u' ? 16 : number(r);
        if (count < 0 || !(p = take(r, count)))
          return nil;
        if (type == 'b' || type == 'u')
          return [NSData dataWithBytes: p length: count];
        return AUTORELEASE([[NSString alloc] initWithBytes: p length: count
                                  encoding: NSUTF8StringEncoding]);
      case '0': case '1': case '!':
        return [NSNumber numberWithBool: type == '1'];
      case '{': case '[':
        count = number(r);
        if (count < 0 || count > 65536)
          return nil;
        result = type == '{' ? (id)[NSMutableDictionary dictionary]
                             : (id)[NSMutableArray array];
        for (i = 0; i < count; i++)
          {
            id key = type == '{' ? binary(r, depth + 1) : nil;
            id value = binary(r, depth + 1);

            if (!value || (type == '{'
                           && ![key isKindOfClass: [NSString class]]))
              return nil;
            if (key)
              [result setObject: value forKey: key];
            else
              [result addObject: value];
          }
        p = take(r, 1);
        return p && *p == (type == '{' ? '}' : ']') ? result : nil;
    }
  return nil;
}

static BOOL
domain(id map, int count, float *lo, float *hi)
{
  int i;
  id a, b;

  if (!map)
    return YES;
  if (![map isKindOfClass: [NSDictionary class]])
    return NO;
  a = [map objectForKey: @"Min"];
  b = [map objectForKey: @"Max"];
  if (![a isKindOfClass: [NSArray class]] || ![b isKindOfClass: [NSArray class]]
      || [a count] < count || [b count] < count)
    return NO;
  for (i = 0; i < count; i++)
    {
      if (![[a objectAtIndex: i] isKindOfClass: [NSNumber class]]
          || ![[b objectAtIndex: i] isKindOfClass: [NSNumber class]])
        return NO;
      lo[i] = [[a objectAtIndex: i] floatValue];
      hi[i] = [[b objectAtIndex: i] floatValue];
      if (fabs(lo[i]) > 65536 || fabs(hi[i]) > 65536)
        return NO;
    }
  return YES;
}

NSData *
SCDecodeMesh(NSData *data)
{
  Reader r = {[data bytes], [data length], 0};
  NSDictionary *header = binary(&r, 0);
  NSDictionary *lod;
  int offset, length, i;
  uLongf size = 16 * 1024 * 1024;
  NSMutableData *buffer, *vertices = [NSMutableData data];
  NSArray *faces;

  if (![header isKindOfClass: [NSDictionary class]])
    return nil;
  lod = [header objectForKey: @"high_lod"];
  if (![lod isKindOfClass: [NSDictionary class]]
      || ![[lod objectForKey: @"offset"] isKindOfClass: [NSNumber class]]
      || ![[lod objectForKey: @"size"] isKindOfClass: [NSNumber class]])
    return nil;
  offset = [[lod objectForKey: @"offset"] intValue];
  length = [[lod objectForKey: @"size"] intValue];
  if (offset < 0 || length <= 0 || r.offset + offset + length > r.size)
    return nil;
  buffer = [NSMutableData dataWithLength: size];
  if (uncompress([buffer mutableBytes], &size, r.data + r.offset + offset,
                 length) != Z_OK)
    return nil;
  r = (Reader){[buffer bytes], size, 0};
  faces = binary(&r, 0);
  if (![faces isKindOfClass: [NSArray class]])
    return nil;
  for (i = 0; i < [faces count]; i++)
    {
      NSDictionary *face = [faces objectAtIndex: i];
      NSData *pos, *indices, *uv;
      float lo[] = {-.5,-.5,-.5,0,0}, hi[] = {.5,.5,.5,1,1};
      int j, k;

      if (![face isKindOfClass: [NSDictionary class]])
        return nil;
      if ([face objectForKey: @"NoGeometry"])
        continue;
      pos = [face objectForKey: @"Position"];
      indices = [face objectForKey: @"TriangleList"];
      uv = [face objectForKey: @"TexCoord0"];
      if (![pos isKindOfClass: [NSData class]]
          || ![indices isKindOfClass: [NSData class]] || [indices length] % 6
          || (uv && ![uv isKindOfClass: [NSData class]])
          || !domain([face objectForKey: @"PositionDomain"], 3, lo, hi)
          || !domain([face objectForKey: @"TexCoord0Domain"], 2, lo+3, hi+3))
        return nil;
      for (j = 0; j < [indices length]; j += 2)
        {
          unsigned index = read16((const uint8_t *)[indices bytes] + j);
          SCVertex vertex = {0};

          if ((index+1)*6 > [pos length] || [vertices length] > 12000000)
            return nil;
          for (k = 0; k < 5; k++)
            {
              const uint8_t *p;
              float value;

              if (k < 3)
                p = (const uint8_t *)[pos bytes] + index*6 + k*2;
              else if ((index+1)*4 <= [uv length])
                p = (const uint8_t *)[uv bytes] + index*4 + (k-3)*2;
              else
                break;
              value = lo[k] + (hi[k]-lo[k]) * read16(p) / 65535.f;
              if (k < 3)
                vertex.position[k] = value;
              else
                vertex.uv[k-3] = value;
            }
          [vertices appendBytes: &vertex length: sizeof(vertex)];
        }
    }
  return [vertices length] ? vertices : nil;
}

/* Version 1.0 keyframe assets use little-endian quantised quaternions. */
static NSDictionary *
motion(NSData *data)
{
  const uint8_t *p = [data bytes], *end;
  float duration;
  int count;
  NSMutableDictionary *tracks = [NSMutableDictionary dictionary];

  if ([data length] < 41 || read32(p) != 1)
    return nil;
  end = p + [data length];
  duration = readFloat(p + 8);
  if (!(duration > 0 && duration < 86400))
    return nil;
  p = memchr(p + 12, 0, end - p - 12);
  if (!p || end - p < 29)
    return nil;
  p++;
  count = read32(p + 24);
  if (count < 1 || count > 256)
    return nil;
  [tracks setObject: [NSNumber numberWithFloat: duration] forKey: @"duration"];
  [tracks setObject: [NSNumber numberWithBool: read32(p+8) != 0]
             forKey: @"loop"];
  p += 28;
  while (count--)
    {
      const uint8_t *zero = memchr(p, 0, end - p);
      NSString *name;
      unsigned keys;

      if (!zero || end - zero < 9 || zero-p > 128)
        return nil;
      name = AUTORELEASE([[NSString alloc] initWithBytes: p length: zero-p
                                               encoding: NSUTF8StringEncoding]);
      p = zero + 5;
      keys = read32(p);
      p += 4;
      if (keys > 65536 || end-p < keys*8 + 4)
        return nil;
      if ([name hasPrefix: @"m"] && keys)
        [tracks setObject: [NSData dataWithBytes: p length: keys*8]
                   forKey: name];
      p += keys*8;
      keys = read32(p);
      p += 4;
      if (keys > 65536 || end-p < keys*8)
        return nil;
      p += keys*8;
    }
  return tracks;
}

@implementation SCAssets

- (id) initWithSimulator: (SCSimulator *)sim
{
  self = [super init];
  if (self)
    {
      ASSIGN(_sim, sim);
      _queue = [[NSOperationQueue alloc] init];
      [_queue setMaxConcurrentOperationCount: 4];
      _requested = [[NSMutableSet alloc] init];
    }
  return self;
}

- (void) stop
{
  _closed = YES;
  [_queue cancelAllOperations];
}

- (void) dealloc
{
  DESTROY(_queue);
  DESTROY(_sim);
  DESTROY(_ack);
  DESTROY(_requested);
  DEALLOC;
}

- (void) complete: (NSArray *)result
{
  NSString *type = [result objectAtIndex: 0];
  NSString *key = [result objectAtIndex: 1];
  id value = [result count] == 3 ? [result objectAtIndex: 2] : nil;

  if (_closed)
    return;
  if ([type isEqual: @"events"])
    {
      NSArray *events;
      NSEnumerator *list;
      id event;

      _polling = NO;
      _next = [NSDate timeIntervalSinceReferenceDate] + 2;
      if (![value isKindOfClass: [NSDictionary class]])
        return;
      events = [value objectForKey: @"events"];
      if (![events isKindOfClass: [NSArray class]])
        return;
      ASSIGN(_ack, [[value objectForKey: @"id"] description]);
      list = [events objectEnumerator];
      while ((event = [list nextObject]))
        if ([event isKindOfClass: [NSDictionary class]])
          [_sim event: event];
      _next = [NSDate timeIntervalSinceReferenceDate] + .2;
    }
  else if ([type isEqual: @"folder"])
    {
      NSArray *rows;
      int i;

      if (![value isKindOfClass: [NSDictionary class]])
        return;
      rows = [value objectForKey: @"folders"];
      if (![rows isKindOfClass: [NSArray class]] || ![rows count])
        return;
      value = [rows objectAtIndex: 0];
      if (![value isKindOfClass: [NSDictionary class]])
        return;
      for (i = 0; i < 2; i++)
        {
          NSEnumerator *list;
          NSDictionary *entry;

          rows = [value objectForKey: i ? @"items" : @"categories"];
          if (![rows isKindOfClass: [NSArray class]])
            continue;
          list = [rows objectEnumerator];
          while ((entry = [list nextObject]))
            {
              NSString *uid;
              uint8_t bytes[16];

              if (![entry isKindOfClass: [NSDictionary class]])
                continue;
              uid = [entry objectForKey: i ? @"item_id" : @"category_id"];
              if (SCBytes(uid, bytes)
                  && [[entry objectForKey: @"name"]
                    isKindOfClass: [NSString class]])
                [(i ? _sim->items : _sim->folders) setObject: entry
                  forKey: uid];
            }
        }
      _sim->revision++;
    }
  else if ([type isEqual: @"animation"])
    {
      if (value)
        [[_sim scene]->motions setObject: value forKey: key];
    }
  else if (value && _used + [value length] <= 128 * 1024 * 1024)
    {
      _used += [value length];
      [[_sim scene]->assets setObject: value forKey: key];
      _sim->revision++;
    }
  else
    [_sim record: [NSString stringWithFormat: @"Could not load %@ %@",
      type, key]];
}

- (void) load: (NSArray *)job
{
  ENTER_POOL
    NSString *type = [job objectAtIndex: 0];
    NSString *key = [job objectAtIndex: 1];
    NSString *post = [job count] > 3 ? [job objectAtIndex: 3] : nil;
    NSData *data = SCRequest([job objectAtIndex: 2], post, _sim->allowHTTP);
    id result = nil;

    if (post)
      result = SCParseLLSD(data);
    else if ([type isEqual: @"mesh"])
      result = SCDecodeMesh(data);
    else if ([type isEqual: @"texture"])
      result = SCDecodeTexture(data);
    else if ([type isEqual: @"animation"])
      result = motion(data);
    [self performSelectorOnMainThread: @selector(complete:)
      withObject: [NSArray arrayWithObjects: type, key, result, nil]
      waitUntilDone: NO];
  LEAVE_POOL
}

- (void) submit: (NSString *)type key: (NSString *)key url: (NSString *)url
           body: (NSString *)body
{
  NSArray *args = [NSArray arrayWithObjects: type, key, url, body, nil];
  NSInvocationOperation *operation = [[NSInvocationOperation alloc]
    initWithTarget: self selector: @selector(load:) object: args];

  if (body)
    [operation setQueuePriority: NSOperationQueuePriorityHigh];
  [_queue addOperation: operation];
  RELEASE(operation);
}

- (void) folder: (NSString *)uid
{
  NSString *url = [_sim->capabilities objectForKey:
    @"FetchInventoryDescendents2"];
  uint8_t bytes[16];

  if (!SCBytes(uid, bytes))
    return;
  if (![url length])
    {
      [_sim fetchFolder: uid];
      return;
    }
  ASSIGN(_sim->folder, uid);
  _sim->revision++;
  [self submit: @"folder" key: uid url: url body: [NSString stringWithFormat:
    @"<llsd><map><key>folders</key><array><map>"
    @"<key>folder_id</key><uuid>%@</uuid><key>owner_id</key><uuid>%@</uuid>"
    @"<key>sort_order</key><integer>0</integer>"
    @"<key>fetch_folders</key><boolean>true</boolean>"
    @"<key>fetch_items</key><boolean>true</boolean>"
    @"</map></array></map></llsd>", uid, SCUUID([_sim scene]->agent)]];
}

- (void) fetch: (NSString *)uid type: (NSString *)type
{
  uint8_t bytes[16];
  NSString *url;

  if (!SCBytes(uid, bytes) || !memcmp(bytes, (uint8_t[16]){0}, 16)
      || [_requested containsObject: uid] || [_requested count] >= 256)
    return;
  url = [_sim->capabilities objectForKey: @"ViewerAsset"];
  if (![url length] && ![type isEqual: @"animation"])
    url = [_sim->capabilities objectForKey:
      [type isEqual: @"mesh"] ? @"GetMesh2" : @"GetTexture"];
  if (![url length])
    return;
  [_requested addObject: uid];
  url = [NSString stringWithFormat: @"%@%@%@_id=%@", url,
    [url rangeOfString: @"?"].length ? @"&" : @"?", type, uid];
  [self submit: type key: uid url: url body: nil];
}

- (void) tick
{
  NSString *url = [_sim->capabilities objectForKey: @"EventQueueGet"];
  SCScene *scene = [_sim scene];
  NSEnumerator *list;
  NSData *entry;

  if (!_polling && [url length]
      && _next <= [NSDate timeIntervalSinceReferenceDate])
    {
      NSString *ack = _ack ? [NSString stringWithFormat:
        @"<integer>%lld</integer>", [_ack longLongValue]] : @"<undef/>";

      _polling = YES;
      [self submit: @"events" key: @"" url: url
        body: [NSString stringWithFormat:
        @"<llsd><map><key>ack</key>%@<key>done</key><boolean>false</boolean>"
        @"</map></llsd>", ack]];
    }
  if ([_queue operationCount] > 8 || [_requested count] >= 256
      || ![_sim->capabilities count])
    return;
  list = [scene->appearances objectEnumerator];
  while ([_queue operationCount] < 12 && (entry = [list nextObject]))
    {
      int i;

      for (i = 0; i < 3; i++)
        if ([entry length] >= 48)
          [self fetch: SCUUID((const uint8_t *)[entry bytes] + i * 16)
                 type: @"texture"];
    }
  list = [scene->animations objectEnumerator];
  while ([_queue operationCount] < 12 && (entry = [list nextObject]))
    {
      NSEnumerator *ids = [(NSArray *)entry objectEnumerator];
      NSString *uid;

      while ([_queue operationCount] < 12 && (uid = [ids nextObject]))
        [self fetch: uid type: @"animation"];
    }
  list = [scene->objects objectEnumerator];
  while ([_queue operationCount] < 12 && (entry = [list nextObject]))
    {
      const SCObject *obj = [entry bytes];

      if (obj->sculptType)
        [self fetch: SCUUID(obj->sculpt)
               type: obj->sculptType == 5 ? @"mesh" : @"texture"];
      if (obj->kind != 47 && memcmp(obj->texture, (uint8_t[16]){0}, 16))
        [self fetch: SCUUID(obj->texture) type: @"texture"];
    }
}

@end

