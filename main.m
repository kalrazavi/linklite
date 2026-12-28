// LinkLite: a small menu bar card for the Insta360 Link 2 Pro.
#import <Cocoa/Cocoa.h>
#import <ServiceManagement/ServiceManagement.h>
#import <CoreMediaIO/CMIOHardware.h>
#include "camera.h"

// Softness 0-100. 0 = the camera's own defaults, 50 = the main look (my Link Controller preset, read
// from the camera on 28 Dec 2026), 100 = a milder "more": only sharpness and contrast keep moving.
static const char *NAMES[4] = { "brightness", "contrast", "saturation", "sharpness" };
static const int OFF[4] = { 50, 50, 50, 50 }, P02[4] = { 52, 43, 49, 25 }, MORE[4] = { 52, 39, 49, 10 };
enum { LIGHT_MAX = 20 };             // the Light slider shifts brightness by up to this much
static void look_values(int on, int strength, int light, int out[4]) {
  int s = !on || strength < 0 ? 0 : strength > 100 ? 100 : strength;
  const int *a = s <= 50 ? OFF : P02, *b = s <= 50 ? P02 : MORE;
  int t = s <= 50 ? s : s - 50;
  for (int i = 0; i < 4; i++) out[i] = (a[i] * (50 - t) + b[i] * t + 25) / 50;
  if (on) out[0] += light < -LIGHT_MAX ? -LIGHT_MAX : light > LIGHT_MAX ? LIGHT_MAX : light;
}
static const int RES[3][2] = { {3840,2160}, {1920,1080}, {1280,720} };
static const int HZ[5] = { 60, 50, 30, 25, 24 };
enum { STEP = 7200, PAN_MAX = 522000, TILT_MIN = -324000, TILT_MAX = 360000 };   // 3600 = 1 degree

static int cam_ready(void) { return dev != NULL || open_camera(); }
static void cam_drop(void) { if (dev) { (*dev)->Release(dev); dev = NULL; } }
// One retry with a fresh handle covers unplugging and sleep.
static int cam_req(int code, char unit, uint8_t sel, void *b, int len) {
  for (int i = 0; i < 2; i++) {
    if (!cam_ready()) return 0;
    if (req(code, unit == 'P' ? U.pu : U.ct, sel, b, len)) return 1;
    cam_drop();
  }
  return 0;
}
static int get_named(const char *n, long *out) {
  const Ctl *c = find_ctl(n); uint8_t b[4] = {0};
  if (!c || !cam_req(GET_CUR, c->unit, c->sel, b, c->len)) return 0;
  *out = le_get(b, c->len, c->sgn); return 1;
}
static int set_named(const char *n, long v) {
  const Ctl *c = find_ctl(n); uint8_t b[4] = {0};
  if (!c) return 0;
  le_put(b, c->len, v); return cam_req(SET_CUR, c->unit, c->sel, b, c->len);
}
static int read_look(int v[4]) {
  for (int i = 0; i < 4; i++) { long x; if (!get_named(NAMES[i], &x)) return 0; v[i] = (int)x; }
  return 1;
}
// What was last written, so a drag only sends the values that changed. Used on the USB queue only.
static int sent[4] = { -1, -1, -1, -1 };
static int write_look(const int v[4]) {
  int ok = 1;
  for (int i = 0; i < 4; i++) if (sent[i] != v[i]) { if (set_named(NAMES[i], v[i])) sent[i] = v[i]; else { sent[i] = -1; ok = 0; } }
  return ok;
}
static long clampl(long v, long lo, long hi) { return v < lo ? lo : v > hi ? hi : v; }

// Top-down layout, and a soft rounded backdrop for the pad and the zoom pill.
@interface Flip : NSView
@end
@implementation Flip
- (BOOL)isFlipped { return YES; }
@end
@interface Blob : Flip
@end
@implementation Blob
- (void)drawRect:(NSRect)r {
  double k = MIN(self.bounds.size.width, self.bounds.size.height) / 2;
  [NSColor.quaternaryLabelColor setFill];
  [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:k yRadius:k] fill];
}
@end

