/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import "SCScene.h"

@interface SCSimulator : NSObject
{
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

@end

