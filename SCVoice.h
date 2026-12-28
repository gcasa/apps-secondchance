/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import "SCSimulator.h"

@interface SCVoice : NSObject
{
  SCSimulator *_sim;
  void *_pipeline, *_peer, *_channel;
  NSString *_url, *_session;
  BOOL _stopped, _live;
}

- (id) initWithSimulator: (SCSimulator *)sim;
- (BOOL) live;
- (void) join;
- (void) position;
- (void) mute: (BOOL)muted;
- (void) stop;

@end