// ---- "is the camera in use" from macOS: the camera flips up when this turns on
static CMIOObjectPropertyAddress addr(UInt32 sel) { CMIOObjectPropertyAddress a = { sel, kCMIOObjectPropertyScopeGlobal, 0 }; return a; }
static UInt32 all_cameras(CMIOObjectID ids[64]) {
  UInt32 size = 0, used = 0; CMIOObjectPropertyAddress a = addr(kCMIOHardwarePropertyDevices);
  if (CMIOObjectGetPropertyDataSize(kCMIOObjectSystemObject, &a, 0, NULL, &size) || size > 64 * sizeof *ids) return 0;
  return CMIOObjectGetPropertyData(kCMIOObjectSystemObject, &a, 0, NULL, size, &used, ids) ? 0 : used / sizeof *ids;
}
static BOOL is_link(CMIOObjectID cam) {           // the real Insta360 camera, never its virtual one
  CFStringRef name = NULL; UInt32 n = 0; CMIOObjectPropertyAddress m = addr(kCMIODevicePropertyModelUID);
  if (CMIOObjectGetPropertyData(cam, &m, 0, NULL, sizeof name, &n, &name) || !name) return NO;
  BOOL ours = [(__bridge NSString *)name rangeOfString:@"VendorID_11802"].location != NSNotFound;
  CFRelease(name);
  return ours;
}
static BOOL in_use(CMIOObjectID cam) {
  CMIOObjectPropertyAddress a = addr(kCMIODevicePropertyDeviceIsRunningSomewhere);
  UInt32 on = 0, used = 0;
  return cam && !CMIOObjectGetPropertyData(cam, &a, 0, NULL, sizeof on, &used, &on) && on;
}

static BOOL any_in_use(void) {
  CMIOObjectID ids[64]; UInt32 n = all_cameras(ids);
  for (UInt32 i = 0; i < n; i++) if (in_use(ids[i])) return YES;
  return NO;
}

// The software version of unplugging the camera and plugging it back in
static int replug(void) {
  if (!cam_ready()) return 0;
  IOUSBDeviceInterface187 **d = NULL;
  (*dev)->QueryInterface(dev, CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID187), (LPVOID *)&d);
  if (!d) return 0;
  IOReturn k = (*d)->USBDeviceOpen(d);
  if (k != kIOReturnSuccess) k = (*d)->USBDeviceOpenSeize(d);
  int ok = k == kIOReturnSuccess && (*d)->USBDeviceReEnumerate(d, 0) == kIOReturnSuccess;
  if (k == kIOReturnSuccess) (*d)->USBDeviceClose(d);
  (*d)->Release(d); cam_drop();
  return ok;
}

enum { W = 264, M = 16, CW = W - 2 * M, H = 462, H_NOTE = 498, FOOT = 34 };

@interface App : NSObject <NSApplicationDelegate, NSPopoverDelegate>
- (void)reapply:(int)tries;
- (void)buildCard;
- (void)showZoom;
@end
static void usb_arrived(void *app, io_iterator_t it) {
  io_object_t o; int ours = 0;       // other USB devices are ignored
  while ((o = IOIteratorNext(it))) {
    CFTypeRef vid = IORegistryEntryCreateCFProperty(o, CFSTR("idVendor"), kCFAllocatorDefault, 0);
    if (vid) { if ([(__bridge NSNumber *)vid intValue] == VID_INSTA360) ours = 1; CFRelease(vid); }
    IOObjectRelease(o);
  }
  if (ours) [(__bridge App *)app reapply:5];
}

@implementation App {
  NSStatusItem *item; NSPopover *pop; NSMenu *menu;
  NSSegmentedControl *res, *hz; NSSwitch *look; NSSlider *strength, *light; NSTextField *zoomText, *status;
  dispatch_queue_t usb, fmt;
  long pan, tilt, zoom; BOOL havePos, moveQueued, moveDue, zoomDue, lookQueued; int fmtTurn, applyTurn, camTurn;
  CMIOObjectID cam; BOOL camOn; NSDate *offSince; id outside; NSView *foot; NSButton *again; NSMutableSet *watched;
}

