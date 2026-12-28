/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import "SCSimulator.h"
#import "SCWire.h"
#import "SCProtocol.h"
#include <uuid/uuid.h>
#include <arpa/inet.h>
#include <errno.h>
#include <math.h>
#include <time.h>
#include <unistd.h>

/* LLUDP uses one, two or four bytes for the message number. */
enum
{
  Ping = 1, Pong = 2, AgentUpdate = 4, Cached = 14,
  RequestObjects = 0xff03,
  Circuit = 0x10003, Throttle = 0x10051,
  Handshake = 0x10094, HandshakeReply = 0x10095, Kick = 0x100a3,
  Movement = 0x100f9, Arrival = 0x100fa, Logout = 0x100fc,
  LogoutReply = 0x100fd, Ack = 0x1fffb, Close = 0x1fffd
};

static double
now(void)
{
  struct timespec value;

  clock_gettime(CLOCK_MONOTONIC, &value);
  return value.tv_sec + value.tv_nsec * 1e-9;
}

NSString *
SCUUID(const uint8_t *data)
{
  char name[37];

  uuid_unparse_lower(data, name);
  return [NSString stringWithUTF8String: name];
}

BOOL
SCBytes(NSString *string, uint8_t *bytes)
{
  int i, j = 0;

  if (![string isKindOfClass: [NSString class]] || [string length] != 36)
    return NO;
  memset(bytes, 0, 16);
  for (i = 0; i < 36; i++)
    {
      int c = [string characterAtIndex: i];
      int digit;

      if (i == 8 || i == 13 || i == 18 || i == 23)
        {
          if (c != '-')
            return NO;
          continue;
        }
      if (c >= '0' && c <= '9')
        digit = c - '0';
      else if ((c | 32) >= 'a' && (c | 32) <= 'f')
        digit = (c | 32) - 'a' + 10;
      else
        return NO;
      bytes[j / 2] = 16 * bytes[j / 2] + digit;
      j++;
    }
  return YES;
}

static uint32_t
networkID(const uint8_t *p)
{
  uint32_t value;

  memcpy(&value, p, 4);
  return ntohl(value);
}

@implementation SCSimulator

- (void) send: (int)message data: (const void *)data length: (int)size
     reliable: (BOOL)reliable
{
  uint8_t packet[1500] = {0};
  uint32_t seq = htonl(++_sequence);
  int length = 6;

  if (size > 1490 || _socket < 0)
    return;
  packet[0] = reliable ? 0x40 : 0;
  memcpy(packet + 1, &seq, 4);
  if (message > 0xffff)
    {
      packet[length++] = 255;
      packet[length++] = 255;
    }
  if (message > 255)
    packet[length++] = message >> 8;
  packet[length++] = message;
  memcpy(packet + length, data, size);
  length += size;
  send(_socket, packet, length, MSG_DONTWAIT);
  if (reliable && [_pending count] < 128)
    {
      /* Retransmissions keep their original sequence and set LL_RESENT. */
      packet[0] |= 0x20;
      NSArray *entry = [NSArray arrayWithObjects:
        [NSData dataWithBytes: packet length: length],
        [NSNumber numberWithDouble: now()], nil];

      [_pending setObject: entry forKey:
        [NSNumber numberWithUnsignedInt: _sequence]];
    }
}

- (id) initWithSession: (NSDictionary *)session
{
  struct sockaddr_in address = {0};
  NSString *ip = [session objectForKey: @"sim_ip"];
  int port = [[session objectForKey: @"sim_port"] intValue];
  long long code = [[session objectForKey: @"circuit_code"] longLongValue];
  uint8_t circuit[36];

  self = [super init];
  if (!self)
    return nil;
  _socket = -1;
  address.sin_family = AF_INET;
  address.sin_port = htons(port);
  if (![ip length]
      || inet_pton(AF_INET, [ip UTF8String], &address.sin_addr) != 1
      || port < 1 || port > 65535 || !code || code > UINT32_MAX
      || code < INT32_MIN
      || !SCBytes([session objectForKey: @"agent_id"], _identity)
      || !SCBytes([session objectForKey: @"session_id"], _identity + 16)
      || (_socket = socket(AF_INET, SOCK_DGRAM, 0)) < 0
      || connect(_socket, (struct sockaddr *)&address, sizeof(address)) < 0)
    {
      RELEASE(self);
      return nil;
    }
  ASSIGN(login, session);
  friends = [[NSMutableDictionary alloc] init];
  groups = [[NSMutableDictionary alloc] init];
  joinedGroups = [[NSMutableSet alloc] init];
  history = [[NSMutableArray alloc] init];
  folders = [[NSMutableDictionary alloc] init];
  items = [[NSMutableDictionary alloc] init];
  regions = [[NSMutableDictionary alloc] init];
  wearables = [[NSMutableDictionary alloc] init];
  _scene = [[SCScene alloc] init];
  memcpy(_scene->agent, _identity, 16);
  _pending = [[NSMutableDictionary alloc] init];
  _started = _received = _retry = _ping = now();
  write32(_identity + 32, code);
  write32(circuit, code);
  memcpy(circuit + 4, _identity + 16, 16);
  memcpy(circuit + 20, _identity, 16);
  [self send: Circuit data: circuit length: 36 reliable: YES];
  return self;
}

