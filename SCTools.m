/* SecondChance, Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-only */

#import "SCTools.h"
#import "SCVoice.h"
#import "SCProtocol.h"
#include <math.h>

enum
{
  Chat, Friends, Groups, LocalMap, WorldMap, Inventory, Outfit, Build,
  Settings, Voice
};

@interface SCMapView : NSView
{
@public
  SCSimulator *sim;
  BOOL global;
  NSTextField *field;
  NSPopUpButton *choice;
}

@end

@implementation SCMapView

- (void) mouseDown: (NSEvent *)event
{
  NSPoint p = [self convertPoint: [event locationInWindow] fromView: nil];
  float width = [self bounds].size.width, height = [self bounds].size.height;

  if (global)
    {
      NSString *key = [NSString stringWithFormat: @"%d %d",
        (int)sim->mapX + (int)(7*p.x/width) - 3,
        (int)sim->mapY + (int)(7*p.y/height) - 3];
      NSArray *names = [sim->regions allKeysForObject: key];

      if ([names count])
        [choice selectItemWithTitle: [names objectAtIndex: 0]];
    }
  else
    {
      int x = MIN(255,MAX(0,256*p.x/width));
      int y = MIN(255,MAX(0,256*p.y/height));
      SCScene *scene = [sim scene];

      [field setStringValue: [NSString stringWithFormat: @"%d %d %.1f",
        x, y, MAX(scene->water,scene->heights[y][x]) + 1]];
    }
}

- (void) drawRect: (NSRect)rect
{
  NSSize size = [self bounds].size;
  SCScene *scene = [sim scene];
  float w = size.width/256, h = size.height/256;
  NSEnumerator *list;
  id item;
  int x, y;

  [[NSColor colorWithCalibratedRed: .07 green: .26 blue: .38 alpha: 1] set];
  NSRectFill([self bounds]);
  if (global)
    {
      NSDictionary *attrs = [NSDictionary dictionaryWithObjectsAndKeys:
        [NSFont systemFontOfSize: 10], NSFontAttributeName,
        [NSColor whiteColor], NSForegroundColorAttributeName, nil];

      w = size.width/7;
      h = size.height/7;
      list = [sim->regions keyEnumerator];
      while ((item = [list nextObject]))
        {
          NSString *coords = [sim->regions objectForKey: item];

          if (sscanf([coords UTF8String], "%d %d", &x, &y) != 2)
            continue;
          x -= sim->mapX;
          y -= sim->mapY;
          [[NSColor colorWithCalibratedRed: .14 green: .47 blue: .37
                                     alpha: 1] set];
          NSRectFill(NSMakeRect((x+3)*w,(y+3)*h,w-1,h-1));
          [item drawInRect: NSMakeRect((x+3)*w+2,(y+3)*h+1,w-4,h-3)
            withAttributes: attrs];
        }
      [[NSColor yellowColor] set];
      NSFrameRect(NSMakeRect(3*w,3*h,w,h));
      return;
    }
  for (x = 0; x < 256; x += 4)
    for (y = 0; y < 256; y += 4)
      {
        float z = scene->heights[y][x] - scene->water;

        if (scene->patches[y/16][x/16] && z >= 0)
          {
            [[NSColor colorWithCalibratedRed: .25 green: MIN(.72,.44+z*.015)
                                        blue: .3 alpha: 1] set];
            NSRectFill(NSMakeRect(w*x,h*y,w*4+1,h*4+1));
          }
      }
  list = [scene->objects objectEnumerator];
  while ((item = [list nextObject]))
    {
      const SCObject *obj = [item bytes];
      float s = obj->kind == 47 ? 5 : 2;

      if (obj->parent)
        continue;
      [(obj->kind == 47 ? [NSColor orangeColor] : [NSColor whiteColor]) set];
      NSRectFill(NSMakeRect(obj->position[0]*w-s/2,obj->position[1]*h-s/2,s,s));
    }
  [[NSColor yellowColor] set];
  [[NSBezierPath bezierPathWithOvalInRect:
    NSMakeRect(scene->center[0]*w-4,scene->center[1]*h-4,8,8)] fill];
}

@end