// ---- the card
- (NSTextField *)label:(NSString *)s x:(double)x y:(double)y w:(double)w in:(NSView *)v {
  NSTextField *t = [NSTextField labelWithString:s];
  t.frame = NSMakeRect(x, y, w, 16); t.font = [NSFont systemFontOfSize:11]; t.textColor = NSColor.secondaryLabelColor;
  [v addSubview:t]; return t;
}
- (void)line:(double)y in:(NSView *)v {
  NSBox *b = [[NSBox alloc] initWithFrame:NSMakeRect(M, y, CW, 1)]; b.boxType = NSBoxSeparator; [v addSubview:b];
}
- (void)button:(NSString *)sym tip:(NSString *)tip tag:(long)tag x:(double)x y:(double)y hold:(BOOL)hold in:(NSView *)v {
  NSButton *b = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:sym accessibilityDescription:tip] target:self action:@selector(remote:)];
  b.bordered = NO; b.frame = NSMakeRect(x, y, 34, 34); b.tag = tag; b.toolTip = tip;
  if (hold) { b.continuous = YES; [b setPeriodicDelay:0.3 interval:0.08]; [b sendActionOn:NSEventMaskLeftMouseDown | NSEventMaskPeriodic]; }
  [v addSubview:b];
}
- (NSSegmentedControl *)seg:(NSArray *)names act:(SEL)a y:(double)y in:(NSView *)v {
  NSSegmentedControl *s = [NSSegmentedControl segmentedControlWithLabels:names trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:a];
  s.frame = NSMakeRect(M, y, CW, 24); s.segmentDistribution = NSSegmentDistributionFillEqually;
  [v addSubview:s]; return s;
}
// A named slider with a caption at each end and a dot marking the middle
- (NSSlider *)slider:(NSString *)name min:(double)lo max:(double)hi value:(double)now left:(NSString *)l right:(NSString *)r y:(double)y in:(NSView *)v {
  [self label:name x:M y:y w:120 in:v].textColor = NSColor.labelColor;
  NSSlider *s = [NSSlider sliderWithValue:now minValue:lo maxValue:hi target:self action:@selector(slid:)];
  s.frame = NSMakeRect(M, y + 17, CW, 20); s.continuous = YES; s.accessibilityLabel = name; [v addSubview:s];
  [v addSubview:[[Blob alloc] initWithFrame:NSMakeRect(W / 2 - 2.5, y + 42, 5, 5)]];
  [self label:l x:M y:y + 38 w:80 in:v];
  [self label:r x:M + CW - 80 y:y + 38 w:80 in:v].alignment = NSTextAlignmentRight;
  return s;
}
- (NSTextField *)title:(NSString *)s y:(double)y in:(NSView *)v {
  NSTextField *t = [self label:s x:M y:y w:140 in:v];
  t.font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium]; t.textColor = NSColor.labelColor; return t;
}
- (void)buildCard {                  // only on the first click, so an unopened app stays smaller
  NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
  NSView *v = [[Flip alloc] initWithFrame:NSMakeRect(0, 0, W, H)];
  [self label:@"Resolution" x:M y:14 w:120 in:v];
  res = [self seg:@[@"4K", @"1080p", @"720p"] act:@selector(format:) y:33 in:v];
  [self label:@"Hertz" x:M y:68 w:120 in:v];
  hz = [self seg:@[@"60", @"50", @"30", @"25", @"24"] act:@selector(format:) y:87 in:v];
  [self line:124 in:v];

  NSView *pad = [[Blob alloc] initWithFrame:NSMakeRect(46, 138, 104, 104)]; [v addSubview:pad];
  NSView *dot = [[Blob alloc] initWithFrame:NSMakeRect(35, 35, 34, 34)]; [pad addSubview:dot];
  [self button:@"chevron.up" tip:@"Up" tag:1 x:35 y:1 hold:YES in:pad];
  [self button:@"chevron.left" tip:@"Left" tag:2 x:1 y:35 hold:YES in:pad];
  [self button:@"scope" tip:@"Center" tag:3 x:35 y:35 hold:NO in:pad];
  [self button:@"chevron.right" tip:@"Right" tag:4 x:69 y:35 hold:YES in:pad];
  [self button:@"chevron.down" tip:@"Down" tag:5 x:35 y:69 hold:YES in:pad];
  NSView *pill = [[Blob alloc] initWithFrame:NSMakeRect(174, 138, 44, 104)]; [v addSubview:pill];
  [self button:@"plus" tip:@"Zoom in" tag:6 x:5 y:2 hold:YES in:pill];
  zoomText = [self label:@"" x:0 y:44 w:44 in:pill]; zoomText.alignment = NSTextAlignmentCenter;
  zoomText.font = [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightMedium]; zoomText.textColor = NSColor.labelColor;
  [self button:@"minus" tip:@"Zoom out" tag:7 x:5 y:68 hold:YES in:pill];
  [self line:256 in:v];

  [self title:@"Compensation" y:270 in:v];
  NSButton *back = [NSButton buttonWithTitle:@"Reset" target:self action:@selector(reset:)];
  back.bordered = NO; back.font = [NSFont systemFontOfSize:11 weight:NSFontWeightMedium]; back.contentTintColor = NSColor.controlAccentColor;
  back.toolTip = @"Back to 1080p at 60 Hz, Compensation off, sliders in the middle"; back.frame = NSMakeRect(150, 269, 48, 18); [v addSubview:back];
  look = [[NSSwitch alloc] initWithFrame:NSMakeRect(0, 0, 38, 22)];
  look.controlSize = NSControlSizeSmall; [look sizeToFit];
  look.frame = NSMakeRect(M + CW - look.frame.size.width, 269, look.frame.size.width, look.frame.size.height);
  look.target = self; look.action = @selector(lookChanged:); look.accessibilityLabel = @"Compensation"; [v addSubview:look];
  look.state = [d boolForKey:@"look"] ? NSControlStateValueOn : NSControlStateValueOff;
  strength = [self slider:@"Softness" min:0 max:100 value:[d integerForKey:@"strength"] left:@"Crisper" right:@"Softer" y:298 in:v];
  light = [self slider:@"Light" min:-LIGHT_MAX max:LIGHT_MAX value:[d integerForKey:@"light"] left:@"Darker" right:@"Brighter" y:362 in:v];

  status = [self label:@"" x:M y:428 w:CW in:v];
  status.frame = NSMakeRect(M, 428, CW, 30); status.maximumNumberOfLines = 2; status.lineBreakMode = NSLineBreakByWordWrapping;

  // Footer: a hairline, Restart camera on the left and Quit on the right, both quiet
  foot = [[Flip alloc] initWithFrame:NSMakeRect(0, H - FOOT, W, FOOT)]; [v addSubview:foot];
  [self line:0 in:foot];
  again = [NSButton buttonWithTitle:@"Restart camera" target:self action:@selector(restartCamera:)];
  again.bordered = NO; again.font = [NSFont systemFontOfSize:11]; again.contentTintColor = NSColor.controlAccentColor;
  again.toolTip = @"For an empty picture, or when the call picked another camera"; [again sizeToFit];
  again.frame = NSMakeRect(M, 9, again.frame.size.width, 18); [foot addSubview:again];
  NSButton *quit = [NSButton buttonWithTitle:@"Quit" target:NSApp action:@selector(terminate:)];
  quit.bordered = NO; quit.font = [NSFont systemFontOfSize:11]; quit.contentTintColor = NSColor.secondaryLabelColor;
  quit.toolTip = @"Quit LinkLite"; [quit sizeToFit];
  quit.frame = NSMakeRect(M + CW - quit.frame.size.width, 9, quit.frame.size.width, 18); [foot addSubview:quit];

  NSViewController *vc = [NSViewController new]; vc.view = v;
  pop = [NSPopover new]; pop.contentViewController = vc; pop.contentSize = v.frame.size;
  pop.behavior = NSPopoverBehaviorTransient; pop.delegate = self;
}
- (void)note:(NSString *)s {         // the card grows only when there is something to say, above the footer
  status.stringValue = s;
  double h = s.length ? H_NOTE : H;
  foot.frame = NSMakeRect(0, h - FOOT, W, FOOT);
  pop.contentSize = NSMakeSize(W, h);
}
- (void)popoverDidClose:(NSNotification *)n {
  if (outside) { [NSEvent removeMonitor:outside]; outside = nil; }
  dispatch_async(usb, ^{ cam_drop(); });
  [self updateIcon];
}
// The icon is there only while the camera is on. It also stays until the camera has been found,
// so a missing camera can never leave LinkLite running with no way to reach it.
- (void)updateIcon {
  BOOL wanted = [NSUserDefaults.standardUserDefaults boolForKey:@"withCamera"];
  item.visible = !wanted || !cam || camOn || pop.shown;
}
// Opening LinkLite again from Applications always brings the icon and card back.
- (BOOL)applicationShouldHandleReopen:(NSApplication *)a hasVisibleWindows:(BOOL)f { [self popUp:YES]; return NO; }
- (void)popUp:(BOOL)byClick {
  item.visible = YES;                // give the menu bar a moment to place the icon first
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC / 10), dispatch_get_main_queue(), ^{ if (!self->pop.shown) [self openCard:byClick]; });
}
- (void)openCard:(BOOL)byClick {
  if (!pop) [self buildCard];
  [self refresh];
  [pop showRelativeToRect:item.button.bounds ofView:item.button preferredEdge:NSRectEdgeMinY];
  if (byClick) { [NSApp activateIgnoringOtherApps:YES]; return; }
  // Opened by the camera: leave the keyboard with the call app, and close on the first click elsewhere.
  NSPopover *p = pop;
  if (!outside) outside = [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown handler:^(NSEvent *e) { [p performClose:nil]; }];
}

