/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import "SCWorldView.h"
#import "SCAvatar.h"
#import "SCAssets.h"
#import "SCProtocol.h"
#include <GL/gl.h>
#include <GL/glu.h>
#include <math.h>

/* Small repeating material maps. No asset service or external files needed. */
enum { GroundMap, WoodMap, StoneMap, MapCount };

static void
makeMaps(GLuint *maps)
{
  GLubyte pixels[128][128][3];
  uint32_t seed = 317;
  int map, x, y;

  glGenTextures(MapCount, maps);
  for (map = 0; map < MapCount; map++)
    {
      for (y = 0; y < 128; y++)
        for (x = 0; x < 128; x++)
          {
            int value;
            float u = x * M_PI / 64, v = y * M_PI / 64;

            seed = 1664525 * seed + 1013904223;
            value = seed >> 24;
            if (map == GroundMap)
              value = 193 + value / 5 + 6*sin(3*u + 4*v) + 5*cos(7*u - v);
            else if (map == WoodMap)
              value = y % 16 == 0 ? 119 : 212 + value / 12
                    + 14 * sin(31*v + sin(2*u + v)*3) + 9*cos(4*v);
            else
              value = (y % 32 == 0 || (x + (y / 32 % 2) * 32) % 64 == 0)
                    ? 162 : 212 + value / 6;
            memset(pixels[y][x], value, 3);
          }
      glBindTexture(GL_TEXTURE_2D, maps[map]);
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER,
                      GL_LINEAR_MIPMAP_LINEAR);
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
      gluBuild2DMipmaps(GL_TEXTURE_2D, GL_RGB, 128, 128, GL_RGB,
                        GL_UNSIGNED_BYTE, pixels);
    }
}

static void
tree(GLUquadric *mesh)
{
  int i;

  glTranslatef(0, 0, -.5);
  glColor3f(.36,.22,.14);
  gluCylinder(mesh, .068, .034, .64, 9, 1);
  glTranslatef(0, 0, .19);
  for (i = 0; i < 3; i++)
    {
      glColor3f(.08 + i*.035, .34 + i*.07, .21 + i*.03);
      gluCylinder(mesh, .5 - i*.105, 0, .45, 11, 1);
      glTranslatef(0, 0, .18);
    }
}

static void
box(const float *scale)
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
        {
          int horizontal = i == 3 || i == 5 ? 1 : 0;
          int vertical = i <= 1 ? 1 : 2;
          const GLfloat *v = corners[sides[i][j]];

          glTexCoord2f(.5 + v[horizontal] * scale[horizontal] / 3,
                       .5 + v[vertical] * scale[vertical] / 3);
          glVertex3fv(v);
        }
    }
  glEnd();
}

static const SCImage *
imageFor(SCScene *scene, const uint8_t *uuid)
{
  NSData *data;
  const SCImage *image;

  if (!memcmp(uuid, (uint8_t[16]){0}, 16))
    return NULL;
  data = [scene->assets objectForKey: SCUUID(uuid)];
  if ([data length] < sizeof(SCImage))
    return NULL;
  image = [data bytes];
  if (!image->width || !image->height || image->width > 1024
      || image->height > 1024 || [data length] != sizeof(SCImage)
      + 4 * image->width * image->height)
    return NULL;
  return image;
}

static GLuint
texture(SCScene *scene, const uint8_t *uuid)
{
  const SCImage *image = imageFor(scene, uuid);
  GLuint name;
  NSString *key;

  if (!image)
    return 0;
  key = SCUUID(uuid);
  name = [[scene->textures objectForKey: key] unsignedIntValue];
  if (!name || !glIsTexture(name))
    {
      glGenTextures(1, &name);
      glBindTexture(GL_TEXTURE_2D, name);
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
      gluBuild2DMipmaps(GL_TEXTURE_2D, GL_RGBA, image->width, image->height,
                        GL_RGBA, GL_UNSIGNED_BYTE, image->pixels);
      [scene->textures setObject: [NSNumber numberWithUnsignedInt: name]
                          forKey: key];
    }
  return name;
}

