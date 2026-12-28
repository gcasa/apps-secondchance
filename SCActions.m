/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import "SCSimulator.h"
#import "SCProtocol.h"
#import "SCWire.h"
#include <arpa/inet.h>
#include <math.h>
#include <uuid/uuid.h>

static NSString *
string(const uint8_t *p, int n)
{
  if (n && !p[n-1])
    n--;
  return AUTORELEASE([[NSString alloc] initWithBytes: p length: n
                                            encoding: NSUTF8StringEncoding]);
}

static int
putText(uint8_t *p, NSString *text, int width)
{
  NSData *data = [text dataUsingEncoding: NSUTF8StringEncoding];
  int n = [data length] + 1;

  if (n > (width == 1 ? 255 : 1024))
    return 0;
  p[0] = n;
  if (width == 2)
    p[1] = n >> 8;
  if (n > 1)
    memcpy(p + width, [data bytes], n - 1);
  p[width + n - 1] = 0;
  return n + width;
}

static void
putVector(uint8_t *p, const float *v)
{
  int i;

  for (i = 0; i < 3; i++)
    writeFloat(p + i * 4, v[i]);
}

static NSDictionary *
first(id list)
{
  if ([list isKindOfClass: [NSArray class]] && [list count])
    list = [list objectAtIndex: 0];
  return [list isKindOfClass: [NSDictionary class]] ? list : nil;
}

/* Baked head, upper and lower texture faces use indices 8, 9 and 10. */
static NSData *
appearance(const uint8_t *p, int size)
{
  uint8_t layers[48];
  int i, offset = 16;
  NSMutableData *data;

  if (size < 17)
    return nil;
  for (i = 0; i < 3; i++)
    memcpy(layers + 16*i, p, 16);
  while (offset < size && p[offset])
    {
      unsigned mask = 0;
      int count = 0;

      do
        {
          if (offset >= size || ++count > 5)
            return nil;
          mask = (mask << 7) | (p[offset] & 127);
        }
      while (p[offset++] & 128);
      if (size - offset < 16)
        return nil;
      for (i = 0; i < 3; i++)
        if (mask & (256 << i))
          memcpy(layers + 16*i, p + offset, 16);
      offset += 16;
    }
  data = [NSMutableData dataWithBytes: layers length: sizeof(layers)];
  return data;
}

@implementation SCSimulator (Actions)

- (void) transcript: (NSString *)text
{
  if ([history count] >= 300)
    [history removeObjectAtIndex: 0];
  if ([text length])
    [history addObject: text];
  revision++;
}

- (void) record: (NSString *)text
{
  ASSIGNCOPY(notice, text);
  [self transcript: text];
}

- (void) setup
{
  NSEnumerator *list = [[login objectForKey: @"buddy-list"] objectEnumerator];
  NSDictionary *item;
  uint8_t names[1 + 16 * 64] = {0};

  while ((item = [list nextObject]))
    {
      NSString *uid = [first(item) objectForKey: @"buddy_id"];

      if (![uid isKindOfClass: [NSString class]]
          || !SCBytes(uid, names + 1 + 16 * names[0]))
        continue;
      [friends setObject: uid forKey: uid];
      if (++names[0] == 64)
        {
          [self send: 0x100eb data: names length: sizeof(names) reliable: YES];
          names[0] = 0;
        }
    }
  if (names[0])
    [self send: 0x100eb data: names length: 1 + 16 * names[0] reliable: YES];
  list = [[login objectForKey: @"inventory-skeleton"] objectEnumerator];
  while ((item = [list nextObject]))
    {
      NSString *key = [first(item) objectForKey: @"folder_id"];

      if ([key isKindOfClass: [NSString class]])
        [folders setObject: item forKey: key];
    }
  ASSIGN(folder, [first([login objectForKey: @"inventory-root"])
                    objectForKey: @"folder_id"]);
  [self send: 0x10182 data: _identity length: 32 reliable: YES];
  [self send: 0x1017d data: _identity length: 32 reliable: YES];
  revision++;
}