- (void) logout
{
  if (_socket >= 0)
    {
      if (_moving && !_error)
        [self send: Logout data: _identity length: 32 reliable: YES];
      close(_socket);
      _socket = -1;
    }
}

- (void) leaveRegion
{
  _moving = NO;
  [self logout];
}

- (void) dealloc
{
  [self logout];
  DESTROY(friends);
  DESTROY(groups);
  DESTROY(joinedGroups);
  DESTROY(history);
  DESTROY(folders);
  DESTROY(items);
  DESTROY(folder);
  DESTROY(notice);
  DESTROY(wearables);
  DESTROY(regions);
  DESTROY(login);
  DESTROY(capabilities);
  DESTROY(destination);
  DESTROY(_pending);
  DESTROY(_scene);
  DESTROY(_region);
  DESTROY(_error);
  DEALLOC;
}

- (SCScene *) scene
{
  return _scene;
}

- (NSString *) region
{
  return _region;
}

- (BOOL) connected
{
  return _socket >= 0 && !_error && _arrived && _handshake;
}

- (void) acceptAck: (uint32_t)seq
{
  [_pending removeObjectForKey: [NSNumber numberWithUnsignedInt: seq]];
  if (seq == 1 && !_moving)
    {
      _moving = YES;
      [self send: Movement data: _identity length: 36 reliable: YES];
    }
}

- (void) throttle
{
  uint8_t data[69] = {0};
  float rates[] = {150000, 400000, 20000, 20000, 750000, 100000, 20000};
  int i;

  memcpy(data, _identity, 36);
  write32(data + 36, 1);
  data[40] = 28;
  for (i = 0; i < 7; i++)
    writeFloat(data + 41 + 4 * i, rates[i]);
  [self send: Throttle data: data length: sizeof(data) reliable: YES];
}

- (void) updateAgent
{
  uint8_t data[114] = {0};
  float camera[12];
  float z = sinf(_scene->heading * .5);
  int i;

  memcpy(data, _identity, 32);
  writeFloat(data + 40, z);
  writeFloat(data + 52, z);
  [_scene camera: camera time: [NSDate timeIntervalSinceReferenceDate]];
  for (i = 0; i < 12; i++)
    writeFloat(data + 57 + 4 * i, camera[i]);
  writeFloat(data + 105, _scene->drawDistance);
  _sentControls = _scene->controls;
  _scene->controls &= ~65536U;
  write32(data + 109, _sentControls);
  [self send: AgentUpdate data: data length: sizeof(data) reliable: NO];
}

- (void) handle: (int)message data: (const uint8_t *)p size: (int)n
{
  int i;

  switch (message)
    {
      case Ack:
        if (n && n >= 1 + 4 * p[0])
          for (i = 0; i < p[0]; i++)
            [self acceptAck: read32(p + 1 + 4 * i)];
        break;
      case Ping:
        if (n >= 5)
          [self send: Pong data: p length: 1 reliable: NO];
        break;
      case Handshake:
        if (n >= 27 + p[5])
          {
            uint8_t reply[36] = {0};
            int length = p[5];
            float water = readFloat(p + 23 + length);
            NSString *name;

            if (length && !p[5 + length])
              length--;
            name = [[NSString alloc] initWithBytes: p + 6 length: length
                                          encoding: NSUTF8StringEncoding];
            ASSIGN(_region, name);
            RELEASE(name);
            if (isfinite(water) && fabs(water) < 65536)
              _scene->water = water;
            _scene->landDirty = YES;
            _scene->dirty = YES;
            _handshake = YES;
            [self acceptAck: 1];
            memcpy(reply, _identity, 32);
            [self send: HandshakeReply data: reply length: 36 reliable: YES];
          }
        break;
      case Arrival:
        if (n >= 44 && !memcmp(p, _identity, 32))
          {
            float pos[3];

            for (i = 0; i < 3; i++)
              {
                pos[i] = readFloat(p + 32 + 4 * i);
                if (!isfinite(pos[i]) || fabs(pos[i]) > 65536)
                  return;
              }
            if (!_scene->localID)
              memcpy(_scene->center, pos, sizeof(pos));
            if (n >= 56)
              {
                float x = readFloat(p + 44), y = readFloat(p + 48);

                if (isfinite(x) && isfinite(y) && (x || y))
                  _scene->heading = atan2f(y, x);
              }
            _scene->dirty = YES;
            if (n >= 64)
              {
                mapX = read32(p + 60) / 256;
                mapY = read32(p + 56) / 256;
              }
            if (!_arrived)
              [self setup];
            _arrived = YES;
            [self throttle];
          }
        break;
      case Cached:
        if (n >= 11 && n >= 11 + p[10] * 12)
          {
            uint8_t request[33 + 255 * 5] = {0};

            memcpy(request, _identity, 32);
            request[32] = p[10];
            for (i = 0; i < p[10]; i++)
              memcpy(request + 34 + 5 * i, p + 11 + 12 * i, 4);
            [self send: RequestObjects data: request length: 33 + 5 * p[10]
              reliable: YES];
          }
        break;
      case 11:
      case 12:
      case 13:
      case 15:
      case 16:
        [_scene readMessage: message bytes: p size: n];
        break;
      case Close:
      case Kick:
      case LogoutReply:
        if (!destination)
          ASSIGN(_error, @"The simulator closed the connection.");
        break;
      default:
        [self incoming: message bytes: p size: n];
        break;
    }
}

