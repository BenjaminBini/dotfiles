#import <ApplicationServices/ApplicationServices.h>
#import <CoreGraphics/CoreGraphics.h>
#import <arpa/inet.h>
#import <dlfcn.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>
#import <sys/socket.h>
#import <unistd.h>

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Weverything"
#import "../event_providers/sketchybar.h"
#pragma clang diagnostic pop

// Focuses windows for the strip. Started by the strip and left running, so a
// click costs a datagram instead of a new process connecting to the
// WindowServer, which takes about 100 ms.
//
// Listens on 127.0.0.1, UDP port 47632, for:
//   "<window id> <click seq>"   focus the window, then trigger the SketchyBar
//                               event strip_focused with CLICK_SEQ
//   "pointer"                   trigger strip_pointer with X and SCREEN_X, the
//                               pointer's x on the desktop and on its screen
//
// The strip does not ask Hammerspoon to focus: Hammerspoon runs everything on
// one thread, which the window events of the previous focus change keep busy
// for up to seconds, and a click would wait behind them. This talks to the
// WindowServer directly, with the same private sequence as
// hammerspoon/native/windowfocus.m (Hammerspoon issue #370, AltTab).
//
// Hammerspoon is then told, by datagram, which click was handled. It repeats
// the focus with the permissions it holds, which settles which of the app's
// windows is key and in front, and echoes the click's number with its next
// window list.
typedef CGError (*SetFrontProcessForWindowFn)(ProcessSerialNumber *, uint32_t, uint32_t);
typedef CGError (*PostEventRecordFn)(ProcessSerialNumber *, uint8_t *);

static const int LISTEN_PORT = 47632;      // FOCUS_PORT in items/spaces/spaces.lua
static const int HAMMERSPOON_PORT = 47631; // STRIP_PORT in hammerspoon/init.lua

static int fail(const char *message, int code) {
    fprintf(stderr, "focus_window: %s (%d)\n", message, code);
    return 1;
}

static pid_t windowOwner(CGWindowID windowId) {
    pid_t pid = 0;
    CFArrayRef windows = CGWindowListCopyWindowInfo(kCGWindowListOptionIncludingWindow, windowId);
    if (!windows) return 0;
    if (CFArrayGetCount(windows) > 0) {
        CFDictionaryRef window = CFArrayGetValueAtIndex(windows, 0);
        CFNumberRef owner = CFDictionaryGetValue(window, kCGWindowOwnerPID);
        if (owner) CFNumberGetValue(owner, kCFNumberIntType, &pid);
    }
    CFRelease(windows);
    return pid;
}

static int focusWindow(CGWindowID windowId) {
    pid_t pid = windowOwner(windowId);
    if (pid <= 0) return fail("no such window", (int)windowId);

    void *skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
                            RTLD_LAZY | RTLD_LOCAL);
    if (!skyLight) return fail("cannot load SkyLight", 0);
    SetFrontProcessForWindowFn setFrontProcessForWindow =
        (SetFrontProcessForWindowFn)dlsym(skyLight, "_SLPSSetFrontProcessWithOptions");
    PostEventRecordFn postEventRecord = (PostEventRecordFn)dlsym(skyLight, "SLPSPostEventRecordTo");
    if (!setFrontProcessForWindow || !postEventRecord) return fail("SkyLight focus symbols missing", 0);

    ProcessSerialNumber psn = {0, 0};
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    OSStatus processError = GetProcessForPID(pid, &psn);
#pragma clang diagnostic pop
    if (processError != noErr) return fail("GetProcessForPID failed", (int)processError);

    // kCPSUserGenerated: activate the process while raising only windowId.
    CGError frontError = setFrontProcessForWindow(&psn, windowId, 0x200);
    if (frontError != kCGErrorSuccess) return fail("_SLPSSetFrontProcessWithOptions failed", (int)frontError);

    // A targeted mouse-down makes windowId key inside its app. The off-content
    // point activates no control, and no mouse-up follows, so nothing is clicked.
    uint8_t eventRecord[0x100] = {0};
    eventRecord[0x04] = 0xf8;
    eventRecord[0x08] = 0x01;
    eventRecord[0x3a] = 0x10;
    CGPoint offContentPoint = CGPointMake(300000, 300000);
    memcpy(eventRecord + 0x20, &offContentPoint, sizeof(offContentPoint));
    memcpy(eventRecord + 0x3c, &windowId, sizeof(windowId));

    // Refused (1002) without the accessibility permission, which SketchyBar
    // may not hold. The app is in front by now either way, and Hammerspoon
    // repeats this step.
    postEventRecord(&psn, eventRecord);
    return 0;
}

static void tellHammerspoon(unsigned long windowId, unsigned long long seq) {
    int fd = socket(AF_INET, SOCK_DGRAM, 0);
    if (fd < 0) return;

    struct sockaddr_in to = {0};
    to.sin_family = AF_INET;
    to.sin_port = htons(HAMMERSPOON_PORT);
    to.sin_addr.s_addr = htonl(INADDR_LOOPBACK);

    char message[64];
    int length = snprintf(message, sizeof(message), "%lu %llu\n", windowId, seq);
    sendto(fd, message, (size_t)length, 0, (struct sockaddr *)&to, sizeof(to));
    close(fd);
}

static void reportPointer(void) {
    CGEventRef event = CGEventCreate(NULL);
    if (!event) return;
    CGPoint pointer = CGEventGetLocation(event);
    CFRelease(event);

    double onScreen = pointer.x;
    CGDirectDisplayID display;
    uint32_t count = 0;
    if (CGGetDisplaysWithPoint(pointer, 1, &display, &count) == kCGErrorSuccess && count > 0) {
        onScreen = pointer.x - CGDisplayBounds(display).origin.x;
    }

    char trigger[128];
    snprintf(trigger, sizeof(trigger), "--trigger strip_pointer X=%d SCREEN_X=%d",
             (int)pointer.x, (int)onScreen);
    sketchybar(trigger);
}

int main(void) {
    int fd = socket(AF_INET, SOCK_DGRAM, 0);
    struct sockaddr_in at = {0};
    at.sin_family = AF_INET;
    at.sin_port = htons(LISTEN_PORT);
    at.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (fd < 0 || bind(fd, (struct sockaddr *)&at, sizeof(at)) != 0) return fail("cannot listen", LISTEN_PORT);

    // Connect to the WindowServer and load SkyLight now, not on the first click.
    windowOwner(1);
    dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_LOCAL);

    char message[64];
    for (;;) {
        ssize_t length = recv(fd, message, sizeof(message) - 1, 0);
        if (length <= 0) continue;
        message[length] = '\0';

        if (strncmp(message, "pointer", 7) == 0) {
            reportPointer();
            continue;
        }

        unsigned long windowId = 0;
        unsigned long long seq = 0;
        if (sscanf(message, "%lu %llu", &windowId, &seq) != 2 || windowId == 0) continue;

        focusWindow((CGWindowID)windowId);
        char trigger[96];
        snprintf(trigger, sizeof(trigger), "--trigger strip_focused CLICK_SEQ=%llu", seq);
        sketchybar(trigger); // exits when SketchyBar is gone
        tellHammerspoon(windowId, seq);
    }
}