- (void) chat: (NSString *)text to: (NSString *)target group: (BOOL)group
{
  uint8_t data[1450] = {0};
  int size, i;
  NSString *name;

  if (![text length] || [text lengthOfBytesUsingEncoding:
        NSUTF8StringEncoding] > 1023)
    {
      [self record: @"Enter 1 to 1023 bytes of text."];
      return;
    }
  memcpy(data, _identity, 32);
  if (![target length])
    {
      size = putText(data + 32, text, 2);
      data[32 + size] = 1;
      [self send: 0x10050 data: data length: 37 + size reliable: YES];
      return;
    }
  if (!SCBytes(target, data + 33))
    {
      [self record: @"Choose a recipient or enter a UUID."];
      return;
    }
  putVector(data + 69, _scene->center);
  data[81] = group ? 0 : 1;
  data[82] = group ? ([joinedGroups containsObject: target] ? 17 : 15) : 0;
  for (i = 0; i < 16; i++)
    data[83 + i] = data[33 + i] ^ (group ? 0 : _identity[i]);
  size = 103 + putText(data + 103, [login objectForKey: @"first_name"], 1);
  size += putText(data + size, text, 2);
  [self send: 0x100fe data: data length: size + 7 reliable: YES];
  name = [(group ? groups : friends) objectForKey: target];
  [self transcript: [NSString stringWithFormat: @"Me → %@   %@",
    name ? name : target, text]];
}

- (void) activate: (NSString *)group
{
  uint8_t data[48];

  memcpy(data, _identity, 32);
  if (SCBytes(group, data + 32))
    [self send: 0x10170 data: data length: 48 reliable: YES];
}

- (void) select: (NSNumber *)key
{
  uint8_t data[37] = {0};

  if ([_scene->selected isEqual: key])
    return;
  memcpy(data, _identity, 32);
  data[32] = 1;
  if (_scene->selected)
    {
      write32(data + 33, [_scene->selected unsignedIntValue]);
      [self send: 0x1006f data: data length: 37 reliable: YES];
    }
  ASSIGN(_scene->selected, key);
  if (key)
    {
      write32(data + 33, [key unsignedIntValue]);
      [self send: 0x1006e data: data length: 37 reliable: YES];
    }
  revision++;
}

- (void) action: (NSString *)name vector: (float *)v
{
  uint8_t data[160] = {0};
  NSNumber *key = _scene->selected;
  const SCObject *obj = key
    ? [[_scene->objects objectForKey: key] bytes] : NULL;
  uint32_t local = [key unsignedIntValue];
  float scale[] = {1,1,1};

  memcpy(data, _identity, 32);
  if ([name isEqual: @"Stand"])
    _scene->controls |= 65536;
  else if ([name hasPrefix: @"Build "])
    {
      data[48] = 9;
      data[49] = 3;
      data[54] = [name isEqual: @"Build sphere"] ? 32 : 16;
      data[55] = data[54] == 32 ? 5 : [name isEqual: @"Build box"];
      data[60] = data[61] = 100;
      data[77] = 1;
      putVector(data + 78, _scene->center);
      putVector(data + 90, v);
      data[118] = 1;
      putVector(data + 119, scale);
      [self send: 0xff01 data: data length: 144 reliable: YES];
    }
  else if (!obj)
    [self record: @"Select an object in the world first."];
  else if ([name isEqual: @"Touch"])
    {
      write32(data + 32, local);
      [self send: 0x10075 data: data length: 49 reliable: YES];
      [self send: 0x10077 data: data length: 37 reliable: YES];
    }
  else if ([name isEqual: @"Sit"])
    {
      memcpy(data + 32, obj->uuid, 16);
      [self send: 6 data: data length: 60 reliable: YES];
    }
  else if ([name isEqual: @"Take copy"])
    {
      data[48] = 1;
      if (!SCBytes(folder, data + 49))
        return;
      uuid_generate(data + 65);
      data[81] = data[83] = 1;
      write32(data + 84, local);
      [self send: 0x10123 data: data length: 88 reliable: YES];
    }
  else if ([name isEqual: @"Move"] || [name isEqual: @"Scale"])
    {
      data[32] = 1;
      write32(data + 33, local);
      data[37] = [name isEqual: @"Move"] ? 1 : 4;
      data[38] = 12;
      putVector(data + 39, v);
      [self send: 0xff02 data: data length: 51 reliable: YES];
    }
}

- (void) search: (NSString *)name
{
  uint8_t data[300] = {0};
  int i, size;

  memcpy(data, _identity, 32);
  if ([name length])
    {
      size = putText(data + 41, name, 1);
      if (size)
        [self send: 0x10198 data: data length: 41 + size reliable: YES];
    }
  else
    {
      for (i = 0; i < 4; i++)
        {
          int value = (i < 2 ? mapX : mapY) + (i % 2 ? 3 : -3);

          value = MAX(0, MIN(65535, value));
          data[41 + i*2] = value;
          data[42 + i*2] = value >> 8;
        }
      [self send: 0x10197 data: data length: 49 reliable: YES];
    }
}