static NSPopUpButton *
popup(NSView *view, NSRect rect, NSString *names)
{
  NSPopUpButton *button = AUTORELEASE([[NSPopUpButton alloc]
    initWithFrame: rect pullsDown: NO]);

  if (names)
    [button addItemsWithTitles: [names componentsSeparatedByString: @"|"]];
  [view addSubview: button];
  return button;
}

static BOOL
coordinates(NSString *text, float *v)
{
  NSScanner *scanner = [NSScanner scannerWithString: text];
  int i;

  for (i = 0; i < 3; i++)
    if (![scanner scanFloat: v+i] || !isfinite(v[i]) || fabs(v[i]) > 65536)
      return NO;
  return [scanner isAtEnd];
}

@implementation SCTools

- (id) initWithSimulator: (SCSimulator *)sim assets: (SCAssets *)assets
{
  NSUserDefaults *prefs = [NSUserDefaults standardUserDefaults];
  SCScene *scene = [sim scene];

  self = [super init];
  if (self)
    {
      ASSIGN(_sim, sim);
      ASSIGN(_assets, assets);
      if ([prefs objectForKey: @"SCViewDistance"])
        scene->drawDistance = [prefs floatForKey: @"SCViewDistance"];
      scene->reflections = ![prefs boolForKey: @"SCHideReflections"];
      if ([prefs objectForKey: @"SCFixedHour"])
        {
          scene->simulatorSun = NO;
          scene->phase = ([prefs floatForKey: @"SCFixedHour"]-6)*M_PI/12;
        }
    }
  return self;
}

- (void) windowWillClose: (NSNotification *)note
{
  [_voice stop];
  DESTROY(_voice);
}

- (void) stop
{
  [_voice stop];
  [_window orderOut: self];
}

- (void) dealloc
{
  [_window setDelegate: nil];
  DESTROY(_voice);
  DESTROY(_window);
  DESTROY(_assets);
  DESTROY(_sim);
  DEALLOC;
}

- (void) refresh
{
  int mode = [_section indexOfSelectedItem];
  double t = [NSDate timeIntervalSinceReferenceDate];
  NSDictionary *source = nil;
  NSString *previous;
  NSEnumerator *keys;
  NSString *key;
  NSString *log;

  if (![_window isVisible])
    return;
  if (t >= _next)
    {
      [_voice position];
      [_map setNeedsDisplay: YES];
      _next = t + .4;
    }
  if (_voice)
    {
      NSString *title = [_voice live] ? @"World tools • Microphone LIVE"
                                      : @"World tools • Microphone off";

      if (![[_window title] isEqual: title])
        [_window setTitle: title];
    }
  else if (![[_window title] isEqual: @"SecondChance • World tools"])
    [_window setTitle: @"SecondChance • World tools"];
  if (_revision == _sim->revision)
    return;
  _revision = _sim->revision;
  log = [_sim->history componentsJoinedByString: @"\n"];

  previous = AUTORELEASE(RETAIN([[_choice selectedItem] representedObject]));
  [_choice removeAllItems];
  if (mode == Friends)
    source = _sim->friends;
  if (mode == Groups)
    source = _sim->groups;
  if (mode == WorldMap)
    source = _sim->regions;
  if (mode == Inventory || mode == Outfit)
    {
      NSMutableDictionary *entries = [NSMutableDictionary dictionary];
      int i;

      for (i = 0; i < 2; i++)
        {
          NSDictionary *table = i ? _sim->items : _sim->folders;

          keys = [table keyEnumerator];
          while ((key = [keys nextObject]))
            {
              NSDictionary *entry = [table objectForKey: key];

              if ([[entry objectForKey: @"parent_id"] isEqual: _sim->folder])
                [entries setObject: [NSString stringWithFormat: @"%@%@",
                  i ? @"" : @"▸ ", [entry objectForKey: @"name"]] forKey: key];
            }
        }
      source = entries;
    }
  keys = [[source keysSortedByValueUsingSelector: @selector(compare:)]
           objectEnumerator];
  while ((key = [keys nextObject]))
    {
      NSString *title = mode == WorldMap ? key : [source objectForKey: key];

      if ([_choice indexOfItemWithTitle: title] >= 0)
        title = [NSString stringWithFormat: @"%@ · %@", title, key];
      [_choice addItemWithTitle: title];
      [[_choice lastItem] setRepresentedObject: key];
      if ([key isEqual: previous])
        [_choice selectItem: [_choice lastItem]];
    }
  [_choice setEnabled: [source count] != 0];
  [_choice setHidden: !source];
  if (mode == Inventory || mode == Outfit)
    {
      NSDictionary *folder = _sim->folder
        ? [_sim->folders objectForKey: _sim->folder] : nil;
      NSString *title = [folder objectForKey: @"name"];
      NSString *lines = [[_choice itemTitles] componentsJoinedByString: @"\n"];
      NSString *notice = _sim->notice;
      NSString *units = [source count] == 1 ? @"entry" : @"entries";


      if (![lines length])
        lines = _sim->folder ? @"No entries received. Try Refresh."
                             : @"The grid did not return an inventory root.";
      log = [NSString stringWithFormat: @"%@   •   %lu %@\n\n%@\n\n%@",
        title ? title : @"Inventory", (unsigned long)[source count],
        units, lines,
        notice ? notice : @""];
    }
  if (mode == Settings)
    {
      SCScene *scene = [_sim scene];

      NSString *notice = _sim->notice;

      log = [NSString stringWithFormat:
        @"Draw distance     %.0f m\nReflections          %@\n"
        @"Time of day        %@\n\n%@",
        scene->drawDistance, scene->reflections ? @"On" : @"Off",
        scene->simulatorSun ? @"Grid time" : @"Fixed",
        notice ? notice : @""];
    }
  [_log setString: log];
  [_log scrollRangeToVisible: NSMakeRange(mode <= Groups ? [log length] : 0,0)];
  if (mode == Build)
    {
      SCScene *scene = [_sim scene];
      NSNumber *number = scene->selected;
      const SCObject *obj = number ? [[scene->objects objectForKey: number]
        bytes] : NULL;

      if (obj)
        [_hint setStringValue: [NSString stringWithFormat:
          @"Object %@ at %.2f %.2f %.2f   •   Size %.2f %.2f %.2f",
          number,obj->position[0],obj->position[1],obj->position[2],
          obj->scale[0],obj->scale[1],obj->scale[2]]];
      else
        [_hint setStringValue: @"Select an object. Use X Y Z to edit."];
    }
}

