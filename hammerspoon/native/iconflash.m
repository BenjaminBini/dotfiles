#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>

#import <lua.h>
#import <lauxlib.h>

// The app-icon flash, drawn by a borderless non-activating panel whose layer
// animation is committed to the render server. Once committed the animation is
// interpolated outside this process, so work that blocks Hammerspoon's main
// thread — a cross-display focus, an accessibility walk, a console write —
// cannot drop its frames.
//
// The curves live here as sampled keyframes rather than as timing functions, so
// the shape is exactly the one the Lua fallback draws.

static const int KEYFRAMES = 36;

static NSPanel *panel;
static CALayer *iconLayer;
static NSMutableDictionary<NSString *, NSImage *> *iconCache;
static uint64_t generation; // orphans the completion block of a superseded flash
static void *moduleHandle;

// Core Animation completion blocks can outlive hs.reload(), which closes
// native Lua bundles. Keep this image mapped so those callbacks remain valid.
static void pinModule(lua_State *L) {
    if (moduleHandle) return;

    Dl_info info;
    if (!dladdr((const void *)pinModule, &info) || !info.dli_fname) {
        luaL_error(L, "cannot resolve iconflash native module path");
        return;
    }

    moduleHandle = dlopen(info.dli_fname, RTLD_LAZY | RTLD_LOCAL | RTLD_NODELETE);
    if (!moduleHandle) {
        const char *error = dlerror();
        luaL_error(L, "cannot pin iconflash native module: %s", error ?: "unknown error");
    }
}

static NSImage *iconForBundle(NSString *bundleID) {
    if (!iconCache) iconCache = [[NSMutableDictionary alloc] init];

    NSImage *cached = iconCache[bundleID];
    if (cached) return cached;

    NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
    NSURL *url = [workspace URLForApplicationWithBundleIdentifier:bundleID];
    if (!url) return nil;

    NSImage *icon = [workspace iconForFile:url.path];
    if (icon) iconCache[bundleID] = icon;
    return icon;
}

static void ensurePanel(void) {
    if (panel) return;

    panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 1, 1)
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

    NSView *content = [[NSView alloc] initWithFrame:NSZeroRect];
    content.wantsLayer = YES;
    panel.contentView = content;

    iconLayer = [CALayer layer];
    iconLayer.anchorPoint = CGPointMake(0.5, 0.5);
    iconLayer.contentsGravity = kCAGravityResizeAspect;
    iconLayer.opacity = 0;
    [content.layer addSublayer:iconLayer];
}

// Hammerspoon rects are top-left origin, measured from the top-left of the
// primary screen; AppKit measures from that screen's bottom-left.
static NSRect appkitSquare(double x, double y, double size) {
    NSScreen *primary = [NSScreen screens].firstObject;
    CGFloat primaryTop = primary ? NSMaxY(primary.frame) : 0;
    return NSMakeRect(x, primaryTop - (y + size), size, size);
}

// flash(bundleID, x, y, size, startScale, duration) -> true | nil, error
static int flash(lua_State *L) {
    @autoreleasepool {
        NSString *bundleID = @(luaL_checkstring(L, 1));
        double x = luaL_checknumber(L, 2);
        double y = luaL_checknumber(L, 3);
        double size = luaL_checknumber(L, 4);
        double startScale = luaL_checknumber(L, 5);
        double duration = luaL_checknumber(L, 6);

        if (size <= 0 || duration <= 0 || startScale <= 0 || startScale > 1) {
            lua_pushnil(L);
            lua_pushstring(L, "size and duration must be positive, startScale within (0,1]");
            return 2;
        }

        NSImage *icon = iconForBundle(bundleID);
        if (!icon) {
            lua_pushnil(L);
            lua_pushfstring(L, "no icon for bundle id %s", bundleID.UTF8String);
            return 2;
        }

        ensurePanel();
        [panel setFrame:appkitSquare(x, y, size) display:NO];
        panel.contentView.frame = NSMakeRect(0, 0, size, size);

        NSRect iconRect = NSMakeRect(0, 0, size, size);
        CGImageRef image = [icon CGImageForProposedRect:&iconRect context:nil hints:nil];
        if (!image) {
            lua_pushnil(L);
            lua_pushstring(L, "icon has no bitmap representation");
            return 2;
        }

        NSScreen *screen = panel.screen ?: [NSScreen mainScreen];

        // The model holds the end state and implicit animations stay off, so
        // the layer rests there whenever the completion block gets to run.
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [iconLayer removeAllAnimations];
        iconLayer.contentsScale = screen ? screen.backingScaleFactor : 2.0;
        iconLayer.bounds = CGRectMake(0, 0, size, size);
        iconLayer.position = CGPointMake(size / 2, size / 2);
        iconLayer.contents = (__bridge id)image;
        iconLayer.transform = CATransform3DIdentity;
        iconLayer.opacity = 0;
        [CATransaction commit];

        NSMutableArray<NSNumber *> *scales = [NSMutableArray arrayWithCapacity:KEYFRAMES];
        NSMutableArray<NSNumber *> *alphas = [NSMutableArray arrayWithCapacity:KEYFRAMES];
        for (int i = 0; i < KEYFRAMES; i++) {
            double t = (double)i / (KEYFRAMES - 1);
            double eased = 1 - (1 - t) * (1 - t); // ease-out zoom
            [scales addObject:@(startScale + (1 - startScale) * eased)];
            [alphas addObject:@(1 - t * t)];      // fade accelerates toward the end
        }

        CAKeyframeAnimation *zoom = [CAKeyframeAnimation animationWithKeyPath:@"transform.scale"];
        zoom.values = scales;
        zoom.duration = duration;

        CAKeyframeAnimation *fade = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
        fade.values = alphas;
        fade.duration = duration;

        [panel orderFrontRegardless];

        uint64_t mine = ++generation;
        [CATransaction begin];
        [CATransaction setCompletionBlock:^{
            if (generation == mine) [panel orderOut:nil];
        }];
        [iconLayer addAnimation:zoom forKey:@"zoom"];
        [iconLayer addAnimation:fade forKey:@"fade"];
        [CATransaction commit];

        lua_pushboolean(L, 1);
        return 1;
    }
}

static const luaL_Reg moduleFunctions[] = {
    {"flash", flash},
    {NULL, NULL},
};

int luaopen_iconflash_native(lua_State *L) {
    pinModule(L);
    luaL_newlib(L, moduleFunctions);
    return 1;
}