- (void) teleportX: (unsigned)x y: (unsigned)y position: (float *)pos
{
  uint8_t data[64] = {0};

  memcpy(data, _identity, 32);
  write32(data + 32, y * 256);
  write32(data + 36, x * 256);
  putVector(data + 40, pos);
  writeFloat(data + 52, 1);
  [self send: 0x1003f data: data length: 64 reliable: YES];
  [self record: @"Teleport requested."];
}

- (void) fetchFolder: (NSString *)value
{
  uint8_t data[70] = {0};

  if (!SCBytes(value, data + 32))
    return;
  ASSIGN(folder, value);
  memcpy(data, _identity, 32);
  memcpy(data + 48, _identity, 16);
  data[68] = data[69] = 1;
  [self send: 0x10115 data: data length: 70 reliable: YES];
  revision++;
}

- (void) wear: (NSDictionary *)slots
{
  uint8_t data[33 + 17*17] = {0};
  int i;

  memcpy(data, _identity, 32);
  for (i = 0; i <= 16; i++)
    {
      NSString *key = [NSString stringWithFormat: @"%d", i];

      if (SCBytes([slots objectForKey: key], data + 33 + data[32]*17))
        {
          data[49 + data[32]*17] = i;
          data[32]++;
        }
    }
  if (data[32])
    {
      [self send: 0x1017f data: data length: 33 + data[32]*17 reliable: YES];
      [self send: 0x1017d data: _identity length: 32 reliable: YES];
      [self record: @"Requested wearable update."];
    }
}

- (void) inventory: (NSString *)action item: (NSDictionary *)entry
              name: (NSString *)name
{
  uint8_t data[1024] = {0};
  NSString *uid = [entry objectForKey: @"item_id"];
  int size;

  memcpy(data, _identity, 32);
  if ([action isEqual: @"New folder"] && [name length])
    {
      uuid_generate(data + 32);
      if (!SCBytes(folder, data + 48))
        return;
      data[64] = 255;
      size = putText(data + 65, name, 1);
      if (size)
        [self send: 0x10111 data: data length: 65 + size reliable: YES];
    }
  else if ([action isEqual: @"Rename"] && [name length])
    {
      if (!SCBytes(uid, data + 34) || !SCBytes(folder, data + 50))
        return;
      data[33] = 1;
      size = putText(data + 66, name, 1);
      if (size)
        [self send: 0x1010c data: data length: 66 + size reliable: YES];
    }
  else if ([action isEqual: @"Detach"] && SCBytes(uid, data + 16))
    [self send: 0x1018d data: data length: 32 reliable: YES];
  else if ([action isEqual: @"Attach"] && SCBytes(uid, data + 32))
    {
      memcpy(data + 48, _identity, 16);
      write32(data + 65, [[entry objectForKey: @"flags"] intValue]);
      size = putText(data + 81, [entry objectForKey: @"name"], 1);
      if (size)
        [self send: 0x1018b data: data length: 83 + size reliable: YES];
    }
  else if ([action isEqual: @"Wear"] && [wearables count]
           && SCBytes(uid, data + 33))
    {
      int slot = [[entry objectForKey: @"flags"] intValue] & 255;
      NSString *type = [[entry objectForKey: @"type"] description];
      NSMutableDictionary *slots = [NSMutableDictionary
        dictionaryWithDictionary: wearables];

      if (slot > 16 || !([type isEqual: @"clothing"] || [type isEqual: @"5"]
          || [type isEqual: @"bodypart"] || [type isEqual: @"13"]))
        {
          [self record: @"Select clothing or a body part to wear."];
          return;
        }
      [slots setObject: uid forKey: [NSString stringWithFormat: @"%d", slot]];
      [self wear: slots];
    }
  else
    [self record: @"Check the item, name and grid wearable support."];
}

