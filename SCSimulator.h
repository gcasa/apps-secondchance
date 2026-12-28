/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import "SCScene.h"

@interface SCSimulator : NSObject
{
@public
  NSDictionary *login, *capabilities, *destination;
  NSMutableDictionary *friends, *groups, *regions, *folders, *items;
  NSMutableDictionary *wearables;
  NSMutableSet *joinedGroups;
  NSMutableArray *history;
  NSString *folder, *notice;
  unsigned revision, mapX, mapY;
  BOOL allowHTTP;
@protected
  int _socket;
  uint8_t _identity[36];
  uint32_t _sequence, _sentControls;
  double _lastPoll;
  uint32_t _seen[1024];
  NSMutableDictionary *_pending;
  SCScene *_scene;
  NSString *_region;
  NSString *_error;
  double _started, _received, _retry, _update, _ping;
  BOOL _moving, _arrived, _handshake;
}

- (id) initWithSession: (NSDictionary *)session;
- (SCScene *) scene;
- (NSString *) region;
- (BOOL) connected;
- (NSString *) poll;
- (void) logout;
- (void) leaveRegion;
- (void) send: (int)message data: (const void *)data length: (int)size
     reliable: (BOOL)reliable;

@end

@interface SCSimulator (Actions)

- (void) setup;
- (void) record: (NSString *)text;
- (void) incoming: (int)message bytes: (const uint8_t *)p size: (int)n;
- (void) chat: (NSString *)text to: (NSString *)target group: (BOOL)group;
- (void) activate: (NSString *)group;
- (void) select: (NSNumber *)key;
- (void) action: (NSString *)name vector: (float *)v;
- (void) search: (NSString *)name;
- (void) teleportX: (unsigned)x y: (unsigned)y position: (float *)pos;
- (void) fetchFolder: (NSString *)value;
- (void) wear: (NSDictionary *)slots;
- (void) inventory: (NSString *)action item: (NSDictionary *)entry
              name: (NSString *)name;
- (void) event: (NSDictionary *)event;

@end

