/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import "SCController.h"
#import "SCSimulator.h"
#import "SCWorldView.h"
#include <GL/gl.h>
#import <GNUstepGUI/GSVersion.h>
#include <curl/curl.h>

@interface SCTestController : SCController

- (void) runTests: (NSString *)grid;

@end

@implementation SCTestController

- (void) submit: (NSString *)url expecting: (NSString *)message
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: 5];

  [_window makeFirstResponder: nil];
  [_url setStringValue: url];
  [_password setStringValue: @"some<&secret"];
  [_login performClick: nil];
  while (![_login isEnabled] && [end timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runUntilDate:
      [NSDate dateWithTimeIntervalSinceNow: 0.02]];
  NSAssert([_login isEnabled], @"Login timed out");
  NSAssert([[_status stringValue] rangeOfString: message].length,
           @"Unexpected status %@", [_status stringValue]);
}

- (void) press: (unichar)key down: (BOOL)down
{
  NSString *text = [NSString stringWithCharacters: &key length: 1];
  NSEvent *event = [NSEvent keyEventWithType: down ? NSKeyDown : NSKeyUp
    location: NSZeroPoint modifierFlags: 0 timestamp: 0
    windowNumber: [_world windowNumber] context: nil characters: text
    charactersIgnoringModifiers: text isARepeat: NO keyCode: 0];

  [_world sendEvent: event];
  [[NSRunLoop currentRunLoop] runUntilDate:
    [NSDate dateWithTimeIntervalSinceNow: .14]];
}

- (void) runTests: (NSString *)grid
{
  NSAssert([[_url stringValue] hasPrefix: @"https://login.agni."], @"Agni");
  [_grid selectItemAtIndex: 1];
  [self changeGrid: _grid];
  NSAssert([[_url stringValue] hasPrefix: @"https://login.aditi."], @"Aditi");
  [_grid selectItemAtIndex: 2];
  [self changeGrid: _grid];
  NSAssert([_url isEditable] && [_http isEnabled], @"Custom controls");
  [_first setStringValue: @"A&B"];
  [_last setStringValue: @"O'Neil"];
  [self submit: grid expecting: @"HTTPS"];
  [self submit: @"file:///etc/passwd" expecting: @"HTTPS"];
  [self submit: @"https://user@localhost" expecting: @"HTTPS"];
  [_http setState: NSOnState];
  [_caps setState: NSOnState];
  [_token setStringValue: @"123456"];
  [_start setStringValue: @"uri:Test&128&128&25"];
  [self submit: [grid stringByAppendingString: @"/login"]
     expecting: @"imulator"];
  NSAssert(![[_password stringValue] length] && ![[_token stringValue] length],
           @"Credentials still visible");
  NSAssert(![[_status stringValue] rangeOfString: @"private"].length,
           @"Capability URL exposed");
  [[NSRunLoop currentRunLoop] runUntilDate:
    [NSDate dateWithTimeIntervalSinceNow: 3.6]];
  NSAssert([_simulator connected] && [_world isVisible], @"No world");
  NSAssert([[_simulator region] isEqual: @"Harbor"], @"Region name");
  NSAssert([[_simulator scene]->objects count] == 36, @"Object updates");
  {
    NSData *data = [[_simulator scene]->objects objectForKey:
      [NSNumber numberWithInt: 5]];
    const SCObject *avatar = [data bytes];

    NSAssert(avatar && avatar->local && avatar->position[0] == 132,
             @"Local avatar identification");
    data = [[_simulator scene]->objects objectForKey:
      [NSNumber numberWithInt: 41]];
    NSAssert(((const SCObject *)[data bytes])->shape == SCBall, @"Sphere");
  }
  NSAssert([[_status stringValue] rangeOfString:
            @"GetTexture, MapLayer"].length,
           @"Capability discovery");
  NSAssert([_simulator scene]->patches[8][8], @"Terrain missing");
  NSAssert([_simulator scene]->heights[128][128] > 23
           && [_simulator scene]->heights[128][143] < 23, @"Terrain slope");
  [_world display];
  [[_view openGLContext] makeCurrentContext];
  NSAssert(glGetString(GL_VERSION) != NULL, @"No GL context");
  NSAssert(glGetError() == GL_NO_ERROR, @"GL rendering error");
  [[NSRunLoop currentRunLoop] runUntilDate:
    [NSDate dateWithTimeIntervalSinceNow: .4]];
  NSAssert([_world firstResponder] == _view, @"World keyboard focus");
  [self press: ' ' down: YES];
  [self press: ' ' down: NO];
  [self press: 'w' down: YES];
  [self press: 'w' down: NO];
  NSAssert([_simulator scene]->center[0] > 132, @"Simulator position");
  [self press: NSLeftArrowFunctionKey down: YES];
  [self press: NSLeftArrowFunctionKey down: NO];
  [self press: 'f' down: YES];
  [self press: 'f' down: NO];
  [self press: ' ' down: YES];
  [self press: ' ' down: NO];
  [self press: 'f' down: YES];
  [self press: 'f' down: NO];
  [self press: 's' down: YES];
  [self press: 'd' down: YES];
  [self press: 's' down: NO];
  [self press: 'd' down: NO];
  [self press: 'a' down: YES];
  [_view releaseControls];
  [[NSRunLoop currentRunLoop] runUntilDate:
    [NSDate dateWithTimeIntervalSinceNow: .22]];
  [_world performClose: nil];
  NSAssert(!_simulator && [_window isVisible], @"Logout failed");
  [_caps setState: NSOffState];
  [_last setStringValue: @""];
  [_start setStringValue: @""];
  [self submit: [grid stringByAppendingString: @"/bool"]
     expecting: @"unavailable simulator"];
  [self submit: [grid stringByAppendingString: @"/fault"] expecting: @"fault"];
  [self submit: [grid stringByAppendingString: @"/bad"] expecting: @"Invalid"];
  [self submit: [grid stringByAppendingString: @"/redirect"]
     expecting: @"HTTP 307"];
  [self submit: [grid stringByAppendingString: @"/deny"]
     expecting: @"one-time code"];
  [self submit: [grid stringByAppendingString: @"/partial"]
     expecting: @"Missing login"];
}

@end

int
main(int argc, char **argv)
{
  if (argc != 2 || curl_global_init(CURL_GLOBAL_DEFAULT) != CURLE_OK)
    return 1;
  ENTER_POOL
    SCTestController *controller = [[SCTestController alloc] init];

    NSString *backend = [NSString stringWithFormat: @"libgnustep-back-%d%02d",
      GNUSTEP_GUI_MAJOR_VERSION, GNUSTEP_GUI_MINOR_VERSION];

    if (![NSBundle pathForLibraryResource: backend
                                   ofType: @"bundle"
                              inDirectory: @"Bundles"]
        && ![NSBundle pathForLibraryResource: @"libgnustep-back"
                                   ofType: @"bundle"
                              inDirectory: @"Bundles"])
      {
        fprintf(stderr, "GNUstep GUI backend required\n");
        return 1;
      }
    [NSApplication sharedApplication];
    [controller applicationDidFinishLaunching: nil];
    [controller runTests: [NSString stringWithUTF8String: argv[1]]];
    RELEASE(controller);
  LEAVE_POOL
  curl_global_cleanup();
  return 0;
}