- (void) event: (NSDictionary *)event
{
  NSString *message = [event objectForKey: @"message"];
  NSDictionary *body = first([event objectForKey: @"body"]);

  if ([message isEqual: @"TeleportFinish"]
      || [message isEqual: @"CrossedRegion"])
    {
      BOOL crossed = [message isEqual: @"CrossedRegion"];
      NSDictionary *info = first([body objectForKey:
        crossed ? @"RegionData" : @"Info"]);
      id ip = [info objectForKey: @"SimIP"];
      id port = [info objectForKey: @"SimPort"];
      id url = [info objectForKey: @"SeedCapability"];
      char host[INET_ADDRSTRLEN];

      if ([ip isKindOfClass: [NSData class]] && [ip length] == 4
          && inet_ntop(AF_INET, [ip bytes], host, sizeof(host)))
        ip = [NSString stringWithUTF8String: host];
      if ([ip isKindOfClass: [NSString class]]
          && [port isKindOfClass: [NSString class]]
          && [url isKindOfClass: [NSString class]])
        {
          NSMutableDictionary *next = [NSMutableDictionary
            dictionaryWithDictionary: login];

          [next setObject: ip forKey: @"sim_ip"];
          [next setObject: port forKey: @"sim_port"];
          [next setObject: url forKey: @"seed_capability"];
          ASSIGN(destination, next);
        }
    }
  else if ([message isEqual: @"AgentGroupDataUpdate"])
    {
      NSArray *entries = [body objectForKey: @"GroupData"];
      NSEnumerator *list;
      NSDictionary *entry;

      if (![entries isKindOfClass: [NSArray class]])
        return;
      list = [entries objectEnumerator];
      while ((entry = first([list nextObject])))
        {
          id name = [entry objectForKey: @"GroupName"];
          id uid = [entry objectForKey: @"GroupID"];

          if ([uid isKindOfClass: [NSString class]]
              && [name isKindOfClass: [NSString class]])
            [groups setObject: name forKey: uid];
        }
      revision++;
    }
  else if ([message isEqual: @"ChatterBoxSessionStartReply"])
    {
      NSString *uid = [body objectForKey: @"session_id"];

      if ([uid isKindOfClass: [NSString class]]
          && [[[body objectForKey: @"success"] description] boolValue])
        [joinedGroups addObject: uid];
    }
  else if ([message isEqual: @"ChatterBoxInvitation"])
    {
      NSDictionary *im = first([body objectForKey: @"instantmessage"]);
      NSDictionary *params = first([im objectForKey: @"message_params"]);

      if (params)
        [self transcript: [NSString stringWithFormat: @"%@   %@",
          [params objectForKey: @"from_name"],
          [params objectForKey: @"message"]]];
    }
}

- (void) inventoryReply: (const uint8_t *)p length: (int)n
{
  int i, count;
  const uint8_t *end = p + n;

  if (n < 57 || memcmp(p, _identity, 16))
    return;
  count = p[56];
  p += 57;
  for (i = 0; i < count; i++)
    {
      if (end - p < 34 || end - p < 34 + p[33])
        return;
      if (p[33] && memcmp(p, (uint8_t[16]){0}, 16))
        [folders setObject: [NSDictionary dictionaryWithObjectsAndKeys:
          SCUUID(p), @"folder_id", SCUUID(p + 16), @"parent_id",
          string(p + 34, p[33]), @"name", nil] forKey: SCUUID(p)];
      p += 34 + p[33];
    }
  if (p == end)
    return;
  count = *p++;
  for (i = 0; i < count; i++)
    {
      int size;

      if (end - p < 129 || end - p < 130 + p[128])
        return;
      size = 130 + p[128] + p[129 + p[128]] + 8;
      if (end - p < size)
        return;
      if (p[128] && memcmp(p, (uint8_t[16]){0}, 16))
        [items setObject: [NSDictionary dictionaryWithObjectsAndKeys:
          SCUUID(p), @"item_id", SCUUID(p + 16), @"parent_id",
          SCUUID(p + 101), @"asset_id",
          [NSNumber numberWithInt: p[117]], @"type",
          [NSNumber numberWithUnsignedInt: read32(p + 119)], @"flags",
          string(p + 129, p[128]), @"name", nil] forKey: SCUUID(p)];
      p += size;
    }
  revision++;
}

