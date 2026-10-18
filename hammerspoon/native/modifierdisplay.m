#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import <IOKit/hidsystem/IOLLEvent.h>
#import <dlfcn.h>
#import <stdatomic.h>

#import <lua.h>
#import <lauxlib.h>

// The modifier overlay: a listen-only event tap on its own thread, drawing into
// layers that are built once and then only repositioned.
//
// Listen-only matters more than speed. An event tap the system waits on is a
// synchronous stop in the delivery path for every other listener, and this
// config blocks its main thread for ~250ms per cross-app focus. A remapper that
// synthesizes hyper pairs its posted modifiers against the originals within a
// deadline; delay that pairing and it drops a key-up, which leaves the modifier
// down for the window server and turns plain clicks into secondary clicks. A
// listen-only tap is handed a copy and is never waited on, so no amount of work
// here can reach the keys. Its own thread keeps the copies arriving while the
// main thread is busy, which also keeps the tap from being disabled by timeout.
//
// Reading the events rather than the current flag state is what names the
// physical side of each key: the side lives in the low bits of an event, and a
// poll of the flag state reports only that some ⌃ is held.

static const CGFloat TEXT_SIZE = 28;
static const CGFloat CELL_W = 56;
static const CGFloat PAD_X = 10;
static const CGFloat PAD_Y = 8;
static const CGFloat TOP_MARGIN = 20;
static const CGFloat RIGHT_MARGIN = 20;
static const CGFloat CELL_H = TEXT_SIZE + 6;
static const CGFloat PANEL_H = TEXT_SIZE + 2 * PAD_Y + 4;
static const CGFloat SCAN_SPACING = 3;
static const CGFloat SCAN_THICKNESS = 0.5;

typedef struct {
    CGEventFlags mask;
    const char *label;
    BOOL right;
} Modifier;

// Ordered roughly as the keys appear from the outside of the keyboard toward
// the space bar, then back out along the right side. Right-side keys draw in
// amber rather than green, so the two sides read apart without a letter.
static const Modifier SIDED_MODIFIERS[] = {
    { NX_DEVICELCTLKEYMASK,   "⌃", NO },
    { NX_DEVICELALTKEYMASK,   "⌥", NO },
    { NX_DEVICELSHIFTKEYMASK, "⇧", NO },
    { NX_DEVICELCMDKEYMASK,   "⌘", NO },
    { NX_DEVICERCMDKEYMASK,   "⌘", YES },
    { NX_DEVICERSHIFTKEYMASK, "⇧", YES },
    { NX_DEVICERALTKEYMASK,   "⌥", YES },
    { NX_DEVICERCTLKEYMASK,   "⌃", YES },
};

// A modifier can be held with no side bit set: synthesized flags (a remapper's
// hyper) and the flag state read at startup carry only the generic bits. Each
// entry pairs a generic bit with the side bits that, when present, already put
// a cell up for that modifier. FN has no sided form.
typedef struct {
    CGEventFlags generic;
    CGEventFlags sided;
    const char *label;
} GenericModifier;

static const GenericModifier GENERIC_MODIFIERS[] = {
    { kCGEventFlagMaskControl,     NX_DEVICELCTLKEYMASK | NX_DEVICERCTLKEYMASK,     "⌃" },
    { kCGEventFlagMaskAlternate,   NX_DEVICELALTKEYMASK | NX_DEVICERALTKEYMASK,     "⌥" },
    { kCGEventFlagMaskShift,       NX_DEVICELSHIFTKEYMASK | NX_DEVICERSHIFTKEYMASK, "⇧" },
    { kCGEventFlagMaskCommand,     NX_DEVICELCMDKEYMASK | NX_DEVICERCMDKEYMASK,     "⌘" },
    { kCGEventFlagMaskSecondaryFn, 0,                                               "FN" },
};

#define SIDED_COUNT (sizeof(SIDED_MODIFIERS) / sizeof(SIDED_MODIFIERS[0]))
#define GENERIC_COUNT (sizeof(GENERIC_MODIFIERS) / sizeof(GENERIC_MODIFIERS[0]))
#define MAX_CELLS (SIDED_COUNT + 1)
#define MAX_SCANLINES ((size_t)(PANEL_H / SCAN_SPACING) + 1)

