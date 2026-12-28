/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import <AppKit/AppKit.h>
#import "SCAssets.h"

@class SCVoice;

@interface SCTools : NSObject
{
  SCSimulator *_sim;
  SCAssets *_assets;
  SCVoice *_voice;
  NSWindow *_window;
  NSPopUpButton *_section, *_choice, *_operation;
  NSTextField *_input, *_hint;
  NSButton *_go;
  NSTextView *_log;
  NSScrollView *_scroll;
  NSView *_map;
  unsigned _revision;
  NSTimeInterval _next;
}

- (id) initWithSimulator: (SCSimulator *)sim assets: (SCAssets *)assets;
- (void) preview: (NSString *)uid;
- (void) show: (id)sender;
- (void) refresh;
- (void) stop;

@end

