#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CoreGraphics.h>
#import <dlfcn.h>

#import <lua.h>
#import <lauxlib.h>

// Blurred backdrop for the hyper overlay: one click-through panel holding an
// NSVisualEffectView, drawn under the hs.canvas that carries the keyboard.

static NSPanel *panel;
static void *moduleHandle;
static NSString *const panelIdentifier = @"hyperblur";

// A rebuilt module is a new image with its own `panel`, so a backdrop left up
// by the previous build is found through the identifier every panel carries.
static void closeStrayPanels(void) {
    for (NSWindow *window in [NSApp.windows copy]) {
        if ([window.identifier isEqualToString:panelIdentifier]) [window orderOut:nil];
    }
}

// Hammerspoon closes native Lua bundles during hs.reload(). AppKit caches can
// retain values whose backing storage lives in this image, so keep the image
// mapped for the lifetime of the process.
static void pinModule(lua_State *L) {
    if (moduleHandle) return;

    Dl_info info;
    if (!dladdr((const void *)pinModule, &info) || !info.dli_fname) {
        luaL_error(L, "cannot resolve hyperblur native module path");
        return;
    }

    moduleHandle = dlopen(info.dli_fname, RTLD_LAZY | RTLD_LOCAL | RTLD_NODELETE);
    if (!moduleHandle) {
        const char *error = dlerror();
        luaL_error(L, "cannot pin hyperblur native module: %s", error ?: "unknown error");
    }
}

static NSRect appkitRect(double x, double y, double w, double h) {
    NSScreen *primary = [NSScreen screens].firstObject;
    CGFloat primaryTop = primary ? NSMaxY(primary.frame) : 0;
    return NSMakeRect(x, primaryTop - (y + h), w, h);
}

static NSPanel *makePanel(NSRect frame, double radius, NSVisualEffectMaterial material) {
    NSPanel *p = [[NSPanel alloc] initWithContentRect:frame
                                           styleMask:(NSWindowStyleMaskBorderless |
                                                      NSWindowStyleMaskNonactivatingPanel)
                                             backing:NSBackingStoreBuffered
                                               defer:NO];
    p.opaque = NO;
    p.backgroundColor = [NSColor clearColor];
    p.hasShadow = NO;
    p.ignoresMouseEvents = YES;
    p.releasedWhenClosed = NO;
    p.animationBehavior = NSWindowAnimationBehaviorNone;
    p.level = (NSWindowLevel)CGWindowLevelForKey(kCGOverlayWindowLevelKey);
    p.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                           NSWindowCollectionBehaviorStationary |
                           NSWindowCollectionBehaviorIgnoresCycle |
                           NSWindowCollectionBehaviorFullScreenAuxiliary;

    NSVisualEffectView *effect = [[NSVisualEffectView alloc] initWithFrame:NSMakeRect(0, 0, frame.size.width, frame.size.height)];
    effect.material = material;
    effect.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    effect.state = NSVisualEffectStateActive;
    effect.wantsLayer = YES;
    effect.layer.cornerRadius = radius;
    effect.layer.masksToBounds = YES;
    p.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    p.identifier = panelIdentifier;
    p.contentView = effect;
    return p;
}

// show(x, y, w, h, radius, material) -> true. Coordinates are Hammerspoon's
// (top-left origin); material is an NSVisualEffectMaterial value, HUD by default.
static int show(lua_State *L) {
    @autoreleasepool {
        double x = luaL_checknumber(L, 1), y = luaL_checknumber(L, 2);
        double w = luaL_checknumber(L, 3), h = luaL_checknumber(L, 4);
        double radius = luaL_optnumber(L, 5, 0);
        NSVisualEffectMaterial material = (NSVisualEffectMaterial)luaL_optinteger(L, 6, NSVisualEffectMaterialHUDWindow);
        if (w <= 0 || h <= 0) return luaL_error(L, "panel dimensions must be positive");
        if (panel) [panel orderOut:nil];
        panel = makePanel(appkitRect(x, y, w, h), radius, material);
        panel.alphaValue = 0;
        [panel orderFrontRegardless];
        lua_pushboolean(L, 1);
        return 1;
    }
}

// alpha(a): opacity of the backdrop, driven by the canvas fade.
static int alpha(lua_State *L) {
    @autoreleasepool {
        if (panel) panel.alphaValue = luaL_checknumber(L, 1);
        lua_pushboolean(L, 1);
        return 1;
    }
}

static int hide(lua_State *L) {
    (void)L;
    @autoreleasepool {
        if (panel) [panel orderOut:nil];
        panel = nil;
    }
    lua_pushboolean(L, 1);
    return 1;
}

static const luaL_Reg moduleFunctions[] = {
    {"show", show},
    {"alpha", alpha},
    {"hide", hide},
    {NULL, NULL},
};

int luaopen_hyperblur_native(lua_State *L) {
    pinModule(L);
    @autoreleasepool { closeStrayPanels(); }
    luaL_newlib(L, moduleFunctions);
    return 1;
}