// ---- open with the camera, close with the camera. macOS calls us; nothing here polls.
// Every camera is watched, so a call that picked the wrong one brings the card up too.
- (void)watchCamera {
  dispatch_async(fmt, ^{
    CMIOObjectID ids[64], link = 0; UInt32 n = all_cameras(ids); BOOL on = NO;
    NSMutableArray *list = [NSMutableArray array];
    for (UInt32 i = 0; i < n; i++) {
      [list addObject:@(ids[i])];
      if (is_link(ids[i])) link = ids[i];
      if (in_use(ids[i])) on = YES;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
      if (!link) return;
      if (!self->watched) { self->watched = [NSMutableSet set]; self->camOn = on; self->offSince = NSDate.distantPast; }
      self->cam = link;
      CMIOObjectPropertyAddress a = addr(kCMIODevicePropertyDeviceIsRunningSomewhere);
      for (NSNumber *c in list) if (![self->watched containsObject:c]) {
        [self->watched addObject:c];
        CMIOObjectAddPropertyListenerBlock(c.unsignedIntValue, &a, dispatch_get_main_queue(), ^(UInt32 k, const CMIOObjectPropertyAddress *x) { [self cameraChanged]; });
      }
      [self updateIcon];
    });
  });
}
// One button for both troubles. Link in use but empty: switch its format away and back, which restarts
// the stream. Call on another camera: reconnect the Link, so the call app notices it and can pick it up.
- (void)restartCamera:(id)s {
  again.enabled = NO;
  if (in_use(cam) || !any_in_use()) {
    int i = (int)res.selectedSegment, j = (int)hz.selectedSegment;
    if (i < 0) i = 1;
    if (j < 0) j = i == 0 ? 2 : 0;
    if (i == 0 && j < 2) j = 2;
    [self note:@"Restarting the camera..."]; res.enabled = hz.enabled = NO;
    [self runFormat:@[@"--kick", @(RES[i][0]).stringValue, @(RES[i][1]).stringValue, @(HZ[j]).stringValue]];
    return;
  }
  [self note:@"Reconnecting your Link 2 Pro..."];
  dispatch_async(usb, ^{
    int ok = replug();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 6 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
      self->again.enabled = YES;
      if (!ok) [self note:@"Could not reconnect it. Unplug the camera and plug it back in."];
      else if (self->pop.shown) [self refresh];
    });
  });
}
- (void)cameraChanged {
  int turn = ++camTurn;              // wait for it to settle: a format switch can blink the camera
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
    if (turn != self->camTurn) return;
    BOOL on = any_in_use(), wanted = [NSUserDefaults.standardUserDefaults boolForKey:@"withCamera"];
    if (on == self->camOn) return;
    self->camOn = on; [self updateIcon];
    if (!on) {
      self->offSince = [NSDate date];
      if (wanted && self->pop.shown) [self->pop performClose:nil];
    } else if (wanted && !self->pop.shown && self->offSince.timeIntervalSinceNow < -10) [self popUp:NO];
  });                                // under 10 s off (joining a call from its lobby) does not reopen it
}
- (void)withCamera:(id)s {
  NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
  [d setBool:![d boolForKey:@"withCamera"] forKey:@"withCamera"];
  [self updateIcon];
}

