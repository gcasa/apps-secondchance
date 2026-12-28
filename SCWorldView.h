/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import <AppKit/AppKit.h>
#import "SCScene.h"

@interface SCWorldView : NSOpenGLView
{
  SCScene *_scene;
  unsigned int _landList, _maps[3];
  BOOL _flightKey;
  NSPoint _down;
}

- (void) setScene: (SCScene *)scene;
- (void) releaseControls;

@end