static CFMachPortRef eventTap;
static CFRunLoopSourceRef tapSource;
static CFRunLoopRef tapRunLoop;
static NSPanel *panel;
static NSMutableArray<CATextLayer *> *cellLayers;
static NSMutableArray<CALayer *> *scanLayers;
static CGColorRef phosphorGreen, bloomGreen, phosphorAmber, bloomAmber;
static void *moduleHandle;

static _Atomic CGEventFlags pendingFlags;
static CGEventFlags shownFlags; // main thread only
static BOOL shownValid;

// A draw dispatched to the main queue can still be in flight when hs.reload()
// closes native Lua bundles. Keep this image mapped so that block stays valid.
static void pinModule(lua_State *L) {
    if (moduleHandle) return;

    Dl_info info;
    if (!dladdr((const void *)pinModule, &info) || !info.dli_fname) {
        luaL_error(L, "cannot resolve modifierdisplay native module path");
        return;
    }

    moduleHandle = dlopen(info.dli_fname, RTLD_LAZY | RTLD_LOCAL | RTLD_NODELETE);
    if (!moduleHandle) {
        const char *error = dlerror();
        luaL_error(L, "cannot pin modifierdisplay native module: %s", error ?: "unknown error");
    }
}

// Names the modifiers held in `flags`: one cell per physical key when the
// flags carry side bits, plus one cell for each modifier whose generic bit is
// set with neither side bit — a physical shift and a synthesized hyper held
// together each keep their cells. `rights` marks the cells on right-side keys.
// Returns how many of `labels` were filled.
static size_t labelsForFlags(CGEventFlags flags, const char **labels, BOOL *rights) {
    size_t found = 0;
    for (size_t i = 0; i < SIDED_COUNT; i++) {
        if (flags & SIDED_MODIFIERS[i].mask) {
            rights[found] = SIDED_MODIFIERS[i].right;
            labels[found++] = SIDED_MODIFIERS[i].label;
        }
    }
    for (size_t i = 0; i < GENERIC_COUNT; i++) {
        const GenericModifier *m = &GENERIC_MODIFIERS[i];
        if ((flags & m->generic) && !(flags & m->sided)) {
            rights[found] = NO;
            labels[found++] = m->label;
        }
    }
    return found;
}

static void ensurePanel(void) {
    if (panel) return;

    panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, CELL_W, PANEL_H)
                                      styleMask:(NSWindowStyleMaskBorderless |
                                                 NSWindowStyleMaskNonactivatingPanel)
                                        backing:NSBackingStoreBuffered
                                          defer:NO];
    panel.opaque = NO;
    panel.backgroundColor = [NSColor clearColor];
    panel.hasShadow = NO;
    panel.ignoresMouseEvents = YES;
    panel.releasedWhenClosed = NO;
    panel.animationBehavior = NSWindowAnimationBehaviorNone;
    panel.level = (NSWindowLevel)CGWindowLevelForKey(kCGOverlayWindowLevelKey);
    panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                               NSWindowCollectionBehaviorStationary |
                               NSWindowCollectionBehaviorIgnoresCycle |
                               NSWindowCollectionBehaviorFullScreenAuxiliary;

    // The CRT theme of crt.lua: near-black panel, phosphor text under a tight
    // dense bloom, and a faint raster over it. Green for left-side and sideless
    // keys, amber for right-side keys; each update recolors the cells, so the
    // phosphor colors live as statics until teardown.
    CGColorRef background = CGColorCreateGenericRGB(0, 0.01, 0, 1);
    CGColorRef raster = CGColorCreateGenericRGB(0, 0, 0, 0.12);
    phosphorGreen = CGColorCreateGenericRGB(0.3, 1.0, 0.3, 1);
    bloomGreen = CGColorCreateGenericRGB(0.2, 1.0, 0.3, 1);
    phosphorAmber = CGColorCreateGenericRGB(1.0, 0.72, 0.2, 1);
    bloomAmber = CGColorCreateGenericRGB(1.0, 0.65, 0.15, 1);

    NSView *content = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, CELL_W, PANEL_H)];
    content.wantsLayer = YES;
    content.layer.backgroundColor = background;
    panel.contentView = content;

    // Cells first, then scanlines: later sublayers draw over earlier ones, and
    // the raster belongs over the text.
    cellLayers = [NSMutableArray arrayWithCapacity:MAX_CELLS];
    for (size_t i = 0; i < MAX_CELLS; i++) {
        CATextLayer *cell = [CATextLayer layer];
        cell.font = (__bridge CFTypeRef)@"Menlo";
        cell.fontSize = TEXT_SIZE;
        cell.alignmentMode = kCAAlignmentCenter;
        cell.foregroundColor = phosphorGreen;
        cell.shadowColor = bloomGreen;
        cell.shadowOpacity = 0.85;
        cell.shadowRadius = 6;
        cell.shadowOffset = CGSizeZero;
        cell.bounds = CGRectMake(0, 0, CELL_W, CELL_H);
        cell.anchorPoint = CGPointZero;
        cell.hidden = YES;
        [content.layer addSublayer:cell];
        [cellLayers addObject:cell];
    }

    scanLayers = [NSMutableArray arrayWithCapacity:MAX_SCANLINES];
    for (size_t i = 0; i < MAX_SCANLINES; i++) {
        CALayer *line = [CALayer layer];
        line.backgroundColor = raster;
        line.anchorPoint = CGPointZero;
        line.position = CGPointMake(0, (CGFloat)i * SCAN_SPACING);
        [content.layer addSublayer:line];
        [scanLayers addObject:line];
    }

    CGColorRelease(background);
    CGColorRelease(raster);
}