static void
triangle(const SCVertex *a, const SCVertex *b, const SCVertex *c)
{
  float u[3], v[3], n[3];
  const SCVertex *points[] = {a,b,c};
  int i;

  for (i = 0; i < 3; i++)
    {
      u[i] = b->position[i] - a->position[i];
      v[i] = c->position[i] - a->position[i];
    }
  for (i = 0; i < 3; i++)
    n[i] = u[(i+1)%3]*v[(i+2)%3] - u[(i+2)%3]*v[(i+1)%3];
  glNormal3fv(n);
  for (i = 0; i < 3; i++)
    {
      glTexCoord2fv(points[i]->uv);
      glVertex3fv(points[i]->position);
    }
}

static BOOL
geometry(SCScene *scene, const SCObject *obj)
{
  unsigned x, y, i;

  if (!obj->sculptType)
    return NO;
  if (obj->sculptType == 5)
    {
      NSString *uid = SCUUID(obj->sculpt);
      NSData *data = [scene->assets objectForKey: uid];
      const SCVertex *v = [data bytes];

      if (![data length] || [data length] % (3 * sizeof(SCVertex)))
        return NO;
      glBegin(GL_TRIANGLES);
      for (i = 0; i < [data length]/sizeof(SCVertex); i += 3)
        triangle(v+i, v+i+1, v+i+2);
      glEnd();
    }
  else
    {
      const SCImage *image = imageFor(scene, obj->sculpt);
      SCVertex grid[33][33];

      if (!image)
        return NO;
      glBegin(GL_TRIANGLES);
      for (y = 0; y <= 32; y++)
        for (x = 0; x <= 32; x++)
          {
            SCVertex *v = &grid[y][x];
            unsigned col = x*(image->width-1)/32;
            unsigned row = y*(image->height-1)/32;

            for (i = 0; i < 3; i++)
              v->position[i] = image->pixels[4*(row*image->width+col)+i]
                             / 255.f - .5;
            v->uv[0] = x/32.f;
            v->uv[1] = y/32.f;
            if (x && y)
              {
                triangle(&grid[y-1][x-1], &grid[y-1][x], v);
                triangle(&grid[y-1][x-1], v, &grid[y][x-1]);
              }
          }
      glEnd();
    }
  return YES;
}

static void
drawObject(GLUquadric *mesh, SCScene *scene, const SCObject *obj,
           double t, GLuint *maps)
{
  static const GLfloat material[][3] = {
    {.79,.77,.7}, {.35,.49,.58}, {.47,.78,.84}, {.69,.45,.28},
    {.92,.64,.45}, {.83,.82,.74}, {.32,.36,.42}, {.43,.65,.36}
  };
  const float *q = obj->rotation;
  float length = sqrtf(q[0]*q[0] + q[1]*q[1] + q[2]*q[2]);
  float pos[3];

  SCPosition(obj, t, pos);
  glPushMatrix();
  glTranslatef(pos[0], pos[1], pos[2]);
  if (obj->local)
    glRotatef(scene->heading * 180 / M_PI, 0, 0, 1);
  else if (length > .0001)
    glRotatef(asin(MIN(length, 1)) * 360 / M_PI, q[0], q[1], q[2]);
  if (obj->kind == 47)
    {
      NSString *uid = SCUUID(obj->uuid);
      NSData *appearance = [scene->appearances objectForKey: uid];
      NSArray *animations = [scene->animations objectForKey: uid];
      GLuint layers[3] = {0};
      int i;

      if ([appearance length] >= 48)
        for (i = 0; i < 3; i++)
          layers[i] = texture(scene, (const uint8_t *)[appearance bytes]+i*16);
      SCDrawAvatar(mesh, obj, t, obj->local && (scene->controls & SCFly),
                   layers, animations, appearance, scene);
    }
  else
    {
      GLuint map = texture(scene, obj->texture);

      glScalef(obj->scale[0], obj->scale[1], obj->scale[2]);
      glColor3fv(material[obj->material & 7]);
      if (map)
        {
          glEnable(GL_TEXTURE_2D);
          glBindTexture(GL_TEXTURE_2D, map);
          glColor3f(1,1,1);
          gluQuadricTexture(mesh, GL_TRUE);
        }
      if (geometry(scene, obj))
        {
          /* The mesh replaces the primitive proxy. */
        }
      else if (obj->kind == 255 || obj->kind == 111)
        tree(mesh);
      else if (obj->shape == SCBall)
        gluSphere(mesh, .5, 24, 16);
      else if (obj->shape == SCCylinder || obj->shape == SCPrism)
        {
          int sides = obj->shape == SCPrism ? 3 : 24;

          glTranslatef(0, 0, -.5);
          gluCylinder(mesh, .5, .5, 1, sides, 1);
          gluQuadricOrientation(mesh, GLU_INSIDE);
          gluDisk(mesh, 0, .5, sides, 1);
          gluQuadricOrientation(mesh, GLU_OUTSIDE);
          glTranslatef(0, 0, 1);
          gluDisk(mesh, 0, .5, sides, 1);
        }
      else
        {
          if (!map && (obj->material == 3 || obj->material == 0))
            {
              glEnable(GL_TEXTURE_2D);
              glBindTexture(GL_TEXTURE_2D,
                            maps[obj->material == 3 ? WoodMap : StoneMap]);
            }
          box(map ? (float[]){3,3,3} : obj->scale);
        }
      glDisable(GL_TEXTURE_2D);
      gluQuadricTexture(mesh, GL_FALSE);
    }
  glPopMatrix();
}

