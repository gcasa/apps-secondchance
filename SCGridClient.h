/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import <Foundation/Foundation.h>

/* Synchronous calls. Initialize libcurl before use. Treat the returned
   session and capability URLs as secrets. Errors are optional. */
@interface SCGridClient : NSObject
{
  NSString *_endpoint;
  BOOL _allowHTTP;
}

/* Accepts agni, aditi, or an explicit login URL. */
- (id) initWithGrid: (NSString *)grid allowHTTP: (BOOL)allowHTTP;
- (NSString *) endpoint;

/* Returns scalar login fields, excluding nested inventory and other lists. */
- (NSDictionary *) loginFirst: (NSString *)first
                         last: (NSString *)last
                     password: (NSString *)password
                        token: (NSString *)token
                        start: (NSString *)start
                        error: (NSError **)error;

/* Ask the seed service for a map of capability names to URLs. */
- (NSDictionary *) capabilities: (NSArray *)names
                     forSession: (NSDictionary *)session
                          error: (NSError **)error;

@end

