/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import "SCAvatar.h"
#import "SCWire.h"
#import "SCProtocol.h"
#include <math.h>

/* Joint coordinates in metres. The avatar faces +X with +Z up. */
static const GLfloat skin[] = {.86,.51,.31};
static const GLfloat hair[] = {.16,.072,.045};
static const GLfloat boots[] = {.07,.09,.14};
static const GLfloat denim[] = {.13,.21,.32};
static const GLfloat teal[] = {.025,.46,.49};
static const GLfloat coral[] = {.85,.23,.12};
static const GLfloat trim[] = {1,.73,.25};
static const GLfloat cream[] = {.98,.92,.77};

static void
oval(GLUquadric *mesh, const GLfloat *color, float x, float y, float z,
     float rx, float ry, float rz)
{
  glColor3fv(color);
  glPushMatrix();
  glTranslatef(x, y, z);
  glScalef(rx, ry, rz);
  gluSphere(mesh, 1, 14, 10);
  glPopMatrix();
}

static void
limb(GLUquadric *mesh, const GLfloat *color, float length, float a, float b)
{
  glColor3fv(color);
  glPushMatrix();
  glTranslatef(0, 0, -length);
  gluCylinder(mesh, b, a, length, 12, 1);
  glPopMatrix();
  oval(mesh, color, 0, 0, 0, a, a, a);
  glTranslatef(0, 0, -length);
  oval(mesh, color, 0, 0, 0, b, b, b);
}

static void
layer(GLUquadric *mesh, GLuint name)
{
  if (name)
    {
      gluQuadricTexture(mesh, GL_TRUE);
      glEnable(GL_TEXTURE_2D);
      glBindTexture(GL_TEXTURE_2D, name);
    }
  else
    {
      gluQuadricTexture(mesh, GL_FALSE);
      glDisable(GL_TEXTURE_2D);
    }
}

/* Interpolate the two keys bracketing this frame, then apply the
   joint-local rotation before drawing its children. */
static BOOL
joint(NSDictionary *tracks, NSString *name, double time)
{
  NSData *keys = [tracks objectForKey: name];
  const uint8_t *p = [keys bytes];
  unsigned low = 0, high = [keys length]/8;
  float duration, frame, mix, q[3], length;
  int i;

  if (!high)
    return NO;
  duration = [[tracks objectForKey: @"duration"] floatValue];
  if ([[tracks objectForKey: @"loop"] boolValue])
    time = fmod(time, duration);
  frame = MIN(1, MAX(0, time/duration))*65535;
  high--;
  while (high > low + 1)
    {
      unsigned mid = (low + high)/2;

      if (read16(p + 8*mid) < frame)
        low = mid;
      else
        high = mid;
    }
  mix = (frame - read16(p + 8*low)) /
    MAX(1, (int)read16(p + 8*high) - (int)read16(p + 8*low));
  mix = MIN(1, MAX(0, mix));
  for (i = 0; i < 3; i++)
    {
      p += 2;
      q[i] = ((1-mix)*read16(p+8*low) + mix*read16(p+8*high))/32767.5 - 1;
    }
  length = sqrtf(q[0]*q[0] + q[1]*q[1] + q[2]*q[2]);
  if (length > .0001)
    glRotatef(asinf(MIN(length,1))*360/M_PI, q[0],q[1],q[2]);
  return YES;
}

