/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import <AppKit/AppKit.h>
#import "SCScene.h"

@interface SCWorldView : NSOpenGLView
{
  SCScene *_scene;
  float _yaw, _pitch, _distance;
}

- (void) setScene: (SCScene *)scene;

@end

