/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import "SCController.h"
#import "SCGridClient.h"
#import "SCSimulator.h"
#import "SCWorldView.h"
#import "SCTools.h"

@interface SCBanner : NSView

@end

@implementation SCBanner

- (void) drawRect: (NSRect)rect
{
  NSColor *sky = [NSColor colorWithCalibratedRed: 0.09 green: 0.23
                                           blue: 0.30 alpha: 1];
  NSColor *sea = [NSColor colorWithCalibratedRed: 0.15 green: 0.53
                                           blue: 0.54 alpha: 1];
  NSGradient *gradient = [[NSGradient alloc] initWithStartingColor: sky
                                                      endingColor: sea];
  NSDictionary *style = [NSDictionary dictionaryWithObjectsAndKeys:
    [NSFont boldSystemFontOfSize: 26], NSFontAttributeName,
    [NSColor whiteColor], NSForegroundColorAttributeName, nil];
  NSPoint ridge[] = {{205, 0}, {330, 35}, {360, 25}, {400, 47},
                     {450, 22}, {520, 58}, {520, 0}};
  NSBezierPath *path = [NSBezierPath bezierPath];

  [gradient drawInRect: [self bounds] angle: 0];
  RELEASE(gradient);
  [[NSColor colorWithCalibratedRed: 1 green: 0.81 blue: 0.5 alpha: 1] set];
  [[NSBezierPath bezierPathWithOvalInRect: NSMakeRect(410, 18, 48, 48)] fill];
  [path appendBezierPathWithPoints: ridge count: 7];
  [sky set];
  [path fill];
  [@"SecondChance" drawAtPoint: NSMakePoint(26, 25) withAttributes: style];
}

@end

static NSTextField *
field(NSView *view, NSRect frame, BOOL secure)
{
  Class type = secure ? [NSSecureTextField class] : [NSTextField class];
  NSTextField *input = AUTORELEASE([[type alloc] initWithFrame: frame]);

  [input setBezeled: YES];
  [input setFont: [NSFont systemFontOfSize: 14]];
  [view addSubview: input];
  return input;
}

static NSTextField *
label(NSView *view, NSString *text, NSRect frame)
{
  NSTextField *item = AUTORELEASE([[NSTextField alloc] initWithFrame: frame]);

  [item setEditable: NO];
  [item setSelectable: NO];
  [item setBezeled: NO];
  [item setBordered: NO];
  [item setDrawsBackground: NO];
  [item setStringValue: text];
  [view addSubview: item];
  return item;
}

static NSButton *
checkBox(NSView *view, NSString *title, CGFloat y)
{
  NSButton *button = AUTORELEASE([[NSButton alloc]
    initWithFrame: NSMakeRect(24, y, 470, 22)]);

  [button setButtonType: NSSwitchButton];
  [button setTitle: title];
  [view addSubview: button];
  return button;
}