- (void) operationChanged: (id)sender
{
  NSString *op = [_operation titleOfSelectedItem];

  int mode = [_section indexOfSelectedItem];

  [_operation setHidden: [_operation numberOfItems] == 1];
  if ([op isEqual: @"Choose UUID"])
    [_go setTitle: @"Add recipient"];
  else if (mode <= Groups && ![op isEqual: @"Activate"])
    [_go setTitle: @"Send"];
  else
    [_go setTitle: [_operation isHidden] ? op : @"Apply"];
  if ([op isEqual: @"Move"] || [op isEqual: @"Scale"])
    {
      SCScene *scene = [_sim scene];
      const SCObject *obj = scene->selected
        ? [[scene->objects objectForKey: scene->selected] bytes] : NULL;

      if (obj)
        {
          const float *v = [op isEqual: @"Move"] ? obj->position : obj->scale;

          [_input setStringValue: [NSString stringWithFormat: @"%.3f %.3f %.3f",
            v[0], v[1], v[2]]];
        }
    }
  if ([op hasPrefix: @"Build "])
    {
      SCScene *scene = [_sim scene];
      float *c = scene->center;

      [_input setStringValue: [NSString stringWithFormat: @"%.2f %.2f %.2f",
        c[0]+3*cos(scene->heading), c[1]+3*sin(scene->heading), c[2]]];
    }
}

