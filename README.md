# CmdThat

A keyboard-first app and window switcher for macOS, living in the menu bar.

- **⌥⇥ (alt+tab):** apps in most-recently-used order; the selected app's windows are listed below
  the apps, ready to drill into, minimize, close, or quit.
- **⌥\` (alt+backtick):** a thumbnail overview of the current app's windows, where you can
  minimize, close, or quit without touching the mouse.

cmd+tab and cmd+\` are left alone.

## Keys

### ⌥⇥ switcher

| Key (⌥ held) | Effect |
|---|---|
| ⇥ / ⇧⇥, ← / → (H / L) | Move between apps (wraps) |
| ↓ (J) | Enter the selected app's window list (always shown below the apps) |
| \` / ⇧\` | Step through the selected app's windows (wraps) |
| ↑ / ↓ (K / J) in the list | Move between windows (minimized ones are last and dimmed) |
| ↑ (K) on the first window | Back to the app row |
| ← / → (H / L) in the list | Next/previous app, list stays open |
| M in the list | Mark the selected window for minimize (again to unmark) |
| W in the list | Mark the selected window for close (again to unmark) |
| Q | Quit the selected app on release (again to undo); works for several apps |
| esc | Cancel everything |
| release ⌥ | Apply marks, then activate the app or raise the selected window (un-minimizing it), unless it is marked |

Marks follow the window, not its place in the list, and stay when you move to another app.

A quick ⌥⇥ (under 150 ms) switches to the previous app without showing the panel.

### ⌥\` overview

| Key (⌥ held) | Effect |
|---|---|
| ← → ↑ ↓ (H L K J), \` / ⇧\` | Select a window |
| M | Mark for minimize (again to unmark) |
| W | Mark for close (again to unmark) |
| Q | Quit the app on release (again to undo) |
| esc | Cancel everything |
| release ⌥ | Apply marks, then raise the selected window if it isn't marked |

H, J, K and L move like the arrow keys in both panels, Vim-style.

Nothing happens until you release ⌥, so esc undoes a misfire.

Taking over ⌥\` means it no longer types a grave accent (à, è) on US layouts.

## Build and install

Requires macOS 15+ and Xcode (Swift 6).

```sh
make test      # unit tests for the core logic
make install   # build, sign, copy to ~/Applications, launch
make run       # build, sign, launch from build/
make dump      # print the window model the switcher sees
```

Debug flags (run them through `open` so they get the app's own permissions):

```sh
open -W --stdout /dev/stdout ~/Applications/CmdThat.app --args --dump              # window model
open -W --stdout /dev/stdout ~/Applications/CmdThat.app --args --login-item status # on | off | status
open -n -W --stdout /dev/stdout ~/Applications/CmdThat.app --args --preview DIR  # shows both panels, prints their frames, saves DIR/{switcher,overview}.png
/usr/bin/log show --last 5m --predicate 'subsystem == "com.sglavoie.cmdthat"' --style compact
```

`scripts/build-app.sh` signs with your first **Apple Development** identity. macOS ties the
Accessibility and Screen Recording grants to the signature, so use the same certificate for every
build (override with `SIGN_IDENTITY=<sha1>`); ad-hoc builds lose their permissions on each rebuild.

For distribution, `NOTARY_PROFILE=<profile> scripts/notarize.sh` builds with your Developer ID,
notarizes, staples, and zips (see the script header for the one-time `notarytool` setup).

## Permissions

On first launch a window asks for:

- **Accessibility** (required): for the key handling, and for listing, raising, minimizing and closing windows.
- **Screen Recording** (optional): only for overview thumbnails. Without it, app icons are shown.
  After granting it, relaunch (the window offers a button).

If the menu bar icon shows a warning triangle, either Accessibility is missing or **secure input**
is on (a password field or an app like a terminal with "Secure Keyboard Entry" is holding the
keyboard). While secure input is on, macOS hides keys from every event tap, so the hotkeys pause.

## Scope (v1)

- Windows on the **current Space**, on all displays, including minimized windows. Windows on other
  Spaces and fullscreen apps are not listed.
- Windows of hidden apps are listed (they come back when chosen).
- No mouse support, no configurable bindings (yet).

## How it works

| Piece | File | Notes |
|---|---|---|
| Pure logic | `Sources/CmdThatCore` | State machines for both panels, tap routing, MRU, ordering, geometry. Fully unit tested. |
| Event tap | `EventTap.swift` | Session-level `CGEventTap` on its own thread; decisions come from `TapRouter`. Re-enables itself if macOS disables it. |
| Session token | `TapState` | Atomic generation + mode word: stale events from an earlier session are ignored. |
| Window model | `WindowStore.swift` | Cache of every app's AX windows, kept current by `AXObserver` and workspace notifications. Panels never wait on AX. |
| Ordering | `WindowOrdering` | Front-to-back from `CGWindowListCopyWindowInfo`; windows not on screen are on another Space unless minimized or the app is hidden. |
| Thumbnails | `ThumbnailService.swift` | ScreenCaptureKit, last image cached so minimized windows still show one. |
| Focusing | `WindowActions.swift` | Private SkyLight calls (as AltTab and Hammerspoon do), looked up at runtime with a public-API fallback, because background apps can no longer reliably activate others. |
| UI | `Views.swift`, `SessionController.swift` | Non-activating `NSPanel`s hosting SwiftUI that fill the screen of the frontmost window (menu bar and Dock covered, like LaunchGrid's Full Screen mode). |

## Manual test checklist

These need a real session with permissions granted; unit tests cannot cover them.

Item 7 can also run unattended: quit CmdThat, then
`open -n -W --stdout out.txt build/CmdThat.app --args --selftest-switcher report.txt` drives it with
real key events against a throwaway two-window copy of the app and prints what happened.

1. ⌥⇥ quick tap flips between the last two apps without a panel flash.
2. Hold ⌥, press ⇥ a few times: panel appears, selection moves, release activates the app.
3. ↓ on an app with several windows: list opens; pick the second one; release raises it.
4. Minimize a window (⌥\` then M), confirm it shows dimmed at the end of the ⌥⇥ list, and that choosing it restores it.
5. ⌥\` in an app with 3+ windows: thumbnails appear; W on one, M on another, release: one closes, one minimizes, the selected one comes front.
6. ⌥\` then Q then esc: nothing quits. ⌥\` then Q, release: the app quits.
7. ⌥⇥ into an app's list: W on one window, M on another, → to another app, release: both marks apply and the other app comes front. Q on an app tile, release: it quits.
8. Option-typing still works elsewhere (⌥e then e gives é); typing never leaks while a panel is open.
9. Two displays: panels appear on the display of the frontmost window.