static float
sample(SCScene *scene, int x, int y, float fallback)
{
  if (x < 0 || y < 0 || x > 255 || y > 255 || !scene->patches[y/16][x/16])
    return fallback;
  return scene->heights[y][x];
}

static void
landVertex(SCScene *scene, int x, int y)
{
  float h = scene->heights[y][x];
  float dx = sample(scene,x-1,y,h) - sample(scene,x+1,y,h);
  float dy = sample(scene,x,y-1,h) - sample(scene,x,y+1,h);
  float green = MIN(1, MAX(0, (h - scene->water - .45) * .77));
  float stone = MIN(1, MAX(0, (dx*dx + dy*dy - 3) / 9));
  float light = .92 + .05 * sin(x*.42+y*.23) + .04 * cos(y*.65-x*.11)
              + .06 * sin(x*73.1+y*257.7);
  float r = .91 - .52 * green;
  float g = .8 - .16 * green;
  float b = .56 - .25 * green;

  glColor3f(light * (r + stone * (.56-r)), light * (g + stone * (.54-g)),
            light * (b + stone * (.49-b)));
  glNormal3f(dx, dy, 2);
  glTexCoord2f(x*.25, y*.25);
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

static void
shadow(SCScene *scene, const SCObject *obj, double t)
{
  float p[3], radius, ground;
  int i;

  SCPosition(obj, t, p);
  ground = sample(scene, floorf(p[0]), floorf(p[1]), -65536);
  if (ground < scene->water || p[2] - .5 * obj->scale[2] > ground + 2)
    return;
  radius = MIN(10, MAX(.54, .81 * MAX(obj->scale[0], obj->scale[1])));
  glBegin(GL_TRIANGLE_FAN);
  glColor4f(.03,.07,.12,.52);
  glVertex3f(p[0], p[1], ground + .035);
  glColor4f(.03,.07,.12,0);
  for (i = 0; i <= 24; i++)
    {
      float x = p[0] + radius * cos(i * M_PI / 12);
      float y = p[1] + radius * sin(i * M_PI / 12);

      glVertex3f(x, y, sample(scene, floorf(x), floorf(y), ground) + .035);
    }
  glEnd();
}

static void
sky(float pitch, float day)
{
  float horizon = MIN(.98, tanf(pitch) * 1.92);

  glDisable(GL_DEPTH_TEST);
  glDisable(GL_LIGHTING);
  glDisable(GL_FOG);
  glMatrixMode(GL_PROJECTION);
  glLoadIdentity();
  glMatrixMode(GL_MODELVIEW);
  glLoadIdentity();
  glBegin(GL_QUAD_STRIP);
  glColor3f(.06+.91*day,.09+.75*day,.18+.5*day);
  glVertex2f(-1,-1);
  glVertex2f(1,-1);
  glVertex2f(-1,horizon);
  glVertex2f(1,horizon);
  glColor3f(.03+.43*day,.05+.72*day,.12+.78*day);
  glVertex2f(-1,horizon + .32);
  glVertex2f(1,horizon + .32);
  glColor3f(.02+.1*day,.02+.42*day,.09+.67*day);
  glVertex2f(-1,horizon + 1);
  glVertex2f(1,horizon + 1);
  glEnd();
  glEnable(GL_DEPTH_TEST);
}

static void
water(SCScene *scene, const float *camera, double time, float day)
{
  float z = scene->water;
  float phase = fmod(time, 2 * M_PI);
  int i, j;

  GLfloat fog[] = {.58,.79,.84,1};

  fog[0] *= day;
  fog[1] *= day;
  fog[2] *= day;
  glFogfv(GL_FOG_COLOR, fog);
  glColor4f(.04,.09+.34*day,.16+.4*day,.76);
  glBegin(GL_QUADS);
  glVertex3f(-640,-640,z);
  glVertex3f(896,-640,z);
  glVertex3f(896,896,z);
  glVertex3f(-640,896,z);
  glEnd();
  glBegin(GL_LINES);
  for (i = 0; i < 96; i++)
    for (j = 0; j < 96; j++)
      {
        float x = floorf(camera[0]) + i - 48;
        float y = floorf(camera[1]) + j - 48;
        float wave = sinf(x*1.6 + y*.8 + phase) * cosf(y*2.4 - phase);
        float noise = sinf(x*13 + y*77);
        float alpha = MAX(0, wave * noise - .28);

        if (!alpha)
          continue;
        glColor4f(.8,.98,1,alpha * .56);
        glVertex3f(x + noise, y + wave, z+.025);
        glVertex3f(x + noise + alpha, y + wave + .08, z+.025);
      }
  glEnd();
}

/* Reject spheres outside the camera frustum before tessellating meshes. */
static BOOL
visible(const SCObject *obj, const float *camera, float aspect)
{
  float depth = 0, horizontal = 0, vertical = 0;
  float radius = 0;
  int i;

  for (i = 0; i < 3; i++)
    {
      float delta = obj->position[i] - camera[i];

      depth += delta * camera[3+i];
      horizontal += delta * camera[6+i];
      vertical += delta * camera[9+i];
      radius += obj->scale[i] * obj->scale[i];
    }
  radius = .5 * sqrtf(radius) + 1;
  return depth >= -radius && depth <= 800 + radius
      && fabsf(horizontal) < (depth + radius) * .521 * aspect + radius
      && fabsf(vertical) < (depth + radius) * .521 + radius;
}

static unsigned
movement(unichar key)
{
  switch (key)
    {
      case 'w': case NSUpArrowFunctionKey: return SCForward;
      case 's': case NSDownArrowFunctionKey: return SCBack;
      case 'a': return SCLeft;
      case 'd': return SCRight;
      case NSLeftArrowFunctionKey: return SCTurnLeft;
      case NSRightArrowFunctionKey: return SCTurnRight;
      case ' ': return SCUp;
      case 'c': return SCDown;
      default: return 0;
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
  if (_scene && [_scene->textures count])
    {
      NSEnumerator *list = [_scene->textures objectEnumerator];
      NSNumber *number;

      [[self openGLContext] makeCurrentContext];
      while ((number = [list nextObject]))
        {
          GLuint name = [number unsignedIntValue];

          glDeleteTextures(1, &name);
        }
      [_scene->textures removeAllObjects];
    }
  ASSIGN(_scene, scene);
  _flightKey = NO;
  if (scene)
    scene->landDirty = YES;
  [self setNeedsDisplay: YES];
}

- (BOOL) acceptsFirstResponder
{
  return YES;
}

- (void) releaseControls
{
  if (_scene)
    _scene->controls &= SCFly;
  _flightKey = NO;
}

- (BOOL) resignFirstResponder
{
  [self releaseControls];
  return YES;
}

- (void) keyDown: (NSEvent *)event
{
  NSString *text = [[event charactersIgnoringModifiers] lowercaseString];
  unichar key;

  if (!_scene || ![text length] || ([event modifierFlags] & NSCommandKeyMask))
    return;
  key = [text characterAtIndex: 0];
  if (key == 'f')
    {
      if (!_flightKey && ![event isARepeat])
        {
          _scene->controls ^= SCFly;
          _scene->dirty = YES;
        }
      _flightKey = YES;
    }
  else if (key == 'r')
    {
      _scene->orbit = 0;
      _scene->pitch = .24;
      _scene->distance = 5.2;
    }
  else
    _scene->controls |= movement(key);
}

- (void) keyUp: (NSEvent *)event
{
  NSString *text = [[event charactersIgnoringModifiers] lowercaseString];

  if (!_scene || ![text length])
    return;
  if ([text isEqual: @"f"])
    _flightKey = NO;
  _scene->controls &= ~movement([text characterAtIndex: 0]);
}

- (void) mouseDown: (NSEvent *)event
{
  _down = [event locationInWindow];
  [[self window] makeFirstResponder: self];
}

- (void) mouseUp: (NSEvent *)event
{
  NSPoint mouse = [event locationInWindow];
  NSPoint p = [self convertPoint: mouse fromView: nil];
  NSSize size = [self bounds].size;
  float ray[3], camera[12], limit = 512;
  int i;
  NSNumber *hit;

  if (!_scene || hypot(mouse.x-_down.x, mouse.y-_down.y) > 4 || !size.height)
    return;
  [_scene camera: camera time: [NSDate timeIntervalSinceReferenceDate]];
  for (i = 0; i < 3; i++)
    ray[i] = camera[3+i] + .52057 / size.height *
      ((size.width - 2*p.x)*camera[6+i] + (2*p.y - size.height)*camera[9+i]);
  hit = SCRay(_scene, camera, ray, &limit, NO);
  [[NSNotificationCenter defaultCenter] postNotificationName: @"SCSelection"
    object: self userInfo: hit ? [NSDictionary dictionaryWithObject: hit
      forKey: @"id"] : nil];
}

- (void) mouseDragged: (NSEvent *)event
{
  if (!_scene)
    return;
  _scene->orbit -= [event deltaX] * .01;
  _scene->pitch = MIN(1.54, MAX(.02, _scene->pitch + [event deltaY] * .01));
  [self setNeedsDisplay: YES];
}

- (void) scrollWheel: (NSEvent *)event
{
  if (_scene)
    _scene->distance = MIN(350, MAX(1.5, _scene->distance
                                   * exp(-.1 * [event deltaY])));
  [self setNeedsDisplay: YES];
}

- (void) drawRect: (NSRect)rect
{
  NSSize size = [self bounds].size;
  GLfloat light[] = {-.6,-.4,1,0};
  GLfloat ambient[] = {.49,.51,.57,1};
  GLfloat sun[] = {.83,.78,.68,1};
  GLfloat haze[] = {.97,.84,.68,1};
  float camera[12];
  double t = [NSDate timeIntervalSinceReferenceDate];
  NSEnumerator *items;
  NSData *item;
  NSNumber *key;
  GLUquadric *mesh;

  float day;
  int i;

  if (!_scene || size.height < 1 || size.width < 1)
    return;
  [_scene camera: camera time: t];
  [[self openGLContext] makeCurrentContext];
  glViewport(0, 0, size.width, size.height);
  glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
  day = MAX(0, MIN(1, .26 + 1.2 * sin(_scene->phase)));
  sky(_scene->pitch, day);
  light[0] = cosf(_scene->phase);
  light[1] = _scene->sun[1] - .3;
  light[2] = MAX(.1, sinf(_scene->phase));
  for (i = 0; i < 3; i++)
    {
      ambient[i] *= .33 + .67 * day;
      sun[i] *= day;
      haze[i] *= .12 + .88 * day;
    }
  glMatrixMode(GL_PROJECTION);
  glLoadIdentity();
  gluPerspective(55, size.width / size.height, .1, 800);
  glMatrixMode(GL_MODELVIEW);
  glLoadIdentity();
  gluLookAt(camera[0], camera[1], camera[2], camera[0] + camera[3],
            camera[1] + camera[4], camera[2] + camera[5], 0, 0, 1);
  glEnable(GL_FOG);
  glFogi(GL_FOG_MODE, GL_LINEAR);
  glFogfv(GL_FOG_COLOR, haze);
  glFogf(GL_FOG_START, _scene->distance + 24);
  glFogf(GL_FOG_END, _scene->distance + _scene->drawDistance);
  glEnable(GL_NORMALIZE);
  glEnable(GL_COLOR_MATERIAL);
  glEnable(GL_LIGHTING);
  glEnable(GL_LIGHT0);
  glLightModelfv(GL_LIGHT_MODEL_AMBIENT, ambient);
  glLightfv(GL_LIGHT0, GL_POSITION, light);
  glLightfv(GL_LIGHT0, GL_DIFFUSE, sun);
  if (!_landList || !glIsList(_landList) || _scene->landDirty)
    {
      if (!_landList)
        _landList = glGenLists(1);
      glNewList(_landList, GL_COMPILE);
      drawLand(_scene);
      glEndList();
      _scene->landDirty = NO;
    }
  if (!glIsTexture(_maps[0]))
    makeMaps(_maps);
  glEnable(GL_TEXTURE_2D);
  glBindTexture(GL_TEXTURE_2D, _maps[GroundMap]);
  glCallList(_landList);
  glDisable(GL_TEXTURE_2D);
  mesh = gluNewQuadric();
  items = [_scene->objects keyEnumerator];
  while ((key = [items nextObject]))
    {
      SCObject obj;

      [[_scene->objects objectForKey: key] getBytes: &obj];
      if (!SCWorldObject(_scene, &obj)
          || !visible(&obj, camera, size.width / size.height))
        continue;
      drawObject(mesh, _scene, &obj, t, _maps);
      if ([key isEqual: _scene->selected])
        {
          glDisable(GL_LIGHTING);
          glColor3f(1,.76,.09);
          glPushMatrix();
          glTranslatef(obj.position[0],obj.position[1],obj.position[2]);
          glScalef(obj.scale[0]+.05,obj.scale[1]+.05,obj.scale[2]+.05);
          glPolygonMode(GL_FRONT_AND_BACK, GL_LINE);
          box(obj.scale);
          glPolygonMode(GL_FRONT_AND_BACK, GL_FILL);
          glPopMatrix();
          glEnable(GL_LIGHTING);
        }
    }
  if (!_scene->localID)
    {
      SCObject local = {0};

      memcpy(local.uuid, _scene->agent, 16);
      local.kind = 47;
      local.local = YES;
      memcpy(local.position, _scene->center, sizeof(local.position));
      local.scale[2] = 1.86;
      drawObject(mesh, _scene, &local, t, _maps);
    }
  if (_scene->reflections && camera[2] > _scene->water)
    {
      GLdouble plane[] = {0,0,1,-_scene->water};

      glPushMatrix();
      glTranslatef(0,0,2*_scene->water);
      glScalef(1,1,-1);
      glClipPlane(GL_CLIP_PLANE0, plane);
      glEnable(GL_CLIP_PLANE0);
      items = [_scene->objects objectEnumerator];
      while ((item = [items nextObject]))
        {
          SCObject obj;

          [item getBytes: &obj];
          if (SCWorldObject(_scene, &obj)
              && obj.position[2] + obj.scale[2]*.5 > _scene->water
              && visible(&obj, camera, size.width/size.height))
            drawObject(mesh, _scene, &obj, t, _maps);
        }
      glDisable(GL_CLIP_PLANE0);
      glPopMatrix();
    }
  gluDeleteQuadric(mesh);
  glDisable(GL_LIGHTING);
  glEnable(GL_BLEND);
  glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
  glDepthMask(GL_FALSE);
  items = [_scene->objects objectEnumerator];
  while ((item = [items nextObject]))
    if (!((const SCObject *)[item bytes])->parent
        && visible([item bytes], camera, size.width / size.height))
      shadow(_scene, [item bytes], t);
  water(_scene, camera, t, day);
  glDepthMask(GL_TRUE);
  glDisable(GL_BLEND);
  [[self openGLContext] flushBuffer];
}

@end