static NSString *
trimmed(NSTextField *input)
{
  return [[input stringValue] stringByTrimmingCharactersInSet:
    [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

@implementation SCController

- (void) stopServices
{
  [_tools stop];
  [_assets stop];
  DESTROY(_tools);
  DESTROY(_assets);
}

- (void) dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [self stopServices];
  DESTROY(_nextSimulator);
  DESTROY(_client);
  [_world setDelegate: nil];
  DESTROY(_world);
  DESTROY(_simulator);
  DESTROY(_window);
  DESTROY(_attempt);
  DESTROY(_customURL);
  DEALLOC;
}

- (void) applicationDidFinishLaunching: (NSNotification *)note
{
  NSMenu *menu = AUTORELEASE([[NSMenu alloc] initWithTitle: @"SecondChance"]);
  NSMenu *edit = AUTORELEASE([[NSMenu alloc] initWithTitle: @"Edit"]);
  NSView *view;
  SCBanner *banner;

  [menu setSubmenu: edit forItem:
    [menu addItemWithTitle: @"Edit" action: NULL keyEquivalent: @""]];
  [edit addItemWithTitle: @"Cut" action: @selector(cut:) keyEquivalent: @"x"];
  [edit addItemWithTitle: @"Copy" action: @selector(copy:) keyEquivalent: @"c"];
  [edit addItemWithTitle: @"Paste" action: @selector(paste:)
           keyEquivalent: @"v"];
  [edit addItemWithTitle: @"Select All" action: @selector(selectAll:)
           keyEquivalent: @"a"];
  [menu addItemWithTitle: @"World tools" action: @selector(showTools:)
           keyEquivalent: @"t"];
  [[menu itemWithTitle: @"World tools"] setTarget: self];
  [menu addItemWithTitle: @"Log Out" action: @selector(disconnect:)
           keyEquivalent: @"l"];
  [[menu itemWithTitle: @"Log Out"] setTarget: self];
  [menu addItemWithTitle: @"Quit" action: @selector(terminate:)
           keyEquivalent: @"q"];
  [NSApp setMainMenu: menu];

  _window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 520, 534)
    styleMask: NSTitledWindowMask | NSClosableWindowMask
               | NSMiniaturizableWindowMask
    backing: NSBackingStoreBuffered defer: NO];
  [_window setTitle: @"SecondChance"];
  [_window setReleasedWhenClosed: NO];
  view = [_window contentView];
  banner = [[SCBanner alloc] initWithFrame: NSMakeRect(0, 454, 520, 80)];
  [view addSubview: banner];
  RELEASE(banner);

  label(view, @"Grid", NSMakeRect(24, 410, 92, 20));
  _grid = AUTORELEASE([[NSPopUpButton alloc]
    initWithFrame: NSMakeRect(126, 405, 370, 28) pullsDown: NO]);
  [_grid addItemWithTitle: @"Second Life (Agni)"];
  [_grid addItemWithTitle: @"Second Life Beta (Aditi)"];
  [_grid addItemWithTitle: @"Custom grid"];
  [_grid setTarget: self];
  [_grid setAction: @selector(changeGrid:)];
  [view addSubview: _grid];
  label(view, @"Login URL", NSMakeRect(24, 372, 100, 20));
  _url = field(view, NSMakeRect(126, 368, 370, 26), NO);
  [_url setFont: [NSFont systemFontOfSize: 12]];
  _http = checkBox(view, @"Allow unencrypted HTTP for local testing", 338);
  label(view, @"First name", NSMakeRect(24, 301, 220, 20));
  label(view, @"Last name", NSMakeRect(270, 301, 226, 20));
  _first = field(view, NSMakeRect(24, 273, 226, 26), NO);
  _last = field(view, NSMakeRect(270, 273, 226, 26), NO);
  [_last setStringValue: @"Resident"];
  label(view, @"Password", NSMakeRect(24, 240, 220, 20));
  label(view, @"One-time code (optional)", NSMakeRect(270, 240, 226, 20));
  _password = field(view, NSMakeRect(24, 212, 226, 26), YES);
  _token = field(view, NSMakeRect(270, 212, 226, 26), YES);
  label(view, @"Start at", NSMakeRect(24, 169, 100, 20));
  _start = field(view, NSMakeRect(126, 165, 370, 26), NO);
  [_start setStringValue: @"last"];
  [_start setToolTip: @"Enter last, home, or uri:Region&128&128&25"];
  _caps = checkBox(view, @"Show available services after login", 128);
  _status = label(view, @"", NSMakeRect(24, 14, 340, 90));
  [[_status cell] setWraps: YES];
  _login = AUTORELEASE([[NSButton alloc]
    initWithFrame: NSMakeRect(376, 66, 120, 38)]);
  [_login setTitle: @"Log In"];
  [_login setTarget: self];
  [_login setAction: @selector(login:)];
  [_login setKeyEquivalent: @"\r"];
  [view addSubview: _login];
  [_url setNextKeyView: _first];
  [_first setNextKeyView: _last];
  [_last setNextKeyView: _password];
  [_password setNextKeyView: _token];
  [_token setNextKeyView: _start];
  [_start setNextKeyView: _url];
  [self changeGrid: nil];
  [_window center];
  [_window makeKeyAndOrderFront: self];
  [_window makeFirstResponder: _first];
  [NSApp activateIgnoringOtherApps: YES];
}

- (BOOL) applicationShouldTerminateAfterLastWindowClosed: (NSApplication *)app
{
  return YES;
}

