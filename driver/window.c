// What the window server says of this process's login session. It is asked
// on a thread of its own, since it may not answer.
#include <stdint.h>

#ifdef _WIN32
void rollcall_window_ask(void) {}
int32_t rollcall_window_answer(void) { return 1; }
#elif !defined(__APPLE__)
void rollcall_window_ask(void) {}
int32_t rollcall_window_answer(void) { return 1; }
#else
#include <CoreGraphics/CoreGraphics.h>
#include <pthread.h>
#include <stdatomic.h>

// Linked from here, so a build for another system names no framework.
__asm__(".linker_option \"-framework\", \"CoreGraphics\"");
__asm__(".linker_option \"-framework\", \"CoreFoundation\"");

enum { ANSWERED = 1, LOGIN = 2, SCREEN = 4, DISPLAYS = 32 };

static atomic_int answer;

static int is(CFDictionaryRef session, CFStringRef key) {
  CFTypeRef value = CFDictionaryGetValue(session, key);
  return value && CFGetTypeID(value) == CFBooleanGetTypeID() && CFBooleanGetValue(value);
}

static void *ask(void *unused) {
  int said = ANSWERED;
  CFDictionaryRef session = CGSessionCopyCurrentDictionary();
  if (session) {
    if (is(session, kCGSessionOnConsoleKey) && is(session, kCGSessionLoginDoneKey) &&
        !is(session, CFSTR("CGSSessionScreenIsLocked"))) said |= LOGIN;
    CFRelease(session);
  }
  CGDirectDisplayID ids[DISPLAYS];
  uint32_t n = 0;
  if (CGGetOnlineDisplayList(DISPLAYS, ids, &n) != kCGErrorSuccess) n = 0;
  // A Mac without a display is given a stand-in, whose vendor is unknown.
  for (uint32_t i = 0; i < n; i++)
    if (CGDisplayIsActive(ids[i]) && CGDisplayVendorNumber(ids[i]) != kDisplayVendorIDUnknown)
      said |= SCREEN;
  atomic_store(&answer, said);
  return NULL;
}

void rollcall_window_ask(void) {
  pthread_t thread;
  atomic_store(&answer, 0);
  if (!pthread_create(&thread, NULL, ask, NULL)) pthread_detach(thread);
}

// 0 until the window server has answered.
int32_t rollcall_window_answer(void) { return atomic_load(&answer); }
#endif