// ---- start, wake, plug in
- (void)applicationDidFinishLaunching:(NSNotification *)n {
  usb = dispatch_queue_create("linklite.usb", DISPATCH_QUEUE_SERIAL);
  fmt = dispatch_queue_create("linklite.format", DISPATCH_QUEUE_SERIAL);
  [NSUserDefaults.standardUserDefaults registerDefaults:@{ @"look": @NO, @"strength": @50, @"light": @0, @"withCamera": @YES }];

  // Once, when moving to this version: Compensation now starts off.
  if (![NSUserDefaults.standardUserDefaults boolForKey:@"offByDefault"]) {
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"offByDefault"];
    [self saveDefaults]; [self sendLook];
  }

  menu = [NSMenu new];
  [menu addItemWithTitle:@"Open at login" action:@selector(login:) keyEquivalent:@""].target = self;
  [menu addItemWithTitle:@"Show only when camera is on" action:@selector(withCamera:) keyEquivalent:@""].target = self;
  [menu addItemWithTitle:@"Quit LinkLite" action:@selector(terminate:) keyEquivalent:@""].target = NSApp;
  item = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
  NSImage *im = [NSImage imageWithSystemSymbolName:@"web.camera" accessibilityDescription:@"LinkLite"];
  if (!im) im = [NSImage imageWithSystemSymbolName:@"video" accessibilityDescription:@"LinkLite"];
  item.visible = YES; item.button.image = im; item.button.toolTip = @"LinkLite";
  item.button.target = self; item.button.action = @selector(clicked:);
  [item.button sendActionOn:NSEventMaskLeftMouseUp | NSEventMaskRightMouseUp];

  // macOS tells us when a USB device arrives or the Mac wakes. Nothing here polls.
  [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(woke:) name:NSWorkspaceDidWakeNotification object:nil];
  IONotificationPortRef port = IONotificationPortCreate(0);
  IONotificationPortSetDispatchQueue(port, dispatch_get_main_queue());
  io_iterator_t it = 0;
  if (IOServiceAddMatchingNotification(port, kIOFirstMatchNotification, IOServiceMatching(kIOUSBDeviceClassName), usb_arrived, (__bridge void *)self, &it) == KERN_SUCCESS)
    usb_arrived((__bridge void *)self, it);          // also covers a camera already plugged in at launch
  else [self reapply:5];
}
- (void)woke:(NSNotification *)n { [self reapply:5]; }