- (void) changeGrid: (id)sender
{
  NSInteger index = [_grid indexOfSelectedItem];
  BOOL custom = index == 2;
  NSString *url;

  if (sender && [_url isEditable])
    ASSIGNCOPY(_customURL, [_url stringValue]);
  url = _customURL ? _customURL : @"";
  if (!custom)
    {
      SCGridClient *client = [[SCGridClient alloc]
        initWithGrid: index == 0 ? @"agni" : @"aditi" allowHTTP: NO];

      url = AUTORELEASE(RETAIN([client endpoint]));
      RELEASE(client);
    }
  [_password setStringValue: @""];
  [_token setStringValue: @""];
  [_http setState: NSOffState];
  [_http setEnabled: custom];
  [_url setEditable: custom];
  [_url setBordered: NO];
  [_url setBezeled: custom];
  [_url setDrawsBackground: custom];
  [_url setStringValue: url];
  [_status setStringValue: custom ? @"Enter a trusted grid login URL." : @""];
  [_window makeFirstResponder: custom ? _url : _first];
}

- (void) setBusy: (BOOL)busy
{
  NSEnumerator *views = [[[_window contentView] subviews] objectEnumerator];
  NSView *view;

  while ((view = [views nextObject]))
    if ([view isKindOfClass: [NSControl class]] && view != _status)
      [(NSControl *)view setEnabled: !busy];
  [_http setEnabled: !busy && [_grid indexOfSelectedItem] == 2];
  [_login setTitle: busy ? @"Logging in..." : @"Log In"];
}

- (void) login: (id)sender
{
  SCGridClient *client;
  NSDictionary *request;

  if (_simulator)
    {
      [self disconnect: self];
      return;
    }
  if (![_login isEnabled] || ![_window makeFirstResponder: nil])
    return;
  client = AUTORELEASE([[SCGridClient alloc] initWithGrid: trimmed(_url)
    allowHTTP: [_http state] == NSOnState]);
  if (!client)
    {
      [_status setStringValue: @"Enter a valid HTTPS login URL."];
      return;
    }
  if (![trimmed(_first) length] || ![[_password stringValue] length])
    {
      [_status setStringValue: @"Enter your first name and password."];
      return;
    }
  DESTROY(_attempt);
  _attempt = [[NSObject alloc] init];
  request = [NSDictionary dictionaryWithObjectsAndKeys:
    _attempt, @"attempt",
    client, @"client", trimmed(_first), @"first",
    [trimmed(_last) length] ? trimmed(_last) : @"Resident", @"last",
    [_password stringValue], @"password", trimmed(_token), @"token",
    [trimmed(_start) length] ? trimmed(_start) : @"last", @"start",
    [NSNumber numberWithBool: [_caps state] == NSOnState], @"caps", nil];
  [_password setStringValue: @""];
  [_token setStringValue: @""];
  [_status setStringValue: @"Contacting the grid..."];
  [self setBusy: YES];
  [NSThread detachNewThreadSelector: @selector(connect:)
                          toTarget: self withObject: request];
}

- (void) disconnect: (id)sender
{
  if (!_simulator)
    return;
  [_timer invalidate];
  _timer = nil;
  [self stopServices];
  [_nextSimulator leaveRegion];
  DESTROY(_nextSimulator);
  [_simulator logout];
  DESTROY(_simulator);
  DESTROY(_client);
  DESTROY(_attempt);
  _inWorld = NO;
  [_view setScene: nil];
  [_view clearGLContext];
  [_world orderOut: self];
  [self setBusy: NO];
  [_status setStringValue: @"Disconnected."];
  [_window makeKeyAndOrderFront: self];
  [_window makeFirstResponder: _password];
}

- (void) windowWillClose: (NSNotification *)note
{
  if ([note object] == _world)
    [self disconnect: self];
}

- (void) applicationWillTerminate: (NSNotification *)note
{
  [_timer invalidate];
  _timer = nil;
  [self stopServices];
  [_nextSimulator leaveRegion];
  [_simulator logout];
}

- (void) showTools: (id)sender
{
  if (_inWorld)
    [_tools show: self];
}

- (void) selection: (NSNotification *)note
{
  NSNumber *key = [[note userInfo] objectForKey: @"id"];

  [_simulator select: key];
  if (key)
    [_simulator record: [NSString stringWithFormat:
      @"Selected object %@. Open Build & interact for actions.", key]];
}