- (void) packet: (const uint8_t *)packet length: (int)n
{
  uint8_t expanded[65536];
  const uint8_t *p = packet + 6;
  uint32_t seq = networkID(packet + 1);
  int message;

  n -= 6;
  if (packet[0] & 0x10)
    {
      int count = p[n - 1], i;

      n -= 1 + 4 * count;
      if (n < 1)
        return;
      for (i = 0; i < count; i++)
        [self acceptAck: networkID(p + n + 4 * i)];
    }
  if (packet[0] & 0x80)
    {
      int i, out = 0;

      for (i = 0; i < n; i++)
        {
          if (out >= sizeof(expanded))
            return;
          if (p[i])
            expanded[out++] = p[i];
          else
            {
              if (++i >= n || !p[i] || out + p[i] > sizeof(expanded))
                return;
              memset(expanded + out, 0, p[i]);
              out += p[i];
            }
        }
      p = expanded;
      n = out;
    }
  if (n <= packet[5])
    return;
  p += packet[5];
  n -= packet[5];
  message = *p++;
  n--;
  if (message == 255)
    {
      if (!n)
        return;
      message = 0xff00 | *p++;
      n--;
      if (message == 0xffff)
        {
          if (n < 2)
            return;
          message = 0x10000 | (p[0] << 8) | p[1];
          p += 2;
          n -= 2;
        }
    }
  _received = now();
  if (packet[0] & 0x40)
    {
      uint8_t ack[5] = {1};

      write32(ack + 1, seq);
      [self send: Ack data: ack length: 5 reliable: NO];
      if (seq && _seen[seq % 1024] == seq)
        return;
      _seen[seq % 1024] = seq;
    }
  [self handle: message data: p size: n];
}

- (NSString *) poll
{
  uint8_t buf[65536];
  double t = now();
  int i;

  for (i = 0; i < 128 && !_error; i++)
    {
      ssize_t n = recv(_socket, buf, sizeof(buf), MSG_DONTWAIT);

      if (n < 0)
        {
          if (errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR)
            ASSIGN(_error, @"Simulator unavailable.");
          break;
        }
      if (n >= 7)
        [self packet: buf length: n];
    }
  if (_error)
    return _error;
  if ((![self connected] && t - _started > 20) || t - _received > 45)
    {
      ASSIGN(_error, @"Simulator connection timed out.");
      return _error;
    }
  if (t - _retry > 2)
    {
      NSEnumerator *pendingKeys = [[_pending allKeys] objectEnumerator];
      NSNumber *key;

      while ((key = [pendingKeys nextObject]))
        {
          NSArray *entry = [_pending objectForKey: key];
          NSData *packet = [entry objectAtIndex: 0];

          if (t - [[entry objectAtIndex: 1] doubleValue] > 12)
            [_pending removeObjectForKey: key];
          else
            send(_socket, [packet bytes], [packet length], MSG_DONTWAIT);
        }
      _retry = t;
    }
  if (_arrived)
    {
      int turn = !!(_scene->controls & SCTurnLeft)
               - !!(_scene->controls & SCTurnRight);

      if (_scene->simulatorSun && _lastPoll)
        _scene->phase += 2*M_PI*MIN(.1,t-_lastPoll)/_scene->dayLength;
      _scene->heading = remainder(_scene->heading
        + turn * 2.4 * MIN(.1, t - _lastPoll), 2 * M_PI);
    }
  _lastPoll = t;
  if (_arrived && (_scene->controls != _sentControls || t - _update >= .05))
    {
      [self updateAgent];
      _update = t;
    }
  if (t - _ping > 5)
    {
      uint8_t ping[5] = {0};

      ping[0] = _sequence;
      [self send: Ping data: ping length: 5 reliable: NO];
      _ping = t;
    }
  return nil;
}

@end