- (void)target:(int *)v {
  NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
  look_values([d boolForKey:@"look"], (int)[d integerForKey:@"strength"], (int)[d integerForKey:@"light"], v);
}
// Puts the look back only when the camera has forgotten it (it is at its own defaults),
// so values set on purpose by another app are left alone.
- (void)reapply:(int)tries {
  int turn = ++applyTurn;            // a newer request replaces an older chain of retries
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), usb, ^{
    __block int a, b, c, e;
    dispatch_sync(dispatch_get_main_queue(), ^{ int v[4]; [self target:v]; a = v[0]; b = v[1]; c = v[2]; e = v[3]; });
    int want[4] = { a, b, c, e }, now[4];
    if (!read_look(now)) {
      if (tries > 1) dispatch_async(dispatch_get_main_queue(), ^{ if (turn == self->applyTurn) [self reapply:tries - 1]; });
      return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{ [self watchCamera]; });
    memcpy(sent, now, sizeof sent);
    if (!memcmp(now, OFF, sizeof now)) write_look(want);
    // Once only: version 1.4 could leave the camera's white balance locked. Hand it back.
    if (![NSUserDefaults.standardUserDefaults boolForKey:@"colourRepaired"] && set_named("wbauto", 1))
      [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"colourRepaired"];
    dispatch_async(dispatch_get_main_queue(), ^{ if (!self->pop.shown) dispatch_async(self->usb, ^{ cam_drop(); }); });
  });
}

- (void)clicked:(id)s {
  NSEvent *e = NSApp.currentEvent;
  if (e.type == NSEventTypeRightMouseUp || (e.modifierFlags & NSEventModifierFlagControl)) {
    if (pop.shown) [pop performClose:nil];
    if (@available(macOS 13.0, *))
      [menu itemAtIndex:0].state = SMAppService.mainAppService.status == SMAppServiceStatusEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    [menu itemAtIndex:1].state = [NSUserDefaults.standardUserDefaults boolForKey:@"withCamera"] ? NSControlStateValueOn : NSControlStateValueOff;
    item.menu = menu; [item.button performClick:nil]; item.menu = nil;
    return;
  }
  if (pop.shown) { [pop performClose:nil]; return; }
  [self openCard:YES];
}
- (void)login:(id)s {
  if (@available(macOS 13.0, *)) {
    SMAppService *m = SMAppService.mainAppService; NSError *e = nil;
    BOOL ok = m.status == SMAppServiceStatusEnabled ? [m unregisterAndReturnError:&e] : [m registerAndReturnError:&e];
    if (!ok) { NSAlert *a = [NSAlert new]; a.messageText = @"Could not change Open at login"; a.informativeText = e.localizedDescription ?: @""; [a runModal]; }
  }
}

- (void)refresh {
  [self note:@""];
  int v[4]; [self target:v]; int a = v[0], c = v[1], d = v[2], e = v[3];
  dispatch_async(usb, ^{
    uint8_t b[8]; long z = 0; int now[4] = {0}, want[4] = { a, c, d, e };
    BOOL ok = cam_req(GET_CUR, 'C', 0x0D, b, 8) && get_named("zoom", &z) && read_look(now);
    long p = ok ? le_get(b, 4, 1) : 0, t = ok ? le_get(b + 4, 4, 1) : 0;
    if (ok) memcpy(sent, now, sizeof sent);
    BOOL same = ok && (!memcmp(now, want, sizeof now) || (!memcmp(now, OFF, sizeof now) && write_look(want)));
    dispatch_async(dispatch_get_main_queue(), ^{
      self->havePos = ok;
      if (!ok) { [self note:@"Camera not found. Check that it is plugged in."]; self->zoomText.stringValue = @""; return; }
      self->pan = p; self->tilt = t; self->zoom = z; [self showZoom];
      if (any_in_use() && !in_use(self->cam)) [self note:@"This call is using another camera, not your Link 2 Pro."];
      else if (!same) [self note:@"Another app changed the picture. Move a slider to use yours again."];
    });
  });
  [self runFormat:@[@"--now"]];
}
- (void)showZoom { zoomText.stringValue = [NSString stringWithFormat:@"%.1fx", zoom / 100.0]; }
- (void)failed { [self note:@"The camera did not answer. Try again."]; }