- (void) showWorld
{
  if (!_world)
    {
      NSView *content;
      NSButton *logout;

      _world = [[NSWindow alloc] initWithContentRect: NSMakeRect(0,0,840,560)
        styleMask: NSTitledWindowMask | NSResizableWindowMask
                   | NSClosableWindowMask | NSMiniaturizableWindowMask
        backing: NSBackingStoreBuffered defer: NO];
      [_world setReleasedWhenClosed: NO];
      [_world setDelegate: self];
      [_world setMinSize: NSMakeSize(540, 360)];
      content = [_world contentView];
      _view = AUTORELEASE([[SCWorldView alloc]
        initWithFrame: NSMakeRect(0, 46, 840, 514)]);
      [_view setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
      [content addSubview: _view];
      [[NSNotificationCenter defaultCenter] addObserver: self
        selector: @selector(selection:) name: @"SCSelection" object: _view];
      _info = label(content, @"", NSMakeRect(14, 12, 582, 22));
      [_info setAutoresizingMask: NSViewWidthSizable];
      logout = AUTORELEASE([[NSButton alloc]
        initWithFrame: NSMakeRect(600, 7, 118, 32)]);
      [logout setTitle: @"World tools"];
      [logout setAutoresizingMask: NSViewMinXMargin];
      [logout setTarget: self];
      [logout setAction: @selector(showTools:)];
      [content addSubview: logout];
      logout = AUTORELEASE([[NSButton alloc]
        initWithFrame: NSMakeRect(724, 7, 104, 32)]);
      [logout setTitle: @"Log Out"];
      [logout setAutoresizingMask: NSViewMinXMargin];
      [logout setTarget: self];
      [logout setAction: @selector(disconnect:)];
      [content addSubview: logout];
      [_world center];
    }
  [_world setTitle: [NSString stringWithFormat: @"SecondChance  —  %@",
    [_simulator region] ? [_simulator region] : @"Region"]];
  _inWorld = YES;
  _assets = [[SCAssets alloc] initWithSimulator: _simulator];
  _tools = [[SCTools alloc] initWithSimulator: _simulator assets: _assets];
  [_view setScene: [_simulator scene]];
  if ([_caps state] == NSOnState)
    [_info setToolTip: [_status stringValue]];
  else
    [_info setToolTip: @"Open World tools for chat, maps and inventory."];
  [_world makeKeyAndOrderFront: self];
  [_world makeFirstResponder: _view];
  [_window orderOut: self];
}

- (void) windowDidResignKey: (NSNotification *)note
{
  [_view releaseControls];
}

- (void) discover: (NSDictionary *)request
{
  ENTER_POOL
    NSArray *names = [NSArray arrayWithObjects: @"EventQueueGet",
      @"GetTexture", @"GetMesh2", @"GetDisplayNames", @"FetchInventory2",
      @"MapLayer", @"ViewerAsset", @"FetchInventoryDescendents2",
      @"ProvisionVoiceAccountRequest", @"VoiceSignalingRequest", nil];
    SCGridClient *client = [request objectForKey: @"client"];
    NSError *error = nil;
    NSDictionary *map = [client capabilities: names
      forSession: [request objectForKey: @"session"] error: &error];
    NSMutableArray *found = [NSMutableArray array];
    NSEnumerator *items = [names objectEnumerator];
    NSString *name, *message;

    while ((name = [items nextObject]))
      if ([[map objectForKey: name] length])
        [found addObject: name];
    message = map ? [found componentsJoinedByString: @", "]
                  : [error localizedDescription];
    if (![message length])
      message = @"No requested services available.";
    [self performSelectorOnMainThread: @selector(services:)
      withObject: [NSDictionary dictionaryWithObjectsAndKeys:
        [@"Simulator services\n" stringByAppendingString: message], @"message",
        [request objectForKey: @"attempt"], @"attempt", map, @"map", nil]
      waitUntilDone: NO];
  LEAVE_POOL
}

- (void) startDiscovery
{
  NSDictionary *job = [NSDictionary dictionaryWithObjectsAndKeys:
    _attempt, @"attempt", _client, @"client",
    _simulator->login, @"session", nil];

  _simulator->allowHTTP = [_http state] == NSOnState;
  [NSThread detachNewThreadSelector: @selector(discover:)
                          toTarget: self withObject: job];
}

- (void) transition
{
  if (!_nextSimulator && _simulator->destination)
    {
      _nextSimulator = [[SCSimulator alloc]
        initWithSession: _simulator->destination];
      DESTROY(_simulator->destination);
      if (!_nextSimulator)
        [_simulator record: @"Invalid destination simulator."];
    }
  if (_nextSimulator)
    {
      NSString *error = [_nextSimulator poll];

      if (error)
        {
          [_simulator record: error];
          [_nextSimulator leaveRegion];
          DESTROY(_nextSimulator);
        }
      else if ([_nextSimulator connected])
        {
          [self stopServices];
          [_simulator leaveRegion];
          [_nextSimulator->history addObjectsFromArray: _simulator->history];
          [_nextSimulator record: @"Entered new region."];
          DESTROY(_simulator);
          _simulator = _nextSimulator;
          _nextSimulator = nil;
          DESTROY(_attempt);
          _attempt = [[NSObject alloc] init];
          [self startDiscovery];
          [self showWorld];
        }
    }
}

- (void) tick: (NSTimer *)timer
{
  NSString *error;

  [self transition];
  error = [_simulator poll];
  SCScene *scene = [_simulator scene];

  if (error && !_nextSimulator)
    {
      [self disconnect: self];
      [_status setStringValue: error];
      return;
    }
  if ([_simulator connected])
    {
      if (!_inWorld)
        [self showWorld];
      if ([NSDate timeIntervalSinceReferenceDate] >= _lastAssetTick)
        {
          [_assets tick];
          _lastAssetTick = [NSDate timeIntervalSinceReferenceDate] + .25;
        }
      [_tools refresh];
      if (scene->dirty)
        [_info setStringValue: [NSString stringWithFormat:
          @"%lu objects   |   WASD move    ← → turn    %@    R reset camera",
          (unsigned long)[scene->objects count],
          scene->controls & SCFly ? @"Space rise    C descend    F land"
                                  : @"Space jump    C crouch    F fly"]];
      [_view setNeedsDisplay: YES];
      scene->dirty = NO;
    }
}

- (void) finished: (NSDictionary *)result
{
  NSDictionary *session = [result objectForKey: @"session"];

  [_status setStringValue: [result objectForKey: @"message"]];
  if (!session)
    {
      [self setBusy: NO];
      return;
    }
  _simulator = [[SCSimulator alloc] initWithSession: session];
  if (!_simulator)
    {
      [self setBusy: NO];
      [_status setStringValue: @"Invalid or unavailable simulator endpoint."];
      return;
    }
  ASSIGN(_client, [result objectForKey: @"client"]);
  [self startDiscovery];
  [_login setTitle: @"Cancel"];
  [_login setEnabled: YES];
  _timer = [NSTimer timerWithTimeInterval: 1.0 / 30 target: self
    selector: @selector(tick:) userInfo: nil repeats: YES];
  [[NSRunLoop currentRunLoop] addTimer: _timer forMode: NSDefaultRunLoopMode];
  [[NSRunLoop currentRunLoop] addTimer: _timer
                              forMode: NSEventTrackingRunLoopMode];
}

- (void) services: (NSDictionary *)result
{
  if (!_simulator || [result objectForKey: @"attempt"] != _attempt)
    return;
  ASSIGN(_simulator->capabilities, [result objectForKey: @"map"]);
  if ([_caps state] == NSOnState)
    [_status setStringValue: [result objectForKey: @"message"]];
  [_info setToolTip: [result objectForKey: @"message"]];
}

- (void) connect: (NSDictionary *)request
{
  ENTER_POOL
    SCGridClient *client = [request objectForKey: @"client"];
    NSError *error = nil;
    NSDictionary *session =
      [client loginFirst: [request objectForKey: @"first"]
                    last: [request objectForKey: @"last"]
                password: [request objectForKey: @"password"]
                   token: [request objectForKey: @"token"]
                   start: [request objectForKey: @"start"]
                   error: &error];
    NSString *message = @"Connecting to simulator...";

    if (!session)
      message = [error localizedDescription];
    [self performSelectorOnMainThread: @selector(finished:)
      withObject: [NSDictionary dictionaryWithObjectsAndKeys:
        message, @"message", client, @"client", session, @"session", nil]
      waitUntilDone: NO];
  LEAVE_POOL
}

@end