- (void) change: (id)sender
{
  int mode = [_section indexOfSelectedItem];
  NSArray *actions = [NSArray arrayWithObjects:
    @"Say", @"Send IM|Choose UUID", @"Group chat|Activate|Choose UUID",
    @"Teleport", @"Search|Teleport|Nearby",
    @"Open|Up|Refresh|New folder|Rename|View texture|Attach|Detach",
    @"Open|Up|Refresh|Wear|Attach|Detach|List worn|Save outfit|"
    @"Restore outfit|List outfits",
    @"Touch|Sit|Stand|Move|Scale|Build box|Build cylinder|"
    @"Build sphere|Take copy",
    @"Draw distance|Set hour|Grid time|Reflections on|Reflections off",
    @"Join muted|Unmute|Mute|Leave", nil];
  NSArray *hints = [NSArray arrayWithObjects:
    @"Local chat • Enter a message and press Return.",
    @"Choose a contact above, or use Choose UUID to add a recipient.",
    @"Choose a group or enter its UUID. Group chat starts a session.",
    @"Click a destination or type X Y Z. Yellow marks your position.",
    @"Search by region name. Select a result and enter local X Y Z.",
    @"Select a folder or item. Type a name for New folder or Rename.",
    @"Enter a name to save or restore a local set of wearable slots.",
    @"Select an object. Use X Y Z to edit.",
    @"Draw distance 48–512 m • Set hour 0–24 • Saved on this device.",
    @"Voice uses WebRTC. Join muted, then choose Unmute to speak.", nil];
  BOOL map = mode == LocalMap || mode == WorldMap;

  [_hint setStringValue: [hints objectAtIndex: mode]];
  [_input setStringValue: @""];
  [_operation removeAllItems];
  [_operation addItemsWithTitles: [[actions objectAtIndex: mode]
    componentsSeparatedByString: @"|"]];
  [self operationChanged: self];
  [_map setHidden: !map];
  [_scroll setHidden: map];
  ((SCMapView *)_map)->global = mode == WorldMap;
  if (mode == Inventory || mode == Outfit)
    [_assets folder: _sim->folder];
  if (mode == WorldMap)
    [_sim search: @""];
  if (mode == LocalMap)
    {
      float *c = [_sim scene]->center;

      [_input setStringValue: [NSString stringWithFormat: @"%.0f %.0f %.0f",
        c[0], c[1], c[2]]];
    }
  _revision = _sim->revision - 1;
  [self refresh];
  if (mode == Chat)
    [_window makeFirstResponder: _input];
  else
    [_window makeFirstResponder: nil];
}

