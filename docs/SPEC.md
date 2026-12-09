# CmdThat v1 spec

Agreed 2026-12-04.

**Approach:** built from scratch in Swift + AppKit, as an agent app (menu bar only, no Dock icon).

**Scope:** current Space only, including minimized windows, across all displays. Other Spaces and
fullscreen apps are deferred to v2 (they need private CGS calls and Space switching).

## ⌥⇥: two-level switcher

| State | Key | Effect |
|---|---|---|
| Idle | ⌥⇥ | Open with the most recent other app in the top row selected, or the bottom row if every app is removed. A quick tap (< ~150 ms) switches only to an eligible top-row app. |
| AppLevel | ⇥ / ⇧⇥, ← / → | Move between apps (MRU order, wraps) |
| AppLevel | ↓ in the top row, ↑ in the bottom row | Enter the selected app's window list |
| Any | D | Remove the selected app or window from the top row, or restore it from the bottom row |
| Any | \` / ⇧\` | Toggle between the top row and the removed items row when both are present |
| WindowLevel | ↑ / ↓ | Move between windows; minimized ones listed last, dimmed |
| WindowLevel | ↑ on the top list's first window, ↓ on the bottom list's nearest window | Back to the app row |
| WindowLevel | ← / → | Next app, list stays open |
| Any | release ⌥ | Activate the app, or raise the window (un-minimize first if needed) |
| Any | esc | Close, change nothing |

The selected app's window list opens below the top row or above the bottom row, with no window
highlighted at AppLevel. Apps with no windows still appear in the row.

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
