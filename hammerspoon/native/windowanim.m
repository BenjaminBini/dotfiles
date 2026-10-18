#import <ApplicationServices/ApplicationServices.h>
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <dispatch/dispatch.h>
#import <dlfcn.h>
#import <math.h>
#import <stdatomic.h>
#import <stdbool.h>
#import <stdint.h>
#import <stdlib.h>

#import <lua.h>
#import <lauxlib.h>

// Display-paced animation for external application windows. Hammerspoon's Lua
// animator performs AX writes from its main-loop timer; this module moves the
// interpolation and AX traffic to a coalescing serial queue paced by
// CADisplayLink. Late ticks collapse instead of accumulating, and Lua receives
// a synchronous failure before an animation starts so it can snap instantly.

typedef AXError (*AXUIElementGetWindowFn)(AXUIElementRef, CGWindowID *);

typedef struct {
    pid_t pid;
    CGWindowID windowID;
    AXUIElementRef element;
    CGRect from;
    CGRect target;
    CGRect lastApplied;
} WindowChange;

typedef struct {
    WindowChange *changes;
    size_t count;
    double duration;
    CFTimeInterval startTime;
} AnimationJob;

typedef struct {
    bool active;
    bool cancelled;
    size_t windowCount;
    uint64_t frames;
    uint64_t coalescedTicks;
    uint64_t failedWrites;
    double requestedDuration;
    double elapsed;
    double resolveMs;
    double totalUpdateMs;
    double maxUpdateMs;
    double totalSerialWorkMs;
    double maxWindowUpdateMs;
    CGWindowID slowestWindowID;
} AnimationStats;

typedef struct {
    uint64_t failedWrites;
    double updateMs;
} WindowUpdateResult;

typedef struct {
    uint64_t failedWrites;
    double serialWorkMs;
    double maxWindowUpdateMs;
    CGWindowID slowestWindowID;
} FrameUpdateMetrics;

typedef struct {
    pid_t pid;
    CFArrayRef windows;
} AppWindows;

static void *moduleHandle;
static void *hiServicesHandle;
static AXUIElementGetWindowFn axElementGetWindow;
static dispatch_queue_t animationQueue;
static dispatch_queue_t windowUpdateQueue;
static dispatch_source_t tickSource;
static CADisplayLink *displayLink;
static CGDirectDisplayID displayLinkDisplayID;
static AnimationJob *currentJob;
static AnimationStats lastStats;
static atomic_bool displayLinkNeeded;

@interface WindowAnimationDisplayLinkTarget : NSObject
- (void)displayLinkDidFire:(CADisplayLink *)sender;
@end

@implementation WindowAnimationDisplayLinkTarget
- (void)displayLinkDidFire:(CADisplayLink *)sender {
    (void)sender;
    if (tickSource && atomic_load_explicit(&displayLinkNeeded, memory_order_relaxed)) {
        dispatch_source_merge_data(tickSource, 1);
    }
}
@end

static WindowAnimationDisplayLinkTarget *displayLinkTarget;

static int pushFailure(lua_State *L, const char *message) {
    lua_pushnil(L);
    lua_pushstring(L, message ?: "unknown error");
    return 2;
}

// Display-link callbacks and queued blocks outlive hs.reload(), which closes
// native Lua bundles. Keep this image mapped for the process lifetime.
static void pinModule(lua_State *L) {
    if (moduleHandle) return;

    Dl_info info;
    if (!dladdr((const void *)pinModule, &info) || !info.dli_fname) {
        luaL_error(L, "cannot resolve windowanim native module path");
        return;
    }

    moduleHandle = dlopen(info.dli_fname, RTLD_LAZY | RTLD_LOCAL | RTLD_NODELETE);
    if (!moduleHandle) {
        const char *error = dlerror();
        luaL_error(L, "cannot pin windowanim native module: %s", error ?: "unknown error");
    }
}

static const char *loadAXWindowLookup(void) {
    if (axElementGetWindow) return NULL;

    axElementGetWindow = (AXUIElementGetWindowFn)dlsym(RTLD_DEFAULT, "_AXUIElementGetWindow");
    if (axElementGetWindow) return NULL;

    hiServicesHandle = dlopen(
        "/System/Library/Frameworks/ApplicationServices.framework/Frameworks/"
        "HIServices.framework/HIServices",
        RTLD_LAZY | RTLD_LOCAL
    );
    if (!hiServicesHandle) return dlerror();

    axElementGetWindow = (AXUIElementGetWindowFn)dlsym(
        hiServicesHandle,
        "_AXUIElementGetWindow"
    );
    return axElementGetWindow ? NULL : "_AXUIElementGetWindow is unavailable";
}

