# Continuous layout enforcement, with drags as reorder commands

A monitor's layout is enforced by window-filter watchers — new windows insert, closed ones compact, and a mouse drag re-slots the window into the slot it was dropped on — rather than reflowing only when a command runs. We chose this over command-driven reflow (simpler, but the layout drifts between commands) and over drag-to-float (predictable, but makes the mouse useless for arranging). The cost is real machinery: a suppression deadline must distinguish programmatic moves from user drags, and every enforcement bug feels like the WM "fighting" the user — if that fight ever gets annoying, the fallback is demoting drags to floats, not abandoning enforcement.

Enforcement is scoped to monitors whose membership or slot order changed. A same-monitor change reapplies that monitor only; a cross-monitor move reapplies its source and destination. Unrelated monitors are never reapplied.

Each application first computes a mutation plan. Frames already within tolerance are untouched, and move-event suppression starts only when a frame will actually change. Overlapping layouts compare current and desired relative z-order, preserve the longest already-correct suffix, and raise only the remaining prefix. An unchanged layout application therefore performs no window mutations.
