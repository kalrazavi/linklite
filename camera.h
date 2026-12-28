// Camera layer: talks to the Insta360 camera directly, without Link Controller.
#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/usb/IOUSBLib.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include "uvc_core.h"

#define VID_INSTA360 0x2e1a
enum { SET_CUR = 0x01, GET_CUR = 0x81, GET_MIN = 0x82, GET_MAX = 0x83, GET_LEN = 0x85, GET_INFO = 0x86, GET_DEF = 0x87 };

static IOUSBDeviceInterface **dev = NULL;
static Units U;

static int req(int code, uint8_t unit, uint8_t sel, void *buf, int len) {
  IOUSBDevRequest r;
  memset(&r, 0, sizeof r);
  r.bmRequestType = USBmakebmRequestType(code == SET_CUR ? kUSBOut : kUSBIn, kUSBClass, kUSBInterface);
  r.bRequest = (UInt8)code;
  r.wValue = (UInt16)(sel << 8);
  r.wIndex = (UInt16)(unit << 8 | U.iface);
  r.wLength = (UInt16)len;
  r.pData = buf;
  // The device is never opened exclusively, so call apps keep the video.
  return (*dev)->DeviceRequest(dev, &r) == kIOReturnSuccess;
}

static int open_camera(void) {
  io_iterator_t it = 0;
  if (IOServiceGetMatchingServices(0, IOServiceMatching(kIOUSBDeviceClassName), &it) != KERN_SUCCESS) return 0;
  io_service_t s;
  while (!dev && (s = IOIteratorNext(it))) {
    IOCFPlugInInterface **pl = NULL; SInt32 score = 0;
    kern_return_t k = IOCreatePlugInInterfaceForService(s, kIOUSBDeviceUserClientTypeID, kIOCFPlugInInterfaceID, &pl, &score);
    IOObjectRelease(s);
    if (k != KERN_SUCCESS || !pl) continue;
    IOUSBDeviceInterface **d = NULL;
    (*pl)->QueryInterface(pl, CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID), (LPVOID *)&d);
    (*pl)->Release(pl);
    if (!d) continue;
    UInt16 vid = 0, pid = 0;
    (*d)->GetDeviceVendor(d, &vid);
    (*d)->GetDeviceProduct(d, &pid);
    IOUSBConfigurationDescriptorPtr cfg = NULL;
    if (vid == VID_INSTA360 && (*d)->GetConfigurationDescriptorPtr(d, 0, &cfg) == kIOReturnSuccess && cfg) {
      const uint8_t *b = (const uint8_t *)cfg;
      U = parse_units(b, b[2] | b[3] << 8);
      if (U.found) { dev = d; fprintf(stderr, "camera 0x%04x:0x%04x\n", vid, pid); continue; }
    }
    (*d)->Release(d);
  }
  IOObjectRelease(it);
  return dev != NULL;
}

static uint8_t unit_of(const Ctl *c) { return c->unit == 'P' ? U.pu : U.ct; }
static const Ctl *find_ctl(const char *n) {
  for (int i = 0; i < NCTLS; i++) if (!strcmp(CTLS[i].name, n)) return &CTLS[i];
  return NULL;
}

static AVCaptureDevice *av_camera(void) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
  NSArray *all = [AVCaptureDevice devicesWithMediaType:AVMediaTypeVideo];
#pragma clang diagnostic pop
  for (AVCaptureDevice *d in all)   // 11802 = Insta360's USB id; skips their virtual camera
    if ([d.modelID rangeOfString:@"VendorID_11802"].location != NSNotFound) return d;
  return nil;
}
static void print_now(AVCaptureDevice *d) {
  CMVideoDimensions m = CMVideoFormatDescriptionGetDimensions(d.activeFormat.formatDescription);
  double s = CMTimeGetSeconds(d.activeVideoMinFrameDuration);
  printf("%dx%d@%.0f\n", m.width, m.height, s > 0 ? 1.0 / s : 0);
}
static int cmd_formats(void) {
  AVCaptureDevice *d = av_camera();
  if (!d) { printf("no-camera\n"); return 1; }
  for (AVCaptureDeviceFormat *f in d.formats) {
    CMVideoDimensions m = CMVideoFormatDescriptionGetDimensions(f.formatDescription);
    FourCharCode c = CMFormatDescriptionGetMediaSubType(f.formatDescription);
    printf("%dx%d %c%c%c%c", m.width, m.height, (char)(c >> 24), (char)(c >> 16), (char)(c >> 8), (char)c);
    for (AVFrameRateRange *r in f.videoSupportedFrameRateRanges) printf(" %.0f", r.maxFrameRate);
    printf("\n");
  }
  return 0;
}
static int hold = 4;
static int cmd_setfmt(int w, int h, double fps) {
  AVCaptureDevice *d = av_camera();
  if (!d) { printf("no-camera\n"); return 1; }
  for (AVCaptureDeviceFormat *f in d.formats) {
    CMVideoDimensions m = CMVideoFormatDescriptionGetDimensions(f.formatDescription);
    if (m.width != w || m.height != h) continue;
    for (AVFrameRateRange *r in f.videoSupportedFrameRateRanges) {
      if (r.maxFrameRate < fps - 0.5 || r.minFrameRate > fps + 0.5) continue;
      NSError *e = nil;
      if (![d lockForConfiguration:&e]) { printf("refused: %s\n", e.localizedDescription.UTF8String); return 1; }
      @try {
        d.activeFormat = f;
        CMTime t = r.maxFrameRate - r.minFrameRate < 0.5 ? r.minFrameDuration : CMTimeMake(100, (int32_t)(fps * 100));
        d.activeVideoMinFrameDuration = t;
        d.activeVideoMaxFrameDuration = t;
      } @catch (NSException *x) {
        printf("refused: %s\n", x.reason.UTF8String); [d unlockForConfiguration]; return 1;
      }
      sleep(hold);   // hold it long enough to see the picture change
      print_now(d);
      [d unlockForConfiguration];
      return 0;
    }
  }
  printf("not-offered\n");
  return 1;
}