// Docks the panel to the top-right of the screen holding keyboard focus, inside
// the usable area so the margin is measured below the menu bar.
static NSRect panelFrame(NSScreen *screen, CGFloat width) {
    NSRect usable = screen.visibleFrame;
    return NSMakeRect(NSMaxX(usable) - width - RIGHT_MARGIN,
                      NSMaxY(usable) - PANEL_H - TOP_MARGIN,
                      width,
                      PANEL_H);
}

static void applyFlags(CGEventFlags flags) {
    if (shownValid && flags == shownFlags) return;
    shownFlags = flags;
    shownValid = YES;

    const char *labels[MAX_CELLS];
    BOOL rights[MAX_CELLS];
    size_t count = labelsForFlags(flags, labels, rights);
    if (count == 0) {
        [panel orderOut:nil];
        return;
    }

    ensurePanel();

    NSScreen *screen = [NSScreen mainScreen] ?: [NSScreen screens].firstObject;
    if (!screen) return;

    CGFloat width = (CGFloat)count * CELL_W + 2 * PAD_X;
    [panel setFrame:panelFrame(screen, width) display:NO];
    panel.contentView.frame = NSMakeRect(0, 0, width, PANEL_H);

    CGFloat scale = screen.backingScaleFactor;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (size_t i = 0; i < MAX_CELLS; i++) {
        CATextLayer *cell = cellLayers[i];
        if (i < count) {
            cell.contentsScale = scale;
            cell.string = @(labels[i]);
            cell.foregroundColor = rights[i] ? phosphorAmber : phosphorGreen;
            cell.shadowColor = rights[i] ? bloomAmber : bloomGreen;
            cell.position = CGPointMake(PAD_X + (CGFloat)i * CELL_W, PANEL_H - PAD_Y - CELL_H);
            cell.hidden = NO;
        } else {
            cell.hidden = YES;
        }
    }
    for (CALayer *line in scanLayers) {
        line.bounds = CGRectMake(0, 0, width, SCAN_THICKNESS);
    }
    [CATransaction commit];

    [panel orderFrontRegardless];
}

