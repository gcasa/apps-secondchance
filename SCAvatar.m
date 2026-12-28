/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import "SCAvatar.h"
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

void
SCDrawAvatar(GLUquadric *mesh, const SCObject *obj, double time, BOOL flying)
{
  const GLfloat *coat = obj->local ? teal : coral;
  float height = MIN(2.8, MAX(1.2, obj->scale[2])) / 1.86;
  float gait = flying ? 0 : MIN(1., MAX(0., (obj->walkingUntil - time) * 8));
  float stride = sin(time * 8.5) * gait;
  float breath = .006 * sin(time * 2.5);
  int side;

  glPushMatrix();
  glScalef(height, height, height);
  glTranslatef(0, 0, -.038 * fabs(stride));
  glRotatef(flying ? 18 : 4 * gait, 0, 1, 0);
  oval(mesh, denim, 0, 0, .005, .125, .179, .132);
  for (side = -1; side <= 1; side += 2)
    {
      float swing = side * stride;

      glPushMatrix();
      glTranslatef(0, .094 * side, -.025);
      glRotatef(flying ? 9 : -29 * swing, 0, 1, 0);
      limb(mesh, denim, .403, .094, .069);
      glRotatef(flying ? 24 : 4 + 34 * MAX(0, -swing), 0, 1, 0);
      limb(mesh, denim, .325, .071, .054);
      limb(mesh, boots, .086, .067, .064);
      oval(mesh, boots, .056, 0, -.032, .142, .074, .062);
      oval(mesh, cream, .056, 0, -.07, .143, .075, .023);
      glPopMatrix();
    }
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
      glRotatef(side * (flying ? 70 : 9), 1, 0, 0);
      glRotatef(24 * side * stride, 0, 1, 0);
      limb(mesh, coat, .293, .085, .062);
      glRotatef(-14 - 17 * gait, 0, 1, 0);
      limb(mesh, coat, .216, .062, .049);
      limb(mesh, trim, .038, .052, .049);
      oval(mesh, skin, .006, 0, -.083, .054, .043, .092);
      glPopMatrix();
    }
  glTranslatef(.012, 0, .738);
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
  glPopMatrix();
}

