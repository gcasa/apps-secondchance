/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import "SCWorldView.h"
#include <GL/gl.h>
#include <GL/glu.h>
#include <math.h>

static void
box(void)
{
  static const GLfloat corners[][3] = {
    {-.5,-.5,-.5}, {.5,-.5,-.5}, {.5,.5,-.5}, {-.5,.5,-.5},
    {-.5,-.5,.5}, {.5,-.5,.5}, {.5,.5,.5}, {-.5,.5,.5}
  };
  static const int sides[][4] = {
    {0,3,2,1}, {4,5,6,7}, {0,1,5,4}, {1,2,6,5}, {2,3,7,6}, {3,0,4,7}
  };
  static const GLfloat normals[][3] = {
    {0,0,-1}, {0,0,1}, {0,-1,0}, {1,0,0}, {0,1,0}, {-1,0,0}
  };
  int i, j;

  glBegin(GL_QUADS);
  for (i = 0; i < 6; i++)
    {
      glNormal3fv(normals[i]);
      for (j = 0; j < 4; j++)
        glVertex3fv(corners[sides[i][j]]);
    }
  glEnd();
}

static void
drawObject(const SCObject *obj)
{
  static const GLfloat material[][3] = {
    {.79,.77,.7}, {.52,.63,.69}, {.64,.87,.92}, {.69,.45,.28},
    {.92,.64,.45}, {.83,.82,.74}, {.32,.36,.42}, {.43,.65,.36}
  };
  const float *q = obj->rotation;
  float length = sqrtf(q[0]*q[0] + q[1]*q[1] + q[2]*q[2]);

  glPushMatrix();
  glTranslatef(obj->position[0], obj->position[1], obj->position[2]);
  if (length > .0001)
    glRotatef(asin(MIN(length, 1)) * 360 / M_PI, q[0], q[1], q[2]);
  glScalef(obj->scale[0], obj->scale[1], obj->scale[2]);
  if (obj->kind == 47)
    {
      glColor3f(.1,.38,.5);
      glTranslatef(0,0,-.12);
      glScalef(1,1,.76);
      box();
      glTranslatef(0,0,.66);
      glScalef(.7,.85,.31);
      glColor3f(1,.73,.47);
    }
  else
    glColor3fv(material[obj->material & 7]);
  box();
  glPopMatrix();
}

static void
landVertex(SCScene *scene, int x, int y)
{
  float h = scene->heights[y][x];
  float dx = scene->heights[y][x ^ 1] - h;
  float dy = scene->heights[y ^ 1][x] - h;

  if (h < scene->water + 1.5)
    glColor3f(.86,.77,.55);
  else if (h > scene->water + 45)
    glColor3f(.63,.62,.56);
  else
    glColor3f(.4,.64,.34);
  glNormal3f(x & 1 ? dx : -dx, y & 1 ? dy : -dy, 1);
  glVertex3f(x, y, h);
}

static void
drawLand(SCScene *scene)
{
  int x, y;

  for (y = 0; y < 255; y++)
    {
      BOOL strip = NO;

      for (x = 0; x < 256; x++)
        {
          BOOL valid = scene->patches[y / 16][x / 16]
                    && scene->patches[(y + 1) / 16][x / 16];

          if (valid && !strip)
            glBegin(GL_TRIANGLE_STRIP);
          if (!valid && strip)
            glEnd();
          strip = valid;
          if (valid)
            {
              landVertex(scene, x, y + 1);
              landVertex(scene, x, y);
            }
        }
      if (strip)
        glEnd();
    }
}

@implementation SCWorldView

- (void) dealloc
{
  DESTROY(_scene);
  DEALLOC;
}

- (void) setScene: (SCScene *)scene
{
  ASSIGN(_scene, scene);
  _yaw = -.95;
  _pitch = .55;
  _distance = 56;
  [self setNeedsDisplay: YES];
}

- (void) mouseDragged: (NSEvent *)event
{
  _yaw -= [event deltaX] * .01;
  _pitch = MIN(1.54, MAX(.05, _pitch + [event deltaY] * .01));
  [self setNeedsDisplay: YES];
}

- (void) scrollWheel: (NSEvent *)event
{
  _distance = MIN(350, MAX(3, _distance * exp(-.1 * [event deltaY])));
  [self setNeedsDisplay: YES];
}

- (void) drawRect: (NSRect)rect
{
  NSSize size = [self bounds].size;
  GLfloat light[] = {-.6,-.4,1,0};
  GLfloat ambient[] = {.34,.36,.39,1};
  GLfloat sun[] = {.82,.79,.72,1};
  GLfloat sky[] = {.62,.82,.91,1};
  float *c;
  float radius = _distance * cos(_pitch);
  NSEnumerator *items;
  NSData *item;

  if (!_scene || size.height < 1)
    return;
  c = _scene->center;
  [[self openGLContext] makeCurrentContext];
  glViewport(0, 0, size.width, size.height);
  glClearColor(sky[0], sky[1], sky[2], 1);
  glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
  glEnable(GL_DEPTH_TEST);
  glMatrixMode(GL_PROJECTION);
  glLoadIdentity();
  gluPerspective(55, size.width / size.height, .3, 800);
  glMatrixMode(GL_MODELVIEW);
  glLoadIdentity();
  gluLookAt(c[0] + radius * cos(_yaw), c[1] + radius * sin(_yaw),
            c[2] + _distance * sin(_pitch), c[0], c[1], c[2], 0, 0, 1);
  glEnable(GL_FOG);
  glFogi(GL_FOG_MODE, GL_LINEAR);
  glFogfv(GL_FOG_COLOR, sky);
  glFogf(GL_FOG_START, _distance + 55);
  glFogf(GL_FOG_END, _distance + 240);
  glEnable(GL_NORMALIZE);
  glEnable(GL_COLOR_MATERIAL);
  glEnable(GL_LIGHTING);
  glEnable(GL_LIGHT0);
  glLightModelfv(GL_LIGHT_MODEL_AMBIENT, ambient);
  glLightfv(GL_LIGHT0, GL_POSITION, light);
  glLightfv(GL_LIGHT0, GL_DIFFUSE, sun);
  drawLand(_scene);
  items = [_scene->objects objectEnumerator];
  while ((item = [items nextObject]))
    drawObject([item bytes]);
  glDisable(GL_LIGHTING);
  glDisable(GL_FOG);
  glEnable(GL_BLEND);
  glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
  glColor4f(.08,.47,.62,.79);
  glBegin(GL_QUADS);
  glVertex3f(-512,-512,_scene->water);
  glVertex3f(768,-512,_scene->water);
  glVertex3f(768,768,_scene->water);
  glVertex3f(-512,768,_scene->water);
  glEnd();
  glDisable(GL_BLEND);
  [[self openGLContext] flushBuffer];
}

@end

