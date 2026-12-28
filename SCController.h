/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import <AppKit/AppKit.h>

@class SCSimulator, SCWorldView, SCAssets, SCTools, SCGridClient;

@interface SCController : NSObject
{
  NSWindow *_window;
  NSWindow *_world;
  SCWorldView *_view;
  SCSimulator *_simulator, *_nextSimulator;
  SCAssets *_assets;
  SCTools *_tools;
  SCGridClient *_client;
  double _lastAssetTick;
  NSTimer *_timer;
  BOOL _inWorld;
  NSObject *_attempt;
  NSTextField *_info;
  NSPopUpButton *_grid;
  NSTextField *_url;
  NSTextField *_first;
  NSTextField *_last;
  NSTextField *_password;
  NSTextField *_token;
  NSTextField *_start;
  NSButton *_http;
  NSButton *_caps;
  NSButton *_login;
  NSTextField *_status;
  NSString *_customURL;
}

- (void) applicationDidFinishLaunching: (NSNotification *)note;
- (void) changeGrid: (id)sender;
- (void) disconnect: (id)sender;
- (void) login: (id)sender;

@end