- (void) apply: (id)sender
{
  NSString *op = [_operation titleOfSelectedItem];
  NSString *uid = [[_choice selectedItem] representedObject];
  NSString *text = [_input stringValue];
  int mode = [_section indexOfSelectedItem];
  SCScene *scene = [_sim scene];
  NSUserDefaults *prefs = [NSUserDefaults standardUserDefaults];
  float v[] = {128,128,25};
  uint8_t bytes[16];

  if (mode <= Groups)
    {
      if ([op isEqual: @"Choose UUID"])
        {
          if (!SCBytes(text, bytes))
            {
              [_sim record: @"Enter a valid UUID."];
              return;
            }
          [(mode == Friends ? _sim->friends : _sim->groups)
            setObject: text forKey: text];
          _sim->revision++;
          [self refresh];
          [_choice selectItemWithTitle: text];
          [_operation selectItemAtIndex: 0];
          [self operationChanged: self];
        }
      else if (mode != Chat && !uid)
        {
          [_sim record: @"Select a recipient first."];
          return;
        }
      else if ([op isEqual: @"Activate"])
        [_sim activate: uid];
      else
        [_sim chat: text to: uid group: mode == Groups];
      [_input setStringValue: @""];
    }
  else if (mode == WorldMap || mode == LocalMap)
    {
      int x = _sim->mapX, y = _sim->mapY;

      if (![op isEqual: @"Teleport"])
        {
          [_sim search: [op isEqual: @"Nearby"] ? @"" : text];
          [_input setStringValue: @"128 128 25"];
          return;
        }
      if (mode == WorldMap)
        {
          if (!uid || sscanf([[_sim->regions objectForKey: uid] UTF8String],
                             "%d %d", &x, &y) != 2)
            return;
        }
      if (coordinates(text, v) && v[0] >= 0 && v[1] >= 0
          && v[0] < 256 && v[1] < 256)
        [_sim teleportX: x y: y position: v];
      else
        [_hint setStringValue: @"Enter local X Y Z with X and Y in 0–255."];
    }
  else if (mode == Build)
    {
      if (([op hasPrefix: @"Build"] || [op isEqual: @"Scale"]
           || [op isEqual: @"Move"]) && !coordinates(text, v))
        {
          [_sim record: @"Enter three numbers separated by spaces."];
          return;
        }
      if ([op isEqual: @"Scale"] && (v[0] <= 0 || v[1] <= 0 || v[2] <= 0))
        {
          [_sim record: @"All three dimensions must be positive."];
          return;
        }
      [_sim action: op vector: v];
    }
  else if (mode == Inventory || mode == Outfit)
    {
      NSDictionary *entry = uid ? [_sim->items objectForKey: uid] : nil;

      if ([op rangeOfString: @"outfit"].length)
        {
          NSString *key = [@"SCOutfits-" stringByAppendingString:
            SCUUID(scene->agent)];
          NSMutableDictionary *sets = [NSMutableDictionary dictionary];
          NSDictionary *saved = [prefs dictionaryForKey: key];

          if (saved)
            [sets addEntriesFromDictionary: saved];
          if ([op isEqual: @"List outfits"])
            [_sim record: [NSString stringWithFormat: @"Saved outfits %@",
              [[sets allKeys] componentsJoinedByString: @", "]]];
          else if ([op isEqual: @"Restore outfit"] && [sets objectForKey: text])
            [_sim wear: [sets objectForKey: text]];
          else if ([op isEqual: @"Save outfit"] && [text length]
                   && [_sim->wearables count])
            {
              [sets setObject: _sim->wearables forKey: text];
              [prefs setObject: sets forKey: key];
              [_sim record: @"Saved wearable slots on this device."];
            }
          else
            [_sim record: @"Check the outfit name and available wearables."];
        }
      else if ([op isEqual: @"Open"] && uid
               && [_sim->folders objectForKey: uid])
        [_assets folder: uid];
      else if ([op isEqual: @"Up"] && _sim->folder)
        {
          NSString *parent = [[_sim->folders objectForKey: _sim->folder]
            objectForKey: @"parent_id"];

          if (SCBytes(parent, bytes) && memcmp(bytes, (uint8_t[16]){0},16))
            [_assets folder: parent];
        }
      else if ([op isEqual: @"Refresh"])
        [_assets folder: _sim->folder];
      else if ([op isEqual: @"List worn"])
        [_sim record: [_sim->wearables description]];
      else if ([op isEqual: @"View texture"] && entry)
        [self preview: [entry objectForKey: @"asset_id"]];
      else if ([op isEqual: @"Open"] && entry)
        [_sim record: [NSString stringWithFormat: @"%@ • %@\nAsset %@",
          [entry objectForKey: @"name"], [entry objectForKey: @"type"],
          [entry objectForKey: @"asset_id"]]];
      else
        [_sim inventory: op item: entry name: text];
    }
  else if (mode == Settings)
    {
      float value = [text floatValue];

      if ([op isEqual: @"Draw distance"] && value >= 48 && value <= 512)
        {
          scene->drawDistance = value;
          [prefs setFloat: value forKey: @"SCViewDistance"];
        }
      else if ([op isEqual: @"Set hour"] && [text length]
               && value >= 0 && value <= 24)
        {
          scene->phase = (value-6)*M_PI/12;
          scene->simulatorSun = NO;
          [prefs setFloat: value forKey: @"SCFixedHour"];
        }
      else if ([op isEqual: @"Grid time"])
        {
          scene->simulatorSun = YES;
          [prefs removeObjectForKey: @"SCFixedHour"];
        }
      else if ([op hasPrefix: @"Reflections"])
        {
          scene->reflections = [op hasSuffix: @"on"];
          [prefs setBool: !scene->reflections forKey: @"SCHideReflections"];
        }
      else
        {
          [_sim record: @"Enter a value in the indicated range."];
          return;
        }
      [_sim record: [NSString stringWithFormat: @"Saved %@ %@", op, text]];
    }
  else if (mode == Voice)
    {
      if ([op isEqual: @"Join muted"])
        {
          [_voice stop];
          DESTROY(_voice);
          _voice = [[SCVoice alloc] initWithSimulator: _sim];
          [_voice join];
        }
      else if ([op isEqual: @"Leave"])
        {
          [_voice stop];
          DESTROY(_voice);
        }
      else
        [_voice mute: [op isEqual: @"Mute"]];
    }
  [self refresh];
}

