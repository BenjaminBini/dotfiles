# Window Management

Hammerspoon config for app shortcuts, window cycling and SketchyBar's window strip.

AeroSpace (`aerospace/aerospace.toml`) owns tiling, workspaces and window moves. The layout engine in `wm.lua` is switched off: `init.lua` never calls `wm.start()` and binds none of its layout, move, float, summon or push-away commands. The terms below that describe those features document the dormant engine.

## Language

**Monitor**:
A physical screen, numbered 1..N left-to-right by position — "monitor 2" always means the same physical screen. Each monitor is treated as having exactly one Space; this configuration never creates or switches Spaces.
_Avoid_: display, screen (in user-facing language)

**Layout**:
An optional property of a monitor: `2-cols`, `2-rows`, `grid`, `stacked`, `maxed`, or none. A monitor with no layout leaves its windows alone. In `maxed`, every managed window fills the usable monitor frame and slot 1 is raised to the front when the layout is explicitly applied.
_Avoid_: mode, arrangement

**Region**:
One of the areas a layout divides a monitor into. In `2-cols` and `2-rows`, the two regions are durable: activating the layout balances their membership once, then adding or removing a window resizes only the windows in the affected region. Existing windows never cross the boundary implicitly; only the window explicitly dropped across it changes region.

**Drop zone**:
An empty region in `2-cols` or `2-rows`, shown as a click-through frosted surface. It uses an AppKit `NSVisualEffectView` when the native module is available and a translucent canvas otherwise. The surface only materializes the existing region-aware drop target; it does not change drag or focus behavior. Rebuild it with `native/build-dropzones.sh` after changing machines, architectures, or Hammerspoon's Lua version.

**Drop animation**:
The 0.18-second reflow that starts only after a managed window is released. The native `windowanim` module moves the real application windows through Accessibility, with one coalesced update per refresh of the destination monitor; it does not inject into the Dock or require changing SIP. Every affected monitor is submitted as one batch so a cross-monitor drop stays synchronized. If exact Accessibility-window lookup or the native module is unavailable, the complete batch snaps to its final frames rather than mixing animated and instant windows. Rebuild it with `native/build-windowanim.sh` after changing machines, architectures, or Hammerspoon's Lua version.

**Slot**:
A position in a monitor's authoritative window order; slot order determines which region a window occupies. Changes are persisted after 0.5 seconds without another mutation, with latest-generation guards against stale timer callbacks and a synchronous shutdown flush so reloads cannot lose pending state. New windows append at the last slot.
_Avoid_: index, position

**Main window**:
The window in slot 1: first column of `2-cols`, first row of `2-rows`, top-left of `grid`, front of the `stacked` cascade, or front of the `maxed` overlap. Setting a layout promotes the focused window to main; with layout none it is raised instead.
_Avoid_: master, primary

**Focus monitor**:
Focus the first window in the requested monitor's authoritative focus list, then move the mouse there. Managed windows follow layout slot order, so slot 1 wins; floating windows follow in focus-recency order. Monitor focus and Hyper+J/K consume the same list.

**Window operation log**:
Every window mutation initiated by this configuration is printed to the Hammerspoon Console with the `[win]` prefix. Entries identify the action, window, application, monitor, reason, and frame or destination when relevant.
Focus reasons name the initiating command (`app-shortcut`, `cycle-monitor`,
`cycle-all`, `focus-monitor`, `move-to-monitor`, `summon-app`, or
`sketchybar-window`) so an explicit focus request cannot be confused with a
window-filter event.

**Managed window**:
A window controlled by its monitor's layout. Enforcement is continuous: new windows insert, closed ones compact, and a dragged window takes the slot it is dropped on. In split layouts, insertion and removal redivide only the affected region. Enforcement touches only affected monitors; a cross-monitor move touches its source and destination.
_Avoid_: tiled window

