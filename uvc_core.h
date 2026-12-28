// Finds the camera's control units in its USB description. Plain C, no Mac code.
#ifndef UVC_CORE_H
#define UVC_CORE_H
#include <stdint.h>
#include <string.h>
#define MAX_XU 8
typedef struct { uint8_t id, guid[16], nbytes, bits[8]; } XU;
typedef struct { int found; uint8_t iface, ct, pu; int nxu; XU xu[MAX_XU]; } Units;

static Units parse_units(const uint8_t *d, int len) {
  Units u; memset(&u, 0, sizeof u);
  int in_vc = 0;
  for (int i = 0; i + 2 <= len && d[i] >= 2 && i + d[i] <= len; i += d[i]) {
    const uint8_t *p = d + i; int n = p[0];
    if (p[1] == 0x04 && n >= 9) {               // interface
      in_vc = (p[5] == 0x0E && p[6] == 0x01 && !u.found);
      if (in_vc) { u.found = 1; u.iface = p[2]; }
    } else if (in_vc && p[1] == 0x24 && n >= 4) {
      if (p[2] == 0x02 && n >= 8 && (p[4] | p[5] << 8) == 0x0201) u.ct = p[3];
      else if (p[2] == 0x05) u.pu = p[3];
      else if (p[2] == 0x06 && n >= 23 && u.nxu < MAX_XU) {
        int pins = p[21], at = 22 + pins;
        if (at >= n) continue;
        XU *x = &u.xu[u.nxu++];
        x->id = p[3]; memcpy(x->guid, p + 4, 16);
        int nb = p[at]; if (nb > 8) nb = 8; if (at + 1 + nb > n) nb = n - at - 1;
        x->nbytes = (uint8_t)nb; memcpy(x->bits, p + at + 1, nb);
      }
    }
  }
  return u;
}

typedef struct { const char *name; char unit; uint8_t sel, len; int sgn; } Ctl; // unit: P or C
static const Ctl CTLS[] = {
  {"brightness",'P',0x02,2,1}, {"contrast",'P',0x03,2,0}, {"saturation",'P',0x07,2,0},
  {"sharpness",'P',0x08,2,0}, {"backlight",'P',0x01,2,0}, {"gain",'P',0x04,2,0},
  {"antiflicker",'P',0x05,1,0}, {"wbauto",'P',0x0B,1,0}, {"wbtemp",'P',0x0A,2,0},
  {"aemode",'C',0x02,1,0}, {"focusauto",'C',0x08,1,0}, {"zoom",'C',0x0B,2,0},
};
#define NCTLS ((int)(sizeof CTLS / sizeof *CTLS))
static long le_get(const uint8_t *b, int n, int sgn) {
  uint32_t v = 0; for (int i = 0; i < n; i++) v |= (uint32_t)b[i] << (8 * i);
  if (sgn && n == 2) return (int16_t)v;
  if (sgn && n == 4) return (int32_t)v;
  return (long)v;
}
static void le_put(uint8_t *b, int n, long v) { for (int i = 0; i < n; i++) b[i] = (uint8_t)((unsigned long)v >> (8 * i)); }
#endif