static bool copyAXFrame(AXUIElementRef element, CGRect *frame) {
    CFTypeRef positionValue = NULL;
    CFTypeRef sizeValue = NULL;
    CGPoint position = CGPointZero;
    CGSize size = CGSizeZero;

    AXError positionError = AXUIElementCopyAttributeValue(
        element,
        kAXPositionAttribute,
        &positionValue
    );
    AXError sizeError = AXUIElementCopyAttributeValue(
        element,
        kAXSizeAttribute,
        &sizeValue
    );

    bool valid = positionError == kAXErrorSuccess && sizeError == kAXErrorSuccess &&
        positionValue && sizeValue &&
        CFGetTypeID(positionValue) == AXValueGetTypeID() &&
        CFGetTypeID(sizeValue) == AXValueGetTypeID() &&
        AXValueGetType((AXValueRef)positionValue) == kAXValueCGPointType &&
        AXValueGetType((AXValueRef)sizeValue) == kAXValueCGSizeType &&
        AXValueGetValue((AXValueRef)positionValue, kAXValueCGPointType, &position) &&
        AXValueGetValue((AXValueRef)sizeValue, kAXValueCGSizeType, &size);

    if (positionValue) CFRelease(positionValue);
    if (sizeValue) CFRelease(sizeValue);
    if (!valid) return false;

    *frame = (CGRect){ position, size };
    return true;
}

static uint64_t applyAXFrame(WindowChange *change, CGRect frame) {
    uint64_t failures = 0;
    CGPoint position = CGPointMake(round(frame.origin.x), round(frame.origin.y));
    CGSize size = CGSizeMake(round(frame.size.width), round(frame.size.height));

    CGPoint previousPosition = change->lastApplied.origin;
    CGSize previousSize = change->lastApplied.size;
    if (position.x != previousPosition.x || position.y != previousPosition.y) {
        AXValueRef value = AXValueCreate(kAXValueCGPointType, &position);
        if (!value || AXUIElementSetAttributeValue(
                change->element,
                kAXPositionAttribute,
                value
            ) != kAXErrorSuccess) {
            failures++;
        } else {
            change->lastApplied.origin = position;
        }
        if (value) CFRelease(value);
    }

    if (size.width != previousSize.width || size.height != previousSize.height) {
        AXValueRef value = AXValueCreate(kAXValueCGSizeType, &size);
        if (!value || AXUIElementSetAttributeValue(
                change->element,
                kAXSizeAttribute,
                value
            ) != kAXErrorSuccess) {
            failures++;
        } else {
            change->lastApplied.size = size;
        }
        if (value) CFRelease(value);
    }
    return failures;
}

static void releaseJob(AnimationJob *job) {
    if (!job) return;
    for (size_t i = 0; i < job->count; i++) {
        if (job->changes[i].element) CFRelease(job->changes[i].element);
    }
    free(job->changes);
    free(job);
}

static double easeOutCubic(double progress) {
    double inverse = 1.0 - progress;
    return 1.0 - inverse * inverse * inverse;
}

static CGRect interpolatedFrame(WindowChange *change, double progress) {
    double eased = easeOutCubic(progress);
    return CGRectMake(
        change->from.origin.x + (change->target.origin.x - change->from.origin.x) * eased,
        change->from.origin.y + (change->target.origin.y - change->from.origin.y) * eased,
        change->from.size.width + (change->target.size.width - change->from.size.width) * eased,
        change->from.size.height + (change->target.size.height - change->from.size.height) * eased
    );
}

// AX setters are synchronous IPC into the owning application. Submit one
// ordered position/size pair per window concurrently, then reduce the isolated
// result slots after the complete frame has settled.
static FrameUpdateMetrics applyJobFrame(AnimationJob *job, double progress) {
    WindowUpdateResult results[256] = {0};
    WindowUpdateResult *resultSlots = results;
    dispatch_apply(job->count, windowUpdateQueue, ^(size_t i) {
        CFTimeInterval start = CACurrentMediaTime();
        CGRect frame = interpolatedFrame(&job->changes[i], progress);
        resultSlots[i].failedWrites = applyAXFrame(&job->changes[i], frame);
        resultSlots[i].updateMs = (CACurrentMediaTime() - start) * 1000.0;
    });

    FrameUpdateMetrics metrics = {0};
    for (size_t i = 0; i < job->count; i++) {
        metrics.failedWrites += results[i].failedWrites;
        metrics.serialWorkMs += results[i].updateMs;
        if (results[i].updateMs > metrics.maxWindowUpdateMs) {
            metrics.maxWindowUpdateMs = results[i].updateMs;
            metrics.slowestWindowID = job->changes[i].windowID;
        }
    }
    return metrics;
}

