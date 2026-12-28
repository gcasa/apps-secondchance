/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import "SCSimulator.h"

typedef struct
{
  float position[3], uv[2];
} SCVertex;

typedef struct
{
  unsigned width, height;
  unsigned char pixels[];
} SCImage;

NSData *SCDecodeTexture(NSData *data);
NSData *SCDecodeMesh(NSData *data);

@interface SCAssets : NSObject
{
  SCSimulator *_sim;
  NSOperationQueue *_queue;
  NSMutableSet *_requested;
  BOOL _closed;
  NSUInteger _used;
  double _next;
  NSString *_ack;
  BOOL _polling;
}

- (id) initWithSimulator: (SCSimulator *)sim;
- (void) tick;
- (void) stop;
- (void) folder: (NSString *)uid;
- (void) fetch: (NSString *)uid type: (NSString *)type;

@end