// Every change saves the wanted state first and then sends it, at most about 10 times a second.
// The newest state always wins, so a late slider step can never undo "off".
- (void)sendLook {
  if (status.stringValue.length) [self note:@""];
  if (lookQueued) return;
  lookQueued = YES;
  dispatch_async(usb, ^{
    __block int a, b, c, e;
    dispatch_sync(dispatch_get_main_queue(), ^{ int v[4]; [self target:v]; a = v[0]; b = v[1]; c = v[2]; e = v[3]; self->lookQueued = NO; });
    int v[4] = { a, b, c, e };
    if (!write_look(v)) dispatch_async(dispatch_get_main_queue(), ^{ [self failed]; });
    usleep(80000);
  });
}
- (void)lookChanged:(id)s {
  [NSUserDefaults.standardUserDefaults setBool:look.state == NSControlStateValueOn forKey:@"look"];
  [self sendLook];
}
// Near the middle the knob snaps onto it, with a light trackpad tap the moment it lands.
- (void)snap:(NSSlider *)s to:(double)mid within:(double)near {
  static BOOL there;
  BOOL now = fabs(s.doubleValue - mid) <= near;
  if (now) s.doubleValue = mid;
  if (now && !there) [NSHapticFeedbackManager.defaultPerformer performFeedbackPattern:NSHapticFeedbackPatternAlignment performanceTime:NSHapticFeedbackPerformanceTimeNow];
  there = now;
}
- (void)slid:(id)s {                 // touching a slider also switches Compensation on
  if (s == strength) [self snap:strength to:50 within:4];
  if (s == light) [self snap:light to:0 within:1.6];
  NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
  look.state = NSControlStateValueOn; [d setBool:YES forKey:@"look"];
  [d setInteger:lround(strength.doubleValue) forKey:@"strength"];
  [d setInteger:lround(light.doubleValue) forKey:@"light"];
  [self sendLook];
}
// Everything back to the defaults: 1080p at 60 Hz, Compensation off, both sliders in the middle
- (void)reset:(id)s {
  strength.doubleValue = 50; light.doubleValue = 0; look.state = NSControlStateValueOff;
  [self saveDefaults]; [self sendLook];
  if (res.selectedSegment == 1 && hz.selectedSegment == 0) return;   // already there, so no blink
  res.selectedSegment = 1; [self limitHertz]; hz.selectedSegment = 0;
  [self format:s];
}
- (void)saveDefaults {
  NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
  [d setBool:NO forKey:@"look"]; [d setInteger:50 forKey:@"strength"]; [d setInteger:0 forKey:@"light"];
}

- (void)remote:(NSButton *)b {
  if (!havePos) return;
  switch (b.tag) {
    case 1: tilt = clampl(tilt + STEP, TILT_MIN, TILT_MAX); break;
    case 5: tilt = clampl(tilt - STEP, TILT_MIN, TILT_MAX); break;
    case 2: pan = clampl(pan - STEP, -PAN_MAX, PAN_MAX); break;
    case 4: pan = clampl(pan + STEP, -PAN_MAX, PAN_MAX); break;
    case 3: pan = tilt = 0; break;
    case 6: zoom = clampl(zoom + 10, 100, 400); break;
    case 7: zoom = clampl(zoom - 10, 100, 400); break;
  }
  [self showZoom];
  if (b.tag >= 6) zoomDue = YES; else moveDue = YES;
  if (moveQueued) return;            // a send is waiting and will pick up the newest position
  moveQueued = YES;
  dispatch_async(usb, ^{
    __block long p, t, z; __block BOOL m, zo;
    dispatch_sync(dispatch_get_main_queue(), ^{
      p = self->pan; t = self->tilt; z = self->zoom; m = self->moveDue; zo = self->zoomDue;
      self->moveQueued = self->moveDue = self->zoomDue = NO;
    });
    uint8_t d[8]; le_put(d, 4, p); le_put(d + 4, 4, t);
    int ok = 1;
    if (m) ok &= cam_req(SET_CUR, 'C', 0x0D, d, 8);
    if (zo) ok &= set_named("zoom", z);
    if (!ok) dispatch_async(dispatch_get_main_queue(), ^{ [self failed]; });
  });
}

