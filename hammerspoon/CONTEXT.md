# Window Management

Hammerspoon config that gives each monitor an optional layout which its windows continuously snap into, plus keyboard commands for focus and movement.

## Language

**Monitor**:
A physical screen, numbered 1..N left-to-right by position — "monitor 2" always means the same physical screen. Each monitor is treated as having exactly one Space; this configuration never creates or switches Spaces.
_Avoid_: display, screen (in user-facing language)

**Layout**:
An optional property of a monitor: `2-cols`, `2-rows`, `grid`, `stacked`, or none. A monitor with no layout leaves its windows alone.
_Avoid_: mode, arrangement

**Region**:
One of the areas a layout divides a monitor into. When there are more managed windows than regions, regions subdivide evenly so every window stays fully visible (`stacked` is the exception: one region, cascaded).

**Slot**:
A position in a monitor's window order; slot order determines which region a window occupies. New windows append at the last slot.
_Avoid_: index, position

**Main window**:
The window in slot 1: first column of `2-cols`, first row of `2-rows`, top-left of `grid`, front of the `stacked` cascade. Setting a layout promotes the focused window to main; with layout none it is raised instead.
_Avoid_: master, primary

**Focus monitor**:
Focus the frontmost standard window on the requested monitor, then move the mouse there. Monitor focus follows visible z-order, never the hidden slot order.

**Window operation log**:
Every window mutation initiated by this configuration is printed to the Hammerspoon Console with the `[win]` prefix. Entries identify the action, window, application, monitor, reason, and frame or destination when relevant.

**Managed window**:
A window controlled by its monitor's layout. Enforcement is continuous: new windows insert, closed ones compact, and a dragged window takes the slot it is dropped on. Enforcement touches only affected monitors; a cross-monitor move touches its source and destination.
_Avoid_: tiled window

**Floating window**:
A window exempt from layouts: non-standard (dialog, settings, PiP, palette), on the known-floating app list, or manually toggled. Standard floating windows still appear in focus lists.

**Summon**:
Bring all of the focused app's windows to the monitor under the mouse, appending into its layout. Nothing else on that monitor is touched.

**Push away**:
Move all other apps' windows off the current monitor to the next monitor (left-to-right, wrapping). On a single physical monitor, the other apps are hidden instead.

**Rotate**:
Cyclically shift every managed window on a monitor by one slot.

**Gaps**:
The insets keeping windows off screen edges and each other; the bottom gap clears SketchyBar.

**Recency order**:
Windows ordered by when they were last focused, most recent first. App-window cycling and all-window cycling walk this order; while hyper stays held the order is frozen so every window stays reachable, and releasing hyper commits the visited window as the new most recent.
_Avoid_: MRU, usage order

**Quick press**:
Pressing a cycling shortcut and releasing hyper right away. It switches focus (one step through its list) and never shows a list.

**Exact window focus**:
Cycling focuses a cross-app target by PID and window ID through the native
`windowfocus` module, then raises that accessibility window. This avoids macOS
reactivating another window remembered by the same app. The module uses private
WindowServer APIs and falls back to Hammerspoon's public focus sequence if they
are unavailable. Rebuild it with `native/build-windowfocus.sh` after changing
machines, architectures, or Hammerspoon's Lua version.

**Icon flash**:
The app icon that zooms and fades in the middle of a screen to name where a
press landed. App shortcuts ask for it and nothing else does: window cycling,
monitor focus and clicks on the SketchyBar strip stay silent, and one hyper-hold
flashes once rather than per step. The native `iconflash` module draws it as a
Core Animation animation, which the render server interpolates, so main-thread
work in Hammerspoon cannot stutter it; without the module a canvas fallback
steps the same curves from a Lua timer and does drop frames under load. The
flash is drawn after the focus completes, since a cross-display focus blocks the
main thread long enough to eat an animation that started ahead of it. Rebuild it
with `native/build-iconflash.sh` after changing machines, architectures, or
Hammerspoon's Lua version.

**Reveal**:
The moment the window list becomes visible. Monitor and all-window lists reveal when hyper has been held past the reveal delay, or on a second press during the same hold; app-window lists reveal only on the second press, never from just holding. Focus still changes on every press; the list is only a map. The list hides when hyper is released.
