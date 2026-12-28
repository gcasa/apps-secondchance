/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import <Foundation/Foundation.h>
#include <stdint.h>

typedef struct
{
  float position[3], scale[3], rotation[3];
  unsigned char kind, material;
} SCObject;

/* Region-local coordinates in metres. All updates run on the GUI thread. */
@interface SCScene : NSObject
{
@public
  float center[3];
  float water;
  float heights[256][256];
  BOOL patches[16][16];
  NSMutableDictionary *objects;
  BOOL dirty;
}

- (void) readMessage: (int)message bytes: (const uint8_t *)p size: (int)n;

@end

