/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import <Foundation/Foundation.h>
#include <stdint.h>

NSString *SCUUID(const uint8_t *data);
BOOL SCBytes(NSString *value, uint8_t *out);
NSString *SCXML(NSString *value);
id SCParseLLSD(NSData *data);
NSData *SCRequest(NSString *url, NSString *post, BOOL allowHTTP);