- (void) preview: (NSString *)uid
{
  NSData *data = uid ? [[_sim scene]->assets objectForKey: uid] : nil;
  const SCImage *image = [data bytes];
  NSBitmapImageRep *rep;
  NSImage *bitmap;
  NSImageView *view;
  NSWindow *window;
  unsigned y;

  if (![data length])
    {
      [_assets fetch: uid type: @"texture"];
      [_sim record: @"Texture requested. Choose View texture again to open."];
      return;
    }
  if ([data length] < sizeof(SCImage) || !image->width || !image->height
      || image->width > 1024 || image->height > 1024
      || [data length] != sizeof(SCImage) + 4*image->width*image->height)
    return;
  rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
    pixelsWide: image->width pixelsHigh: image->height bitsPerSample: 8
    samplesPerPixel: 4 hasAlpha: YES isPlanar: NO
    colorSpaceName: NSDeviceRGBColorSpace
    bytesPerRow: image->width*4 bitsPerPixel: 32];
  for (y = 0; y < image->height; y++)
    memcpy([rep bitmapData] + y*image->width*4,
           image->pixels + (image->height-y-1)*image->width*4, image->width*4);
  bitmap = [[NSImage alloc] initWithSize:
    NSMakeSize(image->width,image->height)];
  [bitmap addRepresentation: rep];
  RELEASE(rep);
  window = [[NSWindow alloc] initWithContentRect: NSMakeRect(120,120,420,420)
    styleMask: NSTitledWindowMask | NSClosableWindowMask
    backing: NSBackingStoreBuffered defer: NO];
  [window setReleasedWhenClosed: YES];
  view = [[NSImageView alloc] initWithFrame: [[window contentView] bounds]];
  [view setImageScaling: NSScaleProportionally];
  [view setImage: bitmap];
  RELEASE(bitmap);
  [window setContentView: view];
  RELEASE(view);
  [window setTitle: @"Inventory texture"];
  [window makeKeyAndOrderFront: self];
}

- (void) show: (id)sender
{
  if (!_window)
    {
      NSView *view;
      SCMapView *map;

      _window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0,0,500,512)
        styleMask: NSTitledWindowMask | NSClosableWindowMask
        backing: NSBackingStoreBuffered defer: NO];
      [_window setTitle: @"SecondChance • World tools"];
      [_window setReleasedWhenClosed: NO];
      [_window setDelegate: self];
      view = [_window contentView];
      _section = popup(view,NSMakeRect(14,465,174,32),
        @"Nearby chat|Friends & IM|Groups|Minimap|World map|Inventory|Outfits|"
        @"Build & interact|Preferences|Voice");
      [_section setTarget: self];
      [_section setAction: @selector(change:)];
      _choice = popup(view,NSMakeRect(198,465,288,32),nil);
      _scroll = AUTORELEASE([[NSScrollView alloc]
        initWithFrame: NSMakeRect(14,123,472,328)]);
      [_scroll setHasVerticalScroller: YES];
      _log = AUTORELEASE([[NSTextView alloc]
        initWithFrame: NSMakeRect(0,0,448,328)]);
      [_log setEditable: NO];
      [_log setVerticallyResizable: YES];
      [_scroll setDocumentView: _log];
      [view addSubview: _scroll];
      map = [[SCMapView alloc] initWithFrame: NSMakeRect(86,123,328,328)];
      _map = map;
      map->sim = _sim;
      map->choice = _choice;
      [view addSubview: map];
      RELEASE(map);
      _hint = AUTORELEASE([[NSTextField alloc]
        initWithFrame: NSMakeRect(14,78,472,36)]);
      [_hint setBezeled: NO];
      [_hint setBordered: NO];
      [_hint setEditable: NO];
      [_hint setDrawsBackground: NO];
      [[_hint cell] setWraps: YES];
      [view addSubview: _hint];
      _input = AUTORELEASE([[NSTextField alloc]
        initWithFrame: NSMakeRect(14,49,472,27)]);
      map->field = _input;
      [_input setTarget: self];
      [_input setAction: @selector(apply:)];
      [view addSubview: _input];
      _operation = popup(view,NSMakeRect(14,10,290,31),nil);
      [_operation setTarget: self];
      [_operation setAction: @selector(operationChanged:)];
      _go = AUTORELEASE([[NSButton alloc]
        initWithFrame: NSMakeRect(314,10,172,31)]);
      [_go setTarget: self];
      [_go setAction: @selector(apply:)];
      [view addSubview: _go];
      [_window center];
    }
  [_window makeKeyAndOrderFront: self];
  if (![_operation numberOfItems])
    [self change: self];
  else
    [self refresh];
}

@end

