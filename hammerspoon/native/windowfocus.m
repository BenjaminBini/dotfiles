#import <ApplicationServices/ApplicationServices.h>
#import <CoreGraphics/CoreGraphics.h>
#import <dispatch/dispatch.h>
#import <dlfcn.h>
#import <stdatomic.h>
#import <stdint.h>
#import <string.h>

#import <lua.h>
#import <lauxlib.h>

// Cross-app window focus, and the two things the focus path needs that must not
// come from the window's own app: the raise that follows it, and where the window
// is. An app still servicing its own activation answers accessibility requests
// tens to hundreds of milliseconds late, so the raise runs on this module's serial
// thread and geometry comes from the WindowServer instead.
//
// The focus sequence is the private one documented in Hammerspoon issue #370 and
// used by AltTab. These symbols are intentionally resolved at runtime so an
// incompatible macOS release produces a Lua error and activates the public API
// fallback instead of preventing this module from loading.
typedef CGError (*SetFrontProcessForWindowFn)(ProcessSerialNumber *, uint32_t, uint32_t);
typedef CGError (*PostEventRecordFn)(ProcessSerialNumber *, uint8_t *);

static void *skyLightHandle;
static SetFrontProcessForWindowFn setFrontProcessForWindow;
static PostEventRecordFn postEventRecord;

static const char *loadSkyLight(void) {
    if (setFrontProcessForWindow && postEventRecord) return NULL;

    skyLightHandle = dlopen(
        "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
        RTLD_LAZY | RTLD_LOCAL
    );
    if (!skyLightHandle) return dlerror();

    setFrontProcessForWindow = (SetFrontProcessForWindowFn)dlsym(
        skyLightHandle,
        "_SLPSSetFrontProcessWithOptions"
    );
    postEventRecord = (PostEventRecordFn)dlsym(
        skyLightHandle,
        "SLPSPostEventRecordTo"
    );
    if (!setFrontProcessForWindow || !postEventRecord) {
        return "required SkyLight focus symbols are unavailable";
    }
    return NULL;
}

// Resolves a window's accessibility element to its WindowServer id. Private, so
// it is resolved at runtime like the SkyLight symbols above.
typedef AXError (*GetWindowFn)(AXUIElementRef, CGWindowID *);

static GetWindowFn getWindowID;
static dispatch_queue_t raiseQueue;
static _Atomic uint64_t raiseGeneration;
static void *moduleHandle;

// A queued raise can still be running when hs.reload() closes native Lua
// bundles. Keep this image mapped so the block stays valid.
static void pinModule(lua_State *L) {
    if (moduleHandle) return;

    Dl_info info;
    if (!dladdr((const void *)pinModule, &info) || !info.dli_fname) {
        luaL_error(L, "cannot resolve windowfocus native module path");
        return;
    }

    moduleHandle = dlopen(info.dli_fname, RTLD_LAZY | RTLD_LOCAL | RTLD_NODELETE);
    if (!moduleHandle) {
        const char *error = dlerror();
        luaL_error(L, "cannot pin windowfocus native module: %s", error ?: "unknown error");
    }
}

static const char *loadWindowIDResolver(void) {
    if (getWindowID) return NULL;

    getWindowID = (GetWindowFn)dlsym(RTLD_DEFAULT, "_AXUIElementGetWindow");
    if (!getWindowID) return "_AXUIElementGetWindow is unavailable";
    return NULL;
}

static int pushFailure(lua_State *L, const char *message, int code) {
    lua_pushnil(L);
    if (code == 0) {
        lua_pushstring(L, message);
    } else {
        lua_pushfstring(L, "%s (%d)", message, code);
    }
    return 2;
}

static int focusWindow(lua_State *L) {
    pid_t pid = (pid_t)luaL_checkinteger(L, 1);
    uint32_t windowId = (uint32_t)luaL_checkinteger(L, 2);
    if (pid <= 0 || windowId == 0) {
        return pushFailure(L, "invalid pid or window id", 0);
    }

    const char *loadError = loadSkyLight();
    if (loadError) return pushFailure(L, loadError, 0);

    ProcessSerialNumber psn = {0, 0};
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    OSStatus processError = GetProcessForPID(pid, &psn);
#pragma clang diagnostic pop
    if (processError != noErr) {
        return pushFailure(L, "GetProcessForPID failed", (int)processError);
    }

    // kCPSUserGenerated: activate the process while raising only windowId.
    CGError frontError = setFrontProcessForWindow(&psn, windowId, 0x200);
    if (frontError != kCGErrorSuccess) {
        return pushFailure(L, "_SLPSSetFrontProcessWithOptions failed", (int)frontError);
    }

    // WindowServer event record used by AltTab: a targeted mouse-down makes
    // windowId key inside its app. The off-content point prevents activating
    // any control in the window; omitting mouse-up prevents completing a click.
    uint8_t eventRecord[0x100] = {0};
    eventRecord[0x04] = 0xf8;
    eventRecord[0x08] = 0x01;
    eventRecord[0x3a] = 0x10;
    CGPoint offContentPoint = CGPointMake(300000, 300000);
    memcpy(eventRecord + 0x20, &offContentPoint, sizeof(offContentPoint));
    memcpy(eventRecord + 0x3c, &windowId, sizeof(windowId));

    CGError keyError = postEventRecord(&psn, eventRecord);
    if (keyError != kCGErrorSuccess) {
        return pushFailure(L, "SLPSPostEventRecordTo failed", (int)keyError);
    }

    lua_pushboolean(L, 1);
    return 1;
}

