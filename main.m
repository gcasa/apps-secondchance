/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import "SCController.h"
#include <curl/curl.h>

int
main(int argc, char **argv)
{
  if (curl_global_init(CURL_GLOBAL_DEFAULT) != CURLE_OK)
    return 1;
  ENTER_POOL
    SCController *controller = [[SCController alloc] init];

    [NSApplication sharedApplication];
    [NSApp setDelegate: controller];
    [NSApp run];
    RELEASE(controller);
  LEAVE_POOL
  curl_global_cleanup();
  return 0;
}