// The tap and its source belong to the run loop of the thread servicing them, so
// they are released there; this thread only asks and then lets the thread exit.
static void teardown(void) {
    shownValid = NO;
    [panel orderOut:nil];
    panel = nil;
    cellLayers = nil;
    scanLayers = nil;
    if (phosphorGreen) { CGColorRelease(phosphorGreen); phosphorGreen = NULL; }
    if (bloomGreen) { CGColorRelease(bloomGreen); bloomGreen = NULL; }
    if (phosphorAmber) { CGColorRelease(phosphorAmber); phosphorAmber = NULL; }
    if (bloomAmber) { CGColorRelease(bloomAmber); bloomAmber = NULL; }

    if (!eventTap) return;
    CGEventTapEnable(eventTap, false);

    CFMachPortRef tap = eventTap;
    CFRunLoopSourceRef source = tapSource;
    CFRunLoopRef loop = tapRunLoop;
    eventTap = NULL;
    tapSource = NULL;
    tapRunLoop = NULL;

    if (!loop) {
        if (source) CFRelease(source);
        CFRelease(tap);
        return;
    }

    CFRunLoopPerformBlock(loop, kCFRunLoopCommonModes, ^{
        if (source) {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, kCFRunLoopCommonModes);
            CFRelease(source);
        }
        CFRelease(tap);
        CFRunLoopStop(CFRunLoopGetCurrent());
    });
    CFRunLoopWakeUp(loop);
}

static CGEventRef onFlagsChanged(CGEventTapProxy proxy, CGEventType type,
                                 CGEventRef event, void *refcon) {
    (void)proxy;
    (void)refcon;

    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        if (eventTap) CGEventTapEnable(eventTap, true);
        return event;
    }

    atomic_store(&pendingFlags, CGEventGetFlags(event));
    dispatch_async(dispatch_get_main_queue(), ^{
        applyFlags(atomic_load(&pendingFlags));
    });
    return event;
}

// start() -> true | nil, error
static int start(lua_State *L) {
    @autoreleasepool {
        teardown();

        eventTap = CGEventTapCreate(kCGSessionEventTap,
                                    kCGHeadInsertEventTap,
                                    kCGEventTapOptionListenOnly,
                                    CGEventMaskBit(kCGEventFlagsChanged),
                                    onFlagsChanged,
                                    NULL);
        if (!eventTap) {
            lua_pushnil(L);
            lua_pushstring(L, "cannot create event tap; accessibility permission missing");
            return 2;
        }

        tapSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, eventTap, 0);
        if (!tapSource) {
            CFRelease(eventTap);
            eventTap = NULL;
            lua_pushnil(L);
            lua_pushstring(L, "cannot create run loop source for event tap");
            return 2;
        }

        // Copies keep arriving on this thread while the main thread is busy, so a
        // held modifier cannot be missed and drawn stale. Waiting for the run loop
        // to take the source leaves nothing for a teardown to race against; the
        // block neither locks nor waits, so it signals as soon as it is scheduled.
        CFRunLoopSourceRef source = tapSource;
        dispatch_semaphore_t ready = dispatch_semaphore_create(0);
        NSThread *thread = [[NSThread alloc] initWithBlock:^{
            @autoreleasepool {
                tapRunLoop = CFRunLoopGetCurrent();
                CFRunLoopAddSource(tapRunLoop, source, kCFRunLoopCommonModes);
                dispatch_semaphore_signal(ready);
                CFRunLoopRun();
            }
        }];
        thread.name = @"hammerspoon.modifierdisplay.tap";
        [thread start];
        dispatch_semaphore_wait(ready, DISPATCH_TIME_FOREVER);

        CGEventTapEnable(eventTap, true);

        shownValid = NO;
        applyFlags(CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState));

        lua_pushboolean(L, 1);
        return 1;
    }
}

// stop() -> true
static int stop(lua_State *L) {
    @autoreleasepool {
        teardown();
        lua_pushboolean(L, 1);
        return 1;
    }
}

// hs.reload() closes the Lua state without unwinding through Lua, so the tap is
// reclaimed by a finalizer: statics do not survive the reload, and a tap left
// running would keep its thread and its panel alive with nothing able to reach
// them. One orphan per reload accumulates fast.
static int reclaim(lua_State *L) {
    (void)L;
    @autoreleasepool {
        teardown();
    }
    return 0;
}

static const luaL_Reg moduleFunctions[] = {
    {"start", start},
    {"stop", stop},
    {NULL, NULL},
};

int luaopen_modifierdisplay_native(lua_State *L) {
    pinModule(L);

    lua_newuserdata(L, 1);
    lua_newtable(L);
    lua_pushcfunction(L, reclaim);
    lua_setfield(L, -2, "__gc");
    lua_setmetatable(L, -2);
    lua_setfield(L, LUA_REGISTRYINDEX, "modifierdisplay.reclaim");

    luaL_newlib(L, moduleFunctions);
    return 1;
}