**Floating window**:
A window exempt from layouts. Dialogs, palettes, fixed-size windows (no usable zoom button), and windows from known-floating apps are permanent floaters. Preferences/settings windows (by title) and PiP are intrinsic floaters Hyper+Shift+F can toggle into a layout; ordinary standard windows can be toggled in or out. Standard floating windows still appear in focus lists.

**Summon**:
Bring all of the focused app's windows to the monitor under the mouse, appending into its layout. Nothing else on that monitor is touched.

**Push away**:
Move all other apps' windows off the current monitor to the next monitor (left-to-right, wrapping). On a single physical monitor, the other apps are hidden instead.

**Gaps**:
The insets keeping windows off screen edges and each other; the bottom gap clears SketchyBar.

**Recency order**:
Windows ordered by when they were last focused, most recent first. App-window cycling and all-window cycling walk this order; while hyper stays held the order is frozen so every window stays reachable, and releasing hyper commits the visited window as the new most recent.
_Avoid_: MRU, usage order

**Quick press**:
Pressing a cycling shortcut and releasing hyper right away. It switches focus (one step through its list) and never shows a list.

**Exact window focus**:
Cycling, monitor focus, move completion, summon completion, and SketchyBar
clicks focus a cross-app target by PID and window ID through the native
`windowfocus` module, then raises that accessibility window. This avoids macOS
reactivating another window remembered by the same app. The module uses private
WindowServer APIs and falls back to Hammerspoon's public focus sequence if they
are unavailable.

The raise runs on the module's own serial thread. The WindowServer sequence gives
a window focus, and the raise is what puts it in front of its siblings, but the
first accessibility request to an app still servicing its own activation waits for
that app — tens to hundreds of milliseconds, and the cost falls on whichever
request goes first rather than on the raise as such. Waiting on the main thread
stalls every timer, tap and redraw in the process for that whole window, so
nothing on the focus path asks an app for anything it can get elsewhere: window
geometry comes from the WindowServer's own records through the same module.
Superseded raises are dropped, since cycling steps faster than apps answer and
only the window landed on should end up in front.

Rebuild it with `native/build-windowfocus.sh` after changing machines,
architectures, or Hammerspoon's Lua version.

**Icon flash**:
The app icon that zooms and fades in the middle of a screen to name where a
press landed. App shortcuts ask for it and nothing else does: window cycling,
monitor focus and clicks on the SketchyBar strip stay silent, and one hyper-hold
flashes once rather than per step. The native `iconflash` module draws it as a
Core Animation animation, which the render server interpolates, so main-thread
work in Hammerspoon cannot stutter it; without the module a canvas fallback
steps the same curves from a Lua timer and does drop frames under load. The
flash is drawn after the focus completes: it announces a jump that has already
landed. Its screen comes from the WindowServer's record of where the window is
rather than from the window's own app, which right after a focus is still busy
enough to make that question cost more than the focus did. Rebuild it with
`native/build-iconflash.sh` after changing machines, architectures, or
Hammerspoon's Lua version.

**Reveal**:
The moment the window list becomes visible. Monitor and all-window lists reveal when hyper has been held past the reveal delay, or on a second press during the same hold; app-window lists reveal only on the second press, never from just holding. Focus still changes on every press; the list is only a map. The list hides when hyper is released.

**Modifier overlay**:
The panel naming the modifiers currently held, docked top-right of the screen
holding keyboard focus. The native `modifierdisplay` module reads them from a
listen-only event tap on its own thread and draws them into layers built once.
Listen-only is the point: a tap the system waits on is a synchronous stop in the
delivery path for every other listener, and delaying the remapper that
synthesizes hyper past its pairing deadline makes it drop a modifier key-up,
which leaves that modifier down for the window server and turns plain clicks into
secondary clicks. Reading events is also what names the physical side of a key —
`L⌃` against `R⌃` — since the side rides on an event and not on the flag state.
Without the module a Lua fallback polls that flag state instead, staying off the
chain at the cost of the side. Rebuild it with
`native/build-modifierdisplay.sh` after changing machines, architectures, or
Hammerspoon's Lua version.
