/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import <Foundation/Foundation.h>
#include <stdint.h>

enum
{
  SCForward = 1, SCBack = 2, SCLeft = 4, SCRight = 8,
  SCUp = 16, SCDown = 32, SCTurnLeft = 256, SCTurnRight = 512,
  SCFly = 8192
};

enum { SCBox, SCCylinder, SCBall, SCPrism };

typedef struct
{
  float position[3], scale[3], rotation[3];
  float previous[3];
  double updated, walkingUntil;
  unsigned char kind, material, shape;
  uint8_t uuid[16], texture[16], sculpt[16], sculptType;
  uint32_t parent;
  uint8_t attachment;
  BOOL local, sitting;
} SCObject;

/* Region-local coordinates in metres. All updates run on the GUI thread. */
void SCPosition(const SCObject *obj, double t, float *out);

@interface SCScene : NSObject
{
@public
  uint8_t agent[16];
  uint32_t controls;
  float heading, orbit, pitch, distance;
  float center[3];
  NSNumber *localID, *selected;
  NSMutableDictionary *appearances, *animations, *assets, *textures;
  NSMutableDictionary *motions, *starts;
  float sun[3], phase, dayLength, drawDistance;
  BOOL simulatorSun, reflections;
  float water;
  float heights[256][256];
  BOOL patches[16][16];
  NSMutableDictionary *objects;
  BOOL dirty, landDirty;
}

- (void) camera: (float *)camera time: (double)t;
- (void) readMessage: (int)message bytes: (const uint8_t *)p size: (int)n;

@end

BOOL SCWorldObject(SCScene *scene, SCObject *obj);
NSNumber *SCRay(SCScene *scene, const float *origin, const float *dir,
                float *limit, BOOL solidOnly);