- (void) incoming: (int)message bytes: (const uint8_t *)p size: (int)n
{
  int i, offset, length;
  NSString *name, *text;

  switch (message)
    {
      case 0x1008b:
      case 0x100fe:
        offset = message == 0x1008b ? 0 : 103;
        if (n <= offset || n < offset + 1 + p[offset])
          return;
        name = string(p + offset + 1, p[offset]);
        offset += 1 + p[offset] + (message == 0x1008b ? 47 : 0);
        if (n < offset + 2 || n < offset + 2 + read16(p + offset))
          return;
        text = string(p + offset + 2, read16(p + offset));
        if ([text length])
          [self transcript: [NSString stringWithFormat: @"%@%@   %@",
            message == 0x1008b ? @"" : @"IM · ", name, text]];
        if (message == 0x100fe && name)
          [friends setObject: name forKey: SCUUID(p)];
        break;
      case 0x10086:
      case 0x1004a:
        offset = message == 0x10086 ? 0 : 16;
        if (n > offset && n >= offset + 1 + p[offset])
          [self record: string(p + offset + 1, p[offset])];
        break;
      case 0x100ec:
        offset = 1;
        for (i = 0; n && i < p[0]; i++)
          {
            const uint8_t *entry = p + offset;

            if (n - offset < 18 || n - offset < 18 + entry[16])
              return;
            length = 18 + entry[16] + entry[17 + entry[16]];
            if (n - offset < length)
              return;
            name = [NSString stringWithFormat: @"%@ %@",
              string(entry + 17, entry[16]),
              string(entry + 18 + entry[16], entry[17 + entry[16]])];
            [friends setObject: name forKey: SCUUID(entry)];
            offset += length;
            revision++;
          }
        break;
      case 0x10142:
      case 0x10143:
        for (i = 0; n && i < p[0] && n >= 17 + i * 16; i++)
          {
            name = [friends objectForKey: SCUUID(p + 1 + i * 16)];
            if (name)
              [self record: [NSString stringWithFormat: @"%@ is %@.", name,
                message == 0x10142 ? @"online" : @"offline"]];
          }
        break;
      case 0x10185:
        offset = 17;
        for (i = 0; n >= 17 && i < p[16]; i++)
          {
            const uint8_t *entry = p + offset;

            if (n - offset < 46 || n - offset < 46 + entry[45])
              return;
            name = string(entry + 46, entry[45]);
            if (name)
              [groups setObject: name forKey: SCUUID(entry)];
            offset += 46 + entry[45];
            revision++;
          }
        break;
      case 0x10199:
        offset = 21;
        for (i = 0; n >= 21 && i < p[20]; i++)
          {
            const uint8_t *entry = p + offset;

            if (n - offset < 28 || n - offset < 28 + entry[4])
              return;
            name = string(entry + 5, entry[4]);
            if ([name length])
              [regions setObject: [NSString stringWithFormat: @"%u %u",
                read16(entry), read16(entry + 2)] forKey: name];
            offset += 28 + entry[4];
            revision++;
          }
        break;
      case 0x10116:
        [self inventoryReply: p length: n];
        break;
      case 0x1017e:
        if (n >= 37 && n >= 37 + p[36]*33)
          {
            [wearables removeAllObjects];
            for (i = 0; i < p[36]; i++)
              [wearables setObject: SCUUID(p + 37 + i*33)
                forKey: [NSString stringWithFormat: @"%d", p[69 + i*33]]];
            revision++;
          }
        break;
      case 21:
        if (n >= 41 && _scene->selected)
          [self send: 7 data: _identity length: 32 reliable: YES];
        break;
      case 0x10040:
        if (n >= 32 && !memcmp(p, _identity, 16))
          {
            for (i = 0; i < 3; i++)
              if (fabs(readFloat(p + 20 + 4*i)) < 65536)
                _scene->center[i] = readFloat(p + 20 + 4*i);
            [self record: @"Local teleport completed."];
          }
        break;
      case 0x10096:
        if (n >= 32 && _scene->simulatorSun)
          {
            for (i = 0; i < 3; i++)
              if (fabs(readFloat(p + 16 + 4*i)) <= 1)
                _scene->sun[i] = readFloat(p + 16 + 4*i);
            _scene->dayLength = MAX(60, read32(p + 8));
            _scene->phase = atan2(_scene->sun[2], _scene->sun[0]);
          }
        break;
      case 20:
        if (n >= 17 && n >= 17 + 20*p[16])
          {
            NSMutableArray *ids = [NSMutableArray array];

            for (i = 0; i < p[16]; i++)
              [ids addObject: SCUUID(p + 17 + 20*i)];
            if (![ids isEqual: [_scene->animations objectForKey: SCUUID(p)]])
              [_scene->starts setObject: [NSDate date] forKey: SCUUID(p)];
            [_scene->animations setObject: ids forKey: SCUUID(p)];
          }
        break;
      case 0x1009e:
        if (n >= 20 && n >= 20 + read16(p + 17))
          {
            int size = read16(p + 17);
            NSMutableData *data = (NSMutableData *)appearance(p + 19, size);

            if (data && n >= 20 + size + p[19 + size])
              {
                [data appendBytes: p + 20 + size length: p[19 + size]];
                [_scene->appearances setObject: data forKey: SCUUID(p)];
              }
          }
        break;
    }
}

@end

