/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import "SCController.h"
#import "SCTools.h"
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

- (void) exerciseTools
{
  float v[] = {128,128,24};
  NSDate *timeout;
  NSNumber *number = [NSNumber numberWithInt: 3];
  SCScene *scene = [_simulator scene];
  NSPopUpButton *section;
  NSTextField *input;
  int i;

  NSAssert([scene->assets count] == 2, @"Mesh and texture");
  NSAssert(!SCDecodeMesh([NSData data]), @"Empty mesh");
  NSAssert(!SCDecodeTexture([NSData data]), @"Empty texture");
  NSAssert([scene->motions count] == 1, @"Skeletal animation");
  NSAssert([_simulator->wearables count] == 1, @"Wearable slots");
  {
    SCObject obj;
    NSData *linked = [scene->objects objectForKey:
      [NSNumber numberWithInt: 11]];

    [linked getBytes: &obj];
    NSAssert(obj.parent == 10 && SCWorldObject(scene, &obj), @"Linked child");
    NSAssert(obj.position[0] == 106 && obj.position[2] == 28,
             @"Parent translation");
    [[scene->objects objectForKey: [NSNumber numberWithInt: 12]]
      getBytes: &obj];
    NSAssert(obj.parent == 5 && SCWorldObject(scene, &obj), @"Attachment");
  }
  NSAssert([scene->appearances count] == 1, @"Avatar bake");
  NSAssert([_simulator->friends count] && [_simulator->groups count],
           @"Contacts and groups");
  NSAssert([_simulator->regions objectForKey: @"Island"], @"Map reply");
  NSAssert([[_simulator->history description] rangeOfString: @"Ada"].length,
           @"Incoming chat");
  [_tools show: self];
  section = [_tools valueForKey: @"section"];
  input = [_tools valueForKey: @"input"];
  for (i = 0; i < 10; i++)
    {
      [section selectItemAtIndex: i];
      [section sendAction: [section action] to: [section target]];
      if (i <= 2)
        {
          [[input window] makeFirstResponder: nil];
          [input setStringValue: @"Howdy"];
          [input sendAction: [input action] to: [input target]];
        }
      [[NSRunLoop currentRunLoop] runUntilDate:
        [NSDate dateWithTimeIntervalSinceNow: .12]];
    }
  NSAssert([_simulator->items count] == 1, @"Inventory capability");
  {
    NSDictionary *entry = [[_simulator->items allValues] objectAtIndex: 0];

    [_simulator inventory: @"Wear" item: entry name: nil];
    [_simulator inventory: @"New folder" item: nil name: @"Fixture"];
    [_simulator inventory: @"Attach" item: entry name: nil];
    [_simulator inventory: @"Detach" item: entry name: nil];
  }
  [_simulator select: number];
  [_simulator action: @"Touch" vector: v];
  [_simulator action: @"Sit" vector: v];
  [_simulator action: @"Build box" vector: v];
  [_simulator action: @"Move" vector: v];
  [[NSRunLoop currentRunLoop] runUntilDate:
    [NSDate dateWithTimeIntervalSinceNow: .3]];
  [_simulator action: @"Stand" vector: v];
  [_simulator teleportX: 1 y: 1 position: v];
  timeout = [NSDate dateWithTimeIntervalSinceNow: 5];
  while (![[_simulator region] isEqual: @"Island"]
         && [timeout timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runUntilDate:
      [NSDate dateWithTimeIntervalSinceNow: .1]];
  NSAssert([[_simulator region] isEqual: @"Island"], @"Region transfer");
  [_simulator search: @""];
  timeout = [NSDate dateWithTimeIntervalSinceNow: 5];
  while (![[_simulator region] isEqual: @"Marina"]
         && [timeout timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runUntilDate:
      [NSDate dateWithTimeIntervalSinceNow: .1]];
  NSAssert([[_simulator region] isEqual: @"Marina"], @"Region crossing");
  [[NSRunLoop currentRunLoop] runUntilDate:
    [NSDate dateWithTimeIntervalSinceNow: .4]];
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
  [self exerciseTools];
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
    /* Keep the virtual display independent of any desktop icon manager. */
    {
      NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
      NSMutableDictionary *domain =
        [NSMutableDictionary dictionaryWithDictionary:
        [defaults volatileDomainForName: NSArgumentDomain]];

      [domain setObject: @"NO" forKey: @"GSUseIconManager"];
      [defaults removeVolatileDomainForName: NSArgumentDomain];
      [defaults setVolatileDomain: domain forName: NSArgumentDomain];
    }
    [NSApplication sharedApplication];
#ifdef SC_WEBRTC
    extern BOOL SCVoiceLoopback(void);

    if (!SCVoiceLoopback())
      {
        NSLog(@"WebRTC audio loopback failed");
        exit(1);
      }
    NSLog(@"WebRTC audio loopback passed");
#endif
    [controller applicationDidFinishLaunching: nil];
    NS_DURING
      [controller runTests: [NSString stringWithUTF8String: argv[1]]];
    NS_HANDLER
      NSLog(@"Test failure %@", localException);
      exit(1);
    NS_ENDHANDLER
    RELEASE(controller);
  LEAVE_POOL
  curl_global_cleanup();
  return 0;
}