- (void)limitHertz {                 // 4K stops at 30
  BOOL k4 = res.selectedSegment == 0;
  [hz setEnabled:!k4 forSegment:0]; [hz setEnabled:!k4 forSegment:1];
  if (k4 && hz.selectedSegment < 2) hz.selectedSegment = 2;
}
- (void)format:(id)s {
  if (res.selectedSegment < 0) return;
  if (hz.selectedSegment < 0) hz.selectedSegment = res.selectedSegment == 0 ? 2 : 0;
  [self limitHertz];
  const int *r = RES[res.selectedSegment];
  NSArray *args = @[@"--set", @(r[0]).stringValue, @(r[1]).stringValue, @(HZ[hz.selectedSegment]).stringValue];
  [self note:@"Switching..."]; res.enabled = hz.enabled = NO;
  if ([AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo] == AVAuthorizationStatusNotDetermined)
    [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo completionHandler:^(BOOL ok) {
      dispatch_async(dispatch_get_main_queue(), ^{ [self runFormat:args]; });
    }];
  else [self runFormat:args];
}
// Runs this same program as a short helper, exactly as the passed test did, then shows what the camera really uses.
- (NSString *)helper:(NSArray *)args {
  NSTask *t = [NSTask new]; NSPipe *p = [NSPipe pipe];
  t.executableURL = NSBundle.mainBundle.executableURL; t.arguments = args; t.standardOutput = p;
  if (![t launchAndReturnError:NULL]) return @"";
  NSData *d = [p.fileHandleForReading readDataToEndOfFile]; [t waitUntilExit];
  return [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: @"";
}
- (void)runFormat:(NSArray *)args {
  int turn = ++fmtTurn; BOOL setting = args.count > 1;
  dispatch_async(fmt, ^{
    NSString *out = [self helper:args];
    if (setting) out = [[self helper:@[@"--now"]] stringByAppendingFormat:@"\n%@", out];
    dispatch_async(dispatch_get_main_queue(), ^{ if (turn == self->fmtTurn) [self showFormat:out wanted:setting ? args : nil]; });
  });
}
- (void)showFormat:(NSString *)out wanted:(NSArray *)want {
  int w = 0, h = 0, f = 0; res.enabled = hz.enabled = again.enabled = YES;
  if (sscanf(out.UTF8String, "%dx%d@%d", &w, &h, &f) != 3) {
    long a = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
    [self note:a == AVAuthorizationStatusDenied ? @"Allow LinkLite in System Settings, Privacy & Security, Camera." : @"Could not read the resolution."]; return;
  }
  res.selectedSegment = -1; hz.selectedSegment = -1;
  for (int i = 0; i < 3; i++) if (RES[i][0] == w && RES[i][1] == h) res.selectedSegment = i;
  for (int i = 0; i < 5; i++) if (HZ[i] == f) hz.selectedSegment = i;
  [self limitHertz];
  if (want) {
    BOOL ok = [want[1] intValue] == w && [want[2] intValue] == h && [want[3] intValue] == f;
    [self note:ok ? @"" : [NSString stringWithFormat:@"The camera stayed at %dx%d, %d Hz.", w, h, f]];
  } else if (res.selectedSegment < 0) [self note:[NSString stringWithFormat:@"Now at %dx%d, %d Hz.", w, h, f]];
}
@end

// Draws the card into a picture file, for the README: no camera, no desktop in the shot
@interface Stage : NSWindow
@end
@implementation Stage
- (BOOL)isKeyWindow { return YES; }
- (BOOL)isMainWindow { return YES; }
@end
@implementation App (Picture)
- (int)picture:(NSString *)path dark:(BOOL)dark {
  [self buildCard];
  res.selectedSegment = 1; hz.selectedSegment = 0; zoom = 140; [self showZoom];
  look.state = NSControlStateValueOn; strength.doubleValue = 50; light.doubleValue = 0;
  NSView *card = pop.contentViewController.view;
  pop.contentViewController = nil;
  NSRect r = NSMakeRect(0, 0, W, H);
  Stage *w = [[Stage alloc] initWithContentRect:r styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
  w.releasedWhenClosed = NO; w.opaque = NO; w.backgroundColor = NSColor.clearColor;
  w.appearance = [NSAppearance appearanceNamed:dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
  NSBox *back = [[NSBox alloc] initWithFrame:r];
  back.boxType = NSBoxCustom; back.borderWidth = 0; back.cornerRadius = 12; back.contentViewMargins = NSMakeSize(0, 0);
  back.fillColor = dark ? [NSColor colorWithWhite:0.17 alpha:1] : [NSColor colorWithWhite:0.96 alpha:1];
  back.contentView = card; w.contentView = back;
  [w setFrameOrigin:NSMakePoint(-4000, -4000)]; [w orderFrontRegardless];
  [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.6]];
  NSBitmapImageRep *b = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:W * 3 pixelsHigh:H * 3 bitsPerSample:8
    samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
  b.size = r.size;
  [back cacheDisplayInRect:r toBitmapImageRep:b];
  return [[b representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path atomically:YES] ? 0 : 1;
}
@end

int main(int argc, char **argv) {
  @autoreleasepool {
    if (argc > 1 && !strcmp(argv[1], "--now")) { AVCaptureDevice *d = av_camera(); if (!d) return 1; print_now(d); return 0; }
    if (argc == 5 && !strcmp(argv[1], "--set")) return cmd_setfmt(atoi(argv[2]), atoi(argv[3]), atof(argv[4]));
    if (argc == 5 && !strcmp(argv[1], "--kick")) {
      int h = atoi(argv[3]); hold = 1;
      cmd_setfmt(h == 720 ? 1920 : 1280, h == 720 ? 1080 : 720, 30); hold = 4;
      return cmd_setfmt(atoi(argv[2]), h, atof(argv[4]));
    }
    NSApplication *a = NSApplication.sharedApplication;
    [a setActivationPolicy:NSApplicationActivationPolicyAccessory];   // no Dock icon
    static App *d; d = [App new];
    if (argc == 4 && !strcmp(argv[1], "--picture")) return [d picture:@(argv[2]) dark:!strcmp(argv[3], "dark")];
    a.delegate = d; [a run];
  }
  return 0;
}