static void recordFrameMetrics(FrameUpdateMetrics metrics) {
    lastStats.failedWrites += metrics.failedWrites;
    lastStats.totalSerialWorkMs += metrics.serialWorkMs;
    if (metrics.maxWindowUpdateMs > lastStats.maxWindowUpdateMs) {
        lastStats.maxWindowUpdateMs = metrics.maxWindowUpdateMs;
        lastStats.slowestWindowID = metrics.slowestWindowID;
    }
}

static void finishCurrentJob(bool cancelled) {
    if (!currentJob) return;
    recordFrameMetrics(applyJobFrame(currentJob, 1.0));
    lastStats.cancelled = cancelled;
    lastStats.active = false;
    lastStats.elapsed = CACurrentMediaTime() - currentJob->startTime;
    releaseJob(currentJob);
    currentJob = NULL;
    atomic_store_explicit(&displayLinkNeeded, false, memory_order_relaxed);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!atomic_load_explicit(&displayLinkNeeded, memory_order_relaxed)) {
            displayLink.paused = YES;
        }
    });
}

static void handleDisplayTick(void) {
    unsigned long ticks = dispatch_source_get_data(tickSource);
    if (ticks > 1) lastStats.coalescedTicks += ticks - 1;
    if (!currentJob) return;

    CFTimeInterval updateStart = CACurrentMediaTime();
    double elapsed = updateStart - currentJob->startTime;
    double progress = elapsed / currentJob->duration;
    if (progress < 0.0) progress = 0.0;
    if (progress > 1.0) progress = 1.0;

    recordFrameMetrics(applyJobFrame(currentJob, progress));

    double updateMs = (CACurrentMediaTime() - updateStart) * 1000.0;
    lastStats.frames++;
    lastStats.totalUpdateMs += updateMs;
    if (updateMs > lastStats.maxUpdateMs) lastStats.maxUpdateMs = updateMs;

    if (progress >= 1.0) {
        finishCurrentJob(false);
    }
}

static const char *ensureEngine(void) {
    const char *lookupError = loadAXWindowLookup();
    if (lookupError) return lookupError;
    if (!AXIsProcessTrusted()) return "Hammerspoon does not have Accessibility permission";
    if (animationQueue) return NULL;
    if (![NSThread isMainThread]) return "window animation must start on the main thread";

    animationQueue = dispatch_queue_create(
        "local.hammerspoon.windowanim",
        DISPATCH_QUEUE_SERIAL
    );
    windowUpdateQueue = dispatch_queue_create(
        "local.hammerspoon.windowanim.windows",
        DISPATCH_QUEUE_CONCURRENT
    );
    tickSource = dispatch_source_create(
        DISPATCH_SOURCE_TYPE_DATA_ADD,
        0,
        0,
        animationQueue
    );
    if (!animationQueue || !windowUpdateQueue || !tickSource) {
        return "cannot create animation dispatch queues";
    }
    dispatch_source_set_event_handler(tickSource, ^{ handleDisplayTick(); });
    dispatch_resume(tickSource);

    return NULL;
}

static NSScreen *screenForDisplayID(CGDirectDisplayID displayID) {
    if (displayID == 0) return [NSScreen mainScreen];
    for (NSScreen *screen in [NSScreen screens]) {
        NSNumber *screenNumber = screen.deviceDescription[@"NSScreenNumber"];
        if (screenNumber.unsignedIntValue == displayID) return screen;
    }
    return nil;
}

