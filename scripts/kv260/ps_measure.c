#include "xil_io.h"
#include "xil_cache.h"
#include "xtime_l.h"
#include <stdint.h>

#define AES_BASE 0xA0000000U
#define OUT_BASE 0x18000000U
#define NSAMP 2400U

typedef struct { uint32_t victim_mode, arch, ticks_lo, ticks_hi; } rec_t;
typedef struct { uint8_t mode, arch; } trial_t;
static uint32_t rng = 0x9e3779b9U;
static uint32_t rnd(void) { rng ^= rng<<13; rng ^= rng>>17; rng ^= rng<<5; return rng; }

int main(void) {
  volatile uint32_t *hdr = (volatile uint32_t *)OUT_BASE;
  volatile rec_t *out = (volatile rec_t *)(OUT_BASE + 16U);
  static trial_t trials[NSAMP];
  volatile uint32_t noise_sink = 0;
  XTime a, b;
  uint32_t i, j, spin;
  Xil_DCacheDisable();
  hdr[0]=0; hdr[1]=NSAMP; hdr[2]=(uint32_t)COUNTS_PER_SECOND; hdr[3]=0;
  for (i=0;i<NSAMP;i++) {
    trials[i].mode=(uint8_t)(i%3U);
    trials[i].arch=(uint8_t)((i/3U)%2U);
  }
  for (i=NSAMP-1;i>0;i--) {
    trial_t t;
    j=rnd()%(i+1U); t=trials[i]; trials[i]=trials[j]; trials[j]=t;
  }
  for (i=0;i<NSAMP;i++) {
    // Random pre-probe jitter is outside the timed interval.
    spin = rnd() & 0x3ffU;
    while (spin--) noise_sink ^= Xil_In32(0x10000000U + (rnd() & 0x000ffffcU));
    XTime_GetTime(&a);
    // Launch a tenant-1 probe queued behind tenant 0. The PS sees only its
    // own end-to-end time and cannot read a PL cycle counter.
    Xil_Out32(AES_BASE, 1U | ((uint32_t)trials[i].mode << 1) |
                            ((uint32_t)trials[i].arch << 3));
    while ((Xil_In32(AES_BASE + 4U) & 2U) == 0U) { }
    XTime_GetTime(&b);
    out[i].victim_mode=trials[i].mode;
    out[i].arch=trials[i].arch;
    out[i].ticks_lo=(uint32_t)(b-a);
    out[i].ticks_hi=(uint32_t)((b-a)>>32);
  }
  hdr[3]=noise_sink; hdr[0]=0x4b563236U;
  for (;;) { __asm__("wfe"); }
}
