#pragma once
#include <CoreFoundation/CoreFoundation.h>
typedef struct { int32_t frame; double ts; int32_t ident, state, finger, hand; float x, y, vx, vy, total; int32_t r1; float angle, major, minor, mmx, mmy, mmvx, mmvy; int32_t r2, r3; float density; } MTTouch;
_Static_assert(sizeof(MTTouch)==96, "MTTouch size");
typedef void *MTDev;
typedef int (*MTCB)(MTDev, MTTouch *, int, double, int);
CFArrayRef MTDeviceCreateList(void);
void MTRegisterContactFrameCallback(MTDev, MTCB);
int MTDeviceStart(MTDev, int);
int MTDeviceStop(MTDev);
