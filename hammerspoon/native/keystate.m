#import <CoreGraphics/CoreGraphics.h>
#import <stdint.h>

#import <lua.h>
#import <lauxlib.h>

// Physical key state as the HID system sees it, upstream of every event tap:
// a key whose release a tap never received still reads as up here.
static int isDown(lua_State *L) {
    lua_Integer keycode = luaL_checkinteger(L, 1);
    luaL_argcheck(L, keycode >= 0 && keycode <= UINT16_MAX, 1, "keycode out of range");
    lua_pushboolean(L, CGEventSourceKeyState(kCGEventSourceStateHIDSystemState, (CGKeyCode)keycode));
    return 1;
}

static const luaL_Reg moduleFunctions[] = {
    {"isDown", isDown},
    {NULL, NULL},
};

int luaopen_keystate_native(lua_State *L) {
    luaL_newlib(L, moduleFunctions);
    return 1;
}
