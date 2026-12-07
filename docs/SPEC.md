# CmdThat v1 spec

Agreed 2026-12-04.

**Approach:** built from scratch in Swift + AppKit, as an agent app (menu bar only, no Dock icon).

**Scope:** current Space only, including minimized windows, across all displays. Other Spaces and
fullscreen apps are deferred to v2 (they need private CGS calls and Space switching).

## ⌥⇥: two-level switcher

| State | Key | Effect |
|---|---|---|
| Idle | ⌥⇥ | Open with the previous app selected. A quick tap (< ~150 ms) switches without drawing. |
| AppLevel | ⇥ / ⇧⇥, ← / → | Move between apps (MRU order, wraps) |
| AppLevel | ↓ | Enter the selected app's window list, select its frontmost |
| Any | \` / ⇧\` | Step through the selected app's windows (wraps); from AppLevel, the first / last |
| WindowLevel | ↑ / ↓ | Move between windows; minimized ones listed last, dimmed |
| WindowLevel | ↑ on the first window | Back to the app row |
| WindowLevel | ← / → | Next app, list stays open |
| Any | release ⌥ | Activate the app, or raise the window (un-minimize first if needed) |
| Any | esc | Close, change nothing |

The selected app's window list is always shown below the row (no window highlighted at AppLevel),
so it expands as soon as an app is selected. An app with no windows is in the row; ↓ on it does nothing.

## ⌥\`: current app's windows

- Grid of thumbnails (minimized windows dimmed, showing their last cached thumbnail), arrow-key or h/j/k/l navigation.
- While ⌥ is held: **M** minimizes the selected window, **W** closes it, **Q** quits the app.
- Deferred: each action only marks the window; nothing happens until ⌥ is released. esc cancels
  all marks. Pressing the same key again unmarks; a different key replaces the mark.
- On release: apply marks, then raise the selected window if it isn't marked.
- Unsaved-changes prompts are left to the app.
- ⌥\` is taken over entirely; typing a grave accent with ⌥\` is given up (accepted).

## Architecture

- Keyboard: `CGEventTap`; the callback only decides and forwards. Re-enable on `kCGEventTapDisabledByTimeout`.
- Model: app/window cache from `NSWorkspace` notifications + `AXObserver`; CGWindowID via `_AXUIElementGetWindow`.
- Thumbnails: ScreenCaptureKit, async, last image cached per window.
- UI: non-activating `NSPanel` on the display of the active window.
- Permissions: Accessibility (required) + Screen Recording (thumbnails); first-run window; secure-input hint.
- Distribution: Developer ID, notarized, not sandboxed. Same signing certificate for every dev build.

## Deferred to v2

Other Spaces and fullscreen apps, configurable bindings. (Mouse support has since landed: hover
selects, scrolling steps, clicks do nothing; see the README.)
