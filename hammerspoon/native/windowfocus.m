#import <ApplicationServices/ApplicationServices.h>
#import <CoreGraphics/CoreGraphics.h>
#import <dlfcn.h>
#import <stdint.h>
#import <string.h>

#import <lua.h>
#import <lauxlib.h>

// Private WindowServer focus sequence documented in Hammerspoon issue #370
// and used by AltTab. These symbols are intentionally resolved at runtime so
// an incompatible macOS release produces a Lua error and activates the public
// API fallback instead of preventing this module from loading.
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

static const luaL_Reg moduleFunctions[] = {
    {"focus", focusWindow},
    {NULL, NULL},
};

int luaopen_windowfocus_native(lua_State *L) {
    luaL_newlib(L, moduleFunctions);
    return 1;
}
