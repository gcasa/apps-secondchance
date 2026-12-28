/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import "SCScene.h"
#include <GL/glu.h>

void SCDrawAvatar(GLUquadric *mesh, const SCObject *obj, double time,
                  BOOL flying, GLuint *layers, NSArray *animations,
                  NSData *appearance, SCScene *scene);

