#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CoreGraphics.h>
#import <dlfcn.h>

#import <lua.h>
#import <lauxlib.h>

// Click-through frosted placeholders for empty 2-cols/2-rows regions. Panels
// never activate or receive input; Hammerspoon's existing mouse-up path owns
// the actual drop operation.

static NSMutableArray<NSPanel *> *panels;
static void *moduleHandle;

// Hammerspoon closes native Lua bundles during hs.reload(). AppKit caches can
// retain values whose backing storage lives in this image, so keep the image
// mapped for the lifetime of the process.
static void pinModule(lua_State *L) {
    if (moduleHandle) return;

    Dl_info info;
    if (!dladdr((const void *)pinModule, &info) || !info.dli_fname) {
        luaL_error(L, "cannot resolve dropzones native module path");
        return;
    }

    moduleHandle = dlopen(info.dli_fname, RTLD_LAZY | RTLD_LOCAL | RTLD_NODELETE);
    if (!moduleHandle) {
        const char *error = dlerror();
        luaL_error(L, "cannot pin dropzones native module: %s", error ?: "unknown error");
    }
}

static NSRect appkitRect(double x, double y, double w, double h) {
    NSScreen *primary = [NSScreen screens].firstObject;
    CGFloat primaryTop = primary ? NSMaxY(primary.frame) : 0;
    return NSMakeRect(x, primaryTop - (y + h), w, h);
}

static void hidePanels(void) {
    for (NSPanel *panel in panels) [panel orderOut:nil];
    [panels removeAllObjects];
}

static NSPanel *makePanel(NSRect frame, NSString *labelText) {
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:frame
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

    NSVisualEffectView *effect = [[NSVisualEffectView alloc] initWithFrame:NSMakeRect(0, 0, frame.size.width, frame.size.height)];
    effect.material = NSVisualEffectMaterialHUDWindow;
    effect.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    effect.state = NSVisualEffectStateActive;
    effect.emphasized = YES;
    effect.wantsLayer = YES;
    effect.layer.cornerRadius = 14.0;
    effect.layer.masksToBounds = YES;
    effect.layer.borderWidth = 1.5;
    effect.layer.borderColor = [NSColor colorWithSRGBRed:0.30 green:1.0 blue:0.38 alpha:0.70].CGColor;

    NSView *tint = [[NSView alloc] initWithFrame:effect.bounds];
    tint.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    tint.wantsLayer = YES;
    tint.layer.backgroundColor = [NSColor colorWithSRGBRed:0.04 green:0.30 blue:0.08 alpha:0.11].CGColor;
    [effect addSubview:tint];

    NSTextField *label = [NSTextField labelWithString:labelText ?: @"DROP HERE"];
    label.font = [NSFont monospacedSystemFontOfSize:13.0 weight:NSFontWeightBold];
    label.textColor = [NSColor colorWithSRGBRed:0.35 green:1.0 blue:0.42 alpha:0.82];
    label.alignment = NSTextAlignmentCenter;
    label.frame = NSMakeRect(20, frame.size.height / 2.0 - 10, frame.size.width - 40, 20);
    label.autoresizingMask = NSViewMinYMargin | NSViewMaxYMargin | NSViewWidthSizable;
    [effect addSubview:label];

    panel.contentView = effect;
    panel.alphaValue = 0.78;
    return panel;
}

// set({{x,y,w,h,label}, ...}) -> true | nil, error
static int setZones(lua_State *L) {
    @autoreleasepool {
        luaL_checktype(L, 1, LUA_TTABLE);
        if (!panels) panels = [[NSMutableArray alloc] init];
        hidePanels();

        lua_Integer count = (lua_Integer)lua_rawlen(L, 1);
        for (lua_Integer i = 1; i <= count; i++) {
            lua_rawgeti(L, 1, i);
            if (!lua_istable(L, -1)) {
                lua_pop(L, 1);
                return luaL_error(L, "zone %lld is not a table", i);
            }

#define ZONE_NUMBER(field) \
            lua_getfield(L, -1, #field); \
            double field = luaL_checknumber(L, -1); \
            lua_pop(L, 1)
            ZONE_NUMBER(x);
            ZONE_NUMBER(y);
            ZONE_NUMBER(w);
            ZONE_NUMBER(h);
#undef ZONE_NUMBER

            lua_getfield(L, -1, "label");
            const char *labelCString = lua_isstring(L, -1) ? lua_tostring(L, -1) : "DROP HERE";
            NSString *label = @(labelCString);
            lua_pop(L, 2); // label and zone

            if (w <= 0 || h <= 0) return luaL_error(L, "zone dimensions must be positive");
            NSPanel *panel = makePanel(appkitRect(x, y, w, h), label);
            [panels addObject:panel];
            [panel orderFrontRegardless];
        }

        lua_pushboolean(L, 1);
        return 1;
    }
}

static int hide(lua_State *L) {
    (void)L;
    @autoreleasepool { hidePanels(); }
    lua_pushboolean(L, 1);
    return 1;
}

static const luaL_Reg moduleFunctions[] = {
    {"set", setZones},
    {"hide", hide},
    {NULL, NULL},
};

int luaopen_dropzones_native(lua_State *L) {
    pinModule(L);
    luaL_newlib(L, moduleFunctions);
    return 1;
}