static const char *configureDisplayLink(CGDirectDisplayID displayID) {
    NSScreen *screen = screenForDisplayID(displayID);
    if (!screen) return "requested animation display is unavailable";
    if (displayLink && displayLinkDisplayID == displayID) return NULL;

    [displayLink invalidate];
    displayLink = nil;
    if (!displayLinkTarget) displayLinkTarget = [WindowAnimationDisplayLinkTarget new];
    displayLink = [screen
        displayLinkWithTarget:displayLinkTarget
        selector:@selector(displayLinkDidFire:)];
    if (!displayLink) return "cannot create CADisplayLink";
    displayLinkDisplayID = displayID;
    displayLink.paused = YES;
    [displayLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    return NULL;
}

static bool readNumberField(lua_State *L, int index, const char *field, double *value) {
    lua_getfield(L, index, field);
    bool valid = lua_isnumber(L, -1);
    if (valid) *value = lua_tonumber(L, -1);
    lua_pop(L, 1);
    return valid && isfinite(*value);
}

static CFArrayRef copyWindowsForPID(pid_t pid) {
    AXUIElementRef app = AXUIElementCreateApplication(pid);
    if (!app) return NULL;
    CFTypeRef value = NULL;
    AXError error = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute, &value);
    CFRelease(app);
    if (error != kAXErrorSuccess || !value || CFGetTypeID(value) != CFArrayGetTypeID()) {
        if (value) CFRelease(value);
        return NULL;
    }
    return (CFArrayRef)value;
}

static AXUIElementRef copyWindowElement(CFArrayRef windows, CGWindowID windowID) {
    CFIndex count = CFArrayGetCount(windows);
    for (CFIndex i = 0; i < count; i++) {
        AXUIElementRef element = (AXUIElementRef)CFArrayGetValueAtIndex(windows, i);
        CGWindowID candidateID = 0;
        if (axElementGetWindow(element, &candidateID) == kAXErrorSuccess &&
            candidateID == windowID) {
            return (AXUIElementRef)CFRetain(element);
        }
    }
    return NULL;
}

static AnimationJob *parseJob(lua_State *L, double duration, const char **error) {
    size_t count = lua_rawlen(L, 1);
    if (count == 0 || count > 256) {
        *error = "animation batch must contain 1 to 256 windows";
        return NULL;
    }

    AnimationJob *job = calloc(1, sizeof(AnimationJob));
    if (!job) {
        *error = "cannot allocate animation job";
        return NULL;
    }
    job->changes = calloc(count, sizeof(WindowChange));
    if (!job->changes) {
        free(job);
        *error = "cannot allocate animation changes";
        return NULL;
    }
    job->count = count;
    job->duration = duration;

    for (size_t i = 0; i < count; i++) {
        lua_rawgeti(L, 1, (lua_Integer)i + 1);
        if (!lua_istable(L, -1)) {
            lua_pop(L, 1);
            *error = "animation entries must be tables";
            releaseJob(job);
            return NULL;
        }

        double pidValue = 0;
        double idValue = 0;
        double x = 0;
        double y = 0;
        double width = 0;
        double height = 0;
        bool valid = readNumberField(L, -1, "pid", &pidValue) &&
            readNumberField(L, -1, "id", &idValue) &&
            readNumberField(L, -1, "x", &x) &&
            readNumberField(L, -1, "y", &y) &&
            readNumberField(L, -1, "w", &width) &&
            readNumberField(L, -1, "h", &height);
        lua_pop(L, 1);
        if (!valid || pidValue <= 0 || idValue <= 0 || width <= 0 || height <= 0) {
            *error = "animation entries require valid pid, id, x, y, w, and h";
            releaseJob(job);
            return NULL;
        }

        job->changes[i].pid = (pid_t)pidValue;
        job->changes[i].windowID = (CGWindowID)idValue;
        job->changes[i].target = CGRectMake(
            floor(x),
            floor(y),
            floor(width),
            floor(height)
        );
    }

    AppWindows *apps = calloc(count, sizeof(AppWindows));
    if (!apps) {
        *error = "cannot allocate AX application cache";
        releaseJob(job);
        return NULL;
    }
    size_t appCount = 0;
    for (size_t i = 0; i < count; i++) {
        CFArrayRef windows = NULL;
        for (size_t j = 0; j < appCount; j++) {
            if (apps[j].pid == job->changes[i].pid) {
                windows = apps[j].windows;
                break;
            }
        }
        if (!windows) {
            windows = copyWindowsForPID(job->changes[i].pid);
            if (windows) {
                apps[appCount].pid = job->changes[i].pid;
                apps[appCount].windows = windows;
                appCount++;
            }
        }

        if (!windows) {
            *error = "cannot read an application's AX window list";
            goto resolutionFailure;
        }
        job->changes[i].element = copyWindowElement(windows, job->changes[i].windowID);
        if (!job->changes[i].element ||
            !copyAXFrame(job->changes[i].element, &job->changes[i].from)) {
            *error = "cannot resolve an exact AX window and frame";
            goto resolutionFailure;
        }
        job->changes[i].lastApplied = job->changes[i].from;
    }

    for (size_t i = 0; i < appCount; i++) CFRelease(apps[i].windows);
    free(apps);
    return job;

resolutionFailure:
    for (size_t i = 0; i < appCount; i++) CFRelease(apps[i].windows);
    free(apps);
    releaseJob(job);
    return NULL;
}