// Brings windowId in front of its siblings inside its own app. The WindowServer
// sequence in focusWindow only gives a window focus, which is not the same thing.
//
// Performed on a serial thread rather than the caller's: the first accessibility
// request to an app still servicing its own activation waits for that app, tens
// to hundreds of milliseconds, and the cost belongs to whichever request goes
// first rather than to this one in particular. Waiting on the main thread stalls
// every timer, tap and redraw in the process for that whole window.
//
// Superseded requests are dropped. Cycling steps through windows faster than the
// apps answer, and only the window landed on should end up in front.
//
// raise(pid, windowId) -> true | nil, error
static int raiseWindow(lua_State *L) {
    pid_t pid = (pid_t)luaL_checkinteger(L, 1);
    CGWindowID windowId = (CGWindowID)luaL_checkinteger(L, 2);
    if (pid <= 0 || windowId == 0) {
        return pushFailure(L, "invalid pid or window id", 0);
    }

    const char *loadError = loadWindowIDResolver();
    if (loadError) return pushFailure(L, loadError, 0);

    if (!raiseQueue) {
        raiseQueue = dispatch_queue_create("hammerspoon.windowfocus.raise",
                                          DISPATCH_QUEUE_SERIAL);
    }

    uint64_t mine = atomic_fetch_add(&raiseGeneration, 1) + 1;
    dispatch_async(raiseQueue, ^{
        if (atomic_load(&raiseGeneration) != mine) return;

        AXUIElementRef app = AXUIElementCreateApplication(pid);
        if (!app) return;

        CFArrayRef windows = NULL;
        AXError error = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute,
                                                     (CFTypeRef *)&windows);
        if (error == kAXErrorSuccess && windows) {
            CFIndex count = CFArrayGetCount(windows);
            for (CFIndex i = 0; i < count; i++) {
                AXUIElementRef window = (AXUIElementRef)CFArrayGetValueAtIndex(windows, i);
                CGWindowID candidate = 0;
                if (getWindowID(window, &candidate) == kAXErrorSuccess && candidate == windowId) {
                    AXUIElementPerformAction(window, kAXRaiseAction);
                    break;
                }
            }
            CFRelease(windows);
        }
        CFRelease(app);
    });

    lua_pushboolean(L, 1);
    return 1;
}

// The bounds the WindowServer holds for a window, in the top-left origin
// coordinates Hammerspoon rects use.
//
// Asking the window's own app instead — hs.window:frame(), and hs.window:screen()
// through it — is an accessibility request, and the first one to an app still
// servicing its activation waits for that app. The WindowServer answers from its
// own records without involving the app at all.
//
// bounds(windowId) -> x, y, w, h | nil, error
static int windowBounds(lua_State *L) {
    CGWindowID windowId = (CGWindowID)luaL_checkinteger(L, 1);
    if (windowId == 0) return pushFailure(L, "invalid window id", 0);

    CFArrayRef info = CGWindowListCopyWindowInfo(
        kCGWindowListOptionIncludingWindow | kCGWindowListExcludeDesktopElements,
        windowId);
    if (!info) return pushFailure(L, "CGWindowListCopyWindowInfo failed", 0);

    if (CFArrayGetCount(info) == 0) {
        CFRelease(info);
        return pushFailure(L, "no window with that id", 0);
    }

    CFDictionaryRef entry = (CFDictionaryRef)CFArrayGetValueAtIndex(info, 0);
    CFDictionaryRef boundsDictionary = CFDictionaryGetValue(entry, kCGWindowBounds);
    CGRect bounds = CGRectZero;
    bool decoded = boundsDictionary &&
                   CGRectMakeWithDictionaryRepresentation(boundsDictionary, &bounds);
    CFRelease(info);

    if (!decoded) return pushFailure(L, "window has no readable bounds", 0);

    lua_pushnumber(L, bounds.origin.x);
    lua_pushnumber(L, bounds.origin.y);
    lua_pushnumber(L, bounds.size.width);
    lua_pushnumber(L, bounds.size.height);
    return 4;
}

static const luaL_Reg moduleFunctions[] = {
    {"focus", focusWindow},
    {"raise", raiseWindow},
    {"bounds", windowBounds},
    {NULL, NULL},
};

int luaopen_windowfocus_native(lua_State *L) {
    pinModule(L);
    luaL_newlib(L, moduleFunctions);
    return 1;
}