void
SCDrawAvatar(GLUquadric *mesh, const SCObject *obj, double time, BOOL flying,
             GLuint *layers, NSArray *animations, NSData *appearance,
             SCScene *scene)
{
  const GLfloat *coat = obj->local ? teal : coral;
  float height = MIN(2.8, MAX(1.2, obj->scale[2])) / 1.86;
  float gait = flying ? 0 : MIN(1., MAX(0., (obj->walkingUntil - time) * 8));
  BOOL seated = obj->sitting;
  float stride, pace = 8.5;
  float width = 1;
  NSEnumerator *list = [animations objectEnumerator];
  NSString *anim;
  float breath = .006 * sin(time * 2.5);
  int side;
  NSDictionary *tracks = nil;
  NSDate *start = [scene->starts objectForKey: SCUUID(obj->uuid)];
  double elapsed = start ? time - [start timeIntervalSinceReferenceDate] : 0;

  glPushMatrix();
  while ((anim = [list nextObject]))
    {
      if ([scene->motions objectForKey: anim])
        tracks = [scene->motions objectForKey: anim];
      if ([anim hasPrefix: @"1a5fe8ac"] || [anim hasPrefix: @"245f3c54"]
          || [anim hasPrefix: @"b1709c8d"])
        seated = YES;
      if ([anim hasPrefix: @"aec4610c"] || [anim hasPrefix: @"2b5a38b2"])
        flying = YES;
      if ([anim hasPrefix: @"05ddbff8"] || [anim hasPrefix: @"1ab1b236"])
        pace = 13;
    }
  if ([appearance length] > 81)
    width = .87 + ((const uint8_t *)[appearance bytes])[81] / 1000.f;
  if (seated || flying)
    gait = 0;
  stride = sin(time * pace) * gait;
  glScalef(height, height * width, height);
  joint(tracks, @"mPelvis", elapsed);
  layer(mesh, layers[2]);
  glTranslatef(0, 0, -.038 * fabs(stride));
  glRotatef(flying ? 18 : 4 * gait, 0, 1, 0);
  oval(mesh, denim, 0, 0, .005, .125, .179, .132);
  for (side = -1; side <= 1; side += 2)
    {
      float swing = side * stride;

      glPushMatrix();
      glTranslatef(0, .094 * side, -.025);
      if (!joint(tracks, side > 0 ? @"mHipLeft" : @"mHipRight", elapsed))
        glRotatef(seated ? -90 : flying ? 9 : -29 * swing, 0, 1, 0);
      limb(mesh, denim, .403, .094, .069);
      if (!joint(tracks, side > 0 ? @"mKneeLeft" : @"mKneeRight", elapsed))
        glRotatef(seated ? 90 : flying ? 24 : 4 + 34*MAX(0,-swing),0,1,0);
      limb(mesh, denim, .325, .071, .054);
      limb(mesh, boots, .086, .067, .064);
      oval(mesh, boots, .056, 0, -.032, .142, .074, .062);
      oval(mesh, cream, .056, 0, -.07, .143, .075, .023);
      glPopMatrix();
    }
  joint(tracks, @"mTorso", elapsed);
  layer(mesh, layers[1]);
  glTranslatef(0, 0, breath);
  glRotatef(-7 * stride, 0, 0, 1);
  oval(mesh, coat, 0, 0, .265, .148, .207, .313);
  oval(mesh, coat, 0, 0, .121, .15, .192, .139);
  oval(mesh, trim, .146, 0, .283, .009, .009, .195);
  oval(mesh, skin, 0, 0, .56, .075, .075, .11);
  oval(mesh, trim, 0, 0, .526, .146, .166, .056);
  oval(mesh, trim, -.14, .066, .436, .025, .052, .133);
  for (side = -1; side <= 1; side += 2)
    {
      glPushMatrix();
      glTranslatef(0, .202 * side, .439);
      if (joint(tracks, side > 0 ? @"mShoulderLeft" : @"mShoulderRight",
                elapsed))
        glRotatef(side*90, 1,0,0);
      else
        {
          glRotatef(side * (flying ? 70 : 9), 1, 0, 0);
          glRotatef(24 * side * stride, 0, 1, 0);
        }
      limb(mesh, coat, .293, .085, .062);
      if (!joint(tracks, side > 0 ? @"mElbowLeft" : @"mElbowRight", elapsed))
        glRotatef(-14 - 17 * gait, 0, 1, 0);
      limb(mesh, coat, .216, .062, .049);
      limb(mesh, trim, .038, .052, .049);
      oval(mesh, skin, .006, 0, -.083, .054, .043, .092);
      glPopMatrix();
    }
  layer(mesh, layers[0]);
  glTranslatef(.012, 0, .738);
  joint(tracks, @"mHead", elapsed);
  oval(mesh, skin, 0, 0, 0, .138, .129, .164);
  oval(mesh, hair, -.051, 0, .039, .119, .147, .155);
  oval(mesh, hair, -.003, 0, .118, .153, .148, .087);
  oval(mesh, hair, .101, .052, .092, .059, .093, .05);
  oval(mesh, skin, .134, 0, -.022, .027, .022, .026);
  oval(mesh, hair, .122, 0, -.073, .006, .034, .005);
  for (side = -1; side <= 1; side += 2)
    {
      oval(mesh, skin, 0, side * .127, -.008, .032, .024, .044);
      oval(mesh, boots, .128, side * .055, .008, .011, .015, .022);
      oval(mesh, cream, .137, side * .055, .016, .004, .005, .005);
    }
  layer(mesh, 0);
  glPopMatrix();
}