// animate({{pid,id,x,y,w,h}, ...}, duration, displayID) -> true | nil, error
static int animate(lua_State *L) {
    luaL_checktype(L, 1, LUA_TTABLE);
    double duration = luaL_checknumber(L, 2);
    if (!isfinite(duration) || duration <= 0.0 || duration > 2.0) {
        return pushFailure(L, "duration must be within (0, 2] seconds");
    }

    const char *engineError = ensureEngine();
    if (engineError) return pushFailure(L, engineError);
    lua_Number displayValue = luaL_optnumber(L, 3, 0);
    if (!isfinite(displayValue) || displayValue < 0 || displayValue > UINT32_MAX) {
        return pushFailure(L, "display ID must be a valid unsigned integer");
    }
    CGDirectDisplayID requestedDisplay = (CGDirectDisplayID)displayValue;
    const char *displayError = configureDisplayLink(requestedDisplay);
    if (displayError) return pushFailure(L, displayError);

    CFTimeInterval resolveStart = CACurrentMediaTime();
    const char *parseError = NULL;
    AnimationJob *job = parseJob(L, duration, &parseError);
    if (!job) return pushFailure(L, parseError);
    double resolveMs = (CACurrentMediaTime() - resolveStart) * 1000.0;

    dispatch_sync(animationQueue, ^{
        if (currentJob) finishCurrentJob(true);
        currentJob = job;
        currentJob->startTime = CACurrentMediaTime();
        lastStats = (AnimationStats){
            .active = true,
            .windowCount = job->count,
            .requestedDuration = job->duration,
            .resolveMs = resolveMs,
        };
        atomic_store_explicit(&displayLinkNeeded, true, memory_order_relaxed);
    });

    displayLink.paused = NO;

    lua_pushboolean(L, 1);
    return 1;
}

static int available(lua_State *L) {
    const char *error = ensureEngine();
    if (error) return pushFailure(L, error);
    lua_pushboolean(L, 1);
    return 1;
}

static int stats(lua_State *L) {
    __block AnimationStats snapshot = {0};
    if (animationQueue) {
        dispatch_sync(animationQueue, ^{ snapshot = lastStats; });
    }

    lua_newtable(L);
#define PUSH_STAT_BOOLEAN(field) \
    lua_pushboolean(L, snapshot.field); \
    lua_setfield(L, -2, #field)
#define PUSH_STAT_NUMBER(field) \
    lua_pushnumber(L, snapshot.field); \
    lua_setfield(L, -2, #field)
    PUSH_STAT_BOOLEAN(active);
    PUSH_STAT_BOOLEAN(cancelled);
    PUSH_STAT_NUMBER(windowCount);
    PUSH_STAT_NUMBER(frames);
    PUSH_STAT_NUMBER(coalescedTicks);
    PUSH_STAT_NUMBER(failedWrites);
    PUSH_STAT_NUMBER(requestedDuration);
    PUSH_STAT_NUMBER(elapsed);
    PUSH_STAT_NUMBER(resolveMs);
    PUSH_STAT_NUMBER(maxUpdateMs);
    PUSH_STAT_NUMBER(maxWindowUpdateMs);
    PUSH_STAT_NUMBER(slowestWindowID);
    lua_pushnumber(L, snapshot.frames > 0
        ? snapshot.totalUpdateMs / (double)snapshot.frames
        : 0.0);
    lua_setfield(L, -2, "averageUpdateMs");
    lua_pushnumber(L, snapshot.frames > 0
        ? snapshot.totalSerialWorkMs / (double)snapshot.frames
        : 0.0);
    lua_setfield(L, -2, "averageSerialWorkMs");
    lua_pushnumber(L, snapshot.elapsed > 0.0
        ? (double)snapshot.frames / snapshot.elapsed
        : 0.0);
    lua_setfield(L, -2, "effectiveFPS");
#undef PUSH_STAT_BOOLEAN
#undef PUSH_STAT_NUMBER
    return 1;
}

static const luaL_Reg moduleFunctions[] = {
    {"animate", animate},
    {"available", available},
    {"stats", stats},
    {NULL, NULL},
};

int luaopen_windowanim_native(lua_State *L) {
    pinModule(L);
    luaL_newlib(L, moduleFunctions);
    return 1;
}
